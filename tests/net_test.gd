extends SceneTree
## Headless network test: two Net instances in one process.
## Run:  godot --headless --path . --script res://tests/net_test.gd -- --relay=ws://127.0.0.1:8790

const NetScript := preload("res://scripts/autoload/net.gd")

var fails := 0
var log := []


func _initialize() -> void:
	_run()


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		fails += 1


func make_net() -> Node:
	var n: Node = NetScript.new()
	root.add_child(n)
	n.message.connect(func(f, k, d): log.append([n, "msg", f, k, d]))
	n.room_ready.connect(func(c): log.append([n, "room_ready", c]))
	n.joined_room.connect(func(): log.append([n, "joined"]))
	n.connection_failed.connect(func(r): log.append([n, "failed", r]))
	n.disconnected.connect(func(r): log.append([n, "disconnected", r]))
	n.peer_joined.connect(func(i, nm): log.append([n, "peer_joined", i, nm]))
	n.peer_left.connect(func(i, nm): log.append([n, "peer_left", i, nm]))
	return n


func wait_for(n: Node, ev: String, timeout := 8.0) -> Array:
	var t := 0.0
	while t < timeout:
		for e in log:
			if e[0] == n and e[1] == ev:
				log.erase(e)
				return e
		await process_frame
		t += get_root().get_process_delta_time() if get_root().get_process_delta_time() > 0 else 0.016
	return []


func _run() -> void:
	await process_frame
	# ---------- relay ----------
	var a := make_net()
	var b := make_net()
	a.host_game("Alpha")
	var e := await wait_for(a, "room_ready")
	var code: String = e[2] if e else ""
	check(code.length() == 4, "relay: host gets room code " + code)

	b.join_game("QQQQ" if code != "QQQQ" else "WWWW", "Beta")
	e = await wait_for(b, "failed")
	check(e and "No room" in e[2], "relay: wrong code -> clear error")

	b.join_game(code, "Beta")
	check(not (await wait_for(b, "joined")).is_empty(), "relay: client joins by code")
	e = await wait_for(a, "peer_joined")
	check(e and e[3] == "Beta", "relay: host sees Beta join")
	await create_timer(0.3).timeout
	check(b.players.size() == 2 and b.players.get(1) == "Alpha", "relay: client roster has host")

	b.send_to_host("input", [1, 0])
	e = await wait_for(a, "msg")
	print("  got: ", e.slice(2) if e else e); check(e and e[3] == "input" and Vector2(e[4][0], e[4][1]) == Vector2(1, 0), "relay: client -> host message")
	a.broadcast("state", [[1, 2.5, 3.0]])
	e = await wait_for(b, "msg")
	check(e and e[3] == "state", "relay: host -> client broadcast")

	var c := make_net()
	c.join_game(code, "Gamma")
	e = await wait_for(c, "failed")
	check(e and "full" in e[2], "relay: third player -> room full")

	b.leave()
	e = await wait_for(a, "peer_left")
	check(e and e[2] == b.my_id or e and e[3] == "Beta", "relay: host notified when client leaves")

	b.join_game(code, "Beta")
	await wait_for(b, "joined")
	await wait_for(a, "peer_joined")
	a.leave()
	e = await wait_for(b, "disconnected")
	check(e and "host left" in e[2], "relay: client told host left")

	# ---------- relay unreachable ----------
	var bad := make_net()
	bad.relay_url = "ws://127.0.0.1:1"
	bad.join_game("ABCD", "X")
	e = await wait_for(bad, "failed")
	check(e and "Could not reach" in e[2], "unreachable relay -> clear error")

	# ---------- direct IP (LAN) ----------
	var h := make_net()
	h.relay_url = "ws://127.0.0.1:1"      # relay down: host falls back to LAN only
	h.host_game("Hosty")
	e = await wait_for(h, "room_ready")
	check(e and e[2] == "", "direct: host falls back to LAN when relay is down")
	var j := make_net()
	j.join_game("127.0.0.1", "Joiny")
	check(not (await wait_for(j, "joined")).is_empty(), "direct: client joins by IP")
	e = await wait_for(h, "peer_joined")
	check(e and e[3] == "Joiny", "direct: host sees client")
	j.send_to_host("input", [0, 1])
	e = await wait_for(h, "msg")
	check(e and e[3] == "input", "direct: client -> host message")
	h.broadcast("state", [[1, 0, 0]])
	e = await wait_for(j, "msg")
	check(e and e[3] == "state", "direct: host -> client broadcast")
	j.leave()
	check(not (await wait_for(h, "peer_left")).is_empty(), "direct: host notified on leave")
	j.join_game("127.0.0.1", "Joiny")
	await wait_for(j, "joined")
	h.leave()
	check(not (await wait_for(j, "disconnected")).is_empty(), "direct: client notified when host quits")

	print("RESULT: %s (%d failures)" % ["ALL PASS" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)
