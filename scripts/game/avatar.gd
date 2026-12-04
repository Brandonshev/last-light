class_name Avatar
extends Node3D
## Visual for one astronaut: model, walk bob, auto-swing tool, backpack stack, name tag.
## Purely cosmetic - positions come from the session.

const SPACE := "res://assets/kenney/space-kit/Models/GLTF format/"
const SURVIVAL := "res://assets/kenney/survival-kit/Models/GLB format/"
const TOOLS := { "wood": "tool-axe.glb", "stone": "tool-pickaxe.glb", "scrap": "tool-hammer.glb",
	"gold": "tool-pickaxe-upgraded.glb", "iron": "tool-hammer-upgraded.glb", "crystal": "tool-pickaxe-upgraded.glb" }

signal stepped(pos: Vector3)    ## a foot touched the ground (dust / splash / sound)

var player_id := 0
var color_index := 0
var suit_id := ""
var hat_id := "none"
var _hat_pivot: Node3D
var _hat: Node3D
var _ring_mat: StandardMaterial3D
var _anim_t := 0.0
var _body: Node3D
var _model: Node3D
var _tool_pivot: Node3D
var _tool: Node3D
var _tool_kind := ""
var _pack: Node3D
var _tag: Label3D
var _ring: MeshInstance3D
var _bob_t := 0.0
var _speed := 0.0
var _last_pos := Vector3.ZERO
var _facing := 0.0
var _step_n := 0


func setup(id: int, display_name: String, index: int, is_me: bool) -> void:
	player_id = id
	color_index = index
	_body = Node3D.new()
	add_child(_body)
	suit_id = Cosmetics.default_suit(index)
	_build_model()
	# Coloured ground ring so each player is easy to find.
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.52
	torus.rings = 24
	_ring.mesh = torus
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = suit_color()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring.material_override = _ring_mat
	_ring.scale = Vector3(1, 0.2, 1)
	_ring.position.y = 0.04
	add_child(_ring)
	# Tool in the right hand.
	_tool_pivot = Node3D.new()
	_tool_pivot.position = Vector3(0.32, 0.6, 0.1)
	_body.add_child(_tool_pivot)
	_set_tool("wood")
	# Backpack stack on the back.
	_pack = Node3D.new()
	_pack.position = Vector3(0, 0.55, -0.32)
	_body.add_child(_pack)
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position.y = 1.9
	_tag.font_size = 40
	_tag.pixel_size = 0.01
	_tag.outline_size = 12
	_tag.no_depth_test = true
	_tag.modulate = suit_color().lightened(0.35)
	add_child(_tag)
	set_display_name(display_name, is_me)
	_last_pos = position


func suit_color() -> Color:
	return Cosmetics.suit_color(suit_id)


func _build_model() -> void:
	if _model:
		_model.queue_free()
	_model = Models.spawn(SPACE + ("astronautA.glb" if color_index % 2 == 0 else "astronautB.glb"), 1.25)
	_body.add_child(_model)
	_body.move_child(_model, 0)
	_tint_model(_model, suit_color())
	if _hat_pivot == null:
		_hat_pivot = Node3D.new()
		_hat_pivot.name = "HatPivot"
		_body.add_child(_hat_pivot)
	# Sit the hat on top of the helmet, wherever this model's head is.
	var box := _mesh_bounds(_model, _model.transform)
	_hat_pivot.position = Vector3(box.get_center().x, box.end.y - 0.06, box.get_center().z + 0.02)


func _mesh_bounds(node: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	for c in node.get_children():
		if not (c is Node3D):
			continue
		var cx: Transform3D = xf * (c as Node3D).transform
		var b := AABB()
		var has := false
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			b = cx * (c as MeshInstance3D).mesh.get_aabb()
			has = true
		var sub := _mesh_bounds(c, cx)
		if sub.size != Vector3.ZERO:
			b = sub if not has else b.merge(sub)
			has = true
		if has:
			out = b if first else out.merge(b)
			first = false
	return out


## Apply a chosen suit and hat (shown to everyone).
func set_look(suit: String, hat: String) -> void:
	if suit != "" and Cosmetics.SUITS.has(suit) and suit != suit_id:
		suit_id = suit
		_build_model()
		_ring_mat.albedo_color = suit_color()
		_tag.modulate = suit_color().lightened(0.35)
		Fx.squash(_body, 0.2)
	if not Cosmetics.HATS.has(hat):
		hat = "none"
	if hat != hat_id or (_hat == null and hat != "none"):
		hat_id = hat
		if _hat:
			_hat.queue_free()
			_hat = null
		if hat != "none":
			_hat = Cosmetics.make_hat(hat)
			_hat_pivot.add_child(_hat)
			_hat.scale = Vector3.ONE * 0.2
			var tw := _hat.create_tween()
			tw.tween_property(_hat, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_display_name(n: String, is_me: bool) -> void:
	_tag.text = n + (" (you)" if is_me else "")


func _tint_model(node: Node, c: Color) -> void:
	# Kenney astronauts share one palette texture; a gentle tint keeps them readable
	# while telling the two players apart.
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			for s in mi.mesh.get_surface_count():
				var base := mi.mesh.surface_get_material(s)
				if base is StandardMaterial3D:
					var m := (base as StandardMaterial3D).duplicate()
					m.albedo_color = m.albedo_color * c.lerp(Color.WHITE, 0.45)
					# Bright rim in the suit colour so players pop off any terrain.
					m.rim_enabled = true
					m.rim = 0.85
					m.rim_tint = 0.15
					m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
					m.emission_enabled = true
					m.emission = c * 0.08
					mi.set_surface_override_material(s, m)
		_tint_model(child, c)


func _set_tool(kind: String) -> void:
	if kind == _tool_kind or not TOOLS.has(kind):
		return
	_tool_kind = kind
	if _tool:
		_tool.queue_free()
	_tool = Models.spawn(SURVIVAL + TOOLS[kind], 0.55)
	_tool.rotation_degrees = Vector3(0, 90, 0)
	_tool_pivot.add_child(_tool)


## Play one tool swing at a node of this resource type.
func swing(resource: String) -> void:
	_set_tool(resource)
	var tw := create_tween()
	tw.tween_property(_tool_pivot, "rotation:x", -1.6, 0.09).set_ease(Tween.EASE_OUT)
	tw.tween_property(_tool_pivot, "rotation:x", 0.9, 0.08).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.06)          # hit pause: hold the impact for a beat
	tw.tween_property(_tool_pivot, "rotation:x", 0.0, 0.2)
	Fx.squash(_body, 0.08)


func face_towards(p: Vector3) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.05:
		_facing = atan2(d.x, d.z)


## Items is the backpack contents, e.g. ["wood", "wood", "stone"].
func set_pack(items: Array) -> void:
	for c in _pack.get_children():
		c.queue_free()
	for i in items.size():
		var cube := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.34, 0.11, 0.2)
		cube.mesh = box
		var m := StandardMaterial3D.new()
		m.albedo_color = Planets.RESOURCES[items[i]].color
		cube.material_override = m
		cube.position = Vector3(sin(i * 1.7) * 0.03, i * 0.12, 0)
		cube.rotation.y = sin(i * 2.3) * 0.15
		_pack.add_child(cube)
	if items.size() > 0:
		Fx.squash(_pack, 0.25)


func _process(delta: float) -> void:
	if _hat:
		_anim_t += delta
		_animate_hat(_hat)
	var moved := position - _last_pos
	moved.y = 0
	_speed = lerpf(_speed, moved.length() / maxf(delta, 0.0001), 0.3)
	_last_pos = position
	if moved.length() > 0.002:
		_facing = atan2(moved.x, moved.z)
	_body.rotation.y = lerp_angle(_body.rotation.y, _facing, 1.0 - exp(-14.0 * delta))
	# Walk bob + waddle while moving, gentle breathing while idle.
	if _speed > 0.4:
		_bob_t += delta * 11.0
		var n := int(_bob_t / PI)
		if n != _step_n:
			_step_n = n
			stepped.emit(global_position + Vector3(0.12 if n % 2 else -0.12, 0, 0).rotated(Vector3.UP, _facing))
		_body.position.y = absf(sin(_bob_t)) * 0.12
		_body.rotation.z = sin(_bob_t) * 0.08
	else:
		_bob_t += delta * 2.0
		_body.position.y = lerpf(_body.position.y, sin(_bob_t) * 0.015, 0.2)
		_body.rotation.z = lerpf(_body.rotation.z, 0.0, 0.2)


func _animate_hat(n: Node) -> void:
	for c in n.get_children():
		if c.name == "Spin":
			c.rotation.y = _anim_t * (9.0 if hat_id == "propeller" else 1.6)
		elif c.name == "Bob":
			if not c.has_meta("y0"):
				c.set_meta("y0", c.position.y)
			c.position.y = float(c.get_meta("y0")) + sin(_anim_t * 2.4) * 0.04
		_animate_hat(c)
