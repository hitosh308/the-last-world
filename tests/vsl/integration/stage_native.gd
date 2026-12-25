extends SceneTree

const FixtureProject := preload("res://tests/vsl/integration/fixture_project.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_absolute_path() or not DirAccess.dir_exists_absolute(args[0]):
		printerr("Pass an absolute path to an empty native test project directory.")
		quit(2)
		return
	var stage := DirAccess.open(args[0])
	if not stage.get_files().is_empty() or not stage.get_directories().is_empty():
		printerr("Native test project directory must be empty: " + args[0])
		quit(2)
		return

	var source := ProjectSettings.globalize_path("res://")
	var err := FixtureProject.create(source, args[0], ["tests/vsl"])
	if err != OK:
		printerr("Cannot stage native test project: " + error_string(err))
		quit(1)
		return
	if DirAccess.dir_exists_absolute(args[0].path_join(FixtureProject.PRODUCTION_DATA)):
		printerr("The staged native project contains production VSL data.")
		quit(1)
		return
	var scratch := args[0].path_join("build")
	err = DirAccess.make_dir_recursive_absolute(scratch)
	if err != OK or FileAccess.open(scratch.path_join(".gdignore"), FileAccess.WRITE) == null:
		printerr("Cannot create the native test project's scratch directory.")
		quit(1)
		return
	print("VSL native fixture project: " + args[0])
	quit()
