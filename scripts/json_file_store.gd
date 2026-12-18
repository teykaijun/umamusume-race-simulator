extends RefCounted
## Verified local JSON files shared by race scenarios and individual Uma builds.
const SetupStore = preload("res://scripts/setup_store.gd")
const MAX_BYTES: int = 16 * 1024 * 1024

static func decode(text: String, validator: Callable) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_BYTES: return _failure("JSON files must be under 16 MB.")
	# Use a code point: a leading BOM literal is normalized in exported bytecode.
	var source: String = text.substr(1) if not text.is_empty() and text.unicode_at(0) == 0xfeff else text
	var json := JSON.new()
	if json.parse(source) != OK:
		return _failure("The JSON could not be read (line %d): %s" % [json.get_error_line() + 1, json.get_error_message()])
	return validator.call(json.data)

static func read_file(path: String, validator: Callable) -> Dictionary:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null: return _failure("The JSON file could not be opened. Check that it still exists and is accessible.")
	if file.get_length() > MAX_BYTES:
		file.close()
		return _failure("JSON files must be under 16 MB.")
	var text: String = file.get_as_text()
	var error: Error = file.get_error()
	file.close()
	if error not in [OK, ERR_FILE_EOF]: return _failure("The JSON file could not be read completely.")
	return decode(text, validator)

static func write_file(path: String, data: Dictionary, validator: Callable) -> Dictionary:
	var checked: Dictionary = validator.call(data)
	if not bool(checked.ok): return checked
	if path.is_empty(): return _failure("Choose a destination for the JSON file.")
	var text: String = JSON.stringify(data, "\t")
	if text.to_utf8_buffer().size() > MAX_BYTES: return _failure("JSON files must be under 16 MB.")
	var ancestor: String = ProjectSettings.globalize_path(path).get_base_dir()
	while not ancestor.is_empty():
		if FileAccess.file_exists(ancestor): return _failure("The save folder could not be created because a file already uses that name.")
		var parent: String = ancestor.get_base_dir()
		if parent == ancestor: break
		ancestor = parent
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return _failure("The save folder could not be created.")
	if FileAccess.file_exists(path):
		if bool(read_file(path, validator).ok):
			var backup_error: String = SetupStore._replace_text(path + ".bak", FileAccess.get_file_as_string(path))
			if not backup_error.is_empty(): return _failure("The previous JSON file could not be backed up. " + backup_error)
		elif DirAccess.copy_absolute(path, path + ".corrupt") != OK:
			return _failure("The existing file could not be preserved; saving was stopped.")
	var error: String = SetupStore._replace_text(path, text)
	if not error.is_empty(): return _failure(error)
	if not bool(read_file(path, validator).ok): return _failure("The saved JSON file could not be verified.")
	if not FileAccess.file_exists(path + ".bak"):
		var backup_error: String = SetupStore._replace_text(path + ".bak", FileAccess.get_file_as_string(path))
		if not backup_error.is_empty(): return _failure("The JSON file was written, but its backup could not be created. " + backup_error)
	return {"ok": true, "error": ""}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "data": {}, "error": message}
