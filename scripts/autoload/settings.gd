extends Node
## Player settings: volume, window mode, graphics quality and tips.
## Stored in user://settings.cfg. (The shared UI theme is ui/theme.tres, set in project.godot.)

signal changed

const PATH := "user://settings.cfg"

var master_volume := 0.8
var music_volume := 0.6
var fullscreen := false
var quality := "high"          ## "high" | "low"
var tips := true               ## first-time contextual tips
var briefed := false           ## seen the opening mission-control briefing
var look_suit := ""            ## my chosen suit ("" = default for my slot)
var look_hat := "none"         ## my chosen hat
var _tips_shown := {}          ## per launch, so every new player sees them once


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load()
	apply(false)


func high() -> bool:
	return quality == "high"


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	master_volume = clampf(float(cf.get_value("audio", "master", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cf.get_value("audio", "music", music_volume)), 0.0, 1.0)
	fullscreen = bool(cf.get_value("video", "fullscreen", fullscreen))
	quality = "low" if str(cf.get_value("video", "quality", quality)) == "low" else "high"
	tips = bool(cf.get_value("game", "tips", tips))
	briefed = bool(cf.get_value("game", "briefed", briefed))
	look_suit = str(cf.get_value("look", "suit", look_suit))
	look_hat = str(cf.get_value("look", "hat", look_hat))


func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "master", master_volume)
	cf.set_value("audio", "music", music_volume)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("video", "quality", quality)
	cf.set_value("game", "tips", tips)
	cf.set_value("game", "briefed", briefed)
	cf.set_value("look", "suit", look_suit)
	cf.set_value("look", "hat", look_hat)
	cf.save(PATH)


func apply(store := true) -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	var music := AudioServer.get_bus_index("Music")
	if music >= 0:
		AudioServer.set_bus_volume_db(music, linear_to_db(maxf(music_volume, 0.0001)))
	# Test windows are placed by the test script; never take them fullscreen.
	var testing: bool = Array(OS.get_cmdline_user_args()).any(func(a): return str(a).begins_with("--autotest"))
	if DisplayServer.get_name() != "headless" and not testing:
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want and not (want == DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(want)
	if store:
		save()
	changed.emit()


## True the first time a tip is asked for in this launch (and tips are on).
func take_tip(key: String) -> bool:
	if not tips or _tips_shown.has(key):
		return false
	_tips_shown[key] = true
	return true
