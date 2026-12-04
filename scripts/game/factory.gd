class_name Factory
extends Node3D
## Umbra's factory in the world: build mode, visuals and networking around a
## FactorySim. The HOST simulates and validates; clients send requests and mirror.

const SURVIVAL := "res://assets/kenney/survival-kit/Models/GLB format/"
const SPACE := "res://assets/kenney/space-kit/Models/GLTF format/"
const TICK := 0.1
const STATE_RATE := 0.2
const FEED_RANGE := 1.35 * Hex.SIZE
const FEED_INTERVAL := 0.15
const SAVE_RATE := 8.0
const MAX_ITEMS := 900
const NO_CELL := Vector2i(9999, 9999)

const BAR_GROUPS := [
	["Logistics", ["belt"]], ["Extract", ["drill"]], ["Refine", ["smelter", "kiln"]],
	["Parts", ["press", "grinder"]], ["Advanced", ["refinery", "synth"]],
	["Power", ["generator", "solar"]], ["Tools", ["remove", "overclock"]],
]
const DECK := 0.55            ## conveyor deck height above its tile
const PLINTH := 0.32          ## machine plinth height
const LAMP := {
	FactorySim.St.WORKING: Color(0.45, 1.0, 0.6),
	FactorySim.St.IDLE: Color(0.6, 0.65, 0.8),
	FactorySim.St.FLOODED: Color(0.4, 0.7, 1.0),
	FactorySim.St.NO_POWER: Color(1.0, 0.3, 0.25),
	FactorySim.St.BLOCKED: Color(1.0, 0.7, 0.2),
	FactorySim.St.STARVED: Color(1.0, 0.7, 0.2),
	FactorySim.St.NO_ORE: Color(1.0, 0.3, 0.25),
	FactorySim.St.JAMMED: Color(1.0, 0.3, 0.25),
}
const STATUS := {
	FactorySim.St.FLOODED: ["FLOODED", Color(0.8, 0.85, 0.95)],
	FactorySim.St.NO_POWER: ["LOW POWER", Color(1.0, 0.45, 0.35)],
	FactorySim.St.BLOCKED: ["OUTPUT FULL", Color(1.0, 0.75, 0.3)],
	FactorySim.St.STARVED: ["NEEDS INPUT", Color(0.75, 0.75, 0.85)],
	FactorySim.St.NO_ORE: ["NO ORE", Color(1.0, 0.5, 0.4)],
	FactorySim.St.JAMMED: ["WRONG ITEM ON BELT", Color(1.0, 0.4, 0.35)],
}

var session: Node
var world: PlanetWorld
var sim: FactorySim
var hub_cell := Vector2i.ZERO

var _acc := 0.0
var _state_acc := 0.0
var _save_acc := 0.0
var _feed_cd := {}
var _deposits := {}          ## cell -> resource
var _vis := {}               ## building id -> {root, label, spin, glow}
var _items: MultiMeshInstance3D
var _flood_cache := {}       ## clients: building id -> flooded (from status)
var _time := 0.0
var _mats := {}               ## shared materials, keyed by colour + glow

# ---- build mode (local player) ----
var tool := ""               ## "" | building id | "remove" | "overclock"
var dir := 0
var _hover := NO_CELL
var _ghost: MeshInstance3D
var _ghost_mat: StandardMaterial3D
var _ghost_arrow: MeshInstance3D
var _ghost_fill: MeshInstance3D
var _dragging := false
var _last_cell := NO_CELL

# ---- HUD ----
var _power_panel: PanelContainer
var _power_label: Label
var _bar: PanelContainer
var _bar_buttons := {}
var _info: RichTextLabel
var _icon_root: Node
var _tooltip: Label
var _hint: Label


func setup(s: Node, w: PlanetWorld) -> void:
	session = s
	world = w
	for n in world.nodes:
		_deposits[n.cell] = n.resource
	sim = FactorySim.new()
	sim.is_flooded = func(c): return world.is_flooded(c)
	sim.deposit_at = func(c): return _deposits.get(c, "")
	sim.on_hub = _host_on_hub
	hub_cell = world.cell_at(world.stockpile_pos)
	sim.make("hub", hub_cell)
	if Net.is_host:
		sim.load_save(Game.factory)
	_make_item_renderer()
	_make_ghost()
	for c in sim.buildings:
		_add_visual(sim.buildings[c])
	_build_ui()
	set_process_unhandled_input(true)


# ============================================================== host

func host_tick(delta: float, running: bool) -> void:
	if running:
		_acc += delta
		while _acc >= TICK:
			_acc -= TICK
			sim.tick(TICK)
		_host_feed(delta)
	_state_acc += delta
	if _state_acc >= STATE_RATE:
		_state_acc = 0.0
		var st := sim.pack_state()
		st["bank"] = Game.bank
		Net.broadcast("f_state", st)
		_refresh_power()
	_save_acc += delta
	if _save_acc >= SAVE_RATE:
		_save_acc = 0.0
		Game.factory = sim.to_save()


func _host_on_hub(item: String) -> void:
	Game.bank[item] = int(Game.bank.get(item, 0)) + 1
	session.expedition.record_collected(item)
	if item == "sunseed":
		Net.broadcast("f_seed", [])
		_on_seed()


func _host_feed(delta: float) -> void:
	for id in session.avatars:
		var pack: Array = Game.packs.get(id, [])
		if pack.is_empty() or session.expedition.is_dead(id):
			continue
		_feed_cd[id] = _feed_cd.get(id, 0.0) - delta
		if _feed_cd[id] > 0.0:
			continue
		var p: Vector3 = session.targets.get(id, Vector3.ZERO)
		for c in sim.buildings:
			var b: Dictionary = sim.buildings[c]
			if b.type == "belt" or b.type == "hub" or session.flat_dist(p, world.cell_center(c)) > FEED_RANGE:
				continue
			for i in range(pack.size() - 1, -1, -1):
				if sim.feed(c, pack[i]):
					var item: String = pack[i]
					pack.remove_at(i)
					Game.packs[id] = pack
					_feed_cd[id] = FEED_INTERVAL
					var msg := [id, c.x, c.y, item, pack]
					Net.broadcast("f_feed", msg)
					_apply_feed(msg)
					return


## Why a building can't go here ("" = it can). Shared by the host's check and the ghost.
func place_error(type: String, c: Vector2i, from: Vector3) -> String:
	var t = world.tiles.get(c)
	if t == null or not t.built:
		return "Nothing to build on"
	if world.is_flooded(c):
		return "Under the tide"
	if Hex.distance(c, world.pad_cell) <= 1:
		return "Keep the landing pad clear"
	if Hex.distance(world.cell_at(from), c) > FactoryData.BUILD_RANGE:
		return "Too far away - walk closer"
	for st in world.stations:
		if world.cell_at(world.stations[st].pos) == c:
			return "A console is here"
	if not sim.at(c).is_empty():
		return "Already built here"
	var has_ore := _deposits.has(c)
	if type == "drill" and not has_ore:
		return "Drills go on ore deposits"
	if type != "drill" and type != "belt" and has_ore:
		return "Ore deposit - only a drill (or a belt) fits"
	if not Game.can_afford(FactoryData.spec(type).cost):
		return "Not enough in the bank: " + _cost_text(FactoryData.spec(type).cost)
	return ""


func _host_place(from: int, type: String, c: Vector2i, d: int) -> void:
	if not FactoryData.BUILDINGS.has(type) or type == "hub":
		return
	var why := place_error(type, c, session.targets.get(from, Vector3.ZERO))
	if why != "":
		session._send_toast(from, why)
		return
	Game.spend(FactoryData.spec(type).cost)
	var b := sim.make(type, c, d)
	if type == "drill":
		_lock_node(c, true)
	var msg := [b.id, type, c.x, c.y, d, 0, Game.bank]
	Net.broadcast("f_add", msg)
	_apply_add(msg)
	Game.factory = sim.to_save()


func _host_remove(from: int, c: Vector2i) -> void:
	var b := sim.at(c)
	if b.is_empty() or b.type == "hub":
		return
	if Hex.distance(world.cell_at(session.targets.get(from, Vector3.ZERO)), c) > FactoryData.BUILD_RANGE:
		session._send_toast(from, "Too far away - walk closer")
		return
	sim.remove(c)
	var cost: Dictionary = FactoryData.spec(b.type).cost
	for r in cost:
		Game.bank[r] = int(Game.bank.get(r, 0)) + int(cost[r])
	if b.type == "drill":
		_lock_node(c, false)
	var msg := [b.id, Game.bank]
	Net.broadcast("f_del", msg)
	_apply_del(msg, b)
	Game.factory = sim.to_save()


func _host_dir(c: Vector2i, d: int) -> void:
	var b := sim.at(c)
	if b.is_empty() or b.type != "belt":
		return
	b.dir = posmod(d, 6)
	var msg := [b.id, b.dir]
	Net.broadcast("f_dir", msg)
	_apply_dir(msg)


func _host_overclock(from: int, c: Vector2i) -> void:
	var b := sim.at(c)
	if b.is_empty() or not FactoryData.is_machine(b.type) or b.type == "generator":
		session._send_toast(from, "Only drills and machines can be overclocked")
		return
	if int(b.oc) >= FactoryData.OC_MAX:
		session._send_toast(from, "Already at maximum overclock")
		return
	if int(Game.bank.get("sunseed", 0)) < 1:
		session._send_toast(from, "Overclocking needs a SUNSEED in the bank")
		return
	Game.bank["sunseed"] = int(Game.bank.sunseed) - 1
	b.oc = int(b.oc) + 1
	var msg := [b.id, b.oc, Game.bank]
	Net.broadcast("f_oc", msg)
	_apply_oc(msg)
	Game.factory = sim.to_save()


func _lock_node(c: Vector2i, locked: bool) -> void:
	for n in world.nodes:
		if n.cell == c:
			n.locked = locked
			if is_instance_valid(n.node):
				n.node.visible = not locked


## Messages (kinds start with "f_"); routed here by the session.
func on_message(from_id: int, kind: String, data: Variant) -> void:
	if Net.is_host:
		match kind:
			"f_req_place":
				_host_place(from_id, str(data[0]), Vector2i(int(data[1]), int(data[2])), int(data[3]))
			"f_req_rm":
				_host_remove(from_id, Vector2i(int(data[0]), int(data[1])))
			"f_req_dir":
				_host_dir(Vector2i(int(data[0]), int(data[1])), int(data[2]))
			"f_req_oc":
				_host_overclock(from_id, Vector2i(int(data[0]), int(data[1])))
		return
	match kind:
		"f_state": _apply_state(data)
		"f_add": _apply_add(data)
		"f_del": _apply_del(data, {})
		"f_dir": _apply_dir(data)
		"f_oc": _apply_oc(data)
		"f_feed": _apply_feed(data)
		"f_full": apply_full(data)
		"f_seed": _on_seed()


# ============================================================== mirrored

func full_list() -> Array:
	return sim.full_list()


func apply_full(list: Array) -> void:
	for id in _vis.keys():
		_remove_visual(id)
	sim.buildings.clear()
	sim.by_id.clear()
	for e in list:
		var b := sim.make(str(e[1]), Vector2i(int(e[2]), int(e[3])), int(e[4]), int(e[0]))
		b.oc = int(e[5])
		if b.type == "drill":
			_lock_node(b.cell, true)
		_add_visual(b)


func _apply_state(d: Dictionary) -> void:
	sim.unpack_state(d)
	if d.has("bank"):
		Game.set_bank(d.bank)
		session.hud.set_bank(Game.bank)
	_refresh_power()


func _apply_add(msg: Array) -> void:
	var c := Vector2i(int(msg[2]), int(msg[3]))
	var b := sim.at(c)
	if b.is_empty() or int(b.id) != int(msg[0]):
		b = sim.make(str(msg[1]), c, int(msg[4]), int(msg[0]))
		if b.type == "drill":
			_lock_node(c, true)
	Game.set_bank(msg[6])
	session.hud.set_bank(Game.bank)
	_add_visual(b)
	var root: Node3D = _vis[b.id].root
	root.scale = Vector3.ONE * 0.3
	root.create_tween().tween_property(root, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Audio.play("build", -8.0 if b.type == "belt" else -2.0, 1.25 if b.type == "belt" else 1.0)
	if b.type != "belt":
		Fx.puff(world, world.cell_center(c) + Vector3(0, 0.3, 0), Color(0.8, 0.8, 0.85), 6, 0.3, 0.8)


func _apply_del(msg: Array, removed: Dictionary) -> void:
	var id := int(msg[0])
	var b := removed if not removed.is_empty() else sim.get_by_id(id)
	if not b.is_empty():
		if removed.is_empty():
			sim.remove(b.cell)
			if b.type == "drill":
				_lock_node(b.cell, false)
		Fx.puff(world, world.cell_center(b.cell) + Vector3(0, 0.3, 0), Color(0.7, 0.7, 0.75), 5, 0.25, 0.6)
	_remove_visual(id)
	Game.set_bank(msg[1])
	session.hud.set_bank(Game.bank)
	Audio.play("close", -6.0)


func _apply_dir(msg: Array) -> void:
	var b := sim.get_by_id(int(msg[0]))
	if b.is_empty():
		return
	b.dir = int(msg[1])
	if _vis.has(b.id):
		_add_visual(b)


func _apply_oc(msg: Array) -> void:
	var b := sim.get_by_id(int(msg[0]))
	Game.set_bank(msg[2])
	session.hud.set_bank(Game.bank)
	if b.is_empty():
		return
	b.oc = int(msg[1])
	_refresh_oc(b)
	var p := world.cell_center(b.cell) + Vector3(0, 1.4, 0)
	Fx.burst(world, p, Color(1.0, 0.8, 0.3), 24, 1.2)
	Fx.float_text(world, p + Vector3(0, 0.4, 0), "OVERCLOCK x%.1f" % sim.speed_mult(b), Color(1.0, 0.85, 0.35), 48)
	Audio.play("achieve", -6.0, 1.3)


func _apply_feed(msg: Array) -> void:
	var pid := int(msg[0])
	var c := Vector2i(int(msg[1]), int(msg[2]))
	Game.packs[pid] = msg[4]
	var a = session.avatars.get(pid)
	if a:
		a.set_pack(msg[4])
		var b := sim.at(c)
		if not b.is_empty() and _vis.has(b.id):
			Fx.fly_pickup(world, str(msg[3]), a.position + Vector3(0, 1.0, 0), _vis[b.id].root, func(): Audio.play("deposit", -10.0, 1.2))


func _on_seed() -> void:
	var p := world.stockpile_pos + Vector3(0, 1.6, 0)
	Fx.burst(world, p, Color(1.0, 0.8, 0.25), 30, 1.5)
	Fx.float_text(world, p + Vector3(0, 0.5, 0), "SUNSEED SYNTHESISED!", Color(1.0, 0.85, 0.3), 60)
	Audio.play("achieve", -2.0)
	session.shake(0.25)


# ============================================================== visuals

func _process(delta: float) -> void:
	_time += delta
	if not Net.is_host and not session.expedition.is_over():
		sim.extrapolate(delta)
	_draw_items()
	_animate(delta)
	_update_ghost()


func _yaw(d: int) -> float:
	var v := Hex.to_world(Hex.DIRS[posmod(d, 6)])
	return atan2(v.x, v.z)


func _add_visual(b: Dictionary) -> void:
	if _vis.has(b.id):
		_remove_visual(b.id)
	var root := Node3D.new()
	root.position = world.cell_center(b.cell)
	add_child(root)
	var v := { "root": root, "label": null, "spin": null, "glow": null, "oc": null, "lamp": null }
	match b.type:
		"belt":
			root.rotation.y = _yaw(b.dir)
			_belt_mesh(root, b)
		"hub":
			pass    # the world's stockpile chest and its "Hub" tag already mark it
		_:
			_plinth(root, v)
			var body := Node3D.new()
			body.position.y = PLINTH
			root.add_child(body)
			_machine_mesh(b.type, body, v)
			v.label = _label3d(root, "", Color.WHITE, 2.05)
			v.label.font_size = 20
			var name_tag := _label3d(root, FactoryData.spec(b.type).name, Color(0.85, 0.9, 1.0, 0.85), 2.35)
			name_tag.font_size = 16
	_vis[b.id] = v
	_refresh_oc(b)


func _remove_visual(id: int) -> void:
	if _vis.has(id):
		(_vis[id].root as Node3D).queue_free()
		_vis.erase(id)


func _label3d(parent: Node3D, text: String, color: Color, y: float) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = y
	l.pixel_size = 0.01
	l.outline_size = 8
	l.no_depth_test = true
	l.modulate = color
	parent.add_child(l)
	return l


func _mat(c: Color, glow := 0.0, metal := 0.0) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [c.to_html(), glow, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.metallic = metal
	_mats[key] = m
	m.albedo_color = c
	m.roughness = 0.6
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## A raised conveyor along local +Z: deck on trestle legs, gold rails, rollers.
## The back half is level; the front half slopes to meet the next tile's height.
func _belt_mesh(root: Node3D, b: Dictionary) -> void:
	var half := Hex.to_world(Hex.DIRS[0]).length() * 0.5     # centre to edge midpoint
	var here_t = world.tiles.get(b.cell)
	var nxt_t = world.tiles.get(FactorySim.ahead(b))
	var rise := 0.0
	if here_t != null and nxt_t != null and nxt_t.built:
		rise = (int(nxt_t.level) - int(here_t.level)) * Hex.LEVEL_H
	var frame := _mat(Color(0.2, 0.22, 0.3), 0.0, 0.5)
	var steel := _mat(Color(0.32, 0.35, 0.45), 0.0, 0.6)
	var rail := _mat(Color(1.0, 0.72, 0.2), 0.15)
	var roller := _mat(Color(0.1, 0.11, 0.15))
	var chev := _mat(Color(1.0, 0.85, 0.35), 1.2)
	# Two segments: back (level) and front (sloped by `rise`).
	for seg in 2:
		var z0 := -half if seg == 0 else 0.0
		var z1 := 0.0 if seg == 0 else half
		var y0 := DECK
		var y1 := DECK + (0.0 if seg == 0 else rise)
		var piv := Node3D.new()
		piv.position = Vector3(0, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
		piv.rotation.x = -atan2(y1 - y0, z1 - z0)
		root.add_child(piv)
		var ln := Vector2(z1 - z0, y1 - y0).length() + 0.02
		_box(piv, Vector3(0.66, 0.1, ln), Vector3(0, -0.02, 0), frame)
		_box(piv, Vector3(0.56, 0.02, ln), Vector3(0, 0.04, 0), roller)
		_box(piv, Vector3(0.07, 0.12, ln), Vector3(0.33, 0.06, 0), rail)
		_box(piv, Vector3(0.07, 0.12, ln), Vector3(-0.33, 0.06, 0), rail)
		_box(piv, Vector3(0.06, 0.02, 0.26), Vector3(0.09, 0.055, 0), chev, Vector3(0, -0.6, 0))
		_box(piv, Vector3(0.06, 0.02, 0.26), Vector3(-0.09, 0.055, 0), chev, Vector3(0, 0.6, 0))
	# Trestle: two legs with a cross-brace and foot plates, under the level half.
	for x in [-0.27, 0.27]:
		_box(root, Vector3(0.07, DECK - 0.04, 0.07), Vector3(x, (DECK - 0.04) * 0.5, -half * 0.35), steel)
		_box(root, Vector3(0.18, 0.03, 0.18), Vector3(x, 0.015, -half * 0.35), frame)
	_box(root, Vector3(0.54, 0.05, 0.05), Vector3(0, DECK * 0.45, -half * 0.35), steel)
	_box(root, Vector3(0.05, 0.05, 0.6), Vector3(0, DECK * 0.3, -half * 0.35), steel, Vector3(0.75, 0, 0))


## Hexagonal steel plinth with hazard stripes and a status lamp on a post.
func _plinth(root: Node3D, v: Dictionary) -> void:
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.92
	cyl.bottom_radius = 1.02
	cyl.height = PLINTH
	cyl.radial_segments = 6
	cyl.rings = 1
	base.mesh = cyl
	base.material_override = _mat(Color(0.26, 0.28, 0.36), 0.0, 0.55)
	base.position.y = PLINTH * 0.5
	base.rotation.y = deg_to_rad(30)
	root.add_child(base)
	var top := MeshInstance3D.new()
	var tc := CylinderMesh.new()
	tc.top_radius = 0.84
	tc.bottom_radius = 0.9
	tc.height = 0.04
	tc.radial_segments = 6
	tc.rings = 1
	top.mesh = tc
	top.material_override = _mat(Color(0.42, 0.45, 0.55), 0.0, 0.6)
	top.position.y = PLINTH + 0.02
	top.rotation.y = deg_to_rad(30)
	root.add_child(top)
	var stripe := _mat(Color(1.0, 0.75, 0.15), 0.2)
	for k in 6:
		var a := deg_to_rad(60.0 * k)
		var p := Vector3(cos(a), 0, sin(a)) * 0.86
		_box(root, Vector3(0.16, 0.05, 0.03), p + Vector3(0, PLINTH * 0.55, 0), stripe, Vector3(0, -a + PI / 2.0, 0.5))
	var post := _box(root, Vector3(0.05, 0.5, 0.05), Vector3(0.62, PLINTH + 0.25, 0.42), _mat(Color(0.3, 0.32, 0.4)))
	post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lamp := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	lamp.mesh = sm
	var lm := StandardMaterial3D.new()
	lm.emission_enabled = true
	lm.emission_energy_multiplier = 3.0
	lm.albedo_color = Color(0.6, 0.65, 0.8)
	lm.emission = lm.albedo_color
	lamp.material_override = lm
	lamp.position = Vector3(0.62, PLINTH + 0.55, 0.42)
	root.add_child(lamp)
	v.lamp = lamp


## Chunky furnace body with a glowing mouth (smelter / kiln).
func _furnace(root: Node3D, body: Color, fire: Color, v: Dictionary) -> void:
	_box(root, Vector3(1.05, 0.55, 0.9), Vector3(0, 0.275, 0), _mat(body, 0.0, 0.3))
	_box(root, Vector3(1.12, 0.08, 0.97), Vector3(0, 0.57, 0), _mat(body.darkened(0.35), 0.0, 0.5))
	_box(root, Vector3(0.52, 0.28, 0.03), Vector3(0, 0.24, 0.455), _mat(Color(0.05, 0.04, 0.04)))
	v.fire = _box(root, Vector3(0.48, 0.24, 0.04), Vector3(0, 0.24, 0.46), _mat(fire, 3.0))


func _machine_mesh(type: String, root: Node3D, v: Dictionary) -> void:
	var m: Node3D
	match type:
		"drill":
			m = Models.spawn(SPACE + "machine_barrel.glb", 0.8)
			Models.tint(m, Color(1.0, 0.6, 0.25))
			var spin := Node3D.new()
			spin.position.y = 0.95
			root.add_child(spin)
			_box(spin, Vector3(0.7, 0.06, 0.12), Vector3.ZERO, _mat(Color(0.85, 0.85, 0.9)))
			_box(spin, Vector3(0.12, 0.06, 0.7), Vector3.ZERO, _mat(Color(0.85, 0.85, 0.9)))
			v.spin = spin
		"smelter":
			_furnace(root, Color(0.55, 0.28, 0.2), Color(1.0, 0.5, 0.15), v)
			m = Models.spawn(SPACE + "chimney_detailed.glb", 1.1)
			Models.tint(m, Color(0.85, 0.45, 0.3))
			m.position = Vector3(0.28, 0.55, -0.22)
		"kiln":
			_furnace(root, Color(0.62, 0.6, 0.55), Color(0.55, 0.95, 1.0), v)
			m = Models.spawn(SPACE + "chimney.glb", 1.0)
			Models.tint(m, Color(0.85, 0.85, 0.75))
			m.position = Vector3(0.28, 0.55, -0.22)
		"press":
			m = Models.spawn(SURVIVAL + "workbench-anvil.glb", 0.8)
		"grinder":
			m = Models.spawn(SURVIVAL + "workbench-grind.glb", 0.85)
			Models.tint(m, Color(0.6, 0.8, 1.0))
		"refinery":
			m = Models.spawn(SPACE + "machine_barrelLarge.glb", 1.1)
			Models.tint(m, Color(1.0, 0.6, 0.9))
		"synth":
			m = Models.spawn(SPACE + "machine_wireless.glb", 1.25)
			Models.tint(m, Color(1.0, 0.85, 0.45))
			var orb := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.2
			sm.height = 0.4
			orb.mesh = sm
			orb.material_override = _mat(Color(1.0, 0.75, 0.2), 3.0)
			orb.position.y = 1.45
			root.add_child(orb)
			v.glow = orb
		"generator":
			m = Models.spawn(SPACE + "machine_generator.glb", 1.0)
			Models.tint(m, Color(0.6, 0.85, 1.0))
		"solar":
			m = Node3D.new()
			_box(m, Vector3(0.1, 0.5, 0.1), Vector3(0, 0.25, 0), _mat(Color(0.6, 0.6, 0.65)))
			_box(m, Vector3(1.1, 0.05, 0.8), Vector3(0, 0.55, 0), _mat(Color(0.15, 0.3, 0.75), 0.25), Vector3(0.45, 0, 0))
			_box(m, Vector3(1.14, 0.03, 0.04), Vector3(0, 0.58, 0), _mat(Color(0.8, 0.85, 0.9)), Vector3(0.45, 0, 0))
	if m:
		root.add_child(m)


func _refresh_oc(b: Dictionary) -> void:
	if not _vis.has(b.id):
		return
	var v: Dictionary = _vis[b.id]
	if v.oc:
		(v.oc as Node3D).queue_free()
		v.oc = null
	if int(b.oc) <= 0:
		return
	var ring := Node3D.new()
	(v.root as Node3D).add_child(ring)
	for i in int(b.oc):
		var mi := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.5 + i * 0.12
		tor.outer_radius = 0.56 + i * 0.12
		mi.mesh = tor
		mi.material_override = _mat(Color(1.0, 0.75, 0.2), 2.5)
		mi.position.y = PLINTH + 0.06 + i * 0.08
		ring.add_child(mi)
	v.oc = ring


func _animate(delta: float) -> void:
	for c in sim.buildings:
		var b: Dictionary = sim.buildings[c]
		var v: Dictionary = _vis.get(b.id, {})
		if v.is_empty():
			continue
		var working: bool = b.st == FactorySim.St.WORKING
		if v.spin:
			(v.spin as Node3D).rotation.y += delta * (9.0 if working else 0.0) * sim.speed_mult(b)
		if v.get("fire"):
			(v.fire as Node3D).visible = working
		if v.glow:
			var s := 1.0 + (0.25 * sin(_time * 6.0) if working else 0.0) + float(b.prog) * 0.4
			(v.glow as Node3D).scale = Vector3.ONE * s
		if v.get("lamp"):
			var lm: StandardMaterial3D = (v.lamp as MeshInstance3D).material_override
			var lc: Color = LAMP.get(int(b.st), Color(0.6, 0.65, 0.8))
			if b.type == "solar" and b.st == FactorySim.St.WORKING:
				lc = LAMP[FactorySim.St.WORKING]
			var pulse := 1.0 if lc == LAMP[FactorySim.St.WORKING] else 0.55 + 0.45 * absf(sin(_time * 4.0))
			lm.albedo_color = lc
			lm.emission = lc
			lm.emission_energy_multiplier = 3.0 * pulse
		if v.label:
			var l: Label3D = v.label
			if b.type == "hub":
				continue
			var info: Array = STATUS.get(int(b.st), [])
			if b.type == "generator" and b.st == FactorySim.St.STARVED:
				info = ["NO FUEL (helium)", Color(1.0, 0.55, 0.35)]
			l.text = info[0] if not info.is_empty() else ""
			l.modulate = info[1] if not info.is_empty() else Color.WHITE
		if working and FactoryData.is_machine(b.type) and fmod(_time + float(b.id) * 0.37, 1.6) < delta and Settings.high():
			Fx.puff(world, world.cell_center(c) + Vector3(0, 1.2, 0), Color(0.75, 0.75, 0.8, 0.6), 1, 0.2, 0.6)


func _make_item_renderer() -> void:
	_items = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3(0.26, 0.2, 0.26)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission_energy_multiplier = 0.25
	bm.material = m
	mm.mesh = bm
	mm.instance_count = MAX_ITEMS
	mm.visible_instance_count = 0
	_items.multimesh = mm
	_items.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_items)


func _draw_items() -> void:
	var mm := _items.multimesh
	var n := 0
	for c in sim.buildings:
		var b: Dictionary = sim.buildings[c]
		if b.type != "belt" or b.items.is_empty():
			continue
		var here := world.cell_center(c)
		var nxt_c := FactorySim.ahead(b)
		var nxt_t = world.tiles.get(nxt_c)
		var nxt_y: float = (nxt_t.level * Hex.LEVEL_H) if nxt_t != null else here.y
		var dv := (Hex.to_world(nxt_c) - Hex.to_world(c))
		for e in b.items:
			if n >= MAX_ITEMS:
				break
			var p := float(e[1])
			var pos := here + dv * (p - 0.5)
			pos.y = lerpf(here.y, nxt_y, maxf(0.0, p - 0.5) * 2.0) + DECK + 0.16
			var xf := Transform3D(Basis.from_euler(Vector3(0, _time * 0.8 + p, 0)), pos)
			mm.set_instance_transform(n, xf)
			mm.set_instance_color(n, Planets.RESOURCES.get(e[0], {}).get("color", Color.WHITE))
			n += 1
	mm.visible_instance_count = n


# ============================================================== build mode

func _make_ghost() -> void:
	_ghost = MeshInstance3D.new()
	_ghost.mesh = Hex.ghost_mesh(0)
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.albedo_color = Color(0.4, 1.0, 0.5, 0.8)
	_ghost_mat.no_depth_test = true
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_mat.render_priority = 10
	_ghost.material_override = _ghost_mat
	# A see-through filled hex inside the outline so the target tile is obvious.
	var fill := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 6:
		var a0 := deg_to_rad(60.0 * k)
		var a1 := deg_to_rad(60.0 * (k + 1))
		st.add_vertex(Vector3(0, 0.03, 0))
		st.add_vertex(Vector3(cos(a0) * 0.8 * Hex.SIZE, 0.03, sin(a0) * 0.8 * Hex.SIZE))
		st.add_vertex(Vector3(cos(a1) * 0.8 * Hex.SIZE, 0.03, sin(a1) * 0.8 * Hex.SIZE))
	fill.mesh = st.commit()
	var fm := _ghost_mat.duplicate() as StandardMaterial3D
	fm.albedo_color.a = 0.3
	fill.material_override = fm
	_ghost_fill = fill
	_ghost.add_child(fill)
	_ghost.visible = false
	add_child(_ghost)
	_ghost_arrow = MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.5, 0.7, 0.06)
	_ghost_arrow.mesh = pm
	_ghost_arrow.material_override = _ghost_mat
	_ghost.add_child(_ghost_arrow)


func in_build_mode() -> bool:
	return tool != ""


func set_tool(t: String) -> void:
	tool = t
	_dragging = false
	_last_cell = NO_CELL
	_refresh_bar()
	if t != "":
		Audio.play("click", -6.0)


func _unhandled_input(event: InputEvent) -> void:
	if session.hud.menu_open() or session.hud.station_panel.visible or session.hud.star_map.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.keycode
		if k == KEY_B:
			set_tool("" if in_build_mode() else "belt")
			get_viewport().set_input_as_handled()
			return
		if not in_build_mode():
			return
		match k:
			KEY_ESCAPE:
				set_tool("")
			KEY_R:
				dir = (dir + 1) % 6
				var b := sim.at(_hover)
				if not b.is_empty() and b.type == "belt":
					_request_dir(_hover, (int(b.dir) + 1) % 6)
				Audio.play("hover", -4.0)
			KEY_X:
				set_tool("remove")
			KEY_O:
				set_tool("overclock")
			_:
				for id in FactoryData.BAR:
					var key: String = FactoryData.spec(id).key
					if key != "" and OS.get_keycode_string(k) == key:
						set_tool(id)
				if k >= KEY_0 and k <= KEY_9:
					pass
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and in_build_mode():
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			set_tool("")
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_click(_hover)
			else:
				_dragging = false
				_last_cell = NO_CELL
			get_viewport().set_input_as_handled()


func _click(c: Vector2i) -> void:
	if c == NO_CELL:
		return
	match tool:
		"remove":
			if not sim.at(c).is_empty() and sim.at(c).type != "hub":
				_send("f_req_rm", [c.x, c.y])
		"overclock":
			if not sim.at(c).is_empty():
				_send("f_req_oc", [c.x, c.y])
		_:
			if sim.at(c).is_empty():
				_send("f_req_place", [tool, c.x, c.y, dir])
			_last_cell = c


func _request_dir(c: Vector2i, d: int) -> void:
	_send("f_req_dir", [c.x, c.y, d])


func _send(kind: String, data: Array) -> void:
	if Net.is_host:
		on_message(Net.my_id, kind, data)
	else:
		Net.send_to_host(kind, data)


## The hex tile under the cursor: each tile's top hexagon is projected to the
## screen and the front-most one containing the mouse wins.
func _pick_cell() -> Vector2i:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return NO_CELL
	var mp := get_viewport().get_mouse_position()
	var best := NO_CELL
	var best_d := INF
	for c in world.tiles:
		var t = world.tiles[c]
		if not t.built:
			continue
		var top := world.cell_center(c)
		if cam.is_position_behind(top):
			continue
		var poly := PackedVector2Array()
		for k in 6:
			var a := deg_to_rad(60.0 * k)
			poly.append(cam.unproject_position(top + Vector3(cos(a), 0, sin(a)) * Hex.SIZE * Hex.GAP))
		if Geometry2D.is_point_in_polygon(mp, poly):
			var d := cam.global_position.distance_to(top)
			if d < best_d:
				best_d = d
				best = c
	return best


func _update_ghost() -> void:
	if not in_build_mode():
		_ghost.visible = false
		_tooltip.visible = false
		_hover = NO_CELL
		return
	var c := _pick_cell()
	# Dragging belts: each new cell continues the line. A fast mouse can jump
	# several tiles in one frame, so walk the hex line in between.
	if _dragging and tool == "belt" and c != NO_CELL and _last_cell != NO_CELL and c != _last_cell:
		if Hex.distance(_last_cell, c) > 8:
			_last_cell = c
		else:
			for step in _hex_line(_last_cell, c):
				var d := FactorySim.dir_to(_last_cell, step)
				if d < 0:
					break
				var prev := sim.at(_last_cell)
				if prev.is_empty() or prev.type == "belt":
					_request_dir(_last_cell, d)
				dir = d
				if sim.at(step).is_empty():
					_send("f_req_place", ["belt", step.x, step.y, d])
				_last_cell = step
	_hover = c
	if c == NO_CELL:
		_ghost.visible = false
		_tooltip.visible = false
		return
	_ghost.visible = true
	_ghost.position = world.cell_center(c) + Vector3(0, 0.04, 0)
	var me = session.avatars.get(Net.my_id)
	var from: Vector3 = me.position if me else Vector3.ZERO
	var text := ""
	var ok := true
	var b := sim.at(c)
	match tool:
		"remove":
			ok = not b.is_empty() and b.type != "hub"
			text = ("Remove %s (full refund)" % FactoryData.spec(b.type).name) if ok else "Nothing to remove"
		"overclock":
			ok = not b.is_empty() and FactoryData.is_machine(b.type) and b.type != "generator"
			if ok:
				text = "Overclock %s: x%.1f -> x%.1f speed  (costs 1 SUNSEED, more power)" % [FactoryData.spec(b.type).name, sim.speed_mult(b), sim.speed_mult(b) + FactoryData.OC_SPEED]
			else:
				text = "Pick a drill or machine to overclock"
		_:
			if not b.is_empty():
				ok = false
				text = _describe(b)
			else:
				var why := place_error(tool, c, from)
				ok = why == ""
				text = FactoryData.spec(tool).name + ("   " + _cost_text(FactoryData.spec(tool).cost) if ok else "   - " + why)
	_ghost_mat.albedo_color = Color(0.4, 1.0, 0.5, 0.85) if ok else Color(1.0, 0.4, 0.35, 0.85)
	(_ghost_fill.material_override as StandardMaterial3D).albedo_color = Color(_ghost_mat.albedo_color, 0.3)
	_tooltip.add_theme_color_override("font_color", Color(1, 1, 1) if ok else Color(1.0, 0.6, 0.55))
	_ghost_arrow.visible = tool == "belt"
	_ghost_arrow.rotation = Vector3(-PI / 2.0, _yaw(dir), 0)
	_ghost_arrow.position = Vector3(0, 0.12, 0)
	var basis := Basis.from_euler(Vector3(0, _yaw(dir), 0)) * Basis.from_euler(Vector3(PI / 2.0, 0, 0))
	_ghost_arrow.transform = Transform3D(basis, Vector3(0, DECK + 0.1, 0))
	_tooltip.text = text
	_tooltip.visible = text != ""
	_tooltip.position = get_viewport().get_mouse_position() + Vector2(18, 14)


## Neighbour-by-neighbour hex cells from a (exclusive) to b (inclusive).
static func _hex_line(a: Vector2i, b: Vector2i) -> Array:
	var n := Hex.distance(a, b)
	var out := []
	var ac := Vector3(a.x, a.y, -a.x - a.y)
	var bc := Vector3(b.x, b.y, -b.x - b.y)
	for i in range(1, n + 1):
		var p := ac.lerp(bc, float(i) / n) + Vector3(1e-4, 2e-4, -3e-4)
		var q := roundf(p.x)
		var r := roundf(p.y)
		var s := roundf(p.z)
		var dq := absf(q - p.x)
		var dr := absf(r - p.y)
		var ds := absf(s - p.z)
		if dq > dr and dq > ds:
			q = -r - s
		elif dr > ds:
			r = -q - s
		out.append(Vector2i(int(q), int(r)))
	return out


## One line describing a building and what it holds (hover tooltip).
func _describe(b: Dictionary) -> String:
	var s := FactoryData.spec(b.type)
	var parts := [s.name]
	match s.kind:
		"belt":
			parts.append("carrying %d" % b.items.size())
		"hub":
			parts.append("anything arriving here is banked")
		"machine":
			parts.append(s.desc)
			parts.append("%d%%" % int(float(b.prog) * 100.0))
		"drill":
			parts.append("mining %s" % Planets.RESOURCES.get(_deposits.get(b.cell, ""), {}).get("name", "?"))
		"generator":
			parts.append("fuel %.0f s, %d helium waiting" % [b.fuel, int(b.inbuf.get("helium", 0))])
	if not b.inbuf.is_empty():
		var held := []
		for k in b.inbuf:
			if int(b.inbuf[k]) > 0:
				held.append("%d %s" % [b.inbuf[k], Planets.RESOURCES[k].name])
		if not held.is_empty():
			parts.append("holds " + ", ".join(held))
	if int(b.oc) > 0:
		parts.append("OVERCLOCK x%.1f" % sim.speed_mult(b))
	return "  ·  ".join(parts)


## One picture tile on the build bar: rendered model, hotkey badge, power chip, name, cost.
func _bar_tile(id: String) -> Button:
	var spec := FactoryData.spec(id)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(84, 108)
	btn.focus_mode = Control.FOCUS_NONE
	btn.toggle_mode = true
	btn.pressed.connect(set_tool.bind(id))
	var base := Color(0.07, 0.08, 0.15, 0.95)
	btn.add_theme_stylebox_override("normal", _tile_box(base, Color(1, 1, 1, 0.08)))
	btn.add_theme_stylebox_override("hover", _tile_box(Color(0.1, 0.12, 0.22, 0.98), Color(1, 0.8, 0.38, 0.45)))
	var sel := _tile_box(Color(0.16, 0.13, 0.08, 0.98), UiTheme.GOLD, 2)
	sel.shadow_color = Color(1, 0.75, 0.3, 0.45)
	sel.shadow_size = 8
	btn.add_theme_stylebox_override("pressed", sel)
	btn.add_theme_stylebox_override("hover_pressed", sel)
	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vb.offset_top = 6
	vb.offset_bottom = -5
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(vb)
	var pic := TextureRect.new()
	pic.custom_minimum_size = Vector2(84, 58)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = _icon_for(id)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(pic)
	var nm := Label.new()
	nm.text = "Remove" if id == "remove" else ("Overclock" if id == "overclock" else String(spec.name).replace("Lens grinder", "Grinder").replace("Solar panel", "Solar").replace("Synthesizer", "Synth"))
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", 13)
	nm.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(nm)
	var cl := Label.new()
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.add_theme_font_size_override("font_size", 10)
	cl.autowrap_mode = TextServer.AUTOWRAP_WORD
	cl.add_theme_constant_override("line_spacing", -3)
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if id == "remove":
		cl.text = "full refund"
	elif id == "overclock":
		cl.text = "1 sunseed"
	else:
		var parts := []
		for r in spec.cost:
			parts.append("%d %s" % [spec.cost[r], String(Planets.RESOURCES[r].name).left(5).to_lower()])
		cl.text = " ".join(parts)
		btn.set_meta("cost_label", cl)
	vb.add_child(cl)
	# Hotkey badge (top-left).
	var key: String = "X" if id == "remove" else ("O" if id == "overclock" else String(spec.key))
	btn.add_child(_chip(key, Color(1, 0.8, 0.38), Color(0.06, 0.05, 0.02), Vector2(4, 4), false))
	# Power chip (top-right).
	if spec.has("gen"):
		btn.add_child(_chip("+%d" % spec.gen, Color(0.2, 0.5, 0.3, 0.9), Color(0.6, 1.0, 0.65), Vector2(-4, 4), true))
	elif int(spec.get("power", 0)) > 0:
		btn.add_child(_chip("-%d" % spec.power, Color(0.5, 0.15, 0.12, 0.9), Color(1.0, 0.6, 0.5), Vector2(-4, 4), true))
	btn.tooltip_text = "%s  (%s)\n%s" % [nm.text, key, spec.get("desc", "")]
	return btn


func _tile_box(bg: Color, border: Color, w := 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(w)
	sb.set_corner_radius_all(8)
	return sb


func _chip(text: String, bg: Color, fg: Color, at: Vector2, right: bool) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", fg)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(l)
	if right:
		pc.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		pc.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		pc.offset_right = at.x
		pc.offset_left = at.x
	pc.offset_top = at.y
	if not right:
		pc.offset_left = at.x
	return pc


## Render a building's real 3D model once into a small transparent viewport.
func _icon_for(id: String) -> Texture2D:
	if _icon_root == null:
		_icon_root = Node.new()
		_icon_root.name = "Icons"
		add_child(_icon_root)
	var vp := SubViewport.new()
	vp.size = Vector2i(168, 124)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_icon_root.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.6, 0.8)
	e.ambient_light_energy = 0.9
	e.glow_enabled = true
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.3
	vp.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 150, 0)
	rim.light_color = Color(0.5, 0.8, 1.0)
	rim.light_energy = 0.6
	vp.add_child(rim)
	var root := Node3D.new()
	vp.add_child(root)
	var v := { "root": root, "label": null, "spin": null, "glow": null, "oc": null, "lamp": null }
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	match id:
		"belt":
			root.rotation.y = deg_to_rad(90)
			_belt_mesh(root, { "cell": Vector2i(99999, 99999), "dir": 0 })
			cam.size = 2.4
			cam.position = Vector3(2.2, 2.0, 2.2)
			cam.look_at_from_position(cam.position, Vector3(0, 0.35, 0))
		"remove":
			var red := _mat(Color(1.0, 0.35, 0.28), 1.0)
			_box(root, Vector3(1.3, 0.22, 0.22), Vector3.ZERO, red, Vector3(0, 0, deg_to_rad(45)))
			_box(root, Vector3(1.3, 0.22, 0.22), Vector3.ZERO, red, Vector3(0, 0, deg_to_rad(-45)))
			cam.size = 2.0
			cam.position = Vector3(0, 0, 4)
		"overclock":
			var orb := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.42
			sm.height = 0.84
			orb.mesh = sm
			orb.material_override = _mat(Color(1.0, 0.78, 0.3), 2.0)
			root.add_child(orb)
			for k in 2:
				var tor := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.62 + k * 0.22
				tm.outer_radius = 0.68 + k * 0.22
				tor.mesh = tm
				tor.material_override = _mat(Color(0.5, 0.9, 1.0), 1.5)
				tor.rotation_degrees = Vector3(70, 0, 20 - k * 40)
				root.add_child(tor)
			cam.size = 2.3
			cam.position = Vector3(0, 0.3, 4)
		_:
			_plinth(root, v)
			var body := Node3D.new()
			body.position.y = PLINTH
			root.add_child(body)
			_machine_mesh(id, body, v)
			cam.size = 2.9
			cam.position = Vector3(3.0, 2.6, 3.0)
			cam.look_at_from_position(cam.position, Vector3(0, 0.8, 0))
	vp.add_child(cam)
	return vp.get_texture()


static func _cost_text(cost: Dictionary) -> String:
	var a := []
	for r in cost:
		a.append("%d %s" % [cost[r], Planets.RESOURCES[r].name])
	return ", ".join(a)


# ============================================================== HUD

func _build_ui() -> void:
	var hud: CanvasLayer = session.hud
	_power_panel = PanelContainer.new()
	_power_panel.add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.05, 0.1, 0.85), Color(0.5, 0.8, 1.0, 0.5), 10, 8))
	_power_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 70)
	_power_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_power_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_power_panel.position.y -= 66
	_power_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_power_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	_power_panel.add_child(vb)
	_power_label = Label.new()
	_power_label.add_theme_font_size_override("font_size", 16)
	_power_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_power_label)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_hint)
	# Build bar (bottom centre, only in build mode).
	_bar = PanelContainer.new()
	_bar.add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.05, 0.1, 0.92), UiTheme.GOLD, 10, 8))
	_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 12)
	_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.visible = false
	hud.add_child(_bar)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 8)
	_bar.add_child(bv)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_child(row)
	var first := true
	for g in BAR_GROUPS:
		if not first:
			var sep := ColorRect.new()
			sep.color = Color(1, 0.8, 0.38, 0.18)
			sep.custom_minimum_size = Vector2(1, 0)
			sep.size_flags_vertical = Control.SIZE_FILL
			row.add_child(sep)
		first = false
		var gv := VBoxContainer.new()
		gv.add_theme_constant_override("separation", 4)
		row.add_child(gv)
		var head := Label.new()
		head.text = String(g[0]).to_upper()
		head.add_theme_font_size_override("font_size", 10)
		head.add_theme_color_override("font_color", Color(0.75, 0.8, 1.0, 0.55))
		gv.add_child(head)
		var gh := HBoxContainer.new()
		gh.add_theme_constant_override("separation", 5)
		gv.add_child(gh)
		for id in g[1]:
			var btn := _bar_tile(id)
			gh.add_child(btn)
			_bar_buttons[id] = btn
	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.fit_content = true
	_info.scroll_active = false
	_info.autowrap_mode = TextServer.AUTOWRAP_OFF
	_info.add_theme_font_size_override("normal_font_size", 14)
	_info.add_theme_font_size_override("bold_font_size", 15)
	_info.add_theme_color_override("default_color", Color(0.85, 0.88, 1.0))
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.06), 8, 6))
	strip.add_child(_info)
	bv.add_child(strip)
	_tooltip = Label.new()
	_tooltip.add_theme_font_size_override("font_size", 15)
	_tooltip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_tooltip.add_theme_constant_override("outline_size", 6)
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.visible = false
	hud.add_child(_tooltip)
	_refresh_bar()
	_refresh_power()


func _refresh_bar() -> void:
	if _bar == null:
		return
	_bar.visible = in_build_mode()
	_power_panel.visible = not in_build_mode()
	for id in _bar_buttons:
		(_bar_buttons[id] as Button).set_pressed_no_signal(id == tool)
	var keys := "   [color=#ffcc61]R[/color] rotate   [color=#ffcc61]Drag[/color] lay belts   [color=#ffcc61]B[/color] / right-click exit"
	if tool == "remove":
		_info.text = "[b][color=#ff7a66]Remove[/color][/b]   Click a building to remove it (full refund). Items inside are lost." + keys
	elif tool == "overclock":
		_info.text = "[b][color=#ffcc61]Overclock[/color][/b]   Click a drill or machine: +50% speed for 1 SUNSEED (max 2 each). Draws more power." + keys
	elif tool != "":
		var s := FactoryData.spec(tool)
		_info.text = "[b][color=#ffcc61]%s[/color][/b]   %s   [color=#8fa0c8]Cost[/color] %s%s" % [s.name, s.desc, _cost_text(s.cost), keys]
	for id in _bar_buttons:
		_tint_cost(id)


## Grey out the cost line when the bank can't pay for it.
func _tint_cost(id: String) -> void:
	var btn: Button = _bar_buttons[id]
	if not btn.has_meta("cost_label"):
		return
	var cl: Label = btn.get_meta("cost_label")
	var ok := true
	var cost: Dictionary = FactoryData.spec(id).get("cost", {})
	for r in cost:
		if int(Game.bank.get(r, 0)) < int(cost[r]):
			ok = false
	cl.add_theme_color_override("font_color", Color(0.8, 0.85, 1.0, 0.75) if ok else Color(1.0, 0.45, 0.4, 0.9))


func _refresh_power() -> void:
	if _power_label == null:
		return
	var low := sim.demand > sim.supply + 0.01
	_power_label.text = "POWER  %d / %d%s" % [roundi(sim.demand), roundi(sim.supply), "   LOW - machines slowed to %d%%" % roundi(sim.ratio * 100.0) if low else ""]
	_power_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if low else Color(0.6, 0.95, 1.0))
	if session.expedition.is_running():
		_hint.text = "B  build factory  ·  walk up to a machine to load it from your pack"
	else:
		_hint.text = "Factory IDLE: it only runs during a shift. Step off the pad to start one.  ·  B  build"
	if _bar.visible:
		for id in _bar_buttons:
			_tint_cost(id)
