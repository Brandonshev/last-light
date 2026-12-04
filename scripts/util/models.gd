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
