class_name Logbook
extends PanelContainer
## Completion tracker (L). The game ends at 12 shield segments; 100% is extra:
## shield, upgrades, worlds, achievements and cosmetics, plus Unstable orbit hauls.

var _body: VBoxContainer


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	add_child(vb)
	vb.add_child(UiTheme.title("CREW LOGBOOK", 28))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	vb.add_child(_body)
	var close := Button.new()
	close.text = "Close (L / Esc)"
	close.custom_minimum_size = Vector2(180, 40)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func(): visible = false)
	vb.add_child(close)


func toggle() -> void:
	if visible:
		visible = false
		return
	refresh()
	visible = true
	Audio.play("open", -6.0)


func refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var pct := Game.completion_percent()
	var big := UiTheme.title("%d%% complete" % floori(pct), 34, UiTheme.CYAN if pct < 100.0 else UiTheme.GOLD)
	_body.add_child(big)
	var sub := _label("The story ends with the shield. 100% is for the completionists." if not Game.completed
		else "Shield complete in %s. Now chase 100%%." % _clock(Game.completion_time), 14, UiTheme.DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(sub)
	# Category bars.
	for row in Game.completion_breakdown():
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var name := _label(row[0], 15)
		name.custom_minimum_size = Vector2(200, 0)
		h.add_child(name)
		var back := ColorRect.new()
		back.custom_minimum_size = Vector2(300, 12)
		back.color = Color(1, 1, 1, 0.1)
		back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var fill := ColorRect.new()
		var f := clampf(float(row[1]) / float(row[2]), 0.0, 1.0)
		fill.size = Vector2(300.0 * f, 12)
		fill.color = UiTheme.GOLD if f >= 1.0 else UiTheme.CYAN
		back.add_child(fill)
		h.add_child(back)
		h.add_child(_label("%d / %d" % [row[1], row[2]], 15, UiTheme.GOLD if f >= 1.0 else UiTheme.TEXT))
		_body.add_child(h)
	_body.add_child(HSeparator.new())
	# Achievements, two columns.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 4)
	_body.add_child(grid)
	for id in Cosmetics.ACHIEVEMENTS:
		var a: Dictionary = Cosmetics.ACHIEVEMENTS[id]
		var got: bool = Game.achievements.has(id)
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		cell.custom_minimum_size = Vector2(330, 0)
		cell.add_child(_label(("[x] " if got else "[ ] ") + a.name, 15, UiTheme.GREEN if got else UiTheme.TEXT))
		var d := _label("%s  ->  %s" % [a.desc, ", ".join(Cosmetics.rewards(id))], 12, Color(1, 1, 1, 0.75 if got else 0.5))
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(330, 0)
		cell.add_child(d)
		grid.add_child(cell)
	if Game.completed:
		_body.add_child(HSeparator.new())
		var line := "UNSTABLE ORBIT best hauls:   "
		var parts := []
		for p in Planets.ORDER:
			parts.append("%s %d" % [Planets.get_def(p).display_name, int(Game.best_haul.get(p, 0))])
		_body.add_child(_label(line + "   ".join(parts) + ("   (engaged)" if Game.unstable else "   (engage it at the Shield Console)"), 14, Color(0.8, 0.7, 1.0)))


func _clock(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]


func _label(text: String, size: int, color := UiTheme.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
