extends Control
## Main menu + lobby. Host creates a relay room (and listens on LAN);
## Join takes a 4-letter room code or an IP address.

const TITLE_FONT := "res://assets/kenney/fonts/Kenney Future.ttf"

@onready var _main: Control = $Main
@onready var _lobby: Control = $Lobby
@onready var _name: LineEdit = $Main/NameEdit
@onready var _code: LineEdit = $Main/JoinRow/CodeEdit
@onready var _status: Label = $Main/Status
@onready var _host_btn: Button = $Main/HostButton
@onready var _join_btn: Button = $Main/JoinRow/JoinButton
@onready var _code_caption: Label = $Lobby/CodeCaption
@onready var _code_label: Label = $Lobby/CodeLabel
@onready var _lan_label: Label = $Lobby/LanLabel
@onready var _players_label: Label = $Lobby/PlayersLabel
@onready var _start_btn: Button = $Lobby/StartButton
@onready var _waiting: Label = $Lobby/WaitingLabel
var _continue_btn: Button
var _save_label: Label
var _settings: SettingsPanel


## Menu backdrop: a swollen, throbbing sun rising out of a dark sea, under stars.
class Backdrop extends Control:
	var _t := 0.0
	var _stars := []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in 120:
			_stars.append([Vector2(rng.randf(), rng.randf() * 0.7), rng.randf_range(0.6, 1.8), rng.randf() * TAU])

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var r := size
		draw_rect(Rect2(Vector2.ZERO, r), Color(0.04, 0.035, 0.09))
		# Warm haze toward the horizon.
		for i in 12:
			var f := float(i) / 12.0
			draw_rect(Rect2(0, r.y * (0.45 + f * 0.55), r.x, r.y * 0.05 + 2), Color(0.55, 0.16, 0.08, 0.05 + f * 0.05))
		for st in _stars:
			var a: float = 0.35 + 0.35 * sin(_t * 1.3 + st[2])
			draw_circle(Vector2(st[0].x * r.x, st[0].y * r.y), st[1], Color(1, 0.95, 0.85, a))
		var centre := Vector2(r.x * 0.5, r.y * 1.02)
		var base := r.y * 0.36
		var throb := 1.0 + 0.015 * sin(_t * 2.2)
		for i in range(8, 0, -1):
			var k := float(i) / 8.0
			draw_circle(centre, base * throb * (1.0 + k * 0.55), Color(1.0, 0.35 + 0.1 * (1.0 - k), 0.1, 0.05))
		draw_circle(centre, base * throb, Color(1.0, 0.45, 0.12))
		draw_circle(centre, base * throb * 0.82, Color(1.0, 0.6, 0.22))
		draw_circle(centre, base * throb * 0.6, Color(1.0, 0.75, 0.4))
		# The sea, with light streaks.
		var sea_y := r.y * 0.86
		draw_rect(Rect2(0, sea_y, r.x, r.y - sea_y), Color(0.06, 0.08, 0.2))
		for i in 7:
			var y := sea_y + 8.0 + i * 11.0
			var w := (220.0 - i * 22.0) * (1.0 + 0.08 * sin(_t * 1.7 + i))
			draw_line(Vector2(r.x * 0.5 - w, y), Vector2(r.x * 0.5 + w, y), Color(1.0, 0.6, 0.3, 0.5 - i * 0.06), 3.0)


func _ready() -> void:
	if ResourceLoader.exists(TITLE_FONT):
		$Header/Title.add_theme_font_override("font", load(TITLE_FONT))
		_code_label.add_theme_font_override("font", load(TITLE_FONT))
	# First time: the mission-control briefing plays before hosting / joining.
	_host_btn.pressed.connect(func(): _brief_then(_on_host))
	_join_btn.pressed.connect(func(): _brief_then(_on_join))
	_code.text_submitted.connect(func(_t): _brief_then(_on_join))
	_code.text_changed.connect(_on_code_changed)
	$Main/QuitButton.pressed.connect(func(): get_tree().quit())
	_start_btn.pressed.connect(_on_start)
	# Host choice: continue the saved world or start fresh.
	_continue_btn = Button.new()
	_continue_btn.text = "Continue"
	_continue_btn.custom_minimum_size = _start_btn.custom_minimum_size
	_continue_btn.visible = false
	_continue_btn.pressed.connect(_on_continue)
	_lobby.add_child(_continue_btn)
	_lobby.move_child(_continue_btn, _start_btn.get_index())
	_save_label = Label.new()
	_save_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_label.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	_save_label.visible = false
	_lobby.add_child(_save_label)
	_lobby.move_child(_save_label, _continue_btn.get_index() + 1)
	$Lobby/LeaveButton.pressed.connect(_on_leave)
	# Backdrop replaces the old flat colour blocks.
	$Background.visible = false
	$Sun.visible = false
	var bd := Backdrop.new()
	bd.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bd)
	move_child(bd, 0)
	# Title logo: the app icon emblem beside the wordmark.
	var title: Label = $Header/Title
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	$Header.add_child(row)
	$Header.move_child(row, title.get_index())
	var emblem := TextureRect.new()
	emblem.texture = load("res://assets/branding/icon_128.png")
	emblem.custom_minimum_size = Vector2(84, 84)
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title.reparent(row)
	row.add_child(emblem)
	row.move_child(emblem, 0)
	title.text = "LAST LIGHT"
	var pitch := Label.new()
	pitch.text = "Online co-op for 2  ·  harvest dying worlds  ·  race the rising sea  ·  shield the sun"
	pitch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pitch.add_theme_font_size_override("font_size", 16)
	pitch.add_theme_color_override("font_color", Color(1, 0.85, 0.6, 0.85))
	$Header.add_child(pitch)
	# Settings: volume, fullscreen, quality, tips.
	var sb := Button.new()
	sb.text = "Settings"
	sb.custom_minimum_size = $Main/QuitButton.custom_minimum_size
	sb.add_theme_font_size_override("font_size", 22)
	$Main.add_child(sb)
	$Main.move_child(sb, $Main/QuitButton.get_index())
	var how := Button.new()
	how.text = "How to play"
	how.custom_minimum_size = sb.custom_minimum_size
	how.add_theme_font_size_override("font_size", 22)
	how.pressed.connect(func(): _brief_then(func(): _host_btn.grab_focus(), true))
	$Main.add_child(how)
	$Main.move_child(how, sb.get_index())
	_settings = SettingsPanel.new()
	add_child(_settings)
	sb.pressed.connect(_settings.open)
	Audio.set_music("calm")
	Audio.set_siren(false)

	Net.room_ready.connect(_on_room_ready)
	Net.joined_room.connect(_on_joined)
	Net.connection_failed.connect(_on_failed)
	Net.disconnected.connect(_on_failed)
	Net.peer_joined.connect(func(_id, _n): _refresh_players())
	Net.peer_left.connect(func(_id, _n): _refresh_players())
	Net.message.connect(_on_message)

	_status.text = Game.menu_message
	Game.menu_message = ""
	_show_main()
	_host_btn.grab_focus()


func _brief_then(then: Callable, force := false) -> void:
	if Settings.briefed and not force:
		then.call()
		return
	var b := Briefing.new()
	add_child(b)
	b.finished.connect(func():
		Settings.briefed = true
		Settings.save()
		then.call())


func _show_main() -> void:
	_main.visible = true
	_lobby.visible = false
	_set_busy(false)


func _set_busy(busy: bool) -> void:
	_host_btn.disabled = busy
	_join_btn.disabled = busy


func _player_name(fallback: String) -> String:
	var n := _name.text.strip_edges()
	return n if n != "" else fallback


func _on_code_changed(t: String) -> void:
	# Codes are upper-case letters; leave IPs alone.
	if not Net.looks_like_address(t) and t != t.to_upper():
		var caret := _code.caret_column
		_code.text = t.to_upper()
		_code.caret_column = caret


func _on_host() -> void:
	_status.text = "Creating a room..."
	_set_busy(true)
	Net.host_game(_player_name("Player 1"))


func _on_join() -> void:
	var target := _code.text.strip_edges()
	if target == "":
		_status.text = "Type the 4-letter room code from the host (or their IP for LAN)."
		return
	if not Net.looks_like_address(target) and not Net.is_valid_code(target.to_upper()):
		_status.text = "Room codes are exactly 4 letters, like KRTV."
		return
	_status.text = "Joining..."
	_set_busy(true)
	Net.join_game(target, _player_name("Player 2"))


func _on_room_ready(code: String) -> void:
	_main.visible = false
	_lobby.visible = true
	_start_btn.visible = true
	_waiting.visible = false
	var has_save := Game.has_save()
	_continue_btn.visible = has_save
	_save_label.visible = has_save
	_save_label.text = Game.save_summary()
	_start_btn.text = "New game" if has_save else "Start"
	if has_save:
		_continue_btn.grab_focus()
	var lan := ", ".join(Net.lan_addresses)
	if code != "":
		_code_caption.text = "ROOM CODE - share it with your crewmate"
		_code_label.text = code
		_lan_label.text = "Same network? They can also join with IP: %s" % lan if lan != "" else ""
	else:
		_code_caption.text = "Online server unreachable - LAN only"
		_code_label.text = "LAN"
		_lan_label.text = "Your crewmate joins with IP: %s" % (lan if lan != "" else "127.0.0.1")
	_refresh_players()


func _on_joined() -> void:
	_main.visible = false
	_lobby.visible = true
	_start_btn.visible = false
	_continue_btn.visible = false
	_save_label.visible = false
	_waiting.visible = true
	_code_caption.text = "ROOM"
	_code_label.text = Net.room_code if Net.room_code != "" else "LAN"
	_lan_label.text = ""
	_refresh_players()
	if Game.session_started:
		Game.start_session()


func _on_failed(reason: String) -> void:
	_status.text = reason
	_show_main()


func _on_leave() -> void:
	Net.leave()
	_status.text = ""
	_show_main()


func _on_start() -> void:
	Game.reset_progress()        # new game (the old save is replaced at the first autosave)
	Net.broadcast("start")
	Game.start_session()


func _on_continue() -> void:
	if not Game.load_game():
		_save_label.text = "Could not read the save file - starting fresh."
		Game.reset_progress()
	Net.broadcast("start")
	Game.start_session()


func _on_message(_from: int, kind: String, _data: Variant) -> void:
	if kind == "start" and not Net.is_host:
		Game.start_session()


func _refresh_players() -> void:
	var lines := []
	for id in Net.players:
		lines.append(("%s (host)" if id == Net.HOST_ID else "%s") % Net.players[id])
	_players_label.text = "Crew: " + ", ".join(lines)
	if Net.is_host:
		_start_btn.text = "Start" if Net.players.size() > 1 else "Start solo"
		if _start_btn.text != "Start" and Game.has_save():
			_start_btn.text = "New game (solo)"
		elif Game.has_save():
			_start_btn.text = "New game"
		_waiting.visible = Net.players.size() < 2
		_waiting.text = "Waiting for your crewmate to join with the code above..."
