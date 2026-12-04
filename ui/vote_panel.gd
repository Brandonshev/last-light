class_name VotePanel
extends PanelContainer
## Risky-tech vote, shown on BOTH screens. Installs only if every crew member
## presses Yes before the timer runs out; one No (or the timeout) cancels it.

signal cast(yes: bool)

const GREEN := Color(0.55, 1.0, 0.55)
const RED := Color(1.0, 0.5, 0.42)

var _title: Label
var _what: Label
var _benefit: Label
var _drawback: Label
var _cost: Label
var _crew: Label
var _bar: ColorRect
var _yes: Button
var _no: Button
var _ends := 0.0
var _total := Upgrades.VOTE_TIME


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 130)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.04, 0.04, 0.95)
	sb.set_corner_radius_all(12)
	sb.border_color = Color(1, 0.45, 0.3)
	sb.set_border_width_all(3)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)
	_title = _label("RISKY TECH VOTE", 22, Color(1, 0.8, 0.3))
	vb.add_child(_title)
	_what = _label("", 18)
	vb.add_child(_what)
	_benefit = _label("", 16, GREEN)
	vb.add_child(_benefit)
	_drawback = _label("", 16, RED)
	vb.add_child(_drawback)
	_cost = _label("", 14, Color(0.85, 0.85, 1.0))
	vb.add_child(_cost)
	var back := ColorRect.new()
	back.custom_minimum_size = Vector2(460, 8)
	back.color = Color(0, 0, 0, 0.5)
	vb.add_child(back)
	_bar = ColorRect.new()
	_bar.color = Color(1, 0.75, 0.3)
	_bar.size = Vector2(460, 8)
	back.add_child(_bar)
	_crew = _label("", 15, Color(0.9, 0.9, 1.0))
	vb.add_child(_crew)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	vb.add_child(row)
	_yes = Button.new()
	_yes.text = "Yes (Y)"
	_yes.custom_minimum_size = Vector2(150, 42)
	_yes.add_theme_color_override("font_color", GREEN)
	_yes.pressed.connect(func(): cast.emit(true))
	row.add_child(_yes)
	_no = Button.new()
	_no.text = "No (N)"
	_no.custom_minimum_size = Vector2(150, 42)
	_no.add_theme_color_override("font_color", RED)
	_no.pressed.connect(func(): cast.emit(false))
	row.add_child(_no)


## v: {id, action, by, by_name, votes: {id: bool}, ends_in}
func show_vote(v: Dictionary, my_id: int, players: Dictionary) -> void:
	var r: Dictionary = Upgrades.RISKY[v.id]
	var installing: bool = v.action == "install"
	_what.text = "%s wants to %s %s" % [v.by_name, "INSTALL" if installing else "REMOVE", r.name]
	_benefit.text = ("+ " if installing else "Lose: + ") + r.benefit
	_drawback.text = ("- " if installing else "Lose: - ") + r.drawback
	_cost.text = ("Costs " + StationPanel._cost(r.cost) + " from the bank") if installing else "Removal is free"
	var lines := []
	var votes: Dictionary = v.get("votes", {})
	var me_voted := false
	for id in players:
		var key := str(id)
		var state := "waiting..."
		if votes.has(key):
			state = "YES" if bool(votes[key]) else "NO"
			if int(id) == my_id:
				me_voted = true
		lines.append("%s: %s" % [players[id], state])
	_crew.text = "   ".join(lines) + "   - everyone must say Yes"
	_yes.disabled = me_voted
	_no.disabled = me_voted
	_ends = float(v.get("ends_in", Upgrades.VOTE_TIME))
	visible = true


func _process(delta: float) -> void:
	if not visible:
		return
	_ends = maxf(0.0, _ends - delta)
	_bar.size.x = 460.0 * _ends / _total
	_title.text = "RISKY TECH VOTE  -  %d s" % ceili(_ends)


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
