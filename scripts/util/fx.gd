class_name Fx
## Small, reusable "juice": particles, squash & stretch, floating text, flying pickups.

static var _cube: BoxMesh


static func burst(parent: Node3D, pos: Vector3, color: Color, amount := 12, spread := 1.0) -> void:
	if _cube == null:
		_cube = BoxMesh.new()
		_cube.size = Vector3.ONE * 0.12
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 0.7
	p.explosiveness = 0.95
	p.mesh = _cube
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.0 * spread
	p.initial_velocity_max = 4.0 * spread
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	p.material_override = mat
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	parent.get_tree().create_timer(1.2).timeout.connect(p.queue_free)


static func squash(node: Node3D, amount := 0.2) -> void:
	if not is_instance_valid(node):
		return
	var tw := node.create_tween()
	tw.tween_property(node, "scale", Vector3(1 + amount, 1 - amount, 1 + amount), 0.06)
	tw.tween_property(node, "scale", Vector3(1 - amount * 0.5, 1 + amount * 0.6, 1 - amount * 0.5), 0.08)
	tw.tween_property(node, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


static func float_text(parent: Node3D, pos: Vector3, text: String, color := Color.WHITE, size := 56) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = size
	l.pixel_size = 0.01
	l.outline_size = 14
	l.modulate = color
	l.no_depth_test = true
	l.position = pos
	parent.add_child(l)
	l.scale = Vector3.ONE * 0.3
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", pos.y + 1.2, 0.9).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.4).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)


## A chunky resource pops out of `from`, hops, then homes in on `target`.
static func fly_pickup(parent: Node3D, res: String, from: Vector3, target: Node3D, on_arrive: Callable = Callable()) -> void:
	var item := Models.spawn_resource(res, 0.35)
	item.position = from
	parent.add_child(item)
	var hop := from + Vector3(randf_range(-0.8, 0.8), 1.2, randf_range(-0.8, 0.8))
	var tw := item.create_tween()
	tw.tween_property(item, "position", hop, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(item, "rotation", Vector3(randf() * 3, randf() * 3, 0), 0.4)
	tw.tween_interval(0.08)
	tw.tween_method(func(t: float):
		if not is_instance_valid(target):
			return
		var goal := target.global_position + Vector3(0, 1.0, 0)
		item.position = hop.lerp(goal, t * t) + Vector3(0, sin(t * PI) * 0.6, 0)
		item.scale = Vector3.ONE * lerpf(1.0, 0.4, t), 0.0, 1.0, 0.35)
	tw.tween_callback(func():
		item.queue_free()
		if on_arrive.is_valid():
			on_arrive.call())


static var _soft: Texture2D

## Round, soft-edged sprite for particles (white; tint with vertex colour).
static func soft_dot() -> Texture2D:
	if _soft == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_soft = t
	return _soft
