class_name Hud
extends CanvasLayer
## In-game HUD: shared bank (top-left), backpack (bottom-centre), context hint,
## room info (top-right) and toasts. Version label is drawn globally by Game.

const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"

var _bank_rows := {}         ## resource -> Label
var _bank_icons := {}        ## resource -> ColorRect
var _pack_label: Label
var _pack_slots: HBoxContainer
var _hint: Label
var _room: Label
var _toast: Label
var _toast_t := 0.0
var _font: Font


func _ready() -> void:
	layer = 10
	if ResourceLoader.exists(FONT):
		_font = load(FONT)
	# --- shared bank ---
	var bank := _panel(Vector2(16, 14))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	bank.add_child(vb)
	vb.add_child(_label("SHARED BANK", 15, Color(1, 0.85, 0.45)))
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
	# --- backpack ---
	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 18)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 6)
	add_child(bottom)
	_hint = _label("", 18, Color(1, 1, 0.85))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(_hint)
	var pack_panel := PanelContainer.new()
	pack_panel.add_theme_stylebox_override("panel", _box())
	pack_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bottom.add_child(pack_panel)
	var pv := HBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	pack_panel.add_child(pv)
	_pack_label = _label("Backpack 0/8", 16)
	pv.add_child(_pack_label)
	_pack_slots = HBoxContainer.new()
	_pack_slots.add_theme_constant_override("separation", 3)
	pv.add_child(_pack_slots)
	# --- room info ---
	_room = _label("", 15, Color(0.8, 0.85, 1, 0.85))
	_room.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_room.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_room.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_room)
	# --- toast ---
	_toast = _label("", 24, Color(1, 1, 1))
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 70)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_toast)


func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)


func set_bank(bank: Dictionary) -> void:
	for res in _bank_rows:
		_bank_rows[res].text = "%s  %d" % [Planets.RESOURCES[res].name, int(bank.get(res, 0))]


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
		slot.custom_minimum_size = Vector2(16, 16)
		slot.color = Planets.RESOURCES[items[i]].color if i < items.size() else Color(1, 1, 1, 0.12)
		_pack_slots.add_child(slot)


func set_room(code: String, crew: int) -> void:
	_room.text = "Room %s  ·  Crew %d\nWASD to move · Esc to leave" % [code if code != "" else "LAN", crew]


func update_hint(text: String) -> void:
	if _hint.text != text:
		_hint.text = text


func toast(text: String) -> void:
	_toast.text = text
	_toast_t = 3.0


func _panel(pos: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	p.add_theme_stylebox_override("panel", _box())
	add_child(p)
	return p


func _box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.14, 0.72)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	sb.border_color = Color(1, 0.8, 0.45, 0.35)
	sb.set_border_width_all(2)
	return sb


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	if _font and size <= 16:
		l.add_theme_font_override("font", _font)
	return l
