class_name Hud
extends CanvasLayer
## In-game HUD:
##   top-centre  SHARED OXYGEN bar + expedition phase banner
##   top-left    shared bank
##   right       tide gauge (liquid vs. pad height, countdown)
##   bottom      hint, launch prompt, suit health, backpack
##   overlays    danger tint, damage flash, results panel
## Version label is drawn globally by Game.

signal next_pressed
signal menu_pressed
signal map_pressed
signal keep_playing

const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"

var _bank_rows := {}
var _bank_icons := {}
var _pack_label: Label
var _pack_slots: HBoxContainer
var _hint: Label
var _room: Label
var _toast: Label
var _toast_t := 0.0
var _font: Font
var _o2_fill: ColorRect
var _o2_label: Label
var _o2_back: ColorRect
var _phase: Label
var _tide_fill: ColorRect
var _tide_pad_mark: ColorRect
var _tide_you_mark: ColorRect
var _tide_label: Label
var _tide_back: ColorRect
var _health_fill: ColorRect
var _health_label: Label
var _launch_box: VBoxContainer
var _launch_label: Label
var _launch_fill: ColorRect
var _danger: ColorRect
var _flash: ColorRect
var _results: PanelContainer
var _results_body: VBoxContainer
var _danger_level := 0.0
var liquid_color := Color(0.2, 0.55, 0.9)
var star_map: StarMap
var station_panel: StationPanel
var vote_panel: VotePanel
var _risky_row: HBoxContainer
var _risky_key := ""
var _repair_panel: PanelContainer
var _repair_rows := {}
var _fade: ColorRect
var _t := 0.0
var _coach: PanelContainer
var _coach_label: Label
var _coach_t := 0.0
var _pointers: PointerLayer
var pause_panel: PanelContainer
var settings_panel: SettingsPanel
var logbook: Logbook
var _achieve: PanelContainer
var _achieve_label: Label
var _achieve_queue: Array = []
var _achieve_t := 0.0


## Draws an arrow at the screen edge for each crewmate or ping that is off screen.
class PointerLayer extends Control:
	var items: Array = []     ## [{pos: Vector2, color: Color, text: String, kind: String}]
	var font: Font

	func _draw() -> void:
		var r := get_viewport_rect().size
		var centre := r * 0.5
		for it in items:
			var p: Vector2 = it.pos
			var dir := (p - centre).normalized()
			var col: Color = it.color
			var tip := p
			# Triangle pointing outwards plus a soft disc behind it.
			draw_circle(tip - dir * 18.0, 22.0, Color(0.03, 0.04, 0.1, 0.75))
			var side := Vector2(-dir.y, dir.x)
			var pts := PackedVector2Array([tip, tip - dir * 22.0 + side * 12.0, tip - dir * 22.0 - side * 12.0])
			draw_colored_polygon(pts, col)
			var txt: String = it.text
			if font and txt != "":
				var size := 15
				var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
				var at := tip - dir * 52.0 - Vector2(w * 0.5, -5)
				at.x = clampf(at.x, 6.0, r.x - w - 6.0)
				at.y = clampf(at.y, 18.0, r.y - 6.0)
				draw_string_outline(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0, 0, 0, 0.8))
				draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col.lightened(0.3))

const O2_W := 420.0
const TIDE_H := 260.0


func _ready() -> void:
	layer = 10
	if ResourceLoader.exists(FONT):
		_font = load(FONT)
	# --- overlays (bottom-most) ---
	_danger = ColorRect.new()
	_danger.set_anchors_preset(Control.PRESET_FULL_RECT)
	_danger.color = Color(1, 0.1, 0.05, 0.0)
	_danger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_danger)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(0, 0, 0, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	_build_bank()
	_build_oxygen()
	_build_tide()
	_build_bottom()
	# --- room info ---
	_room = _label("", 13, Color(0.8, 0.85, 1, 0.8))
	_room.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 14)
	_room.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_room)
	# --- off-screen crewmate / ping arrows ---
	_pointers = PointerLayer.new()
	_pointers.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pointers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pointers.font = ThemeDB.fallback_font
	add_child(_pointers)
	# --- first-time tips ---
	_coach = PanelContainer.new()
	_coach.add_theme_stylebox_override("panel", UiTheme.box(Color(0.08, 0.07, 0.02, 0.9), UiTheme.GOLD, 14, 10))
	_coach.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 172)
	_coach.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_coach.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coach.visible = false
	add_child(_coach)
	_coach_label = _label("", 19, Color(1, 0.95, 0.8))
	_coach_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_coach_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_coach_label.custom_minimum_size = Vector2(560, 0)
	_coach.add_child(_coach_label)
	# --- toast ---
	_toast = _label("", 22, Color(1, 1, 1))
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 118)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_toast)
	_build_results()
	star_map = StarMap.new()
	add_child(star_map)
	station_panel = StationPanel.new()
	add_child(station_panel)
	vote_panel = VotePanel.new()
	add_child(vote_panel)
	_build_pause()
	_fade = ColorRect.new()
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)


## Esc menu. The game keeps running (it's online co-op): this only covers the screen.
func _build_pause() -> void:
	pause_panel = PanelContainer.new()
	pause_panel.visible = false
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	pause_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pause_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(pause_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.custom_minimum_size = Vector2(300, 0)
	pause_panel.add_child(vb)
	vb.add_child(UiTheme.title("MENU"))
	var note := _label("The game keeps running for your crewmate", 13, UiTheme.DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(note)
	for spec in [["Resume (Esc)", func(): pause_panel.visible = false],
			["Logbook (L)", func():
				pause_panel.visible = false
				logbook.toggle()],
			["Settings", func():
				pause_panel.visible = false
				settings_panel.open()],
			["Leave game", func(): menu_pressed.emit()]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(260, 44)
		b.pressed.connect(spec[1])
		vb.add_child(b)
	settings_panel = SettingsPanel.new()
	add_child(settings_panel)
	logbook = Logbook.new()
	add_child(logbook)
	# Achievement banner: drops in under the oxygen bar.
	_achieve = PanelContainer.new()
	_achieve.add_theme_stylebox_override("panel", UiTheme.box(Color(0.12, 0.08, 0.02, 0.95), UiTheme.GOLD, 12, 10))
	_achieve.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 250)
	_achieve.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_achieve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_achieve.visible = false
	add_child(_achieve)
	_achieve_label = _label("", 18, Color(1, 0.92, 0.6))
	_achieve_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_achieve.add_child(_achieve_label)


func toggle_pause() -> void:
	if settings_panel.visible:
		settings_panel.visible = false
		return
	if logbook.visible:
		logbook.visible = false
		return
	pause_panel.visible = not pause_panel.visible
	Audio.play("open" if pause_panel.visible else "close", -6.0)


func menu_open() -> bool:
	return pause_panel.visible or settings_panel.visible or logbook.visible


## "ACHIEVEMENT UNLOCKED" banner; several in a row are shown one after another.
func achievement(id: String) -> void:
	_achieve_queue.append(id)
	if _achieve_t <= 0.0:
		_next_achievement()


func _next_achievement() -> void:
	if _achieve_queue.is_empty():
		_achieve.visible = false
		return
	var id: String = _achieve_queue.pop_front()
	var a: Dictionary = Cosmetics.ACHIEVEMENTS.get(id, { "name": id, "desc": "" })
	var rewards := Cosmetics.rewards(id)
	_achieve_label.text = "ACHIEVEMENT UNLOCKED:  %s\n%s%s" % [a.name, a.desc,
		("\nNew at the Wardrobe: " + ", ".join(rewards)) if not rewards.is_empty() else ""]
	_achieve.visible = true
	_achieve.pivot_offset = _achieve.size * 0.5
	_achieve.scale = Vector2(0.6, 0.6)
	_achieve.modulate.a = 1.0
	_achieve.create_tween().tween_property(_achieve, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_achieve_t = 4.5
	Audio.play("achieve", -2.0)
	if logbook.visible:
		logbook.refresh()


## A first-time tip in a gold bubble under the phase banner.
func coach(text: String, seconds := 7.0) -> void:
	_coach_label.text = text
	_coach_t = seconds
	_coach.visible = true
	_coach.modulate.a = 0.0
	_coach.pivot_offset = _coach.size * 0.5
	_coach.scale = Vector2(0.85, 0.85)
	var tw := _coach.create_tween().set_parallel(true)
	tw.tween_property(_coach, "modulate:a", 1.0, 0.2)
	tw.tween_property(_coach, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Audio.play("tip", -10.0)


func coach_text() -> String:
	return _coach_label.text if _coach.visible else ""


func set_pointers(items: Array) -> void:
	_pointers.items = items
	_pointers.queue_redraw()


func _build_bank() -> void:
	var bank := _panel()
	bank.position = Vector2(16, 14)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	bank.add_child(vb)
	vb.add_child(_label("SHARED BANK", 14, Color(1, 0.85, 0.45)))
	for res in Planets.RESOURCES:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var icon := ColorRect.new()
		icon.custom_minimum_size = Vector2(18, 18)
		icon.color = Planets.RESOURCES[res].color
		icon.pivot_offset = Vector2(9, 9)
		row.add_child(icon)
		var l := _label("%s  0" % Planets.RESOURCES[res].name, 18)
		row.add_child(l)
		vb.add_child(row)
		_bank_rows[res] = l
		_bank_icons[res] = icon
	# Ship repair checklist (Earth, until the ship can fly).
	_repair_panel = _panel(false)
	_repair_panel.visible = false
	vb.add_child(_repair_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 2)
	_repair_panel.add_child(rv)
	rv.add_child(_label("SHIP REPAIR", 13, Color(0.5, 0.9, 1.0)))
	for part in Planets.SHIP_PARTS:
		var l := _label("", 14)
		rv.add_child(l)
		_repair_rows[part] = l


func _build_oxygen() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 12)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	var panel := _panel(false)
	box.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	panel.add_child(vb)
	_o2_label = _label("SHARED OXYGEN  100%", 14, Color(0.6, 0.95, 1.0))
	_o2_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_o2_label)
	_o2_back = ColorRect.new()
	_o2_back.custom_minimum_size = Vector2(O2_W, 22)
	_o2_back.color = Color(0.1, 0.15, 0.25, 0.9)
	vb.add_child(_o2_back)
	_o2_fill = ColorRect.new()
	_o2_fill.size = Vector2(O2_W, 22)
	_o2_fill.color = Color(0.3, 0.85, 1.0)
	_o2_back.add_child(_o2_fill)
	for i in range(1, 4):   # quarter ticks
		var tick := ColorRect.new()
		tick.color = Color(0, 0, 0, 0.35)
		tick.size = Vector2(2, 22)
		tick.position = Vector2(O2_W * i / 4.0, 0)
		_o2_back.add_child(tick)
	_phase = _label("", 18, Color(1, 1, 1))
	_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_phase)
	_risky_row = HBoxContainer.new()
	_risky_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_risky_row.add_theme_constant_override("separation", 6)
	box.add_child(_risky_row)


func _build_tide() -> void:
	var panel := _panel()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)
	var title := _label("EARTH", 14, Color(0.6, 0.85, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	_tide_back = ColorRect.new()
	_tide_back.custom_minimum_size = Vector2(46, TIDE_H)
	_tide_back.color = Color(0.1, 0.12, 0.2, 0.9)
	_tide_back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(_tide_back)
	_tide_fill = ColorRect.new()
	_tide_fill.color = Color(0.2, 0.55, 0.9)
	_tide_back.add_child(_tide_fill)
	_tide_pad_mark = ColorRect.new()
	_tide_pad_mark.color = Color(1, 0.8, 0.2)
	_tide_pad_mark.size = Vector2(46, 4)
	_tide_back.add_child(_tide_pad_mark)
	var pad_tag := _label("PAD", 11, Color(1, 0.8, 0.2))
	pad_tag.position = Vector2(-34, -8)
	_tide_pad_mark.add_child(pad_tag)
	_tide_you_mark = ColorRect.new()
	_tide_you_mark.color = Color(1, 1, 1)
	_tide_you_mark.size = Vector2(46, 3)
	_tide_back.add_child(_tide_you_mark)
	var you_tag := _label("YOU", 11, Color(1, 1, 1))
	you_tag.position = Vector2(-34, -8)
	_tide_you_mark.add_child(you_tag)
	_tide_label = _label("", 13, Color(1, 1, 1))
	_tide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tide_label.custom_minimum_size = Vector2(96, 0)
	vb.add_child(_tide_label)


func _build_bottom() -> void:
	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 16)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 6)
	add_child(bottom)
	_launch_box = VBoxContainer.new()
	_launch_box.visible = false
	_launch_box.add_theme_constant_override("separation", 4)
	bottom.add_child(_launch_box)
	_launch_label = _label("", 22, Color(1, 0.9, 0.4))
	_launch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_launch_box.add_child(_launch_label)
	var lb := ColorRect.new()
	lb.custom_minimum_size = Vector2(300, 10)
	lb.color = Color(0, 0, 0, 0.5)
	lb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_launch_box.add_child(lb)
	_launch_fill = ColorRect.new()
	_launch_fill.color = Color(1, 0.8, 0.2)
	_launch_fill.size = Vector2(0, 10)
	lb.add_child(_launch_fill)
	_hint = _label("", 17, Color(1, 1, 0.85))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(_hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(row)
	# Suit health
	var hp_panel := _panel(false)
	row.add_child(hp_panel)
	var hpv := HBoxContainer.new()
	hpv.add_theme_constant_override("separation", 8)
	hp_panel.add_child(hpv)
	_health_label = _label("SUIT", 14)
	hpv.add_child(_health_label)
	var hb := ColorRect.new()
	hb.custom_minimum_size = Vector2(110, 14)
	hb.color = Color(0.2, 0.05, 0.05, 0.9)
	hb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hpv.add_child(hb)
	_health_fill = ColorRect.new()
	_health_fill.color = Color(0.4, 1.0, 0.5)
	_health_fill.size = Vector2(110, 14)
	hb.add_child(_health_fill)
	# Backpack
	var pack_panel := _panel(false)
	row.add_child(pack_panel)
	var pv := HBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	pack_panel.add_child(pv)
	_pack_label = _label("Backpack 0/8", 14)
	pv.add_child(_pack_label)
	_pack_slots = HBoxContainer.new()
	_pack_slots.add_theme_constant_override("separation", 3)
	pv.add_child(_pack_slots)


func _build_results() -> void:
	_results = PanelContainer.new()
	_results.visible = false
	_results.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_results.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_results.grow_vertical = Control.GROW_DIRECTION_BOTH
	var sb := _box()
	sb.bg_color = Color(0.05, 0.04, 0.12, 0.92)
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 24
	sb.content_margin_bottom = 24
	_results.add_theme_stylebox_override("panel", sb)
	add_child(_results)
	_results_body = VBoxContainer.new()
	_results_body.add_theme_constant_override("separation", 10)
	_results_body.custom_minimum_size = Vector2(420, 0)
	_results.add_child(_results_body)


# ============================================================== updates

func _process(delta: float) -> void:
	_t += delta
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_danger.color.a = _danger_level * (0.10 + 0.08 * sin(_t * 6.0))
	_coach.modulate.a = 0.0 if (menu_open() or station_panel.visible or star_map.visible) else maxf(_coach.modulate.a, minf(1.0, _coach_t / 0.4))
	if _achieve_t > 0.0:
		_achieve_t -= delta
		if _achieve_t <= 0.5:
			_achieve.modulate.a = maxf(0.0, _achieve_t / 0.5)
		if _achieve_t <= 0.0:
			_next_achievement()
	if _coach_t > 0.0:
		_coach_t -= delta
		_coach.position.y = 172.0 + sin(_t * 3.0) * 3.0
		if _coach_t <= 0.4:
			_coach.modulate.a = maxf(0.0, _coach_t / 0.4)
		if _coach_t <= 0.0:
			_coach.visible = false
	if _flash.color.a > 0.0:
		_flash.color.a = maxf(0.0, _flash.color.a - delta * 0.8)


func set_bank(bank: Dictionary) -> void:
	var known := Planets.known_resources(Game.unlocked)
	for res in _bank_rows:
		var n := int(bank.get(res, 0))
		_bank_rows[res].text = "%s  %d" % [Planets.RESOURCES[res].name, n]
		if Game.planet == "umbra":
			_bank_rows[res].get_parent().visible = known.has(res)   # only factory items matter here
		else:
			_bank_rows[res].get_parent().visible = n > 0 or known.has(res)


## parts: id -> bool. Hidden once everything is repaired.
func set_repair(parts: Dictionary, show: bool) -> void:
	_repair_panel.visible = show
	if not show:
		return
	for part in _repair_rows:
		var info: Dictionary = Planets.SHIP_PARTS[part]
		var done: bool = parts.get(part, false)
		var cost := PlanetWorld.cost_text(info.cost).trim_prefix("Build: ")
		_repair_rows[part].text = ("[x] " + info.name) if done else ("[ ] %s  (%s)" % [info.name, cost])
		_repair_rows[part].add_theme_color_override("font_color", Color(0.6, 1.0, 0.6) if done else (Color(1, 1, 0.8) if Game.can_afford(info.cost) else Color(1, 1, 1, 0.75)))


func fade_to(alpha: float, duration: float) -> void:
	var tw := _fade.create_tween()
	tw.tween_property(_fade, "color:a", alpha, duration)


func set_fade(alpha: float) -> void:
	_fade.color.a = alpha


func pulse_bank(res: String) -> void:
	var icon: ColorRect = _bank_icons.get(res)
	if icon:
		var tw := icon.create_tween()
		icon.scale = Vector2.ONE * 1.6
		tw.tween_property(icon, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func set_pack(items: Array, capacity: int) -> void:
	_pack_label.text = "Backpack %d/%d" % [items.size(), capacity]
	_pack_label.add_theme_color_override("font_color", Color(1, 0.55, 0.45) if items.size() >= capacity else Color.WHITE)
	for c in _pack_slots.get_children():
		c.queue_free()
	for i in capacity:
		var slot := ColorRect.new()
		slot.custom_minimum_size = Vector2(16, 16) if capacity <= 12 else (Vector2(11, 16) if capacity <= 20 else Vector2(7, 16))
		slot.color = Planets.RESOURCES[items[i]].color if i < items.size() else Color(1, 1, 1, 0.12)
		_pack_slots.add_child(slot)


## Active risky tech as icons under the oxygen bar (same on both screens).
func set_risky(active: Dictionary, unstable := false) -> void:
	var key := str(active.keys()) + str(unstable)
	if key == _risky_key:
		return
	_risky_key = key
	for c in _risky_row.get_children():
		c.queue_free()
	if unstable:
		var u := _label("UNSTABLE ORBIT", 13, Color(0.75, 0.6, 1.0))
		u.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_risky_row.add_child(u)
	if active.is_empty():
		return
	var tag := _label("RISKY TECH", 12, Color(1, 0.55, 0.4))
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_risky_row.add_child(tag)
	for id in Upgrades.RISKY:
		if active.has(id):
			var b := StationPanel.make_badge(Upgrades.RISKY[id], 30)
			_risky_row.add_child(b)


func set_oxygen(pct: float, capacity := 100.0) -> void:
	_o2_fill.size.x = O2_W * clampf(pct / 100.0, 0.0, 1.0)
	var low := pct < 25.0
	_o2_fill.color = Color(1.0, 0.35, 0.3) if low else Color(0.3, 0.85, 1.0).lerp(Color(1.0, 0.85, 0.3), clampf((50.0 - pct) / 25.0, 0.0, 1.0))
	if low and pct > 0.0:
		_o2_fill.modulate.a = 0.6 + 0.4 * sin(_t * 10.0)
	else:
		_o2_fill.modulate.a = 1.0
	_o2_label.text = ("SHARED OXYGEN  %d%%" % roundi(pct) + ("  ·  TANK %d" % roundi(capacity) if absf(capacity - 100.0) > 0.5 else "")) if pct > 0.0 else "SHARED OXYGEN EMPTY - SUITS FAILING"


func set_phase(text: String, phase: int) -> void:
	_phase.text = text
	var colors := [Color(0.85, 0.9, 1.0), Color(0.7, 1.0, 0.7), Color(1.0, 0.85, 0.4), Color(1.0, 0.4, 0.3), Color(0.6, 1.0, 0.6), Color(1.0, 0.4, 0.3)]
	_phase.add_theme_color_override("font_color", colors[phase])
	_phase.scale = Vector2.ONE


## level/pad_level are in terrain levels; seconds_left -1 = not started, -2 = run over.
func set_tide(level: float, pad_level: int, you_level: int, seconds_left: float, gauge := 1, tile_in := -1.0, sea := 0.0, rate := 0.0) -> void:
	var top := float(pad_level) + 1.0
	var frac := clampf(level / top, 0.0, 1.0)
	_tide_fill.size = Vector2(46, TIDE_H * frac)
	_tide_fill.position = Vector2(0, TIDE_H * (1.0 - frac))
	_tide_pad_mark.position.y = TIDE_H * (1.0 - pad_level / top) - 2
	_tide_you_mark.visible = you_level >= 0
	_tide_you_mark.position.y = TIDE_H * (1.0 - clampf(you_level / top, 0.0, 1.0)) - 1
	var danger := level > pad_level - 1.3
	_tide_fill.color = Color(0.9, 0.3, 0.25) if danger else Color(liquid_color, 1.0)
	if seconds_left >= 0.0:
		var shown := seconds_left
		var approx := ""
		if gauge <= 0:
			# Basic gauge: rounded up to the next 15 s.
			shown = ceilf(seconds_left / 15.0) * 15.0
			approx = "~"
		_tide_label.text = "EARTH SEA\n+%.2f m\nfloods in\n%s%d:%02d" % [sea, approx, int(shown) / 60, int(shown) % 60]
		if gauge >= 3:
			_tide_label.text += "\n+%.2f m/min" % (rate * 60.0)
		if gauge >= 2 and tile_in >= 0.0 and you_level >= 0:
			_tide_label.text += "\nYour tile\n%d:%02d" % [int(tile_in) / 60, int(tile_in) % 60]
		_tide_label.add_theme_color_override("font_color", Color(1, 0.45, 0.35) if seconds_left < 120.0 else Color.WHITE)
	else:
		_tide_label.text = "EARTH SEA\n+%.2f m\nheld back" % sea
		_tide_label.add_theme_color_override("font_color", Color.WHITE)


func set_health(hp: float, respawn_in: float) -> void:
	_health_fill.size.x = 110.0 * clampf(hp / 100.0, 0.0, 1.0)
	_health_fill.color = Color(0.4, 1.0, 0.5) if hp > 40.0 else Color(1.0, 0.4, 0.3)
	_health_label.text = "SUIT" if respawn_in < 0.0 else "RESPAWN %d" % ceili(respawn_in)


func set_danger(level: float) -> void:
	_danger_level = level


func flash(c: Color) -> void:
	_flash.color = c


func set_launch(text: String, progress: float) -> void:
	_launch_box.visible = text != ""
	_launch_label.text = text
	_launch_fill.size.x = 300.0 * clampf(progress, 0.0, 1.0)


func set_room(code: String, crew: int) -> void:
	_room.text = "Room %s  ·  Crew %d\nWASD move · E launch / use · Q ping · L logbook · M star map · Esc menu" % [code if code != "" else "LAN", crew]


func update_hint(text: String) -> void:
	if _hint.text != text:
		_hint.text = text


func toast(text: String) -> void:
	_toast.text = text
	_toast_t = 3.0


func show_results(r: Dictionary, is_host: bool) -> void:
	for c in _results_body.get_children():
		c.queue_free()
	var success: bool = r.get("success", false)
	var title := _label("EXPEDITION SUCCESS" if success else "THE PAD FLOODED", 30, Color(0.6, 1.0, 0.6) if success else Color(1.0, 0.45, 0.35))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font:
		title.add_theme_font_override("font", _font)
	_results_body.add_child(title)
	var sub := _label("%s  ·  survived %d:%02d" % [r.get("planet", ""), int(r.get("time", 0)) / 60, int(r.get("time", 0)) % 60], 16, Color(0.8, 0.85, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_body.add_child(sub)
	_results_body.add_child(_result_line("Banked", r.get("collected", {}), Color(0.6, 1.0, 0.6)))
	_results_body.add_child(_result_line("Lost", r.get("lost", {}), Color(1.0, 0.55, 0.45)))
	if r.get("unstable", false):
		var best := _label("UNSTABLE ORBIT haul: %d   ·   best on this world: %d%s" % [int(r.get("haul", 0)), int(r.get("best", 0)),
			"   NEW RECORD!" if r.get("new_best", false) else ""], 16, Color(0.8, 0.7, 1.0))
		best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_results_body.add_child(best)
	var note := _label("Banked materials are always safe." if success else "Everything you were carrying sank. Your bank is safe.", 15, Color(1, 1, 0.85))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_body.add_child(note)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_results_body.add_child(buttons)
	if Game.ship_repaired():
		var map := Button.new()
		map.text = "Star map"
		map.custom_minimum_size = Vector2(150, 44)
		map.add_theme_font_size_override("font_size", 18)
		map.pressed.connect(func(): map_pressed.emit())
		buttons.add_child(map)
	if is_host:
		var next := Button.new()
		next.text = "Next expedition"
		next.custom_minimum_size = Vector2(200, 44)
		next.add_theme_font_size_override("font_size", 18)
		next.pressed.connect(func(): next_pressed.emit())
		buttons.add_child(next)
		next.grab_focus.call_deferred()
	else:
		buttons.add_child(_label("Waiting for the host to continue...", 15, Color(0.8, 0.85, 1.0)))
	_results.visible = true
	_results.scale = Vector2.ONE * 0.85
	_results.pivot_offset = _results.size / 2
	_results.create_tween().tween_property(_results, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK)


func hide_results() -> void:
	_results.visible = false


## End screen once the 12th shield segment is in place.
func show_completion(st: Dictionary, seconds: float) -> void:
	for c in _results_body.get_children():
		c.queue_free()
	var title := _label("THE SUN IS SHIELDED", 30, Color(1.0, 0.9, 0.5))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font:
		title.add_theme_font_override("font", _font)
	_results_body.add_child(title)
	var sub := _label("The sun is cooling. Earth's seas stopped rising at +%.2f m - lower is better." % float(st.get("sea", 0.0)), 16, Color(0.85, 0.9, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_body.add_child(sub)
	var t := int(seconds)
	var lines := [
		["Time taken", "%d:%02d" % [t / 60, t % 60]],
		["Expeditions", "%d  (%d launched, %d flooded)" % [int(st.get("expeditions", 0)), int(st.get("launches", 0)), int(st.get("floods", 0))]],
		["Materials banked", str(int(st.get("items", 0)))],
		["Times caught", str(int(st.get("caught", 0)))],
		["Upgrades bought", str(int(st.get("upgrades", 0)))],
		["Planets reached", str(int(st.get("planets", 1)))],
		["Earth's sea rose", "+%.2f m" % float(st.get("sea", 0.0))],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	for l in lines:
		grid.add_child(_label(l[0], 17, Color(0.7, 0.85, 1.0)))
		grid.add_child(_label(l[1], 17))
	var center := CenterContainer.new()
	center.add_child(grid)
	_results_body.add_child(center)
	var btn := Button.new()
	btn.text = "Keep playing"
	btn.custom_minimum_size = Vector2(200, 44)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(func():
		_results.visible = false
		keep_playing.emit())
	_results_body.add_child(btn)
	_results.visible = true
	_results.scale = Vector2.ONE * 0.85
	_results.pivot_offset = _results.size / 2
	_results.create_tween().tween_property(_results, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK)


func _result_line(title: String, items: Dictionary, color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_label(title, 18, color))
	var total := 0
	for r in Planets.RESOURCES:
		var n := int(items.get(r, 0))
		total += n
		if n > 0:
			var icon := ColorRect.new()
			icon.custom_minimum_size = Vector2(14, 14)
			icon.color = Planets.RESOURCES[r].color
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(icon)
			row.add_child(_label("%d %s" % [n, Planets.RESOURCES[r].name], 17))
	if total == 0:
		row.add_child(_label("nothing", 17, Color(1, 1, 1, 0.5)))
	return row


# ============================================================== helpers

func _panel(add := true) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box())
	if add:
		add_child(p)
	return p


func _box() -> StyleBoxFlat:
	var sb := UiTheme.box(Color(0.05, 0.06, 0.14, 0.74), UiTheme.BORDER, 10, 8)
	sb.shadow_size = 4
	return sb


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	if _font and size <= 14:
		l.add_theme_font_override("font", _font)
	return l
