class_name SettingsPanel
extends PanelContainer
## Volume, music, fullscreen/windowed, quality and tips. Used by the main menu
## and the in-game pause menu.

signal closed

var _master: HSlider
var _music: HSlider
var _full: CheckBox
var _quality: OptionButton
var _tips: CheckBox


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.custom_minimum_size = Vector2(420, 0)
	add_child(vb)
	vb.add_child(UiTheme.title("SETTINGS"))
	_master = _slider(vb, "Master volume", Settings.master_volume)
	_master.value_changed.connect(func(v):
		Settings.master_volume = v
		Settings.apply()
		Audio.play("click", -6.0))
	_music = _slider(vb, "Music", Settings.music_volume)
	_music.value_changed.connect(func(v):
		Settings.music_volume = v
		Settings.apply())
	_full = CheckBox.new()
	_full.text = "Fullscreen"
	_full.button_pressed = Settings.fullscreen
	_full.toggled.connect(func(on):
		Settings.fullscreen = on
		Settings.apply())
	vb.add_child(_full)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var ql := Label.new()
	ql.text = "Graphics quality"
	ql.custom_minimum_size = Vector2(170, 0)
	row.add_child(ql)
	_quality = OptionButton.new()
	_quality.add_item("High (shadows, ambient occlusion, glow)")
	_quality.add_item("Low (for older laptops)")
	_quality.selected = 0 if Settings.high() else 1
	_quality.item_selected.connect(func(i):
		Settings.quality = "high" if i == 0 else "low"
		Settings.apply())
	row.add_child(_quality)
	vb.add_child(row)
	_tips = CheckBox.new()
	_tips.text = "Show first-time tips"
	_tips.button_pressed = Settings.tips
	_tips.toggled.connect(func(on):
		Settings.tips = on
		Settings.apply())
	vb.add_child(_tips)
	var close := Button.new()
	close.text = "Done"
	close.custom_minimum_size = Vector2(160, 42)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func():
		visible = false
		closed.emit())
	vb.add_child(close)


func open() -> void:
	_master.set_value_no_signal(Settings.master_volume)
	_music.set_value_no_signal(Settings.music_volume)
	_full.set_pressed_no_signal(Settings.fullscreen)
	_quality.selected = 0 if Settings.high() else 1
	_tips.set_pressed_no_signal(Settings.tips)
	visible = true


func _slider(parent: Control, text: String, value: float) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(170, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(220, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	parent.add_child(row)
	return s
