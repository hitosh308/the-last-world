extends Node
## Owns the standalone screen's input bridge. The controller still drives all world rules.

const Host := preload("res://src/game/vsl/run_host.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const View := preload("res://src/view/vsl/ui/exploration/exploration_h2.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")
const Growth := preload("res://src/domain/lynx/growth_rules.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const AsteraNavigation := preload("res://src/game/vsl/ui/exploration/astera_navigation.gd")
const FirstMoveHint := preload("res://src/game/vsl/ui/exploration/first_move_hint.gd")

signal menu_requested
signal details_requested

enum Owner { EXPLORATION, PRESENTATION, BATTLE, MENU, OTHER }

const RELEASE_ACTIONS := [&"ui_left", &"ui_right", &"ui_up", &"ui_down", &"ui_accept", &"ui_cancel"]

var _view: View
var _controller: Controller
var _host: Host
var _runner: Runner
var _bundle: Dictionary
var _objective_for: Callable
var _leader_for: Callable
var _characters := {}
var _astera_navigation := AsteraNavigation.new()
var _navigation_snapshot := {}
var _navigation_summary := ""

var _owner := Owner.EXPLORATION
var _world_has_input := false
var _release_required := false
var _frame := {}
var _entry_token := ""
var _nearby := ""
var _target := ""
var _click := {}
var _accept_hint := ""
var _menu_enabled := false
var _menu_action: StringName
var _details_action: StringName
var _pad_controls := false
var _first_move := FirstMoveHint.new()
var _moved := false
var _feet := Vector2.ZERO


## Bind before controller.configure(). For an existing controller, bind it with automatic_input
## already disabled so two drivers never compete in the same physics frame.
func bind(view: View, controller: Controller, host: Host, runner: Runner, bundle: Dictionary,
		objective_for := Callable(), leader_for := Callable()) -> void:
	assert(_host == null)
	_view = view
	_controller = controller
	_host = host
	_runner = runner
	_bundle = bundle
	_objective_for = objective_for
	_leader_for = leader_for
	for character: Dictionary in bundle["tables"]["characters"].values():
		_characters[character["growth_character_id"]] = character
	_accept_hint = key_hint(&"ui_accept")
	_controller.automatic_input = false
	# In manual mode tick() polls the runner. The bridge also polls while an overlay is active.
	_controller.set_physics_process(false)
	_controller.world_changed.connect(_show_world)
	_controller.position_changed.connect(_show_position)
	_view.menu_requested.connect(_request_menu)
	_view.details_requested.connect(_request_details)
	_runner.finished.connect(_on_event_finished)
	_view.configure_art(bundle)
	_show_world(host.projection())
	var location: Dictionary = host.snapshot()["location"]
	_show_position(location, Rules.nearest_target(_frame, location["position_cell"], runner.interaction_radius))
	_sync_input()


## The shell calls this synchronously when opening or closing its foreground route.
## The RunHost lock independently blocks exploration, including transitions within an event.
func set_input_owner(owner: Owner) -> void:
	if owner == _owner:
		return
	_owner = owner
	_release_required = true
	_click.clear()
	if _host != null:
		_sync_input()


## The joining shell supplies an existing InputMap action if it has a menu shortcut.
func set_menu_available(enabled: bool, action: StringName = &"") -> void:
	_menu_enabled = enabled
	_menu_action = action if InputMap.has_action(action) else &""
	_show_menu_hint()


func set_details_available(action: StringName) -> void:
	_details_action = action if InputMap.has_action(action) else &""
	_view.enable_details(_details_action != &"")


func enable_initial_move_hint() -> void:
	_first_move.active = not FirstMoveHint.profile_has_seen()


func set_pad_controls(pad: bool) -> void:
	if _pad_controls == pad:
		return
	_pad_controls = pad
	_show_menu_hint()
	_show_target(true)
	_update_move_hint(0.0)


func _show_menu_hint() -> void:
	var key := "Start" if _pad_controls and _menu_action != &"" else key_hint(_menu_action)
	_view.set_menu_hint(_menu_enabled, "メニュー [%s]" % key if not key.is_empty() else "メニュー")


## Call when an external display provider becomes available between host commits.
func refresh_status() -> void:
	var snapshot := _host.snapshot()
	var objective: Variant = _objective_for.call(snapshot.duplicate(true)) if _objective_for.is_valid() else null
	_navigation_snapshot = snapshot
	_navigation_summary = objective.strip_edges() if objective is String else ""
	_view.show_status(_leader(snapshot["growth"]), _navigation_summary)
	_show_navigation(snapshot["location"])


func _physics_process(delta: float) -> void:
	if _host == null:
		return
	_sync_input()
	if not _world_has_input:
		_update_move_hint(delta)
		_runner.poll()
		_sync_input()
		return

	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var accept := Input.is_action_pressed("ui_accept")
	if _release_required:
		if _input_held():
			_update_move_hint(delta)
			_runner.poll()
			return
		_release_required = false
		_show_target()
	_update_move_hint(delta)

	var direction := Vector2i.ZERO
	if not input.is_zero_approx():
		if absf(input.x) >= absf(input.y):
			direction.x = int(signf(input.x))
		else:
			direction.y = int(signf(input.y))

	if not _click.is_empty():
		var pending := _click
		_click = {}
		if (pending["entry"] == _host.map_entry_token() and pending["id"] == _target
				and _can_interact(_target)):
			# Use the controller's existing interaction edge and precedence. Keep the click
			# stationary so it cannot activate a different target after moving this frame.
			_controller.tick(Vector2i.ZERO, 0.0, true)
			_view.stop_walk()
			_sync_input()
			return
	_controller.tick(direction, _controller.speed_cells_per_second * delta, accept)
	if direction == Vector2i.ZERO:
		_view.stop_walk()
	_sync_input()


func _update_move_hint(delta: float) -> void:
	var ready := _world_has_input and not _release_required
	if _first_move.advance(delta, ready, ready and _target.is_empty(), _moved):
		FirstMoveHint.record_profile()
	_view.set_move_hint(("十字キー　移動" if _pad_controls else "方向キー　移動")
		if _first_move.active and ready else "")


func _input_held() -> bool:
	for action in RELEASE_ACTIONS:
		if Input.is_action_pressed(action):
			return true
	return (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		or (_menu_action != &"" and Input.is_action_pressed(_menu_action))
		or (_details_action != &"" and Input.is_action_pressed(_details_action)))


func _unhandled_input(event: InputEvent) -> void:
	if _host == null or not _world_has_input or _release_required or _host.locked():
		return
	if event is InputEventMouseButton and _view.is_over_minimap(event.position):
		get_viewport().set_input_as_handled()
		return
	if _menu_enabled and _menu_action != &"" and event.is_action_pressed(_menu_action):
		get_viewport().set_input_as_handled()
		_request_menu()
	elif _details_action != &"" and event.is_action_pressed(_details_action, false, true):
		get_viewport().set_input_as_handled()
		_request_details()
	elif (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
			and event.pressed and not event.double_click and not _target.is_empty()
			and not Input.is_action_pressed("ui_accept")):
		var clicked: Variant = _view.viewport_to_cell(event.position)
		var placement: Dictionary = _frame["interaction_targets"][_target]
		if clicked == Data.cell_key(placement["cell"]):
			_click = {"id": _target, "entry": _entry_token}
			get_viewport().set_input_as_handled()


func _request_menu() -> void:
	if _menu_enabled and _world_has_input and not _release_required and not _host.locked():
		menu_requested.emit()


func _request_details() -> void:
	if _details_action != &"" and _world_has_input and not _release_required and not _host.locked():
		details_requested.emit()


func _sync_input() -> void:
	var available := _owner == Owner.EXPLORATION and not _host.locked()
	if available == _world_has_input:
		return
	_world_has_input = available
	if not available:
		_release_required = true
		_click.clear()
		_view.stop_walk()
	_view.set_hud_visible(available)
	_show_target()


func _on_event_finished(_reply: Dictionary) -> void:
	_sync_input()
	_show_target()


func _show_world(frame: Dictionary) -> void:
	_frame = frame
	_view.show_world(frame)
	refresh_status()


func _show_position(location: Dictionary, nearby: String) -> void:
	var token := _host.map_entry_token()
	var position: Array = location["position_cell"]
	var feet := Vector2(position[0], position[1])
	if _first_move.active and token == _entry_token and feet != _feet:
		_moved = true
	_feet = feet
	_view.show_position(location, _controller.speed_cells_per_second, token != _entry_token)
	_entry_token = token
	_nearby = nearby
	_show_navigation(location)
	_show_target()


func _show_navigation(location: Dictionary) -> void:
	var model := _astera_navigation.project(_frame, _navigation_snapshot, location, _host.map_entry_token(),
		_bundle, _navigation_summary, _runner.interaction_radius)
	_view.show_minimap(model, location)


func _show_target(force := false) -> void:
	var id := _nearby if _world_has_input and not _release_required and _can_interact(_nearby) else ""
	if id == _target and not force:
		return
	_target = id
	var caption := ""
	if not id.is_empty():
		var placement: Dictionary = _frame["interaction_targets"][id]
		var action := "調べる"
		match _frame["map"]["id"]:
			"astera_lab":
				if id == "fogged_window":
					action = "曇った窓を調べる"
			"astera_harbor":
				if id in ["bakery_alley", "upper_alley"]:
					action = "裏道に入る"
				elif id == "child_trapped":
					action = "赤帽子の子を助ける"
				elif id == "hill_route":
					action = "丘の観測所へ向かう"
			"astera_backstreet":
				if id == "east_exit":
					action = "港へ出る"
				elif id == "west_exit":
					action = "パン屋へ戻る"
		if placement["kind"] == "npc":
			var npc: Dictionary = _bundle["tables"]["npcs"][placement["npc_id"]]
			action = "%sと話す" % npc["name"]
		var key := "A" if _pad_controls else _accept_hint
		caption = "[%s]  %s" % [key, action] if not key.is_empty() else action
	_view.show_target(id, caption)


func _can_interact(id: String) -> bool:
	if id.is_empty() or not _frame["interaction_targets"].has(id):
		return false
	var trigger := {"kind": "interact", "source_id": id, "map_id": _frame["map"]["id"],
		"map_entry_token": _host.map_entry_token()}
	return _runner.select(trigger, _host.snapshot(), _bundle) != null


func _leader(growth: Dictionary) -> Dictionary:
	var id: Variant = _leader_for.call(growth.duplicate(true)) if _leader_for.is_valid() else null
	if id == null:
		for unit: Variant in growth["active_slots"]:
			if unit != null:
				id = unit
				break
	if not growth["members"].has(id):
		return {}
	var member: Dictionary = growth["members"][id]
	var character: Dictionary = _characters[member["character_id"]]
	var catalogs: Dictionary = _bundle["catalogs"]
	var facts := Growth.member_facts(id, growth, catalogs["growth"], catalogs["battle"])
	return {"name": character["name"], "asset_id": character["sprite_asset_id"], "hp": member["hp"],
		"ap": member["ap"], "max_hp": facts["stats"]["max_hp"], "max_ap": facts["stats"]["max_ap"]}


static func key_hint(action: StringName) -> String:
	if action != &"":
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				return event.as_text()
	return ""
