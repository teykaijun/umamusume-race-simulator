extends RefCounted
## Validated data only. The executable solver and course tables stay bundled.

static var _packs: Dictionary = {}
static var _catalogs: Dictionary = {}
static var _errors: Dictionary = {}
static var _directory: String = "user://skill-data"
const MAX_CACHE_BYTES: int = 24 * 1024 * 1024

static func initialize(directory: String = "user://skill-data") -> void:
	_directory = directory
	_packs.clear()
	_catalogs.clear()
	_errors.clear()
	for region in ["global", "jp"]:
		var path: String = _path(region)
		if not FileAccess.file_exists(path):
			# Recover an interrupted atomic replacement before the new file was renamed.
			if FileAccess.file_exists(path + ".previous"):
				path += ".previous"
			else:
				continue
		var result: Dictionary = _read_cache(path)
		if bool(result.get("ok", false)):
			result = validate(result.pack, region)
		if bool(result.get("ok", false)):
			_packs[region] = result.pack
			_catalogs[region] = result.catalog
		else:
			_errors[region] = "Saved skill update could not be used. Bundled data is active. " + str(result.get("error", ""))

static func pack_for(region: String) -> Dictionary:
	return _packs.get(region, {}).duplicate(true)

static func catalog_for(region: String) -> Dictionary:
	return _catalogs.get(region, {})

static func error_for(region: String) -> String:
	return str(_errors.get(region, ""))

static func validate(pack: Dictionary, region: String) -> Dictionary:
	if region not in ["global", "jp"] or pack.get("region") != region:
		return {"ok": false, "error": "Skill data belongs to another server."}
	var payload: String = JSON.stringify(pack)
	if payload.to_utf8_buffer().size() > MAX_CACHE_BYTES / 2:
		return {"ok": false, "error": "Skill data exceeds the supported size."}
	if not ClassDB.class_exists("UmaJsRuntime"):
		return {"ok": false, "error": "The skill validator is unavailable."}
	var runtime: Object = ClassDB.instantiate("UmaJsRuntime")
	if runtime == null or not runtime.call("initialize", FileAccess.get_file_as_string("res://simulation/umalator_%s.js" % region)):
		return {"ok": false, "error": "Could not initialize the skill validator."}
	# A fixed method receives a JSON literal; downloaded data cannot supply code.
	var raw: String = str(runtime.call("evaluate", "JSON.stringify(UmalatorBridge.install_data_pack(%s))" % payload))
	var native_error: String = str(runtime.call("get_last_error"))
	if not native_error.is_empty():
		return {"ok": false, "error": "Skill validation failed: " + native_error}
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or not bool(parsed.get("ok", false)) or not parsed.get("catalog") is Dictionary:
		return {"ok": false, "error": str(parsed.get("error", "Invalid skill catalog.")) if parsed is Dictionary else "Invalid skill validation response."}
	return {"ok": true, "pack": pack.duplicate(true), "catalog": parsed.catalog}

static func install(pack: Dictionary, region: String) -> Dictionary:
	var checked: Dictionary = validate(pack, region)
	if not bool(checked.get("ok", false)):
		_errors[region] = str(checked.get("error", "Skill validation failed."))
		return checked
	var directory_error: Error = DirAccess.make_dir_recursive_absolute(_directory)
	if directory_error != OK:
		return _failure(region, "Could not create the skill data folder.")
	var path: String = _path(region)
	var temporary: String = path + ".pending"
	var payload: String = JSON.stringify(pack)
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _failure(region, "Could not save the skill update. Current data is unchanged.")
	file.store_string(JSON.stringify({"schema_version": 1, "payload": payload, "sha256": payload.sha256_text()}))
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK or not bool(_read_cache(temporary).get("ok", false)):
		return _failure(region, "The saved skill update did not pass its integrity check.")
	var previous: String = path + ".previous"
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(previous) and DirAccess.remove_absolute(previous) != OK:
			return _failure(region, "Could not preserve the previous skill data.")
		if DirAccess.rename_absolute(path, previous) != OK:
			return _failure(region, "Could not preserve the previous skill data.")
	if DirAccess.rename_absolute(temporary, path) != OK:
		if FileAccess.file_exists(previous):
			DirAccess.rename_absolute(previous, path)
		return _failure(region, "Could not activate the skill update. Current data is unchanged.")
	_packs[region] = checked.pack
	_catalogs[region] = checked.catalog
	_errors.erase(region)
	return {"ok": true, "catalog": checked.catalog}

static func use_bundled(region: String) -> Dictionary:
	if region not in ["global", "jp"]:
		return {"ok": false, "error": "Unknown server."}
	# Remove only this feature's exact cache files. No user builds are changed.
	for suffix in [".pending", ".previous", ""]:
		var path: String = _path(region) + suffix
		if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
			return _failure(region, "Could not switch back to bundled data.")
	_packs.erase(region)
	_catalogs.erase(region)
	_errors.erase(region)
	return {"ok": true}

static func _path(region: String) -> String:
	return _directory.path_join("%s.json" % region)

static func _failure(region: String, message: String) -> Dictionary:
	_errors[region] = message
	return {"ok": false, "error": message}

static func _read_cache(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Could not read saved skill data."}
	if file.get_length() > MAX_CACHE_BYTES:
		return {"ok": false, "error": "Saved skill data is too large."}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary or parsed.get("schema_version") != 1 or not parsed.get("payload") is String or not parsed.get("sha256") is String:
		return {"ok": false, "error": "Invalid saved skill data."}
	if str(parsed.payload).sha256_text() != parsed.sha256:
		return {"ok": false, "error": "Saved skill data failed its integrity check."}
	var pack: Variant = JSON.parse_string(parsed.payload)
	if not pack is Dictionary:
		return {"ok": false, "error": "Invalid saved skill definitions."}
	return {"ok": true, "pack": pack}
