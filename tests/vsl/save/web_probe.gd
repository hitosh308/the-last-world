extends Node

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Service := preload("res://src/data/vsl/save_service.gd")

var _results := {}


func _ready() -> void:
	if not OS.has_feature("web"):
		return
	var window := JavaScriptBridge.get_interface("window")
	await _exercise()
	window.vslSaveProbe = JSON.stringify(_results)


func _exercise() -> void:
	var content := Loader.load("res://tests/vsl/contracts/fixtures/manifest.json")
	_results["fixture"] = content["error"] == null
	if not _results["fixture"]:
		return
	var bundle: Dictionary = content["bundle"]
	var host := Host.new(bundle, World.new())
	_results["initialize"] = host.initialize(Party.new(host, bundle))["error"] == null
	var service := Service.new(bundle, host, 1500)
	JavaScriptBridge.eval("""
		window.probeBridge = window.theLastWorldVslSave;
		delete window.theLastWorldVslSave;
	""")
	var missing := await service.load("manual")
	_results["missing_bridge"] = missing.get("reason") == "missing_web_bridge"
	JavaScriptBridge.eval("window.theLastWorldVslSave = window.probeBridge")
	var empty := await service.load("manual")
	_results["empty"] = empty["status"] == "empty"
	if not _results["empty"]:
		return
	var captured := service.capture_manual()
	var saved := await service.save("manual", captured["candidate"], empty["expected"], "wasm-manual-1")
	_results["first_commit"] = saved.get("generation") == 1
	if not _results["first_commit"]:
		return
	JavaScriptBridge.eval("""
		window.theLastWorldVslSave = {
			version: 1,
			request(action, slot, expected, replacement, callback) {
				window.probeBridge.request(action, slot, expected, replacement, (result) => {
					if (action === "commit") {
						setTimeout(() => callback(result), 2200);
					} else {
						callback(result);
					}
				});
			}
		};
	""")
	var lost := await service.save("manual", captured["candidate"], saved["expected"], "wasm-manual-2")
	_results["lost_callback"] = lost["status"] == "unconfirmed"
	var confirmed := await service.reconcile("manual", "wasm-manual-2")
	_results["readback"] = confirmed.get("generation") == 2
	await get_tree().create_timer(1.0).timeout
	var restored := await service.load("manual")
	_results["roundtrip"] = restored.get("candidate") == captured["candidate"] and restored.get("generation") == 2
	_results["independent_auto"] = (await service.load("auto"))["status"] == "empty"
