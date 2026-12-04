extends SceneTree
## Renders the Last Light branding from vector shapes (all original):
##   assets/branding/icon_<size>.png       full-bleed rounded square (Windows / Godot)
##   assets/branding/mac_<size>.png        macOS grid: 824/1024 rounded square + margin
##   assets/branding/icon.png              1024 master (full bleed)
##   assets/branding/splash.png            boot splash (emblem + title)
## Then run tools/pack_icons.py to build icon.ico and icon.icns.
##   godot --path . -s res://tools/make_icon.gd        (needs a GPU window, not --headless)

const OUT := "res://assets/branding/"
const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"


class Art extends Control:
	var k := 1.0                 ## pixels per art unit (art is drawn in a 1024 box)
	var inset := 0.0             ## margin in art units (macOS grid uses 100)
	var simple := false          ## small sizes: fewer, chunkier details
	var splash := false
	var font: Font

	func P(x: float, y: float) -> Vector2:
		var s := 1024.0 - inset * 2.0
		return Vector2(inset + x * s, inset + y * s)

	func U(v: float) -> float:
		return v * (1024.0 - inset * 2.0)

	func _draw() -> void:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k))
		if splash:
			_draw_splash()
			return
		_scene()

	func _scene() -> void:
		# Sky: deep navy to violet, warming toward the horizon.
		var stops := [[0.0, Color(0.05, 0.05, 0.16)], [0.5, Color(0.16, 0.08, 0.3)], [0.78, Color(0.55, 0.16, 0.2)], [1.0, Color(0.55, 0.16, 0.2)]]
		var rows := 48
		for i in rows:
			var y0 := float(i) / rows
			var y1 := float(i + 1) / rows
			draw_polygon(PackedVector2Array([P(0, y0), P(1, y0), P(1, y1), P(0, y1)]),
				PackedColorArray([_grad(stops, y0), _grad(stops, y0), _grad(stops, y1), _grad(stops, y1)]))
		if not simple:
			var rng := RandomNumberGenerator.new()
			rng.seed = 11
			for i in 34:
				var p := Vector2(rng.randf(), rng.randf() * 0.55)
				if p.distance_to(Vector2(0.5, 0.4)) < 0.34:
					continue
				draw_circle(P(p.x, p.y), U(rng.randf_range(0.003, 0.007)), Color(1, 0.95, 0.85, rng.randf_range(0.4, 0.9)))
		# The swollen sun with its glow.
		var c := P(0.5, 0.4)
		var r := U(0.165)
		for i in range(10, 0, -1):
			draw_circle(c, r * (1.0 + i * 0.075), Color(1.0, 0.42, 0.12, 0.07))
		draw_circle(c, r, Color(1.0, 0.42, 0.12))
		draw_circle(c, r * 0.8, Color(1.0, 0.58, 0.2))
		draw_circle(c, r * 0.55, Color(1.0, 0.76, 0.42))
		# Shield panels wrapping most of the way round; a gap is still open.
		var built := 8
		var r0 := U(0.235)
		var r1 := U(0.285 if not simple else 0.3)
		for i in 12:
			var a0 := deg_to_rad(-90.0 + 30.0 * i + 3.5) + deg_to_rad(105.0)
			var a1 := a0 + deg_to_rad(23.0)
			if i < built:
				_sector(c, r0 - U(0.02), r1 + U(0.02), a0 - 0.04, a1 + 0.04, Color(0.45, 0.95, 1.0, 0.22))
				_sector(c, r0, r1, a0, a1, Color(0.42, 0.9, 1.0))
				_sector(c, r1 - U(0.014), r1, a0, a1, Color(0.85, 1.0, 1.0))
			elif not simple:
				_sector(c, r0, r1, a0, a1, Color(0.6, 0.7, 1.0, 0.16))
		# Planet: a huge curved horizon of chunky land...
		var pc := P(0.5, 2.02)
		var pr := U(1.26)
		draw_circle(pc, pr + U(0.018), Color(1.0, 0.75, 0.5, 0.35))       # atmosphere rim
		draw_circle(pc, pr, Color(0.5, 0.8, 0.3))
		draw_circle(pc, pr - U(0.03), Color(0.36, 0.62, 0.25))
		# ...with three hex tiles standing proud on the crown.
		if not simple:
			for hx in [-0.11, 0.0, 0.11]:
				var top := P(0.5 + hx, 0.765 - (0.012 if hx == 0.0 else 0.0))
				_hex(top, U(0.055), Color(0.62, 0.88, 0.35), Color(0.75, 0.42, 0.22))
		# ...and the rising tide, swallowing all but the crown.
		var wave := PackedVector2Array()
		var n := 64
		for i in n + 1:
			var t := float(i) / n
			var ang := lerpf(deg_to_rad(-140.0), deg_to_rad(-40.0), t)
			var rr := pr - U(0.055) + U(0.008) * sin(t * TAU * 5.0)
			wave.append(pc + Vector2(cos(ang), sin(ang)) * rr)
		var liquid := wave.duplicate()
		liquid.append(P(1.1, 1.1))
		liquid.append(P(-0.1, 1.1))
		var cols := PackedColorArray()
		for p in liquid:
			var f := clampf((p.y / k - P(0, 0.8).y) / U(0.25), 0.0, 1.0) if k > 0 else 0.0
			cols.append(Color(0.18, 0.55, 0.95).lerp(Color(0.06, 0.2, 0.55), f))
		draw_polygon(liquid, cols)
		draw_polyline(wave, Color(0.7, 0.95, 1.0, 0.35), U(0.04 if simple else 0.03), true)
		draw_polyline(wave, Color(0.9, 1.0, 1.0), U(0.016 if simple else 0.011), true)
		# Sun glints on the water.
		if not simple:
			for i in 4:
				var y := 0.85 + i * 0.035
				var w := 0.13 - i * 0.025
				draw_line(P(0.5 - w, y), P(0.5 + w, y), Color(1.0, 0.7, 0.35, 0.55 - i * 0.1), U(0.012), true)

	func _grad(stops: Array, y: float) -> Color:
		for i in stops.size() - 1:
			if y <= stops[i + 1][0]:
				var f: float = (y - stops[i][0]) / maxf(stops[i + 1][0] - stops[i][0], 0.0001)
				return (stops[i][1] as Color).lerp(stops[i + 1][1], f)
		return stops[-1][1]

	func _sector(c: Vector2, r0: float, r1: float, a0: float, a1: float, col: Color) -> void:
		var pts := PackedVector2Array()
		var steps := 10
		for i in steps + 1:
			var a := lerpf(a0, a1, float(i) / steps)
			pts.append(c + Vector2(cos(a), sin(a)) * r1)
		for i in range(steps, -1, -1):
			var a := lerpf(a0, a1, float(i) / steps)
			pts.append(c + Vector2(cos(a), sin(a)) * r0)
		draw_colored_polygon(pts, col)

	func _hex(top_centre: Vector2, r: float, top: Color, side: Color) -> void:
		# A squat hex column seen from slightly above: side band + top face.
		var h := r * 0.55
		var face := PackedVector2Array()
		var side_pts := PackedVector2Array()
		for i in 6:
			var a := deg_to_rad(60.0 * i)
			face.append(top_centre + Vector2(cos(a) * r, sin(a) * r * 0.5))
		side_pts.append(face[0])
		side_pts.append(face[1])
		side_pts.append(face[2])
		side_pts.append(face[3])
		side_pts.append(face[3] + Vector2(0, h))
		side_pts.append(face[2] + Vector2(0, h))
		side_pts.append(face[1] + Vector2(0, h))
		side_pts.append(face[0] + Vector2(0, h))
		draw_colored_polygon(side_pts, side)
		draw_colored_polygon(face, top)

	func _draw_splash() -> void:
		# 1024 x 512: emblem on the left, title on the right. Transparent background.
		pass


var _vp: SubViewport


func _initialize() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for s in [16, 24, 32, 48, 64, 128, 256, 512, 1024]:
		await _save(await _render(s, 0.0, s <= 48), 0.0, OUT + "icon_%d.png" % s)
		await _save(await _render(s, 100.0, s <= 32), 100.0, OUT + "mac_%d.png" % s)
	var master := Image.load_from_file(ProjectSettings.globalize_path(OUT + "icon_1024.png"))
	master.save_png(OUT + "icon.png")
	await _make_splash()
	print("branding done")
	quit()


## Render at 2x with MSAA, downscale, then cut the rounded-square mask.
func _render(size: int, inset: float, simple: bool) -> Image:
	var ss := 4 if size <= 64 else 2
	var px := size * ss
	_vp = SubViewport.new()
	_vp.size = Vector2i(px, px)
	_vp.transparent_bg = true
	_vp.msaa_2d = Viewport.MSAA_8X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	var art := Art.new()
	art.k = float(px) / 1024.0
	art.inset = inset
	art.simple = simple
	art.size = Vector2(px, px)
	_vp.add_child(art)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_vp.queue_free()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return img


func _save(img: Image, inset: float, path: String) -> void:
	var size := img.get_width()
	var s := float(size)
	var m := inset / 1024.0 * s
	var box := Rect2(m, m, s - 2.0 * m, s - 2.0 * m)
	var rad := box.size.x * 0.225
	for y in size:
		for x in size:
			var a := _mask(Vector2(x + 0.5, y + 0.5), box, rad)
			if a < 1.0:
				var c := img.get_pixel(x, y)
				c.a *= a
				img.set_pixel(x, y, c)
	img.save_png(path)


## Coverage of a pixel by a rounded rectangle (1-pixel soft edge).
func _mask(p: Vector2, box: Rect2, rad: float) -> float:
	var q := Vector2(absf(p.x - box.get_center().x), absf(p.y - box.get_center().y)) - (box.size * 0.5 - Vector2(rad, rad))
	var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - rad
	return clampf(0.5 - d, 0.0, 1.0)


func _make_splash() -> void:
	# Boot splash: icon art above the title, on the same navy as the boot colour.
	var w := 1280
	var h := 720
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var icon := Image.load_from_file(ProjectSettings.globalize_path(OUT + "icon_512.png"))
	icon.resize(360, 360, Image.INTERPOLATE_LANCZOS)
	img.blend_rect(icon, Rect2i(0, 0, 360, 360), Vector2i((w - 360) / 2, 110))
	# Title text: render through a viewport so the Kenney font is used.
	var vp := SubViewport.new()
	vp.size = Vector2i(w, 140)
	vp.transparent_bg = true
	vp.msaa_2d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var l := Label.new()
	l.text = "LAST LIGHT"
	l.size = Vector2(w, 140)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", load(FONT))
	l.add_theme_font_size_override("font_size", 84)
	l.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
	vp.add_child(l)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var t := vp.get_texture().get_image()
	t.convert(Image.FORMAT_RGBA8)
	img.blend_rect(t, Rect2i(0, 0, w, 140), Vector2i(0, 500))
	vp.queue_free()
	img.save_png(OUT + "splash.png")
