class_name Models
## Loads Kenney models and normalises their size so data can say "make it 2 m tall".

static var _scenes := {}
static var _aabbs := {}


static func spawn(path: String, target_height := 1.0) -> Node3D:
	var holder := Node3D.new()
	if not ResourceLoader.exists(path):
		push_warning("Missing model: " + path)
		return holder
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var inst: Node3D = _scenes[path].instantiate()
	holder.add_child(inst)
	if not _aabbs.has(path):
		_aabbs[path] = _merged_aabb(inst, Transform3D.IDENTITY)
	var box: AABB = _aabbs[path]
	# Fit by height, but never let wide models (rocks, rocket bases) balloon sideways.
	var extent := maxf(box.size.y, maxf(box.size.x, box.size.z) * 0.75)
	if extent > 0.001:
		var s := target_height / extent
		inst.scale = Vector3.ONE * s
		# Sit on the ground and centre horizontally.
		inst.position = Vector3(-(box.position.x + box.size.x * 0.5) * s, -box.position.y * s, -(box.position.z + box.size.z * 0.5) * s)
	return holder


static func _merged_aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	var t := xform
	if node is Node3D:
		t = xform * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		result = t * (node as MeshInstance3D).mesh.get_aabb()
		first = false
	for child in node.get_children():
		var b := _merged_aabb(child, t)
		if b.size == Vector3.ZERO:
			continue
		result = b if first else result.merge(b)
		first = false
	return result


## Real height of a model after spawn(path, target_height) - for stacking parts.
static func fitted_height(path: String, target_height: float) -> float:
	if not _aabbs.has(path):
		spawn(path, target_height).free()
	var box: AABB = _aabbs.get(path, AABB())
	var extent := maxf(box.size.y, maxf(box.size.x, box.size.z) * 0.75)
	return box.size.y * target_height / extent if extent > 0.001 else 0.0


## Recolour every surface of a spawned model (keeps the texture detail).
static func tint(node: Node, color: Color, emission := 0.0) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var m: StandardMaterial3D = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
			m.albedo_color = color
			if emission > 0.0:
				m.emission_enabled = true
				m.emission = color
				m.emission_energy_multiplier = emission
			mi.set_surface_override_material(i, m)
	for c in node.get_children():
		tint(c, color, emission)


## Same material on every surface (holograms, ghosts).
static func override_all(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for c in node.get_children():
		override_all(c, mat)


## A resource pickup model, tinted if the resource asks for it.
static func spawn_resource(res: String, target_height := 0.35) -> Node3D:
	var info: Dictionary = Planets.RESOURCES.get(res, Planets.RESOURCES.wood)
	var m := spawn(info.model, target_height)
	if info.has("tint"):
		tint(m, info.tint, info.get("glow", 0.0))
	return m
