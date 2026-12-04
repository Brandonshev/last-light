extends Node3D
## One planet visit, shared by both players.
##
## HOST owns the truth: player positions (from inputs), node health, backpacks,
## the shared bank and which tiles are built. It sends events ("hit", "deposit",
## "built", "regrow") plus a 20 Hz position snapshot. CLIENTS predict their own
## movement, interpolate everyone else and play every event's effects, so both
## screens show the same world.

const SPEED := 5.0
const SEND_RATE := 20.0
const HARVEST_RANGE := 1.35
const SWING_TIME := 0.45
const DEPOSIT_RANGE := 2.0
const DEPOSIT_INTERVAL := 0.1
const BUILD_RANGE := 1.5
const BUILD_TIME := 1.0
const CAM_OFFSET := Vector3(0, 10.5, 8.0)

var planet_id := "earth"
var world: PlanetWorld
var hud: Hud
var avatars := {}            ## id -> Avatar
var targets := {}            ## id -> Vector3 authoritative position
var _inputs := {}            ## host: id -> Vector2
var _swing_cd := {}          ## host: id -> seconds
var _deposit_cd := {}        ## host: id -> seconds
var _build_progress := {}    ## cell -> 0..1 (host computes, clients mirror)
var _time := 0.0
var _send_accum := 0.0
var _last_input := Vector2.ZERO
var _camera: Camera3D
var _stockpile_anchor: Node3D


func _ready() -> void:
	world = PlanetWorld.new()
	world.name = "World"
	add_child(world)
	world.setup(Planets.get_def(planet_id))
	_stockpile_anchor = Node3D.new()
	_stockpile_anchor.position = world.stockpile_pos + Vector3(0, -0.4, 0)
	world.add_child(_stockpile_anchor)
	_camera = Camera3D.new()
	_camera.fov = 45
	add_child(_camera)
	hud = Hud.new()
	add_child(hud)

	Net.message.connect(_on_message)
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	Net.disconnected.connect(func(reason): Game.return_to_menu(reason))

	if not Net.is_online() and Net.players.is_empty():
		# Scene started directly from the editor (F6): solo host.
		Net.is_host = true
		Net.my_id = Net.HOST_ID
		Net.players = { Net.HOST_ID: "Player 1" }
	for id in Net.players:
		_ensure_avatar(id)
	if Net.is_host:
		for id in Net.players:
			Game.packs[id] = Game.packs.get(id, [])
	else:
		Net.send_to_host("hello")     # ask for the full world state
	_refresh_hud()
	var me: Node3D = avatars.get(Net.my_id)
	if me:
		_camera.position = me.position + CAM_OFFSET
		_camera.look_at(me.position)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Game.return_to_menu("You left the game.")


# ============================================================== input & movement

func _read_input() -> Vector2:
	if Game.debug_input != null:
		return Game.debug_input
	if not get_window().has_focus():
		return Vector2.ZERO
	var v := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	return v.normalized() if v.length() > 1.0 else v


func _move(p: Vector3, dir: Vector2, delta: float) -> Vector3:
	var np := world.try_move(p, Vector3(dir.x, 0, dir.y) * SPEED * delta)
	np.y = world.surface_y(np)
	return np


func _physics_process(delta: float) -> void:
	_time += delta
	var input := _read_input()
	_send_accum += delta
	var tick := _send_accum >= 1.0 / SEND_RATE
	if tick:
		_send_accum = 0.0
	if Net.is_host:
		_inputs[Net.my_id] = input
		for id in avatars:
			targets[id] = _move(targets.get(id, avatars[id].position), _inputs.get(id, Vector2.ZERO), delta)
		_host_harvest(delta)
		_host_deposit(delta)
		_host_build(delta)
		_host_regrow()
		if tick:
			_broadcast_state()
	else:
		var me: Avatar = avatars.get(Net.my_id)
		if me:
			var p := _move(Vector3(me.position.x, world.surface_y(me.position), me.position.z), input, delta)
			me.position.x = p.x
			me.position.z = p.z
		if tick and (input != _last_input or input != Vector2.ZERO):
			Net.send_to_host("input", [snappedf(input.x, 0.01), snappedf(input.y, 0.01)])
			_last_input = input


func _process(delta: float) -> void:
	var k := 1.0 - exp(-12.0 * delta)
	for id in avatars:
		var a: Avatar = avatars[id]
		if not targets.has(id):
			continue
		var t: Vector3 = targets[id]
		if Net.is_host:
			a.position.x = t.x
			a.position.z = t.z
		elif id == Net.my_id:
			var err := Vector2(a.position.x - t.x, a.position.z - t.z).length()
			if err > 2.5:
				a.position = t
			elif _last_input == Vector2.ZERO and err > 0.02:
				var p := a.position.lerp(t, 1.0 - exp(-4.0 * delta))
				a.position.x = p.x
				a.position.z = p.z
		else:
			var p := a.position.lerp(t, k)
			a.position.x = p.x
			a.position.z = p.z
		# Smooth vertical so stepping up a level looks like a hop, not a teleport.
		a.position.y = lerpf(a.position.y, world.surface_y(a.position), 1.0 - exp(-16.0 * delta))
	var me: Node3D = avatars.get(Net.my_id)
	if me:
		_camera.position = _camera.position.lerp(me.position + CAM_OFFSET, 1.0 - exp(-5.0 * delta))
		_camera.look_at(_camera.position - CAM_OFFSET + Vector3(0, 0.6, 0))
	_update_ghosts()
	hud.update_hint(_hint_text())


# ============================================================== host rules

func _host_harvest(delta: float) -> void:
	for id in avatars:
		_swing_cd[id] = _swing_cd.get(id, 0.0) - delta
		if _swing_cd[id] > 0.0:
			continue
		var pack: Array = Game.packs.get(id, [])
		if pack.size() >= Game.pack_capacity:
			continue
		var n := _nearest_node(targets[id], HARVEST_RANGE)
		if n.is_empty():
			continue
		_swing_cd[id] = SWING_TIME
		n.hp -= 1
		pack.append(n.resource)
		Game.packs[id] = pack
		if n.hp <= 0:
			n.alive = false
			n.regrow_at = _time + n.regrow
		var msg := [n.id, id, n.hp, pack]
		Net.broadcast("hit", msg)
		_apply_hit(msg)


func _host_deposit(delta: float) -> void:
	for id in avatars:
		var pack: Array = Game.packs.get(id, [])
		if pack.is_empty() or _flat_dist(targets[id], world.stockpile_pos) > DEPOSIT_RANGE:
			_deposit_cd[id] = 0.15
			continue
		_deposit_cd[id] = _deposit_cd.get(id, 0.0) - delta
		if _deposit_cd[id] > 0.0:
			continue
		_deposit_cd[id] = DEPOSIT_INTERVAL
		var res: String = pack.pop_back()
		Game.bank[res] = Game.bank.get(res, 0) + 1
		var msg := [id, res, Game.bank, pack]
		Net.broadcast("deposit", msg)
		_apply_deposit(msg)


func _host_build(delta: float) -> void:
	for c in world.expansion_cells:
		var t: Dictionary = world.tiles[c]
		if t.built:
			continue
		var standing := false
		for id in avatars:
			if _flat_dist(targets[id], Hex.to_world(c)) < BUILD_RANGE and _inputs.get(id, Vector2.ZERO).length() < 0.1:
				standing = true
		var prog: float = _build_progress.get(c, 0.0)
		if standing and Game.can_afford(t.cost):
			prog += delta / BUILD_TIME
		else:
			prog = maxf(0.0, prog - delta * 2.0)
		if prog >= 1.0:
			Game.spend(t.cost)
			_build_progress.erase(c)
			var msg := [c.x, c.y, Game.bank]
			Net.broadcast("built", msg)
			_apply_built(msg)
		elif prog > 0.0:
			_build_progress[c] = prog
		else:
			_build_progress.erase(c)


func _host_regrow() -> void:
	for n in world.nodes:
		if not n.alive and _time >= n.get("regrow_at", INF):
			n.alive = true
			n.hp = n.max_hp
			Net.broadcast("regrow", n.id)
			_apply_regrow(n.id)


func _nearest_node(p: Vector3, max_dist: float) -> Dictionary:
	var best := {}
	var best_d := max_dist
	for n in world.nodes:
		if not n.alive or n.locked:
			continue
		var d := _flat_dist(p, n.pos)
		if d < best_d:
			best_d = d
			best = n
	return best


func _broadcast_state() -> void:
	var pos := []
	for id in targets:
		var p: Vector3 = targets[id]
		pos.append([id, snappedf(p.x, 0.01), snappedf(p.z, 0.01)])
	var bp := []
	for c in _build_progress:
		bp.append([c.x, c.y, snappedf(_build_progress[c], 0.01)])
	Net.broadcast("state", { "p": pos, "b": bp })


func _send_snapshot(to_id: int) -> void:
	var nodes := []
	for n in world.nodes:
		nodes.append([n.id, n.hp, n.alive])
	var built := []
	for c in world.expansion_cells:
		if world.tiles[c].built:
			built.append([c.x, c.y])
	var packs := []
	for id in Game.packs:
		packs.append([id, Game.packs[id]])
	Net.send_to(to_id, "snapshot", { "nodes": nodes, "built": built, "bank": Game.bank, "packs": packs })


# ============================================================== events (both sides)

func _on_message(from_id: int, kind: String, data: Variant) -> void:
	match kind:
		"input":
			if Net.is_host and data is Array and data.size() == 2:
				_inputs[from_id] = Vector2(float(data[0]), float(data[1])).limit_length(1.0)
		"hello":
			if Net.is_host:
				_ensure_avatar(from_id)
				_send_snapshot(from_id)
		"state":
			if not Net.is_host:
				_apply_state(data)
		"snapshot":
			if not Net.is_host:
				_apply_snapshot(data)
		"hit":
			if not Net.is_host:
				_apply_hit(data)
		"deposit":
			if not Net.is_host:
				_apply_deposit(data)
		"built":
			if not Net.is_host:
				_apply_built(data)
		"regrow":
			if not Net.is_host:
				_apply_regrow(int(data))


func _apply_state(data: Dictionary) -> void:
	for e in data.get("p", []):
		var id := int(e[0])
		_ensure_avatar(id)
		var first := not targets.has(id)
		var p := Vector3(float(e[1]), 0, float(e[2]))
		p.y = world.surface_y(p)
		targets[id] = p
		if first:
			avatars[id].position = p
	_build_progress.clear()
	for e in data.get("b", []):
		_build_progress[Vector2i(int(e[0]), int(e[1]))] = float(e[2])


func _apply_snapshot(data: Dictionary) -> void:
	for e in data.get("nodes", []):
		var n: Dictionary = world.nodes[int(e[0])]
		n.hp = int(e[1])
		if n.alive != bool(e[2]):
			world.node_set_alive(n.id, bool(e[2]), false)
	for e in data.get("built", []):
		world.build_tile(Vector2i(int(e[0]), int(e[1])))
	Game.set_bank(data.get("bank", {}))
	for e in data.get("packs", []):
		Game.packs[int(e[0])] = e[1]
		if avatars.has(int(e[0])):
			avatars[int(e[0])].set_pack(e[1])
	_refresh_hud()


func _apply_hit(msg: Array) -> void:
	var node_id := int(msg[0])
	var pid := int(msg[1])
	var hp := int(msg[2])
	var pack: Array = msg[3]
	var n: Dictionary = world.nodes[node_id]
	n.hp = hp
	Game.packs[pid] = pack
	world.node_hit_fx(node_id)
	var a: Avatar = avatars.get(pid)
	var res: String = n.resource
	if a:
		a.face_towards(n.pos)
		a.swing(res)
		var info: Dictionary = Planets.RESOURCES[res]
		Fx.fly_pickup(world, info.model, n.pos + Vector3(0, 0.7, 0), a, func():
			if is_instance_valid(a):
				a.set_pack(Game.packs.get(pid, []))
				Fx.float_text(world, a.position + Vector3(0, 2.2, 0), "+1 " + info.name, info.color.lightened(0.3))
			if pid == Net.my_id:
				_refresh_hud())
	if hp <= 0:
		world.node_set_alive(node_id, false)
		n.alive = false


func _apply_deposit(msg: Array) -> void:
	var pid := int(msg[0])
	var res: String = msg[1]
	Game.set_bank(msg[2])
	Game.packs[pid] = msg[3]
	var a: Avatar = avatars.get(pid)
	var info: Dictionary = Planets.RESOURCES[res]
	if a:
		a.set_pack(msg[3])
		Fx.fly_pickup(world, info.model, a.position + Vector3(0, 1.0, 0), _stockpile_anchor, func():
			Fx.float_text(world, world.stockpile_pos + Vector3(0, 1.8, 0), "+1 " + info.name, info.color.lightened(0.3), 44)
			hud.pulse_bank(res))
	_refresh_hud()


func _apply_built(msg: Array) -> void:
	var c := Vector2i(int(msg[0]), int(msg[1]))
	Game.set_bank(msg[2])
	_build_progress.erase(c)
	world.build_tile(c)
	Fx.float_text(world, Hex.to_world(c, world.tiles[c].level) + Vector3(0, 1.5, 0), "Land raised!", Color(0.6, 1, 0.6), 64)
	hud.toast("New land rose from the sea")
	_refresh_hud()


func _apply_regrow(node_id: int) -> void:
	var n: Dictionary = world.nodes[node_id]
	n.alive = true
	n.hp = n.max_hp
	world.node_set_alive(node_id, true)


# ============================================================== players

func _on_peer_joined(id: int, player_name: String) -> void:
	_ensure_avatar(id)
	hud.toast("%s joined" % player_name)
	if Net.is_host:
		Game.packs[id] = Game.packs.get(id, [])
		Net.send_to(id, "start")       # late joiner: bring them straight in


func _on_peer_left(id: int, player_name: String) -> void:
	if avatars.has(id):
		avatars[id].queue_free()
		avatars.erase(id)
	targets.erase(id)
	_inputs.erase(id)
	# Their backpack is lost with them; the shared bank is safe.
	Game.packs.erase(id)
	hud.toast("%s left - the room stays open for them" % player_name)
	_refresh_hud()


func _ensure_avatar(id: int) -> void:
	if avatars.has(id):
		return
	var ids := Net.players.keys()
	ids.sort()
	var index := maxi(0, ids.find(id))
	var a := Avatar.new()
	a.name = "Player%d" % id
	world.add_child(a)
	a.setup(id, Net.players.get(id, "Player"), index, id == Net.my_id)
	var spawn_cells := Hex.neighbors(world.base_cell)
	var c: Vector2i = spawn_cells[(index * 3) % spawn_cells.size()]
	if world.walk_level(c) < 0:
		c = world.base_cell
	a.position = world.cell_center(c)
	avatars[id] = a
	if Net.is_host:
		targets[id] = a.position
	a.set_pack(Game.packs.get(id, []))


# ============================================================== HUD helpers

func _refresh_hud() -> void:
	hud.set_bank(Game.bank)
	hud.set_pack(Game.packs.get(Net.my_id, []), Game.pack_capacity)
	hud.set_room(Net.room_code, Net.players.size())


func _update_ghosts() -> void:
	for c in world.expansion_cells:
		var t: Dictionary = world.tiles[c]
		if not t.built:
			world.set_ghost_state(c, Game.can_afford(t.cost), _build_progress.get(c, 0.0))


func _hint_text() -> String:
	var me: Avatar = avatars.get(Net.my_id)
	if me == null:
		return ""
	var pack: Array = Game.packs.get(Net.my_id, [])
	if _flat_dist(me.position, world.stockpile_pos) < DEPOSIT_RANGE:
		return "Unloading into the shared bank..." if pack.size() > 0 else "Stockpile: bring materials here"
	for c in world.expansion_cells:
		var t: Dictionary = world.tiles[c]
		if not t.built and _flat_dist(me.position, Hex.to_world(c)) < BUILD_RANGE + 0.3:
			if Game.can_afford(t.cost):
				return "Stand still to raise this land (%s)" % PlanetWorld.cost_text(t.cost).trim_prefix("Build: ")
			return "Not enough in the bank: %s" % PlanetWorld.cost_text(t.cost).trim_prefix("Build: ")
	if pack.size() >= Game.pack_capacity:
		return "Backpack full! Carry it to the Stockpile"
	return ""


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
