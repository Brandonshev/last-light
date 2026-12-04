extends Node
## Debug-only end-to-end driver for two real game windows.
##   host:   godot --path . -- --autotest=host [--relay=ws://...]
##   client: godot --path . -- --autotest=join            (relay code read from the host's file)
##           godot --path . -- --autotest=join:127.0.0.1  (direct IP)
## Each window moves its capsule, screenshots, and writes user://autotest_<role>.txt.

var role := ""
var target := ""
var _t := 0.0
var _phase := 0
var _arena_time := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			var v := a.trim_prefix("--autotest=")
			role = v.get_slice(":", 0)
			target = v.substr(role.length() + 1) if v.contains(":") else ""
	if role == "":
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autotest_%s.txt" % role))
	if role == "host":
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://autotest_code.txt"))
		Net.room_ready.connect(func(code):
			var f := FileAccess.open("user://autotest_code.txt", FileAccess.WRITE)
			f.store_string(code if code != "" else "LAN"))
		Net.peer_joined.connect(func(_i, _n):
			await get_tree().create_timer(1.0).timeout
			Net.broadcast("start")
			Game.start_session())
		Net.host_game.call_deferred("Hosty")


func _process(delta: float) -> void:
	_t += delta
	if role == "join" and _phase == 0 and _t > 1.0:
		var code := target
		if code == "" and FileAccess.file_exists("user://autotest_code.txt"):
			code = FileAccess.get_file_as_string("user://autotest_code.txt")
		if code != "":
			_phase = 1
			Net.join_game(code, "Joiny")
	var arena := get_tree().current_scene
	if arena and arena.name == "TestArena":
		_arena_time += delta
		# Host walks right, client walks forward, for 2.5 seconds.
		var dir := Vector2(1, 0) if role == "host" else Vector2(0, -1)
		Game.debug_input = dir if _arena_time > 1.0 and _arena_time < 3.5 else Vector2.ZERO
		if _arena_time > 5.0 and _phase < 9:
			_phase = 9
			_report(arena)
	if _t > 40.0:
		get_tree().quit(2)


func _report(arena: Node) -> void:
	var lines := ["role=%s my_id=%d room=%s players=%s" % [role, Net.my_id, Net.room_code, Net.players]]
	for id in arena._avatars:
		var p: Vector3 = arena._avatars[id].position
		lines.append("avatar %d pos=(%.2f, %.2f)" % [id, p.x, p.z])
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://autotest_%s.png" % role)
	var f := FileAccess.open("user://autotest_%s.txt" % role, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(0)
