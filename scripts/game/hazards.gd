class_name Hazards
extends Node3D
## Per-planet hazards. Simple, host-driven and cheap to sync:
##   geysers       host picks a tile near a player -> "geyser" (both glow) -> "erupt" with knockback results
##   cracking_ice  host notices a step on cracked ice -> "crack" (both shake) -> "ice_break" -> "refreeze"
##   spores        clouds drift on a fixed path driven by the synced expedition clock (no messages at all)
## No pathfinding enemies.

var session: Node
var world: PlanetWorld
var def: PlanetDef
var _rng := RandomNumberGenerator.new()

# geysers
var _geyser_timer := 2.0
var _pending := []              ## host: [{cell, t}]
var _warn_nodes := {}           ## cell -> Node3D glow
# ice
var _crack_timers := {}         ## host: cell -> seconds until it breaks
var _broken := {}               ## host: cell -> seconds until it refreezes
# spores
var _spores := []
## Event counters (both sides) - read by the autotest.
var events := {}               ## [{node, base, phase, speed}]


func setup(s: Node, w: PlanetWorld) -> void:
	session = s
	world = w
	def = w.def
	_rng.randomize()
	if def.hazard_type == "spores":
		_build_spores()


func reset() -> void:
	_pending.clear()
	for c in _warn_nodes:
		if is_instance_valid(_warn_nodes[c]):
			_warn_nodes[c].queue_free()
	_warn_nodes.clear()
	_crack_timers.clear()
	for c in world.cracked:
		world.refreeze_tile(c)
	_broken.clear()
	_geyser_timer = 2.5


# ============================================================== host

func host_tick(delta: float, running: bool, ids: Array) -> void:
	if not running:
		return
	match def.hazard_type:
		"geysers": _host_geysers(delta, ids)
		"cracking_ice": _host_ice(delta, ids)


func _host_geysers(delta: float, ids: Array) -> void:
	_geyser_timer -= delta
	if _geyser_timer <= 0.0:
		var progress := clampf(session.expedition.elapsed / def.tide_duration, 0.0, 1.0)
		_geyser_timer = def.geyser_interval * lerpf(1.0, 0.55, progress) * _rng.randf_range(0.8, 1.2)
		var c = _pick_geyser_cell(ids)
		if c != null:
			_pending.append({ "cell": c, "t": def.geyser_warn })
			var msg := [c.x, c.y]
			Net.broadcast("geyser", msg)
			apply_geyser(msg)
	for p in _pending.duplicate():
		p.t -= delta
		if p.t <= 0.0:
			_pending.erase(p)
			_erupt(p.cell, ids)


func _pick_geyser_cell(ids: Array):
	var players := []
	for id in ids:
		if not session.expedition.is_dead(id) and not world.on_pad(session.targets[id]):
			players.append(id)
	var center: Vector2i = world.pad_cell
	var radius := def.radius
	if not players.is_empty():
		center = world.cell_at(session.targets[players[_rng.randi_range(0, players.size() - 1)]])
		radius = 2
	var cands := []
	for c in Hex.cells_in_radius(radius):
		var cell: Vector2i = c + center
		if world.walk_level(cell) >= 0 and Hex.distance(cell, world.pad_cell) >= 2 and not _warn_nodes.has(cell):
			cands.append(cell)
	if cands.is_empty():
		return null
	return cands[_rng.randi_range(0, cands.size() - 1)]


func _erupt(c: Vector2i, ids: Array) -> void:
	var center := Hex.to_world(c)
	var hits := []
	for id in ids:
		if session.expedition.is_dead(id):
			continue
		var pos: Vector3 = session.targets[id]
		if world.cell_at(pos) != c and session.flat_dist(pos, center) > 0.9:
			continue
		var dir := Vector3(pos.x - center.x, 0, pos.z - center.z)
		if dir.length() < 0.1:
			dir = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf_range(0, TAU))
		dir = dir.normalized()
		# Shove in small steps so cliffs and water still block it; if that way is
		# walled off, try the other five hex directions.
		var p := pos
		for k in 6:
			var d := dir.rotated(Vector3.UP, k * PI / 3.0)
			p = pos
			for i in 12:
				p = world.try_move(p, d * def.geyser_push / 12.0)
			if world.cell_at(p) != c:
				break
		session.targets[id] = p
		session.expedition.health[id] = session.expedition.health.get(id, 100.0) - def.geyser_damage
		hits.append([id, snappedf(p.x, 0.01), snappedf(p.z, 0.01)])
	var msg := [c.x, c.y, hits]
	Net.broadcast("erupt", msg)
	apply_erupt(msg)


func _host_ice(delta: float, ids: Array) -> void:
	for id in ids:
		if session.expedition.is_dead(id):
			continue
		var c := world.cell_at(session.targets[id])
		if world.cracked.has(c) and not _crack_timers.has(c) and not _broken.has(c):
			_crack_timers[c] = def.crack_delay
			var msg := [c.x, c.y]
			Net.broadcast("crack", msg)
			apply_crack(msg)
	for c in _crack_timers.keys():
		_crack_timers[c] -= delta
		if _crack_timers[c] <= 0.0:
			_crack_timers.erase(c)
			_broken[c] = def.refreeze_time
			var msg := [c.x, c.y]
			Net.broadcast("ice_break", msg)
			apply_break(msg)
			Game.stat_add("ice_broken")
			session.host_achievements({})
			for id in ids:
				if not session.expedition.is_dead(id) and world.cell_at(session.targets[id]) == c:
					session.expedition._caught(id, "ice")
	for c in _broken.keys():
		_broken[c] -= delta
		if _broken[c] <= 0.0:
			_broken.erase(c)
			var msg := [c.x, c.y]
			Net.broadcast("refreeze", msg)
			apply_refreeze(msg)


## Extra shared-oxygen drain for a player at `p` (spore clouds).
func oxygen_drain_at(p: Vector3) -> float:
	return def.spore_drain if in_spores(p) else 0.0


func in_spores(p: Vector3) -> bool:
	for i in _spores.size():
		if session.flat_dist(p, spore_pos(i)) < def.spore_radius:
			return true
	return false


# ============================================================== shared (both sides)

func on_message(kind: String, data: Variant) -> bool:
	match kind:
		"geyser": apply_geyser(data)
		"erupt": apply_erupt(data)
		"crack": apply_crack(data)
		"ice_break": apply_break(data)
		"refreeze": apply_refreeze(data)
		_: return false
	return true


func apply_geyser(msg: Array) -> void:
	events["geyser"] = events.get("geyser", 0) + 1
	var c := Vector2i(int(msg[0]), int(msg[1]))
	var t = world.tiles.get(c)
	if t == null:
		return
	var glow := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.82
	cyl.bottom_radius = 0.82
	cyl.height = 0.04
	cyl.radial_segments = 6
	glow.mesh = cyl
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.45, 0.1, 0.0)
	glow.material_override = m
	glow.rotation.y = deg_to_rad(30)
	glow.position = Hex.to_world(c, t.level) + Vector3(0, 0.03, 0)
	add_child(glow)
	_warn_nodes[c] = glow
	var tw := glow.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.85, def.geyser_warn * 0.6)
	tw.tween_property(m, "albedo_color", Color(1.0, 0.9, 0.4, 0.95), def.geyser_warn * 0.4)
	Fx.burst(world, glow.position, Color(1.0, 0.5, 0.15), 6, 0.4)
	Audio.play("warn", -14.0, 1.6)


func apply_erupt(msg: Array) -> void:
	events["erupt"] = events.get("erupt", 0) + 1
	var c := Vector2i(int(msg[0]), int(msg[1]))
	if _warn_nodes.has(c):
		if is_instance_valid(_warn_nodes[c]):
			_warn_nodes[c].queue_free()
		_warn_nodes.erase(c)
	var t = world.tiles.get(c)
	if t == null:
		return
	var base := Hex.to_world(c, t.level)
	# Column of fire that shoots up and collapses.
	var col := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.25
	cyl.bottom_radius = 0.55
	cyl.height = 1.0
	col.mesh = cyl
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.6, 0.15, 0.85)
	col.material_override = m
	col.position = base
	col.scale = Vector3(1, 0.1, 1)
	add_child(col)
	var tw := col.create_tween()
	tw.tween_property(col, "scale", Vector3(1, 3.2, 1), 0.18).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(col, "position:y", base.y + 1.6, 0.18)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.5)
	tw.tween_callback(col.queue_free)
	Fx.burst(world, base + Vector3(0, 0.5, 0), Color(1.0, 0.55, 0.1), 30, 2.2)
	Fx.burst(world, base + Vector3(0, 1.5, 0), Color(0.25, 0.2, 0.2), 14, 1.4)
	Audio.play("splash", -4.0, 0.6)
	Audio.play("erupt", -3.0)
	session.shake(0.75)
	for h in msg[2]:
		var id := int(h[0])
		var p := Vector3(float(h[1]), 0, float(h[2]))
		p.y = world.surface_y(p)
		session.targets[id] = p
		var a: Node3D = session.avatars.get(id)
		if a:
			a.position = p
			Fx.float_text(world, p + Vector3(0, 2.0, 0), "-%d suit" % int(def.geyser_damage), Color(1, 0.5, 0.3), 56)
		if id == Net.my_id:
			session.hud.flash(Color(1.0, 0.45, 0.1, 0.55))
			session.hud.toast("Geyser! Suit damaged")


func apply_crack(msg: Array) -> void:
	events["crack"] = events.get("crack", 0) + 1
	var c := Vector2i(int(msg[0]), int(msg[1]))
	world.shake_tile(c, def.crack_delay)
	Audio.play("crack", -14.0, 1.4)


func apply_break(msg: Array) -> void:
	events["break"] = events.get("break", 0) + 1
	var c := Vector2i(int(msg[0]), int(msg[1]))
	world.break_tile(c)
	Audio.play("splash", -4.0, 1.2)
	Audio.play("crack", -4.0, 0.8)
	session.shake(0.4)


func apply_refreeze(msg: Array) -> void:
	events["refreeze"] = events.get("refreeze", 0) + 1
	var c := Vector2i(int(msg[0]), int(msg[1]))
	world.refreeze_tile(c)


# ============================================================== spores

func _build_spores() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = def.seed * 31 + 7
	for i in def.spore_count:
		var ang := TAU * i / def.spore_count + rng.randf_range(-0.4, 0.4)
		var r := rng.randf_range(3.0, 6.5) * Hex.SIZE
		var cloud := Node3D.new()
		# Soft glowing ball + drifting motes.
		var ball := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = def.spore_radius
		sph.height = def.spore_radius * 1.2
		ball.mesh = sph
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.6, 0.9, 0.3, 0.16)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = false
		ball.material_override = m
		cloud.add_child(ball)
		var p := CPUParticles3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(0.45, 0.45)
		var pm := StandardMaterial3D.new()
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		pm.billboard_keep_scale = true
		pm.albedo_texture = Fx.soft_dot()
		pm.vertex_color_use_as_albedo = true
		quad.material = pm
		p.mesh = quad
		p.amount = 40
		p.lifetime = 3.0
		p.preprocess = 3.0
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = def.spore_radius * 0.85
		p.gravity = Vector3(0, 0.15, 0)
		p.initial_velocity_max = 0.2
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.2
		p.color = Color(0.75, 0.55, 0.95, 0.5) if i % 2 == 0 else Color(0.6, 1.0, 0.35, 0.5)
		cloud.add_child(p)
		add_child(cloud)
		_spores.append({ "node": cloud, "base": Vector3(cos(ang) * r, 0, sin(ang) * r),
			"phase": rng.randf_range(0, TAU), "speed": rng.randf_range(0.12, 0.2) })
	_update_spores(0.0)


## Deterministic from the shared expedition clock: both screens agree with zero traffic.
func spore_pos(i: int) -> Vector3:
	var s: Dictionary = _spores[i]
	var t: float = session.expedition.elapsed if session.expedition else 0.0
	var a: float = s.phase + t * s.speed
	return s.base + Vector3(cos(a) * 3.2, 0, sin(a * 1.3) * 3.2)


func _update_spores(delta: float) -> void:
	for i in _spores.size():
		var n: Node3D = _spores[i].node
		var p := spore_pos(i)
		var cell = world.tiles.get(world.cell_at(p))
		var y: float = (cell.level if cell != null else world.liquid_level) * Hex.LEVEL_H + 0.9
		var goal := Vector3(p.x, y, p.z)
		n.position = goal if delta == 0.0 else n.position.lerp(goal, 1.0 - exp(-4.0 * delta))


func _process(delta: float) -> void:
	if not _spores.is_empty():
		_update_spores(delta)
