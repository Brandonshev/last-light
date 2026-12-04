extends Node3D
## One planet visit, shared by both players.
##
## HOST owns the truth: player positions (from inputs), node health, backpacks,
## the shared bank, built tiles and the Expedition (tide, shared oxygen, suits).
## It sends events ("hit", "deposit", "caught", ...) plus a 20 Hz snapshot.
## CLIENTS predict their own movement, interpolate everyone else and play every
## event's effects, so both screens show the same world.

const SPEED := 5.0
const SEND_RATE := 20.0
const HARVEST_RANGE := 1.35
const SWING_TIME := 0.45
const DEPOSIT_RANGE := 1.6
const DEPOSIT_INTERVAL := 0.1
const BUILD_RANGE := 1.5
const BUILD_TIME := 1.0
const CAM_OFFSET := Vector3(0, 10.5, 8.0)

var planet_id := "earth"
var world: PlanetWorld
var expedition: Expedition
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
var _last_hold := false
var _camera: Camera3D
var _stockpile_anchor: Node3D
var _was_suffocating := false


func _ready() -> void:
	world = PlanetWorld.new()
	world.name = "World"
	add_child(world)
	world.setup(Planets.get_def(planet_id))
	expedition = Expedition.new()
	expedition.name = "Expedition"
	add_child(expedition)
	expedition.setup(self, world)
	_stockpile_anchor = Node3D.new()
	_stockpile_anchor.position = world.stockpile_pos + Vector3(0, -0.4, 0)
	world.add_child(_stockpile_anchor)
	_camera = Camera3D.new()
	_camera.fov = 45
	add_child(_camera)
	hud = Hud.new()
	add_child(hud)
	hud.next_pressed.connect(_on_next_pressed)
	hud.menu_pressed.connect(func(): Game.return_to_menu(""))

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
	on_phase_changed(expedition.phase)
	_refresh_hud()
	var me: Node3D = avatars.get(Net.my_id)
	if me:
		_camera.position = me.position + CAM_OFFSET
		_camera.look_at(me.position)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ESCAPE:
			Game.return_to_menu("You left the game.")
		KEY_F9:
			# Debug builds only: push the tide 20 s forward.
			if OS.is_debug_build():
				_debug("tide")
		KEY_F10:
			if OS.is_debug_build():
				_debug("oxygen")


func _debug(what: String) -> void:
	if Net.is_host:
		_host_debug(what)
	else:
		Net.send_to_host("debug", what)


func _host_debug(what: String) -> void:
	if not OS.is_debug_build():
		return
	match what:
		"tide":
			if expedition.phase == Expedition.Phase.LANDED:
				expedition._start()
			expedition.elapsed += 20.0
			hud.toast("[debug] tide +20 s")
		"oxygen":
			expedition.oxygen = 5.0
			hud.toast("[debug] oxygen set to 5%")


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


func _read_hold() -> bool:
	if Game.debug_hold:
		return true
	return get_window().has_focus() and (Input.is_physical_key_pressed(KEY_E) or Input.is_physical_key_pressed(KEY_SPACE))


func _move(p: Vector3, dir: Vector2, delta: float) -> Vector3:
	var np := world.try_move(p, Vector3(dir.x, 0, dir.y) * SPEED * delta)
	np.y = world.surface_y(np)
	return np


func _physics_process(delta: float) -> void:
	_time += delta
	var input := _read_input()
	var hold := _read_hold()
	if expedition.is_dead(Net.my_id) or expedition.is_over():
		input = Vector2.ZERO
	_send_accum += delta
	var tick := _send_accum >= 1.0 / SEND_RATE
	if tick:
		_send_accum = 0.0
	if Net.is_host:
		_inputs[Net.my_id] = input
		expedition.holding[Net.my_id] = hold
		for id in avatars:
			if expedition.is_dead(id) or expedition.is_over():
				continue
			targets[id] = _move(targets.get(id, avatars[id].position), _inputs.get(id, Vector2.ZERO), delta)
		if not expedition.is_over():
			_host_harvest(delta)
			_host_deposit(delta)
			_host_build(delta)
		_host_regrow()
		expedition.tick(delta, avatars.keys())
		if tick:
			_broadcast_state()
	else:
		var me: Avatar = avatars.get(Net.my_id)
		if me and not expedition.is_dead(Net.my_id):
			var p := _move(Vector3(me.position.x, world.surface_y(me.position), me.position.z), input, delta)
			me.position.x = p.x
			me.position.z = p.z
		if tick and (input != _last_input or input != Vector2.ZERO or hold != _last_hold):
			Net.send_to_host("input", [snappedf(input.x, 0.01), snappedf(input.y, 0.01), 1 if hold else 0])
			_last_input = input
			_last_hold = hold


func _process(delta: float) -> void:
	var k := 1.0 - exp(-12.0 * delta)
	for id in avatars:
		var a: Avatar = avatars[id]
		a.visible = not expedition.is_dead(id)
		if not targets.has(id):
			continue
		var t: Vector3 = targets[id]
		if Net.is_host:
			a.position.x = t.x
			a.position.z = t.z
		elif id == Net.my_id:
			var err := Vector2(a.position.x - t.x, a.position.z - t.z).length()
			if err > 2.5 or expedition.is_dead(id):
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
	_update_expedition_hud()


# ============================================================== host rules

func _host_harvest(delta: float) -> void:
	for id in avatars:
		_swing_cd[id] = _swing_cd.get(id, 0.0) - delta
		if _swing_cd[id] > 0.0 or expedition.is_dead(id):
			continue
		var pack: Array = Game.packs.get(id, [])
		if pack.size() >= Game.pack_capacity:
			continue
		var n := _nearest_node(targets[id], HARVEST_RANGE)
		if n.is_empty():
			continue
		_swing_cd[id] = SWING_TIME
		expedition.harvesting[id] = SWING_TIME + 0.2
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
		if pack.is_empty() or expedition.is_dead(id) or flat_dist(targets[id], world.stockpile_pos) > DEPOSIT_RANGE:
			_deposit_cd[id] = 0.15
			continue
		_deposit_cd[id] = _deposit_cd.get(id, 0.0) - delta
		if _deposit_cd[id] > 0.0:
			continue
		_deposit_cd[id] = DEPOSIT_INTERVAL
		var res: String = pack.pop_back()
		Game.bank[res] = Game.bank.get(res, 0) + 1
		expedition.record_collected(res)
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
			if not expedition.is_dead(id) and flat_dist(targets[id], Hex.to_world(c)) < BUILD_RANGE and _inputs.get(id, Vector2.ZERO).length() < 0.1:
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
		if not n.alive or n.locked or world.is_flooded(n.cell):
			continue
		var d := flat_dist(p, n.pos)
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
	Net.broadcast("state", { "p": pos, "b": bp, "x": expedition.pack_state() })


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
	var cans := []
	for c in expedition.canisters:
		if not c.taken:
			cans.append([c.id, c.cell.x, c.cell.y])
	Net.send_to(to_id, "snapshot", { "nodes": nodes, "built": built, "bank": Game.bank, "packs": packs,
		"canisters": cans, "results": expedition.results })


func _on_next_pressed() -> void:
	if Net.is_host:
		Net.broadcast("restart")
		_apply_restart()


# ============================================================== events (both sides)

func _on_message(from_id: int, kind: String, data: Variant) -> void:
	if Net.is_host:
		match kind:
			"input":
				if data is Array and data.size() >= 2:
					_inputs[from_id] = Vector2(float(data[0]), float(data[1])).limit_length(1.0)
					expedition.holding[from_id] = data.size() > 2 and int(data[2]) == 1
			"hello":
				_ensure_avatar(from_id)
				_send_snapshot(from_id)
			"debug":
				_host_debug(str(data))
		return
	match kind:
		"state": _apply_state(data)
		"snapshot": _apply_snapshot(data)
		"hit": _apply_hit(data)
		"deposit": _apply_deposit(data)
		"built": _apply_built(data)
		"regrow": _apply_regrow(int(data))
		"canisters": expedition.apply_canisters(data)
		"canister": expedition.apply_canister(data)
		"caught": apply_caught(data)
		"respawn": apply_respawn(data)
		"results": apply_results(data)
		"restart": _apply_restart()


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
	if data.has("x"):
		expedition.unpack_state(data.x)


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
	expedition.apply_canisters(data.get("canisters", []))
	if not data.get("results", {}).is_empty():
		apply_results(data.results)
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
	Audio.play({ "wood": "chop", "stone": "mine", "scrap": "scrap" }.get(res, "chop"), -6.0 if pid != Net.my_id else 0.0)
	if a:
		a.face_towards(n.pos)
		a.swing(res)
		var info: Dictionary = Planets.RESOURCES[res]
		Fx.fly_pickup(world, info.model, n.pos + Vector3(0, 0.7, 0), a, func():
			if is_instance_valid(a):
				a.set_pack(Game.packs.get(pid, []))
				Fx.float_text(world, a.position + Vector3(0, 2.2, 0), "+1 " + info.name, info.color.lightened(0.3))
			if pid == Net.my_id:
				Audio.play("pickup", -4.0)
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
			Audio.play("deposit", -6.0)
			hud.pulse_bank(res))
	_refresh_hud()


func _apply_built(msg: Array) -> void:
	var c := Vector2i(int(msg[0]), int(msg[1]))
	Game.set_bank(msg[2])
	_build_progress.erase(c)
	world.build_tile(c)
	Audio.play("build")
	Fx.float_text(world, Hex.to_world(c, world.tiles[c].level) + Vector3(0, 1.5, 0), "Land raised!", Color(0.6, 1, 0.6), 64)
	hud.toast("New land rose from the sea")
	_refresh_hud()


func _apply_regrow(node_id: int) -> void:
	var n: Dictionary = world.nodes[node_id]
	n.alive = true
	n.hp = n.max_hp
	world.node_set_alive(node_id, true)


func apply_caught(msg: Array) -> void:
	var pid := int(msg[0])
	var reason: String = msg[1]
	var lost: Array = msg[2]
	Game.packs[pid] = []
	expedition.dead[pid] = Expedition.RESPAWN_TIME
	var a: Avatar = avatars.get(pid)
	if a:
		a.set_pack([])
		var liquid_col: Color = world.def.liquid_color
		Fx.burst(world, a.position + Vector3(0, 0.5, 0), liquid_col.lightened(0.3), 30, 1.6)
		var what := "the tide" if reason == "tide" else "lack of oxygen"
		var name: String = Net.players.get(pid, "Player")
		Fx.float_text(world, a.position + Vector3(0, 2.0, 0), "Lost %d items!" % lost.size() if lost.size() > 0 else "Caught!", Color(1, 0.5, 0.4), 60)
		hud.toast("%s was caught by %s%s" % [name, what, (" and lost %d items" % lost.size()) if lost.size() > 0 else ""])
	Audio.play("splash" if reason == "tide" else "caught")
	if pid == Net.my_id:
		hud.flash(Color(0.2, 0.5, 1.0, 0.5) if reason == "tide" else Color(0.8, 0.2, 0.2, 0.5))
	_refresh_hud()


func apply_respawn(msg: Array) -> void:
	var pid := int(msg[0])
	expedition.dead.erase(pid)
	var p := _spawn_point(pid)
	targets[pid] = p
	var a: Avatar = avatars.get(pid)
	if a:
		a.position = p
		Fx.burst(world, p + Vector3(0, 0.5, 0), Color(1, 0.9, 0.5), 16, 0.8)


func apply_results(r: Dictionary) -> void:
	var success: bool = r.get("success", false)
	expedition.results = r
	var end_phase := Expedition.Phase.LAUNCHED if success else Expedition.Phase.LOST
	if expedition.phase != end_phase:
		expedition.phase = end_phase
		on_phase_changed(end_phase)
	Game.set_bank(r.get("bank", {}))
	for id in Game.packs:
		Game.packs[id] = []
	for id in avatars:
		avatars[id].set_pack([])
	if success:
		world.play_launch()
		Audio.play("launch")
	else:
		Audio.play("caught")
	Audio.set_siren(false)
	hud.show_results(r, Net.is_host)
	_refresh_hud()


func _apply_restart() -> void:
	expedition.reset()
	hud.hide_results()
	for id in avatars:
		var p := _spawn_point(id)
		targets[id] = p
		avatars[id].position = p
	_refresh_hud()


func on_phase_changed(p: int) -> void:
	hud.set_phase(Expedition.PHASE_TEXT[p], p)
	Audio.set_siren(p == Expedition.Phase.EVACUATE)
	match p:
		Expedition.Phase.EXPLORING:
			hud.toast("Expedition started - the tide will rise")
		Expedition.Phase.RISING:
			hud.toast("The tide is rising!")
			Audio.play("warn")
		Expedition.Phase.EVACUATE:
			hud.toast("EVACUATE - the pad route is about to flood!")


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
	expedition.health.erase(id)
	expedition.dead.erase(id)
	expedition.holding.erase(id)
	# Their backpack is lost with them; the shared bank is safe.
	Game.packs.erase(id)
	hud.toast("%s left - the room stays open for them" % player_name)
	_refresh_hud()


func _spawn_point(id: int) -> Vector3:
	var ids := Net.players.keys()
	ids.sort()
	var index := maxi(0, ids.find(id))
	var around := Hex.neighbors(world.pad_cell)
	var c: Vector2i = around[(4 + index * 2) % around.size()]
	if world.walk_level(c) < 0:
		c = world.pad_cell
	return world.cell_center(c)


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
	a.position = _spawn_point(id)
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


func _update_expedition_hud() -> void:
	var e := expedition
	hud.set_oxygen(e.oxygen)
	var my_cell_level := -1
	var me: Avatar = avatars.get(Net.my_id)
	if me:
		var t = world.tiles.get(world.cell_at(me.position))
		my_cell_level = t.level if t else -1
	hud.set_tide(world.liquid_level, world.pad_level(), my_cell_level, e.time_left() if e.is_running() else (-2.0 if e.is_over() else -1.0))
	hud.set_health(e.health.get(Net.my_id, 100.0), e.dead.get(Net.my_id, -1.0) if e.is_dead(Net.my_id) else -1.0)
	var danger := 0.0
	if e.phase == Expedition.Phase.EVACUATE:
		danger = 1.0
	elif e.is_running() and me and world.liquid_level > my_cell_level - 1.0 and my_cell_level >= 0:
		danger = 0.5    # water is one level below your feet
	hud.set_danger(danger)
	(world.liquid.material_override as ShaderMaterial).set_shader_parameter("danger", danger)
	var suffocating := e.oxygen <= 0.0 and e.is_running()
	if suffocating and not _was_suffocating:
		hud.toast("Shared oxygen is EMPTY - suits are failing! Back to the pad")
		Audio.play("error")
	_was_suffocating = suffocating
	hud.update_hint(_hint_text())
	# Launch prompt.
	var on_pad := 0
	for id in avatars:
		if not e.is_dead(id) and world.on_pad(avatars[id].position):
			on_pad += 1
	if e.is_running() and me and world.on_pad(me.position):
		hud.set_launch("Hold E to launch  (%d/%d crew on the pad)" % [on_pad, avatars.size()], e.launch_progress)
	else:
		hud.set_launch("", 0.0)


func _hint_text() -> String:
	var me: Avatar = avatars.get(Net.my_id)
	if me == null:
		return ""
	var e := expedition
	if e.is_dead(Net.my_id):
		return "Respawning at the ship..."
	var pack: Array = Game.packs.get(Net.my_id, [])
	if flat_dist(me.position, world.stockpile_pos) < DEPOSIT_RANGE:
		return "Unloading into the shared bank..." if pack.size() > 0 else "Stockpile: unload here to bank materials safely"
	for c in world.expansion_cells:
		var t: Dictionary = world.tiles[c]
		if not t.built and not world.is_flooded(c) and flat_dist(me.position, Hex.to_world(c)) < BUILD_RANGE + 0.3:
			if Game.can_afford(t.cost):
				return "Stand still to raise this land (%s)" % PlanetWorld.cost_text(t.cost).trim_prefix("Build: ")
			return "Not enough in the bank: %s" % PlanetWorld.cost_text(t.cost).trim_prefix("Build: ")
	if pack.size() >= Game.pack_capacity:
		return "Backpack full! Bank it at the Stockpile or launch"
	if e.phase == Expedition.Phase.LANDED and world.on_pad(me.position):
		return "Gold rings = rich nodes on low ground. Grab O2 canisters to refill the shared tank"
	return ""


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
