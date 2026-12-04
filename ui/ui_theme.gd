class_name UiTheme
## One look for every screen: deep-navy glass panels, warm sun-gold accents,
## cyan for "safe / shield" and red for danger. Installed on the root window,
## so menus, HUD, vote panels and results all share it.

const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"
const BG := Color(0.05, 0.06, 0.14, 0.9)
const BORDER := Color(1.0, 0.8, 0.45, 0.45)
const GOLD := Color(1.0, 0.8, 0.38)
const CYAN := Color(0.45, 0.9, 1.0)
const GREEN := Color(0.55, 1.0, 0.55)
const RED := Color(1.0, 0.5, 0.42)
const TEXT := Color(0.93, 0.95, 1.0)
const DIM := Color(0.75, 0.8, 1.0, 0.8)

static var _title_font: Font


static func title_font() -> Font:
	if _title_font == null and ResourceLoader.exists(FONT):
		_title_font = load(FONT)
	return _title_font


static func box(bg := BG, border := BORDER, radius := 12, margin := 14) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.content_margin_left = margin + 4
	sb.content_margin_right = margin + 4
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	sb.anti_aliasing = true
	return sb


static func _button_box(bg: Color, border: Color, shift := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(9)
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.border_width_bottom = 4 - shift
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 7 + shift
	sb.content_margin_bottom = 7 - shift
	sb.anti_aliasing = true
	return sb


static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 17
	# Buttons: chunky, with a pressable bottom lip.
	t.set_stylebox("normal", "Button", _button_box(Color(0.12, 0.15, 0.3), Color(0.45, 0.6, 1.0, 0.7)))
	t.set_stylebox("hover", "Button", _button_box(Color(0.18, 0.23, 0.44), GOLD))
	t.set_stylebox("pressed", "Button", _button_box(Color(0.25, 0.2, 0.1), GOLD, 2))
	t.set_stylebox("disabled", "Button", _button_box(Color(0.1, 0.1, 0.16, 0.8), Color(1, 1, 1, 0.12)))
	var focus := _button_box(Color(0, 0, 0, 0), CYAN)
	focus.draw_center = false
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color(1, 0.92, 0.7))
	t.set_color("font_pressed_color", "Button", GOLD)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))
	# Panels.
	t.set_stylebox("panel", "PanelContainer", box())
	t.set_stylebox("panel", "Panel", box())
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.04, 0.05, 0.1, 0.96), BORDER, 8, 8))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_color("font_color", "Label", TEXT)
	# Text entry.
	var le := box(Color(0.03, 0.04, 0.1, 0.9), Color(0.45, 0.6, 1.0, 0.5), 8, 8)
	le.shadow_size = 0
	t.set_stylebox("normal", "LineEdit", le)
	var lf := le.duplicate()
	lf.border_color = GOLD
	t.set_stylebox("focus", "LineEdit", lf)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.35))
	t.set_color("caret_color", "LineEdit", GOLD)
	# Sliders.
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.1, 0.12, 0.25)
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", track)
	var fill := track.duplicate()
	fill.bg_color = GOLD
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	# Check boxes / option buttons share the button look.
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(state, "OptionButton", t.get_stylebox(state, "Button"))
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_stylebox("panel", "PopupMenu", box(Color(0.06, 0.07, 0.16, 0.98), BORDER, 8, 6))
	return t


static func title(text: String, size := 26, color := GOLD) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if title_font():
		l.add_theme_font_override("font", title_font())
	return l
