extends Control

const Loader := preload("res://src/data/vsl/content_loader.gd")
const RunHost := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Battle := preload("res://src/game/vsl/battle_port.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const AsteraRunner := preload("res://src/game/vsl/astera_event_runner.gd")
const Presentation := preload("res://src/game/vsl/presentation_port.gd")
const Save := preload("res://src/data/vsl/save_service.gd")
const Assets := preload("res://src/view/vsl/asset_resolver.gd")
const Flow := preload("res://src/game/vsl/ui/start_save/flow.gd")
const StartSavePorts := preload("res://src/game/vsl/ui/start_save/ports.gd")
const Exploration := preload("res://src/game/vsl/ui/exploration/exploration_adapter.gd")
const ExplorationDetails := preload("res://src/view/vsl/ui/exploration/details.gd")
const BattleBinding := preload("res://src/game/vsl/ui/battle/horizon_battle_binding.gd")
const AsteraTitle := preload("res://src/game/vsl/ui/start_save/astera_title.gd")
const OpeningNarration := preload("res://src/view/vsl/ui/dialogue/opening_narration.gd")
const AsteraPresentation := preload("res://src/game/vsl/ui/exploration/astera_presentation.gd")
const Confirmation := preload("res://src/view/vsl/ui/common/horizon_confirmation.gd")
const Publisher := preload("res://src/view/vsl/ui/publisher/splash.gd")
const AudioSettings := preload("res://src/view/vsl/ui/start_save/audio_settings.gd")
const VolumePreferences := preload("res://src/game/vsl/audio/volume_preferences.gd")
const PUBLISHER_SCENE := preload("res://scenes/vsl/ui/publisher/splash.tscn")

const SCENE := "res://scenes/vsl/exploration.tscn"
const MODE := Loader.Validation.BUILD_ID
const PROTOTYPE_KEYS := ["prototype", "demo", "design", "exploration_art", "battle_fx"]
const FIXTURE_MANIFEST := "res://tests/vsl/contracts/fixtures/manifest.json"
const PLAY_MANIFEST := "res://tests/vsl/contracts/fixtures/launch/manifest.json"
const MENU_ACTION := &"vsl_menu"
const DETAILS_ACTION := &"vsl_exploration_details"
const PAD_BUTTONS := {
	&"ui_accept": JOY_BUTTON_A, &"ui_cancel": JOY_BUTTON_B,
	&"ui_left": JOY_BUTTON_DPAD_LEFT, &"ui_right": JOY_BUTTON_DPAD_RIGHT,
	&"ui_up": JOY_BUTTON_DPAD_UP, &"ui_down": JOY_BUTTON_DPAD_DOWN,
	MENU_ACTION: JOY_BUTTON_START,
	DETAILS_ACTION: JOY_BUTTON_BACK,
}

var options: Dictionary
var host: RunHost
var startup_error: Variant

var _bundle: Dictionary
var _party: Party
var _runner: Runner
var _presentation: Presentation
var _save: Save
var _save_ports: StartSavePorts
var _assets: Assets
var _battle_scene: Control
var _map_music: Variant
var _music_id: Variant
var _audio_available := not OS.has_feature("web")
var _volume := VolumePreferences.new()
var _playing := false
var _astera := false
var _opening: OpeningNarration
var _step_prompt: Confirmation
var _publisher: Publisher
var _pad_bindings: Dictionary[StringName, InputEventJoypadButton] = {}
var _menu_key: InputEventKey
var _details_key: InputEventKey
var _last_input_pad := false
var _window: Window
var _initial_scale_size: Vector2i

@onready var _world := $Exploration
@onready var _controller := $ExplorationController
@onready var _exploration: Exploration = $ExplorationAdapter
@onready var _surface := $PresentationLayer/Presentation
@onready var _music: AudioStreamPlayer = $Music
@onready var _flow: Flow = $Interface/StartSave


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
	_window = get_window()
	_initial_scale_size = _window.content_scale_size
	_window.size_changed.connect(_resize_viewport)
	_resize_viewport()
	_bind_input()
	_flow.run_ready.connect(_run_ready)
	_flow.navigation.depth_changed.connect(_sync_input_owner.unbind(1))
	_surface.visibility_changed.connect(_sync_input_owner)
	_exploration.menu_requested.connect(_open_menu)
	_exploration.details_requested.connect(_open_exploration_details)
	_controller.world_changed.connect(_show_world)
	_publisher = PUBLISHER_SCENE.instantiate()
	$Interface.add_child(_publisher)
	if _publisher.visible:
		# Keep the covered title out of the renderer while its save-slot check runs.
		_flow.modulate.a = 0.0
		_publisher.revealing_title.connect(_reveal_title, CONNECT_ONE_SHOT)
	_initialize()


func _reveal_title() -> void:
	_flow.modulate.a = 1.0


func _resize_viewport() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Give HORIZON the window's logical size. The H2 raster still renders at 480 × 270.
	var ratio := 1.0
	if OS.has_feature("web"):
		ratio = maxf(1.0, float(JavaScriptBridge.eval("window.devicePixelRatio")))
	var logical_size := Vector2i((Vector2(_window.size) / ratio).round())
	if logical_size != Vector2i.ZERO and _window.content_scale_size != logical_size:
		_window.content_scale_size = logical_size


func _initialize() -> void:
	if options.is_empty():
		options = {"mode": MODE, "platform": "web" if OS.has_feature("web") else "native"}
	var path := Loader.MANIFEST_PATH
	var fixture: bool = OS.has_feature("editor") and options["platform"] == "native" and not FileAccess.file_exists(path)
	var loaded := _load_content(PLAY_MANIFEST if fixture else path)
	if loaded["error"] != null:
		_show_startup_error(loaded["error"])
		return
	startup_error = null

	_bundle = loaded["bundle"]
	_astera = _bundle["tables"]["maps"].has("astera_lab")
	var projector := World.new()
	host = RunHost.new(_bundle, projector)
	_party = Party.new(host, _bundle)
	_save = _new_save_service()
	_assets = Assets.new(_bundle)
	_presentation = _new_presentation()
	var battles := Battle.new(host, _bundle)
	battles.prepare_view = _prepare_battle_view
	var runner := AsteraRunner if _astera else Runner
	_runner = runner.new(host, _bundle, _party, _presentation, battles, _save, projector)
	_runner.presentation_timeout_ms = 300000
	_runner.battle_started.connect(_show_battle)
	_runner.finished.connect(_event_finished)
	_runner.step_failed.connect(_event_failed)
	_save_ports = StartSavePorts.new(_bundle, host, _party, _runner, _save)
	_flow.bind(_save_ports)
	if not _astera:
		_flow.open_title(null, Callable(), get_tree().quit)
	else:
		_save_ports.autosave_changed.connect(_world.show_autosave)
		_volume.read()
		_apply_volume()
		if not AsteraTitle.open(_flow, _open_audio_settings, get_tree().quit):
			_show_startup_error(Loader.Validation.error("title_unavailable", AsteraTitle.BACKGROUND,
				"タイトルの素材を読み込めませんでした。"))


func _show_startup_error(problem: Dictionary) -> void:
	_publisher.dismiss()
	_reveal_title()
	startup_error = problem
	var detail := format_error(problem)
	push_error(detail)
	var prompt := Confirmation.new()
	prompt.configure("ゲームを起動できませんでした", detail, "再試行", true)
	prompt.cancel_button.visible = not OS.has_feature("web")
	prompt.cancel_button.text = "終了"
	prompt.decided.connect(func(retry: bool) -> void:
		if retry:
			_flow.navigation.pop()
			_initialize()
		else:
			get_tree().quit())
	_flow.navigation.push(prompt, prompt.confirm_button, false, false)


func _load_content(path: String) -> Dictionary:
	return Loader.load(path)


func _new_save_service() -> Save:
	return Save.new(_bundle, host)


func _run_ready(restored: bool) -> void:
	if _playing:
		_begin_exploration(restored)
		return
	if is_instance_valid(_opening):
		return
	if _astera and not restored:
		var lux: Dictionary = _bundle["tables"]["lynxes"].get("astera_lux", {})
		var projection: Texture2D = _assets.resolve(lux.get("battle_sprite_asset_id"), "battle_sprite")["resource"]
		_opening = OpeningNarration.new()
		add_child(_opening)
		if _opening.start(_surface, projection, _flow.navigation.input_is_released):
			_opening.finished.connect(_opening_finished, CONNECT_ONE_SHOT)
			return
		_opening.queue_free()
		_opening = null
	_begin_exploration(restored)


func _opening_finished() -> void:
	_opening.queue_free()
	_opening = null
	_begin_exploration(false)


func _begin_exploration(restored: bool) -> void:
	if not _playing:
		_playing = true
		_world.show()
		_sync_input_owner()
		_exploration.bind(_world, _controller, host, _runner, _bundle, _objective if _astera else Callable())
		_exploration.set_menu_available(true, MENU_ACTION)
		if _astera:
			_exploration.set_details_available(DETAILS_ACTION)
			_exploration.set_pad_controls(_last_input_pad)
			if not restored:
				_exploration.enable_initial_move_hint()
		_controller.configure(host, _runner, _bundle, restored)
	_sync_input_owner()


func _objective(snapshot: Dictionary) -> String:
	return _bundle["tables"]["scenario_nodes"][snapshot["scenario_node_id"]]["label"]


func _open_menu() -> void:
	_flow.open_menu(null, _open_audio_settings if _astera else Callable())


func _open_audio_settings(entry: Control) -> void:
	var panel := AudioSettings.new()
	panel.build(_volume.levels)
	panel.closed.connect(_flow.navigation.request_cancel)
	panel.level_changed.connect(func(channel: String, level: int) -> void:
		var saved := _volume.set_level(channel, level)
		_apply_volume()
		panel.show_saved(saved))
	if not _flow.navigation.push(panel, panel.initial_focus, false, true, entry):
		panel.free()


func _apply_volume() -> void:
	_music.volume_linear = float(_volume.levels["music"]) / 100.0
	_surface.audio.volume_linear = float(_volume.levels["effects"]) / 100.0


func _open_exploration_details() -> void:
	if not _astera or not _playing or host.locked() or _flow.navigation.depth() != 0:
		return
	var contents: Dictionary = _world.details_contents()
	var details := ExplorationDetails.new()
	details.configure(contents["region"], contents["objective"], contents["instruction"])
	details.show_controls(_exploration_control_text())
	details.close_button.pressed.connect(_flow.navigation.request_cancel)
	if not _flow.navigation.push(details, details.close_button, true):
		details.free()


func _exploration_control_text() -> String:
	if _last_input_pad:
		return "十字キーで移動・スクロール\nAで調べる　Startでメニュー\nViewで詳細を開く　Bで閉じる"
	return "方向キーで移動・スクロール\n%sで調べる　%sでメニュー\n%sで詳細を開く　%sで閉じる\n金枠の対象はクリックでも調べられます" % [
		Exploration.key_hint(&"ui_accept"), Exploration.key_hint(MENU_ACTION),
		Exploration.key_hint(DETAILS_ACTION), Exploration.key_hint(&"ui_cancel")]


func _sync_input_owner() -> void:
	var owner := Exploration.Owner.OTHER
	if _flow.navigation.depth() > 0:
		owner = Exploration.Owner.MENU
	elif _surface.visible:
		owner = Exploration.Owner.PRESENTATION
	elif is_instance_valid(_battle_scene):
		owner = Exploration.Owner.BATTLE
	elif _playing and _flow.navigation.input_is_released():
		owner = Exploration.Owner.EXPLORATION
	_exploration.set_input_owner(owner)
	set_process(owner == Exploration.Owner.OTHER and _playing)


func _process(_delta: float) -> void:
	# Navigation may close while a key or pointer button still belongs to its old route.
	_sync_input_owner()


func _new_presentation() -> Presentation:
	var port: Presentation
	if _astera:
		port = AsteraPresentation.new(_bundle, _surface, host, _world, {
			"astera_cue_mina_reach": {"mina": ["mina"]},
			"astera_cue_mina_throw": {"mina": ["mina"]},
			"astera_cue_abduction_east": {"mina": ["mina"]},
			"astera_cue_rescue_west": {"child_trapped": ["", "child_trapped"]},
		})
	else:
		port = Presentation.new(_bundle, _surface, host, _world.cell_to_viewport)
	port.set_audio_available(_audio_available)
	return port


func _event_failed(issue: Dictionary) -> void:
	var prompt := Confirmation.new()
	prompt.configure("イベントを続行できませんでした", format_error(issue), "再試行", true)
	prompt.decided.connect(_resolve_event_failure.bind(prompt))
	_step_prompt = prompt
	_flow.navigation.push(prompt, prompt.cancel_button, true, false)


func _resolve_event_failure(retry: bool, prompt: Confirmation) -> void:
	if _step_prompt != prompt or _flow.navigation.top() != prompt:
		return
	_step_prompt = null
	_flow.navigation.pop()
	if retry:
		var replacement := _new_presentation()
		if _runner.retry_step(replacement):
			_presentation = replacement
	else:
		_runner.cancel()


func _event_finished(_reply: Dictionary) -> void:
	if is_instance_valid(_step_prompt) and _flow.navigation.top() == _step_prompt:
		_step_prompt = null
		_flow.navigation.pop()
	_sync_input_owner()


func _show_world(frame: Dictionary) -> void:
	if _astera:
		var tone := Color.WHITE
		match host.snapshot()["scenario_node_id"]:
			"vs_s03_back_at_bakery":
				tone = AsteraPresentation.CLINIC_NIGHT
			"vs_s03_dawn_ready", "vs_s03_complete":
				tone = AsteraPresentation.DAWN_LIGHT
		_world.set_world_tone(tone, true)
	_map_music = frame["map"].get("bgm_asset_id")
	if not is_instance_valid(_battle_scene):
		_set_music(_map_music)


func _prepare_battle_view(request: Dictionary, attempt: Dictionary, frozen_growth: Dictionary) -> bool:
	return BattleBinding.install(request, attempt, _bundle["catalogs"], _runner.cancel, _bundle,
		frozen_growth, _last_input_pad)


func _show_battle(request: Dictionary, attempt: Dictionary) -> void:
	var screen: Control = attempt["scene"]
	_battle_scene = screen
	_sync_input_owner()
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
		_sync_input_owner()


func _input(event: InputEvent) -> void:
	if _publisher != null and _publisher.consume_input(event):
		get_viewport().set_input_as_handled()
		# Keep navigation's route-transition release tracking in sync.
		if event.is_released():
			_flow.consume_input(event)
		return
	if not _audio_available and event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton
			or event is InputEventScreenTouch or event is InputEventJoypadButton):
		_audio_available = true
		if _presentation != null:
			_presentation.set_audio_available(true)
		if _music.stream != null:
			_music.play()
	if event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		var pad := event is InputEventJoypadButton
		if pad != _last_input_pad:
			_last_input_pad = pad
			if _astera and _playing:
				_exploration.set_pad_controls(pad)
			var details := _flow.navigation.top() as ExplorationDetails
			if details != null:
				details.show_controls(_exploration_control_text())
	var details := _flow.navigation.top() as ExplorationDetails
	if details != null and details.scroll_input(event):
		get_viewport().set_input_as_handled()
		return
	if _flow.consume_input(event):
		get_viewport().set_input_as_handled()


func _bind_input() -> void:
	InputMap.add_action(MENU_ACTION)
	_menu_key = InputEventKey.new()
	_menu_key.keycode = KEY_M
	InputMap.action_add_event(MENU_ACTION, _menu_key)
	InputMap.add_action(DETAILS_ACTION)
	_details_key = InputEventKey.new()
	_details_key.keycode = KEY_TAB
	InputMap.action_add_event(DETAILS_ACTION, _details_key)
	for action: StringName in PAD_BUTTONS:
		var pad := InputEventJoypadButton.new()
		pad.device = -1
		pad.button_index = PAD_BUTTONS[action]
		if not InputMap.event_is_action(pad, action):
			InputMap.action_add_event(action, pad)
			_pad_bindings[action] = pad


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
		push_warning(format_error(resolved["error"]))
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
	if _window != null:
		_window.size_changed.disconnect(_resize_viewport)
		if _window.content_scale_size != _initial_scale_size:
			_window.set_deferred("content_scale_size", _initial_scale_size)
	if _runner != null:
		_runner.shutdown()
		_save_ports.dispose()
	for action: StringName in _pad_bindings:
		InputMap.action_erase_event(action, _pad_bindings[action])
	if _menu_key != null:
		InputMap.erase_action(MENU_ACTION)
	if _details_key != null:
		InputMap.erase_action(DETAILS_ACTION)
