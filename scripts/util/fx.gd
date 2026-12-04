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
	# Magnet trail: glowing motes left behind as it homes in.
	var trail := _trail(Planets.RESOURCES[res].color.lightened(0.35))
	item.add_child(trail)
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
		# Let the last motes fade instead of vanishing with the item.
		trail.emitting = false
		trail.reparent(parent)
		parent.get_tree().create_timer(0.5).timeout.connect(trail.queue_free)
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


static var _dot_mesh: QuadMesh

static func _dot_quad() -> QuadMesh:
	if _dot_mesh == null:
		_dot_mesh = QuadMesh.new()
		_dot_mesh.size = Vector2(1, 1)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		m.albedo_texture = soft_dot()
		m.vertex_color_use_as_albedo = true
		_dot_mesh.material = m
	return _dot_mesh


static func _fade_ramp() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.9))
	g.set_color(1, Color(1, 1, 1, 0))
	return g


static func _trail(color: Color) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _dot_quad()
	p.amount = 10
	p.lifetime = 0.35
	p.local_coords = false
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.2
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.2
	p.color = color
	p.color_ramp = _fade_ramp()
	p.emitting = true
	return p


## Small soft puff: footstep dust, a splash, a landing cloud.
static func puff(parent: Node3D, pos: Vector3, color: Color, amount := 5, size := 0.22, up := 0.8) -> void:
	var p := CPUParticles3D.new()
	p.mesh = _dot_quad()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = amount
	p.lifetime = 0.55
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = up * 0.5
	p.initial_velocity_max = up
	p.gravity = Vector3(0, -1.5, 0)
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	p.color = color
	p.color_ramp = _fade_ramp()
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	parent.get_tree().create_timer(0.9).timeout.connect(p.queue_free)


## "Come here!" beacon: a light pillar and expanding rings in the player's colour.
static func ping_marker(parent: Node3D, pos: Vector3, color: Color, label: String) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color, 0.45)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.08
	cyl.bottom_radius = 0.22
	cyl.height = 5.0
	cyl.cap_top = false
	cyl.cap_bottom = false
	beam.mesh = cyl
	beam.material_override = mat
	beam.position.y = 2.5
	root.add_child(beam)
	for i in 2:
		var ring := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.5
		tor.outer_radius = 0.62
		ring.mesh = tor
		ring.material_override = mat
		ring.position.y = 0.08
		ring.scale = Vector3(0.2, 0.2, 0.2)
		root.add_child(ring)
		var tw := ring.create_tween().set_loops(3)
		tw.tween_interval(i * 0.5)
		tw.tween_property(ring, "scale", Vector3(2.2, 0.3, 2.2), 1.0).from(Vector3(0.2, 0.2, 0.2))
	var l := Label3D.new()
	l.text = label
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 44
	l.outline_size = 12
	l.pixel_size = 0.01
	l.modulate = color.lightened(0.3)
	l.position.y = 3.2
	root.add_child(l)
	root.scale = Vector3(1, 0.01, 1)
	var pop := root.create_tween()
	pop.tween_property(root, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_interval(3.6)
	pop.tween_property(root, "scale", Vector3(1, 0.01, 1), 0.3)
	pop.tween_callback(root.queue_free)
	return root


## Draw every effect once, tiny, while the scene loads, so their shaders are
## compiled before the first footstep / pickup / ping (avoids a hitch mid-game).
static func prewarm(parent: Node3D, pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = pos
	parent.add_child(holder)
	puff(holder, Vector3.ZERO, Color.WHITE, 1, 0.01)
	burst(holder, Vector3.ZERO, Color.WHITE, 1, 0.01)
	var t := _trail(Color.WHITE)
	holder.add_child(t)
	var m := ping_marker(holder, Vector3.ZERO, Color.WHITE, "Come here! +1 Wood")
	m.scale = Vector3.ONE * 0.001
	holder.scale = Vector3.ONE * 0.01
	parent.get_tree().create_timer(0.6).timeout.connect(holder.queue_free)
