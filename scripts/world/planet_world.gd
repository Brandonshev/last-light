class_name PlanetWorld
extends Node3D
## Generates a hex island from a PlanetDef (deterministic: same def -> same island
## on every machine) and owns its visuals. Game state lives in the session; this
## node answers questions about terrain and plays tile/node effects.

const LIQUID_SHADER := preload("res://assets/shaders/liquid.gdshader")
const SURVIVAL := "res://assets/kenney/survival-kit/Models/GLB format/"
const SPACE := "res://assets/kenney/space-kit/Models/GLTF format/"
const STEP_UP := 1               ## max levels you can walk up in one step
const STEP_DOWN := 2

var def: PlanetDef
## cell -> { level:int, built:bool, cost:Dictionary, mesh:Node3D, ghost:Node3D }
var tiles := {}
## id -> { id, type, resource, cell, hp, max_hp, alive, locked, pos, regrow, node }
var nodes: Array = []
var expansion_cells: Array[Vector2i] = []
var base_cell := Vector2i.ZERO
var pad_cell := Vector2i.ZERO
var stockpile_pos := Vector3.ZERO
var liquid_level := 0.5          ## in terrain levels
var liquid: MeshInstance3D
var ship: Node3D
var ship_height := 3.0
var pad_ring: MeshInstance3D
## Ship part id -> Node3D holding its models (hologram until repaired).
var ship_parts := {}
## Ship part id -> {node, pos, label, ring} repair marker on the pad (Earth only).
var repair_markers := {}
var nose_debris: Node3D
## Earth base stations once the ship flies: id -> {pos, node}
var stations := {}
var _shield_tag: Label3D
## Glacis: cells of cracked ice that give way after being stepped on.
var cracked := {}
var _holo_mat: StandardMaterial3D

var _tile_mat: StandardMaterial3D
var _ghost_mat: StandardMaterial3D
var _ghost_mat_ok: StandardMaterial3D
var _rng := RandomNumberGenerator.new()
var _env: Environment
var _sun_light: DirectionalLight3D
var _rim_light: DirectionalLight3D
var _particles: Array[Node] = []


func setup(planet: PlanetDef) -> void:
	def = planet
	_rng.seed = def.seed
	_make_materials()
	_generate_terrain()
	_place_expansions()
	_place_nodes()
	if def.hazard_type == "cracking_ice":
		_pick_cracked()
	_build_environment()
	_build_tiles()
	_build_landmarks()
	_build_decorations()
	_build_liquid()


# ============================================================== queries

func cell_at(p: Vector3) -> Vector2i:
	return Hex.from_world(Vector3(p.x, 0, p.z))


## Level of a walkable tile, or -1 if flooded / locked / outside.
func walk_level(c: Vector2i) -> int:
	var t = tiles.get(c)
	if t == null or not t.built or t.get("broken", false) or is_flooded(c):
		return -1
	return t.level


## Tide covers a tile once the liquid reaches its top.
func is_flooded(c: Vector2i) -> bool:
	var t = tiles.get(c)
	return t != null and liquid_level > t.level - 0.12


func surface_y(p: Vector3) -> float:
	var t = tiles.get(cell_at(p))
	return t.level * Hex.LEVEL_H if t != null and t.built and not t.get("broken", false) else liquid_level * Hex.LEVEL_H


## On the ship pad plateau (pad tile + its neighbours): safe, refills oxygen.
func on_pad(p: Vector3) -> bool:
	return Hex.distance(cell_at(p), pad_cell) <= 1


func pad_level() -> int:
	return tiles[pad_cell].level


func set_liquid_level(l: float) -> void:
	liquid_level = l
	if liquid:
		liquid.position.y = l * Hex.LEVEL_H


## Moves from `p` by `step` (xz), refusing water, locked tiles and tall cliffs.
## Slides along one axis when the diagonal is blocked.
func try_move(p: Vector3, step: Vector3, up := STEP_UP) -> Vector3:
	for s in [step, Vector3(step.x, 0, 0), Vector3(0, 0, step.z)]:
		if s.length_squared() < 0.000001:
			continue
		var np: Vector3 = p + s
		if _can_stand(cell_at(p), np, up):
			return np
	return p


func _can_stand(from_cell: Vector2i, np: Vector3, up := STEP_UP) -> bool:
	var to_cell := cell_at(np)
	var to_lvl := walk_level(to_cell)
	if to_lvl < 0:
		return false
	# Keep feet off the very edge of the island so you never hang over the tide.
	var probe := np + (np - Hex.to_world(to_cell)).normalized() * 0.18
	if walk_level(cell_at(probe)) < 0 and cell_at(probe) != to_cell:
		return false
	var from_lvl := walk_level(from_cell)
	if from_lvl < 0:
		return true   # standing somewhere odd: let them out
	return to_lvl - from_lvl <= up and from_lvl - to_lvl <= STEP_DOWN


func cell_center(c: Vector2i) -> Vector3:
	var t = tiles.get(c)
	return Hex.to_world(c, t.level if t else 0)


## Breadth-first path over walkable tiles (used by tests and future helpers).
func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var prev := { from: from }
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		if c == to:
			break
		for n in Hex.neighbors(c):
			if prev.has(n):
				continue
			var ln := walk_level(n)
			if ln < 0 or ln - walk_level(c) > STEP_UP or walk_level(c) - ln > STEP_DOWN:
				continue
			prev[n] = c
			queue.append(n)
	var path: Array[Vector2i] = []
	if not prev.has(to):
		return path
	var cur := to
	while cur != from:
		path.push_front(cur)
		cur = prev[cur]
	return path


# ============================================================== generation

func _generate_terrain() -> void:
	var shape := FastNoiseLite.new()
	shape.seed = def.seed
	shape.frequency = 0.22
	var hills := FastNoiseLite.new()
	hills.seed = def.seed + 7
	hills.frequency = 0.3
	var levels := {}
	for c in Hex.cells_in_radius(def.radius):
		var d := Hex.distance(c, Vector2i.ZERO)
		var edge := float(d) / def.radius
		var n := shape.get_noise_2d(c.x * 2.0, c.y * 2.0)
		if d > 2 and (1.0 - edge) + n * def.edge_noise <= 0.2:
			continue
		var h := 1.0 + (1.0 - edge) * (def.max_level - 1) * 0.9 + (hills.get_noise_2d(c.x * 2.0, c.y * 2.0) + 0.25) * 3.0
		levels[c] = clampi(roundi(h), 1, def.max_level)
	# Drop anything not connected to the centre.
	var keep := {}
	var queue: Array[Vector2i] = [Vector2i.ZERO]
	keep[Vector2i.ZERO] = true
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		for nb in Hex.neighbors(c):
			if levels.has(nb) and not keep.has(nb):
				keep[nb] = true
				queue.append(nb)
	# Height rises with distance from the sea: low beaches, rolling middle,
	# plus noisy hills so the skyline isn't a perfect cone.
	var coast_dist := {}
	var cq: Array[Vector2i] = []
	for c in keep:
		for nb in Hex.neighbors(c):
			if not keep.has(nb):
				coast_dist[c] = 0
				cq.append(c)
				break
	while not cq.is_empty():
		var c: Vector2i = cq.pop_front()
		for nb in Hex.neighbors(c):
			if keep.has(nb) and not coast_dist.has(nb):
				coast_dist[nb] = coast_dist[c] + 1
				cq.append(nb)
	for c in keep:
		var hill := maxf(0.0, hills.get_noise_2d(c.x * 2.0, c.y * 2.0) + 0.15) * 4.0
		var rocky: bool = coast_dist[c] == 0 and shape.get_noise_2d(c.x * 5.0, c.y * 5.0) > 0.45
		levels[c] = clampi(1 + int(coast_dist[c]) + roundi(hill) + (1 if rocky else 0), 1, def.max_level)
	# Safe high-ground plateau: ship pad in the middle, camp around it.
	# Pick the highest spot near the centre and flatten it and its neighbours.
	var best_h := -1
	for c in keep:
		if Hex.distance(c, Vector2i.ZERO) <= 1 and levels[c] > best_h:
			best_h = levels[c]
			base_cell = c
	pad_cell = base_cell
	var plateau := [base_cell]
	for nb in Hex.neighbors(base_cell):
		if keep.has(nb):
			plateau.append(nb)
	var base_h := maxi(def.base_level, best_h)
	for c in plateau:
		levels[c] = base_h
	# Neighbours may differ by up to two levels (cliffs)...
	var changed := true
	while changed:
		changed = false
		for c in keep:
			var lowest := 99
			for nb in Hex.neighbors(c):
				if keep.has(nb):
					lowest = mini(lowest, levels[nb])
			if lowest < 99 and levels[c] > lowest + 2:
				levels[c] = lowest + 2
				changed = true
	var plateau_h := 99
	for c in plateau:
		plateau_h = mini(plateau_h, levels[c])
	for c in plateau:
		levels[c] = plateau_h
	# ...but every tile must be reachable on foot from base AND able to walk back
	# (step up 1, down 2) - nobody may get stranded when the tide comes.
	# Lower tiles you can't reach, raise tiles you can't leave.
	for _i in 60:
		var out := _walk_flood(keep, levels, false)
		var back := _walk_flood(keep, levels, true)
		if out.size() == keep.size() and back.size() == keep.size():
			break
		for c in keep:
			if not out.has(c):
				levels[c] = maxi(1, levels[c] - 1)
			elif not back.has(c):
				levels[c] = mini(def.max_level, levels[c] + 1)
	for c in keep:
		tiles[c] = { "level": levels[c], "built": true, "cost": {}, "mesh": null, "ghost": null }


## Flood from base over walkable steps. reverse=true answers "who can walk TO base".
func _walk_flood(keep: Dictionary, levels: Dictionary, reverse: bool) -> Dictionary:
	var seen := { base_cell: true }
	var q: Array[Vector2i] = [base_cell]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		for nb in Hex.neighbors(c):
			if not keep.has(nb) or seen.has(nb):
				continue
			var a: int = levels[nb] if reverse else levels[c]   # walker's start
			var b: int = levels[c] if reverse else levels[nb]   # walker's destination
			if b - a <= STEP_UP and a - b <= STEP_DOWN:
				seen[nb] = true
				q.append(nb)
	return seen


func _place_expansions() -> void:
	var candidates: Array[Vector2i] = []
	for c in Hex.cells_in_radius(def.radius + 2):
		if tiles.has(c):
			continue
		var touching := 0
		for nb in Hex.neighbors(c):
			if tiles.has(nb):
				touching += 1
		if touching >= 2:
			candidates.append(c)
	# Spread them around the coast by angle.
	candidates.sort_custom(func(a, b):
		var pa := Hex.to_world(a)
		var pb := Hex.to_world(b)
		return atan2(pa.z, pa.x) < atan2(pb.z, pb.x))
	var picked: Array[Vector2i] = []
	if candidates.size() > 0:
		var step := float(candidates.size()) / def.expansions
		for i in def.expansions:
			var c := candidates[int(i * step) % candidates.size()]
			if not picked.has(c):
				picked.append(c)
	# Cheapest nearest to base.
	picked.sort_custom(func(a, b): return Hex.distance(a, base_cell) < Hex.distance(b, base_cell))
	for i in picked.size():
		var c := picked[i]
		var lvl := 99
		for nb in Hex.neighbors(c):
			if tiles.has(nb):
				lvl = mini(lvl, tiles[nb].level)
		tiles[c] = { "level": clampi(lvl, 1, def.max_level), "built": false,
			"cost": def.expansion_costs[i % def.expansion_costs.size()], "mesh": null, "ghost": null }
		expansion_cells.append(c)


func _place_nodes() -> void:
	var used := {}
	used[base_cell] = true
	used[pad_cell] = true
	for nb in Hex.neighbors(base_cell):
		used[nb] = true
	var types := def.node_types.keys()
	# Bonus node on every expansion tile (cycled through resource types).
	for i in expansion_cells.size():
		var c := expansion_cells[i]
		_add_node(types[i % types.size()], c, true)
		used[c] = true
	var all_cells := tiles.keys()
	all_cells.sort()
	for type in types:
		var spec: Dictionary = def.node_types[type]
		var cands := []
		for c in all_cells:
			var t: Dictionary = tiles[c]
			if t.built and not used.has(c) and t.level >= spec.bands[0] and t.level <= spec.bands[1]:
				cands.append(c)
		for k in spec.count:
			if cands.is_empty():
				break
			var c: Vector2i = cands.pop_at(_rng.randi_range(0, cands.size() - 1))
			used[c] = true
			_add_node(type, c, false)


func _add_node(type: String, c: Vector2i, locked: bool) -> void:
	var spec: Dictionary = def.node_types[type]
	# Greed is risky: nodes on low ground (first to flood) hold the most.
	# Expansion nodes (locked) are always rich: building out the island pays in production.
	var rich: bool = locked or tiles[c].level <= def.rich_level
	var hp: int = spec.hp + (def.rich_bonus if rich else 0)
	nodes.append({ "id": nodes.size(), "type": type, "resource": spec.resource, "cell": c, "rich": rich,
		"hp": hp, "max_hp": hp, "alive": true, "locked": locked, "regrow": spec.regrow,
		"pos": Vector3.ZERO, "node": null, "model_index": _rng.randi_range(0, spec.models.size() - 1),
		"yaw": _rng.randf_range(0, TAU) })


# ============================================================== visuals

func _make_materials() -> void:
	_tile_mat = StandardMaterial3D.new()
	_tile_mat.vertex_color_use_as_albedo = true
	_tile_mat.vertex_color_is_srgb = true
	_tile_mat.roughness = 0.92
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.albedo_color = Color(1, 1, 1, 0.55)
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_mat_ok = _ghost_mat.duplicate()
	_ghost_mat_ok.albedo_color = Color(0.5, 1.0, 0.6, 0.85)


func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = def.sky_top
	mat.sky_horizon_color = def.sky_horizon
	mat.ground_horizon_color = def.sky_horizon
	mat.ground_bottom_color = def.sky_top.darkened(0.5)
	mat.sun_angle_max = 30.0
	sky.sky_material = mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = def.ambient
	env.ambient_light_energy = def.ambient_energy
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = def.fog_color
	env.fog_density = def.fog_density
	env.fog_sky_affect = 0.15
	# Coloured height fog hugging the sea: each world gets its own haze.
	env.fog_height = 0.2
	env.fog_height_density = 0.025
	_env = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = def.sun_color
	sun.light_energy = def.sun_energy
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 45.0
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	_sun_light = sun
	# Cool back light from the opposite side: rims every silhouette, players included.
	var rim := DirectionalLight3D.new()
	rim.light_color = def.sky_top.lerp(Color(0.6, 0.8, 1.0), 0.5)
	rim.light_energy = 0.25
	rim.light_specular = 0.0          # no glare on the sea, just rims
	rim.shadow_enabled = false
	rim.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY   # no second sun disc in the sky
	rim.rotation_degrees = Vector3(-25, 150, 0)
	add_child(rim)
	_rim_light = rim
	_build_particles()
	apply_quality()
	Settings.changed.connect(apply_quality)


## High: soft shadows, SSAO and full particles. Low: cheap enough for any MacBook.
func apply_quality() -> void:
	if _env == null:
		return
	var high := Settings.high()
	_env.ssao_enabled = high
	_env.ssao_radius = 1.2
	_env.ssao_intensity = 1.4
	_env.ssao_light_affect = 0.15
	_env.glow_enabled = true
	_sun_light.shadow_enabled = high
	_sun_light.directional_shadow_max_distance = 45.0 if high else 30.0
	for p in _particles:
		if is_instance_valid(p) and "amount_ratio" in p:
			p.amount_ratio = 1.0 if high else 0.4


## Ambient particles so each planet feels like a place, not a recolour.
func _build_particles() -> void:
	if def.particles == "none":
		return
	var p := CPUParticles3D.new()
	p.name = "Ambient"
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.albedo_texture = Fx.soft_dot()
	m.vertex_color_use_as_albedo = true
	quad.material = m
	p.mesh = quad
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.color = def.particle_color
	p.direction = Vector3.UP
	p.spread = 180.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.2, Color(1, 1, 1, 1))
	ramp.add_point(0.8, Color(1, 1, 1, 1))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	p.color_ramp = ramp
	match def.particles:
		"pollen":
			p.amount = 90
			p.lifetime = 9.0
			p.position.y = 3.0
			p.emission_box_extents = Vector3(13 * Hex.SIZE, 2.5, 13 * Hex.SIZE)
			p.gravity = Vector3(0.05, 0.02, 0)
			p.initial_velocity_min = 0.05
			p.initial_velocity_max = 0.25
			p.scale_amount_min = 0.04
			p.scale_amount_max = 0.07
		"embers":
			p.amount = 260
			p.lifetime = 5.0
			p.position.y = 0.6
			p.emission_box_extents = Vector3(14 * Hex.SIZE, 0.4, 14 * Hex.SIZE)
			p.gravity = Vector3(0.1, 0.7, 0)
			p.direction = Vector3.UP
			p.spread = 25.0
			p.initial_velocity_min = 0.4
			p.initial_velocity_max = 1.4
			p.scale_amount_min = 0.04
			p.scale_amount_max = 0.09
			m.emission_enabled = true
		"snow":
			p.amount = 420
			p.lifetime = 11.0
			p.position.y = 9.0
			p.emission_box_extents = Vector3(16 * Hex.SIZE, 0.5, 16 * Hex.SIZE)
			p.gravity = Vector3(0.15, -0.7, 0)
			p.initial_velocity_min = 0.0
			p.initial_velocity_max = 0.3
			p.scale_amount_min = 0.05
			p.scale_amount_max = 0.1
		"spores":
			p.amount = 200
			p.lifetime = 9.0
			p.position.y = 2.2
			p.emission_box_extents = Vector3(13 * Hex.SIZE, 2.0, 13 * Hex.SIZE)
			p.gravity = Vector3(0, 0.06, 0)
			p.initial_velocity_min = 0.05
			p.initial_velocity_max = 0.3
			p.scale_amount_min = 0.05
			p.scale_amount_max = 0.09
	p.preprocess = p.lifetime
	add_child(p)
	_particles.append(p)


func _build_tiles() -> void:
	for c in tiles:
		var t: Dictionary = tiles[c]
		if t.built:
			t.mesh = _make_column(c, t.level)
		else:
			_make_ghost(c)
	for n in nodes:
		_make_node_visual(n)


func _make_column(c: Vector2i, level: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var top := def.top_color(level)
	if cracked.has(c):
		top = top.lerp(Color(0.45, 0.72, 0.85), 0.35)
	mi.mesh = Hex.column_mesh(level, top, def.side_color)
	mi.material_override = _tile_mat
	mi.position = Hex.to_world(c)
	add_child(mi)
	if cracked.has(c):
		_add_cracks(mi, level, c)
	return mi


## Dark fracture lines on top of a cracked-ice tile.
func _add_cracks(mi: MeshInstance3D, level: int, c: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(c) ^ def.seed
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.12, 0.3, 0.42)
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 4:
		var line := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(rng.randf_range(0.35, 0.75), 0.02, 0.035)
		line.mesh = box
		line.material_override = cm
		line.position = Vector3(rng.randf_range(-0.25, 0.25) * Hex.SIZE, level * Hex.LEVEL_H + 0.012, rng.randf_range(-0.25, 0.25) * Hex.SIZE)
		line.rotation.y = rng.randf_range(0, PI)
		mi.add_child(line)


func _pick_cracked() -> void:
	var busy := {}
	for n in nodes:
		busy[n.cell] = true
	var cands: Array[Vector2i] = []
	var cells := tiles.keys()
	cells.sort()
	for c in cells:
		var t: Dictionary = tiles[c]
		if t.built and not busy.has(c) and Hex.distance(c, pad_cell) >= 2 and t.level >= 1:
			cands.append(c)
	var want := int(cands.size() * def.crack_fraction)
	for i in want:
		if cands.is_empty():
			break
		cracked[cands.pop_at(_rng.randi_range(0, cands.size() - 1))] = true


## Glacis: a cracked tile gives way and sinks; it refreezes later.
func break_tile(c: Vector2i) -> void:
	var t = tiles.get(c)
	if t == null or t.get("broken", false) or t.mesh == null:
		return
	t.broken = true
	var mi: MeshInstance3D = t.mesh
	var tw := create_tween()
	tw.tween_property(mi, "position:y", -t.level * Hex.LEVEL_H - 1.2, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	Fx.burst(self, Hex.to_world(c, t.level), Color(0.85, 0.95, 1.0), 26, 1.4)


func refreeze_tile(c: Vector2i) -> void:
	var t = tiles.get(c)
	if t == null or not t.get("broken", false):
		return
	t.broken = false
	var mi: MeshInstance3D = t.mesh
	mi.position = Hex.to_world(c) + Vector3(0, -t.level * Hex.LEVEL_H - 1.2, 0)
	var tw := create_tween()
	tw.tween_property(mi, "position:y", 0.0, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Wobble a tile (cracked ice about to give way).
func shake_tile(c: Vector2i, duration: float) -> void:
	var t = tiles.get(c)
	if t == null or t.mesh == null:
		return
	var mi: MeshInstance3D = t.mesh
	var base := Hex.to_world(c)
	var tw := create_tween()
	var steps := int(duration / 0.06)
	for i in steps:
		tw.tween_property(mi, "position", base + Vector3(randf_range(-0.05, 0.05), 0, randf_range(-0.05, 0.05)), 0.06)
	tw.tween_property(mi, "position", base, 0.03)


func _make_ghost(c: Vector2i) -> void:
	var t: Dictionary = tiles[c]
	var g := Node3D.new()
	g.position = Hex.to_world(c)
	var outline := MeshInstance3D.new()
	outline.name = "Outline"
	outline.mesh = Hex.ghost_mesh(t.level)
	outline.material_override = _ghost_mat
	g.add_child(outline)
	var label := Label3D.new()
	label.name = "Cost"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = t.level * Hex.LEVEL_H + 0.9
	label.font_size = 40
	label.pixel_size = 0.01
	label.outline_size = 10
	label.no_depth_test = true
	label.text = cost_text(t.cost)
	g.add_child(label)
	var ring := MeshInstance3D.new()
	ring.name = "Progress"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0
	cyl.bottom_radius = 0.0
	cyl.height = 0.05
	ring.mesh = cyl
	ring.position.y = t.level * Hex.LEVEL_H + 0.05
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.5, 1.0, 0.6, 0.7)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	g.add_child(ring)
	add_child(g)
	t.ghost = g


static func cost_text(cost: Dictionary) -> String:
	var parts := []
	for r in cost:
		parts.append("%d %s" % [cost[r], Planets.RESOURCES[r].name])
	return "Build: " + ", ".join(parts)


func set_ghost_state(c: Vector2i, affordable: bool, progress: float) -> void:
	var t = tiles.get(c)
	if t == null or t.ghost == null:
		return
	var g: Node3D = t.ghost
	(g.get_node("Outline") as MeshInstance3D).material_override = _ghost_mat_ok if affordable else _ghost_mat
	var label: Label3D = g.get_node("Cost")
	label.modulate = Color(0.6, 1.0, 0.6) if affordable else Color(1.0, 0.7, 0.6)
	var ring: MeshInstance3D = g.get_node("Progress")
	var cyl: CylinderMesh = ring.mesh
	cyl.top_radius = 0.85 * progress
	cyl.bottom_radius = 0.85 * progress


## Raise a locked tile out of the tide.
func build_tile(c: Vector2i, animate := true) -> void:
	var t = tiles.get(c)
	if t == null or t.built:
		return
	t.built = true
	if t.ghost:
		t.ghost.queue_free()
		t.ghost = null
	var mi := _make_column(c, t.level)
	t.mesh = mi
	if not animate:
		for n in nodes:
			if n.cell == c and n.locked:
				n.locked = false
				if n.node:
					n.node.visible = n.alive
		return
	mi.position.y = -3.0
	var tw := create_tween()
	tw.tween_property(mi, "position:y", 0.0, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Fx.burst(self, Hex.to_world(c, t.level), def.top_color(t.level), 24, 1.4)
	for n in nodes:
		if n.cell == c and n.locked:
			n.locked = false
			if n.node:
				n.node.visible = n.alive
				n.node.position.y = -3.0
				var tw2 := create_tween()
				tw2.tween_interval(0.35)
				tw2.tween_property(n.node, "position:y", n.pos.y, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _make_node_visual(n: Dictionary) -> void:
	var spec: Dictionary = def.node_types[n.type]
	var t: Dictionary = tiles[n.cell]
	n.pos = Hex.to_world(n.cell, t.level)
	var holder := Node3D.new()
	holder.position = n.pos
	var model := Models.spawn(spec.models[n.model_index], spec.height)
	model.name = "Model"
	if spec.has("tint"):
		Models.tint(model, spec.tint, spec.get("glow", 0.0))
	model.rotation.y = n.yaw
	holder.add_child(model)
	if n.rich:
		# Gold sparkle ring: "worth the risk".
		var glow := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.5
		tor.outer_radius = 0.58
		glow.mesh = tor
		glow.scale = Vector3(1, 0.2, 1)
		glow.position.y = 0.05
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color(1, 0.85, 0.3)
		gm.emission_enabled = true
		gm.emission = Color(1, 0.75, 0.2)
		gm.emission_energy_multiplier = 2.0
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.material_override = gm
		model.add_child(glow)
	holder.visible = n.alive and not n.locked
	add_child(holder)
	n.node = holder


func node_hit_fx(id: int) -> void:
	var n: Dictionary = nodes[id]
	var m: Node3D = n.node.get_node("Model")
	Fx.squash(m, 0.18)
	Fx.burst(self, n.pos + Vector3(0, 0.6, 0), Planets.RESOURCES[n.resource].color, 8, 0.8)


func node_set_alive(id: int, alive: bool, animate := true) -> void:
	var n: Dictionary = nodes[id]
	n.alive = alive
	var m: Node3D = n.node.get_node("Model")
	if not animate:
		n.node.visible = alive and not n.locked
		m.scale = Vector3.ONE
		return
	var tw := create_tween()
	if alive:
		n.node.visible = not n.locked
		m.scale = Vector3.ONE * 0.05
		tw.tween_property(m, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	else:
		tw.tween_property(m, "scale", Vector3(1.3, 0.1, 1.3), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.tween_callback(func(): n.node.visible = false; m.scale = Vector3.ONE)
		Fx.burst(self, n.pos + Vector3(0, 0.4, 0), Planets.RESOURCES[n.resource].color, 18, 1.2)


func _build_landmarks() -> void:
	var pad := cell_center(pad_cell)
	# Landing pad: metal disc with a glowing safety ring on the high plateau.
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.85 * Hex.SIZE
	cyl.bottom_radius = 0.9 * Hex.SIZE
	cyl.height = 0.08
	cyl.radial_segments = 6
	disc.mesh = cyl
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.42, 0.45, 0.5)
	dm.metallic = 0.6
	dm.roughness = 0.4
	disc.material_override = dm
	disc.position = pad + Vector3(0, 0.04, 0)
	disc.rotation.y = deg_to_rad(30)
	add_child(disc)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 2.35 * Hex.SIZE
	torus.outer_radius = 2.5 * Hex.SIZE
	torus.rings = 6
	torus.ring_segments = 4
	ring.mesh = torus
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1.0, 0.8, 0.2)
	rm.emission_enabled = true
	rm.emission = Color(1.0, 0.7, 0.15)
	rm.emission_energy_multiplier = 1.5
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	ring.scale = Vector3(1, 0.15, 1)
	ring.rotation.y = deg_to_rad(30)
	ring.position = pad + Vector3(0, 0.06, 0)
	ring.name = "PadRing"
	add_child(ring)
	pad_ring = ring
	_build_ship(pad)
	# Camp on the plateau: stockpile (Earth's safe bank) + props.
	var around := Hex.neighbors(pad_cell)
	var spot: Vector2i = around[1]
	stockpile_pos = cell_center(spot)
	var chest := Models.spawn(SURVIVAL + "chest.glb", 0.9)
	chest.position = stockpile_pos
	chest.look_at_from_position(chest.position, Vector3(pad.x, chest.position.y, pad.z))
	add_child(chest)
	var tag := Label3D.new()
	tag.text = "Hub (factory bank)" if def.id == "umbra" else "Stockpile"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = stockpile_pos + Vector3(0, 1.4, 0)
	tag.font_size = 32
	tag.pixel_size = 0.01
	tag.outline_size = 10
	tag.modulate = Color(1, 0.9, 0.6)
	add_child(tag)
	var props := [[SURVIVAL + "tent-canvas.glb", 1.3, 3], [SURVIVAL + "campfire-pit.glb", 0.45, 4]]
	for i in props.size():
		var c: Vector2i = around[props[i][2]]
		if not tiles.has(c):
			continue
		var p := Models.spawn(props[i][0], props[i][1])
		var outward := (cell_center(c) - pad) * Vector3(1, 0, 1)
		p.position = cell_center(c) + outward.normalized() * 0.4
		p.look_at_from_position(p.position, Vector3(pad.x, p.position.y, pad.z))
		add_child(p)


## Ship parts bottom-to-top: [part id, model, target height]. Hull is two stacked pieces.
const SHIP_STACK := [
	["engine", "rocket_baseA.glb", 1.3], ["hull", "rocket_fuelA.glb", 1.3],
	["hull", "rocket_sidesA.glb", 1.3], ["antenna", "rocket_topA.glb", 0.9],
]
const MARKER_CELLS := { "engine": 0, "hull": 2, "antenna": 5 }


func _build_ship(pad: Vector3) -> void:
	_holo_mat = StandardMaterial3D.new()
	_holo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_holo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_holo_mat.albedo_color = Color(0.35, 0.85, 1.0, 0.28)
	_holo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_holo_mat.no_depth_test = false
	ship = Node3D.new()
	ship.name = "Ship"
	ship.position = pad
	var y := 0.0
	for e in SHIP_STACK:
		var part: String = e[0]
		if not ship_parts.has(part):
			var holder := Node3D.new()
			holder.name = part
			ship.add_child(holder)
			ship_parts[part] = holder
		var m := Models.spawn(SPACE + e[1], e[2])
		m.position.y = y
		y += Models.fitted_height(SPACE + e[1], e[2]) * 0.97
		ship_parts[part].add_child(m)
	# A little dish on the side: the antenna.
	var dish := Models.spawn(SPACE + "satelliteDish.glb", 0.6)
	dish.position = Vector3(0.45, y - 1.0, 0.0)
	dish.rotation.y = -0.6
	ship_parts["antenna"].add_child(dish)
	ship_height = y
	add_child(ship)
	var on_earth := def.id == "earth"
	for part in ship_parts:
		if not Game.ship_parts.get(part, false):
			Models.override_all(ship_parts[part], _holo_mat)
	if on_earth and not Game.ship_parts.get("antenna", false):
		nose_debris = Models.spawn(SPACE + "rocket_topA.glb", 0.9)   # knocked off in the crash
		nose_debris.position = pad + Vector3(1.0, 0.0, 0.55) * Hex.SIZE
		nose_debris.rotation = Vector3(0.0, 0.6, 1.45)
		add_child(nose_debris)
	if on_earth:
		var around := Hex.neighbors(pad_cell)
		for part in MARKER_CELLS:
			if not Game.ship_parts.get(part, false):
				_make_repair_marker(part, around[MARKER_CELLS[part]], pad)
		if Game.ship_repaired():
			_build_stations()
		else:
			_build_stations(["wardrobe"])   # dress up from the very start
	elif def.id == "umbra":
		_build_stations(["drive"])
		if Game.moon != "escaped":
			# Crash-landed: the burnt-out drive shows as a hologram and the hull lists.
			Models.override_all(ship_parts["engine"], _holo_mat)
			ship.rotation.z = 0.16
			ship.rotation.x = -0.08
	# Sun shield counter painted on the ship.
	_shield_tag = Label3D.new()
	_shield_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_shield_tag.position = Vector3(0, ship_height + 0.55, 0)
	_shield_tag.font_size = 30
	_shield_tag.pixel_size = 0.01
	_shield_tag.outline_size = 8
	_shield_tag.modulate = Color(0.55, 0.95, 1.0)
	ship.add_child(_shield_tag)
	set_shield_count(Game.shield)


func set_shield_count(n: int) -> void:
	if _shield_tag:
		_shield_tag.text = "SUN SHIELD %d/%d" % [n, Upgrades.SHIELD_SEGMENTS]


const STATION_CELLS := { "workshop": 0, "risky": 2, "shield": 5, "wardrobe": 3, "drive": 4 }
const STATION_INFO := {
	"workshop": { "title": "WORKSHOP", "color": Color(0.6, 1.0, 0.6) },
	"risky": { "title": "RISKY TECH", "color": Color(1.0, 0.45, 0.3) },
	"shield": { "title": "SHIELD CONSOLE", "color": Color(0.45, 0.9, 1.0) },
	"wardrobe": { "title": "WARDROBE", "color": Color(1.0, 0.6, 0.85) },
	"drive": { "title": "LUMEN DRIVE", "color": Color(1.0, 0.8, 0.3) },
}


## Earth base: workshop, risky tech bench and the sun shield console.
func _build_stations(only := []) -> void:
	if def.id != "earth" and def.id != "umbra":
		return
	var pad := cell_center(pad_cell)
	var around := Hex.neighbors(pad_cell)
	for id in STATION_CELLS:
		if stations.has(id) or (not only.is_empty() and not only.has(id)):
			continue
		if (id == "drive") != (def.id == "umbra"):
			continue
		var c: Vector2i = around[STATION_CELLS[id]]
		var info: Dictionary = STATION_INFO[id]
		var root := Node3D.new()
		var base := cell_center(c)
		var outward := (base - pad) * Vector3(1, 0, 1)
		root.position = base + outward.normalized() * 0.25
		add_child(root)
		var model: Node3D
		match id:
			"workshop":
				model = Models.spawn(SURVIVAL + "workbench-anvil.glb", 0.75)
			"risky":
				model = Models.spawn(SPACE + "machine_generator.glb", 0.95)
				Models.tint(model, Color(1.0, 0.55, 0.45))
			"shield":
				model = Models.spawn(SPACE + "machine_wireless.glb", 1.0)
			"wardrobe":
				model = Models.spawn(SURVIVAL + "tent-canvas.glb", 0.8)
				Models.tint(model, Color(1.0, 0.7, 0.9))
			"drive":
				model = Models.spawn(SPACE + "machine_generator.glb", 0.95)
				Models.tint(model, Color(1.0, 0.8, 0.35))
		model.rotation.y = atan2(-outward.x, -outward.z)
		root.add_child(model)
		var ring := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.55
		tor.outer_radius = 0.62
		ring.mesh = tor
		ring.scale = Vector3(1, 0.2, 1)
		ring.position.y = 0.04
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = info.color
		ring.material_override = rm
		root.add_child(ring)
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 1.45
		label.font_size = 28
		label.pixel_size = 0.01
		label.outline_size = 8
		label.no_depth_test = true
		label.modulate = info.color
		label.text = info.title
		root.add_child(label)
		stations[id] = { "pos": root.position, "node": root }
		if id == "risky":
			var warn := Label3D.new()
			warn.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			warn.position.y = 1.15
			warn.font_size = 18
			warn.pixel_size = 0.01
			warn.outline_size = 6
			warn.no_depth_test = true
			warn.modulate = Color(1, 0.85, 0.3)
			warn.text = "both crew must agree"
			root.add_child(warn)


func _make_repair_marker(part: String, c: Vector2i, pad: Vector3) -> void:
	var info: Dictionary = Planets.SHIP_PARTS[part]
	var root := Node3D.new()
	var base := cell_center(c)
	var outward := (base - pad) * Vector3(1, 0, 1)
	root.position = base + outward.normalized() * 0.2
	add_child(root)
	var holo := Node3D.new()
	var model_name: String = { "engine": "rocket_finsA.glb", "hull": "rocket_fuelA.glb", "antenna": "satelliteDish.glb" }[part]
	var m := Models.spawn(SPACE + model_name, 0.55)
	holo.add_child(m)
	Models.override_all(holo, _holo_mat)
	holo.position.y = 0.35
	root.add_child(holo)
	var spin := holo.create_tween().set_loops()
	spin.tween_property(holo, "rotation:y", TAU, 4.0).from(0.0)
	var pedestal := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.48
	cyl.height = 0.1
	cyl.radial_segments = 6
	pedestal.mesh = cyl
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.3, 0.8, 1.0)
	pm.emission_enabled = true
	pm.emission = Color(0.2, 0.7, 1.0)
	pm.emission_energy_multiplier = 1.2
	pedestal.material_override = pm
	pedestal.position.y = 0.05
	root.add_child(pedestal)
	var ring := MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.top_radius = 0.0
	rc.bottom_radius = 0.0
	rc.height = 0.04
	ring.mesh = rc
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.5, 1.0, 0.6, 0.8)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	ring.position.y = 0.12
	root.add_child(ring)
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 1.35
	label.font_size = 26
	label.pixel_size = 0.01
	label.outline_size = 8
	label.no_depth_test = true
	label.text = "Repair %s\n%s" % [info.name, cost_text(info.cost).trim_prefix("Build: ")]
	root.add_child(label)
	repair_markers[part] = { "node": root, "pos": root.position, "label": label, "ring": ring }


func set_repair_state(part: String, affordable: bool, progress: float) -> void:
	var mk = repair_markers.get(part)
	if mk == null:
		return
	(mk.label as Label3D).modulate = Color(0.6, 1.0, 0.6) if affordable else Color(1.0, 0.75, 0.6)
	var cyl: CylinderMesh = (mk.ring as MeshInstance3D).mesh
	cyl.top_radius = 0.5 * progress
	cyl.bottom_radius = 0.5 * progress


## Umbra: the rebuilt Lumen Drive lights up and the hull rights itself.
func fix_drive(animate := true) -> void:
	Models.override_all(ship_parts["engine"], null)
	if not animate:
		ship.rotation = Vector3.ZERO
		return
	var tw := create_tween()
	tw.tween_property(ship, "rotation", Vector3.ZERO, 1.2).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	Fx.burst(self, ship.position + Vector3(0, 1.0, 0), Color(1.0, 0.8, 0.3), 40, 2.0)


## A repaired part turns solid on the ship and its marker disappears.
func repair_part(part: String, animate := true) -> void:
	var mk = repair_markers.get(part)
	if mk:
		if animate:
			Fx.burst(self, mk.pos + Vector3(0, 0.5, 0), Color(0.4, 0.9, 1.0), 20, 1.2)
		mk.node.queue_free()
		repair_markers.erase(part)
	var holder: Node3D = ship_parts.get(part)
	if part == "engine" and def.id == "umbra" and Game.moon != "escaped":
		holder = null    # the drive stays burnt out until the crew rebuilds it
	if holder:
		Models.override_all(holder, null)
		if animate:
			holder.scale = Vector3.ONE * 0.6
			var tw := create_tween()
			tw.tween_property(holder, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
			Fx.burst(self, ship.position + Vector3(0, 1.5, 0), Color(1, 0.85, 0.4), 30, 1.6)
	if part == "antenna" and nose_debris:
		nose_debris.queue_free()
		nose_debris = null
	if Game.ship_repaired():
		_build_stations()


## Ship hop after a successful expedition: up, away, and back down onto the pad.
func play_launch() -> void:
	if ship == null:
		return
	if def.id == "umbra" and Game.moon != "escaped":
		# The ship can't fly: the crew seals the hatch and the hull shudders.
		var tw0 := create_tween()
		for i in 4:
			tw0.tween_property(ship, "position:x", ship.position.x + (0.06 if i % 2 == 0 else -0.06), 0.06)
		tw0.tween_property(ship, "position:x", ship.position.x, 0.06)
		return
	var start := ship.position
	var tw := create_tween()
	tw.tween_property(ship, "position:y", start.y + 0.3, 0.4).set_trans(Tween.TRANS_SINE)
	tw.tween_property(ship, "position:y", start.y + 30.0, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(1.5)
	tw.tween_callback(func(): ship.position = start + Vector3(0, 12, 0))
	tw.tween_property(ship, "position", start, 1.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_exhaust(6)


## Leaving the planet for good: the ship rumbles and climbs out of sight.
func play_takeoff() -> void:
	if ship == null:
		return
	var start := ship.position
	var tw := create_tween()
	for i in 6:
		tw.tween_property(ship, "position", start + Vector3(randf_range(-0.04, 0.04), 0.05, randf_range(-0.04, 0.04)), 0.07)
	tw.tween_property(ship, "position", start + Vector3(0, 40, 0), 2.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_exhaust(12)


## Arriving: the ship drops out of the sky onto the pad.
func play_landing(duration := 1.8) -> void:
	if ship == null:
		return
	var rest := ship.position
	ship.position = rest + Vector3(0, 22, 0)
	var tw := create_tween()
	tw.tween_property(ship, "position", rest, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		Fx.burst(self, rest + Vector3(0, 0.2, 0), Color(1, 0.8, 0.5), 30, 2.0)
		Fx.squash(ship, 0.15))
	for i in 8:
		get_tree().create_timer(duration * 0.5 + 0.1 * i).timeout.connect(func():
			if is_instance_valid(ship):
				Fx.burst(self, ship.position + Vector3(0, 0.1, 0), Color(1, 0.6, 0.2), 10, 1.0))


func _exhaust(puffs: int) -> void:
	for i in puffs:
		get_tree().create_timer(0.15 * i).timeout.connect(func():
			if is_instance_valid(ship):
				Fx.burst(self, ship.position + Vector3(0, 0.2, 0), Color(1, 0.6, 0.2), 14, 1.2))


## Fresh expedition: every node regrows.
func reset_nodes() -> void:
	for n in nodes:
		n.hp = n.max_hp
		n.erase("regrow_at")
		if not n.alive:
			node_set_alive(n.id, true)


func _build_decorations() -> void:
	if def.decorations.is_empty():
		return
	var busy := {}
	for n in nodes:
		busy[n.cell] = true
	busy[base_cell] = true
	busy[pad_cell] = true
	for nb in Hex.neighbors(base_cell):
		busy[nb] = true
	var cells := tiles.keys()
	cells.sort()
	for c in cells:
		var t: Dictionary = tiles[c]
		if not t.built or busy.has(c) or cracked.has(c) or t.level < 2 or t.level > 4:
			continue
		if _rng.randf() > 0.55:
			continue
		var pick = def.decorations[_rng.randi_range(0, def.decorations.size() - 1)]
		var deco := Models.spawn(pick[0] if pick is Array else pick, _rng.randf_range(0.3, 0.6))
		if pick is Array:
			Models.tint(deco, pick[1])
		var off := Vector3(_rng.randf_range(-0.45, 0.45), 0, _rng.randf_range(-0.45, 0.45)) * Hex.SIZE
		deco.position = cell_center(c) + off
		deco.rotation.y = _rng.randf_range(0, TAU)
		add_child(deco)


func _build_liquid() -> void:
	liquid_level = def.liquid_start_level
	liquid = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(140, 140)
	plane.subdivide_width = 70
	plane.subdivide_depth = 70
	liquid.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = LIQUID_SHADER
	mat.set_shader_parameter("base_color", def.liquid_color)
	mat.set_shader_parameter("emission_strength", def.liquid_emission)
	mat.set_shader_parameter("deep_color", def.deep_color)
	mat.set_shader_parameter("foam_color", def.foam_color)
	liquid.material_override = mat
	liquid.position.y = liquid_level * Hex.LEVEL_H
	add_child(liquid)
