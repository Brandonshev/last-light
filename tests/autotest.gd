extends Node
## Debug-only end-to-end driver for two real game windows.
##   host:   godot --path . -- --autotest=host [--relay=ws://...]
##   client: godot --path . -- --autotest=join            (relay code read from the host's file)
##           godot --path . -- --autotest=join:127.0.0.1  (direct IP)
##
## Expedition 1 (success):
##   host chops 5 wood, banks it at the stockpile, raises the cheapest tile;
##   client mines 2 stone and CARRIES it back to the pad (not deposited).
##   Both stand on the pad and hold launch -> the stone is banked by the launch.
## Host presses "Next expedition".
## Expedition 2 (failure):
##   both harvest one item and wait off the pad; the host pushes the tide with the
##   debug path until the pad floods -> carried items lost, bank untouched.
## Both windows then write user://autotest_<role>.txt (+ .png) describing what
## THEIR screen shows, so the two can be compared.
##
## --scenario=travel instead tests the campaign loop:
##   host banks materials and really repairs the Engine (F7 debug repairs the rest),
##   proposes Cinder (paying the upgrade), client confirms -> both fly to Cinder.
##   On Cinder both harvest gold and launch; the CLIENT unlocks everything (debug)
##   and proposes Glacis, the host confirms -> both fly to Glacis, harvest iron, launch.
##
## --scenario=votes tests the Earth base (step 6):
##   host debug-repairs the ship (F7) and adds materials (F6).
##   Vote 1: host proposes Overclocked drills, host YES, client NO -> not installed.
##   Vote 2: client proposes Heavy cargo pods, both YES -> installed on both screens.
##   Both buy workshop upgrades and shield segments; the host's save file must exist.
##
## --scenario=feel (step 7): host walks far away (client should get an edge arrow),
##   client drops a ping, host opens the Esc menu + settings, then the host pushes
##   the tide hard while both windows record frame times.
##
## --scenario=looks (step 8): host earns three achievements (banner on both),
##   host wears Antenna + Moss, client wears Beanie (keeps Sky), client tries a
##   locked hat; client opens the Wardrobe, host the Logbook; both report what
##   they see on BOTH astronauts.
##
## --scenario=moon (act 3): the host debug-crashes the crew onto Umbra (F12 path).
##   Host: +40 of everything, drill on ferrite -> belt line -> hub, a solar panel,
##   runs the factory, then overclocks the drill. Client: requests a solar panel and
##   rebuilds the Lumen Drive. Both report what their mirrored factory shows.
##
## --scenario=rejoin: guest leaves mid-game and rejoins with the same code, then
##   the host quits; see _drive_rejoin.

var role := ""
var target := ""
var _t := 0.0
var _joined := false
var _state := "wait"
var _state_t := 0.0
var _goal_cell := Vector2i.ZERO
var _goal_node := -1
var _ghost := Vector2i.ZERO
var _run := 1
var _results := []
var _seen_over := false
var _done := false
var scenario := "expedition"
var _scene: Node = null
var _voted := false
var _log := []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			var v := a.trim_prefix("--autotest=")
			role = v.get_slice(":", 0)
			target = v.substr(role.length() + 1) if v.contains(":") else ""
		if a.begins_with("--scenario="):
			scenario = a.trim_prefix("--scenario=")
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
	if scenario == "rejoin":
		_drive_rejoin(s, delta)
		if _t > 200.0:
			get_tree().quit(2)
		return
	if s and s.name == "Planet" and s.world and s.avatars.has(Net.my_id) and not s._leaving:
		if s != _scene:
			_scene = s
			_voted = false
			_seen_over = false
			Game.debug_hold = false
			if scenario == "travel":
				_go("t_start" if s.planet_id == "earth" else "p_wait")
		if scenario == "travel":
			_drive_travel(s, delta)
		elif scenario == "votes":
			_drive_votes(s, delta)
		elif scenario == "feel":
			_drive_feel(s, delta)
		elif scenario == "looks":
			_drive_looks(s, delta)
		elif scenario == "moon":
			_drive_moon(s, delta)
		elif scenario == "chain":
			_drive_chain(s, delta)
		else:
			_drive(s, delta)
	if _t > 200.0:
		get_tree().quit(2)


func _drive(s: Node, delta: float) -> void:
	_state_t += delta
	var me: Node3D = s.avatars[Net.my_id]
	var w: PlanetWorld = s.world
	var ex: Expedition = s.expedition
	var pack: Array = Game.packs.get(Net.my_id, [])
	var res := "wood" if role == "host" else "stone"
	# Results arrive on both screens via the "results" event.
	if ex.is_over() and not _seen_over:
		_seen_over = true
		_results.append(ex.results.duplicate(true))
		Game.debug_hold = false
		_go("results")
	match _state:
		"wait":
			Game.debug_input = Vector2.ZERO
			if _state_t > 1.5:
				_pick_node(w, me, res)
		"to_node":
			if _walk(w, me, _goal_cell) or _state_t > 20.0:
				_go("harvest")
		"harvest":
			Game.debug_input = Vector2.ZERO
			var want := (5 if role == "host" else 2) if _run == 1 else 1
			if pack.size() >= want:
				if _run == 2:
					_go("await_flood")
				elif role == "host":
					_go("to_stockpile")
				else:
					_goal_cell = _launch_cell(w)
					_go("to_pad")
			elif not w.nodes[_goal_node].alive or _state_t > 10.0:
				_pick_node(w, me, res)
		"to_stockpile":
			if _walk(w, me, w.cell_at(w.stockpile_pos)):
				_go("deposit")
		"deposit":
			Game.debug_input = Vector2.ZERO
			if pack.is_empty() and _state_t > 0.5:
				_pick_ghost(w)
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
				_goal_cell = w.pad_cell
				_go("to_pad")
		"to_pad":
			if _walk(w, me, _goal_cell):
				_go("hold")
		"hold":
			Game.debug_input = Vector2.ZERO
			Game.debug_hold = true
		"await_flood":
			Game.debug_input = Vector2.ZERO
			# Host forces the tide once both crew carry something (or after a while).
			if role == "host" and _state_t > 1.0:
				var all_loaded := true
				for id in s.avatars:
					if Game.packs.get(id, []).is_empty():
						all_loaded = false
				if (all_loaded or _state_t > 15.0) and fmod(_state_t, 0.25) < delta:
					s._debug("tide")
		"results":
			Game.debug_input = Vector2.ZERO
			if _run == 1:
				if role == "host" and _state_t > 2.5:
					s._on_next_pressed()
				if not ex.is_over():
					_run = 2
					_seen_over = false
					_go("wait")
			elif not _done and _state_t > 1.5:
				_done = true
				_report(s)


func _drive_travel(s: Node, delta: float) -> void:
	_state_t += delta
	var me: Node3D = s.avatars[Net.my_id]
	var w: PlanetWorld = s.world
	var ex: Expedition = s.expedition
	var pack: Array = Game.packs.get(Net.my_id, [])
	# Whoever did not propose confirms the course.
	if not s._proposal.is_empty() and int(s._proposal.by) != Net.my_id and not _voted and _state_t > 0.8:
		_voted = true
		_log.append("%s: voted yes for %s" % [s.planet_id, s._proposal.planet])
		s._on_vote(true)
	if ex.is_over() and not _seen_over:
		_seen_over = true
		_results.append(ex.results.duplicate(true))
		_log.append("%s: run over, hazard events %s" % [s.planet_id, s.hazards.events])
		Game.debug_hold = false
		_go("p_after")
	match _state:
		"t_start":
			Game.debug_input = Vector2.ZERO
			if _state_t > 1.5:
				if role == "host":
					# Pretend an Earth run went well: enough for the Engine and the Cinder upgrade.
					Game.bank = { "wood": 18, "stone": 23, "scrap": 15, "gold": 0, "iron": 0, "crystal": 0 }
					_goal_cell = w.cell_at(w.repair_markers["engine"].pos)
					_go("t_to_engine")
				else:
					_go("t_idle")
		"t_to_engine":
			if _walk(w, me, _goal_cell) or _state_t > 10.0:
				_go("t_repair")
		"t_repair":
			Game.debug_input = Vector2.ZERO
			if Game.ship_parts.get("engine", false):
				_log.append("earth: engine repaired, bank=%s" % [Game.bank])
				s._debug("repair")
				_go("t_to_pad")
			elif _state_t > 6.0:
				_log.append("earth: engine repair FAILED")
				_go("t_to_pad")
		"t_to_pad":
			if _state_t > 0.5 and _walk(w, me, w.pad_cell):
				_go("t_propose")
		"t_propose":
			Game.debug_input = Vector2.ZERO
			if _state_t > 0.8:
				_log.append("earth: proposing cinder, repaired=%s" % Game.ship_repaired())
				s._on_propose("cinder")
				_go("t_idle")
		"t_idle":
			Game.debug_input = Vector2.ZERO
		"p_wait":
			Game.debug_input = Vector2.ZERO
			if _state_t > 2.6:
				_log.append("%s: arrived" % s.planet_id)
				_pick_node(w, me, w.def.resource_main)
				_state = "p_to_node"
		"to_node", "p_to_node":
			if _walk(w, me, _goal_cell) or _state_t > 15.0:
				_go("p_harvest")
		"p_harvest":
			Game.debug_input = Vector2.ZERO
			if pack.size() >= 2 or _state_t > 10.0 or _goal_node < 0:
				_goal_cell = _launch_cell(w)
				_go("p_to_pad")
			elif _goal_node < 0 or not w.nodes[_goal_node].alive or w.is_flooded(w.nodes[_goal_node].cell):
				_pick_node(w, me, w.def.resource_main)
				_state = "p_to_node"
		"p_to_pad":
			if _walk(w, me, _goal_cell) or _state_t > 20.0:
				_go("p_hold")
		"p_hold":
			Game.debug_input = Vector2.ZERO
			Game.debug_hold = true
			if _state_t > 25.0 and role == "host":
				s._debug("tide")    # stuck: end the run so the test can carry on
		"p_after":
			Game.debug_input = Vector2.ZERO
			if s.planet_id == "cinder" and role == "join":
				if _state_t > 1.0 and _state_t - delta <= 1.0:
					s._debug("unlock")
				if _state_t > 2.5 and _state_t - delta <= 2.5:
					_log.append("cinder: proposing glacis, unlocked=%s" % [Game.unlocked])
					s._on_propose("glacis")
			if s.planet_id == "glacis" and _state_t > 1.5 and not _done:
				_done = true
				_report(s)


var _vote_seen := {}

func _drive_votes(s: Node, delta: float) -> void:
	_state_t += delta
	Game.debug_input = Vector2.ZERO
	var at := func(t: float) -> bool: return _state_t >= t and _state_t - delta < t
	# React to each vote once: drills -> host yes / client no; cargo -> both yes.
	if not s._vote.is_empty():
		var key: String = s._vote.id + s._vote.action
		if not _vote_seen.has(key):
			_vote_seen[key] = _state_t
		elif _state_t - float(_vote_seen[key]) > 1.0 and not _vote_seen.has(key + "_cast"):
			_vote_seen[key + "_cast"] = true
			var yes: bool = not (s._vote.id == "drills" and role == "join")
			_log.append("vote %s %s: panel=%s, I vote %s" % [s._vote.action, s._vote.id, s.hud.vote_panel.visible, "YES" if yes else "NO"])
			if s._vote.id == "drills":
				get_viewport().get_texture().get_image().save_png("user://autotest_%s_vote.png" % role)
			s._cast_vote(yes)
	if role == "host":
		if at.call(2.0):
			s._debug("repair")
			s._debug("rich")
		if at.call(4.0):
			s._request_vote("drills", "install")
		if at.call(14.0):
			s._request_buy("upgrade", "backpack")
			s._request_buy("shield", "segment")
	else:
		if at.call(9.0):
			_log.append("after vote 1: risky=%s" % [Game.risky])
			s._request_vote("cargo", "install")
		if at.call(15.0):
			s._request_buy("upgrade", "move")
			s._request_buy("shield", "segment")
	if at.call(20.0) and not _done:
		_done = true
		_log.append("risky=%s upgrades=%s shield=%d pack_capacity=%d" % [Game.risky, Game.upgrades, Game.shield, Game.pack_capacity])
		_log.append("hud risky badges=%d  ship tag='%s'  stations=%d" % [s.hud._risky_row.get_child_count(), s.world._shield_tag.text, s.world.stations.size()])
		if role == "host":
			_log.append("save exists=%s summary='%s'" % [Game.has_save(), Game.save_summary()])
		_report(s)


var _frames := 0
var _frame_sum := 0.0
var _worst := 0.0
var _worst_tide := 0.0
var _worst_at := 0.0

func _drive_feel(s: Node, delta: float) -> void:
	_state_t += delta
	var at := func(t: float) -> bool: return _state_t >= t and _state_t - delta < t
	var w: PlanetWorld = s.world
	var me: Node3D = s.avatars[Net.my_id]
	if _state_t > 3.0:
		_frames += 1
		_frame_sum += delta
		# Ignore the frames where this script itself saves a screenshot (GPU readback).
		var shooting := [8.2, 10.8, 11.6].any(func(t): return _state_t > t and _state_t < t + 0.25)
		if delta > _worst and not shooting:
			_worst = delta
			_worst_at = _state_t
		if _state_t > 13.0:
			_worst_tide = maxf(_worst_tide, delta)
	if role == "host":
		if at.call(1.0):
			var far := w.pad_cell
			var best := 0.0
			for c in w.tiles:
				if w.walk_level(c) < 0 or w.find_path(w.pad_cell, c).is_empty():
					continue
				var d := Hex.to_world(c).distance_to(Hex.to_world(w.pad_cell))
				if d > best:
					best = d
					far = c
			_goal_cell = far
			_log.append("walking to far cell %s (%.1f m)" % [far, best])
		if _state_t > 1.0 and _state_t < 9.0:
			_walk(w, me, _goal_cell)
		else:
			Game.debug_input = Vector2.ZERO
		if at.call(7.5):
			s._host_ping(Net.my_id, Hex.to_world(w.pad_cell) + Vector3(26, 0, -6))
		if at.call(10.0):
			s.hud.toggle_pause()
			_log.append("pause menu visible=%s" % s.hud.pause_panel.visible)
		if at.call(10.8):
			get_viewport().get_texture().get_image().save_png("user://autotest_host_menu.png")
			s.hud.pause_panel.visible = false
			s.hud.settings_panel.open()
		if at.call(11.6):
			get_viewport().get_texture().get_image().save_png("user://autotest_host_settings.png")
			s.hud.settings_panel.visible = false
		for t in [13.0, 14.5, 16.0, 17.5, 19.0, 20.5]:
			if at.call(t):
				s._debug("tide")
	else:
		Game.debug_input = Vector2.ZERO
		if at.call(7.0):
			s._drop_ping()
	if at.call(8.2):
		var arrows: Array = s.hud._pointers.items
		_log.append("edge arrows=%d %s" % [arrows.size(), arrows.map(func(a): return a.text)])
		_log.append("pings=%d coach='%s'" % [s._pings.size(), s.hud.coach_text()])
		get_viewport().get_texture().get_image().save_png("user://autotest_%s_feel.png" % role)
	if at.call(24.0) and not _done:
		_done = true
		_log.append("music=%s phase=%s" % [Audio._music_name, Expedition.Phase.keys()[s.expedition.phase]])
		_log.append("frames=%d avg_fps=%.1f worst_frame=%.1f ms at t=%.1f worst_during_tide=%.1f ms" % [_frames, _frames / maxf(_frame_sum, 0.001), _worst * 1000.0, _worst_at, _worst_tide * 1000.0])
		_log.append("nodes=%d draw_calls=%d" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		_report(s)


func _drive_looks(s: Node, delta: float) -> void:
	_state_t += delta
	Game.debug_input = Vector2.ZERO
	var at := func(t: float) -> bool: return _state_t >= t and _state_t - delta < t
	if at.call(2.0) and role == "host":
		s.host_achievements({ "success": true, "items": 3, "time_left": 2.0, "min_o2": 0.9 })
	if at.call(3.0):
		_log.append("banner visible=%s achievements=%s" % [s.hud._achieve.visible, Game.achievements.keys()])
	if at.call(4.0) and role == "host":
		s._choose_look("hat", "antenna")
		s._choose_look("suit", "moss")
	if at.call(5.0) and role == "join":
		s._choose_look("hat", "beanie")
		s._choose_look("hat", "crown")      # locked: must be refused
	if at.call(7.0):
		if role == "join":
			s.hud.station_panel.open("wardrobe")
			s._panel_key = ""
			s.hud.station_panel.refresh({})
		else:
			s.hud.logbook.toggle()
	if at.call(8.0):
		get_viewport().get_texture().get_image().save_png("user://autotest_%s_looks.png" % role)
	if at.call(9.0) and not _done:
		_done = true
		for id in s.avatars:
			var a: Avatar = s.avatars[id]
			_log.append("I see %s: suit=%s hat=%s" % [Net.players.get(id, id), a.suit_id, a.hat_id])
		_log.append("completion=%.1f%%" % Game.completion_percent())
		_report(s)


## --scenario=rejoin: host builds progress; client leaves mid-game and rejoins
## with the same code (must get the same bank/shield); then the host quits and
## the client must land back on the menu with a message.
var _rj := "first"
var _rt := 0.0
var _peer_count_max := 0


func _planet_ready(s: Node) -> bool:
	return s != null and s.name == "Planet" and s.world != null and s.avatars.has(Net.my_id)


func _state_line(s: Node) -> String:
	return "bank=%s shield=%d parts=%s avatars=%d players=%s" % [Game.bank, Game.shield, Game.ship_parts,
		s.avatars.size() if _planet_ready(s) else -1, Net.players.values()]


func _drive_rejoin(s: Node, delta: float) -> void:
	_rt += delta
	if role == "host":
		if not _planet_ready(s):
			return
		_peer_count_max = maxi(_peer_count_max, Net.players.size())
		match _rj:
			"first":
				if _rt > 2.0:
					s._host_debug("rich")
					s._host_debug("repair")
					s._host_buy(Net.my_id, "shield", "")
					_log.append("host built: " + _state_line(s))
					_rj = "wait_leave"
			"wait_leave":
				if _peer_count_max >= 2 and Net.players.size() == 1:
					_log.append("host saw guest leave: " + _state_line(s))
					_rj = "wait_back"
			"wait_back":
				if Net.players.size() == 2:
					_log.append("host saw guest rejoin")
					_rj = "settle"
					_rt = 0.0
			"settle":
				if _rt > 10.0:
					_rj = "done"
					var save := Game.read_save()
					_log.append("host final: " + _state_line(s))
					_log.append("save file: exists=%s shield=%s" % [Game.has_save(), save.get("shield", "?")])
					_write_simple()
		return
	# Guest.
	match _rj:
		"first":
			if _planet_ready(s):
				if _rt > 7.0:
					_log.append("guest before leaving: " + _state_line(s))
					Game.return_to_menu("autotest leave")
					_rj = "away"
					_rt = 0.0
			else:
				_rt = 0.0
		"away":
			if _rt > 3.0:
				var code := FileAccess.get_file_as_string("user://autotest_code.txt")
				Net.join_game("127.0.0.1" if code == "LAN" else code, "Joiny")
				_rj = "rejoining"
				_rt = 0.0
		"rejoining":
			if _planet_ready(s):
				_rj = "back"
				_rt = 0.0
			elif _rt > 20.0:
				_log.append("guest could NOT rejoin (scene=%s, menu_message=%s)" % [s.name if s else "?", Game.menu_message])
				_write_simple()
				_rj = "done"
		"back":
			if _rt > 5.0:
				_log.append("guest after rejoin: " + _state_line(s))
				_rj = "wait_host_quit"
				_rt = 0.0
		"wait_host_quit":
			if s and s.name != "Planet":
				_rj = "done"
				await get_tree().create_timer(1.0).timeout
				_log.append("guest after host quit: scene=%s menu_message=%s" % [get_tree().current_scene.name, Game.menu_message])
				_write_simple()
			elif _rt > 40.0:
				_log.append("guest never left the planet after host quit")
				_rj = "done"
				_write_simple()


func _write_simple() -> void:
	var f := FileAccess.open("user://autotest_%s.txt" % role, FileAccess.WRITE)
	f.store_string("\n".join(_log))
	f.close()
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(0)


func _go(st: String) -> void:
	_state = st
	_state_t = 0.0


## A pad tile away from the stockpile so carried items are NOT deposited.
func _launch_cell(w: PlanetWorld) -> Vector2i:
	var best := w.pad_cell
	var best_d := 0.0
	for nb in Hex.neighbors(w.pad_cell):
		if w.walk_level(nb) < 0:
			continue
		var d := Hex.to_world(nb).distance_to(w.stockpile_pos)
		if d > best_d:
			best_d = d
			best = nb
	return best


func _pick_node(w: PlanetWorld, me: Node3D, res: String) -> void:
	var best := -1
	var best_len := 999
	var here := w.cell_at(me.position)
	for n in w.nodes:
		if n.resource != res or not n.alive or n.locked or w.is_flooded(n.cell):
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
	_goal_cell = w.pad_cell
	_go("to_pad")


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


func _drive_moon(s: Node, delta: float) -> void:
	_state_t += delta
	if s.planet_id != "umbra":
		if role == "host" and _state != "crashing" and s.avatars.size() >= 2 and _state_t > 3.0:
			_go("crashing")
			_log.append("earth: debug crash to the moon")
			s._debug("moon")
		return
	if _state == "crashing" or _state == "wait":
		_go("m_arrived")
	var f: Factory = s.factory
	if f == null:
		if _state != "done":
			_log.append("NO FACTORY on umbra")
			_go("done")
			_report(s)
		return
	match _state:
		"m_arrived":
			if _state_t > 5.0:
				_log.append("arrived: moon=%s bank=%s can_travel=%s" % [Game.moon, Game.bank, s._can_travel()])
				if role == "host":
					s._debug("rich")
				_go("m_build")
		"m_build":
			if _state_t < 1.5:
				return
			if role == "host":
				_moon_host_build(s, f)
				s.expedition._start()     # the factory only runs during a shift
			else:
				var me: Vector3 = s.avatars[Net.my_id].position
				for c in Hex.cells_in_radius(4):
					var cell: Vector2i = s.world.pad_cell + c
					if f.place_error("solar", cell, me) == "" and Hex.distance(cell, s.world.pad_cell) >= 3:
						f._send("f_req_place", ["solar", cell.x, cell.y, 0])
						_log.append("client requested solar at %s" % cell)
						break
			_go("m_run")
		"m_run":
			if _state_t > 25.0:
				_log.append("after 25 s: %s" % _factory_line(f))
				if role == "host":
					var d := _find(f, "drill")
					if not d.is_empty():
						f._host_overclock(Net.my_id, d.cell)
						_log.append("overclocked drill -> oc=%d" % int(d.oc))
				else:
					s._request_buy("drive", "drive")
					_log.append("client asked to rebuild the drive")
				_go("m_end")
		"m_end":
			if _state_t > 8.0:
				_log.append("end: moon=%s can_travel='%s' %s" % [Game.moon, s._can_travel(), _factory_line(f)])
				_go("done")
				_report(s)


# ================================================================ full chain
var _chain := {}         ## role name -> cell
var _chain_next := 0.0
var _printed := 0
var _belt_to := {}      ## belt cell -> machine its line ends at

func _drive_chain(s: Node, delta: float) -> void:
	_state_t += delta
	if Engine.get_process_frames() % 300 == 0:
		print("[chain] state=%s t=%.1f planet=%s log=%d" % [_state, _state_t, s.planet_id, _log.size()])
		while _printed < _log.size():
			print("[chainlog] " + _log[_printed])
			_printed += 1
	if s.planet_id != "umbra":
		if role == "host" and _state != "crashing" and s.avatars.size() >= 2 and _state_t > 3.0:
			_go("crashing")
			s._debug("moon")
		return
	if _state == "crashing" or _state == "wait":
		_go("c_arrived")
	var f: Factory = s.factory
	if role != "host":
		if _state_t > 20.0 and _state != "done":
			_go("done")
			_report(s)
		return
	match _state:
		"c_arrived":
			if _state_t > 5.0:
				for k in FactoryData.RAW + FactoryData.MADE:
					Game.bank[k] = 999
				_chain_build(s, f)
				s.targets[Net.my_id] = Hex.to_world(s.world.pad_cell)
				s.expedition._start()
				_go("c_run")
		"c_run":
			if _state_t > _chain_next:
				_chain_next += 20.0
				_log.append("t=%3d phase=%s liquid=%.2f %s" % [int(_state_t), Expedition.Phase.keys()[s.expedition.phase], s.world.liquid_level, _chain_line(f)])
			if _state_t > 170.0 or not s.expedition.is_running():
				for k in ["Y", "R"]:
					if _chain.has(k):
						var cc: Vector2i = _chain[k]
						for n in Hex.neighbors(cc):
							var nb := f.sim.at(n)
							if not nb.is_empty():
								_log.append("  near %s %s: %s %s dir=%d ahead=%s items=%s out=%s" % [k, cc, n, nb.type, int(nb.dir), FactorySim.ahead(nb), nb.items, nb.out])
				_log.append("END t=%d running=%s produced=%s lost=%d sunseed_bank=%d" % [int(_state_t), s.expedition.is_running(), f.sim.produced, f.sim.lost, int(Game.bank.get("sunseed", 0)) - 999])
				_go("done")
				_report(s)


func _chain_line(f: Factory) -> String:
	var a := []
	for k in ["F1", "F2", "SI", "L1", "L2", "S1", "S2", "K", "P", "G", "R", "Y"]:
		if not _chain.has(k):
			continue
		var b := f.sim.at(_chain[k])
		if b.is_empty():
			a.append("%s:gone" % k)
			continue
		a.append("%s:%s%s%s" % [k, FactorySim.St.keys()[int(b.st)].left(4), "~" if f.world.is_flooded(b.cell) else "", b.inbuf if not b.inbuf.is_empty() else ""])
	return "pwr %d/%d made=%s | %s" % [roundi(f.sim.supply), roundi(f.sim.demand), f.sim.produced, " ".join(a)]


func _at_place(s: Node, f: Factory, type: String, c: Vector2i, d := 0) -> bool:
	s.targets[Net.my_id] = Hex.to_world(c)
	var e := f.place_error(type, c, Hex.to_world(c))
	if e != "":
		_log.append("  cannot place %s at %s: %s" % [type, c, e])
		return false
	f._host_place(Net.my_id, type, c, d)
	return not f.sim.at(c).is_empty()


func _is_pusher(b: Dictionary) -> bool:
	return not b.is_empty() and b.type != "belt" and b.type != "solar" and b.type != "hub"


func _lvl(s: Node, c: Vector2i) -> int:
	return int(s.world.tiles[c].level) if s.world.tiles.has(c) else 0


## A machine site needs all six neighbours free (so no stray belt can touch it).
func _site_ok(s: Node, f: Factory, type: String, m: Vector2i, except: Dictionary) -> bool:
	if Hex.distance(m, s.world.pad_cell) < 2 or f.place_error(type, m, Hex.to_world(m)) != "":
		return false
	for n in Hex.neighbors(m):
		if except.has(n):
			continue
		var b := f.sim.at(n)
		if b.is_empty() or b.type == "solar" or b.type == "hub":
			continue
		if b.type != "belt":
			return false
		# A passing belt is fine; a line START would pick up this machine's output.
		if FactorySim.ahead(b) == m or Hex.distance(FactorySim.ahead(b), m) == 2:
			return false
	return true


## Dijkstra from beside `src`. If `dst` is a cell: end beside it. If `new_type` is set:
## choose the best free site for a new machine of that type and end beside it.
## Belts never run beside any machine other than src (and dst, for the last belt).
func _chain_route(s: Node, f: Factory, src: Vector2i, dst: Vector2i, name: String, new_type := "", pick := 0) -> Dictionary:
	var dst_is_hub: bool = f.sim.at(dst).get("type", "") == "hub"
	var to_y: bool = _chain.has("Y") and (dst == _chain["Y"] or _belt_to.get(dst, Vector2i(9999, 9999)) == _chain["Y"])
	var belt_ok := func(c: Vector2i, _end_at: Vector2i) -> bool:
		if f.place_error("belt", c, Hex.to_world(c)) != "":
			return false
		# The synthesizer's sides are kept for the lines that feed it.
		return to_y or not _chain.has("Y") or Hex.distance(c, _chain["Y"]) > 1
	var tail_ok := func(c: Vector2i, nxt: Vector2i) -> bool:
		# A belt moving away from a machine collects its output: only src may do that.
		for q in Hex.neighbors(c):
			if q != src and _is_pusher(f.sim.at(q)) and Hex.distance(nxt, q) == 2:
				return false
		return true
	var cost := {}
	var prev := {}
	var open := []
	for n in Hex.neighbors(src):
		if belt_ok.call(n, dst):
			cost[n] = 1.0 + (2.0 if _lvl(s, n) < 3 else 0.0)
			prev[n] = n
			open.append(n)
	var best_end := Vector2i(9999, 9999)
	var best_site := Vector2i(9999, 9999)
	var best_score := 1e9
	var cands := []
	var done := {}
	while not open.is_empty():
		open.sort_custom(func(x, y): return cost[x] < cost[y])
		var cur: Vector2i = open.pop_front()
		if done.has(cur):
			continue
		done[cur] = true
		if new_type == "" and cost[cur] >= best_score:
			break
		# Can the line end here?
		var seed: bool = prev[cur] == cur
		if new_type == "":
			if Hex.distance(cur, dst) == 1 and (not seed or Hex.distance(dst, src) == 2) and tail_ok.call(cur, dst):
				best_end = cur
				best_site = dst
				best_score = cost[cur]
				break
			var joined := false
			for jb in Hex.neighbors(cur):
				var jbb := f.sim.at(jb)
				if jbb.get("type", "") != "belt" or not _belt_to.has(jb):
					continue
				if _belt_to.get(jb, Vector2i(9999, 9999)) == dst and FactorySim.ahead(jbb) != cur and (not seed or Hex.distance(jb, src) == 2) and tail_ok.call(cur, jb):
					best_end = cur
					best_site = jb
					best_score = cost[cur]
					joined = true
					break
			if joined:
				break
		else:
			for m in Hex.neighbors(cur):
				if seed and Hex.distance(m, src) != 2:
					continue
				if m == src or not tail_ok.call(cur, m) or not _site_ok(s, f, new_type, m, { cur: true }):
					continue
				# The new machine must not sit beside a belt of this line that moves away from it.
				var bad := m == src
				var w := cur
				while prev[w] != w:
					var pw: Vector2i = prev[w]
					if Hex.distance(pw, m) == 1 and Hex.distance(w, m) == 2:
						bad = true
					w = pw
				if bad:
					continue
				var sc: float = cost[cur] + 4.0 * maxi(0, 4 - _lvl(s, m)) + 1.0 * Hex.distance(m, _chain.get("Y", f.hub_cell))
				cands.append([sc, cur, m])
		if not belt_ok.call(cur, Vector2i(9999, 9999)):
			continue
		for n in Hex.neighbors(cur):
			if done.has(n) or not belt_ok.call(n, dst):
				continue
			if seed and Hex.distance(n, src) != 2:
				continue
			if not tail_ok.call(cur, n):
				continue
			var nc: float = cost[cur] + 1.0 + (2.0 if _lvl(s, n) < 3 else 0.0)
			if nc < float(cost.get(n, 1e9)):
				cost[n] = nc
				prev[n] = cur
				open.append(n)
	if new_type != "":
		cands.sort_custom(func(x, y): return x[0] < y[0])
		var seen := {}
		var uniq := []
		for c in cands:
			if not seen.has(c[2]):
				seen[c[2]] = true
				uniq.append(c)
		if pick < uniq.size():
			best_end = uniq[pick][1]
			best_site = uniq[pick][2]
	if best_end.x == 9999:
		if pick == 0:
			_log.append("  ROUTE FAILED %s from %s" % [name, src])
		return {}
	var placed := []
	if new_type != "":
		if not _at_place(s, f, new_type, best_site):
			return {}
		placed.append(best_site)
	var path := [best_end]
	while prev[path[0]] != path[0]:
		path.push_front(prev[path[0]])
	var final_dst: Vector2i = _belt_to.get(best_site, best_site)
	for i in path.size():
		var to: Vector2i = path[i + 1] if i + 1 < path.size() else best_site
		_at_place(s, f, "belt", path[i], FactorySim.dir_to(path[i], to))
		_belt_to[path[i]] = final_dst
		placed.append(path[i])
	var lv := []
	for c in path:
		lv.append(_lvl(s, c))
	_log.append("  route %s: %d belts, levels %s -> %s at %s L%d" % [name, path.size(), lv, new_type if new_type != "" else ("merge" if final_dst != best_site else "existing"), best_site, _lvl(s, best_site)])
	return { "site": best_site, "cells": placed }


func _chain_drill(s: Node, f: Factory, ore: String, name: String) -> bool:
	var best := Vector2i(9999, 9999)
	var bs := 1e9
	for c in f._deposits:
		if f._deposits[c] != ore or not _site_ok(s, f, "drill", c, {}):
			continue
		var sc := Hex.distance(c, f.hub_cell) - 1.5 * _lvl(s, c)
		if sc < bs:
			bs = sc
			best = c
	if best.x == 9999 or not _at_place(s, f, "drill", best):
		_log.append("  no %s deposit for %s" % [ore, name])
		return false
	_chain[name] = best
	_log.append("  %s drill at %s level %d" % [name, best, _lvl(s, best)])
	return true


## Link a -> b. With new_type, b is a new machine; `then` is where b must feed next,
## so sites are tried (best first) until that next line also fits.
func _link(s: Node, f: Factory, a: String, b: String, new_type := "", then := "") -> bool:
	if not _chain.has(a):
		return false
	if new_type == "":
		if _chain.has(b):
			return not _chain_route(s, f, _chain[a], _chain[b], "%s->%s" % [a, b]).is_empty()
		return false
	for k in 12:
		var r := _chain_route(s, f, _chain[a], Vector2i(9999, 9999), "%s->%s" % [a, b], new_type, k)
		if r.is_empty():
			return false
		_chain[b] = r.site
		if then == "" or not _chain.has(then):
			return true
		var r2 := _chain_route(s, f, r.site, _chain[then], "%s->%s" % [b, then])
		if not r2.is_empty():
			return true
		_log.append("  ...undo %s site %s" % [b, r.site])
		for c in r.cells:
			s.targets[Net.my_id] = Hex.to_world(c)
			f._host_remove(Net.my_id, c)
			_belt_to.erase(c)
		_chain.erase(b)
	return false


const CHAIN_PLANS := [
	[["L1", "R", "refinery", "Y"], ["F1", "S1", "smelter", ""], ["S1", "P", "press", "Y"], ["F2", "S2", "smelter", ""], ["S2", "G", "grinder", "Y"], ["SI", "K", "kiln", "G"], ["L2", "R", "", ""]],
	[["F1", "S1", "smelter", ""], ["S1", "P", "press", "Y"], ["L1", "R", "refinery", "Y"], ["F2", "S2", "smelter", ""], ["S2", "G", "grinder", "Y"], ["SI", "K", "kiln", "G"], ["L2", "R", "", ""]],
	[["F2", "S2", "smelter", ""], ["S2", "G", "grinder", "Y"], ["SI", "K", "kiln", "G"], ["L1", "R", "refinery", "Y"], ["F1", "S1", "smelter", ""], ["S1", "P", "press", "Y"], ["L2", "R", "", ""]],
	[["L1", "R", "refinery", "Y"], ["F2", "S2", "smelter", ""], ["S2", "G", "grinder", "Y"], ["SI", "K", "kiln", "G"], ["F1", "S1", "smelter", ""], ["S1", "P", "press", "Y"], ["L2", "R", "", ""]],
]


func _chain_build(s: Node, f: Factory) -> void:
	var w: PlanetWorld = s.world
	_log.append("hub %s pad %s; tiles=%d deposits=%d" % [f.hub_cell, w.pad_cell, w.tiles.size(), f._deposits.size()])
	for pi in CHAIN_PLANS.size():
		# Clear anything a previous attempt left.
		for c in f.sim.buildings.keys():
			if f.sim.buildings[c].type != "hub":
				s.targets[Net.my_id] = Hex.to_world(c)
				f._host_remove(Net.my_id, c)
		_chain = { "H": f.hub_cell }
		_belt_to = {}
		var ys := Vector2i(9999, 9999)
		for n in Hex.neighbors(f.hub_cell):
			if _site_ok(s, f, "synth", n, {}) and (ys.x == 9999 or _lvl(s, n) > _lvl(s, ys)):
				ys = n
		if ys.x == 9999 or not _at_place(s, f, "synth", ys):
			_log.append("no synth site")
			return
		_chain["Y"] = ys
		_chain_drill(s, f, "ferrite", "F1")
		_chain_drill(s, f, "ferrite", "F2")
		_chain_drill(s, f, "silica", "SI")
		_chain_drill(s, f, "lumen", "L1")
		_chain_drill(s, f, "lumen", "L2")
		var fails := 0
		for step in CHAIN_PLANS[pi]:
			if not _link(s, f, step[0], step[1], step[2], step[3]):
				fails += 1
		_log.append("PLAN %d: %d failed links" % [pi, fails])
		if fails == 0:
			break
	var solars := 0
	for c in w.tiles:
		if solars >= 13:
			break
		if Hex.distance(c, w.pad_cell) >= 2 and _lvl(s, c) >= 3 and Hex.distance(c, _chain.get("Y", c)) > 1 and f.place_error("solar", c, Hex.to_world(c)) == "":
			if _at_place(s, f, "solar", c):
				solars += 1
	_log.append("  solars: %d" % solars)


func _find(f: Factory, type: String) -> Dictionary:
	for c in f.sim.buildings:
		if f.sim.buildings[c].type == type:
			return f.sim.buildings[c]
	return {}


func _factory_line(f: Factory) -> String:
	var types := {}
	var on_belts := 0
	for c in f.sim.buildings:
		var b: Dictionary = f.sim.buildings[c]
		types[b.type] = int(types.get(b.type, 0)) + 1
		on_belts += b.items.size()
	var d := _find(f, "drill")
	return "buildings=%s items_on_belts=%d power=%.0f/%.0f drill_st=%s drill_oc=%s ferrite=%d sunseed=%d" % [types, on_belts,
		f.sim.supply, f.sim.demand, FactorySim.St.keys()[int(d.get("st", 0))], d.get("oc", -1),
		int(Game.bank.get("ferrite", 0)), int(Game.bank.get("sunseed", 0))]


## Host: drill on the nearest ferrite deposit, then a greedy belt line to the hub.
func _moon_host_build(s: Node, f: Factory) -> void:
	var w: PlanetWorld = s.world
	var me: Vector3 = s.targets[Net.my_id]
	var best := Vector2i(9999, 9999)
	for c in f._deposits:
		if f._deposits[c] == "ferrite" and f.place_error("drill", c, me) == "":
			if best.x == 9999 or Hex.distance(c, f.hub_cell) < Hex.distance(best, f.hub_cell):
				best = c
	if best.x == 9999:
		_log.append("no ferrite deposit in reach")
		return
	f._host_place(Net.my_id, "drill", best, 0)
	# Breadth-first search for the shortest buildable belt line to a hub neighbour.
	var prev := { best: best }
	var queue := [best]
	var goal := Vector2i(9999, 9999)
	while not queue.is_empty() and goal.x == 9999:
		var cur: Vector2i = queue.pop_front()
		for n in Hex.neighbors(cur):
			if prev.has(n) or f.place_error("belt", n, me) != "":
				continue
			prev[n] = cur
			if Hex.distance(n, f.hub_cell) == 1:
				goal = n
				break
			queue.append(n)
	var path := []
	var walk := goal
	while goal.x != 9999 and walk != best:
		path.push_front(walk)
		walk = prev[walk]
	for i in path.size():
		var to: Vector2i = path[i + 1] if i + 1 < path.size() else f.hub_cell
		f._host_place(Net.my_id, "belt", path[i], FactorySim.dir_to(path[i], to))
	if goal.x == 9999:
		for n in Hex.neighbors(f.hub_cell):
			_log.append("hub neighbour %s: '%s'" % [n, f.place_error("belt", n, me)])
		_log.append("visited %d cells from %s" % [prev.size(), best])
		for c in Hex.cells_in_radius(4):
			var cell: Vector2i = w.pad_cell + c
			var e := f.place_error("belt", cell, me)
			if e != "" and Hex.distance(cell, w.pad_cell) >= 2:
				_log.append("  blocked %s d=%d: %s" % [cell, Hex.distance(cell, w.pad_cell), e])
	var ends_at_hub: bool = not path.is_empty() and Hex.distance(path[-1], f.hub_cell) == 1
	_log.append("host built drill at %s + %d belts %s (reaches hub %s: %s)" % [best, path.size(), path, f.hub_cell, ends_at_hub])
	for c in Hex.cells_in_radius(5):
		var cell: Vector2i = w.pad_cell + c
		if f.place_error("solar", cell, me) == "" and Hex.distance(cell, w.pad_cell) >= 2:
			f._host_place(Net.my_id, "solar", cell, 0)
			_log.append("host built solar at %s" % cell)
			break


func _fmt(r: Dictionary) -> String:
	return "success=%s collected=%s lost=%s time=%.1f bank=%s" % [r.get("success"), r.get("collected"), r.get("lost"), float(r.get("time", 0)), r.get("bank")]


func _report(s: Node) -> void:
	var w: PlanetWorld = s.world
	var built := 0
	for c in w.expansion_cells:
		if w.tiles[c].built:
			built += 1
	var lines := [
		"role=%s my_id=%d room=%s" % [role, Net.my_id, Net.room_code],
		"bank=%s" % [Game.bank],
		"packs=%s" % [Game.packs],
		"expansions_built=%d" % built,
		"phase=%s liquid=%.2f pad_level=%d" % [Expedition.Phase.keys()[s.expedition.phase], w.liquid_level, w.pad_level()],
	]
	for i in _results.size():
		lines.append("run%d: %s" % [i + 1, _fmt(_results[i])])
	lines.append("planet=%s unlocked=%s parts=%s" % [Game.planet, Game.unlocked, Game.ship_parts])
	lines.append("hazard_events=%s" % [s.hazards.events])
	for l in _log:
		lines.append("log: " + l)
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://autotest_%s.png" % role)
	var f := FileAccess.open("user://autotest_%s.txt" % role, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	await get_tree().create_timer(3.0).timeout
	get_tree().quit(0)
