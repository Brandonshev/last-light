extends Node
## Global game state. Single source of truth for the build version.

const VERSION := "v0.2.0"
const MENU_SCENE := "res://ui/main_menu.tscn"
const ARENA_SCENE := "res://scenes/test_arena.tscn"

## Shown once by the main menu (e.g. "The host left the game.").
var menu_message := ""
## True once the host has started the session (late joiners are sent straight in).
var session_started := false
## Set by tests/autotest.gd to drive movement without a keyboard.
var debug_input = null

var _version_label: Label


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			add_child(load("res://tests/autotest.gd").new())
	# Version label lives here so it is in a screen corner on every scene.
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_version_label = Label.new()
	_version_label.text = VERSION
	_version_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	_version_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_version_label.add_theme_constant_override("outline_size", 4)
	_version_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_version_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_version_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_version_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_version_label)


func return_to_menu(message := "") -> void:
	menu_message = message
	session_started = false
	Net.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


func start_session() -> void:
	session_started = true
	get_tree().change_scene_to_file(ARENA_SCENE)
