extends RefCounted
## Copy the source needed by a test project without loading production VSL data.

const PRODUCTION_DATA := "data/vsl"
const PROJECT_DIRECTORIES := ["assets", "data", "scenes", "src"]


static func create(source: String, destination: String, test_directories: Array) -> Error:
	for directory: String in PROJECT_DIRECTORIES + test_directories:
		var err := _copy_tree(source, destination, directory)
		if err != OK:
			return err
	return copy_file(source.path_join("project.godot"), destination.path_join("project.godot"))


static func _copy_tree(source: String, destination: String, relative: String) -> Error:
	var directory := DirAccess.open(source.path_join(relative))
	if directory == null:
		return DirAccess.get_open_error()
	for file in directory.get_files():
		var path := relative.path_join(file)
		var err := copy_file(source.path_join(path), destination.path_join(path))
		if err != OK:
			return err
	for child in directory.get_directories():
		var path := relative.path_join(child)
		if path != PRODUCTION_DATA:
			var err := _copy_tree(source, destination, path)
			if err != OK:
				return err
	return OK


static func copy_file(source: String, destination: String) -> Error:
	var err := DirAccess.make_dir_recursive_absolute(destination.get_base_dir())
	return DirAccess.copy_absolute(source, destination) if err == OK else err
