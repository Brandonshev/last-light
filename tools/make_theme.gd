extends SceneTree
## Saves the shared UI theme (ui/ui_theme.gd) as res://ui/theme.tres, which
## project.godot uses as the project-wide theme. Re-run after changing UiTheme:
##   godot --headless --path . -s res://tools/make_theme.gd

func _initialize() -> void:
	var err := ResourceSaver.save(UiTheme.make(), "res://ui/theme.tres")
	print("saved ui/theme.tres: ", error_string(err))
	quit()
