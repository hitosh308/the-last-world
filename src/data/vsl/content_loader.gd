extends RefCounted

const Validation := preload("res://src/data/vsl/content_validation.gd")
const Battle := preload("res://src/data/battle/battle_catalog.gd")
const Lynx := preload("res://src/data/battle/lynx_battle_data.gd")
const Growth := preload("res://src/data/lynx/growth_catalog.gd")
const Equipment := preload("res://src/data/equipment/equipment_catalog.gd")
const MANIFEST_PATH := "res://data/vsl/manifest.json"


## ContentBundle is a recursively read-only Dictionary. Table values are indexed by ID.
static func load(path: String = MANIFEST_PATH) -> Dictionary:
	var manifest := _read_json(path)
	if manifest["error"] != null:
		return {"bundle": null, "error": manifest["error"]}
	var check := Validation.new()
	if not check.manifest(manifest["value"], path):
		return {"bundle": null, "error": check.problem}

	var bundle: Dictionary = manifest["value"].duplicate(true)
	bundle["tables"] = {}
	for kind in Validation.SCHEMAS:
		var table_path: String = manifest["value"]["tables"][kind]
		var table := _read_json(table_path)
		if table["error"] != null:
			return {"bundle": null, "error": table["error"]}
		bundle["tables"][kind] = check.index_table(kind, table["value"], table_path)
		if check.problem != null:
			return {"bundle": null, "error": check.problem}

	var catalogs := _catalogs(manifest["value"]["catalogs"])
	if catalogs["error"] != null:
		return {"bundle": null, "error": catalogs["error"]}
	bundle["catalogs"] = catalogs["value"]
	if not check.references(bundle, manifest["value"]["tables"], manifest["value"]["catalogs"], path):
		return {"bundle": null, "error": check.problem}
	bundle["schema_version"] = int(bundle["schema_version"])
	bundle["content_version"] = int(bundle["content_version"])
	Validation.freeze(bundle)
	return {"bundle": bundle, "error": null}


static func _read_json(path: String) -> Dictionary:
	if not Validation.valid_path(path):
		return {"value": null, "error": Validation.error("invalid_path", path, "Expected a canonical res:// file path.")}
	if not Validation.exact_path_case(path):
		return {"value": null, "error": Validation.error("missing_file", path, "JSON file is missing or its path case differs.")}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"value": null, "error": Validation.error("missing_file", path, "Cannot open JSON file.")}
	var bytes := file.get_buffer(file.get_length())
	var body := bytes.get_string_from_utf8()
	if body.to_utf8_buffer() != bytes:
		return {"value": null, "error": Validation.error("invalid_json", path, "Expected valid UTF-8.")}
	var json := JSON.new()
	if json.parse(body) != OK:
		return {"value": null, "error": Validation.error("invalid_json", path,
			"Line %d: %s" % [json.get_error_line(), json.get_error_message()])}
	return {"value": json.data, "error": null}


static func _catalogs(paths: Dictionary) -> Dictionary:
	var out := {}
	for kind in paths:
		# Use the same path and encoding checks for legacy catalogs.
		var source := _read_json(paths[kind])
		if source["error"] != null:
			return source
		out[kind] = source["value"]
	var battle := Battle.Validation.validate_catalog(out["battle"])
	if battle["error"] != null:
		return _catalog_error(battle["error"], paths["battle"])
	var rules := Lynx.validate_rules(out["lynx_rules"], battle["catalog"])
	if rules["error"] != null:
		return _catalog_error(rules["error"], paths["lynx_rules"])
	var growth := Growth.validate(out["growth"], battle["catalog"])
	if growth["error"] != null:
		return _catalog_error(growth["error"], paths["growth"])
	var equipment := Equipment.validate(out["equipment"], growth["catalog"]["jobs"], battle["catalog"]["enemies"])
	if equipment["error"] != null:
		return _catalog_error(equipment["error"], paths["equipment"])
	out["battle"] = battle["catalog"]
	out["lynx_rules"] = rules["rules"]
	out["growth"] = growth["catalog"]
	out["equipment"] = equipment["catalog"]
	out["growth"]["equipment"] = out["equipment"]
	if out.has("growth_initial") and not out["growth_initial"] is Dictionary:
		return {"value": null, "error": Validation.error("invalid_catalog", paths["growth_initial"],
			"Expected an initial data object.")}
	return {"value": out, "error": null}


static func _catalog_error(problem: Dictionary, path: String) -> Dictionary:
	var field: Variant = problem.get("path")
	var diagnostic_path := ("%s:%s" % [path, field]) if field != null else path
	return {"value": null, "error": Validation.error(problem["code"], diagnostic_path, problem["message"])}
