extends Control

const Loader := preload("res://src/data/vsl/content_loader.gd")
const RunHost := preload("res://src/game/vsl/run_host.gd")
const SCENE := "res://scenes/vsl/exploration.tscn"
const MODE := Loader.Validation.BUILD_ID
const PROTOTYPE_KEYS := ["prototype", "demo", "design", "exploration_art", "battle_fx"]
const FIXTURE_MANIFEST := "res://tests/vsl/contracts/fixtures/manifest.json"
const FIXTURE_PORTS := "res://tests/vsl/contracts/mock_ports.gd"

var options: Dictionary
var host: RunHost
var startup_error: Variant

@onready var _status: Label = $Status
@onready var _retry: Button = $Actions/Retry
@onready var _exit: Button = $Actions/Exit


static func requested(prototype_override := false) -> Dictionary:
	if OS.has_feature("web"):
		var input: Variant = JavaScriptBridge.eval("""(() => {
			const query = new URLSearchParams(location.search);
			return JSON.stringify([query.getAll("mode"), Array.from(query.keys())]);
		})()""")
		var values: Variant = JSON.parse_string(str(input))
		if values is Array and values.size() == 2:
			return web_options(values[0], values[1], prototype_override)
		return {"options": null, "error": null}
	return native_options(OS.get_cmdline_user_args(), prototype_override)


static func native_options(args: PackedStringArray, prototype_override := false) -> Dictionary:
	var modes := []
	var keys := []
	for arg in args:
		if not arg.begins_with("--"):
			continue
		var pair := arg.substr(2).split("=", true, 1)
		var key := pair[0].replace("-", "_")
		keys.append(key)
		if key == "mode":
			modes.append(pair[1] if pair.size() == 2 else "")
	return _options(modes, keys, "native", prototype_override)


static func web_options(modes: Array, keys: Array, prototype_override := false) -> Dictionary:
	return _options(modes, keys, "web", prototype_override)


static func _options(modes: Array, keys: Array, platform: String, prototype_override: bool) -> Dictionary:
	if MODE not in modes:
		return {"options": null, "error": null}
	if modes.size() != 1 or prototype_override or keys.any(func(key: String) -> bool: return key in PROTOTYPE_KEYS):
		return {"options": null, "error": Loader.Validation.error("invalid_launch_options", "mode",
			"Specify vsl once without prototype, demo, design, exploration_art or battle_fx options.")}
	return {"options": {"mode": MODE, "platform": platform}, "error": null}


static func transition(tree: SceneTree, launch_options: Dictionary) -> Variant:
	var scene := load(SCENE) as PackedScene
	if scene == null:
		return Loader.Validation.error("scene_transition_failed", SCENE, "Cannot load the VSL root scene.")
	var root := scene.instantiate()
	root.options = launch_options.duplicate()
	var result := tree.change_scene_to_node(root)
	if result != OK:
		root.free()
		return Loader.Validation.error("scene_transition_failed", SCENE, error_string(result))
	return null


static func format_error(problem: Dictionary) -> String:
	return "[%s] %s\n%s" % [problem["code"], problem["path"], problem["message"]]


func _ready() -> void:
	_retry.pressed.connect(_initialize)
	_exit.pressed.connect(get_tree().quit)
	_initialize()


func _initialize() -> void:
	if options.is_empty():
		options = {"mode": MODE, "platform": "web" if OS.has_feature("web") else "native"}
	startup_error = null
	host = null
	_retry.hide()
	_exit.hide()
	var path := Loader.MANIFEST_PATH
	var source_fixture: bool = OS.has_feature("editor") and options["platform"] == "native" and not FileAccess.file_exists(path)
	if source_fixture:
		path = FIXTURE_MANIFEST
	var loaded := Loader.load(path)
	if loaded["error"] != null:
		_show_error(loaded["error"])
		return
	var bundle: Dictionary = loaded["bundle"]
	if source_fixture:
		# The stock export excludes tests. Load the stand-ins only for source verification.
		var mocks := load(FIXTURE_PORTS) as Script
		if mocks == null:
			_show_error(Loader.Validation.error("missing_dependency", FIXTURE_PORTS, "Fixture ports unavailable."))
			return
		host = RunHost.new(bundle, mocks.World.new())
		var started := host.initialize(mocks.Party.new())
		if started["error"] != null:
			host = null
			_show_error(started["error"])
			return
		_status.text = "VSL initialized (fixture) · content %d · %s · revision %d" % [
			bundle["content_version"], host.snapshot()["location"]["map_id"], host.snapshot()["revision"]]
	else:
		_status.text = "VSL content validated · version %d" % bundle["content_version"]
	print(_status.text)


func _show_error(problem: Dictionary) -> void:
	startup_error = problem
	_status.text = format_error(problem)
	_retry.show()
	_exit.show()
	push_error(_status.text)
