extends Node3D
## One planet visit, shared by both players.
##
## HOST owns the truth: player positions (from inputs), node health, backpacks,
## the shared bank, built tiles and the Expedition (tide, shared oxygen, suits).
## It sends events ("hit", "deposit", "caught", ...) plus a 20 Hz snapshot.
## CLIENTS predict their own movement, interpolate everyone else and play every
## event's effects, so both screens show the same world.

const SPEED := 5.0 * 1.3          ## a bit quicker: tiles are 1.45x wider
const SEND_RATE := 20.0
const HARVEST_RANGE := 1.35 * Hex.SIZE
const SWING_TIME := 0.45
const DEPOSIT_RANGE := 1.6 * Hex.SIZE
const DEPOSIT_INTERVAL := 0.1
const BUILD_RANGE := 1.5 * Hex.SIZE
const BUILD_TIME := 1.0
const CAM_OFFSET := Vector3(0, 10.5, 8.0) * 1.12
const REPAIR_RANGE := 1.0 * Hex.SIZE
const REPAIR_TIME := 1.5
const TRAVEL_TIME := 2.8
const ARRIVE_TIME := 1.9
const STATION_RANGE := 1.2 * Hex.SIZE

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
var hazards: Hazards
var _repair_progress := {}   ## part -> 0..1 (host computes, clients mirror)
var _proposal := {}          ## star map course proposal {planet, by, by_name, cost}
var _map_key := ""
var _leaving := false        ## travelling: ignore the network until the next scene loads
var _got_snapshot := false
var _hello_t := 1.0
var _cam_override := false
var _arrive_t := 0.0
var _vote := {}              ## risky-tech vote in progress (host-authoritative, mirrored)
var _yield_acc := {}         ## host: id -> fractional bonus items (solar sails)
var _sun: SunRig
var _panel_key := ""
var _cam_yaw := 0.0          ## camera orbit around the player (Z/C or right-drag)
var _jumps := {}             ## id -> _time the jump started (a jump clears one extra level)
const JUMP_T := 0.55
var _shake := 0.0            ## camera trauma 0..1 (squared for the offset)
var _pings := []             ## [{node, id, pos, until}]
var _tip_t := 0.0
var _scene_t := 0.0
var _step_sound_t := 0.0
const PING_TIME := 4.2
var _vote_sig := ""
var _vote_heard := {}
var factory: Factory          ## Umbra only
var _earth_lost := false


func _ready() -> void:
	world = PlanetWorld.new()
	world.name = "World"
	add_child(world)
	planet_id = Game.planet
	var def := Planets.get_def(planet_id)
	world.setup(def)
	if planet_id == "earth" and Net.is_host:
		Game.earth_pad = world.pad_level()
	for e in Game.built_tiles.get(planet_id, []):
		world.build_tile(Vector2i(int(e[0]), int(e[1])), false)
	expedition = Expedition.new()
	expedition.name = "Expedition"
	add_child(expedition)
	expedition.setup(self, world)
	hazards = Hazards.new()
	hazards.name = "Hazards"
	world.add_child(hazards)
	hazards.setup(self, world)
	_stockpile_anchor = Node3D.new()
	_stockpile_anchor.position = world.stockpile_pos + Vector3(0, -0.4, 0)
	world.add_child(_stockpile_anchor)
	_camera = Camera3D.new()
	_camera.fov = 45
	add_child(_camera)
	# The swollen sun and its shield hang in the sky of every world.
	_sun = SunRig.new()
	_camera.add_child(_sun)
	_sun.position = Vector3(8.0, 3.85, -14.0)
	_sun.scale = Vector3.ONE * 0.2
	hud = Hud.new()
	add_child(hud)
	hud.liquid_color = world.def.liquid_color
	hud.next_pressed.connect(_on_next_pressed)
	hud.menu_pressed.connect(func(): Game.return_to_menu("You left the game."))
	hud.map_pressed.connect(_open_map)
	hud.star_map.propose.connect(_on_propose)
	hud.star_map.vote.connect(_on_vote)
	hud.star_map.closed.connect(_close_map)
	hud.station_panel.buy.connect(_request_buy)
	hud.station_panel.vote_start.connect(_request_vote)
	hud.station_panel.closed.connect(func(): hud.station_panel.visible = false)
	hud.vote_panel.cast.connect(_cast_vote)
	hud.station_panel.look.connect(_choose_look)
	if planet_id == "umbra":
		factory = Factory.new()
		factory.name = "Factory"
		world.add_child(factory)
		factory.setup(self, world)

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
	Fx.prewarm(world, world.ship.position + Vector3(0, 1.0, 0))
	_send_look()
	if Net.is_host and not Game.visited.has(planet_id):
		Game.visited.append(planet_id)
		# Give guests time to load the scene before celebrating.
		get_tree().create_timer(3.0).timeout.connect(func():
			if is_inside_tree():
				host_achievements({}))
	if Game.arriving and Game.crashing:
		Game.arriving = false
		Game.crashing = false
		_crash_landing()
	elif Game.arriving:
		Game.arriving = false
		_arrive()
	else:
		_welcome()


## Landing sequence after travelling here.
func _arrive() -> void:
	_arrive_t = ARRIVE_TIME
	hud.set_fade(1.0)
	hud.fade_to(0.0, 0.9)
	world.play_landing(ARRIVE_TIME - 0.1)
	var me: Node3D = avatars.get(Net.my_id)
	if me:
		_camera.position = me.position + CAM_OFFSET * 2.4
		_camera.look_at(me.position)
	Audio.play("launch", -6.0, 0.8)
	get_tree().create_timer(ARRIVE_TIME - 0.15).timeout.connect(func():
		if not is_inside_tree():
			return
		shake(0.55)
		Audio.play("land", -4.0, 0.8)
		for i in 10:
			var a := TAU * i / 10.0
			Fx.puff(world, world.ship.position + Vector3(cos(a), 0.1, sin(a)) * 1.3, Color(0.85, 0.8, 0.7, 0.8), 3, 0.5, 1.2))
	get_tree().create_timer(ARRIVE_TIME).timeout.connect(_welcome)


## Act 3 opening: the ship comes down hard on Umbra.
func _crash_landing() -> void:
	_arrive_t = ARRIVE_TIME + 1.2
	hud.set_fade(1.0)
	hud.fade_to(0.0, 0.6)
	Audio.set_siren(true)
	world.play_landing(ARRIVE_TIME - 0.1)
	var me: Node3D = avatars.get(Net.my_id)
	if me:
		_camera.position = me.position + CAM_OFFSET * 2.8
		_camera.look_at(me.position)
	shake(0.6)
	Audio.play("launch", -2.0, 0.6)
	hud.toast("MAYDAY - the drive is gone - going down on the moon!")
	get_tree().create_timer(ARRIVE_TIME - 0.15).timeout.connect(func():
		if not is_inside_tree():
			return
		shake(1.0)
		Audio.set_siren(false)
		Audio.play("land", 0.0, 0.6)
		Audio.play("caught", -2.0, 0.8)
		for i in 18:
			var a := TAU * i / 18.0
			Fx.puff(world, world.ship.position + Vector3(cos(a), 0.1, sin(a)) * randf_range(0.8, 2.2), Color(0.35, 0.33, 0.33, 0.9), 3, 0.7, 2.0)
		Fx.burst(world, world.ship.position + Vector3(0, 0.6, 0), Color(1.0, 0.55, 0.2), 30, 1.8))
	get_tree().create_timer(ARRIVE_TIME + 1.2).timeout.connect(func():
		if not is_inside_tree():
			return
		hud.toast("Crash-landed on UMBRA. The Lumen Drive is slag - only SUNSEEDS can rebuild it.")
		hud.coach("Press B to build. Drills go on ore, belts carry it, machines refine it. Power everything.", 9.0))
	get_tree().create_timer(ARRIVE_TIME + 7.0).timeout.connect(func():
		if is_inside_tree():
			hud.toast("Salvage recovered: 18 plates, 6 glass. Spend it wisely - everything else has to be made."))


func _welcome() -> void:
	if not is_inside_tree():
		return
	var d := world.def
	if d.id == "umbra":
		if Game.moon != "escaped":
			hud.toast("Umbra. Synthesise 3 Sunseeds and rebuild the LUMEN DRIVE. Press B to build.")
		else:
			hud.toast("Umbra: your factory kept everything you built. Sunseeds power shield segments 10-12.")
		return
	if d.id == "earth":
		if not Game.ship_repaired():
			hud.toast("The ship is wrecked. Repair the Engine, Hull and Antenna")
		return
	hud.toast("%s: %s" % [d.display_name, d.blurb])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_cam_yaw -= event.relative.x * 0.008
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_ESCAPE:
			if hud.station_panel.visible:
				hud.station_panel.visible = false
			elif hud.star_map.visible:
				_close_map()
			else:
				hud.toggle_pause()
		KEY_SPACE:
			if _time - float(_jumps.get(Net.my_id, -9.0)) > JUMP_T:
				_jumps[Net.my_id] = _time
				Net.send_to_host("jump")
		KEY_Q:
			_drop_ping()
		KEY_L:
			hud.pause_panel.visible = false
			hud.logbook.toggle()
		KEY_M, KEY_TAB:
			if hud.star_map.visible:
				_close_map()
			else:
				_open_map()
		KEY_E:
			if hud.station_panel.visible:
				hud.station_panel.visible = false
			else:
				var st := _near_station()
				if st != "" and not expedition.is_running():
					hud.star_map.visible = false
					hud.station_panel.open(st)
					_panel_key = ""
					Audio.play("click")
		KEY_Y:
			if not _vote.is_empty():
				_cast_vote(true)
			elif hud.star_map.visible and not _proposal.is_empty() and int(_proposal.by) != Net.my_id:
				_on_vote(true)
		KEY_N:
			if not _vote.is_empty():
				_cast_vote(false)
			elif hud.star_map.visible and not _proposal.is_empty():
				_on_vote(false)
		KEY_F6:
			if OS.is_debug_build():
				_debug("rich")
		KEY_F7:
			if OS.is_debug_build():
				_debug("repair")
		KEY_F8:
			if OS.is_debug_build():
				_debug("unlock")
		KEY_F9:
			# Debug builds only: push the tide 20 s forward.
			if OS.is_debug_build():
				_debug("tide")
		KEY_F10:
			if OS.is_debug_build():
				_debug("oxygen")
		KEY_F12:
			# Debug builds only: crash straight onto Umbra.
			if OS.is_debug_build():
				_debug("moon")
		KEY_F11:
			# Debug builds only: this window keeps "holding E", so one person
			# with two windows on one keyboard can still launch together.
			if OS.is_debug_build():
				Game.debug_hold = not Game.debug_hold
				hud.toast("[debug] auto-hold E %s" % ("ON" if Game.debug_hold else "OFF"))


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
			Game.sea += 0.5
			hud.toast("[debug] Earth sea +0.5 m")
		"moon":
			if planet_id == "umbra" or not (expedition.is_over() or expedition.phase == Expedition.Phase.LANDED):
				hud.toast("[debug] moon jump only works while landed")
				return
			for part in Planets.SHIP_PARTS:
				if not Game.ship_parts.get(part, false):
					_do_repair(part, false)
			Game.unlocked = Planets.ORDER.duplicate()
			Game.moon = ""
			planet_id = "mire"     # pretend the crew is leaving Mire
			_proposal = { "planet": "earth", "by": Net.my_id, "by_name": "debug", "cost": {} }
			for id in avatars:
				targets[id] = world.cell_center(world.pad_cell)
			_host_travel()
		"oxygen":
			expedition.oxygen = 5.0
			hud.toast("[debug] oxygen set to 5%")
		"repair":
			for part in Planets.SHIP_PARTS:
				if not Game.ship_parts.get(part, false):
					_do_repair(part, false)
		"rich":
			for r in Planets.RESOURCES:
				Game.bank[r] = int(Game.bank.get(r, 0)) + 40
			_broadcast_progress("[debug] +40 of every material", {})
		"unlock":
			for part in Planets.SHIP_PARTS:
				if not Game.ship_parts.get(part, false):
					_do_repair(part, false)
			Game.unlocked = Planets.ORDER.duplicate()
			var data := { "unlocked": Game.unlocked, "bank": Game.bank, "note": "[debug] all planets unlocked" }
			Net.broadcast("campaign", data)
			_apply_campaign(data)


# ============================================================== input & movement

func _read_input() -> Vector2:
	if Game.debug_input != null:
		return Game.debug_input
	if not get_window().has_focus():
		return Vector2.ZERO
	var v := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	v = v.normalized() if v.length() > 1.0 else v
	return v.rotated(-_cam_yaw)   # W always walks away from the camera


func _read_hold() -> bool:
	if Game.debug_hold:
		return true
	return get_window().has_focus() and Input.is_physical_key_pressed(KEY_E)


func _jump_h(id: int) -> float:
	var t := (_time - float(_jumps.get(id, -9.0))) / JUMP_T
	return 4.4 * t * (1.0 - t) if t < 1.0 else 0.0


func _move(p: Vector3, dir: Vector2, delta: float, id := Net.my_id) -> Vector3:
	# Mid-jump you clear one extra level of cliff.
	var up := PlanetWorld.STEP_UP + (1 if _jump_h(id) > 0.0 else 0)
	var np := world.try_move(p, Vector3(dir.x, 0, dir.y) * SPEED * Upgrades.move_mult() * delta, up)
	np.y = world.surface_y(np)
	return np


func _physics_process(delta: float) -> void:
	_time += delta
	var input := _read_input()
	var hold := _read_hold()
	if _leaving:
		return
	if expedition.is_dead(Net.my_id) or expedition.is_over() or _arrive_t > 0.0:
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
			targets[id] = _move(targets.get(id, avatars[id].position), _inputs.get(id, Vector2.ZERO), delta, id)
		if not expedition.is_over():
			_host_harvest(delta)
			_host_deposit(delta)
			_host_build(delta)
			_host_repair(delta)
		_host_regrow()
		expedition.tick(delta, avatars.keys())
		hazards.host_tick(delta, expedition.is_running(), avatars.keys())
		if factory:
			factory.host_tick(delta, expedition.is_running())    # only during a shift: the tide is the price
		if not _vote.is_empty():
			_vote.ends_in = float(_vote.ends_in) - delta
			if _vote.ends_in <= 0.0:
				_end_vote(false, "Time ran out - nobody installs anything without both crew agreeing")
		if Game.earth_lost() and not _earth_lost:
			Net.broadcast("earth_lost", [])
			_apply_earth_lost()
		if not _proposal.is_empty() and _can_travel() != "":
			_cancel_proposal(_can_travel())
		if tick:
			_broadcast_state()
	else:
		if not _got_snapshot:
			_hello_t -= delta
			if _hello_t <= 0.0:
				_hello_t = 1.0
				Net.send_to_host("hello")    # the host may still have been travelling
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
	if _arrive_t > 0.0:
		_arrive_t -= delta
		if _arrive_t <= 0.0:
			for id in avatars:
				Fx.burst(world, avatars[id].position + Vector3(0, 0.6, 0), Color(1, 0.9, 0.6), 14, 0.9)
	for id in avatars:
		var a: Avatar = avatars[id]
		a.visible = not expedition.is_dead(id) and _arrive_t <= 0.0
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
		a.position.y = lerpf(a.position.y, world.surface_y(a.position) + _jump_h(id), 1.0 - exp(-16.0 * delta))
	var me: Node3D = avatars.get(Net.my_id)
	if get_window().has_focus():
		_cam_yaw += (float(Input.is_physical_key_pressed(KEY_Z)) - float(Input.is_physical_key_pressed(KEY_C))) * 1.8 * delta
	if me and not _cam_override:
		var off := CAM_OFFSET.rotated(Vector3.UP, _cam_yaw)
		# Follow the feet, not the jump arc, so jumping doesn't bob the camera.
		var feet := Vector3(me.position.x, world.surface_y(me.position), me.position.z)
		_camera.position = _camera.position.lerp(feet + off, 1.0 - exp(-(2.5 if _arrive_t > 0.0 else 5.0) * delta))
		_camera.look_at(_camera.position - off + Vector3(0, 0.6, 0))
	_shake = maxf(0.0, _shake - delta * 1.6)
	var k2 := _shake * _shake
	_camera.h_offset = k2 * 0.45 * sin(_time * 47.0)
	_camera.v_offset = k2 * 0.35 * cos(_time * 39.0)
	_scene_t += delta
	_update_pointers()
	_tip_t -= delta
	if _tip_t <= 0.0:
		_tip_t = 0.3
		_update_tips()
	if _leaving:
		return
	_update_ghosts()
	_update_expedition_hud()
	_update_map()
	_update_station_panel()


# ============================================================== host rules

func _host_harvest(delta: float) -> void:
	for id in avatars:
		_swing_cd[id] = _swing_cd.get(id, 0.0) - delta
		if _swing_cd[id] > 0.0 or expedition.is_dead(id):
			continue
		var pack: Array = Game.packs.get(id, [])
		if pack.size() >= Game.pack_capacity:
			continue
		var n := _nearest_node(targets[id], HARVEST_RANGE, _inputs.get(id, Vector2.ZERO))
		if n.is_empty():
			continue
		_swing_cd[id] = SWING_TIME / Upgrades.harvest_mult()
		expedition.harvesting[id] = SWING_TIME + 0.2
		n.hp -= 1
		pack.append(n.resource)
		# Solar sails / Unstable orbit: bonus items on top of each hit.
		_yield_acc[id] = minf(_yield_acc.get(id, 0.0) + Upgrades.yield_bonus(), 3.0)
		while _yield_acc[id] >= 1.0 and pack.size() < Game.pack_capacity:
			_yield_acc[id] -= 1.0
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
			Game.save_game()
		elif prog > 0.0:
			_build_progress[c] = prog
		else:
			_build_progress.erase(c)


func _host_repair(delta: float) -> void:
	if planet_id != "earth":
		return
	for part in world.repair_markers.keys():
		var mk: Dictionary = world.repair_markers[part]
		var cost: Dictionary = Planets.SHIP_PARTS[part].cost
		var standing := false
		for id in avatars:
			if not expedition.is_dead(id) and flat_dist(targets[id], mk.pos) < REPAIR_RANGE and _inputs.get(id, Vector2.ZERO).length() < 0.1:
				standing = true
		var prog: float = _repair_progress.get(part, 0.0)
		if standing and Game.can_afford(cost):
			prog += delta / REPAIR_TIME
		else:
			prog = maxf(0.0, prog - delta * 2.0)
		if prog >= 1.0:
			_repair_progress.erase(part)
			_do_repair(part, true)
		elif prog > 0.0:
			_repair_progress[part] = prog
		else:
			_repair_progress.erase(part)


func _do_repair(part: String, pay: bool) -> void:
	if pay:
		Game.spend(Planets.SHIP_PARTS[part].cost)
	var msg := [part, Game.bank]
	Net.broadcast("repaired", msg)
	host_achievements.call_deferred({})
	_apply_repaired(msg)
	Game.save_game()


# ============================================================== star map & travel

## "" when the crew may set a course, otherwise why not.
func _can_travel() -> String:
	if not Game.ship_repaired():
		return "Repair the ship first: Engine, Hull and Antenna."
	if planet_id == "umbra" and Game.moon != "escaped":
		return "The Lumen Drive is slag. Rebuild it at the drive console with 3 Sunseeds."
	if expedition.is_over():
		return ""
	if expedition.phase != Expedition.Phase.LANDED:
		return "Courses can only be set before heading out or after an expedition ends."
	for id in avatars:
		if expedition.is_dead(id) or not world.on_pad(_pos(id)):
			return "Both crew must be standing on the ship pad."
	return ""


func _pos(id: int) -> Vector3:
	if Net.is_host:
		return targets.get(id, avatars[id].position)
	return avatars[id].position


func _open_map() -> void:
	if not Game.ship_repaired():
		hud.toast("The ship can't fly yet - repair it first")
		Audio.play("error", -6.0)
		return
	if planet_id == "umbra" and Game.moon != "escaped":
		hud.toast("The drive is dead. Build a factory, synthesise 3 Sunseeds and rebuild it at the LUMEN DRIVE console")
		Audio.play("error", -6.0)
		return
	hud.star_map.visible = true
	_map_key = ""
	_update_map()
	Audio.play("click")


func _close_map() -> void:
	hud.star_map.visible = false
	if not _proposal.is_empty() and int(_proposal.by) == Net.my_id:
		_on_vote(false)


func _update_map() -> void:
	if not hud.star_map.visible:
		return
	var reason := _can_travel()
	var key := str([_proposal, reason, Game.bank, Game.unlocked, planet_id])
	if key != _map_key:
		_map_key = key
		hud.star_map.refresh(planet_id, Game.unlocked, _proposal, Net.my_id, reason)


func _on_propose(id: String) -> void:
	if Net.is_host:
		_host_propose(Net.my_id, id)
	else:
		Net.send_to_host("propose", id)


func _on_vote(yes: bool) -> void:
	if Net.is_host:
		_host_vote(Net.my_id, yes)
	else:
		Net.send_to_host("vote", yes)


func _host_propose(from: int, id: String) -> void:
	var known := Planets.ORDER.has(id) or (id == "umbra" and Game.moon == "escaped")
	if not _proposal.is_empty() or id == planet_id or not known:
		return
	var reason := _can_travel()
	if reason != "":
		_send_toast(from, reason)
		return
	var cost := {}
	if not Game.unlocked.has(id) and id != "umbra":
		var idx := Planets.ORDER.find(id)
		if not Game.unlocked.has(Planets.ORDER[idx - 1]):
			return
		cost = Planets.info(id).unlock_cost
		if not Game.can_afford(cost):
			_send_toast(from, "Not enough in the bank for that ship upgrade")
			return
	_proposal = { "planet": id, "by": from, "by_name": Net.players.get(from, "Player"), "cost": cost }
	if avatars.size() <= 1:
		_host_travel()    # solo: nobody else to ask
		return
	Net.broadcast("proposal", _proposal)
	_apply_proposal(_proposal)


func _host_vote(from: int, yes: bool) -> void:
	if _proposal.is_empty():
		return
	if not yes:
		_cancel_proposal("%s declined the course" % Net.players.get(from, "Crewmate") if from != int(_proposal.by) else "Course cancelled")
		return
	if from == int(_proposal.by):
		return    # the other crewmate has to agree
	_host_travel()


func _cancel_proposal(why: String) -> void:
	_proposal = {}
	var data := { "why": why }
	Net.broadcast("proposal", data)
	_apply_proposal(data)


func _host_travel() -> void:
	var reason := _can_travel()
	var cost: Dictionary = _proposal.get("cost", {})
	if reason != "" or not Game.can_afford(cost):
		_cancel_proposal(reason if reason != "" else "Not enough in the bank for that ship upgrade")
		return
	Game.spend(cost)
	var dest: String = _proposal.planet
	if not Game.unlocked.has(dest):
		Game.unlocked.append(dest)
	# Anything still in a backpack goes into the ship's hold.
	for id in Game.packs:
		for r in Game.packs[id]:
			Game.bank[r] = int(Game.bank.get(r, 0)) + 1
		Game.packs[id] = []
	_proposal = {}
	var crash := false
	if planet_id == "mire" and Game.moon == "":
		# Act 3: a flare cripples the ship on the way out of Mire, whatever the course.
		crash = true
		dest = "umbra"
		Game.moon = "crashed"
		if not Game.unlocked.has("umbra"):
			Game.unlocked.append("umbra")
		Game.factory = []
		for r in FactoryData.SALVAGE:
			Game.bank[r] = int(Game.bank.get(r, 0)) + int(FactoryData.SALVAGE[r])
	var data := { "planet": dest, "bank": Game.bank, "unlocked": Game.unlocked, "upgraded": not cost.is_empty(),
		"crash": crash, "moon": Game.moon }
	Net.broadcast("travel", data)
	_apply_travel(data)
	Game.save_game()


func _send_toast(id: int, text: String) -> void:
	if id == Net.my_id:
		hud.toast(text)
	else:
		Net.send_to(id, "toast", text)


func _apply_proposal(p: Dictionary) -> void:
	_proposal = p if p.has("planet") else {}
	if _proposal.is_empty():
		if p.has("why"):
			hud.toast(str(p.why))
	elif int(_proposal.by) != Net.my_id:
		hud.star_map.visible = true
		hud.toast("%s wants to fly to %s - confirm on the star map (Y / N)" % [_proposal.by_name, Planets.info(_proposal.planet).display_name])
		Audio.play("warn", -4.0)
	_map_key = ""
	_update_map()


func _apply_travel(data: Dictionary) -> void:
	_leaving = true
	Game.set_bank(data.bank)
	Game.unlocked = data.unlocked
	Game.planet = str(data.planet)
	Game.arriving = true
	Game.moon = str(data.get("moon", Game.moon))
	Game.crashing = bool(data.get("crash", false))
	for id in Game.packs:
		Game.packs[id] = []
	hud.star_map.visible = false
	hud.hide_results()
	hud.set_launch("", 0.0)
	hud.set_danger(0.0)
	var dest := Planets.info(Game.planet).display_name
	hud.toast(("Ship upgraded! " if data.get("upgraded", false) else "") + "Course set for " + dest)
	if Game.crashing:
		# Halfway up, the flare hits.
		get_tree().create_timer(1.1).timeout.connect(func():
			if not is_inside_tree():
				return
			hud.toast("SOLAR FLARE! The drive is overloading - brace for impact!")
			Audio.play("warn", 0.0, 0.7)
			Audio.set_siren(true)
			shake(1.0))
	Audio.set_siren(false)
	Audio.play("launch")
	for id in avatars:   # crew boards the ship
		var a: Avatar = avatars[id]
		var tw := a.create_tween()
		tw.tween_property(a, "position", world.ship.position + Vector3(0, 0.6, 0), 0.45).set_trans(Tween.TRANS_QUAD)
		tw.parallel().tween_property(a, "scale", Vector3.ONE * 0.05, 0.45)
	world.play_takeoff()
	_cam_override = true
	var from := _camera.position
	var pad := world.ship.position
	var tw := create_tween()
	tw.tween_interval(0.4)
	tw.tween_method(func(t: float):
		_camera.position = from.lerp(pad + Vector3(0, 18, 20), t * t)
		_camera.look_at(world.ship.position + Vector3(0, 1.5, 0)), 0.0, 1.0, TRAVEL_TIME - 0.4)
	get_tree().create_timer(1.7).timeout.connect(func(): hud.fade_to(1.0, 0.9))
	get_tree().create_timer(TRAVEL_TIME).timeout.connect(_play_travel_cutscene)


## Between worlds: ship -> hot sun -> melting Earth -> destination. Skipped by the autotests.
func _play_travel_cutscene() -> void:
	if Game.debug_input != null:
		get_tree().change_scene_to_file(Game.PLANET_SCENE)
		return
	var cut := TravelCutscene.new()
	cut.dest = Game.planet
	hud.add_child(cut)
	cut.finished.connect(func(): get_tree().change_scene_to_file(Game.PLANET_SCENE))


func _apply_repaired(msg: Array) -> void:
	var part: String = msg[0]
	Game.ship_parts[part] = true
	Game.set_bank(msg[1])
	_repair_progress.erase(part)
	world.repair_part(part)
	Audio.play("build")
	var done := 0
	for p in Planets.SHIP_PARTS:
		if Game.ship_parts.get(p, false):
			done += 1
	if Game.ship_repaired():
		hud.toast("The ship is repaired! Stand on the pad together and press M for the star map")
		Audio.play("launch", -6.0, 1.3)
	else:
		hud.toast("%s repaired (%d/3)" % [Planets.SHIP_PARTS[part].name, done])
	_refresh_hud()


func _apply_campaign(data: Dictionary) -> void:
	Game.unlocked = data.get("unlocked", Game.unlocked)
	Game.set_bank(data.get("bank", Game.bank))
	if data.has("note"):
		hud.toast(str(data.note))
	_map_key = ""
	_refresh_hud()


# ============================================================== stations, upgrades, votes, ending

func _near_station() -> String:
	var me: Node3D = avatars.get(Net.my_id)
	if me == null or expedition.is_dead(Net.my_id):
		return ""
	for id in world.stations:
		if flat_dist(me.position, world.stations[id].pos) < STATION_RANGE:
			return id
	return ""


func _update_station_panel() -> void:
	var sp := hud.station_panel
	if not sp.visible:
		return
	if _near_station() != sp.station or expedition.is_running():
		sp.visible = false
		return
	var key := str([Game.bank, Game.upgrades, Game.risky, Game.shield, _vote.is_empty(), Game.looks.get(Net.my_id, {}),
		Game.achievements.size(), Game.unstable])
	if key != _panel_key:
		_panel_key = key
		sp.refresh(_vote)


func _request_buy(kind: String, id: String) -> void:
	if Net.is_host:
		_host_buy(Net.my_id, kind, id)
	else:
		Net.send_to_host("buy", { "kind": kind, "id": id })


func _request_vote(id: String, action: String) -> void:
	if Net.is_host:
		_host_vote_start(Net.my_id, id, action)
	else:
		Net.send_to_host("vote_start", { "id": id, "action": action })


func _cast_vote(yes: bool) -> void:
	if _vote.is_empty():
		return
	if Net.is_host:
		_host_vote_cast(Net.my_id, yes)
	else:
		Net.send_to_host("vote_cast", yes)


func _host_buy(from: int, kind: String, id: String) -> void:
	if kind == "drive":
		_host_drive(from)
		return
	if planet_id != "earth" or not Game.ship_repaired() or expedition.is_running():
		return
	var who: String = Net.players.get(from, "Crew")
	var note := ""
	match kind:
		"upgrade":
			if not Upgrades.NORMAL.has(id):
				return
			var cost := Upgrades.next_cost(id)
			if cost.is_empty() or not Game.can_afford(cost):
				_send_toast(from, "Not enough in the shared bank")
				return
			Game.spend(cost)
			Game.upgrades[id] = Upgrades.level(id) + 1
			Game.stat_add("upgrades")
			note = "%s upgraded %s to level %d" % [who, Upgrades.NORMAL[id].name, Upgrades.level(id)]
		"shield":
			if Game.shield >= Upgrades.SHIELD_SEGMENTS:
				return
			var cost := Upgrades.shield_cost()
			if not Game.can_afford(cost):
				_send_toast(from, "Not enough in the shared bank")
				return
			Game.spend(cost)
			Game.shield += 1
			note = "Sun shield segment %d/%d built!" % [Game.shield, Upgrades.SHIELD_SEGMENTS]
		"unstable":
			if not Game.completed:
				return
			Game.unstable = not Game.unstable
			note = ("UNSTABLE ORBIT engaged by %s: richer nodes" % who) if Game.unstable else "Back to a stable orbit"
		_:
			return
	_broadcast_progress(note, { "kind": kind, "id": id })
	Game.save_game()
	if kind == "shield" and Game.shield >= Upgrades.SHIELD_SEGMENTS and not Game.completed:
		_host_victory()


## Progress for the network: the factory travels in its own messages (it can be big).
func _net_progress() -> Dictionary:
	var d := Game.progress_state()
	d.erase("factory")
	return d


## Umbra: install 3 Sunseeds (and parts) in the drive and the ship can fly again.
func _host_drive(from: int) -> void:
	if planet_id != "umbra" or Game.moon == "escaped":
		return
	if not Game.can_afford(FactoryData.DRIVE_COST):
		_send_toast(from, "The drive needs " + PlanetWorld.cost_text(FactoryData.DRIVE_COST).trim_prefix("Build: "))
		return
	Game.spend(FactoryData.DRIVE_COST)
	Game.moon = "escaped"
	Game.stat_add("drive")
	_broadcast_progress("THE LUMEN DRIVE IS ALIVE! Press M for the star map - Umbra stays on it", { "kind": "drive" })
	Game.save_game()


func _broadcast_progress(note: String, fx: Dictionary) -> void:
	var data := { "p": _net_progress(), "note": note, "fx": fx }
	Net.broadcast("progress", data)
	_apply_progress(data)
	host_achievements({})


func _apply_progress(d: Dictionary) -> void:
	Game.apply_progress(d.get("p", {}))
	_sun.set_segments(Game.shield)
	world.set_shield_count(Game.shield)
	var fx: Dictionary = d.get("fx", {})
	if fx.get("kind", "") == "drive":
		world.fix_drive()
		Audio.play("launch", -2.0, 1.2)
		Audio.play("achieve", -2.0)
		shake(0.6)
		_map_key = ""
	if fx.get("kind", "") == "shield":
		Audio.play("shield", -4.0)
		shake(0.3)
	if fx.get("kind", "") == "shield" and world.stations.has("shield"):
		Fx.burst(world, world.stations.shield.pos + Vector3(0, 1.0, 0), Color(0.5, 0.95, 1.0), 30, 1.6)
		Audio.play("launch", -8.0, 1.4)
	elif fx.get("kind", "") == "upgrade" and world.stations.has("workshop"):
		Fx.burst(world, world.stations.workshop.pos + Vector3(0, 0.8, 0), Color(0.6, 1.0, 0.6), 20, 1.2)
		Audio.play("build")
	if str(d.get("note", "")) != "":
		hud.toast(str(d.note))
	_panel_key = ""
	_refresh_hud()


func _host_vote_start(from: int, id: String, action: String) -> void:
	if not _vote.is_empty() or not Upgrades.RISKY.has(id) or planet_id != "earth" or expedition.is_running():
		return
	if action == "install":
		if Upgrades.has(id):
			return
		if not Game.can_afford(Upgrades.RISKY[id].cost):
			_send_toast(from, "Not enough in the shared bank")
			return
	elif action == "remove":
		if not Upgrades.has(id):
			return
	else:
		return
	_vote = { "id": id, "action": action, "by": from, "by_name": Net.players.get(from, "Crew"),
		"votes": {}, "ends_in": Upgrades.VOTE_TIME }
	Net.broadcast("vote", _vote)
	_apply_vote(_vote)


func _host_vote_cast(from: int, yes: bool) -> void:
	if _vote.is_empty() or _vote.votes.has(str(from)):
		return
	_vote.votes[str(from)] = yes
	if not yes:
		_end_vote(false, "%s voted No" % Net.players.get(from, "Crew"))
		return
	Net.broadcast("vote", _vote)
	_apply_vote(_vote)
	for pid in Net.players:
		if not bool(_vote.votes.get(str(pid), false)):
			return
	_end_vote(true, "")


func _end_vote(ok: bool, why: String) -> void:
	var v := _vote
	_vote = {}
	var r: Dictionary = Upgrades.RISKY[v.id]
	if ok and v.action == "install" and not Game.can_afford(r.cost):
		ok = false
		why = "Not enough in the shared bank any more"
	var data := { "ok": ok, "why": why, "id": v.id, "action": v.action }
	Net.broadcast("vote_end", data)
	_apply_vote_end(data)
	if ok:
		if v.action == "install":
			Game.spend(r.cost)
			Game.risky[v.id] = true
		else:
			Game.risky.erase(v.id)
		_broadcast_progress("%s %s" % [r.name, "installed - both crew agreed" if v.action == "install" else "removed"], { "kind": "risky", "id": v.id })
		Game.save_game()


func _apply_vote(v: Dictionary) -> void:
	_vote = v
	hud.vote_panel.show_vote(v, Net.my_id, Net.players)
	_panel_key = ""
	var sig := str(v.get("id", "")) + str(v.get("action", ""))
	if sig != _vote_sig:
		_vote_sig = sig
		_vote_heard = {}
		Audio.play("vote", -4.0)
	var votes: Dictionary = v.get("votes", {})
	for key in votes:
		if not _vote_heard.has(key):
			_vote_heard[key] = true
			Audio.play("vote_yes" if bool(votes[key]) else "vote_no", -4.0)


func _apply_vote_end(d: Dictionary) -> void:
	_vote = {}
	_vote_sig = ""
	hud.vote_panel.visible = false
	_panel_key = ""
	if bool(d.ok):
		Audio.play("build")
	else:
		hud.toast("Vote failed: %s. %s not %s." % [str(d.why), Upgrades.RISKY[str(d.id)].name, "installed" if d.action == "install" else "removed"])
		Audio.play("error")


func _host_victory() -> void:
	Game.completed = true
	Game.completion_time = Game.play_time
	var st := Game.stats.duplicate()
	st["planets"] = Game.unlocked.size()
	st["sea"] = snappedf(Game.sea, 0.01)
	var data := { "stats": st, "time": Game.completion_time }
	Game.save_game()
	Net.broadcast("victory", data)
	_apply_victory(data)
	host_achievements({})


func _apply_earth_lost() -> void:
	if _earth_lost:
		return
	_earth_lost = true
	hud.toast("EARTH IS LOST - the sea has swallowed the launch pad")
	Audio.play("warn", 0.0, 0.7)
	shake(1.0)
	get_tree().create_timer(6.0).timeout.connect(func():
		if Net.is_host:
			Game.reset_progress()
			Game.save_game()
		Game.return_to_menu("The sea swallowed Earth's launch pad. Earth is lost - a new campaign begins."))


func _apply_victory(d: Dictionary) -> void:
	Game.completed = true
	hud.station_panel.visible = false
	hud.star_map.visible = false
	hud.toast("THE SUN SHIELD IS COMPLETE")
	Audio.play("launch", 0.0, 0.7)
	_sun.play_finale()
	shake(0.8)
	Audio.play("shield", 0.0, 0.7)
	get_tree().create_timer(4.5).timeout.connect(func():
		if is_inside_tree():
			hud.show_completion(d.get("stats", {}), float(d.get("time", 0.0))))


## After the ending the sea around Earth sits lower and rises more slowly.
func _host_regrow() -> void:
	for n in world.nodes:
		if not n.alive and _time >= n.get("regrow_at", INF):
			n.alive = true
			n.hp = n.max_hp
			Net.broadcast("regrow", n.id)
			_apply_regrow(n.id)


## While walking, only nodes roughly ahead count: brushing past trees doesn't fill your pack.
func _nearest_node(p: Vector3, max_dist: float, walk := Vector2.ZERO) -> Dictionary:
	var best := {}
	var best_d := max_dist
	for n in world.nodes:
		if not n.alive or n.locked or world.is_flooded(n.cell):
			continue
		var to := Vector2(n.pos.x - p.x, n.pos.z - p.z)
		if walk.length() > 0.1 and to.length() > 0.01 and walk.normalized().dot(to.normalized()) < 0.5:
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
	var rp := []
	for part in _repair_progress:
		rp.append([part, snappedf(_repair_progress[part], 0.01)])
	Net.broadcast("state", { "p": pos, "b": bp, "r": rp, "x": expedition.pack_state(), "sea": snappedf(Game.sea, 0.0001) })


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
		"canisters": cans, "results": expedition.results, "planet": planet_id, "unlocked": Game.unlocked,
		"parts": Game.ship_parts, "built_all": Game.built_tiles, "proposal": _proposal,
		"progress": _net_progress(), "vote": _vote, "looks": _looks_msg(),
		"factory": factory.full_list() if factory else [] })


func _on_next_pressed() -> void:
	if Net.is_host:
		Net.broadcast("restart")
		_apply_restart()


# ============================================================== events (both sides)

func _on_message(from_id: int, kind: String, data: Variant) -> void:
	if _leaving:
		return
	if kind.begins_with("f_"):
		if factory:
			factory.on_message(from_id, kind, data)
		return
	if Net.is_host:
		match kind:
			"input":
				if data is Array and data.size() >= 2:
					_inputs[from_id] = Vector2(float(data[0]), float(data[1])).limit_length(1.0)
					expedition.holding[from_id] = data.size() > 2 and int(data[2]) == 1
			"jump":
				_jumps[from_id] = _time
				Net.broadcast("jumped", from_id)
			"hello":
				_ensure_avatar(from_id)
				_send_snapshot(from_id)
			"debug":
				_host_debug(str(data))
			"propose":
				_host_propose(from_id, str(data))
			"vote":
				_host_vote(from_id, bool(data))
			"buy":
				_host_buy(from_id, str(data.get("kind", "")), str(data.get("id", "")))
			"vote_start":
				_host_vote_start(from_id, str(data.get("id", "")), str(data.get("action", "")))
			"vote_cast":
				_host_vote_cast(from_id, bool(data))
			"ping":
				if data is Array and data.size() >= 2:
					_host_ping(from_id, Vector3(float(data[0]), 0, float(data[1])))
			"look":
				if data is Dictionary:
					_host_look(from_id, data)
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
		"repaired": _apply_repaired(data)
		"proposal": _apply_proposal(data)
		"travel": _apply_travel(data)
		"campaign": _apply_campaign(data)
		"toast": hud.toast(str(data))
		"progress": _apply_progress(data)
		"vote": _apply_vote(data)
		"vote_end": _apply_vote_end(data)
		"victory": _apply_victory(data)
		"earth_lost": _apply_earth_lost()
		"ping": _apply_ping(data)
		"jumped":
			if int(data) != Net.my_id:
				_jumps[int(data)] = _time
		"looks": _apply_looks(data)
		"achieve": _apply_achieve(data)
		_: hazards.on_message(kind, data)


func _apply_state(data: Dictionary) -> void:
	Game.sea = float(data.get("sea", Game.sea))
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
	_repair_progress.clear()
	for e in data.get("r", []):
		_repair_progress[str(e[0])] = float(e[1])
	if data.has("x"):
		expedition.unpack_state(data.x)


func _apply_snapshot(data: Dictionary) -> void:
	_got_snapshot = true
	if data.has("progress"):
		Game.apply_progress(data.progress)
	if data.has("looks"):
		_apply_looks(data.looks)
		_sun.set_segments(Game.shield, false)
		world.set_shield_count(Game.shield)
	Game.unlocked = data.get("unlocked", Game.unlocked)
	Game.built_tiles = data.get("built_all", Game.built_tiles)
	for part in data.get("parts", {}):
		Game.ship_parts[part] = bool(data.parts[part])
	if str(data.get("planet", planet_id)) != planet_id:
		# The crew is on another planet (late join): load that one instead.
		Game.planet = str(data.planet)
		Game.set_bank(data.get("bank", {}))
		_leaving = true
		get_tree().change_scene_to_file.call_deferred(Game.PLANET_SCENE)
		return
	for part in Game.ship_parts:
		if Game.ship_parts[part]:
			world.repair_part(part, false)
	_apply_proposal(data.get("proposal", {}))
	if not data.get("vote", {}).is_empty():
		_apply_vote(data.vote)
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
	if factory:
		factory.apply_full(data.get("factory", []))
		if Game.moon == "escaped":
			world.fix_drive(false)    # joined after the drive was rebuilt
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
		if pid == Net.my_id:
			shake(0.22)
		var info: Dictionary = Planets.RESOURCES[res]
		Fx.fly_pickup(world, res, n.pos + Vector3(0, 0.7, 0), a, func():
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
		Fx.fly_pickup(world, res, a.position + Vector3(0, 1.0, 0), _stockpile_anchor, func():
			Fx.float_text(world, world.stockpile_pos + Vector3(0, 1.8, 0), "+1 " + info.name, info.color.lightened(0.3), 44)
			Audio.play("deposit", -6.0)
			hud.pulse_bank(res))
	_refresh_hud()


func _apply_built(msg: Array) -> void:
	var c := Vector2i(int(msg[0]), int(msg[1]))
	Game.set_bank(msg[2])
	_build_progress.erase(c)
	Game.record_built(planet_id, c)
	world.build_tile(c)
	Audio.play("build")
	shake(0.3)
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
		var what: String = { "tide": "the tide", "ice": "breaking ice" }.get(reason, "a suit failure")
		var name: String = Net.players.get(pid, "Player")
		Fx.float_text(world, a.position + Vector3(0, 2.0, 0), "Lost %d items!" % lost.size() if lost.size() > 0 else "Caught!", Color(1, 0.5, 0.4), 60)
		hud.toast("%s was caught by %s%s" % [name, what, (" and lost %d items" % lost.size()) if lost.size() > 0 else ""])
	var wet := reason == "tide" or reason == "ice"
	Audio.play("splash" if wet else "caught")
	if pid == Net.my_id:
		hud.flash(Color(0.2, 0.5, 1.0, 0.5) if wet else Color(0.8, 0.2, 0.2, 0.5))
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
	hazards.reset()
	_proposal = {}
	hud.hide_results()
	for id in avatars:
		var p := _spawn_point(id)
		targets[id] = p
		avatars[id].position = p
	_refresh_hud()


func on_phase_changed(p: int) -> void:
	hud.set_phase(Expedition.PHASE_TEXT[p], p)
	Audio.set_siren(p == Expedition.Phase.EVACUATE)
	var running := p in [Expedition.Phase.EXPLORING, Expedition.Phase.RISING, Expedition.Phase.EVACUATE]
	Audio.set_music("tense" if running else "calm")
	if p == Expedition.Phase.LAUNCHED:
		shake(0.45)
	elif p == Expedition.Phase.LOST:
		shake(0.7)
	match p:
		Expedition.Phase.EXPLORING:
			hud.toast("Shift started - the factory is running" if factory else "Expedition started - every minute away, Earth's sea keeps rising")
		Expedition.Phase.EVACUATE:
			hud.toast("EVACUATE - the sea is reaching the pad!")
			Audio.play("warn")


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
	Game.looks.erase(id)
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
	var c: Vector2i = around[[4, 3, 0, 2][index % 4]]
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
	a.stepped.connect(_on_step.bind(id))
	var lk: Dictionary = Game.looks.get(id, {})
	if not lk.is_empty():
		a.set_look(str(lk.get("suit", "")), str(lk.get("hat", "none")))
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
	hud.set_repair(Game.ship_parts, planet_id == "earth" and not Game.ship_repaired())
	hud.set_risky(Game.risky, Game.unstable)


func _update_ghosts() -> void:
	for c in world.expansion_cells:
		var t: Dictionary = world.tiles[c]
		if not t.built:
			world.set_ghost_state(c, Game.can_afford(t.cost), _build_progress.get(c, 0.0))
	for part in world.repair_markers:
		world.set_repair_state(part, Game.can_afford(Planets.SHIP_PARTS[part].cost), _repair_progress.get(part, 0.0))


func _update_expedition_hud() -> void:
	var e := expedition
	hud.set_oxygen(100.0 * e.oxygen / e.max_oxygen(), e.max_oxygen())
	var my_cell_level := -1
	var me: Avatar = avatars.get(Net.my_id)
	if me:
		var t = world.tiles.get(world.cell_at(me.position))
		my_cell_level = t.level if t else -1
	# The gauge always shows EARTH's sea, wherever the crew is.
	var rate := Upgrades.sea_rate()
	var sea_l := 0.6 + Game.sea
	var on_earth := planet_id == "earth"
	var tile_in := (my_cell_level - 0.12 - sea_l) / rate if on_earth and rate > 0.0 and my_cell_level >= 0 else -1.0
	hud.set_tide(sea_l, Game.earth_pad, my_cell_level if on_earth else -1, (Game.earth_pad - 0.12 - sea_l) / rate if rate > 0.0 else -1.0,
		Upgrades.gauge_level(), tile_in, Game.sea, rate)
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
		var missing := []
		for id in avatars:
			if id != Net.my_id and not e.is_dead(id) and not world.on_pad(avatars[id].position):
				missing.append(Net.players.get(id, "your crewmate"))
		if missing.is_empty():
			hud.set_launch("Hold E to %s  (%d/%d crew on the pad)" % ["seal the hab and end the shift" if factory else "launch", on_pad, avatars.size()], e.launch_progress)
		else:
			hud.set_launch("Waiting for %s to reach the pad  (%d/%d)" % [", ".join(missing), on_pad, avatars.size()], e.launch_progress)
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
		return "Unloading into the shared bank..." if pack.size() > 0 else ("Hub" if factory else "Stockpile") + ": unload here to bank materials safely"
	for c in world.expansion_cells:
		var t: Dictionary = world.tiles[c]
		if not t.built and not world.is_flooded(c) and flat_dist(me.position, Hex.to_world(c)) < BUILD_RANGE + 0.3:
			if Game.can_afford(t.cost):
				return "Stand still to raise this land (%s)" % PlanetWorld.cost_text(t.cost).trim_prefix("Build: ")
			return "Not enough in the bank: %s" % PlanetWorld.cost_text(t.cost).trim_prefix("Build: ")
	var st := _near_station()
	if st != "":
		if e.is_running():
			return "Base stations are closed during an expedition"
		return "Press E: %s" % PlanetWorld.STATION_INFO[st].title.capitalize()
	for part in world.repair_markers:
		var mk: Dictionary = world.repair_markers[part]
		if flat_dist(me.position, mk.pos) < REPAIR_RANGE + 0.3:
			var info: Dictionary = Planets.SHIP_PARTS[part]
			var cost := PlanetWorld.cost_text(info.cost).trim_prefix("Build: ")
			if Game.can_afford(info.cost):
				return "Stand still to repair the %s (%s)" % [info.name, cost]
			return "%s repair needs %s in the bank" % [info.name, cost]
	if e.is_running() and hazards.in_spores(me.position):
		return "Spore cloud! The shared oxygen drains much faster in here"
	if e.is_running() and world.cracked.has(world.cell_at(me.position)):
		return "Cracked ice - keep moving!"
	if pack.size() >= Game.pack_capacity:
		return "Backpack full! Bank it at the %s or launch" % ("Hub" if factory else "Stockpile")
	if e.phase == Expedition.Phase.LANDED and world.on_pad(me.position):
		if planet_id == "earth" and not Game.ship_repaired():
			return "Repair the ship: bank materials, then stand at the glowing markers on the pad"
		var tip: String = {
			"geysers": "Glowing tiles erupt a moment later - step off them!",
			"cracking_ice": "Cracked ice gives way a moment after you step on it",
			"spores": "Avoid the drifting spore clouds: they drain the shared oxygen",
		}.get(world.def.hazard_type, "Gold rings = rich nodes on low ground. Grab O2 canisters to refill the shared tank")
		return tip + ("   ·   M: star map" if Game.ship_repaired() else "")
	return ""


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ============================================================== feel: shake, steps, pings, tips

## Add camera trauma (0..1). Bigger events stack up to a full shake.
func shake(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.0)


func _on_step(pos: Vector3, id: int) -> void:
	if not is_instance_valid(world) or _arrive_t > 0.0:
		return
	var c := world.cell_at(pos)
	var t = world.tiles.get(c)
	if t == null:
		return
	var wet: bool = world.liquid_level > float(t.level) - 0.08
	if wet:
		Fx.puff(world, Vector3(pos.x, world.liquid_level * Hex.LEVEL_H + 0.05, pos.z), Color(world.def.foam_color, 0.85), 5, 0.2, 1.6)
	else:
		Fx.puff(world, pos + Vector3(0, 0.05, 0), Color(world.def.top_color(t.level).lightened(0.35), 0.7), 3, 0.18, 0.6)
	if id == Net.my_id and _scene_t - _step_sound_t > 0.18:
		_step_sound_t = _scene_t
		var kind: String = "splash" if wet else ({ "glacis": "step_snow", "cinder": "step_hard" }.get(planet_id, "step_grass"))
		Audio.play(kind, -24.0 if wet else -17.0, 1.4 if wet else 1.0)


## Q: drop a "come here" marker where the mouse points (or at your feet).
func _drop_ping() -> void:
	var me: Node3D = avatars.get(Net.my_id)
	if me == null or hud.menu_open():
		return
	var at := me.position
	var mouse := get_viewport().get_mouse_position()
	var rect := get_viewport().get_visible_rect()
	if rect.has_point(mouse):
		var from := _camera.project_ray_origin(mouse)
		var dir := _camera.project_ray_normal(mouse)
		var plane := Plane(Vector3.UP, me.position.y)
		var hit = plane.intersects_ray(from, dir)
		if hit != null and Vector2(hit.x - me.position.x, hit.z - me.position.z).length() < 18.0:
			at = hit
	if Net.is_host:
		_host_ping(Net.my_id, at)
	else:
		Net.send_to_host("ping", [snappedf(at.x, 0.01), snappedf(at.z, 0.01)])


func _host_ping(from_id: int, at: Vector3) -> void:
	var msg := [from_id, snappedf(at.x, 0.01), snappedf(at.z, 0.01)]
	Net.broadcast("ping", msg)
	_apply_ping(msg)


func _apply_ping(msg: Array) -> void:
	var id := int(msg[0])
	var pos := Vector3(float(msg[1]), 0, float(msg[2]))
	pos.y = world.surface_y(pos)
	var a: Avatar = avatars.get(id)
	var col: Color = a.suit_color() if a else Color.WHITE
	var who: String = Net.players.get(id, "Crew")
	var node := Fx.ping_marker(world, pos, col, "Come here!" if id == Net.my_id else who + ": come here!")
	_pings = _pings.filter(func(p): return int(p.id) != id)
	_pings.append({ "node": node, "id": id, "pos": pos + Vector3(0, 1.0, 0), "until": _scene_t + PING_TIME, "color": col, "who": who })
	Audio.play("ping", -2.0)
	if id != Net.my_id:
		hud.toast("%s wants you over here!" % who)


## Edge-of-screen arrows for the other player and any pings you can't see.
func _update_pointers() -> void:
	var items := []
	var r := get_viewport().get_visible_rect().size
	var targets_list := []
	for id in avatars:
		if id == Net.my_id or not avatars[id].visible:
			continue
		var a: Avatar = avatars[id]
		targets_list.append([a.position + Vector3(0, 1.0, 0), a.suit_color(), Net.players.get(id, "Crew")])
	_pings = _pings.filter(func(p): return _scene_t < float(p.until))
	for p in _pings:
		targets_list.append([p.pos, p.color, "Ping (%s)" % p.who])
	var margin := 34.0
	for t in targets_list:
		var wp: Vector3 = t[0]
		var behind := _camera.is_position_behind(wp)
		var sp := _camera.unproject_position(wp)
		if not behind and sp.x > margin and sp.x < r.x - margin and sp.y > margin and sp.y < r.y - margin:
			continue
		var centre := r * 0.5
		var d := sp - centre
		if behind:
			d = -d
		if d.length() < 1.0:
			d = Vector2(0, 1)
		# Clamp onto the screen border along the direction from the centre.
		var sx := (r.x * 0.5 - margin) / maxf(absf(d.x), 0.001)
		var sy := (r.y * 0.5 - margin) / maxf(absf(d.y), 0.001)
		var edge := centre + d * minf(sx, sy)
		var me: Node3D = avatars.get(Net.my_id)
		var dist := 0.0
		if me:
			dist = flat_dist(me.position, wp)
		items.append({ "pos": edge, "color": t[1], "text": "%s  %dm" % [t[2], int(dist)] })
	hud.set_pointers(items)


## First-time tips: one short line at a time, only when it matters.
func _update_tips() -> void:
	if hud.coach_text() != "" or _leaving or hud.menu_open():
		return
	var me: Avatar = avatars.get(Net.my_id)
	if me == null or _arrive_t > 0.0:
		return
	var e := expedition
	var pack: Array = Game.packs.get(Net.my_id, [])
	var running := e.is_running()
	var tip := ""
	if _scene_t > 1.5 and Settings.take_tip("move"):
		tip = "WASD to move. Walk up to trees and rocks: you harvest them automatically."
		if planet_id == "earth" and not Game.ship_repaired():
			tip = "Your ship is wrecked! " + tip
	elif not _vote.is_empty() or (not _proposal.is_empty() and hud.star_map.visible):
		if Settings.take_tip("confirm"):
			tip = "Big decisions need BOTH of you: press Y to agree or N to refuse."
	elif _near_station() == "wardrobe" and not running and Settings.take_tip("wardrobe"):
		tip = "Wardrobe: press E to choose a suit and hat. Achievements unlock more - press L for the Logbook."
	elif running and Settings.take_tip("oxygen"):
		tip = "The OXYGEN bar (top) is SHARED: it drains for both of you. Blue canisters refill it."
	elif pack.size() > 0 and Settings.take_tip("deposit"):
		tip = "Carry it to the %s to bank it for the crew, or launch with it. If your suit fails you drop what you're holding." % ("HUB" if factory else "STOCKPILE")
	elif running and Settings.take_tip("tide"):
		tip = "The gauge (right) is EARTH's sea. The sun melts the ice caps every minute, wherever you are. Shield segments slow it."
	elif running and world.on_pad(me.position) and _scene_t > 8.0 and Settings.take_tip("launch"):
		tip = "To %s, BOTH crew stand on the pad, then hold E." % ("end the shift" if factory else "launch")
	elif planet_id == "earth" and not Game.ship_repaired() and not running and Game.bank.values().reduce(func(a, b): return a + int(b), 0) >= 6 and Settings.take_tip("repair"):
		tip = "Repair the ship: stand on a glowing marker next to the ship to spend the bank."
	elif planet_id == "earth" and Game.ship_repaired() and not running and Settings.take_tip("stations"):
		tip = "Base online! Press E at the Workshop, the Risky Tech bench and the Shield Console."
	elif factory and _scene_t > 14.0 and factory.sim.buildings.size() <= 1 and int(Game.bank.get("ferrite", 0)) < 4 and Settings.take_tip("f_first"):
		tip = "No ferrite yet: mine the rusty rocks by hand and bank it at the Hub. Then press B and put a Drill (2) on an ore deposit."
	elif factory and factory.sim.buildings.size() >= 3 and Settings.take_tip("f_belts"):
		tip = "A belt pointing INTO a machine feeds it. A machine drops its output onto a belt leading AWAY from it. R turns a belt; drag to lay a line."
	elif factory and factory.sim.demand > factory.sim.supply + 0.01 and Settings.take_tip("f_power"):
		tip = "POWER IS LOW: every machine slows down. Build Solar panels (0), or Generators (9) fed with helium."
	elif factory and running and Settings.take_tip("f_tide"):
		tip = "Lumen only lies in the low craters. A machine drops its output onto a belt leading AWAY from it."
	elif factory and int(Game.bank.get("sunseed", 0)) > 0 and Settings.take_tip("f_seed"):
		tip = "A SUNSEED! The drive needs 3. Or press O in build mode to overclock a machine (+50% speed, more power)."
	elif avatars.size() > 1 and _scene_t > 40.0 and Settings.take_tip("ping"):
		tip = "Press Q to drop a 'come here' marker for your crewmate."
	if tip != "":
		hud.coach(tip)


# ============================================================== looks & achievements

## My saved look, falling back to the free default for my player slot.
func _my_look() -> Dictionary:
	var a: Avatar = avatars.get(Net.my_id)
	var suit := Settings.look_suit
	if suit == "" or not Cosmetics.SUITS.has(suit):
		suit = a.suit_id if a else "ember"
	return { "suit": suit, "hat": Settings.look_hat }


func _send_look() -> void:
	if Net.is_host:
		_host_look(Net.my_id, _my_look())
	else:
		Net.send_to_host("look", _my_look())


func _choose_look(kind: String, id: String) -> void:
	if not Cosmetics.is_unlocked(kind, id):
		Audio.play("error")
		return
	if kind == "suit":
		Settings.look_suit = id
	else:
		Settings.look_hat = id
	Settings.save()
	Audio.play("wear", -4.0)
	_send_look()


## Host: accept a look if this crew has unlocked it (else that slot's default).
func _host_look(from_id: int, look: Dictionary) -> void:
	var suit := str(look.get("suit", ""))
	var hat := str(look.get("hat", "none"))
	if not Cosmetics.is_unlocked("suit", suit):
		var a: Avatar = avatars.get(from_id)
		suit = a.suit_id if a and Cosmetics.is_unlocked("suit", a.suit_id) else Cosmetics.DEFAULT_SUITS[0]
	if not Cosmetics.is_unlocked("hat", hat):
		hat = "none"
	Game.looks[from_id] = { "suit": suit, "hat": hat }
	var msg := _looks_msg()
	Net.broadcast("looks", msg)
	_apply_looks(msg)


func _looks_msg() -> Dictionary:
	var out := {}
	for id in Game.looks:
		out[str(id)] = Game.looks[id]
	return out


func _apply_looks(d: Dictionary) -> void:
	for k in d:
		var id := int(k)
		var lk: Dictionary = d[k]
		Game.looks[id] = { "suit": str(lk.get("suit", "")), "hat": str(lk.get("hat", "none")) }
		var a: Avatar = avatars.get(id)
		if a:
			a.set_look(Game.looks[id].suit, Game.looks[id].hat)


## Host: award anything newly earned and tell both screens.
func host_achievements(ctx: Dictionary) -> void:
	if not Net.is_host:
		return
	var earned := Game.check_achievements(ctx)
	if earned.is_empty():
		return
	var msg := { "ids": earned, "all": Game.achievements.keys() }
	Net.broadcast("achieve", msg)
	_apply_achieve(msg)
	Game.save_game()


func _apply_achieve(d: Dictionary) -> void:
	for id in d.get("all", []):
		Game.achievements[str(id)] = true
	for id in d.get("ids", []):
		hud.achievement(str(id))
	_panel_key = ""
