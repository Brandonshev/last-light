extends Node
## Networking for Last Light. Host-authoritative.
##
## The host owns the game state. Clients send inputs/requests with send_to_host(),
## the host answers with broadcast() / send_to(). Everything arrives through the
## `message(from_id, kind, data)` signal. Data must be JSON-friendly
## (numbers, strings, bools, arrays, dictionaries - no Vector3).
##
## Two transports behind the same API:
##   RELAY  - 4-letter room codes through the WebSocket relay (server/relay.py)
##   DIRECT - host listens on a LAN port, joiner types the host's IP
## A hosting player always does both, so friends on the same network can join
## by IP even if the relay is down.

signal room_ready(code: String)            ## host: relay room code ("" if relay unreachable)
signal joined_room()                       ## client: we are in a room
signal connection_failed(reason: String)   ## could not host/join; human-readable reason
signal disconnected(reason: String)        ## connection lost after being in a room
signal peer_joined(id: int, player_name: String)
signal peer_left(id: int, player_name: String)
signal message(from_id: int, kind: String, data: Variant)

const HOST_ID := 1
const CONFIG_PATH := "res://net/server_config.cfg"
const CONNECT_TIMEOUT := 6.0
const FIRST_DIRECT_ID := 101

enum Mode { NONE, RELAY, DIRECT }

var relay_url := "ws://127.0.0.1:8790"
var direct_port := 7777

var mode := Mode.NONE
var is_host := false
var my_id := 0
var my_name := ""
var room_code := ""
var lan_addresses: PackedStringArray = []
var players := {}            ## id -> name, includes yourself. Host-maintained.

var _ws: WebSocketPeer       ## relay connection (host or client) or direct client connection
var _ws_open := false
var _in_room := false
var _connect_timer := 0.0
var _closing_reason := ""

var _tcp: TCPServer          ## host-only LAN listener
var _direct_pending: Array = []   ## WebSocketPeers that have not said "join" yet
var _direct_peers := {}      ## id -> WebSocketPeer
var _next_direct_id := FIRST_DIRECT_ID


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		relay_url = cfg.get_value("relay", "url", relay_url)
		direct_port = int(cfg.get_value("direct", "port", direct_port))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--relay="):
			relay_url = arg.trim_prefix("--relay=")
	process_mode = Node.PROCESS_MODE_ALWAYS


# ------------------------------------------------------------------ public API

func host_game(player_name: String) -> void:
	leave()
	is_host = true
	my_id = HOST_ID
	my_name = player_name
	players = { HOST_ID: player_name }
	# LAN listener (always on while hosting).
	_tcp = TCPServer.new()
	if _tcp.listen(direct_port) != OK:
		_tcp = null
	lan_addresses = _find_lan_addresses()
	# Relay room.
	mode = Mode.RELAY
	_open_socket(relay_url)


func join_game(target: String, player_name: String) -> void:
	leave()
	is_host = false
	my_name = player_name
	target = target.strip_edges()
	if looks_like_address(target):
		mode = Mode.DIRECT
		var url := target
		if not url.begins_with("ws://"):
			url = "ws://" + url
		if url.count(":") < 2:      # no port given
			url += ":%d" % direct_port
		_open_socket(url)
	else:
		var code := target.to_upper()
		if not is_valid_code(code):
			connection_failed.emit("Room codes are 4 letters, like KRTV.")
			return
		room_code = code
		mode = Mode.RELAY
		_open_socket(relay_url)


func leave() -> void:
	if _ws:
		_ws.close()
	_ws = null
	for p in _direct_peers.values():
		p.close()
	for p in _direct_pending:
		p.close()
	_direct_peers.clear()
	_direct_pending.clear()
	if _tcp:
		_tcp.stop()
	_tcp = null
	mode = Mode.NONE
	is_host = false
	my_id = 0
	room_code = ""
	players.clear()
	_ws_open = false
	_in_room = false
	_connect_timer = 0.0
	_closing_reason = ""
	_next_direct_id = FIRST_DIRECT_ID


func is_online() -> bool:
	return _in_room or (is_host and mode != Mode.NONE)


## Client -> host. On the host itself this is delivered locally.
func send_to_host(kind: String, data: Variant = null) -> void:
	if is_host:
		message.emit(my_id, kind, data)
		return
	_client_send({ "t": "msg", "to": "host", "d": { "k": kind, "v": data } })


## Host -> every client (not echoed back to the host).
func broadcast(kind: String, data: Variant = null) -> void:
	if not is_host:
		push_warning("Net.broadcast called on a client; use send_to_host")
		return
	var d := { "k": kind, "v": data }
	if _ws_open and _in_room and _relay_peer_count() > 0:
		_send(_ws, { "t": "msg", "to": "all", "d": d })
	for p in _direct_peers.values():
		_send(p, { "t": "msg", "from": HOST_ID, "d": d })


## Host -> one client.
func send_to(peer_id: int, kind: String, data: Variant = null) -> void:
	if peer_id == my_id:
		message.emit(my_id, kind, data)
		return
	var d := { "k": kind, "v": data }
	if is_host and _direct_peers.has(peer_id):
		_send(_direct_peers[peer_id], { "t": "msg", "from": HOST_ID, "d": d })
	elif is_host:
		_send(_ws, { "t": "msg", "to": peer_id, "d": d })
	else:
		_client_send({ "t": "msg", "to": peer_id, "d": d })


static func is_valid_code(code: String) -> bool:
	if code.length() != 4:
		return false
	for ch in code:
		if ch < "A" or ch > "Z":
			return false
	return true


static func looks_like_address(text: String) -> bool:
	return text.contains(".") or text.contains(":") or text.to_lower() == "localhost"


# ------------------------------------------------------------------ internals

func _open_socket(url: String) -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 18
	_ws.outbound_buffer_size = 1 << 18
	_ws_open = false
	_connect_timer = CONNECT_TIMEOUT
	if _ws.connect_to_url(url) != OK:
		_fail_connect()


func _process(delta: float) -> void:
	if _ws:
		_poll_main_socket(delta)
	if _tcp:
		_poll_direct_host()


func _poll_main_socket(delta: float) -> void:
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_CONNECTING:
		_connect_timer -= delta
		if _connect_timer <= 0.0:
			_fail_connect()
		return
	if state == WebSocketPeer.STATE_OPEN:
		if not _ws_open:
			_ws_open = true
			_on_socket_open()
		while _ws and _ws.get_available_packet_count() > 0:
			var text := _ws.get_packet().get_string_from_utf8()
			var m = JSON.parse_string(text)
			if m is Dictionary:
				_handle(m)
		return
	if state == WebSocketPeer.STATE_CLOSED:
		var was_open := _ws_open
		_ws = null
		_ws_open = false
		if not was_open:
			_fail_connect()
		elif is_host:
			# Relay dropped but LAN players can stay.
			_in_room = _direct_peers.size() > 0
			room_code = ""
			for id in players.keys():
				if id != HOST_ID and id < FIRST_DIRECT_ID:
					_remove_player(id)
		else:
			_lost(_closing_reason if _closing_reason != "" else "Lost connection to the host.")


func _on_socket_open() -> void:
	if is_host:
		_send(_ws, { "t": "create", "name": my_name })
	elif mode == Mode.RELAY:
		_send(_ws, { "t": "join", "code": room_code, "name": my_name })
	else:
		_send(_ws, { "t": "join", "name": my_name })


func _fail_connect() -> void:
	var was_relay_host := is_host
	if _ws:
		_ws.close()
	_ws = null
	_ws_open = false
	if was_relay_host:
		# Relay unreachable: keep hosting on LAN if the listener is up.
		if _tcp:
			room_code = ""
			room_ready.emit("")
		else:
			leave()
			connection_failed.emit("Could not reach the online server, and the LAN port %d is busy." % direct_port)
		return
	var reason := "Could not reach the online server. Check your internet, or join by IP."
	if mode == Mode.DIRECT:
		reason = "Could not connect to that IP. Is the host running and on the same network?"
	leave()
	connection_failed.emit(reason)


func _lost(reason: String) -> void:
	var was_in_room := _in_room
	leave()
	if was_in_room:
		disconnected.emit(reason)
	else:
		connection_failed.emit(reason)


## Messages arriving on the main socket (relay protocol, also spoken by a direct host).
func _handle(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"created":
			room_code = str(m.code)
			my_id = int(m.id)
			_in_room = true
			room_ready.emit(room_code)
		"joined":
			my_id = int(m.id)
			room_code = str(m.get("code", ""))
			_in_room = true
			players = { my_id: my_name }
			for p in m.get("peers", []):
				players[int(p.id)] = str(p.name)
			joined_room.emit()
		"peer_joined":
			if is_host:
				if players.size() >= max_players():
					send_to(int(m.id), "_full")   # e.g. a LAN player took the last slot
				else:
					_add_player(int(m.id), str(m.name))
		"peer_left":
			if is_host:
				_remove_player(int(m.id))
		"host_left":
			_closing_reason = "The host left the game."
			_lost(_closing_reason)
		"error":
			_closing_reason = ""
			var reason := _error_text(str(m.get("code", "")))
			if is_host and _tcp:
				room_ready.emit("")      # LAN-only hosting still works
				_ws.close()
				_ws = null
				return
			leave()
			connection_failed.emit(reason)
		"msg":
			_deliver(int(m.get("from", HOST_ID)), m.get("d"))


func _deliver(from_id: int, d: Variant) -> void:
	if not d is Dictionary:
		return
	var kind := str(d.get("k", ""))
	var v = d.get("v")
	if kind == "_roster":
		_apply_roster(v)
		return
	if kind == "_full" and not is_host:
		_in_room = false
		_lost("That room is already full.")
		return
	message.emit(from_id, kind, v)


func _error_text(code: String) -> String:
	match code:
		"no_room": return "No room with that code. Check the letters with your friend."
		"full": return "That room is already full."
		"rate_limited": return "Too many attempts. Wait a minute and try again."
		"already_in_room": return "Already in a room."
	return "The server rejected the request (%s)." % code


# --- host: roster -------------------------------------------------------------

func _add_player(id: int, player_name: String) -> void:
	players[id] = player_name
	_in_room = true
	broadcast("_roster", _roster_payload())
	peer_joined.emit(id, player_name)


func _remove_player(id: int) -> void:
	if not players.has(id):
		return
	var n: String = players[id]
	players.erase(id)
	broadcast("_roster", _roster_payload())
	peer_left.emit(id, n)


func _roster_payload() -> Array:
	var out := []
	for id in players:
		out.append([id, players[id]])
	return out


func _apply_roster(list: Variant) -> void:
	if not list is Array:
		return
	var fresh := {}
	for e in list:
		fresh[int(e[0])] = str(e[1])
	var old := players
	players = fresh
	for id in fresh:
		if not old.has(id) and id != my_id:
			peer_joined.emit(id, fresh[id])
	for id in old:
		if not fresh.has(id):
			peer_left.emit(id, old[id])


func _relay_peer_count() -> int:
	var n := 0
	for id in players:
		if id != HOST_ID and id < FIRST_DIRECT_ID:
			n += 1
	return n


# --- host: direct LAN peers ---------------------------------------------------

func _poll_direct_host() -> void:
	while _tcp.is_connection_available():
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = 1 << 18
		ws.outbound_buffer_size = 1 << 18
		if ws.accept_stream(_tcp.take_connection()) == OK:
			_direct_pending.append(ws)
	for ws in _direct_pending.duplicate():
		ws.poll()
		var st: int = ws.get_ready_state()
		if st == WebSocketPeer.STATE_CLOSED:
			_direct_pending.erase(ws)
		elif st == WebSocketPeer.STATE_OPEN and ws.get_available_packet_count() > 0:
			var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			if m is Dictionary and m.get("t") == "join":
				_direct_pending.erase(ws)
				if players.size() >= max_players():
					_send(ws, { "t": "error", "code": "full" })
					ws.close()
					continue
				var id := _next_direct_id
				_next_direct_id += 1
				var nm := str(m.get("name", "")).strip_edges().left(16)
				if nm == "":
					nm = "Player %d" % (players.size() + 1)
				_direct_peers[id] = ws
				var peers := []
				for pid in players:
					peers.append({ "id": pid, "name": players[pid] })
				_send(ws, { "t": "joined", "code": room_code, "id": id, "host": HOST_ID, "peers": peers })
				_add_player(id, nm)
	for id in _direct_peers.keys():
		var ws: WebSocketPeer = _direct_peers[id]
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_direct_peers.erase(id)
			_remove_player(id)
			continue
		while ws.get_available_packet_count() > 0:
			var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			# Clients only ever talk to the host in this design.
			if m is Dictionary and m.get("t") == "msg":
				_deliver(id, m.get("d"))


func max_players() -> int:
	return 2


func _find_lan_addresses() -> PackedStringArray:
	var out: PackedStringArray = []
	for a in IP.get_local_addresses():
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		out.append(a)
	return out


# --- sending -----------------------------------------------------------------

func _client_send(obj: Dictionary) -> void:
	# A direct host understands the same {"t":"msg","to":..} format as the relay.
	if _ws and _ws_open:
		_send(_ws, obj)


func _send(ws: WebSocketPeer, obj: Dictionary) -> void:
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(obj))
