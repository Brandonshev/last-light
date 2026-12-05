class_name Briefing
extends Control
## Opening briefing. A mission-control room whose giant front screen carries the
## flight director (left) and live tutorial clips played on a real island (right).
## Subtitles type out a few letters at a time with Animal-Crossing-style babble.
## Click / Space / Enter = next line (or finish the current one), Esc = skip.

signal finished

const KIT := "res://assets/kenney/space-kit/Models/GLTF format/"
const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"
const CPS := 32.0                  ## subtitle letters per second
const SCREEN := Vector2i(1280, 720)
const STUDIO := 400.0              ## height of the director's little studio, far above the island

## [what the director says, clip on the screen, keys shown on the clip]
const LINES := [
	["...is this thing on? Oh! Hello hello, new recruits! Welcome to Mission Control!", "intro", ""],
	["I'm Director Pim. We are in a teeny bit of trouble, so listen close, okay?", "sun", ""],
	["Our sun keeps getting hotter and hotter. It is melting all the ice on Earth...", "sun", ""],
	["...so Earth's sea keeps rising. Every single minute. Even while you are away on other planets!", "flood", ""],
	["Your mission: fly to the planets, gather what they have, and build a Sun Shield. Twelve pieces! It cools the sun and stops the sea.", "shield", ""],
	["The faster you finish, the less of Earth ends up underwater. And if the sea reaches Earth's launch pad... Earth is lost!", "flood", ""],
	["Okay, controls! Walk with W A S D or the arrow keys. W always walks away from the camera.", "walk", "W  A  S  D"],
	["Press SPACE to jump! A jump gets you up a cliff that is one step too tall to walk up.", "jump", "SPACE"],
	["Hold Z or C, or drag with the right mouse button, to swing the camera around you.", "orbit", "Z   C   or   RIGHT-DRAG"],
	["To harvest, walk straight INTO trees, rocks and ore and your astronaut swings away. Just walking past them sideways won't pick them up!", "harvest", "WALK INTO IT"],
	["The workshop sells upgrades: a bigger backpack, faster mining, Fortune for extra loot per hit, and more!", "station", "E  AT THE WORKSHOP"],
	["Your backpack only holds so much. Carry it to the stockpile by the ship to bank it for the whole crew.", "bank", ""],
	["Your oxygen tank is shared with your crewmate. Grab blue canisters to top it up. Run dry, and you are hauled back to the ship!", "oxygen", ""],
	["Banked loot builds things. Stand on a glowing ghost tile to grow the island. New land comes with rich bonus resources!", "expand", "STAND STILL ON IT"],
	["Press E at a station to repair the ship, buy upgrades and try risky tech. Big choices need both crew: Y for yes, N for no.", "station", "E     Y / N"],
	["Open the star map with M or Tab. Unlocking a new planet costs a LOT, so plan your hauls!", "map", "M  or  TAB"],
	["Every world is different: lava geysers, cracking ice, spore swamps, and a dark moon where you build a whole factory!", "worlds", ""],
	["When it is time to go, BOTH of you stand on the launch pad and hold E. Liftoff!", "launch", "HOLD  E"],
	["Q drops a 'come here' marker for your crewmate. L opens your logbook. Esc opens the menu.", "ping", "Q     L     ESC"],
	["That's everything! The sun won't wait, and neither will the sea. Good luck out there, crew!", "outro", ""],
]
const CLIP_TITLES := { "intro": "MISSION CONTROL", "sun": "THE SUN", "flood": "EARTH'S SEA", "shield": "SUN SHIELD",
	"walk": "MOVE", "jump": "JUMP", "orbit": "CAMERA", "harvest": "HARVEST", "bank": "BANK YOUR HAUL",
	"oxygen": "OXYGEN", "expand": "GROW THE ISLAND", "station": "STATIONS & VOTES", "map": "STAR MAP",
	"worlds": "THE WORLDS", "launch": "LAUNCH", "ping": "MORE KEYS", "outro": "GOOD LUCK" }

var _line := -1
var _shown := 0.0                  ## letters revealed of the current line
var _t := 0.0
var _intro_t := 0.0
var _clip := "intro"
var _clip_t := 0.0
var _done := false
var _blip_n := 0

# main room
var _room_cam: Camera3D
var _lamps: Array[MeshInstance3D] = []
# screen
var _screen_vp: SubViewport
var _clip_vp: SubViewport
var _clip_cam: Camera3D
var _boss_cam: Camera3D
var _boss: Node3D
var _static: ColorRect
var _clip_title: Label
var _keys: Label
var _ticker: Label
var _planets: Control
var _boss_box: Control
var _wave: Control
# clip world
var _world: PlanetWorld
var _world_vp: SubViewport
var _avatar: Avatar
var _sun: SunRig
var _cliff := []                   ## [low cell, high cell] for the jump clip
var _tree := {}
var _marker: Node3D
var _built_ghost := false
var _ship_rest := Vector3.ZERO
# subtitles
var _sub: Label
var _sub_box: Control
var _hint: Label
var _fade: ColorRect
var _voices: Array[AudioStreamPlayer] = []
var _blips: Array[AudioStreamWAV] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not get_parent() is Control:
		size = get_viewport_rect().size     # anchors don't size a Control under a Window
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_build_clip_world()
	_build_screen()
	_build_room()
	_build_subtitles()
	_build_voice()
	_fade.color.a = 1.0
	create_tween().tween_property(_fade, "color:a", 0.0, 1.6)


# ============================================================== main room

func _build_room() -> void:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	box.add_child(vp)
	var root := Node3D.new()
	vp.add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.015, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.32, 0.5)
	env.ambient_light_energy = 0.35
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.15
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.16, 0.3)
	env.fog_density = 0.012
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	# Floor, back wall, side walls.
	_box(root, Vector3(44, 0.2, 40), Vector3(0, -0.1, 0), Color(0.08, 0.09, 0.12), 0.35)
	_box(root, Vector3(44, 16, 0.4), Vector3(0, 8, -14.5), Color(0.06, 0.07, 0.1))
	for x in [-14.0, 14.0]:
		_box(root, Vector3(0.4, 16, 40), Vector3(x, 8, 0), Color(0.07, 0.08, 0.11))
		# Wall light strips.
		for k in 5:
			_box(root, Vector3(0.1, 0.12, 5.5), Vector3(x * 0.98, 2.0 + k * 2.4, -2.0), Color(0.3, 0.8, 1.0), 0.0, 2.5)
	# The giant screen: the 2D screen viewport mapped onto a quad.
	_box(root, Vector3(19.2, 11.2, 0.5), Vector3(0, 6.6, -13.9), Color(0.03, 0.035, 0.05), 0.6)
	var scr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(18.4, 10.35)
	scr.mesh = q
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture = _screen_vp.get_texture()
	sm.emission_enabled = true
	sm.emission_texture = _screen_vp.get_texture()
	sm.emission_energy_multiplier = 0.35
	scr.material_override = sm
	scr.position = Vector3(0, 6.6, -13.6)
	root.add_child(scr)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.55, 0.75, 1.0)
	glow.light_energy = 2.2
	glow.omni_range = 26.0
	glow.position = Vector3(0, 6.0, -10.0)
	root.add_child(glow)
	for x in [-9.0, 0.0, 9.0]:
		var spot := SpotLight3D.new()
		spot.light_color = Color(1.0, 0.85, 0.7)
		spot.light_energy = 3.0
		spot.spot_range = 14.0
		spot.spot_angle = 32.0
		spot.position = Vector3(x, 9.0, 2.0)
		spot.rotation_degrees = Vector3(-90, 0, 0)
		root.add_child(spot)
	# Three tiers of consoles facing the screen, with crew at some of them.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in 3:
		var z := -6.0 + row * 3.6
		var y := row * 0.7
		if row > 0:
			_box(root, Vector3(26, y, 3.4), Vector3(0, y * 0.5, z), Color(0.1, 0.11, 0.15), 0.4)
			_box(root, Vector3(26, 0.08, 0.08), Vector3(0, y + 0.02, z - 1.68), Color(1.0, 0.6, 0.2), 0.0, 2.0)
		for i in 7:
			var x := -9.0 + i * 3.0 + (1.5 if row == 1 else 0.0)
			if absf(x) > 10.5:
				continue
			var desk := Models.spawn(KIT + ("desk_computerScreen.glb" if (i + row) % 2 == 0 else "desk_computer.glb"), 1.0)
			desk.position = Vector3(x, y, z)
			desk.rotation.y = PI
			root.add_child(desk)
			var lamp := _box(root, Vector3(0.14, 0.06, 0.14), Vector3(x + 0.55, y + 0.82, z + 0.25),
				[Color(0.3, 1.0, 0.5), Color(1.0, 0.5, 0.2), Color(0.3, 0.8, 1.0)][rng.randi() % 3], 0.0, 3.0)
			_lamps.append(lamp)
			if rng.randf() < 0.55:
				var crew := Models.spawn(KIT + ("astronautA.glb" if rng.randf() < 0.5 else "astronautB.glb"), 1.25)
				crew.position = Vector3(x + rng.randf_range(-0.3, 0.3), y, z + 0.95)
				crew.rotation.y = PI + rng.randf_range(-0.4, 0.4)
				Models.tint(crew, Color.from_hsv(rng.randf(), 0.45, 0.9))
				root.add_child(crew)
	_room_cam = Camera3D.new()
	_room_cam.fov = 52
	_room_cam.position = Vector3(0, 5.0, 13.0)
	root.add_child(_room_cam)
	_room_cam.look_at(Vector3(0, 5.6, -13.6))


func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, metal := 0.0, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = 0.5 if metal > 0.0 else 0.85
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


# ============================================================== the big screen

func _build_screen() -> void:
	_screen_vp = SubViewport.new()
	_screen_vp.size = SCREEN
	_screen_vp.transparent_bg = false
	add_child(_screen_vp)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.06, 0.12)
	bg.size = Vector2(SCREEN)
	_screen_vp.add_child(bg)
	var grid := Control.new()
	grid.size = Vector2(SCREEN)
	grid.draw.connect(func():
		for x in range(0, SCREEN.x, 40):
			grid.draw_line(Vector2(x, 0), Vector2(x, SCREEN.y), Color(0.3, 0.6, 1.0, 0.06))
		for y in range(0, SCREEN.y, 40):
			grid.draw_line(Vector2(0, y), Vector2(SCREEN.x, y), Color(0.3, 0.6, 1.0, 0.06)))
	_screen_vp.add_child(grid)
	var top := _label("LAST LIGHT  ·  MISSION CONTROL  ·  ● LIVE", 26, Color(0.7, 0.9, 1.0))
	top.position = Vector2(30, 18)
	_screen_vp.add_child(top)
	# Director portrait (left).
	_boss_box = _panel(Rect2(30, 70, 420, 500), Color(1.0, 0.75, 0.35))
	_boss_cam = Camera3D.new()
	_boss_cam.fov = 38
	_viewport_into(_boss_box, _boss_cam)
	var plate := _label("DIRECTOR PIM", 24, Color(1, 0.85, 0.5))
	plate.position = Vector2(46, 520)
	_screen_vp.add_child(plate)
	_wave = Control.new()
	_wave.position = Vector2(290, 528)
	_wave.size = Vector2(150, 30)
	_wave.draw.connect(func():
		var talking := _talking()
		for i in 12:
			var h := 4.0 + (absf(sin(_t * 17.0 + i * 1.3)) * 22.0 if talking else 0.0)
			_wave.draw_rect(Rect2(i * 12, 15 - h * 0.5, 7, h), Color(1, 0.8, 0.4, 0.9)))
	_screen_vp.add_child(_wave)
	# Live clip (right).
	var clip_box := _panel(Rect2(470, 70, 780, 500), Color(0.4, 0.85, 1.0))
	_clip_cam = Camera3D.new()
	_clip_cam.fov = 45
	_clip_vp = _viewport_into(clip_box, _clip_cam)
	_planets = Control.new()
	_planets.size = Vector2(780, 500)
	_planets.visible = false
	_planets.draw.connect(_draw_planets)
	clip_box.add_child(_planets)
	_clip_title = _label("", 30, Color(0.7, 0.95, 1.0))
	_clip_title.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.12))
	_clip_title.add_theme_constant_override("outline_size", 12)
	_clip_title.position = Vector2(490, 84)
	_screen_vp.add_child(_clip_title)
	_keys = _label("", 30, Color(1, 1, 1))
	_keys.add_theme_color_override("font_outline_color", Color(0.05, 0.1, 0.2))
	_keys.add_theme_constant_override("outline_size", 12)
	_keys.position = Vector2(470, 500)
	_keys.size = Vector2(780, 50)
	_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_screen_vp.add_child(_keys)
	# Bottom ticker: the stakes, always visible.
	_ticker = _label("", 24, Color(1, 0.6, 0.35))
	_ticker.position = Vector2(30, 600)
	_screen_vp.add_child(_ticker)
	_static = ColorRect.new()
	_static.size = Vector2(SCREEN)
	_static.color = Color(0.6, 0.7, 0.8)
	_screen_vp.add_child(_static)
	var incoming := _label("INCOMING TRANSMISSION", 54, Color(0.05, 0.1, 0.2))
	incoming.size = Vector2(SCREEN)
	incoming.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	incoming.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_static.add_child(incoming)


func _panel(r: Rect2, edge: Color) -> Control:
	var frame := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0)
	sb.border_color = edge
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(10)
	frame.add_theme_stylebox_override("panel", sb)
	frame.position = r.position - Vector2(4, 4)
	frame.size = r.size + Vector2(8, 8)
	_screen_vp.add_child(frame)
	var inner := Control.new()
	inner.position = r.position
	inner.size = r.size
	inner.clip_contents = true
	_screen_vp.add_child(inner)
	return inner


## A 3D view of the clip world shown inside `holder`.
func _viewport_into(holder: Control, cam: Camera3D) -> SubViewport:
	var c := SubViewportContainer.new()
	c.stretch = true
	c.size = holder.size
	holder.add_child(c)
	var vp := SubViewport.new()
	vp.world_3d = _world_vp.find_world_3d()
	vp.msaa_3d = Viewport.MSAA_2X
	c.add_child(vp)
	vp.add_child(cam)
	return vp


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	if ResourceLoader.exists(FONT):
		l.add_theme_font_override("font", load(FONT))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _draw_planets() -> void:
	var c := _planets
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.01, 0.02, 0.05))
	for i in 60:
		var p := Vector2(fmod(i * 137.0, c.size.x), fmod(i * 59.0 + i * i, c.size.y))
		c.draw_circle(p, 1.2, Color(1, 1, 1, 0.5 + 0.5 * sin(_t * 2.0 + i)))
	var ids := ["earth", "cinder", "umbra", "glacis", "mire"]
	var tags := { "earth": "home - the sea rises", "cinder": "lava geysers", "umbra": "factory moon",
		"glacis": "cracking ice", "mire": "spore swamps" }
	var pts := []
	for i in ids.size():
		pts.append(Vector2(90 + i * 150, 250 + sin(i * 1.9) * 90))
	for i in pts.size() - 1:
		c.draw_dashed_line(pts[i], pts[i + 1], Color(0.5, 0.8, 1.0, 0.5), 2.0, 8.0)
	var font: Font = load(FONT) if ResourceLoader.exists(FONT) else ThemeDB.fallback_font
	for i in ids.size():
		var d := Planets.info(ids[i])
		var hot: bool = _clip == "map" and int(_clip_t * 0.8) % ids.size() == i or _clip == "worlds" and int(_clip_t * 0.5) % ids.size() == i
		var r := 34.0 + (8.0 + 3.0 * sin(_t * 6.0) if hot else 0.0)
		c.draw_circle(pts[i], r + 6, Color(d.sky_horizon, 0.35))
		c.draw_circle(pts[i], r, d.sky_top.lerp(d.sky_horizon, 0.4))
		c.draw_string(font, pts[i] + Vector2(-60, r + 30), d.display_name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 120, 18, Color.WHITE)
		if hot:
			c.draw_string(font, pts[i] + Vector2(-110, r + 54), tags[ids[i]], HORIZONTAL_ALIGNMENT_CENTER, 220, 15, Color(1, 0.85, 0.5))
			if _clip == "map" and ids[i] != "earth":
				c.draw_string(font, pts[i] + Vector2(-90, -r - 16), "unlock: " + PlanetWorld.cost_text(d.unlock_cost).trim_prefix("Build: "),
					HORIZONTAL_ALIGNMENT_CENTER, 180, 13, Color(0.7, 0.95, 1.0))


# ============================================================== clip world

func _build_clip_world() -> void:
	# The island lives in its own hidden viewport's world; the screen's cameras look into it.
	_world_vp = SubViewport.new()
	_world_vp.own_world_3d = true
	_world_vp.size = Vector2i(4, 4)
	_world_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_world_vp)
	_world = PlanetWorld.new()
	_world_vp.add_child(_world)
	# Show the ship repaired (the real campaign state is restored right after).
	var parts: Dictionary = Game.ship_parts.duplicate()
	Game.ship_parts = { "engine": true, "hull": true, "antenna": true }
	_world.setup(Planets.get_def("earth"))
	Game.ship_parts = parts
	_ship_rest = _world.ship.position if _world.ship else Vector3.ZERO
	_avatar = Avatar.new()
	_world.add_child(_avatar)
	_avatar.setup(1, "", 0, false)
	_avatar.position = _world.cell_center(_world.pad_cell)
	# The sun, parked far off in the sky for the sun / shield clips.
	_sun = SunRig.new()
	_sun.position = Vector3(0, 60, -120)
	_world.add_child(_sun)
	# The director's little studio, far below the island.
	var boss := Avatar.new()
	_world.add_child(boss)
	boss.setup(2, "", 1, false)
	boss.set_look("", "antenna")
	boss._ring.visible = false
	boss.position = Vector3(0, STUDIO, 0)
	_boss = boss
	var wall := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(6, 6, 0.2)
	wall.mesh = b
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.1, 0.18, 0.32)
	wall.material_override = wm
	wall.position = Vector3(0, STUDIO + 2.0, -1.2)
	_world.add_child(wall)
	var key := OmniLight3D.new()
	key.position = Vector3(0.8, STUDIO + 1.8, 1.6)
	key.light_energy = 0.8
	key.light_color = Color(1, 0.9, 0.8)
	_world.add_child(key)
	# A 2-level cliff for the jump clip, and a tree for the harvest clip.
	for a in _world.tiles.keys():
		for nb in Hex.neighbors(a):
			if _cliff.is_empty() and _world.walk_level(a) >= 0 and _world.walk_level(nb) - _world.walk_level(a) == 2:
				_cliff = [a, nb]
	for n in _world.nodes:
		if _tree.is_empty() and n.resource == "wood" and not n.locked:
			_tree = n


func _set_clip(id: String) -> void:
	if id == _clip and _line > 0:
		return
	_clip = id
	_clip_t = 0.0
	_clip_title.text = CLIP_TITLES.get(id, "")
	_planets.visible = id == "map" or id == "worlds"
	_avatar.set_pack([])
	_world.set_liquid_level(_world.def.liquid_start_level)
	if id == "shield":
		_sun.set_segments(0, false)
	if id == "launch" and _world.ship:
		_world.ship.position = _ship_rest
	if _marker and is_instance_valid(_marker):
		_marker.queue_free()
	_avatar.position = _world.cell_center(_world.pad_cell)


func _tick_clip(delta: float) -> void:
	_clip_t += delta
	var t := _clip_t
	var pad := _world.cell_center(_world.pad_cell)
	var cam_at := pad
	var cam_off := Vector3(0, 9, 9)
	match _clip:
		"intro", "outro":
			cam_off = Vector3(0, 13, 17).rotated(Vector3.UP, t * 0.15)
		"sun":
			_aim(Vector3(0, 30, 20), _sun.position)
			return
		"shield":
			_sun.set_segments(int(t * 2.0) % 14)
			_aim(Vector3(0, 40, -60), _sun.position)
			return
		"flood":
			_world.set_liquid_level(_world.def.liquid_start_level + fmod(t * 0.35, 3.0))
			cam_off = Vector3(6, 10, 14)
		"walk":
			var a := t * 0.6
			_avatar.position = _ground(pad + Vector3(cos(a), 0, sin(a)) * 3.0)
			cam_at = _avatar.position
			cam_off = Vector3(0, 6, 6)
		"jump":
			if not _cliff.is_empty():
				var lo := _world.cell_center(_cliff[0])
				var hi := _world.cell_center(_cliff[1])
				var k := fmod(t, 2.4)
				var f := clampf((k - 0.6) / 0.6, 0.0, 1.0)
				_avatar.position = lo.lerp(hi, f)
				_avatar.position.y = lerpf(lo.y, hi.y, f) + 4.4 * f * (1.0 - f)
				if k > 1.9:
					_avatar.position = lo
				cam_at = lo.lerp(hi, 0.5)
				var side := (hi - lo).cross(Vector3.UP).normalized()
				cam_off = side * 3.6 + Vector3(0, 4.6, 0)
		"orbit":
			cam_at = _avatar.position
			cam_off = Vector3(0, 6, 6).rotated(Vector3.UP, t * 0.9)
		"harvest":
			if not _tree.is_empty():
				var tp: Vector3 = _tree.pos
				var from := tp + (pad - tp).normalized() * 2.5
				_avatar.position = _ground(from.lerp(tp + (pad - tp).normalized() * 0.7, clampf(t / 1.5, 0, 1)))
				if t > 1.5 and int(t * 2.5) != int((t - delta) * 2.5):
					_avatar.face_towards(tp)
					_avatar.swing("wood")
					_world.node_hit_fx(_tree.id)
					Fx.puff(_world, tp + Vector3(0, 0.5, 0), Color(0.5, 0.35, 0.2))
				cam_at = tp
				cam_off = Vector3(3, 4.5, 5)
		"bank":
			var stock := _world.stockpile_pos
			var from := stock + (stock - pad).normalized() * 4.0 + Vector3(2, 0, 0)
			var k := fmod(t, 4.5)
			if k < delta:
				_avatar.set_pack(["wood", "stone", "wood", "scrap", "stone"])
			_avatar.position = _ground(from.lerp(stock, clampf(k / 2.5, 0, 1)))
			if k > 2.5 and k - delta <= 2.5:
				_avatar.set_pack([])
				Fx.burst(_world, stock + Vector3(0, 0.6, 0), Color(1, 0.9, 0.5), 18, 1.0)
				Fx.float_text(_world, stock + Vector3(0, 1.4, 0), "+5 banked", Color(1, 0.95, 0.6))
			cam_at = stock
			cam_off = Vector3(0, 6, 7)
		"oxygen":
			var a := t * 0.5
			_avatar.position = _ground(pad + Vector3(cos(a), 0, sin(a)) * 2.5)
			if int(t / 1.6) != int((t - delta) / 1.6):
				Fx.burst(_world, _avatar.position + Vector3(0, 0.8, 0), Color(0.4, 0.8, 1.0), 16, 0.8)
				Fx.float_text(_world, _avatar.position + Vector3(0, 1.8, 0), "+O2", Color(0.5, 0.85, 1.0))
			cam_at = _avatar.position
			cam_off = Vector3(0, 5, 6)
		"expand":
			if not _world.expansion_cells.is_empty():
				var c: Vector2i = _world.expansion_cells[0]
				var cp := _world.cell_center(c)
				_avatar.position = _ground(cp)
				if t > 2.0 and not _built_ghost:
					_built_ghost = true
					_world.build_tile(c)
					Fx.burst(_world, cp + Vector3(0, 0.5, 0), Color(0.6, 1.0, 0.7), 24, 1.5)
				cam_at = cp
				cam_off = Vector3(2, 6, 7)
		"station":
			if not _world.stations.is_empty():
				var st: Node3D = _world.stations.values()[0]
				cam_at = st.position
				_avatar.position = _ground(st.position + (pad - st.position).normalized() * 1.1)
				_avatar.face_towards(st.position)
				cam_off = Vector3(2.5, 3.5, 4.5)
		"launch":
			_avatar.position = _ground(pad + Vector3(0.6, 0, 0.8))
			var k := fmod(t, 6.0)
			if k > 1.5 and k - delta <= 1.5:
				_world.play_takeoff()
			if k < delta and t > 1.0 and _world.ship:
				_world.ship.position = _ship_rest
				_world.play_landing(1.2)
			cam_off = Vector3(0, 7, 12)
			cam_at = pad + Vector3(0, 2.0 + clampf(k - 1.5, 0, 3) * 2.0, 0)
		"ping":
			if _marker == null or not is_instance_valid(_marker):
				_marker = Fx.ping_marker(_world, pad + Vector3(3, 0, 1), Color(0.4, 1.0, 0.6), "Come here!")
			_avatar.position = _ground(pad.lerp(pad + Vector3(3, 0, 1), fmod(t, 4.0) / 4.0))
			cam_off = Vector3(1, 7, 8)
			cam_at = pad + Vector3(1.5, 0, 0.5)
	_aim(cam_at + cam_off, cam_at + Vector3(0, 0.5, 0), delta)


func _aim(pos: Vector3, at: Vector3, delta := 1.0) -> void:
	var k := 1.0 - exp(-4.0 * delta)
	_clip_cam.position = _clip_cam.position.lerp(pos, k) if _clip_cam.position.distance_to(pos) < 40.0 else pos
	_clip_cam.look_at(at)


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, _world.surface_y(p), p.z)


# ============================================================== subtitles + voice

func _build_subtitles() -> void:
	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.04, 0.08, 0.82)
	sb.border_color = Color(1, 0.8, 0.4, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	box.add_theme_stylebox_override("panel", sb)
	box.anchor_left = 0.12
	box.anchor_right = 0.88
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_top = -150
	box.offset_bottom = -30
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_sub_box = box
	box.visible = false
	var v := VBoxContainer.new()
	box.add_child(v)
	var who := Label.new()
	who.text = "DIRECTOR PIM"
	who.add_theme_font_size_override("font_size", 15)
	who.add_theme_color_override("font_color", Color(1, 0.8, 0.45))
	v.add_child(who)
	_sub = Label.new()
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.add_theme_font_size_override("font_size", 24)
	_sub.custom_minimum_size.y = 64
	v.add_child(_sub)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0, 0.8))
	_hint.anchor_left = 0.0
	_hint.anchor_right = 1.0
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_top = -26
	_hint.offset_right = -90
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_hint)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)


func _build_voice() -> void:
	for i in 3:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		p.volume_db = -6.0
		add_child(p)
		_voices.append(p)
	# One short "syllable" per vowel colour: a buzzy tone with a quick pitch dip.
	for v in 5:
		_blips.append(make_blip(300.0 + v * 35.0, [0.5, 0.25, 0.6, 0.15, 0.4][v]))


## A ~70 ms babble syllable. `bright` mixes in upper harmonics.
static func make_blip(freq: float, bright: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.075)
	var data := PackedByteArray()
	data.resize(n * 2)
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		var env := minf(t / 0.008, 1.0) * pow(1.0 - float(i) / n, 1.6)
		ph += TAU * freq * (1.0 + 0.25 * (1.0 - float(i) / n)) / rate
		var s := sin(ph) + bright * sin(ph * 2.0) * 0.6 + bright * sin(ph * 3.0) * 0.35
		data.encode_s16(i * 2, int(clampf(s * env * 0.45, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func _babble(ch: String) -> void:
	var c := ch.to_lower().unicode_at(0)
	if c < 97 or c > 122:
		return
	_blip_n += 1
	if _blip_n % 2 == 0:
		return     # every other letter, like the villagers
	var vowel := "aeiou".find(ch.to_lower())
	var p := _voices[_blip_n / 2 % _voices.size()]
	p.stream = _blips[vowel if vowel >= 0 else c % 5]
	p.pitch_scale = 1.0 + (c % 7) * 0.05 + randf_range(-0.04, 0.04) + (0.15 if _sub.text.ends_with("!") else 0.0)
	p.play()


func _talking() -> bool:
	return _line >= 0 and _line < LINES.size() and _shown < String(LINES[_line][0]).length()


# ============================================================== flow

func _process(delta: float) -> void:
	_t += delta
	_intro_t += delta
	# Opening: slow dolly from the back of the room while the transmission connects.
	var k := clampf(_intro_t / 6.0, 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)
	var base := Vector3(0, 5.0, 13.0).lerp(Vector3(0, 4.4, 5.6), k)
	_room_cam.position = base + Vector3(sin(_t * 0.25) * 0.5, sin(_t * 0.4) * 0.12, 0)
	_room_cam.look_at(Vector3(sin(_t * 0.2) * 0.4, 6.1, -13.6))
	for i in _lamps.size():
		_lamps[i].visible = sin(_t * (1.3 + i * 0.37) + i) > -0.6
	_static.visible = _intro_t < 2.6 or fmod(_intro_t, 0.14) < 0.07 and _intro_t < 3.0
	_static.color = Color(0.5, 0.6, 0.75).lightened(randf() * 0.3)
	if _intro_t > 3.0 and _line < 0:
		_next()
	# Director: bobs and tilts while talking.
	var talking := _talking()
	_boss.rotation.y = PI + sin(_t * 0.7) * 0.25
	_boss.scale = Vector3.ONE * (1.0 + (absf(sin(_t * 14.0)) * 0.04 if talking else 0.0))
	_boss.position.y = STUDIO + (absf(sin(_t * 7.0)) * 0.06 if talking else 0.0)
	_boss_cam.position = Vector3(0.0, STUDIO + 1.05, 2.6)
	_boss_cam.look_at(Vector3(0, STUDIO + 0.8, 0))
	_wave.queue_redraw()
	_planets.queue_redraw()
	var sea := 0.02 * _t
	_ticker.text = "EARTH SEA  +%.2f m  ▲      SUN  %d K  ▲      SHIELD  %d / 12" % [sea, 5772 + int(_t * 3.0), _sun._count]
	_tick_clip(delta)
	# Typewriter.
	if talking:
		var line: String = LINES[_line][0]
		var before := int(_shown)
		var speed := CPS * (0.35 if before > 0 and ".,!?".contains(line[before - 1]) else 1.0)   # breathe at punctuation
		_shown = minf(_shown + delta * speed, line.length())
		for i in range(before, int(_shown)):
			_babble(line[i])
		_sub.text = line.substr(0, int(_shown))
	_hint.text = ("%d / %d      Click / Space: next      Esc: skip briefing" % [maxi(_line + 1, 1), LINES.size()]) if not _done else ""


func _next() -> void:
	if _done:
		return
	if _talking():
		_shown = String(LINES[_line][0]).length()
		_sub.text = LINES[_line][0]
		return
	_line += 1
	if _line >= LINES.size():
		finish()
		return
	_shown = 0.0
	_sub_box.visible = true
	_set_clip(LINES[_line][1])
	_keys.text = LINES[_line][2]
	Audio.play("click", -10.0)


func finish() -> void:
	if _done:
		return
	_done = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.6)
	tw.tween_callback(func():
		finished.emit()
		queue_free())


func _input(event: InputEvent) -> void:
	if _done:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			finish()
		elif event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_E]:
			_next()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_next()
		get_viewport().set_input_as_handled()
