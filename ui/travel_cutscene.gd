class_name TravelCutscene
extends Control
## Between worlds: the ship streaks through space, the swollen sun burns hotter,
## Earth's ice caps melt and its sea creeps up, then the destination looms.
## ~10 s; click / Space / Esc skips. Time spent here still counts on Earth's clock.

signal finished

const KIT := "res://assets/kenney/space-kit/Models/GLTF format/"
const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"
## Shot start times (s): flight, sun, earth, arrival, end.
const SHOTS := [0.0, 2.6, 5.4, 8.4, 10.4]

const EARTH_SHADER := """
shader_type spatial;
uniform sampler2D noise;
uniform float sea = 0.5;
uniform float ice = 0.8;
void fragment() {
	float n = texture(noise, UV).r;
	float lat = abs(UV.y - 0.5) * 2.0;
	vec3 ocean = mix(vec3(0.02, 0.10, 0.32), vec3(0.06, 0.35, 0.62), smoothstep(sea - 0.25, sea, n));
	vec3 land = mix(vec3(0.22, 0.52, 0.2), vec3(0.62, 0.55, 0.36), smoothstep(sea, sea + 0.3, n));
	vec3 c = n > sea ? land : ocean;
	c = mix(c, vec3(0.94, 0.97, 1.0), smoothstep(ice, ice + 0.03, lat + n * 0.12));
	ALBEDO = c;
	ROUGHNESS = n > sea ? 0.9 : 0.2;
}
"""

var dest := "earth"
var _t := 0.0
var _done := false
var _cam: Camera3D
var _ship: Node3D
var _flame: MeshInstance3D
var _stars: Array[MeshInstance3D] = []
var _sun: SunRig
var _earth: MeshInstance3D
var _earth_mat: ShaderMaterial
var _planet: MeshInstance3D
var _caption: Label
var _sub: Label
var _fade: ColorRect
var _shot := -1
var _sea_from := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not get_parent() is Control:
		size = get_viewport_rect().size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_sea_from = maxf(Game.sea - 0.35, 0.0)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	box.add_child(vp)
	var root := Node3D.new()
	vp.add_child(root)
	_build_space(root)
	_caption = _text(46, Color(1, 0.9, 0.7))
	_caption.anchor_top = 0.68
	_caption.anchor_bottom = 0.68
	_sub = _text(22, Color(0.8, 0.9, 1.0))
	_sub.anchor_top = 0.78
	_sub.anchor_bottom = 0.78
	var hint := Label.new()
	hint.text = "Click / Space: skip"
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.position -= Vector2(150, 30)
	add_child(hint)
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 0.5)
	Audio.play("engine", -4.0, 0.8)


func _text(size: int, color: Color) -> Label:
	var l := Label.new()
	if ResourceLoader.exists(FONT):
		l.add_theme_font_override("font", load(FONT))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.anchor_left = 0.0
	l.anchor_right = 1.0
	l.modulate.a = 0.0
	add_child(l)
	return l


func _build_space(root: Node3D) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.35, 0.5)
	env.ambient_light_energy = 0.4
	env.glow_enabled = true
	env.glow_intensity = 1.1
	env.glow_bloom = 0.2
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var light := DirectionalLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.5)
	light.light_energy = 1.6
	light.rotation_degrees = Vector3(-20, -60, 0)
	root.add_child(light)
	# Star streaks.
	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.albedo_color = Color(0.85, 0.9, 1.0)
	star_mat.emission_enabled = true
	star_mat.emission = Color(0.8, 0.9, 1.0)
	star_mat.emission_energy_multiplier = 2.0
	var star_mesh := BoxMesh.new()
	star_mesh.size = Vector3(0.04, 0.04, 1.0)
	var rng := RandomNumberGenerator.new()
	for i in 220:
		var s := MeshInstance3D.new()
		s.mesh = star_mesh
		s.material_override = star_mat
		s.position = Vector3(rng.randf_range(-30, 30), rng.randf_range(-18, 18), rng.randf_range(-120, 10))
		if absf(s.position.x) < 3 and absf(s.position.y) < 3:
			s.position.x += 6.0
		root.add_child(s)
		_stars.append(s)
	# The crew's rocket.
	_ship = Node3D.new()
	root.add_child(_ship)
	var h := 0.0
	for part in ["rocket_baseA.glb", "rocket_fuelA.glb", "rocket_fuelA.glb", "rocket_topA.glb"]:
		var m := Models.spawn(KIT + part, 0.9 if part != "rocket_topA.glb" else 1.2)
		m.position.y = h
		h += 0.85
		_ship.add_child(m)
	_ship.rotation_degrees = Vector3(-90, 0, 0)     # nose forward (-z)
	_flame = MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.35
	cone.bottom_radius = 0.02
	cone.height = 2.4
	_flame.mesh = cone
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.6, 0.2)
	fm.emission_enabled = true
	fm.emission = Color(1.0, 0.5, 0.15)
	fm.emission_energy_multiplier = 4.0
	_flame.material_override = fm
	_flame.position.y = -1.3
	_ship.add_child(_flame)
	# The sun (with however much of the shield is built).
	_sun = SunRig.new()
	_sun.position = Vector3(0, 0, -400)
	_sun.scale = Vector3.ONE * 4.0
	root.add_child(_sun)
	_sun.set_segments(Game.shield, false)
	# Earth, its ice and sea moving with the real campaign clock.
	_earth = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 6.0
	sph.height = 12.0
	_earth.mesh = sph
	_earth_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = EARTH_SHADER
	_earth_mat.shader = sh
	var nt := NoiseTexture2D.new()
	nt.seamless = true
	nt.width = 512
	nt.height = 256
	var fnl := FastNoiseLite.new()
	fnl.seed = 4
	fnl.frequency = 0.012
	fnl.fractal_octaves = 5
	nt.noise = fnl
	_earth_mat.set_shader_parameter("noise", nt)
	_earth.material_override = _earth_mat
	_earth.position = Vector3(0, 0, -900)
	root.add_child(_earth)
	var atmo := MeshInstance3D.new()
	var a := SphereMesh.new()
	a.radius = 6.35
	a.height = 12.7
	atmo.mesh = a
	var am := StandardMaterial3D.new()
	am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	am.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	am.albedo_color = Color(0.4, 0.7, 1.0, 0.07)
	am.cull_mode = BaseMaterial3D.CULL_FRONT
	atmo.material_override = am
	_earth.add_child(atmo)
	# Destination world.
	var d := Planets.info(dest)
	_planet = MeshInstance3D.new()
	var ps := SphereMesh.new()
	ps.radius = 5.0
	ps.height = 10.0
	_planet.mesh = ps
	var pm := StandardMaterial3D.new()
	pm.albedo_color = d.sky_top.lerp(d.sky_horizon, 0.5)
	pm.rim_enabled = true
	pm.rim = 0.6
	_planet.material_override = pm
	_planet.position = Vector3(0, 0, -1600)
	root.add_child(_planet)
	_cam = Camera3D.new()
	_cam.fov = 60
	_cam.far = 3000
	root.add_child(_cam)


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var shot := 0
	for i in SHOTS.size() - 1:
		if _t >= SHOTS[i]:
			shot = i
	if _t >= SHOTS[-1]:
		finish()
		return
	if shot != _shot:
		_shot = shot
		_on_shot(shot)
	var k: float = (_t - SHOTS[shot]) / (SHOTS[shot + 1] - SHOTS[shot])
	_flame.scale = Vector3(1, 0.8 + randf() * 0.5, 1)
	for s in _stars:
		s.position.z += delta * 90.0
		if s.position.z > _cam.position.z + 5.0:
			s.position.z -= 130.0
	match shot:
		0:   # chase cam on the rocket, stars streaking past
			_ship.position = Vector3(sin(_t * 1.3) * 0.3, cos(_t * 1.1) * 0.2, 0)
			_cam.position = _ship.position + Vector3(2.6 - k * 1.2, 1.2, 5.5 - k * 1.5)
			_cam.look_at(_ship.position + Vector3(0, 0, -2))
			_ship.rotation_degrees.z = sin(_t * 2.0) * 8.0
		1:   # the sun, swelling and angrier
			_cam.position = _sun.position + Vector3(0, 6, 95 - k * 35)
			_cam.look_at(_sun.position)
			_sun.scale = Vector3.ONE * (4.0 + k * 1.2 + sin(_t * 9.0) * 0.06)
			_ship.position = _cam.position + Vector3(-6 + k * 12, -3, -14)
			_ship.rotation_degrees = Vector3(-90, 0, -90)
		2:   # Earth: ice caps shrink, the sea climbs
			var sea := lerpf(_sea_from, Game.sea, clampf(k * 1.3, 0, 1))
			_earth_mat.set_shader_parameter("sea", 0.45 + sea * 0.06)
			_earth_mat.set_shader_parameter("ice", 0.72 + sea * 0.05 + k * 0.02)
			_earth.rotation.y = _t * 0.08
			_cam.position = _earth.position + Vector3(4, 9, 20 - k * 5)
			_cam.look_at(_earth.position)
			_sub.text = "EARTH'S SEA  +%.2f m" % sea
		3:   # arrival
			_cam.position = _planet.position + Vector3(0, 1, 30 - k * 18)
			_cam.look_at(_planet.position)
			_ship.position = _cam.position + Vector3(0, -1.2, -4 - k * 20)
			_ship.rotation_degrees = Vector3(-90, 0, 0)
			if k > 0.75 and _fade.color.a == 0.0:
				create_tween().tween_property(_fade, "color:a", 1.0, 0.45)


func _on_shot(shot: int) -> void:
	var d := Planets.info(dest)
	var lines := [
		["LIFTOFF", "Course set for %s" % d.display_name],
		["THE SUN BURNS HOTTER", "Shield %d / 12" % Game.shield],
		["EARTH'S ICE IS MELTING", ""],
		[d.display_name.to_upper(), "Solar flare! Brace for impact!" if Game.crashing else "Approaching..."],
	]
	_caption.text = lines[shot][0]
	_sub.text = lines[shot][1]
	for l in [_caption, _sub]:
		l.modulate.a = 0.0
		var tw: Tween = l.create_tween()
		tw.tween_property(l, "modulate:a", 1.0, 0.4)
	if shot == 1:
		Audio.play("erupt", -8.0, 0.6)
	if shot == 3 and Game.crashing:
		Audio.play("warn", 0.0, 0.7)


func finish() -> void:
	if _done:
		return
	_done = true
	finished.emit()


func _input(event: InputEvent) -> void:
	if _done:
		return
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]) \
			or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		finish()
