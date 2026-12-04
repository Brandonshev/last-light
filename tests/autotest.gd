extends Node
## Debug-only end-to-end driver for two real game windows.
##   host:   godot --path . -- --autotest=host [--relay=ws://...]
##   client: godot --path . -- --autotest=join            (relay code read from the host's file)
##           godot --path . -- --autotest=join:127.0.0.1  (direct IP)
## Host bot: chops trees until it has 5 wood, banks it, then raises the cheapest tile.
## Client bot: mines a rock, banks the stone. Both then write user://autotest_<role>.txt
## (bank, packs, nodes, built tiles as seen on THEIR screen) and a screenshot.

var role := ""
var target := ""
var _t := 0.0
var _joined := false
var _state := "wait"
var _state_t := 0.0
var _goal_cell := Vector2i.ZERO
var _goal_node := -1
var _ghost := Vector2i.ZERO
var _done := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			var v := a.trim_prefix("--autotest=")
			role = v.get_slice(":", 0)
			target = v.substr(role.length() + 1) if v.contains(":") else ""
	if role == "":
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autotest_%s.txt" % role))
	if role == "host":
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autotest_code.txt"))
		Net.room_ready.connect(func(code):
			var f := FileAccess.open("user://autotest_code.txt", FileAccess.WRITE)
			f.store_string(code if code != "" else "LAN"))
		Net.peer_joined.connect(func(_i, _n):
			if Game.session_started:
				return
			await get_tree().create_timer(1.0).timeout
			Net.broadcast("start")
			Game.start_session())
		Net.host_game.call_deferred("Hosty")


func _process(delta: float) -> void:
	_t += delta
	if role == "join" and not _joined and _t > 1.0:
		var code := target
		if code == "" and FileAccess.file_exists("user://autotest_code.txt"):
			code = FileAccess.get_file_as_string("user://autotest_code.txt")
			if code == "LAN":
				code = "127.0.0.1"
		if code != "":
			_joined = true
			Net.join_game(code, "Joiny")
	var s := get_tree().current_scene
	if s and s.name == "Planet" and s.world and s.avatars.has(Net.my_id):
		_drive(s, delta)
	if _t > 120.0:
		get_tree().quit(2)


func _drive(s: Node, delta: float) -> void:
	_state_t += delta
	var me: Node3D = s.avatars[Net.my_id]
	var w: PlanetWorld = s.world
	var pack: Array = Game.packs.get(Net.my_id, [])
	match _state:
		"wait":
			Game.debug_input = Vector2.ZERO
			if _state_t > 1.5:
				_pick_node(w, me, "wood" if role == "host" else "stone")
		"to_node":
			if _walk(w, me, _goal_cell) or _state_t > 20.0:
				_go("harvest")
		"harvest":
			Game.debug_input = Vector2.ZERO
			var want := 5 if role == "host" else 2
			if pack.size() >= want:
				_goal_cell = w.base_cell
				_go("to_base")
			elif not w.nodes[_goal_node].alive or _state_t > 10.0:
				_pick_node(w, me, "wood" if role == "host" else "stone")
		"to_base":
			if _walk(w, me, w.base_cell):
				_go("deposit")
		"deposit":
			Game.debug_input = Vector2.ZERO
			if pack.is_empty() and _state_t > 0.5:
				if role == "host":
					_pick_ghost(w)
				else:
					_go("idle")
		"to_ghost":
			if _walk(w, me, _goal_cell):
				_go("nudge")
		"nudge":
			var d: Vector3 = Hex.to_world(_ghost) - me.position
			Game.debug_input = Vector2(d.x, d.z).normalized()
			if _state_t > 0.5:
				_go("build")
		"build":
			Game.debug_input = Vector2.ZERO
			if w.tiles[_ghost].built and _state_t > 1.5 or _state_t > 6.0:
				_go("idle")
		"idle":
			Game.debug_input = Vector2.ZERO


	# Both windows report at the same session time so their views can be compared.
	if not _done and s._time >= 55.0:
		_done = true
		_report(s)


func _go(st: String) -> void:
	_state = st
	_state_t = 0.0


func _pick_node(w: PlanetWorld, me: Node3D, res: String) -> void:
	var best := -1
	var best_len := 999
	var here := w.cell_at(me.position)
	for n in w.nodes:
		if n.resource != res or not n.alive or n.locked:
			continue
		var p := w.find_path(here, n.cell)
		if (not p.is_empty() or n.cell == here) and p.size() < best_len:
			best_len = p.size()
			best = n.id
	_goal_node = best
	_goal_cell = w.nodes[best].cell if best >= 0 else here
	_go("to_node")


func _pick_ghost(w: PlanetWorld) -> void:
	for c in w.expansion_cells:
		if not w.tiles[c].built and Game.can_afford(w.tiles[c].cost):
			for nb in Hex.neighbors(c):
				if w.walk_level(nb) >= 0:
					_ghost = c
					_goal_cell = nb
					_go("to_ghost")
					return
	_go("idle")


## Steer along a hex path. Returns true on arrival.
func _walk(w: PlanetWorld, me: Node3D, goal: Vector2i) -> bool:
	var here := w.cell_at(me.position)
	var target_pos := Hex.to_world(goal)
	if here != goal:
		var path := w.find_path(here, goal)
		if not path.is_empty():
			target_pos = Hex.to_world(path[0])
	var d := target_pos - me.position
	var flat := Vector2(d.x, d.z)
	if here == goal and flat.length() < 0.25:
		Game.debug_input = Vector2.ZERO
		return true
	Game.debug_input = flat.normalized()
	return false


func _report(s: Node) -> void:
	var w: PlanetWorld = s.world
	var alive := []
	for n in w.nodes:
		alive.append("%d:%d" % [n.hp, 1 if n.alive else 0])
	var built := 0
	for c in w.expansion_cells:
		if w.tiles[c].built:
			built += 1
	var lines := [
		"role=%s my_id=%d room=%s" % [role, Net.my_id, Net.room_code],
		"bank=%s" % [Game.bank],
		"packs=%s" % [Game.packs],
		"expansions_built=%d" % built,
		"nodes=%s" % [",".join(alive)],
	]
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://autotest_%s.png" % role)
	var f := FileAccess.open("user://autotest_%s.txt" % role, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	await get_tree().create_timer(4.0).timeout
	get_tree().quit(0)
