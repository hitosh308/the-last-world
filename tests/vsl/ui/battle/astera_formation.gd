extends Control
## Runs the Astera battle scene and real session with a fixture-only starting party.

const Loader := preload("res://src/data/vsl/content_loader.gd")
const InitialParty := preload("res://src/domain/vsl/party_join.gd")
const Growth := preload("res://src/domain/lynx/growth_domain.gd")
const LynxParty := preload("res://src/game/battle_integration/lynx_party.gd")
const Attempt := preload("res://src/game/battle_integration/battle_attempt.gd")
const Binding := preload("res://src/game/vsl/ui/battle/horizon_battle_binding.gd")
const View := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const Resolver := preload("res://src/view/vsl/asset_resolver.gd")
const KAI := "astera_kai"
const ART := "art/astera_aimed_cut"
const CAPTURE_MOTION := 0.60

var _battle: Control
var _view: View
var _hold_cast := false
var _cast_held := false
var _web_setup: JavaScriptObject
var _base_bundle: Dictionary


func _ready() -> void:
	var count := 1
	var enemy_count := 1
	if OS.has_feature("web"):
		count = int(JavaScriptBridge.eval("new URLSearchParams(location.search).get('count') || '1'"))
		enemy_count = int(JavaScriptBridge.eval("new URLSearchParams(location.search).get('enemies') || '1'"))
		_hold_cast = JavaScriptBridge.eval("new URLSearchParams(location.search).has('hold_cast')")
		var window := get_window()
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		window.size_changed.connect(_resize_web.bind(window))
		_resize_web(window)
		_web_setup = JavaScriptBridge.create_callback(_setup_from_browser)
		JavaScriptBridge.get_interface("window").asteraFormationSetup = _web_setup
	else:
		var args := OS.get_cmdline_user_args()
		if not args.is_empty():
			count = int(args[0])
		if args.size() > 1:
			enemy_count = int(args[1])
	var loaded := Loader.load("res://data/vsl/manifest.json")
	if loaded["error"] != null:
		_fail(loaded["error"])
		return
	_base_bundle = loaded["bundle"]
	if not _verify_art(_base_bundle):
		return
	_start(clampi(count, 1, 4), clampi(enemy_count, 1, 4))


func _setup_from_browser(args: Array) -> void:
	_start.call_deferred(clampi(int(args[0]), 1, 4), clampi(int(args[1]), 1, 4))


func _start(count: int, enemy_count: int) -> void:
	if is_instance_valid(_battle):
		remove_child(_battle)
		_battle.queue_free()
		_battle = null
		_view = null
	_cast_held = false
	var bundle := _base_bundle.duplicate(true)
	var initial := InitialParty.initial("astera_initial", bundle)
	if initial["error"] != null:
		_fail(initial["error"])
		return
	var encounter: Dictionary = bundle["tables"]["encounters"]["astera_black_beast"]
	var catalogs: Dictionary = bundle["catalogs"]
	var growth: Dictionary = initial["state"].duplicate(true)
	var prepared := LynxParty.prepare_start(growth, catalogs["growth"], catalogs["battle"],
		Growth, encounter["formation_id"], "astera-formation-evidence")
	if prepared["error"] != null:
		_fail(prepared["error"])
		return
	_add_rehearsal_members(bundle, prepared, growth, count)
	_add_rehearsal_enemies(bundle, encounter["formation_id"], enemy_count)
	var extension := {"context": prepared["context"], "rules": catalogs["lynx_rules"]}
	# A fixed seed puts Kai first for every party size so the opening HP/AP stay comparable.
	var created := Attempt.prepare(prepared["start"], catalogs["battle"], 1, extension)
	if created["error"] != null:
		_fail(created["error"])
		return
	var attempt: Attempt = created["attempt"]
	var request := {"battle_id": attempt.start["battle_id"], "attempt": 1, "encounter_id": encounter["id"],
		"run_token": "formation-evidence", "base_revision": 0}
	var owner := {"scene": attempt.scene, "battle": attempt, "get_result_view": func(_id: Dictionary) -> Dictionary:
		return {}}
	if not Binding.install(request, owner, catalogs, get_tree().quit, bundle, growth):
		attempt.scene.free()
		_fail("HORIZON battle binding failed.")
		return
	_battle = attempt.scene
	_view = _battle.get_node("View")
	add_child(_battle)
	_battle.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if not _view.astera_art.illustrated:
		_fail("The approved illustrated AssetDefs must resolve on this route.")


func _verify_art(bundle: Dictionary) -> bool:
	var resolver := Resolver.new(bundle)
	var art_count := 0
	for id: String in bundle["tables"]["assets"]:
		if not id.begins_with("astera_battle_illustrated_"):
			continue
		var kind := "effect_texture" if id.begins_with("astera_battle_illustrated_fx_") else "battle_sprite"
		if resolver.resolve(id, kind)["error"] != null:
			_fail("Cannot load " + id)
			return false
		art_count += 1
	if art_count != 25:
		_fail("Expected 25 illustrated battle assets, found %d" % art_count)
		return false
	return true


func _resize_web(window: Window) -> void:
	var dpr := maxf(1.0, float(JavaScriptBridge.eval("window.devicePixelRatio")))
	var logical := Vector2i((Vector2(window.size) / dpr).round())
	if logical != Vector2i.ZERO and window.content_scale_size != logical:
		window.content_scale_size = logical


func _add_rehearsal_members(bundle: Dictionary, prepared: Dictionary, growth: Dictionary, count: int) -> void:
	var characters: Dictionary = bundle["catalogs"]["battle"]["characters"]
	var records: Dictionary = bundle["tables"]["characters"]
	var start: Dictionary = prepared["start"]
	var profiles: Dictionary = prepared["context"]["party_by_unit"]
	var source_lynx: String = start["party"][0]["lynx_id"]
	for slot in range(1, count):
		var id := "evidence_front_%d" % (slot + 1)
		var companion := "evidence_lynx_%d" % (slot + 1)
		var definition: Dictionary = characters[KAI].duplicate(true)
		definition["name"] = "検証前衛%d" % (slot + 1)
		characters[id] = definition
		records[id] = records[KAI].merged({"battle_character_id": id}, true)
		start["party"].append(start["party"][0].merged({"unit_id": id, "character_id": id,
			"lynx_id": companion, "lynx_name": "検証用", "hp": 68 - 8 * slot, "ap": 10 - slot}, true))
		start["active_slots"][slot] = id
		var profile: Dictionary = profiles[KAI].duplicate(true)
		profile["lynx_instance_id"] = companion
		profile["stats"]["speed"] = 1
		profiles[id] = profile
		growth["owned_lynxes"][companion] = growth["owned_lynxes"][source_lynx].duplicate(true)


func _add_rehearsal_enemies(bundle: Dictionary, formation_id: String, count: int) -> void:
	var catalog: Dictionary = bundle["catalogs"]["battle"]
	var slots: Array = catalog["formations"][formation_id]["enemy_slots"]
	var original_id: String = slots[0]["enemy_id"]
	var records: Dictionary = bundle["tables"]["enemies"]
	for index in range(2, count + 1):
		var id := "evidence_beast_%d" % index
		var definition: Dictionary = catalog["enemies"][original_id].duplicate(true)
		definition["name"] = "検証獣%d" % index
		definition["stats"]["speed"] = 1
		catalog["enemies"][id] = definition
		records[id] = records[original_id].merged({"battle_enemy_id": id}, true)
		slots.append({"unit_id": id, "enemy_id": id})


func _process(_delta: float) -> void:
	if not OS.has_feature("web") or not is_instance_valid(_view):
		return
	var stage := _view._stage
	var cast: Dictionary = stage._effect
	if (_hold_cast and not _cast_held and cast.get("option_id") == ART
			and cast.get("id") == KAI and cast.get("motion") == "cast"):
		# Pause an actual accepted action at a readable frame for the screenshot.
		_battle.get_node("PlaybackTimer").paused = true
		stage._tween.pause()
		stage._set_motion(CAPTURE_MOTION)
		_cast_held = true
	var focus := _view.get_viewport().gui_get_focus_owner()
	var state := {"stage": _box(stage.get_global_rect()), "units": {}, "slots": [],
		"captions": {}, "view": _box(_view.get_global_rect()), "focus": str(focus.name) if focus != null else "",
		"palette": _box(_view._palette.get_global_rect()), "choices": _box(_view._choices_panel.get_global_rect()),
		"choices_visible": _view._choices_panel.visible, "request": _view._request.get("request_id", ""),
		"actor": _view._request.get("actor_id", ""), "actor_label": _view._actor.text, "targets": stage._targets,
		"pads": Input.get_connected_joypads(),
		"feedback": _box(_view._status.get_parent().get_parent().get_global_rect()),
		"dock": _box(_view._cards.get_global_rect()), "buttons": {}, "cast_held": _cast_held,
		"cast_option": stage._effect.get("option_id", ""), "cast_targets": stage._effect.get("targets", []),
		"motion": stage._motion, "enemies": _view._snapshot.get("enemy_order", [])}
	for id: String in stage._units:
		var bounds: Rect2 = stage._units[id]
		bounds.position += stage.global_position
		state["units"][id] = _box(bounds)
		state["captions"][id] = stage.illustrated_caption(id, stage._units[id])
	for slot: Control in _view._cards.get_children():
		var panel: Control = slot.get_child(0)
		var caption: Label = panel.find_child("StatusState", true, false)
		state["slots"].append({"box": _box(slot.get_global_rect()), "panel": str(panel.name),
			"panel_box": _box(panel.get_global_rect()), "state": caption.text if caption != null else ""})
	_measure_buttons(_view, state["buttons"])
	JavaScriptBridge.eval("window.asteraFormation = " + JSON.stringify(state))


func _measure_buttons(node: Node, buttons: Dictionary) -> void:
	if node is Control and not node.is_visible_in_tree():
		return
	if node is Button:
		buttons[str(node.name)] = {"text": node.text, "disabled": node.disabled, "box": _box(node.get_global_rect())}
	for child: Node in node.get_children():
		_measure_buttons(child, buttons)


func _box(rect: Rect2) -> Array[float]:
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]


func _fail(error: Variant) -> void:
	push_error(str(error))
	get_tree().quit(1)
