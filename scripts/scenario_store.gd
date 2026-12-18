extends RefCounted
## Portable setup documents; named copies never replace earlier scenarios.

const SetupStore = preload("res://scripts/setup_store.gd")
const RaceData = preload("res://scripts/race_data.gd")
const JsonFiles = preload("res://scripts/json_file_store.gd")
const FORMAT: String = "uma-race-studio-scenario"
const APP_VERSION: String = "0.8.4"
const MAX_BYTES: int = 16 * 1024 * 1024


static func document(setup: Dictionary, title: String, kind: String = "saved") -> Dictionary:
	var result: Dictionary = setup.duplicate(true)
	result.erase("migration_notice")
	result.erase("migration_warnings")
	var name: String = title.replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().left(64)
	result.scenario = {
		"format": FORMAT, "version": 1, "name": name if not name.is_empty() else "Race scenario",
		"saved_at_utc": Time.get_datetime_string_from_system(true), "kind": kind,
		"app_version": APP_VERSION,
		"data_revision": str(RaceData.metadata(str(setup.get("region", "global"))).get("revision", "")),
	}
	return result


static func decode(text: String) -> Dictionary:
	return JsonFiles.decode(text, validate_document)


static func validate_document(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("Choose a race scenario JSON file or a setup.json saved by Uma Race Studio.")
	var info: Dictionary = {}
	if value.has("scenario"):
		if not value.scenario is Dictionary or not value.scenario.get("format") is String or str(value.scenario.format) != FORMAT:
			return _failure("This scenario format is not supported by this app version.")
		var version: Variant = value.scenario.get("version")
		if not (version is int or version is float) or float(version) != 1.0:
			return _failure("This scenario format is not supported by this app version.")
		for key in ["name", "saved_at_utc", "app_version", "data_revision", "kind"]:
			if value.scenario.has(key) and not value.scenario[key] is String:
				return _failure("The scenario's %s field must be text." % key)
		info = value.scenario.duplicate(true)
		info.name = str(info.get("name", "Race scenario")).replace("\n", " ").replace("\r", " ").left(64)
	var clean: Dictionary = SetupStore.validate(value, RaceData.default_roster(), RaceData.courses())
	if clean.is_empty():
		return _failure("This is not a supported race setup. Choose a scenario JSON file or a setup.json saved by Uma Race Studio.")
	# Keep the portable metadata separate from SetupStore's migration diagnostics.
	if not info.is_empty(): clean.scenario = info
	return {"ok": true, "data": clean, "error": ""}


static func read_file(path: String) -> Dictionary:
	return JsonFiles.read_file(path, validate_document)


static func write_file(path: String, data: Dictionary) -> Dictionary:
	return JsonFiles.write_file(path, data, validate_document)


static func save_copy(directory: String, setup: Dictionary, title: String, kind: String = "saved") -> Dictionary:
	if directory.is_empty(): return _failure("The scenarios folder is not available.")
	var data: Dictionary = document(setup, title, kind)
	var filename: String = suggested_filename(data)
	var path: String = directory.path_join(filename)
	var suffix: int = 2
	while FileAccess.file_exists(path):
		path = directory.path_join(filename.get_basename() + "-%d.json" % suffix)
		suffix += 1
	var saved: Dictionary = write_file(path, data)
	if not bool(saved.ok): return saved
	return {"ok": true, "data": data, "path": path, "error": ""}


static func suggested_filename(data: Dictionary) -> String:
	var info: Dictionary = data.get("scenario", {})
	var stamp: String = str(info.get("saved_at_utc", Time.get_datetime_string_from_system(true))).replace(":", "").replace("-", "").validate_filename().replace(".", "_").left(32)
	var title: String = str(info.get("name", "Race scenario")).validate_filename().replace(".", "_").replace(" ", "-").left(64)
	return "scenario-%s-%s.json" % [stamp, title]


static func list_saved(directory: String) -> Dictionary:
	var rows: Array[Dictionary] = []
	if FileAccess.file_exists(directory): return {"ok": false, "rows": rows, "error": "The scenarios folder could not be opened because a file already uses that name."}
	if not DirAccess.dir_exists_absolute(directory): return {"ok": true, "rows": rows, "error": ""}
	var folder = DirAccess.open(directory)
	if folder == null: return {"ok": false, "rows": rows, "error": "The scenarios folder could not be opened."}
	for filename in folder.get_files():
		if filename.get_extension().to_lower() != "json": continue
		var path: String = directory.path_join(filename)
		var loaded: Dictionary = read_file(path)
		loaded.path = path
		loaded.modified = FileAccess.get_modified_time(path)
		rows.append(loaded)
	rows.sort_custom(func(a: Dictionary, b: Dictionary):
		return int(a.modified) > int(b.modified) if a.modified != b.modified else str(a.path) > str(b.path)
	)
	return {"ok": true, "rows": rows, "error": ""}


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "data": {}, "error": message}
