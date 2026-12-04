class_name StationPanel
extends PanelContainer
## Earth base stations: Workshop (normal upgrades), Risky tech (voted trade-offs)
## and the Shield console. Buttons only ask the host; the host validates and pays.

signal buy(kind: String, id: String)            ## kind: "upgrade" | "shield"
signal vote_start(id: String, action: String)   ## action: "install" | "remove"
signal closed
signal look(kind: String, id: String)            ## wardrobe: "suit" | "hat"

const FONT := "res://assets/kenney/fonts/Kenney Future.ttf"
const GREEN := Color(0.55, 1.0, 0.55)
const RED := Color(1.0, 0.5, 0.42)

var station := ""
var _font: Font
var _body: VBoxContainer
var _title: Label


func _ready() -> void:
	visible = false
	if ResourceLoader.exists(FONT):
		_font = load(FONT)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	add_child(vb)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 28)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font:
		_title.add_theme_font_override("font", _font)
	vb.add_child(_title)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	vb.add_child(_body)
	var close := Button.new()
	close.text = "Close (E / Esc)"
	close.custom_minimum_size = Vector2(180, 38)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func(): closed.emit())
	vb.add_child(close)


func open(id: String) -> void:
	station = id
	visible = true


## vote: the active risky-tech vote (or {}), so buttons can be disabled meanwhile.
func refresh(vote: Dictionary) -> void:
	if not visible:
		return
	for c in _body.get_children():
		c.queue_free()
	var info: Dictionary = PlanetWorld.STATION_INFO.get(station, {})
	_title.text = info.get("title", "")
	_title.add_theme_color_override("font_color", info.get("color", Color.WHITE))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.04, 0.1, 0.95)
	sb.set_corner_radius_all(14)
	sb.border_color = Color(info.get("color", Color.WHITE), 0.6)
	sb.set_border_width_all(2)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	add_theme_stylebox_override("panel", sb)
	match station:
		"workshop": _workshop()
		"risky": _risky(vote)
		"shield": _shield()
		"wardrobe": _wardrobe()
		"drive": _drive()


## Umbra: the burnt-out Lumen Drive. Installing the parts frees the ship.
func _drive() -> void:
	if Game.moon == "escaped":
		var ok := _label("The Lumen Drive hums again. Press M for the star map.\nThe factory keeps everything you built: come back for more Sunseeds.", 16, GREEN)
		ok.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ok.custom_minimum_size = Vector2(560, 0)
		_body.add_child(ok)
		return
	var story := _label("The flare slagged the drive core. Nothing on the four worlds can rebuild it: it needs SUNSEEDS, cores of bottled starlight, and only a factory can make them.", 15, Color(0.85, 0.9, 1.0))
	story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	story.custom_minimum_size = Vector2(600, 0)
	_body.add_child(story)
	for item in FactoryData.DRIVE_COST:
		var need := int(FactoryData.DRIVE_COST[item])
		var have := int(Game.bank.get(item, 0))
		var row := _row()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var nm := _label(Planets.RESOURCES[item].name.capitalize(), 18)
		nm.custom_minimum_size = Vector2(160, 0)
		row.add_child(nm)
		row.add_child(_label("%d / %d" % [mini(have, need), need], 18, GREEN if have >= need else RED))
		_body.add_child(row)
	var chain := _label("Sunseed = 2 prism + 1 lens + 1 frame (Synthesizer)   ·   Prism = 3 lumen (Refinery)", 13, Color(1, 1, 1, 0.55))
	chain.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(chain)
	var b := _button("Rebuild the Lumen Drive")
	b.custom_minimum_size = Vector2(260, 44)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.disabled = not Game.can_afford(FactoryData.DRIVE_COST)
	b.pressed.connect(func(): buy.emit("drive", "drive"))
	_body.add_child(b)


func _workshop() -> void:
	_body.add_child(_label("Permanent upgrades, paid from the shared bank.", 15, Color(0.85, 0.9, 1.0)))
	for id in Upgrades.NORMAL:
		var u: Dictionary = Upgrades.NORMAL[id]
		var lvl := Upgrades.level(id)
		var row := _row()
		var name_box := VBoxContainer.new()
		name_box.custom_minimum_size = Vector2(250, 0)
		name_box.add_child(_label("%s  %s" % [u.name, _pips(lvl)], 18))
		name_box.add_child(_label(u.desc[lvl] if lvl < Upgrades.MAX_LEVEL else "Maxed out", 13, GREEN if lvl < Upgrades.MAX_LEVEL else Color(1, 1, 1, 0.5)))
		row.add_child(name_box)
		var cost := Upgrades.next_cost(id)
		var cost_l := _label(_cost(cost) if not cost.is_empty() else "-", 14, GREEN if Game.can_afford(cost) else RED)
		cost_l.custom_minimum_size = Vector2(200, 0)
		row.add_child(cost_l)
		var b := _button("Buy" if not cost.is_empty() else "Max")
		b.disabled = cost.is_empty() or not Game.can_afford(cost)
		b.pressed.connect(func(): buy.emit("upgrade", id))
		row.add_child(b)
		_body.add_child(row)


func _risky(vote: Dictionary) -> void:
	var warn := _label("RISKY TECH: every gain has a price. Both crew must vote YES within 20 seconds.", 15, Color(1, 0.85, 0.35))
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warn.custom_minimum_size = Vector2(640, 0)
	_body.add_child(warn)
	for id in Upgrades.RISKY:
		var r: Dictionary = Upgrades.RISKY[id]
		var on := Upgrades.has(id)
		var row := _row()
		var badge := _badge(r)
		row.add_child(badge)
		var box := VBoxContainer.new()
		box.custom_minimum_size = Vector2(300, 0)
		box.add_child(_label(r.name + ("   [INSTALLED]" if on else ""), 18, Color(1, 1, 0.8) if on else Color.WHITE))
		box.add_child(_label("+ " + r.benefit, 14, GREEN))
		box.add_child(_label("- " + r.drawback, 14, RED))
		row.add_child(box)
		var cost_l := _label("Free to remove" if on else _cost(r.cost), 14, GREEN if on or Game.can_afford(r.cost) else RED)
		cost_l.custom_minimum_size = Vector2(150, 0)
		row.add_child(cost_l)
		var b := _button("Vote to remove" if on else "Vote to install")
		b.custom_minimum_size = Vector2(160, 40)
		b.disabled = not vote.is_empty() or (not on and not Game.can_afford(r.cost))
		b.pressed.connect(func(): vote_start.emit(id, "remove" if on else "install"))
		row.add_child(b)
		_body.add_child(row)
	if not vote.is_empty():
		_body.add_child(_label("A vote is in progress...", 15, Color(1, 0.85, 0.35)))


func _shield() -> void:
	var n := Game.shield
	_body.add_child(_label("Build the shield around the swollen sun. Every segment calms it.", 15, Color(0.85, 0.9, 1.0)))
	var big := _label("%d / %d segments" % [n, Upgrades.SHIELD_SEGMENTS], 26, Color(0.5, 0.95, 1.0))
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _font:
		big.add_theme_font_override("font", _font)
	_body.add_child(big)
	var pips := HBoxContainer.new()
	pips.alignment = BoxContainer.ALIGNMENT_CENTER
	pips.add_theme_constant_override("separation", 5)
	for i in Upgrades.SHIELD_SEGMENTS:
		var r := ColorRect.new()
		r.custom_minimum_size = Vector2(30, 16)
		r.color = Color(0.45, 0.95, 1.0) if i < n else Color(1, 1, 1, 0.12)
		pips.add_child(r)
	_body.add_child(pips)
	if n >= Upgrades.SHIELD_SEGMENTS:
		var done := _label("The shield is complete. The sun is calm.", 18, GREEN)
		done.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_body.add_child(done)
		_unstable()
		return
	var cost := Upgrades.shield_cost()
	var row := _row()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_label("Segment %d:" % (n + 1), 18))
	row.add_child(_label(_cost(cost), 17, GREEN if Game.can_afford(cost) else RED))
	var b := _button("Build segment")
	b.custom_minimum_size = Vector2(170, 42)
	b.disabled = not Game.can_afford(cost)
	b.pressed.connect(func(): buy.emit("shield", "segment"))
	row.add_child(b)
	_body.add_child(row)
	if n + 1 < Upgrades.SHIELD_SEGMENTS:
		_body.add_child(_label("Next after that: " + _cost(Upgrades.SHIELD[n + 1]), 13, Color(1, 1, 1, 0.55)))
	if cost.has("sunseed") and int(Game.bank.get("sunseed", 0)) < int(cost.sunseed):
		var hint := _label("SUNSEEDS can't be found on any world: they have to be MADE. " +
			("Your factory on Umbra makes them - fly back and run a shift." if Game.moon == "escaped" else "Nobody knows how... yet. Head out past Mire."), 13, Color(1.0, 0.8, 0.35))
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size = Vector2(560, 0)
		_body.add_child(hint)


## Post-game: chase hauls in faster, richer "Unstable orbit" expeditions.
func _unstable() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_body.add_child(box)
	var head := _label("UNSTABLE ORBIT  -  %s" % ("ENGAGED" if Game.unstable else "off"), 20, Color(0.75, 0.6, 1.0))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	box.add_child(_label("+ Nodes yield double   - Tides rise 50% faster   Best hauls go in the Logbook", 14, Color(0.85, 0.85, 1.0)))
	var b := _button("Return to a stable orbit" if Game.unstable else "Engage unstable orbit")
	b.custom_minimum_size = Vector2(260, 42)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func(): buy.emit("unstable", "toggle"))
	box.add_child(b)


## Wardrobe: pick a suit colour and a hat. Locked items show what earns them.
func _wardrobe() -> void:
	var mine: Dictionary = Game.looks.get(Net.my_id, {})
	_body.add_child(_label("Your look is saved on this computer and shown to your crewmate. Earn more through achievements (L: Logbook).", 14, Color(0.85, 0.9, 1.0)))
	_body.add_child(_label("SUIT", 16, UiTheme.GOLD))
	var suits := HBoxContainer.new()
	suits.add_theme_constant_override("separation", 8)
	_body.add_child(suits)
	for id in Cosmetics.SUITS:
		var info: Dictionary = Cosmetics.SUITS[id]
		var open := Cosmetics.is_unlocked("suit", id)
		var b := Button.new()
		b.custom_minimum_size = Vector2(104, 64)
		b.text = info.name if open else "Locked"
		b.add_theme_font_size_override("font_size", 13)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(info.color, 0.9 if open else 0.2)
		sb.set_corner_radius_all(8)
		sb.border_color = Color.WHITE if mine.get("suit", "") == id else Color(0, 0, 0, 0.4)
		sb.set_border_width_all(4 if mine.get("suit", "") == id else 2)
		for st in ["normal", "hover", "pressed", "disabled"]:
			b.add_theme_stylebox_override(st, sb)
		b.add_theme_color_override("font_color", Color(0.08, 0.06, 0.1))
		b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.55))
		b.disabled = not open
		b.tooltip_text = info.name if open else "Unlock: %s - %s" % [Cosmetics.ACHIEVEMENTS[info.unlock].name, Cosmetics.ACHIEVEMENTS[info.unlock].desc]
		b.pressed.connect(func(): look.emit("suit", id))
		suits.add_child(b)
	_body.add_child(_label("HAT", 16, UiTheme.GOLD))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for id in Cosmetics.HATS:
		var info: Dictionary = Cosmetics.HATS[id]
		var open := Cosmetics.is_unlocked("hat", id)
		var b := Button.new()
		b.custom_minimum_size = Vector2(160, 52)
		b.add_theme_font_size_override("font_size", 14)
		if open:
			b.text = ("> " if mine.get("hat", "none") == id else "") + info.name
		else:
			b.text = "Locked: %s" % Cosmetics.ACHIEVEMENTS[info.unlock].name
		b.disabled = not open
		b.tooltip_text = info.name if open else "%s  -  unlock: %s" % [info.name, Cosmetics.ACHIEVEMENTS[info.unlock].desc]
		b.pressed.connect(func(): look.emit("hat", id))
		grid.add_child(b)
	var c := Cosmetics.unlock_counts()
	_body.add_child(_label("%d of %d cosmetics earned. Hover a locked item to see how to earn it." % [c.x, c.y], 13, Color(1, 1, 1, 0.6)))


# ------------------------------------------------------------------ helpers

static func _cost(c: Dictionary) -> String:
	return PlanetWorld.cost_text(c).trim_prefix("Build: ")


func _pips(lvl: int) -> String:
	var s := ""
	for i in Upgrades.MAX_LEVEL:
		s += "[#]" if i < lvl else "[ ]"
	return s


## Square icon with initials, used here and on the HUD.
static func make_badge(r: Dictionary, size := 34) -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(r.color, 0.9)
	sb.set_corner_radius_all(6)
	sb.border_color = Color(1, 0.3, 0.25)
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(size, size)
	var l := Label.new()
	l.text = r.icon
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", int(size * 0.42))
	l.add_theme_color_override("font_color", Color(0.1, 0.05, 0.05))
	p.add_child(l)
	p.tooltip_text = "%s\n+ %s\n- %s" % [r.name, r.benefit, r.drawback]
	return p


func _badge(r: Dictionary) -> Control:
	return make_badge(r, 40)


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	return row


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(110, 40)
	b.add_theme_font_size_override("font_size", 16)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b
