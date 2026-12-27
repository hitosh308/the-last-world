extends RefCounted
## Load released resources through their registry, or a developer-owned pack in the preview only.

const REQUIRED := "res://src/view/vsl/ui/exploration/illustrated/required_assets.json"
const REGISTRY := "res://assets/vsl/astera/harbor_illustration/registry.json"
const ROOT := "res://assets/vsl/astera/harbor_illustration/"
const LOCAL_PAIR := [
	"res://build/g1-harbor-art/private_r002/",
	"res://build/g1-harbor-art/private_r003/",
]
const PRIVATE_EXPORT_PAIR := [
	"res://tests/vsl/harbor-illustration/private_r002/",
	"res://tests/vsl/harbor-illustration/private_r003/",
]

var entries: Dictionary
var layout: Dictionary
var animation: Dictionary


static func release() -> RefCounted:
	var registry := document(REGISTRY)
	var rows: Array = registry.get("assets", [])
	if rows.is_empty():
		return null
	var catalog := new()
	for row: Dictionary in rows:
		if row.get("status") != "approved" or str(row.get("rights_ref", "")).is_empty():
			return null
		var key: String = row["key"]
		var path: String = row["res_path"]
		if catalog.entries.has(key) or not path.begins_with(ROOT) or not ResourceLoader.exists(path):
			return null
		catalog.entries[key] = row
	var contract := document(REQUIRED)
	var keys: Array = contract.get("keys", []) + contract.get("trial_keys", [])
	if keys.is_empty() or keys.size() != catalog.entries.size() or not keys.all(func(key: String) -> bool: return catalog.entries.has(key)):
		return null
	catalog.layout = document(ROOT + "layout.json")
	catalog.animation = document(ROOT + "animation.json")
	return catalog if (not catalog.layout.is_empty() and catalog.animation.get("water") is Dictionary
		and catalog.animation.get("characters") is Dictionary) else null


static func preview() -> RefCounted:
	for roots: Array in [LOCAL_PAIR, PRIVATE_EXPORT_PAIR]:
		var base := document(roots[0] + "index.json")
		var delta := document(roots[1] + "index.json")
		if base.size() != 165 or delta.size() != 37:
			continue
		var catalog := new()
		for name: String in base:
			catalog.entries[name] = base[name].merged({"res_path": roots[0] + name})
		for name: String in delta:
			catalog.entries["r003/" + name] = delta[name].merged({"res_path": roots[1] + name})
		catalog.layout = document(roots[0] + "layout_preview.json")
		catalog.animation = document(roots[0] + "animation_preview.json")
		if not catalog.layout.is_empty() and not catalog.animation.is_empty():
			return catalog
	return null


func texture(name: String) -> Texture2D:
	var path: String = entries[name]["res_path"]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	# Local preview inputs are deliberately ignored by import and by the normal exports.
	if path.begins_with(LOCAL_PAIR[0]) or path.begins_with(LOCAL_PAIR[1]):
		var image := Image.load_from_file(path)
		if image != null and not image.is_empty():
			return ImageTexture.create_from_image(image)
	return null


static func document(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}
