extends RefCounted
## The hint budget starts on the first frame with exploration input available.

const MIN_VISIBLE := 2.0
const MAX_ELAPSED := 8.0
const PROFILE_FILE := "user://vsl-first-move-hint"

var active := false
var _started := false
var _elapsed := 0.0
var _visible_time := 0.0


func advance(delta: float, input_ready: bool, visible: bool, moved: bool) -> bool:
	if not active:
		return false
	_started = _started or input_ready
	if not _started:
		return false
	_elapsed += delta
	if visible:
		_visible_time += delta
	if _elapsed < MAX_ELAPSED and (not moved or _visible_time < MIN_VISIBLE):
		return false
	active = false
	return true


static func profile_has_seen() -> bool:
	if OS.has_feature("web"):
		return JavaScriptBridge.eval("""(() => {
			try { return localStorage.getItem("the-last-world-vsl-first-move-hint") === "1"; }
			catch { return false; }
		})()""") == true
	return FileAccess.file_exists(PROFILE_FILE)


static func record_profile() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""(() => {
			try { localStorage.setItem("the-last-world-vsl-first-move-hint", "1"); }
			catch {}
		})()""")
		return
	var file := FileAccess.open(PROFILE_FILE, FileAccess.WRITE)
	if file != null:
		file.store_8(1)
