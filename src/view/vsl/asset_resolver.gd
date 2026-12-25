extends RefCounted
## Resolves assets from a ContentLoader-validated bundle.

const Data := preload("res://src/data/vsl/content_validation.gd")

var _assets: Dictionary


func _init(bundle: Dictionary) -> void:
	_assets = bundle["tables"]["assets"]


## Pass null only for an omitted optional reference. A supplied ID must always resolve.
func resolve(asset_id: Variant, expected_kind: String) -> Dictionary:
	if asset_id == null:
		return {"definition": null, "resource": null, "error": null}
	var field := "assets." + str(asset_id)
	var definition: Variant = _assets.get(asset_id) if Data.valid_id(asset_id) else null
	if definition == null or definition["kind"] != expected_kind:
		return _failure("invalid_reference", field, "Expected a registered %s asset." % expected_kind)

	# ContentLoader checks metadata, frame/clip geometry and cross references when building
	# the bundle. Recheck the physical resource here, even if it was cached at boot.
	var path: String = definition["res_path"]
	var resource_type := "Texture2D" if expected_kind in Data.IMAGE_KINDS else (
		"Font" if expected_kind == "font" else "AudioStream")
	if not Data.valid_path(path) or not Data.exact_path_case(path, true) or not ResourceLoader.exists(path):
		return _failure("invalid_resource", field + ".res_path", "Missing resource: " + path)
	var resource := ResourceLoader.load(path, resource_type, ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	if resource == null or not resource.is_class(resource_type):
		return _failure("invalid_resource", field + ".res_path", "Expected a loadable %s: %s" % [resource_type, path])
	if resource is Texture2D:
		var declared: Array = definition["size_px"]
		if resource.get_width() != declared[0] or resource.get_height() != declared[1]:
			return _failure("invalid_resource", field + ".size_px", "Texture dimensions differ from the asset definition.")
	return {"definition": definition, "resource": resource, "error": null}


static func _failure(code: String, path: String, message: String) -> Dictionary:
	return {"definition": null, "resource": null, "error": Data.error(code, path, message)}
