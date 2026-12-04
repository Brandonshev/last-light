class_name Cosmetics
## Suits, hats and the achievements that unlock them. Cosmetics are earned,
## never bought. Achievements belong to the crew's world (saved by the host);
## each player's chosen look is saved on their own machine (Settings).
## Hats are built from simple primitives in code, all original.

const ACHIEVEMENTS := {
	"first_haul": { "name": "First haul", "desc": "Launch from any planet with cargo aboard" },
	"repair_crew": { "name": "Repair crew", "desc": "Repair the Engine, Hull and Antenna" },
	"close_call": { "name": "Close call", "desc": "Launch with under 5 seconds before the pad floods" },
	"deep_breath": { "name": "Deep breath", "desc": "Finish an expedition without the shared oxygen dropping below half" },
	"explorer": { "name": "Explorer", "desc": "Visit all four worlds" },
	"icebreaker": { "name": "Icebreaker", "desc": "Break 20 ice tiles on Glacis" },
	"gold_rush": { "name": "Gold rush", "desc": "Bank 500 gold in total" },
	"mad_scientist": { "name": "Mad scientist", "desc": "Have every risky tech installed at once" },
	"maxed": { "name": "Fully tuned", "desc": "Max out any workshop upgrade" },
	"sunkeeper": { "name": "Sunkeeper", "desc": "Complete the sun shield" },
	"unstable_run": { "name": "Orbit breaker", "desc": "Launch successfully from an Unstable orbit expedition" },
}

const SUITS := {
	"ember": { "name": "Ember", "color": Color(1.0, 0.6, 0.2), "unlock": "" },
	"sky": { "name": "Sky", "color": Color(0.25, 0.8, 1.0), "unlock": "" },
	"moss": { "name": "Moss", "color": Color(0.55, 1.0, 0.35), "unlock": "deep_breath" },
	"rose": { "name": "Rose", "color": Color(1.0, 0.45, 0.75), "unlock": "repair_crew" },
	"solar": { "name": "Solar gold", "color": Color(1.0, 0.85, 0.3), "unlock": "sunkeeper" },
	"void": { "name": "Void", "color": Color(0.6, 0.45, 1.0), "unlock": "unstable_run" },
}
const DEFAULT_SUITS := ["ember", "sky"]

const HATS := {
	"none": { "name": "No hat", "unlock": "" },
	"beanie": { "name": "Knit beanie", "unlock": "first_haul" },
	"sprout": { "name": "Sprout", "unlock": "repair_crew" },
	"antenna": { "name": "Antenna", "unlock": "close_call" },
	"cone": { "name": "Survey cone", "unlock": "explorer" },
	"snowcap": { "name": "Snow cap", "unlock": "icebreaker" },
	"crown": { "name": "Ore crown", "unlock": "gold_rush" },
	"horns": { "name": "Ember horns", "unlock": "mad_scientist" },
	"propeller": { "name": "Propeller cap", "unlock": "maxed" },
	"halo": { "name": "Solar halo", "unlock": "sunkeeper" },
	"lantern": { "name": "Star lantern", "unlock": "unstable_run" },
}


static func default_suit(player_index: int) -> String:
	return DEFAULT_SUITS[player_index % DEFAULT_SUITS.size()]


static func suit_color(id: String) -> Color:
	return SUITS.get(id, SUITS.ember).color


static func is_unlocked(kind: String, id: String) -> bool:
	var table: Dictionary = SUITS if kind == "suit" else HATS
	if not table.has(id):
		return false
	var a: String = table[id].unlock
	return a == "" or Game.achievements.has(a)


## Items an achievement unlocks, e.g. ["Rose suit", "Sprout hat"].
static func rewards(achievement: String) -> Array:
	var out := []
	for id in SUITS:
		if SUITS[id].unlock == achievement:
			out.append(SUITS[id].name + " suit")
	for id in HATS:
		if HATS[id].unlock == achievement:
			out.append(HATS[id].name)
	return out


## Unlockable items (not the free defaults) and how many the crew has.
static func unlock_counts() -> Vector2i:
	var total := 0
	var have := 0
	for table in [SUITS, HATS]:
		for id in table:
			var a: String = table[id].unlock
			if a == "":
				continue
			total += 1
			if Game.achievements.has(a):
				have += 1
	return Vector2i(have, total)


# ------------------------------------------------------------------ hat models

static func _mat(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.75
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


static func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


static func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 10
	s.rings = 6
	return s


static func _cyl(top: float, bottom: float, h: float, sides := 10) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	return c


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


## Builds a hat whose origin sits on top of the head. Nodes named "Spin"
## rotate and "Bob" float (animated by the avatar).
static func make_hat(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Hat"
	match id:
		"beanie":
			var knit := _mat(Color(0.85, 0.25, 0.2))
			_part(root, _sphere(0.27), knit, Vector3(0, -0.02, 0), Vector3.ZERO, Vector3(1, 0.62, 1))
			_part(root, _cyl(0.28, 0.28, 0.08, 12), _mat(Color(0.95, 0.9, 0.8)), Vector3(0, -0.06, 0))
			_part(root, _sphere(0.07), _mat(Color(0.95, 0.9, 0.8)), Vector3(0, 0.17, 0))
		"snowcap":
			_part(root, _sphere(0.27), _mat(Color(0.92, 0.96, 1.0)), Vector3(0, -0.02, 0), Vector3.ZERO, Vector3(1, 0.62, 1))
			_part(root, _cyl(0.28, 0.28, 0.08, 12), _mat(Color(0.3, 0.55, 0.95)), Vector3(0, -0.06, 0))
			_part(root, _sphere(0.11), _mat(Color(1, 1, 1), 0.3), Vector3(0, 0.2, 0))
			for i in 3:
				_part(root, _box(0.05, 0.03, 0.05), _mat(Color(0.3, 0.55, 0.95)), Vector3(cos(i * 2.1) * 0.2, 0.03, sin(i * 2.1) * 0.2))
		"sprout":
			var green := _mat(Color(0.35, 0.85, 0.3))
			_part(root, _cyl(0.018, 0.025, 0.24, 6), green, Vector3(0, 0.1, 0))
			_part(root, _sphere(0.1), green, Vector3(0.09, 0.22, 0), Vector3(0, 0, -0.6), Vector3(1.0, 0.3, 0.55))
			_part(root, _sphere(0.08), _mat(Color(0.5, 0.95, 0.4)), Vector3(-0.07, 0.18, 0), Vector3(0, 0, 0.6), Vector3(1.0, 0.3, 0.55))
		"antenna":
			var metal := _mat(Color(0.75, 0.78, 0.85))
			_part(root, _cyl(0.1, 0.13, 0.05), metal, Vector3(0, 0.0, 0))
			_part(root, _cyl(0.014, 0.014, 0.42, 6), metal, Vector3(0, 0.22, 0))
			var tip := Node3D.new()
			tip.name = "Bob"
			tip.position = Vector3(0, 0.45, 0)
			root.add_child(tip)
			_part(tip, _sphere(0.055), _mat(Color(1.0, 0.25, 0.2), 2.5), Vector3.ZERO)
		"cone":
			var orange := _mat(Color(1.0, 0.45, 0.1))
			_part(root, _box(0.36, 0.04, 0.36), orange, Vector3(0, 0.0, 0))
			_part(root, _cyl(0.035, 0.16, 0.42, 12), orange, Vector3(0, 0.22, 0))
			_part(root, _cyl(0.1, 0.125, 0.07, 12), _mat(Color(1, 1, 1), 0.4), Vector3(0, 0.2, 0))
		"crown":
			var gold := _mat(Color(1.0, 0.78, 0.25), 0.4)
			_part(root, _cyl(0.22, 0.2, 0.11, 10), gold, Vector3(0, 0.03, 0))
			for i in 5:
				var a := TAU * i / 5.0
				_part(root, _cyl(0.0, 0.055, 0.15, 4), gold, Vector3(cos(a) * 0.19, 0.15, sin(a) * 0.19))
				_part(root, _sphere(0.03), _mat(Color(0.75, 0.4, 1.0), 1.5), Vector3(cos(a + 0.6) * 0.215, 0.04, sin(a + 0.6) * 0.215))
		"horns":
			var dark := _mat(Color(0.3, 0.1, 0.08))
			for sgn in [-1.0, 1.0]:
				var h := Node3D.new()
				h.position = Vector3(0.14 * sgn, 0.0, 0)
				h.rotation = Vector3(0, 0, -0.55 * sgn)
				root.add_child(h)
				_part(h, _cyl(0.0, 0.065, 0.26, 6), dark, Vector3(0, 0.13, 0))
				_part(h, _cyl(0.0, 0.025, 0.08, 6), _mat(Color(1.0, 0.45, 0.1), 2.5), Vector3(0, 0.25, 0))
		"propeller":
			var cap := _sphere(0.26)
			cap.is_hemisphere = true
			cap.height = 0.26
			_part(root, cap, _mat(Color(0.3, 0.65, 1.0)), Vector3(0, -0.06, 0), Vector3.ZERO, Vector3(1, 0.8, 1))
			_part(root, _cyl(0.265, 0.265, 0.05, 12), _mat(Color(1, 0.85, 0.25)), Vector3(0, -0.05, 0))
			_part(root, _box(0.2, 0.02, 0.16), _mat(Color(1, 0.35, 0.3)), Vector3(0, -0.07, 0.3))
			_part(root, _cyl(0.015, 0.015, 0.16, 6), _mat(Color(0.8, 0.8, 0.8)), Vector3(0, 0.15, 0))
			var spin := Node3D.new()
			spin.name = "Spin"
			spin.position = Vector3(0, 0.23, 0)
			root.add_child(spin)
			_part(spin, _box(0.5, 0.015, 0.07), _mat(Color(0.95, 0.95, 1.0)), Vector3.ZERO, Vector3(0.25, 0, 0))
		"halo":
			var bob := Node3D.new()
			bob.name = "Bob"
			bob.position = Vector3(0, 0.22, 0)
			root.add_child(bob)
			var tor := TorusMesh.new()
			tor.inner_radius = 0.17
			tor.outer_radius = 0.22
			tor.rings = 24
			tor.ring_segments = 6
			_part(bob, tor, _mat(Color(1.0, 0.85, 0.35), 3.0), Vector3.ZERO)
		"lantern":
			var spin := Node3D.new()
			spin.name = "Spin"
			root.add_child(spin)
			var orb := Node3D.new()
			orb.name = "Bob"
			orb.position = Vector3(0.42, 0.1, 0)
			spin.add_child(orb)
			_part(orb, _sphere(0.09), _mat(Color(0.55, 0.9, 1.0), 3.5), Vector3.ZERO)
			var ring := TorusMesh.new()
			ring.inner_radius = 0.12
			ring.outer_radius = 0.14
			_part(orb, ring, _mat(Color(0.8, 0.6, 1.0), 2.0), Vector3.ZERO, Vector3(PI / 2.0, 0, 0))
	return root
