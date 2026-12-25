extends Control

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Save := preload("res://src/data/vsl/save_service.gd")
const Ports := preload("res://src/game/vsl/ui/start_save/ports.gd")
const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Flow := preload("res://src/game/vsl/ui/start_save/flow.gd")
const FLOW_SCENE := preload("res://scenes/vsl/ui/start_save/flow.tscn")
const MANIFEST := "res://tests/vsl/contracts/fixtures/launch/manifest.json"

const FULL_ROSTER := "res://tests/vsl/ui/start_save/full_roster.bin"

var flow: Flow
var host: Host
var service: Save
var ports: Ports
var runner: Runner
var open_menu: Button
var checkpoint: Button
var arrivals: Array[bool] = []
var _exploration: Control
var _watermark: Label


func _ready() -> void:
	theme = Tokens.shared(true)
	var loaded := Loader.load(MANIFEST)
	if loaded["error"] != null:
		push_error(str(loaded["error"]))
		get_tree().quit(1)
		return
	var content: Dictionary = loaded["bundle"]
	if OS.has_feature("web") and JavaScriptBridge.eval("new URLSearchParams(location.search).has('full_roster')"):
		var fixture := FileAccess.open(FULL_ROSTER, FileAccess.READ)
		if fixture == null:
			push_error("Missing full roster fixture: " + FULL_ROSTER)
			get_tree().quit(1)
			return
		content = fixture.get_var()
	var bundle := checkpoint_bundle(content)
	var world := World.new()
	host = Host.new(bundle, world)
	var party := Party.new(host, bundle)
	service = Save.new(bundle, host)
	runner = Runner.new(host, bundle, party, null, null, service, world)
	ports = Ports.new(bundle, host, party, runner, service)
	_make_exploration()

	flow = FLOW_SCENE.instantiate()
	add_child(flow)
	flow.run_ready.connect(_arrived)
	flow.navigation.depth_changed.connect(_depth_changed)
	flow.bind(ports)
	flow.open_title(_test_harbor(), Callable(), get_tree().quit)
	_watermark = Parts.label("検証用  /  仮背景・架空データ", &"HorizonMuted")
	_watermark.add_theme_color_override("font_color", Tokens.SURFACE)
	_watermark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_watermark.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_watermark)
	_watermark.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_watermark.offset_right = -20
	_watermark.offset_top = 14


func _make_exploration() -> void:
	var page := Parts.panel(&"HorizonPage")
	add_child(page)
	page.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	page.add_child(center)
	var column := VBoxContainer.new()
	center.add_child(column)
	column.add_child(Parts.label("探索ポート検証", &"HorizonTitle"))
	open_menu = Parts.button("メインメニュー", true)
	column.add_child(open_menu)
	open_menu.pressed.connect(func() -> void:
		if flow.navigation.input_is_released():
			flow.open_menu(open_menu))
	checkpoint = Parts.button("検証チェックポイントへ")
	column.add_child(checkpoint)
	checkpoint.pressed.connect(func() -> void:
		runner.start(checkpoint_trigger(host))
		checkpoint.disabled = host.snapshot()["checkpoint_id"] == "goal")
	_exploration = page
	_exploration.hide()


func _arrived(restored: bool) -> void:
	arrivals.append(restored)
	_exploration.show()
	checkpoint.disabled = host.snapshot()["checkpoint_id"] == "goal"
	open_menu.grab_focus()


func _depth_changed(depth: int) -> void:
	if _watermark != null:
		_watermark.visible = flow.navigation.top() is Flow.Title
	_exploration.visible = depth == 0 and not arrivals.is_empty()


func _input(event: InputEvent) -> void:
	if flow != null and flow.consume_input(event):
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if runner != null:
		runner.poll()
		open_menu.disabled = host.locked()
	if not OS.has_feature("web") or flow == null:
		return
	var top := flow.navigation.top()
	var buttons := {}
	if top is Flow.Title:
		buttons = {"new": top.new_game, "resume": top.resume}
	elif top is Flow.Menu:
		buttons = {"save": top.save, "load": top.load_game, "back": top.back}
	elif top is Flow.Slots:
		buttons = {"action": top.action, "auto": top.rows["auto"], "manual": top.rows["manual"],
			"back": top.back, "refresh": top.refresh}
		if top.auto_retry.visible:
			buttons["retry_auto"] = top.auto_retry
	elif top is Flow.Confirm:
		buttons = {"confirm": top.confirm_button, "cancel": top.cancel_button}
	elif not arrivals.is_empty():
		buttons = {"menu": open_menu, "checkpoint": checkpoint}
	var projected := {}
	for key in buttons:
		var button: Button = buttons[key]
		var rect := button.get_global_rect()
		projected[key] = {"x": rect.get_center().x, "y": rect.get_center().y,
			"focused": button.has_focus(), "disabled": button.disabled, "text": button.text}
	var note: String = top.status.text if top is Flow.Title or top is Flow.Slots else ""
	JavaScriptBridge.get_interface("window").startSaveProbe = JSON.stringify({
		"buttons": projected, "status": note, "arrivals": arrivals, "size": [size.x, size.y],
		"auto": top.auto_status.text if top is Flow.Menu or top is Flow.Slots else "",
		"active": top.active.get_child_count() if top is Flow.Menu else 0,
		"standby": top.standby.get_child_count() if top is Flow.Menu else 0})


static func checkpoint_bundle(source: Dictionary) -> Dictionary:
	var bundle := source.duplicate(true)
	# Use existing content and EventRunner steps, without a battle dependency in the UI fixture.
	var event: Dictionary = bundle["tables"]["events"]["clear_lookout"]
	event["map_id"] = "glade"
	event["trigger"] = {"kind": "map_entered", "source_id": "start"}
	event["conditions"] = []
	event["steps"] = [
		{"kind": "grant_reward", "reward_id": "lookout_reward"},
		{"kind": "set_node", "scenario_node_id": "goal"},
		{"kind": "travel", "map_id": "lookout", "spawn_id": "goal"},
		{"kind": "set_checkpoint", "checkpoint_id": "goal"},
	]
	return bundle


static func checkpoint_trigger(run: Host) -> Dictionary:
	return {"kind": "map_entered", "source_id": "start", "map_id": "glade",
		"map_entry_token": run.map_entry_token()}


static func _test_harbor() -> Texture2D:
	# Synthetic placement fixture. No title design image or production art is embedded.
	var canvas := Image.create_empty(640, 560, false, Image.FORMAT_RGB8)
	for y in 341:
		var t := float(y) / 340.0
		var color := Color("#11263f").lerp(Color("#cb8878"), pow(t, 2.6))
		canvas.fill_rect(Rect2i(0, y, 640, 1), color)
	for y in range(341, 560):
		var color := Color("#62728a").lerp(Color("#162c42"), float(y - 341) / 219.0)
		canvas.fill_rect(Rect2i(0, y, 640, 1), color)
	var random := RandomNumberGenerator.new()
	random.seed = 40
	for index in 115:
		var pos := Vector2i(random.randi_range(135, 635), random.randi_range(5, 242))
		var span := 2 if index % 11 == 0 else 1
		canvas.fill_rect(Rect2i(pos, Vector2i(span, span)), Color("#d1c0ad"))
	for index in 31:
		var x := 297 + index * 11
		var height := random.randi_range(12, 30) + int(index * 1.2)
		canvas.fill_rect(Rect2i(x, 347 - height, 10, height), Color("#263749"))
		if index % 3 == 0:
			canvas.fill_rect(Rect2i(x + 3, 350 - height, 2, 3), Color("#e0aa66"))
	canvas.fill_rect(Rect2i(297, 347, 343, 9), Color("#263749"))
	canvas.fill_rect(Rect2i(538, 277, 12, 56), Color("#233649"))
	canvas.fill_rect(Rect2i(535, 269, 18, 10), Color("#4a586b"))
	canvas.fill_rect(Rect2i(539, 271, 10, 4), Color("#e0aa66"))
	for index in 15:
		var y := 360 + index * 9
		canvas.fill_rect(Rect2i(random.randi_range(290, 525), y,
			random.randi_range(15, 72), 1), Color("#aa8180"))
	return ImageTexture.create_from_image(canvas)
