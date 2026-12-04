extends Node3D
## v0.2.0 network proof: coloured capsules moving with WASD.
## Host simulates every player from their inputs and broadcasts positions.
## Clients predict their own capsule and smoothly interpolate everyone else.

const SPEED := 6.0
const ARENA_HALF := 18.0
const SEND_RATE := 20.0          # input/state messages per second
const COLORS := [Color(1.0, 0.55, 0.15), Color(0.2, 0.8, 1.0), Color(0.5, 1.0, 0.3), Color(1.0, 0.35, 0.8)]

var _avatars := {}               # id -> Node3D
var _targets := {}               # id -> Vector3 (latest authoritative position)
var _inputs := {}                # host: id -> Vector2 latest input
var _send_accum := 0.0
var _last_input := Vector2.ZERO
var _camera: Camera3D
var _hud: Label
var _toast: Label
var _toast_time := 0.0


func _ready() -> void:
	_build_world()
	_build_hud()
	Net.message.connect(_on_message)
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	Net.disconnected.connect(func(reason): Game.return_to_menu(reason))
	for id in Net.players:
		_ensure_avatar(id)
	if not Net.is_online() and Net.players.is_empty():
		# Started the scene directly (F6 in the editor): run as a solo host.
		Net.is_host = true
		Net.my_id = Net.HOST_ID
		Net.players = { Net.HOST_ID: "Player 1" }
		_ensure_avatar(Net.HOST_ID)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Game.return_to_menu("You left the game.")


func _read_input() -> Vector2:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return Vector2.ZERO
	var v := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	return v.normalized() if v.length() > 1.0 else v


func _physics_process(delta: float) -> void:
	var input := _read_input() if get_window().has_focus() else Vector2.ZERO
	if Game.debug_input != null:
		input = Game.debug_input
	_send_accum += delta
	var tick := _send_accum >= 1.0 / SEND_RATE
	if tick:
		_send_accum = 0.0

	if Net.is_host:
		_inputs[Net.my_id] = input
		for id in _avatars:
			var dir: Vector2 = _inputs.get(id, Vector2.ZERO)
			var p: Vector3 = _targets.get(id, _avatars[id].position)
			p += Vector3(dir.x, 0, dir.y) * SPEED * delta
			p.x = clampf(p.x, -ARENA_HALF, ARENA_HALF)
			p.z = clampf(p.z, -ARENA_HALF, ARENA_HALF)
			_targets[id] = p
		if tick:
			var state := []
			for id in _targets:
				var p: Vector3 = _targets[id]
				state.append([id, snappedf(p.x, 0.01), snappedf(p.z, 0.01)])
			Net.broadcast("state", state)
	else:
		# Client-side prediction for our own capsule.
		var me: Node3D = _avatars.get(Net.my_id)
		if me:
			me.position += Vector3(input.x, 0, input.y) * SPEED * delta
			me.position.x = clampf(me.position.x, -ARENA_HALF, ARENA_HALF)
			me.position.z = clampf(me.position.z, -ARENA_HALF, ARENA_HALF)
		if tick and (input != _last_input or input != Vector2.ZERO):
			Net.send_to_host("input", [input.x, input.y])
			_last_input = input
		elif tick and _last_input != Vector2.ZERO:
			Net.send_to_host("input", [0, 0])
			_last_input = Vector2.ZERO


func _process(delta: float) -> void:
	var k := 1.0 - exp(-12.0 * delta)
	for id in _avatars:
		var a: Node3D = _avatars[id]
		if not _targets.has(id):
			continue
		var target: Vector3 = _targets[id]
		if Net.is_host:
			a.position = target
		elif id == Net.my_id:
			# Reconcile prediction: snap if far off, settle gently when standing still.
			var err := a.position.distance_to(target)
			if err > 2.5:
				a.position = target
			elif _last_input == Vector2.ZERO and err > 0.02:
				a.position = a.position.lerp(target, 1.0 - exp(-4.0 * delta))
		else:
			a.position = a.position.lerp(target, k)
	var me: Node3D = _avatars.get(Net.my_id)
	if me and _camera:
		var want := me.position + Vector3(0, 14, 11)
		_camera.position = _camera.position.lerp(want, 1.0 - exp(-5.0 * delta))
		_camera.look_at(me.position + Vector3(0, 0.5, 0))
	_update_hud(delta)


func _on_message(from_id: int, kind: String, data: Variant) -> void:
	match kind:
		"input":
			if Net.is_host and data is Array and data.size() == 2:
				_inputs[from_id] = Vector2(float(data[0]), float(data[1])).limit_length(1.0)
		"state":
			if not Net.is_host and data is Array:
				for e in data:
					var id := int(e[0])
					_ensure_avatar(id)
					var first := not _targets.has(id)
					_targets[id] = Vector3(float(e[1]), 0, float(e[2]))
					if first:
						_avatars[id].position = _targets[id]


func _on_peer_joined(id: int, player_name: String) -> void:
	_ensure_avatar(id)
	_show_toast("%s joined" % player_name)
	if Net.is_host:
		Net.send_to(id, "start")   # late joiner: pull them straight into the session


func _on_peer_left(id: int, player_name: String) -> void:
	if _avatars.has(id):
		_avatars[id].queue_free()
		_avatars.erase(id)
	_targets.erase(id)
	_inputs.erase(id)
	_show_toast("%s left - waiting for them to rejoin" % player_name)


# ------------------------------------------------------------------ building

func _ensure_avatar(id: int) -> void:
	if _avatars.has(id):
		_update_tag(id)
		return
	var root := Node3D.new()
	root.name = "Player%d" % id
	var mesh := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.45
	capsule.height = 1.6
	mesh.mesh = capsule
	mesh.position.y = 0.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLORS[_color_index(id)]
	mat.roughness = 0.6
	mesh.material_override = mat
	root.add_child(mesh)
	var visor := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.22, 0.2)
	visor.mesh = box
	visor.position = Vector3(0, 1.25, 0.38)
	var vm := StandardMaterial3D.new()
	vm.albedo_color = Color(0.1, 0.15, 0.25)
	vm.metallic = 0.8
	vm.roughness = 0.15
	visor.material_override = vm
	root.add_child(visor)
	var tag := Label3D.new()
	tag.name = "Tag"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 2.2
	tag.font_size = 48
	tag.pixel_size = 0.01
	tag.outline_size = 12
	tag.no_depth_test = true
	root.add_child(tag)
	# Spread spawn points so capsules don't overlap.
	root.position = Vector3(-2.0 + 1.5 * _color_index(id), 0, 0)
	add_child(root)
	_avatars[id] = root
	if Net.is_host:
		_targets[id] = root.position
	_update_tag(id)


func _update_tag(id: int) -> void:
	var tag: Label3D = _avatars[id].get_node("Tag")
	var n: String = Net.players.get(id, "Player")
	tag.text = n + (" (you)" if id == Net.my_id else "")
	tag.modulate = COLORS[_color_index(id)].lightened(0.3)


func _color_index(id: int) -> int:
	var ids := Net.players.keys()
	ids.sort()
	var i := ids.find(id)
	return (i if i >= 0 else id) % COLORS.size()


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.06, 0.05, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.5, 0.7)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.75, 0.5)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-55, 35, 0)
	add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(ARENA_HALF * 2 + 2, ARENA_HALF * 2 + 2)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.25, 0.42, 0.3)
	ground.material_override = gm
	add_child(ground)

	# A few markers so movement is easy to read.
	for i in 12:
		var m := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.3
		cyl.bottom_radius = 0.5
		cyl.height = 1.0
		m.mesh = cyl
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color(0.55, 0.5, 0.45)
		m.material_override = mm
		var ang := TAU * i / 12.0
		m.position = Vector3(cos(ang) * 10.0, 0.5, sin(ang) * 10.0)
		add_child(m)

	_camera = Camera3D.new()
	_camera.position = Vector3(0, 14, 11)
	_camera.fov = 50
	add_child(_camera)
	_camera.look_at(Vector3.ZERO)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 18)
	_hud.add_theme_constant_override("outline_size", 4)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_hud)
	_toast = Label.new()
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.position.y = 60
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 22)
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(_toast)


func _update_hud(delta: float) -> void:
	var room := Net.room_code if Net.room_code != "" else "LAN"
	var role := "HOST" if Net.is_host else "CLIENT"
	_hud.text = "Room %s  |  %s  |  Crew: %d\nWASD / arrows to move  -  Esc to leave" % [room, role, Net.players.size()]
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time, 0.0, 1.0)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast_time = 3.0
