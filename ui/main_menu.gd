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


func _ready() -> void:
	if ResourceLoader.exists(TITLE_FONT):
		$Header/Title.add_theme_font_override("font", load(TITLE_FONT))
		_code_label.add_theme_font_override("font", load(TITLE_FONT))
	_host_btn.pressed.connect(_on_host)
	_join_btn.pressed.connect(_on_join)
	_code.text_submitted.connect(func(_t): _on_join())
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
