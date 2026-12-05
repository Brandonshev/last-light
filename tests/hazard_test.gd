extends SceneTree
## Solo checks for the planet hazards (runs offline, headless is fine):
##   godot --headless --path . -s res://tests/hazard_test.gd
## Cinder:  a geyser erupting under the player damages the suit and knocks them off the tile.
## Glacis:  stepping on cracked ice breaks it a moment later, the player falls in (backpack lost),
##          and the tile refreezes.
## Mire:    standing in a spore cloud drains the shared tank much faster than outside it.

var _fails := 0


func _initialize() -> void:
	await process_frame
	await _test_cinder()
	await _test_glacis()
	await _test_mire()
	await _test_jump()
	await _test_harvest_ahead()
	print("RESULT: %s (%d failures)" % ["ALL PASS" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_fails += 1


func _load(planet: String) -> Node:
	var game = root.get_node("Game")
	game.planet = planet
	game.ship_parts = { "engine": true, "hull": true, "antenna": true }
	game.unlocked = ["earth", "cinder", "glacis", "mire"]
	var s = load("res://scenes/planet.tscn").instantiate()
	root.add_child(s)
	await process_frame
	s._arrive_t = 0.0
	return s


func _unload(s: Node) -> void:
	s.queue_free()
	await process_frame
	await process_frame


## First off-pad walkable cell matching `want`.
func _cell(s: Node, want: Callable) -> Vector2i:
	var cells: Array = s.world.tiles.keys()
	cells.sort()
	for c in cells:
		if s.world.walk_level(c) >= 0 and Hex.distance(c, s.world.pad_cell) >= 2 and want.call(c):
			return c
	return Vector2i(999, 999)


func _test_cinder() -> void:
	var s = await _load("cinder")
	var id: int = root.get_node("Net").my_id
	_check(s.world.def.hazard_type == "geysers", "cinder: geyser hazard active")
	var c := _cell(s, func(cell): return s.world.walk_level(cell) >= 2)
	s.targets[id] = s.world.cell_center(c)
	s.avatars[id].position = s.targets[id]
	s.expedition._start()
	# Force a geyser right under the player and let it play out.
	s.hazards._pending.append({ "cell": c, "t": 0.2 })
	s.hazards.apply_geyser([c.x, c.y])
	var hp_before: float = s.expedition.health.get(id, 100.0)
	await create_timer(0.6).timeout
	var hp_after: float = s.expedition.health.get(id, 100.0)
	_check(s.hazards.events.get("erupt", 0) >= 1, "cinder: geyser erupted")
	_check(hp_after <= hp_before - s.world.def.geyser_damage + 0.5, "cinder: suit damaged %.0f -> %.0f" % [hp_before, hp_after])
	_check(s.world.cell_at(s.targets[id]) != c, "cinder: knocked off the erupting tile")
	# Random geysers keep coming while the tide runs.
	await create_timer(5.0).timeout
	_check(s.hazards.events.get("geyser", 0) >= 2, "cinder: geysers keep erupting near the player (%d)" % s.hazards.events.get("geyser", 0))
	await _unload(s)


func _test_glacis() -> void:
	var s = await _load("glacis")
	var id: int = root.get_node("Net").my_id
	_check(s.world.cracked.size() >= 5, "glacis: %d cracked ice tiles" % s.world.cracked.size())
	var c := _cell(s, func(cell): return s.world.cracked.has(cell))
	_check(c != Vector2i(999, 999), "glacis: found a reachable cracked tile")
	s.expedition._start()
	root.get_node("Game").packs[id] = ["iron", "iron"]
	s.targets[id] = s.world.cell_center(c)
	s.avatars[id].position = s.targets[id]
	await create_timer(0.3).timeout
	_check(s.hazards.events.get("crack", 0) == 1, "glacis: stepping on cracked ice starts it cracking")
	_check(s.world.walk_level(c) >= 0, "glacis: tile still holds during the warning")
	await create_timer(s.world.def.crack_delay + 0.3).timeout
	_check(s.hazards.events.get("break", 0) == 1, "glacis: the ice gave way")
	_check(s.world.walk_level(c) < 0, "glacis: broken tile is impassable")
	_check(s.expedition.is_dead(id), "glacis: player fell in")
	_check(root.get_node("Game").packs.get(id, []).is_empty(), "glacis: backpack lost")
	s.hazards._broken[c] = 0.1
	await create_timer(0.4).timeout
	_check(s.world.walk_level(c) >= 0, "glacis: tile refroze")
	await _unload(s)


func _test_mire() -> void:
	var s = await _load("mire")
	var id: int = root.get_node("Net").my_id
	_check(s.hazards._spores.size() == s.world.def.spore_count, "mire: %d spore clouds" % s.hazards._spores.size())
	s.expedition._start()
	# Outside every cloud.
	var outside := _cell(s, func(cell): return not s.hazards.in_spores(s.world.cell_center(cell)))
	s.targets[id] = s.world.cell_center(outside)
	s.avatars[id].position = s.targets[id]
	s.expedition.oxygen = 100.0
	s.expedition.elapsed = 1.0
	var o0: float = s.expedition.oxygen
	await create_timer(1.0).timeout
	var drain_out: float = o0 - s.expedition.oxygen
	# Pin the player inside cloud 0 (it drifts, so follow it).
	s.expedition.oxygen = 100.0
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 1000:
		var p: Vector3 = s.hazards.spore_pos(0)
		s.targets[id] = Vector3(p.x, s.world.surface_y(p), p.z)
		await physics_frame
	var drain_in: float = 100.0 - s.expedition.oxygen
	_check(drain_out > 0.0, "mire: tank drains outside clouds (%.2f%%/s)" % drain_out)
	_check(drain_in > drain_out * 3.0, "mire: spore cloud drains much faster (%.2f vs %.2f)" % [drain_in, drain_out])
	var a: Vector3 = s.hazards.spore_pos(1)
	s.expedition.elapsed += 10.0
	_check(a.distance_to(s.hazards.spore_pos(1)) > 0.5, "mire: clouds drift with the shared clock")
	await _unload(s)


## A 2-level cliff blocks walking but a jump (one extra level) clears it.
func _test_jump() -> void:
	var s = await _load("earth")
	var w = s.world
	var pair := []
	for a in w.tiles.keys():
		for b in Hex.neighbors(a):
			if w.walk_level(a) >= 0 and w.walk_level(b) - w.walk_level(a) == 2 and pair.is_empty():
				pair = [a, b]
	if pair.is_empty():
		_check(true, "jump: (no 2-level cliff on this map, skipped)")
	else:
		var from: Vector3 = w.cell_center(pair[0])
		var step: Vector3 = w.cell_center(pair[1]) - from
		_check(w.cell_at(w.try_move(from, step)) == pair[0], "jump: walking can't climb a 2-level cliff")
		_check(w.cell_at(w.try_move(from, step, 2)) == pair[1], "jump: a jump clears it")
	await _unload(s)


## Walking past a node sideways doesn't harvest it; walking into it does.
func _test_harvest_ahead() -> void:
	var s = await _load("earth")
	var n: Dictionary = {}
	for x in s.world.nodes:
		if n.is_empty() and not x.locked:
			n = x
	var p: Vector3 = n.pos + Vector3(0.8, 0, 0)        # standing just east of it
	_check(s._nearest_node(p, 2.0, Vector2(-1, 0)).get("id", -1) == n.id, "harvest: walking into a node picks it")
	_check(s._nearest_node(p, 2.0, Vector2(0, 1)).get("id", -1) != n.id, "harvest: walking past it sideways skips it")
	_check(s._nearest_node(p, 2.0).get("id", -1) == n.id, "harvest: standing still next to it picks it")
	await _unload(s)
