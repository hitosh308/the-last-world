extends SceneTree
## Stage a separate project so the fixture can occupy the runtime manifest path.

const MANIFEST := "tests/vsl/contracts/fixtures/launch/manifest.json"
const OBSERVER := "tests/vsl/integration/web_observer.gd"
const FIXTURES := [
	"tests/vsl/contracts/fixtures", "tests/vsl/events/fixtures", "tests/vsl/presentation/fixtures",
]
const BRIDGES := ["indexed_db.js", "indexed_db_vsl.js"]


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	var root := ProjectSettings.globalize_path("res://")
	var build := root.path_join("build")
	var stage := build.path_join("vsl-web-stage-%d" % OS.get_process_id())
	var site := build.path_join("vsl-web")
	var err := _stage_project(root, stage)
	if err != OK:
		printerr("Fixture staging failed at %s: %s" % [stage, error_string(err)])
		quit(1)
		return
	err = DirAccess.make_dir_recursive_absolute(site)
	if err != OK:
		printerr("Cannot create %s: %s" % [site, error_string(err)])
		quit(1)
		return
	if not _godot(stage, ["--import"], build.path_join("vsl-web-import.log")) \
			or not _godot(stage, ["--export-release", "Web", site.path_join("index.html")],
			build.path_join("vsl-web-export.log")):
		quit(1)
		return
	for bridge: String in BRIDGES:
		err = _copy_file(root.path_join("assets/save").path_join(bridge), site.path_join(bridge))
		if err != OK:
			printerr("Cannot copy %s: %s" % [bridge, error_string(err)])
			quit(1)
			return
	err = _copy_file(root.path_join("assets/fonts/OFL-NotoSansJP.txt"), site.path_join("OFL-NotoSansJP.txt"))
	if err != OK:
		printerr("Cannot copy font license: %s" % error_string(err))
		quit(1)
		return
	for artifact: String in ["index.html", "index.js", "index.pck", "index.wasm"] + BRIDGES:
		var file := FileAccess.open(site.path_join(artifact), FileAccess.READ)
		if file == null or file.get_length() == 0:
			printerr("Missing or empty fixture Web file: " + artifact)
			quit(1)
			return
	print("VSL fixture Web: " + site)
	quit()


func _stage_project(root: String, stage: String) -> Error:
	for directory: String in ["assets", "data", "scenes", "src"] + FIXTURES:
		var err := _copy_tree(root, stage, directory)
		if err != OK:
			return err
	for file: String in ["project.godot", OBSERVER]:
		var err := _copy_file(root.path_join(file), stage.path_join(file))
		if err != OK:
			return err
	var err := _copy_file(root.path_join(MANIFEST), stage.path_join("data/vsl/manifest.json"))
	if err != OK:
		return err

	var project := ConfigFile.new()
	var project_path := stage.path_join("project.godot")
	err = project.load(project_path)
	if err != OK:
		return err
	project.set_value("autoload", "VslWebObserver", "*res://" + OBSERVER)
	err = project.save(project_path)
	if err != OK:
		return err

	var presets := ConfigFile.new()
	err = presets.load(root.path_join("export_presets.cfg"))
	if err != OK:
		return err
	var includes: String = presets.get_value("preset.0", "include_filter")
	for directory: String in FIXTURES:
		includes += "," + directory + "/*.json"
	presets.set_value("preset.0", "include_filter", includes)
	var excludes: String = presets.get_value("preset.0", "exclude_filter")
	presets.set_value("preset.0", "exclude_filter", excludes.replace("tests/*,", ""))
	return presets.save(stage.path_join("export_presets.cfg"))


func _copy_tree(root: String, stage: String, relative: String) -> Error:
	var source := root.path_join(relative)
	for file in DirAccess.get_files_at(source):
		var path := relative.path_join(file)
		var err := _copy_file(root.path_join(path), stage.path_join(path))
		if err != OK:
			return err
	for directory in DirAccess.get_directories_at(source):
		var path := relative.path_join(directory)
		if path != "data/vsl":
			var err := _copy_tree(root, stage, path)
			if err != OK:
				return err
	return OK


func _copy_file(source: String, target: String) -> Error:
	var err := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	return DirAccess.copy_absolute(source, target) if err == OK else err


func _godot(stage: String, args: Array[String], log_path: String) -> bool:
	var output := []
	var code := OS.execute(OS.get_executable_path(),
		PackedStringArray(["--headless", "--path", stage] + args), output, true)
	var log := FileAccess.open(log_path, FileAccess.WRITE)
	if log == null:
		printerr("Cannot write " + log_path)
		return false
	var lines: String = output[0] if not output.is_empty() else ""
	log.store_string(lines)
	if code != 0 or lines.begins_with("ERROR:") or "\nERROR:" in lines or "\nSCRIPT ERROR:" in lines:
		printerr(lines)
		printerr("Godot failed (%d). See %s" % [code, log_path])
		return false
	return true
