extends Control
## Main menu. Buttons are placeholders until networking lands in v0.2.0.

const TITLE_FONT := "res://assets/kenney/fonts/Kenney Future.ttf"

@onready var _title: Label = $Menu/Title
@onready var _version: Label = $VersionLabel


func _ready() -> void:
	_version.text = Game.VERSION
	if ResourceLoader.exists(TITLE_FONT):
		_title.add_theme_font_override("font", load(TITLE_FONT))
	$Menu/HostButton.grab_focus()
