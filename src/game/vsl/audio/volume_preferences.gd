extends RefCounted

const PROFILE := "user://vsl-audio.cfg"
const DEFAULTS := {"music": 100, "effects": 100}

var levels: Dictionary = DEFAULTS.duplicate()


func read() -> void:
	levels = DEFAULTS.duplicate()
	var stored: Variant
	if OS.has_feature("web"):
		var encoded: Variant = JavaScriptBridge.eval("""(() => {
			try { return localStorage.getItem("the-last-world-vsl-audio"); }
			catch { return null; }
		})()""")
		var parsed := JSON.new()
		if encoded is String and parsed.parse(encoded) == OK:
			stored = parsed.data
	else:
		var config := ConfigFile.new()
		if config.load(PROFILE) == OK:
			stored = {"music": config.get_value("audio", "music", 100),
				"effects": config.get_value("audio", "effects", 100)}
	if not stored is Dictionary:
		return
	for key: String in DEFAULTS:
		var level: Variant = stored.get(key, DEFAULTS[key])
		if (level is int or level is float) and is_finite(float(level)) and level >= 0 and level <= 100:
			levels[key] = roundi(level)


func set_level(key: String, level: int) -> bool:
	if not DEFAULTS.has(key):
		return false
	levels[key] = clampi(level, 0, 100)
	if OS.has_feature("web"):
		var script := """(() => {
			try { localStorage.setItem("the-last-world-vsl-audio", %s); return true; }
			catch { return false; }
		})()""" % JSON.stringify(JSON.stringify(levels))
		return JavaScriptBridge.eval(script) == true
	var config := ConfigFile.new()
	for channel: String in levels:
		config.set_value("audio", channel, levels[channel])
	return config.save(PROFILE) == OK
