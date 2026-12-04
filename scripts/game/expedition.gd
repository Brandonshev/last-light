class_name Expedition
extends Node
## One expedition on a planet:
##   LANDED -> EXPLORING -> RISING -> EVACUATE -> LAUNCHED | LOST
## The HOST runs tick() and is the only one that changes anything; clients get
## the numbers through the session's 20 Hz state and play the same effects.

enum Phase { LANDED, EXPLORING, RISING, EVACUATE, LAUNCHED, LOST }
const PHASE_TEXT := {
	Phase.LANDED: "LANDED  -  leave the pad to start the expedition",
	Phase.EXPLORING: "EXPLORING  -  the tide is calm, for now",
	Phase.RISING: "TIDE RISING  -  low ground floods first",
	Phase.EVACUATE: "EVACUATE!  Get back to the ship",
	Phase.LAUNCHED: "LAUNCHED",
	Phase.LOST: "THE PAD FLOODED",
}
const RESPAWN_TIME := 3.0
const LAUNCH_HOLD := 1.5
const PAD_REFILL := 14.0         ## oxygen % per second while anyone is on the pad
const SUFFOCATE_DAMAGE := 8.0    ## suit health per second with an empty tank
const SUIT_REPAIR := 20.0        ## suit health per second on the pad
const CANISTER_O2 := 25.0
const CANISTER_RANGE := 0.9 * Hex.SIZE

var session: Node
var world: PlanetWorld
var def: PlanetDef

var phase := Phase.LANDED
var elapsed := 0.0
var oxygen := 100.0
var health := {}                 ## id -> 0..100 suit integrity
var dead := {}                   ## id -> seconds until respawn
var launch_progress := 0.0
var holding := {}                ## host: id -> bool (launch key held)
var harvesting := {}             ## host: id -> seconds of "recently swung"
var canisters: Array = []        ## {id, cell, pos, taken, node}
var stats := { "collected": {}, "lost": {}, "time": 0.0 }
var results := {}
var min_o2 := 1.0             ## host: lowest shared oxygen fraction this expedition


func setup(s: Node, w: PlanetWorld) -> void:
	session = s
	world = w
	def = w.def
	world.set_liquid_level(def.liquid_start_level)


func is_running() -> bool:
	return phase in [Phase.EXPLORING, Phase.RISING, Phase.EVACUATE]


func is_over() -> bool:
	return phase in [Phase.LAUNCHED, Phase.LOST]


func is_dead(id: int) -> bool:
	return dead.has(id)


## Tide height (terrain levels) after `t` seconds: slow, then faster, and it
## reaches just over the pad when the time runs out.
func tide_level(t: float) -> float:
	var u := clampf(tide_clock(t) / def.tide_duration, 0.0, 1.2)
	var top := world.pad_level() + 0.3
	return def.liquid_start_level + (top - def.liquid_start_level) * pow(u, def.tide_power)


## Risky tech bends the tide clock: pumps delay it, solar sails speed it up.
func tide_clock(t: float) -> float:
	return maxf(0.0, t - Upgrades.tide_delay()) * Upgrades.tide_speed()


func run_length() -> float:
	return def.tide_duration / Upgrades.tide_speed() + Upgrades.tide_delay()


func time_left() -> float:
	return maxf(0.0, run_length() - elapsed)


func max_oxygen() -> float:
	return Upgrades.oxygen_max()


## Seconds from now until the liquid covers a tile of `level` (-1 if it never will).
func time_until_level(level: int) -> float:
	var top := world.pad_level() + 0.3
	var need := (level - 0.12 - def.liquid_start_level) / (top - def.liquid_start_level)
	if need <= 0.0:
		return 0.0
	if need > 1.2:
		return -1.0
	var clock := def.tide_duration * pow(need, 1.0 / def.tide_power)
	return maxf(0.0, clock / Upgrades.tide_speed() + Upgrades.tide_delay() - elapsed)


# ============================================================== host

func tick(delta: float, ids: Array) -> void:
	for id in ids:
		if not health.has(id):
			health[id] = 100.0
	match phase:
		Phase.LANDED:
			oxygen = max_oxygen()
			var all_off := ids.size() > 0
			for id in ids:
				if world.on_pad(session.targets[id]):
					all_off = false
			if all_off:
				_start()
		Phase.EXPLORING, Phase.RISING, Phase.EVACUATE:
			_tick_running(delta, ids)


func _start() -> void:
	min_o2 = 1.0
	elapsed = 0.0
	stats = { "collected": {}, "lost": {}, "time": 0.0 }
	_spawn_canisters()
	_set_phase(Phase.EXPLORING)


func _tick_running(delta: float, ids: Array) -> void:
	elapsed += delta
	stats.time = elapsed
	world.set_liquid_level(tide_level(elapsed))
	# Phase from the tide.
	var u := tide_clock(elapsed) / def.tide_duration
	if phase == Phase.EXPLORING and u >= def.calm_fraction:
		_set_phase(Phase.RISING)
	if phase != Phase.EVACUATE and (world.liquid_level >= world.pad_level() - 1.3 or time_left() <= Upgrades.evacuate_warning()):
		_set_phase(Phase.EVACUATE)
	# Shared oxygen: drains per player away from the ship, refills at the pad.
	var anyone_on_pad := false
	for id in ids:
		if dead.has(id):
			continue
		harvesting[id] = maxf(0.0, harvesting.get(id, 0.0) - delta)
		if world.on_pad(session.targets[id]):
			anyone_on_pad = true
			health[id] = minf(100.0, health[id] + SUIT_REPAIR * delta)
		else:
			var extra: float = session.hazards.oxygen_drain_at(session.targets[id]) if session.hazards else 0.0
			oxygen -= (def.o2_drain + (def.o2_harvest if harvesting[id] > 0.0 else 0.0)) * Upgrades.oxygen_drain_mult() * delta + extra * delta
	if anyone_on_pad:
		oxygen += PAD_REFILL * delta
	oxygen = clampf(oxygen, 0.0, max_oxygen())
	min_o2 = minf(min_o2, oxygen / max_oxygen())
	# Empty tank hurts everyone outside.
	for id in ids:
		if dead.has(id):
			continue
		var pos: Vector3 = session.targets[id]
		if oxygen <= 0.0 and not world.on_pad(pos):
			health[id] -= SUFFOCATE_DAMAGE * delta
		if world.is_flooded(world.cell_at(pos)):
			_caught(id, "tide")
		elif health[id] <= 0.0:
			_caught(id, "suit")
	# Respawns.
	for id in dead.keys():
		dead[id] -= delta
		if dead[id] <= 0.0:
			dead.erase(id)
			health[id] = 100.0
			var msg := [id]
			Net.broadcast("respawn", msg)
			session.apply_respawn(msg)
	# Canister pickups.
	for c in canisters:
		if c.taken:
			continue
		if world.is_flooded(c.cell):
			continue
		for id in ids:
			if not dead.has(id) and session.flat_dist(session.targets[id], c.pos) < CANISTER_RANGE:
				oxygen = minf(max_oxygen(), oxygen + CANISTER_O2)
				var msg := [c.id, id]
				Net.broadcast("canister", msg)
				apply_canister(msg)
				break
	# Launch: everyone alive on the pad, everyone holding the key.
	var ready := ids.size() > 0
	for id in ids:
		if dead.has(id) or not world.on_pad(session.targets[id]) or not holding.get(id, false):
			ready = false
	launch_progress = clampf(launch_progress + (delta / LAUNCH_HOLD if ready else -delta * 2.0), 0.0, 1.0)
	if launch_progress >= 1.0:
		_finish(true, ids)
	elif world.is_flooded(world.pad_cell):
		_finish(false, ids)


func _caught(id: int, reason: String) -> void:
	var pack: Array = Game.packs.get(id, [])
	for r in pack:
		stats.lost[r] = stats.lost.get(r, 0) + 1
	Game.packs[id] = []
	Game.stat_add("caught")
	dead[id] = RESPAWN_TIME
	health[id] = 0.0
	var msg := [id, reason, pack]
	Net.broadcast("caught", msg)
	session.apply_caught(msg)


func _finish(success: bool, ids: Array) -> void:
	for id in ids:
		var pack: Array = Game.packs.get(id, [])
		for r in pack:
			if success:
				Game.bank[r] = Game.bank.get(r, 0) + 1
				stats.collected[r] = stats.collected.get(r, 0) + 1
				Game.stat_add("items")
				Game.stat_add("banked_" + str(r))
			else:
				stats.lost[r] = stats.lost.get(r, 0) + 1
		Game.packs[id] = []
	launch_progress = 0.0
	Game.stat_add("expeditions")
	Game.stat_add("launches" if success else "floods")
	_set_phase(Phase.LAUNCHED if success else Phase.LOST)
	results = { "success": success, "collected": stats.collected, "lost": stats.lost,
		"time": snappedf(elapsed, 0.1), "bank": Game.bank, "planet": def.display_name }
	# Unstable orbit: score chasing, best haul per planet.
	var total := 0
	for r in stats.collected:
		total += int(stats.collected[r])
	if Game.unstable:
		results["unstable"] = true
		results["haul"] = total
		if success and total > int(Game.best_haul.get(def.id, 0)):
			Game.best_haul[def.id] = total
			results["new_best"] = true
		results["best"] = int(Game.best_haul.get(def.id, 0))
	session.host_achievements({ "success": success, "items": total, "time_left": time_left(),
		"min_o2": min_o2, "unstable": Game.unstable })
	Net.broadcast("results", results)
	session.apply_results(results)
	Game.save_game()


func record_collected(res: String) -> void:
	stats.collected[res] = stats.collected.get(res, 0) + 1
	Game.stat_add("items")
	Game.stat_add("banked_" + res)


func _spawn_canisters() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var busy := {}
	for n in world.nodes:
		busy[n.cell] = true
	var cands := []
	for c in world.tiles:
		var t: Dictionary = world.tiles[c]
		if t.built and not busy.has(c) and Hex.distance(c, world.pad_cell) >= 2 and t.level <= 3:
			cands.append(c)
	var list := []
	for i in def.o2_canisters:
		if cands.is_empty():
			break
		var c: Vector2i = cands.pop_at(rng.randi_range(0, cands.size() - 1))
		list.append([i, c.x, c.y])
	Net.broadcast("canisters", list)
	apply_canisters(list)


func _set_phase(p: Phase) -> void:
	if p == phase:
		return
	phase = p
	session.on_phase_changed(p)


## Restart on the same planet: tide out, nodes back, oxygen full.
func reset() -> void:
	phase = Phase.LANDED
	elapsed = 0.0
	oxygen = max_oxygen()
	launch_progress = 0.0
	dead.clear()
	for id in health:
		health[id] = 100.0
	for c in canisters:
		if is_instance_valid(c.node):
			c.node.queue_free()
	canisters.clear()
	results = {}
	world.set_liquid_level(def.liquid_start_level)
	world.reset_nodes()
	session.on_phase_changed(phase)


# ============================================================== shared (host + clients)

## Compact numbers for the 20 Hz state message.
func pack_state() -> Array:
	var h := []
	for id in health:
		h.append([id, snappedf(health[id], 0.1), 1 if dead.has(id) else 0])
	return [phase, snappedf(elapsed, 0.01), snappedf(world.liquid_level, 0.001), snappedf(oxygen, 0.1), snappedf(launch_progress, 0.01), h]


func unpack_state(a: Array) -> void:
	var p: int = int(a[0])
	elapsed = float(a[1])
	world.set_liquid_level(float(a[2]))
	oxygen = float(a[3])
	launch_progress = float(a[4])
	for e in a[5]:
		var id := int(e[0])
		health[id] = float(e[1])
		if int(e[2]) == 1:
			dead[id] = dead.get(id, RESPAWN_TIME)
		else:
			dead.erase(id)
	if p != phase and not is_over():
		phase = p as Phase
		session.on_phase_changed(phase)


func apply_canisters(list: Array) -> void:
	for c in canisters:
		if is_instance_valid(c.node):
			c.node.queue_free()
	canisters.clear()
	for e in list:
		var cell := Vector2i(int(e[1]), int(e[2]))
		var pos := world.cell_center(cell) + Vector3(0.25, 0, -0.2)
		var node := _make_canister()
		node.position = pos
		world.add_child(node)
		canisters.append({ "id": int(e[0]), "cell": cell, "pos": pos, "taken": false, "node": node })


func apply_canister(msg: Array) -> void:
	for c in canisters:
		if c.id == int(msg[0]):
			c.taken = true
			if is_instance_valid(c.node):
				Fx.burst(world, c.pos + Vector3(0, 0.5, 0), Color(0.4, 0.9, 1.0), 16, 1.0)
				c.node.queue_free()
	if not Net.is_host:
		pass
	var a = session.avatars.get(int(msg[1]))
	if a:
		Fx.float_text(world, a.position + Vector3(0, 2.2, 0), "+%d%% O2 (shared)" % int(CANISTER_O2), Color(0.5, 0.95, 1.0))
	Audio.play("oxygen")


func _make_canister() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var cyl := CapsuleMesh.new()
	cyl.radius = 0.16
	cyl.height = 0.6
	body.mesh = cyl
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.85, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.2, 0.7, 1.0)
	m.emission_energy_multiplier = 1.2
	m.metallic = 0.4
	m.roughness = 0.3
	body.material_override = m
	body.position.y = 0.45
	root.add_child(body)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.07
	cm.bottom_radius = 0.1
	cm.height = 0.12
	cap.mesh = cm
	var capm := StandardMaterial3D.new()
	capm.albedo_color = Color(0.9, 0.9, 0.95)
	cap.material_override = capm
	cap.position.y = 0.8
	root.add_child(cap)
	var l := Label3D.new()
	l.text = "O2"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = 1.15
	l.font_size = 36
	l.pixel_size = 0.01
	l.outline_size = 10
	l.modulate = Color(0.6, 0.95, 1.0)
	root.add_child(l)
	# Gentle bob + spin so it reads as a pickup.
	var tw := root.create_tween().set_loops()
	tw.tween_property(body, "position:y", 0.6, 0.8).set_trans(Tween.TRANS_SINE)
	tw.tween_property(body, "position:y", 0.45, 0.8).set_trans(Tween.TRANS_SINE)
	return root
