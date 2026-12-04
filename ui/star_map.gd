class_name StarMap
extends PanelContainer
## Destination picker. One player proposes a planet, the other must confirm.
## Locked planets show the ship upgrade they cost; the host pays it from the bank.

signal propose(planet_id: String)
signal vote(yes: bool)
signal closed

const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"

var _font: Font
var _cards: HBoxContainer
var _status: Label
var _vote_row: HBoxContainer
var _yes: Button
var _no: Button
var _cancel: Button


func _ready() -> void:
	visible = false
	if ResourceLoader.exists(FONT):
		_font = load(FONT)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.09, 0.94)
	sb.set_corner_radius_all(14)
	sb.border_color = Color(0.5, 0.8, 1.0, 0.5)
	sb.set_border_width_all(2)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	add_child(vb)
	var title := _label("STAR MAP", 30, Color(0.7, 0.9, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font:
		title.add_theme_font_override("font", _font)
	vb.add_child(title)
	var sub := _label("Pick a destination. Your crewmate must confirm before the ship flies.", 15, Color(0.8, 0.85, 1.0))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	_cards = HBoxContainer.new()
	_cards.add_theme_constant_override("separation", 12)
	vb.add_child(_cards)
	_status = _label("", 18, Color(1, 0.9, 0.5))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(600, 0)
	vb.add_child(_status)
	_vote_row = HBoxContainer.new()
	_vote_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_vote_row.add_theme_constant_override("separation", 14)
	vb.add_child(_vote_row)
	_yes = _button("Confirm (Y)", Color(0.5, 1.0, 0.6))
	_yes.pressed.connect(func(): vote.emit(true))
	_vote_row.add_child(_yes)
	_no = _button("Decline (N)", Color(1.0, 0.6, 0.5))
	_no.pressed.connect(func(): vote.emit(false))
	_vote_row.add_child(_no)
	_cancel = _button("Cancel proposal", Color(1.0, 0.8, 0.6))
	_cancel.pressed.connect(func(): vote.emit(false))
	_vote_row.add_child(_cancel)
	var close := _button("Close (M)", Color(0.85, 0.85, 0.9))
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func(): closed.emit())
	vb.add_child(close)


## proposal: {} or {planet, by, by_name, cost}
func refresh(current: String, unlocked: Array, proposal: Dictionary, my_id: int, blocked_reason: String) -> void:
	for c in _cards.get_children():
		c.queue_free()
	var order: Array = Planets.ORDER.duplicate()
	if Game.moon == "escaped":
		order.append("umbra")    # the factory moon stays on the map once you've escaped it
	for i in order.size():
		var id: String = order[i]
		_cards.add_child(_card(id, i, current, unlocked, proposal, blocked_reason))
	var has_prop := not proposal.is_empty()
	var mine := has_prop and int(proposal.by) == my_id
	_yes.visible = has_prop and not mine
	_no.visible = has_prop and not mine
	_cancel.visible = mine
	if has_prop:
		var dest: String = Planets.info(proposal.planet).display_name
		var cost: Dictionary = proposal.get("cost", {})
		var pay := (" The ship upgrade costs %s from the bank." % PlanetWorld.cost_text(cost).trim_prefix("Build: ")) if not cost.is_empty() else ""
		if mine:
			_status.text = "Course to %s proposed.%s Waiting for your crewmate to confirm..." % [dest, pay]
		else:
			_status.text = "%s wants to fly to %s.%s Confirm?" % [proposal.by_name, dest, pay]
	elif blocked_reason != "":
		_status.text = blocked_reason
	else:
		_status.text = ""


func _card(id: String, index: int, current: String, unlocked: Array, proposal: Dictionary, blocked: String) -> Control:
	var d := Planets.info(id)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	var here := id == current
	var proposed: bool = not proposal.is_empty() and proposal.planet == id
	sb.bg_color = Color(0.08, 0.08, 0.16, 0.95)
	sb.set_corner_radius_all(10)
	sb.border_color = Color(1, 0.85, 0.3) if proposed else (d.map_color if here else Color(1, 1, 1, 0.15))
	sb.set_border_width_all(3 if proposed or here else 1)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(196, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)
	var orb := PlanetOrb.new()
	orb.def = d
	orb.custom_minimum_size = Vector2(170, 92)
	orb.locked = not unlocked.has(id)
	vb.add_child(orb)
	var name := _label(d.display_name.to_upper(), 20, d.map_color.lightened(0.3))
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font:
		name.add_theme_font_override("font", _font)
	vb.add_child(name)
	var blurb := _label(d.blurb, 13, Color(0.85, 0.88, 1.0))
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(172, 54)
	vb.add_child(blurb)
	var tide := _label("Tide: %d:%02d to flood" % [int(d.tide_duration) / 60, int(d.tide_duration) % 60], 13, Color(0.6, 0.85, 1.0))
	vb.add_child(tide)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 38)
	btn.add_theme_font_size_override("font_size", 14)
	var is_unlocked := unlocked.has(id)
	var prev_open := index == 0 or unlocked.has(Planets.ORDER[index - 1])
	if here:
		btn.text = "You are here"
		btn.disabled = true
	elif is_unlocked:
		btn.text = "Set course"
		btn.disabled = blocked != "" or not proposal.is_empty()
	elif not prev_open:
		btn.text = "Locked"
		btn.disabled = true
		vb.add_child(_label("Unlock %s first" % Planets.info(Planets.ORDER[index - 1]).display_name, 12, Color(1, 1, 1, 0.5)))
	else:
		var afford := Game.can_afford(d.unlock_cost)
		btn.text = "Upgrade ship & fly"
		btn.disabled = not afford or blocked != "" or not proposal.is_empty()
		vb.add_child(_label("Upgrade: " + PlanetWorld.cost_text(d.unlock_cost).trim_prefix("Build: "), 12,
			Color(0.6, 1.0, 0.6) if afford else Color(1.0, 0.65, 0.55)))
	btn.pressed.connect(func(): propose.emit(id))
	vb.add_child(btn)
	return panel


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(170, 40)
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", color)
	return b


## Little planet drawing: a disc in the planet's colours with its liquid band.
class PlanetOrb extends Control:
	var def: PlanetDef
	var locked := false

	func _draw() -> void:
		var c := size / 2.0
		var r := minf(size.x, size.y) * 0.42
		var col := def.map_color
		if locked:
			col = col.lerp(Color(0.25, 0.25, 0.3), 0.6)
		draw_circle(c, r + 6, Color(col, 0.15))
		draw_circle(c, r, col.darkened(0.35))
		draw_circle(c + Vector2(-r * 0.2, -r * 0.2), r * 0.75, col)
		draw_circle(c + Vector2(-r * 0.35, -r * 0.35), r * 0.3, col.lightened(0.35))
		var liquid := def.liquid_color
		if locked:
			liquid = liquid.lerp(Color(0.3, 0.3, 0.35), 0.6)
		draw_arc(c, r * 1.25, deg_to_rad(200), deg_to_rad(340), 32, Color(liquid, 0.9), 3.0)
		if locked:
			draw_string(get_theme_default_font(), c + Vector2(-26, 6), "LOCKED", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.8))
