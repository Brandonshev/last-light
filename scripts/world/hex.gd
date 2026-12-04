class_name Hex
## Flat-top hex grid helpers (axial coordinates q, r stored in Vector2i).

const SIZE := 1.45           ## centre to corner (big tiles; models keep their own scale)
const LEVEL_H := 0.55        ## world height of one terrain level
const GAP := 0.965           ## column radius factor (tiny gap between columns reads as "chunky")
const BOTTOM := -4.0
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]

static var _mesh_cache := {}


static func to_world(c: Vector2i, level := 0) -> Vector3:
	return Vector3(SIZE * 1.5 * c.x, level * LEVEL_H, SIZE * sqrt(3.0) * (c.y + c.x * 0.5))


static func from_world(p: Vector3) -> Vector2i:
	var qf := (2.0 / 3.0 * p.x) / SIZE
	var rf := (-1.0 / 3.0 * p.x + sqrt(3.0) / 3.0 * p.z) / SIZE
	var sf := -qf - rf
	var q := roundi(qf)
	var r := roundi(rf)
	var s := roundi(sf)
	var dq := absf(q - qf)
	var dr := absf(r - rf)
	var ds := absf(s - sf)
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	return Vector2i(q, r)


static func distance(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return (absi(d.x) + absi(d.y) + absi(d.x + d.y)) / 2


static func neighbors(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in DIRS:
		out.append(c + d)
	return out


static func cells_in_radius(radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for q in range(-radius, radius + 1):
		for r in range(maxi(-radius, -q - radius), mini(radius, -q + radius) + 1):
			out.append(Vector2i(q, r))
	return out


## A bevelled hex column, top at `level`, with baked vertex colours (top / bevel / side).
static func column_mesh(level: int, top: Color, side: Color) -> ArrayMesh:
	var key := "%d|%s|%s" % [level, top.to_html(), side.to_html()]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var h := level * LEVEL_H
	var r_out := SIZE * GAP
	var r_in := r_out * 0.86
	var bevel := 0.12
	var top_c: Array[Vector3] = []
	var rim_c: Array[Vector3] = []
	var bot_c: Array[Vector3] = []
	for i in 6:
		var a := deg_to_rad(60.0 * i)
		var dir := Vector3(cos(a), 0, sin(a))
		top_c.append(dir * r_in + Vector3(0, h, 0))
		rim_c.append(dir * r_out + Vector3(0, h - bevel, 0))
		bot_c.append(dir * r_out + Vector3(0, BOTTOM, 0))
	var centre := Vector3(0, h, 0)
	var bevel_col := top.lerp(side, 0.35).darkened(0.08)
	for i in 6:
		var j := (i + 1) % 6
		# top fan (winding chosen so normals face up)
		st.set_color(top)
		st.add_vertex(centre)
		st.add_vertex(top_c[i])
		st.add_vertex(top_c[j])
		# bevel ring
		st.set_color(bevel_col)
		st.add_vertex(top_c[i]); st.add_vertex(rim_c[j]); st.add_vertex(top_c[j])
		st.add_vertex(top_c[i]); st.add_vertex(rim_c[i]); st.add_vertex(rim_c[j])
		# side wall, darker towards the bottom
		var dark := side.darkened(0.45)
		st.set_color(side); st.add_vertex(rim_c[i])
		st.set_color(dark); st.add_vertex(bot_c[j])
		st.set_color(side); st.add_vertex(rim_c[j])
		st.set_color(side); st.add_vertex(rim_c[i])
		st.set_color(dark); st.add_vertex(bot_c[i])
		st.set_color(dark); st.add_vertex(bot_c[j])
	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache[key] = mesh
	return mesh


## Flat hex outline used for locked "ghost" tiles.
static func ghost_mesh(level: int) -> ArrayMesh:
	var key := "ghost|%d" % level
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := level * LEVEL_H
	var r_out := SIZE * 0.92
	var r_in := r_out - 0.12
	for i in 6:
		var a0 := deg_to_rad(60.0 * i)
		var a1 := deg_to_rad(60.0 * (i + 1))
		var o0 := Vector3(cos(a0), 0, sin(a0))
		var o1 := Vector3(cos(a1), 0, sin(a1))
		var p := [o0 * r_out, o1 * r_out, o1 * r_in, o0 * r_in]
		for k in [0, 2, 1, 0, 3, 2]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p[k] + Vector3(0, h + 0.03, 0))
	var mesh := st.commit()
	_mesh_cache[key] = mesh
	return mesh
