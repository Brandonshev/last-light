class_name SunRig
extends Node3D
## The swollen sun and the 12-segment shield being built around it.
## Lives on the camera so it is always in the sky of every world, whatever the
## top-down camera can see. Each built segment is a glowing panel in the ring.

const RING_RADIUS := 7.6
const ANGRY := Color(1.0, 0.36, 0.1)
const CALM := Color(1.0, 0.86, 0.55)

var _sun: MeshInstance3D
var _sun_mat: StandardMaterial3D
var _corona: MeshInstance3D
var _corona_mat: StandardMaterial3D
var _panels: Array[MeshInstance3D] = []
var _built_mat: StandardMaterial3D
var _empty_mat: StandardMaterial3D
var _count := 0
var _t := 0.0
var _calm := 0.0       ## 0 = raging, 1 = shield complete


func _ready() -> void:
	_sun_mat = _mat(ANGRY, 3.0, 1.0)
	_sun = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 5.0
	sph.height = 10.0
	_sun.mesh = sph
	_sun.material_override = _sun_mat
	add_child(_sun)
	_corona_mat = _mat(ANGRY, 2.0, 0.22)
	_corona = MeshInstance3D.new()
	var c := SphereMesh.new()
	c.radius = 6.4
	c.height = 12.8
	_corona.mesh = c
	_corona.material_override = _corona_mat
	add_child(_corona)
	_built_mat = _mat(Color(0.45, 0.95, 1.0), 2.2, 0.95)
	_empty_mat = _mat(Color(0.35, 0.4, 0.55), 0.0, 0.55)
	for i in Upgrades.SHIELD_SEGMENTS:
		var p := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(3.4, 1.15, 0.25)
		p.mesh = box
		var a := TAU * i / Upgrades.SHIELD_SEGMENTS + PI / 2.0
		p.position = Vector3(cos(a), sin(a), 0.5) * RING_RADIUS
		p.position.z = 0.5
		p.rotation.z = a + PI / 2.0
		p.material_override = _empty_mat
		add_child(p)
		_panels.append(p)
	set_segments(Game.shield, false)


func _mat(color: Color, emission: float, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_fog = true
	m.no_depth_test = true   # sky overlay: never clipped by trees on the far shore
	m.render_priority = 10
	m.albedo_color = Color(color, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


func set_segments(n: int, animate := true) -> void:
	for i in _panels.size():
		var p := _panels[i]
		var built := i < n
		p.material_override = _built_mat if built else _empty_mat
		if built and i >= _count and animate:
			p.scale = Vector3.ONE * 0.2
			var tw := p.create_tween()
			tw.tween_property(p, "scale", Vector3.ONE * 1.25, 0.35).set_trans(Tween.TRANS_BACK)
			tw.tween_property(p, "scale", Vector3.ONE, 0.25)
	_count = n
	if not Game.completed:
		_calm = 0.6 * float(n) / Upgrades.SHIELD_SEGMENTS
	else:
		_calm = 1.0
	_apply_calm()


func _apply_calm() -> void:
	var col := ANGRY.lerp(CALM, _calm)
	_sun_mat.albedo_color = col
	_sun_mat.emission = col
	_corona_mat.albedo_color = Color(col, 0.22 * (1.0 - _calm * 0.6))
	_corona_mat.emission = col
	_sun.scale = Vector3.ONE * lerpf(1.0, 0.72, _calm)


## The ending: the ring closes in, flares, and the sun settles.
func play_finale() -> void:
	var tw := create_tween()
	for i in _panels.size():
		var p := _panels[i]
		var a := TAU * i / Upgrades.SHIELD_SEGMENTS + PI / 2.0
		tw.parallel().tween_property(p, "position", Vector3(cos(a), sin(a), 0) * 5.4 + Vector3(0, 0, 0.5), 1.8).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(self, "_calm", 1.0, 2.6)
	tw.parallel().tween_property(_built_mat, "emission_energy_multiplier", 6.0, 1.2)
	tw.tween_property(_built_mat, "emission_energy_multiplier", 2.2, 1.0)


func _process(delta: float) -> void:
	_t += delta
	# A raging sun throbs; a shielded one barely breathes.
	var throb := (1.0 - _calm) * 0.06 * sin(_t * 2.3) + 0.01 * sin(_t * 0.7)
	_corona.scale = Vector3.ONE * (1.0 + throb * 2.0) * _sun.scale.x
	_apply_calm()
