extends Node
## Global game state. Single source of truth for the build version.
## The host's copy of bank/packs is authoritative; clients mirror it.

const VERSION := "v0.7.0"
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
## Backpack size comes from upgrades and risky tech.
var pack_capacity: int:
	get: return Upgrades.pack_capacity()
## Campaign progress (shared; host authoritative, mirrored on clients).
var planet := "earth"
var unlocked: Array = ["earth"]
var ship_parts := {}             ## part id -> true once repaired
var built_tiles := {}            ## planet id -> [[x, y], ...] raised expansion tiles
## True while the next planet scene should play the landing sequence.
var arriving := false
var upgrades := {}               ## workshop upgrade id -> level
var risky := {}                  ## risky tech id -> true while installed
var shield := 0                  ## sun shield segments built (of 12)
var stats := {}
var play_time := 0.0             ## seconds played on this save (host clock)
var completed := false
var completion_time := 0.0

const SAVE_PATH := "user://last_light_save.json"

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
	planet = "earth"
	unlocked = ["earth"]
	ship_parts = {}
	built_tiles = {}
	arriving = false
	upgrades = {}
	risky = {}
	shield = 0
	stats = { "expeditions": 0, "launches": 0, "floods": 0, "items": 0, "caught": 0 }
	play_time = 0.0
	completed = false
	completion_time = 0.0


func _process(delta: float) -> void:
	if session_started and Net.is_host:
		play_time += delta


func stat_add(key: String, n := 1) -> void:
	stats[key] = int(stats.get(key, 0)) + n


## Everything shared and persistent, as plain JSON-friendly data.
func progress_state() -> Dictionary:
	return { "bank": bank, "planet": planet, "unlocked": unlocked, "ship_parts": ship_parts,
		"built_tiles": built_tiles, "upgrades": upgrades, "risky": risky, "shield": shield,
		"stats": stats, "play_time": snappedf(play_time, 0.1), "completed": completed,
		"completion_time": completion_time }


## Apply state from the host or a save file (JSON turns ints into floats).
func apply_progress(d: Dictionary, include_planet := false) -> void:
	if d.has("bank"):
		set_bank(d.bank)
	if include_planet and d.has("planet"):
		planet = str(d.planet)
	unlocked = []
	for id in d.get("unlocked", ["earth"]):
		unlocked.append(str(id))
	ship_parts = {}
	for k in d.get("ship_parts", {}):
		ship_parts[str(k)] = bool(d.ship_parts[k])
	built_tiles = {}
	for k in d.get("built_tiles", {}):
		var list := []
		for e in d.built_tiles[k]:
			list.append([int(e[0]), int(e[1])])
		built_tiles[str(k)] = list
	upgrades = {}
	for k in d.get("upgrades", {}):
		upgrades[str(k)] = int(d.upgrades[k])
	risky = {}
	for k in d.get("risky", {}):
		if bool(d.risky[k]):
			risky[str(k)] = true
	shield = int(d.get("shield", 0))
	stats = {}
	for k in d.get("stats", {}):
		stats[str(k)] = int(d.stats[k])
	play_time = float(d.get("play_time", play_time))
	completed = bool(d.get("completed", false))
	completion_time = float(d.get("completion_time", 0.0))


# ------------------------------------------------------------------ saving (host only)

func save_game() -> void:
	if not Net.is_host or not session_started:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Could not save: %s" % FileAccess.get_open_error())
		return
	var d := progress_state()
	d["version"] = VERSION
	f.store_string(JSON.stringify(d, "	"))


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func read_save() -> Dictionary:
	if not has_save():
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return parsed if parsed is Dictionary else {}


func load_game() -> bool:
	var d := read_save()
	if d.is_empty():
		return false
	reset_progress()
	apply_progress(d, true)
	return true


## One line for the menu: "Shield 3/12 · 2 planets · 12:30 played".
func save_summary() -> String:
	var d := read_save()
	if d.is_empty():
		return ""
	var t := int(d.get("play_time", 0))
	return "Shield %d/12  ·  %d planets  ·  %d:%02d played%s" % [int(d.get("shield", 0)), d.get("unlocked", []).size(),
		t / 60, t % 60, "  ·  COMPLETE" if d.get("completed", false) else ""]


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
