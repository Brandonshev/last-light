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

const STATUS := {
	FactorySim.St.FLOODED: ["FLOODED", Color(0.8, 0.85, 0.95)],
	FactorySim.St.NO_POWER: ["LOW POWER", Color(1.0, 0.45, 0.35)],
	FactorySim.St.BLOCKED: ["OUTPUT FULL", Color(1.0, 0.75, 0.3)],
	FactorySim.St.STARVED: ["NEEDS INPUT", Color(0.75, 0.75, 0.85)],
	FactorySim.St.NO_ORE: ["NO ORE", Color(1.0, 0.5, 0.4)],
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
var _info: Label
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
		(_vis[b.id].root as Node3D).rotation.y = _yaw(b.dir)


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
	var v := { "root": root, "label": null, "spin": null, "glow": null, "oc": null }
	match b.type:
		"belt":
			root.rotation.y = _yaw(b.dir)
			_belt_mesh(root)
		"hub":
			pass    # the world's stockpile chest and its "Hub" tag already mark it
		_:
			_machine_mesh(b.type, root, v)
			v.label = _label3d(root, "", Color.WHITE, 1.75)
			v.label.font_size = 20
			var name_tag := _label3d(root, FactoryData.spec(b.type).name, Color(0.85, 0.9, 1.0, 0.85), 2.05)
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


func _mat(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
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


## A conveyor strip along local +Z with two bright chevrons.
func _belt_mesh(root: Node3D) -> void:
	var ln := 1.62 * Hex.SIZE    # spans centre to centre
	_box(root, Vector3(0.62, 0.08, ln), Vector3(0, 0.05, 0), _mat(Color(0.18, 0.18, 0.22)))
	_box(root, Vector3(0.08, 0.14, ln), Vector3(0.33, 0.08, 0), _mat(Color(0.95, 0.7, 0.15)))
	_box(root, Vector3(0.08, 0.14, ln), Vector3(-0.33, 0.08, 0), _mat(Color(0.95, 0.7, 0.15)))
	var chev := _mat(Color(1.0, 0.85, 0.3), 0.6)
	for z in [-0.35, 0.35]:
		_box(root, Vector3(0.05, 0.03, 0.3), Vector3(0.1, 0.1, z), chev, Vector3(0, -0.6, 0))
		_box(root, Vector3(0.05, 0.03, 0.3), Vector3(-0.1, 0.1, z), chev, Vector3(0, 0.6, 0))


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
			m = Models.spawn(SPACE + "chimney_detailed.glb", 1.1)
			Models.tint(m, Color(0.85, 0.45, 0.3))
		"kiln":
			m = Models.spawn(SPACE + "chimney.glb", 1.0)
			Models.tint(m, Color(0.85, 0.85, 0.75))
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
		mi.position.y = 0.15 + i * 0.08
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
		if v.glow:
			var s := 1.0 + (0.25 * sin(_time * 6.0) if working else 0.0) + float(b.prog) * 0.4
			(v.glow as Node3D).scale = Vector3.ONE * s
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
	bm.size = Vector3(0.24, 0.2, 0.24)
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
			pos.y = lerpf(here.y, nxt_y, maxf(0.0, p - 0.5)) + 0.22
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
	_ghost_arrow.transform = Transform3D(basis, Vector3(0, 0.12, 0))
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
	bv.add_theme_constant_override("separation", 6)
	_bar.add_child(bv)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bv.add_child(row)
	for id in FactoryData.BAR + ["remove", "overclock"]:
		var btn := Button.new()
		var label: String
		if id == "remove":
			label = "X\nRemove"
		elif id == "overclock":
			label = "O\nOverclock"
		else:
			label = "%s\n%s" % [FactoryData.spec(id).key, FactoryData.spec(id).name]
		btn.text = label
		btn.custom_minimum_size = Vector2(88, 52)
		btn.add_theme_font_size_override("font_size", 13)
		btn.focus_mode = Control.FOCUS_NONE
		btn.toggle_mode = true
		btn.pressed.connect(set_tool.bind(id))
		row.add_child(btn)
		_bar_buttons[id] = btn
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 14)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.add_theme_color_override("font_color", Color(1, 0.92, 0.7))
	bv.add_child(_info)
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
	if tool == "remove":
		_info.text = "Click a building to remove it (full refund). Items inside are lost."
	elif tool == "overclock":
		_info.text = "Click a drill or machine: +50% speed for 1 SUNSEED (max 2 each). It draws more power."
	elif tool != "":
		var s := FactoryData.spec(tool)
		_info.text = "%s: %s   Cost %s   %s   ·   R rotate  ·  drag to lay belts  ·  B / right-click to exit" % [
			s.name, s.desc, _cost_text(s.cost),
			("+%d power" % s.gen) if s.has("gen") else ("-%d power" % s.power if int(s.power) > 0 else "no power")]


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
		_info.add_theme_color_override("font_color", Color(1, 0.92, 0.7))
		_bar.tooltip_text = _power_label.text
