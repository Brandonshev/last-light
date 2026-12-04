extends Node
## Global game state. Single source of truth for the build version.
## The host's copy of bank/packs is authoritative; clients mirror it.

const VERSION := "v0.5.0"
const MENU_SCENE := "res://ui/main_menu.tscn"
const PLANET_SCENE := "res://scenes/planet.tscn"

## Shown once by the main menu (e.g. "The host left the game.").
var menu_message := ""
## True once the host has started the session (late joiners are sent straight in).
var session_started := false
## Set by tests/autotest.gd to drive movement without a keyboard.
var debug_input = null
var debug_hold := false

## The SHARED bank both players contribute to and spend from.
var bank := {}
## Each player's backpack: id -> Array of resource names. Lost if caught by the tide.
var packs := {}
var pack_capacity := 8
## Campaign progress (shared; host authoritative, mirrored on clients).
var planet := "earth"
var unlocked: Array = ["earth"]
var ship_parts := {}             ## part id -> true once repaired
var built_tiles := {}            ## planet id -> [[x, y], ...] raised expansion tiles
## True while the next planet scene should play the landing sequence.
var arriving := false

var _version_label: Label


func _ready() -> void:
	reset_progress()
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


func reset_progress() -> void:
	bank = { "wood": 0, "stone": 0, "scrap": 0, "gold": 0, "iron": 0, "crystal": 0 }
	packs = {}
	pack_capacity = 8
	planet = "earth"
	unlocked = ["earth"]
	ship_parts = {}
	built_tiles = {}
	arriving = false


func ship_repaired() -> bool:
	for p in Planets.SHIP_PARTS:
		if not ship_parts.get(p, false):
			return false
	return true


func record_built(planet_id: String, c: Vector2i) -> void:
	var list: Array = built_tiles.get(planet_id, [])
	for e in list:
		if int(e[0]) == c.x and int(e[1]) == c.y:
			return
	list.append([c.x, c.y])
	built_tiles[planet_id] = list


func can_afford(cost: Dictionary) -> bool:
	for r in cost:
		if int(bank.get(r, 0)) < int(cost[r]):
			return false
	return true


func spend(cost: Dictionary) -> void:
	for r in cost:
		bank[r] = int(bank.get(r, 0)) - int(cost[r])


func set_bank(b: Dictionary) -> void:
	for r in b:
		bank[r] = int(b[r])


func return_to_menu(message := "") -> void:
	menu_message = message
	session_started = false
	debug_input = null
	debug_hold = false
	Audio.set_siren(false)
	reset_progress()
	Net.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


func start_session() -> void:
	session_started = true
	get_tree().change_scene_to_file(PLANET_SCENE)
