extends Control

const Loader := preload("res://src/data/vsl/content_loader.gd")
const RunHost := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Battle := preload("res://src/game/vsl/battle_port.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Presentation := preload("res://src/game/vsl/presentation_port.gd")
const Storage := preload("res://src/game/vsl/launch_storage.gd")
const Assets := preload("res://src/view/vsl/asset_resolver.gd")

const SCENE := "res://scenes/vsl/exploration.tscn"
const MODE := Loader.Validation.BUILD_ID
const PROTOTYPE_KEYS := ["prototype", "demo", "design", "exploration_art", "battle_fx"]
const FIXTURE_MANIFEST := "res://tests/vsl/contracts/fixtures/manifest.json"
const PLAY_MANIFEST := "res://tests/vsl/contracts/fixtures/launch/manifest.json"

var options: Dictionary
var host: RunHost
var startup_error: Variant

var _bundle: Dictionary
var _projector: World
var _party: Party
var _runner: Runner
var _presentation: Presentation
var _storage: Storage
var _assets: Assets
var _battle_scene: Control
var _party_count := 0
var _map_music: Variant
var _music_id: Variant
var _audio_available := not OS.has_feature("web")
var _playing := false
var _busy := false
var _step_failed := false
var _auto_enabled := false
var _auto_expected: Variant
var _auto_retry := false
var _manual_action := ""
var _wait_for_accept_release := false
var _leaving := false

@onready var _world := $WorldView
@onready var _controller := $ExplorationController
@onready var _surface := $PresentationLayer/Presentation
@onready var _music: AudioStreamPlayer = $Music
@onready var _title: Label = %Title
@onready var _location: Label = %Location
@onready var _status: Label = %Status
@onready var _auto_label: Label = %AutoStatus
@onready var _new: Button = %New
@onready var _replace_auto: CheckBox = %ReplaceAuto
@onready var _load_manual: Button = %LoadManual
@onready var _load_auto: Button = %LoadAuto
@onready var _manual: Button = %Manual
@onready var _retry_auto: Button = %RetryAuto
@onready var _retry_step: Button = %RetryStep
@onready var _cancel: Button = %Cancel
@onready var _retry: Button = %Retry
@onready var _exit: Button = %Exit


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
	_new.pressed.connect(_new_game)
	_load_manual.pressed.connect(_load_game.bind("manual"))
	_load_auto.pressed.connect(_load_game.bind("auto"))
	_manual.pressed.connect(_manual_save)
	_retry_auto.pressed.connect(_retry_autosave)
	_retry_step.pressed.connect(_retry_event)
	_cancel.pressed.connect(_cancel_action)
	_retry.pressed.connect(_initialize)
	_exit.pressed.connect(get_tree().quit)
	_controller.world_changed.connect(_show_world)
	_controller.position_changed.connect(_show_position)
	_initialize()


func _initialize() -> void:
	if options.is_empty():
		options = {"mode": MODE, "platform": "web" if OS.has_feature("web") else "native"}
	var path := Loader.MANIFEST_PATH
	var fixture: bool = OS.has_feature("editor") and options["platform"] == "native" and not FileAccess.file_exists(path)
	var loaded := _load_content(PLAY_MANIFEST if fixture else path)
	startup_error = loaded["error"]
	if startup_error != null:
		_status.text = format_error(startup_error)
		push_error(_status.text)
	else:
		_bundle = loaded["bundle"]
		_projector = World.new()
		host = RunHost.new(_bundle, _projector)
		_party = Party.new(host, _bundle)
		_storage = Storage.new(_bundle, host)
		_assets = Assets.new(_bundle)
		_presentation = _new_presentation()
		_runner = Runner.new(host, _bundle, _party, _presentation, Battle.new(host, _bundle),
			_storage.service, _projector)
		_runner.presentation_timeout_ms = 300000
		_runner.battle_started.connect(_show_battle)
		_runner.finished.connect(_event_finished)
		_runner.save_finished.connect(_auto_finished)
		_runner.step_failed.connect(_event_failed)
		_title.text = "VSL · Technical fixture" if fixture else "VSL"
		_status.text = "Choose New game or load a checkpoint."
	_update_actions()


func _load_content(path: String) -> Dictionary:
	return Loader.load(path)


func _process(_delta: float) -> void:
	if _wait_for_accept_release and not Input.is_action_pressed("ui_accept"):
		_wait_for_accept_release = false
		_controller.automatic_input = true
	_update_actions()


func _update_actions() -> void:
	var ready := startup_error == null
	var locked := _playing and host.locked()
	var battle_visible := is_instance_valid(_battle_scene)
	$HUD.visible = not battle_visible
	_new.visible = ready and not _playing
	_replace_auto.visible = _new.visible
	_replace_auto.disabled = _busy
	_new.disabled = _busy
	_load_manual.visible = ready and not battle_visible
	_load_auto.visible = _load_manual.visible
	_load_manual.disabled = _busy or (locked and not _step_failed)
	_load_auto.disabled = _load_manual.disabled
	_manual.visible = _playing and not battle_visible and not _step_failed
	_manual.disabled = _busy or (locked and _manual_action != "confirm_overwrite")
	match _manual_action:
		"confirm_overwrite": _manual.text = "Confirm manual overwrite"
		"unconfirmed": _manual.text = "Check manual save"
		"retryable": _manual.text = "Retry manual save"
		_: _manual.text = "Save manual"
	_cancel.visible = _step_failed or _manual_action == "confirm_overwrite"
	_retry_step.visible = _step_failed
	_retry_auto.visible = _auto_retry and _manual_action.is_empty() and not locked and not _busy
	_retry.visible = not ready
	_exit.visible = not _playing


func _new_game() -> void:
	if _busy or _playing or startup_error != null:
		return
	_busy = true
	var auto := await _storage.service.load("auto")
	if _leaving:
		return
	var started := host.initialize(_party) if host.snapshot().is_empty() else {"error": null}
	if started["error"] == null:
		_configure_auto(auto, _replace_auto.button_pressed)
		_begin_exploration(false)
		_status.text = "Arrows: move · Enter: interact"
		_auto_label.text = _auto_status(auto)
	else:
		_status.text = format_error(started["error"])
	_busy = false


func _load_game(slot: String) -> void:
	if _busy or startup_error != null or (host.locked() and not _step_failed):
		return
	_busy = true
	if _step_failed:
		_runner.cancel()
	var lock := {}
	if _playing:
		lock = host.acquire("load", host.snapshot()["revision"], self)
		if lock["error"] != null:
			_busy = false
			return
	_storage.cancel_manual()
	_manual_action = ""
	if _auto_retry:
		_auto_label.text = "Previous autosave attempt retired by load."
	_auto_retry = false
	# A load retires earlier write callbacks and obtains its own storage receipts.
	_storage.service.invalidate_pending()
	var result := await _storage.service.load(slot)
	if _leaving:
		return
	if result["status"] not in ["ok", "recovered"]:
		if not lock.is_empty():
			host.release(lock["base_revision"], lock["run_token"])
		_status.text = _save_status("Load " + slot, result)
		_busy = false
		return
	var auto: Dictionary = result if slot == "auto" else await _storage.service.load("auto")
	if _leaving:
		return
	if lock.is_empty():
		if host.snapshot().is_empty():
			var started := host.initialize(_party)
			if started["error"] != null:
				_status.text = format_error(started["error"])
				_busy = false
				return
		lock = host.acquire("load", host.snapshot()["revision"], self)
	var restored := host.commit(lock["base_revision"], lock["run_token"], result["candidate"], true)
	if restored["error"] == null:
		var approved := slot == "auto" or (not _playing and _replace_auto.button_pressed)
		approved = approved or (_auto_enabled and _auto_expected == auto.get("expected"))
		_configure_auto(auto, approved)
		_auto_retry = false
		_begin_exploration(true)
		_status.text = _save_status("Load " + slot, result)
		_auto_label.text = _auto_status(auto)
	else:
		host.release(lock["base_revision"], lock["run_token"])
		_status.text = format_error(restored["error"])
	_busy = false


func _configure_auto(receipt: Dictionary, allow_existing: bool) -> void:
	var status: String = receipt["status"]
	_auto_enabled = status == "empty" or (allow_existing and status in ["ok", "recovered"])
	_auto_expected = receipt.get("expected") if _auto_enabled else null
	_runner.configure_autosave("auto" if _auto_enabled else "", _auto_expected, _storage.service.reconcile)


func _auto_status(receipt: Dictionary) -> String:
	if _auto_enabled:
		return "Autosave enabled."
	if receipt["status"] in ["ok", "recovered"]:
		return "Existing autosave protected. Load that slot to enable autosave."
	return _save_status("Autosave unavailable", receipt)


func _begin_exploration(restored: bool) -> void:
	_runner.remember_recovery(host.snapshot())
	if _playing:
		return
	_playing = true
	_title.hide()
	# The title's Enter press belongs to its button until released.
	_wait_for_accept_release = Input.is_action_pressed("ui_accept")
	_controller.automatic_input = not _wait_for_accept_release
	_controller.configure(host, _runner, _bundle, restored)
	for button: Button in [_load_manual, _load_auto, _manual, _retry_auto, _retry_step, _cancel]:
		button.focus_mode = Control.FOCUS_NONE


func _manual_save() -> void:
	if _busy or not _playing or (host.locked() and _manual_action != "confirm_overwrite"):
		return
	_busy = true
	var reply: Dictionary
	match _manual_action:
		"confirm_overwrite": reply = await _storage.confirm_manual()
		"unconfirmed", "retryable": reply = await _storage.retry_manual()
		_: reply = await _storage.begin_manual()
	if _leaving:
		return
	var status: String = reply["status"]
	_manual_action = status if status in ["confirm_overwrite", "unconfirmed", "retryable"] else ""
	if status == "saved":
		_runner.remember_recovery(reply["candidate"])
		_auto_retry = false
	_status.text = _save_status("Manual save", reply)
	_busy = false


func _cancel_action() -> void:
	if _step_failed:
		_runner.cancel()
	elif _manual_action == "confirm_overwrite" and not _busy:
		_storage.cancel_manual()
		_manual_action = ""
		_status.text = "Manual save cancelled."


func _retry_autosave() -> void:
	if _auto_retry and not _busy and _manual_action.is_empty():
		_runner.retry_autosave()


func _auto_finished(reply: Dictionary) -> void:
	var status: String = reply["status"]
	_auto_retry = _auto_enabled and status in ["retryable", "unconfirmed", "save_unavailable"]
	if status == "saved":
		_auto_expected = reply["expected"]
	if _auto_enabled:
		_auto_label.text = _save_status("Autosave", reply)


func _new_presentation() -> Presentation:
	var port := Presentation.new(_bundle, _surface, host, _cell_to_viewport)
	port.set_audio_available(_audio_available)
	return port


func _retry_event() -> void:
	if not _step_failed:
		return
	_step_failed = false
	var previous := _presentation
	var replacement := _new_presentation()
	_presentation = replacement
	_status.text = "Retrying event step."
	if not _runner.retry_step(replacement):
		_presentation = previous
		_step_failed = true


func _event_failed(issue: Dictionary) -> void:
	_step_failed = true
	_status.text = format_error(issue)


func _event_finished(reply: Dictionary) -> void:
	_step_failed = false
	_status.text = "Event: " + reply["status"] if reply["error"] == null else format_error(reply["error"])


func _show_world(frame: Dictionary) -> void:
	_world.show_world(frame)
	_party_count = host.snapshot()["growth"]["roster"].size()
	_map_music = frame["map"].get("bgm_asset_id")
	if not is_instance_valid(_battle_scene):
		_set_music(_map_music)


func _show_position(location: Dictionary, target: String) -> void:
	_world.show_position(location, target)
	var cell: Array = location["position_cell"]
	_location.text = "%s · (%.1f, %.1f) · Party %d" % [location["map_id"], cell[0], cell[1], _party_count]
	if not target.is_empty():
		_location.text += " · Enter: " + target


func _cell_to_viewport(cell: Vector2) -> Vector2:
	return _world.get_global_transform_with_canvas() * (cell * _world.pixels_per_cell)


func _show_battle(request: Dictionary, attempt: Dictionary) -> void:
	var screen: Control = attempt["scene"]
	_battle_scene = screen
	screen.visibility_changed.connect(_battle_hidden.bind(screen))
	screen.tree_exiting.connect(_battle_closed.bind(screen), CONNECT_ONE_SHOT)
	$BattleLayer.add_child(screen)
	var encounter: Dictionary = _bundle["tables"]["encounters"][request["encounter_id"]]
	_set_music(encounter.get("bgm_asset_id"))


func _battle_hidden(screen: Control) -> void:
	if not screen.visible:
		_battle_closed(screen)


func _battle_closed(screen: Control) -> void:
	if screen == _battle_scene:
		_battle_scene = null
		_set_music(_map_music)


func _input(event: InputEvent) -> void:
	if not _audio_available and event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch):
		_audio_available = true
		if _presentation != null:
			_presentation.set_audio_available(true)
		if _music.stream != null:
			_music.play()


func _set_music(id: Variant) -> void:
	if _music_id == id:
		return
	_music_id = id
	_music.stop()
	_music.stream = null
	if id == null:
		return
	var resolved := _assets.resolve(id, "bgm")
	if resolved["error"] != null:
		_status.text = format_error(resolved["error"])
		return
	var stream: AudioStream = resolved["resource"].duplicate()
	var loops: bool = resolved["definition"]["loop"]
	if stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD if loops else AudioStreamWAV.LOOP_DISABLED
	elif stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = loops
	_music.stream = stream
	if AudioServer.get_bus_index("Music") >= 0:
		_music.bus = "Music"
	if _audio_available:
		_music.play()


func _exit_tree() -> void:
	_leaving = true
	if _runner != null:
		_runner.shutdown()
		_storage.dispose()


static func _save_status(action: String, reply: Dictionary) -> String:
	var note := "%s: %s" % [action, reply["status"]]
	if reply.has("generation"):
		note += " · generation %d" % reply["generation"]
	if reply.get("error") != null:
		note += " · " + str(reply["error"]["message"])
	return note
