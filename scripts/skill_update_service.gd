extends Node
## Bounded, asynchronous discovery of immutable community data snapshots.
## Only JSON is downloaded. Installation belongs to the native-validator owner.

signal status_changed(region: String, status: Dictionary)
signal check_finished(region: String, result: Dictionary)
signal candidate_ready(region: String, pack: Dictionary)

const SOURCE: String = "https://github.com/TheCing/uma-tools"
const API: String = "https://api.github.com/repos/TheCing/uma-tools"
const RAW: String = "https://raw.githubusercontent.com/TheCing/uma-tools/"
const DAY: int = 86400
const REQUEST_TIMEOUT: float = 15.0
const CHECK_TIMEOUT: float = 90.0
const MAX_FILE_BYTES: int = 4 * 1024 * 1024
const MAX_TOTAL_BYTES: int = 12 * 1024 * 1024
const MAX_REPORT_ROWS: int = 120
const REGIONS: Array[String] = ["global", "jp"]
const FILES: Dictionary = {
	"global": {"skills":"umalator-global/skill_data.json","names":"umalator-global/skillnames.json","meta":"umalator-global/skill_meta.json","outfits":"umalator-global/umas.json","unavailable":"umalator-global/not-in-game.json"},
	"jp": {"skills":"uma-skill-tools/data/skill_data.json","names":"uma-skill-tools/data/skillnames.json","meta":"skill_meta.json","outfits":"umas.json"}
}
const DIFF_KEYS: Array[String] = ["added","changed_definitions","renamed","metadata_changed","newly_available","removed","newly_unavailable","outfits_added","outfits_changed","outfits_removed","outfits_newly_available","outfits_newly_unavailable"]

var automatic_enabled: bool = true
var auto_check_enabled: bool:
	get: return automatic_enabled
## Test seam only: receives (fixed_url, byte_limit, timeout_seconds), returns the
## same result/response_code/body tuple as HTTPRequest. Never set by saved data.
var fetch_override: Callable
var clock_override: Callable
var _baselines: Dictionary = {}
var _packaged_baselines: Dictionary = {}
var _statuses: Dictionary = {}
var _storage_path: String = "user://skill-updates-v1.json"
var _configured: bool = false
var _auto_start: bool = true
var _busy: bool = false
var _active_region: String = ""
var _http: HTTPRequest
var _timer: Timer
var _deadline: int = 0
var _downloaded: int = 0
var _generation: int = 0
var _active_generation: int = 0
var _saved_statuses: Dictionary = {}


func configure(baselines: Dictionary = {}, storage_path: String = "user://skill-updates-v1.json", auto_start: bool = true) -> void:
	if _busy: return
	_storage_path = storage_path
	_auto_start = auto_start
	_baselines = baselines.duplicate(true)
	_saved_statuses.clear()
	for region in REGIONS:
		if not _baselines.has(region):
			var path: String = "res://data/skill-update-baseline_%s.json" % region
			if FileAccess.file_exists(path):
				var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				if parsed is Dictionary: _baselines[region] = parsed
		_statuses[region] = _empty_status(region)
	_packaged_baselines = _baselines.duplicate(true)
	_load_store()
	_configured = true
	if is_inside_tree() and _auto_start: call_deferred("start")


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.max_redirects = 0
	_http.accept_gzip = true
	_http.use_threads = true
	add_child(_http)
	_timer = Timer.new()
	_timer.wait_time = 60.0
	_timer.timeout.connect(_check_due)
	add_child(_timer)
	if not _configured: configure()
	elif _auto_start: call_deferred("start")


func start() -> void:
	if not is_inside_tree() or not is_instance_valid(_timer): return
	if _timer.is_stopped(): _timer.start()
	_check_due()


func _exit_tree() -> void:
	if is_instance_valid(_http): _http.cancel_request()


func set_auto_check(enabled: bool) -> void:
	automatic_enabled = enabled
	_save_store()
	for region in REGIONS: status_changed.emit(region,get_status(region))
	if enabled and is_inside_tree(): call_deferred("_check_due")


func is_checking() -> bool:
	return _busy


func get_status(region: String = "global") -> Dictionary:
	var result: Dictionary = _statuses.get(region,_empty_status(region)).duplicate(true)
	result["automatic_enabled"] = automatic_enabled
	result["busy"] = _busy
	return result


func _now() -> int:
	return int(clock_override.call()) if clock_override.is_valid() else int(Time.get_unix_time_from_system())


func _empty_status(region: String) -> Dictionary:
	var baseline: Dictionary = _baselines.get(region,{})
	return {"region":region,"state":"idle","message":"Not checked yet. Bundled skills remain available offline.","source":SOURCE,"bundled_revision":str(baseline.get("revision","")),"remote_revision":"","remote_committed_at":"","last_attempt_at":0,"last_success_at":0,"next_check_at":0,"error":"","stale":false,"requires_app_update":false,"code_compatible":false,"counts":{},"diff":{}}


func _check_due() -> void:
	if not automatic_enabled or _busy: return
	var status: Dictionary = get_status("global")
	if _now() >= int(status.next_check_at): check_now("global",false)


func check_now(region: String = "global", force: bool = true) -> bool:
	if _busy or not REGIONS.has(region) or not is_inside_tree(): return false
	if not force and (not automatic_enabled or _now() < int(get_status(region).next_check_at)): return false
	_busy = true
	_generation += 1
	_active_generation = _generation
	var generation: int = _generation
	_active_region = region
	_deadline = Time.get_ticks_msec() + int(CHECK_TIMEOUT * 1000.0)
	_downloaded = 0
	var attempt: int = _now()
	_publish(region,{"state":"checking","message":"Checking the community skill-data source…","last_attempt_at":attempt,"next_check_at":attempt + DAY,"error":"","stale":int(get_status(region).last_success_at) > 0})
	_save_store()
	var baseline: Dictionary = _baselines.get(region,{})
	var baseline_error: String = _validate_snapshot(baseline,region)
	if not baseline_error.is_empty(): return _fail(region,"This build has no valid skill-update baseline: " + baseline_error)
	var head_reply: Dictionary = await _fetch_json(API + "/commits?per_page=1",512 * 1024)
	if _check_cancelled(generation,region): return false
	if not head_reply.ok: return _fail(region,head_reply.error)
	var head: Dictionary = _parse_head(head_reply.data)
	if not head.ok: return _fail(region,head.error)
	var revision: String = head.revision
	if revision == str(baseline.revision):
		_finish_success(region,head,_empty_diff(),true,"")
		return true
	var tree_reply: Dictionary = await _fetch_json(API + "/git/trees/" + str(head.tree_sha) + "?recursive=1",MAX_FILE_BYTES)
	if _check_cancelled(generation,region): return false
	if not tree_reply.ok: return _fail(region,tree_reply.error)
	var compatibility: Dictionary = _check_engine_files(baseline,tree_reply.data,str(head.tree_sha))
	if not compatibility.get("valid_tree",false): return _fail(region,str(compatibility.reason))
	var incoming: Dictionary = {"schema_version":1,"region":region,"revision":revision,"unavailable":{"skills":[],"outfits":[]}}
	for key in FILES[region]:
		var data_path: String = str(FILES[region][key])
		var expected_blob: String = str(compatibility.blobs.get(data_path,""))
		if not _valid_sha(expected_blob): return _fail(region,"The immutable source tree is missing data file " + data_path + ".")
		var reply: Dictionary = await _fetch_json(RAW + revision + "/" + data_path,MAX_FILE_BYTES)
		if _check_cancelled(generation,region): return false
		if not reply.ok: return _fail(region,reply.error)
		if str(reply.blob_sha) != expected_blob: return _fail(region,"Downloaded data did not match its immutable Git source: " + data_path + ".")
		incoming[key] = reply.data
	var incoming_error: String = _validate_snapshot(incoming,region)
	if not incoming_error.is_empty(): return _fail(region,"The source data could not be validated: " + incoming_error)
	var difference: Dictionary = compare_snapshots(baseline,incoming)
	var compatible: bool = bool(compatibility.compatible)
	_finish_success(region,head,difference,compatible,str(compatibility.reason))
	if _check_cancelled(generation,region): return false
	if compatible and bool(difference.changed):
		var pack: Dictionary = {"schema_version":1,"region":region,"source_revision":revision,"engine_revision":str(baseline.get("engine_revision",baseline.revision)),"skills":incoming.skills,"names":incoming.names,"meta":incoming.meta,"outfits":incoming.outfits,"unavailable":incoming.unavailable}
		candidate_ready.emit(region,pack)
	return true


func update_installed_baseline(region: String, pack: Dictionary) -> bool:
	# Called only after the application has accepted this pack through the native
	# validator. Keep the packaged engine fingerprint for future compatibility.
	if not REGIONS.has(region): return false
	if pack.is_empty():
		var original: Dictionary = _packaged_baselines.get(region,{}).duplicate(true)
		if not _validate_snapshot(original,region).is_empty(): return false
		_generation += 1
		_baselines[region] = original
		_statuses[region] = _empty_status(region)
		_publish(region,{"message":"Using bundled skills. Check again to compare them with the community source."})
		_save_store()
		return true
	if str(pack.get("region","")) != region or pack.get("schema_version") != 1: return false
	var baseline: Dictionary = _baselines.get(region,{}).duplicate(true)
	var engine_revision: String = str(baseline.get("engine_revision",baseline.get("revision","")))
	if str(pack.get("engine_revision","")) != engine_revision: return false
	for key in ["skills","names","meta","outfits","unavailable"]:
		if not pack.get(key) is Dictionary: return false
		baseline[key] = pack[key].duplicate(true)
	baseline["revision"] = str(pack.get("source_revision",""))
	if not _validate_snapshot(baseline,region).is_empty(): return false
	_baselines[region] = baseline
	if _saved_statuses.has(region):
		_restore_status(region,_saved_statuses[region])
		_saved_statuses.erase(region)
	var changes: Dictionary = {"bundled_revision":baseline.revision}
	if str(get_status(region).remote_revision) == str(baseline.revision) and get_status(region).state != "error":
		changes.merge({"state":"current","message":"Installed skills match the last checked community snapshot.","counts":_empty_diff().counts,"diff":_empty_diff().diff,"requires_app_update":false})
	_publish(region,changes)
	_save_store()
	return true


func _check_cancelled(generation: int, region: String) -> bool:
	if generation == _generation: return false
	# Rollback invalidates work already in flight. Let its bounded request finish
	# without cancelling the signal awaited by HTTPRequest or installing late data.
	if _active_generation == generation:
		_busy = false
		_active_region = ""
		status_changed.emit(region,get_status(region))
	return true


func _publish(region: String, changes: Dictionary) -> void:
	var status: Dictionary = _statuses.get(region,_empty_status(region))
	status.merge(changes,true)
	_statuses[region] = status
	status_changed.emit(region,get_status(region))


func _fail(region: String, message: String) -> bool:
	_busy = false
	_active_region = ""
	_publish(region,{"state":"error","message":"Could not check for skill updates. Existing skills still work offline.","error":message,"stale":int(get_status(region).last_success_at) > 0})
	_save_store()
	check_finished.emit(region,get_status(region))
	return false


func _finish_success(region: String, head: Dictionary, difference: Dictionary, compatible: bool, reason: String) -> void:
	_busy = false
	_active_region = ""
	var changed: bool = bool(difference.changed)
	var message: String = "Skill data matches this community source. This does not verify the live game."
	if changed or not compatible:
		message = "New community skill data found; compatibility validation is required." if compatible else "Source changes found. An application update is required before using this data."
	_publish(region,{"state":"updates_available" if changed or not compatible else "current","message":message,"remote_revision":head.revision,"remote_committed_at":head.committed_at,"last_success_at":_now(),"next_check_at":_now() + DAY,"error":"","stale":false,"requires_app_update":not compatible,"code_compatible":compatible,"compatibility_note":reason,"counts":difference.counts,"diff":difference.diff})
	_save_store()
	check_finished.emit(region,get_status(region))


func _fetch_json(url: String, byte_limit: int) -> Dictionary:
	if not _allowed_url(url): return {"ok":false,"error":"Blocked an unexpected update-source URL."}
	var remaining: float = float(_deadline - Time.get_ticks_msec()) / 1000.0
	if remaining <= 0.0: return {"ok":false,"error":"The update check exceeded its time limit."}
	var result: Dictionary
	if fetch_override.is_valid():
		result = await fetch_override.call(url,byte_limit,minf(REQUEST_TIMEOUT,remaining))
	else:
		_http.body_size_limit = byte_limit
		_http.timeout = minf(REQUEST_TIMEOUT,remaining)
		var headers := PackedStringArray(["User-Agent: UmaRaceStudio-SkillDiscovery","Accept: application/vnd.github+json","X-GitHub-Api-Version: 2022-11-28"])
		var started: Error = _http.request(url,headers,HTTPClient.METHOD_GET)
		if started != OK: return {"ok":false,"error":"Could not start the secure update request (" + str(started) + ")."}
		var response: Array = await _http.request_completed
		result = {"result":response[0],"response_code":response[1],"body":response[3]}
	if int(result.get("result",-1)) != HTTPRequest.RESULT_SUCCESS:
		return {"ok":false,"error":"Network, TLS, timeout or download-size failure (" + str(result.get("result",-1)) + ")."}
	var code: int = int(result.get("response_code",0))
	if code != 200:
		return {"ok":false,"error":"GitHub rate limit or temporary access restriction (HTTP %d). Try again later." % code if code == 403 or code == 429 else "The update source returned HTTP %d." % code}
	var body: Variant = result.get("body")
	if not body is PackedByteArray: return {"ok":false,"error":"The source returned an invalid response body."}
	_downloaded += body.size()
	if body.size() > byte_limit or _downloaded > MAX_TOTAL_BYTES:
		return {"ok":false,"error":"The update data exceeded the download-size limit."}
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return {"ok":false,"error":"The update source returned malformed JSON."}
	return {"ok":true,"data":json.data,"blob_sha":_git_blob_sha(body)}


static func _git_blob_sha(body: PackedByteArray) -> String:
	var header: PackedByteArray = ("blob %d" % body.size()).to_utf8_buffer()
	header.append(0)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA1)
	digest.update(header)
	digest.update(body)
	return digest.finish().hex_encode()


static func _valid_sha(value: Variant) -> bool:
	if not value is String or value.length() != 40: return false
	for character in value:
		if not character in "0123456789abcdef": return false
	return true


static func _allowed_url(url: String) -> bool:
	if url == API + "/commits?per_page=1": return true
	var tree_prefix: String = API + "/git/trees/"
	if url.begins_with(tree_prefix) and url.ends_with("?recursive=1"):
		return _valid_sha(url.trim_prefix(tree_prefix).trim_suffix("?recursive=1"))
	if not url.begins_with(RAW): return false
	var suffix: String = url.trim_prefix(RAW)
	if suffix.length() <= 41 or suffix[40] != "/" or not _valid_sha(suffix.left(40)): return false
	for region in FILES:
		if suffix.substr(41) in FILES[region].values(): return true
	return false


static func _parse_head(data: Variant) -> Dictionary:
	if not data is Array or data.size() != 1 or not data[0] is Dictionary:
		return {"ok":false,"error":"The source returned an invalid commit listing."}
	var item: Dictionary = data[0]
	var commit: Variant = item.get("commit")
	if not _valid_sha(item.get("sha")) or not commit is Dictionary:
		return {"ok":false,"error":"The source commit could not be identified."}
	var tree: Variant = commit.get("tree")
	var committer: Variant = commit.get("committer")
	if not tree is Dictionary or not _valid_sha(tree.get("sha")) or not committer is Dictionary or not committer.get("date") is String:
		return {"ok":false,"error":"The source commit metadata was incomplete."}
	var date: String = committer.date
	if date.length() != 20 or not date.ends_with("Z"):
		return {"ok":false,"error":"The source commit date was invalid."}
	return {"ok":true,"revision":item.sha,"tree_sha":tree.sha,"committed_at":date}


static func _check_engine_files(baseline: Dictionary, tree: Variant, expected_tree: String) -> Dictionary:
	if not tree is Dictionary or tree.get("truncated",true) != false or str(tree.get("sha","")) != expected_tree or not tree.get("tree") is Array:
		return {"valid_tree":false,"compatible":false,"reason":"The source tree was incomplete or did not match the immutable commit."}
	var entries: Array = tree.tree
	if entries.size() > 25000: return {"valid_tree":false,"compatible":false,"reason":"The source tree exceeded its entry limit."}
	var blobs: Dictionary = {}
	for entry in entries:
		if not entry is Dictionary or not entry.get("path") is String: return {"valid_tree":false,"compatible":false,"reason":"The source tree contains invalid entries."}
		if entry.get("type") == "blob":
			if not _valid_sha(entry.get("sha")) or blobs.has(entry.path): return {"valid_tree":false,"compatible":false,"reason":"The source tree contains invalid or duplicate blobs."}
			blobs[entry.path] = entry.sha
	var expected: Variant = baseline.get("engine_files")
	if not expected is Array or expected.is_empty() or expected.size() > 128:
		return {"valid_tree":true,"compatible":false,"blobs":blobs,"reason":"This build has no complete engine compatibility fingerprint."}
	var mismatches: Array[String] = []
	for file in expected:
		if not file is Dictionary or not file.get("path") is String or not _valid_sha(file.get("git_blob_sha")):
			return {"valid_tree":true,"compatible":false,"blobs":blobs,"reason":"This build has an invalid engine compatibility fingerprint."}
		if blobs.get(file.path,"") != file.git_blob_sha: mismatches.append(file.path)
	return {"valid_tree":true,"compatible":mismatches.is_empty(),"blobs":blobs,"reason":"Fixed engine and course files match the installed build." if mismatches.is_empty() else "Changed or missing fixed files: " + ", ".join(mismatches.slice(0,12))}


static func _valid_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 12: return false
	for character in value:
		if not character in "0123456789": return false
	return true


static func _finite_json(value: Variant, depth: int = 0) -> bool:
	if depth > 16: return false
	if value is float: return is_finite(value)
	if value is String: return value.length() <= 16384
	if value is Dictionary:
		for key in value:
			if not key is String or key.length() > 256 or not _finite_json(value[key],depth + 1): return false
	elif value is Array:
		for item in value:
			if not _finite_json(item,depth + 1): return false
	return true


static func _validate_snapshot(snapshot: Dictionary, region: String) -> String:
	if snapshot.get("schema_version") != 1 or str(snapshot.get("region","")) != region or not _valid_sha(snapshot.get("revision")): return "Invalid schema, region or revision."
	for field in ["skills","names","meta","outfits","unavailable"]:
		if not snapshot.get(field) is Dictionary: return "Missing " + field + " object."
		if not _finite_json(snapshot[field]): return "Invalid or oversized values in " + field + "."
	if snapshot.skills.is_empty() or snapshot.skills.size() > 10000 or snapshot.names.size() > 15000 or snapshot.meta.size() > 15000 or snapshot.outfits.size() > 2000: return "Unexpected catalog size."
	for id in snapshot.skills:
		var skill: Variant = snapshot.skills[id]
		if not _valid_id(id) or not skill is Dictionary or not _integer(skill.get("rarity")) or not skill.get("alternatives") is Array: return "Invalid skill " + str(id) + "."
		if skill.alternatives.is_empty() or skill.alternatives.size() > 32: return "Invalid skill alternatives."
		for alternative in skill.alternatives:
			if not alternative is Dictionary or not alternative.get("condition") is String or not _number(alternative.get("baseDuration")) or not alternative.get("effects") is Array or alternative.effects.size() > 64: return "Invalid activation or effect data."
			if alternative.has("precondition") and not alternative.precondition is String: return "Invalid activation precondition."
			if alternative.has("durationScaling") and not _integer(alternative.durationScaling): return "Invalid duration scaling."
			for effect in alternative.effects:
				if not effect is Dictionary or not _integer(effect.get("type")) or not _number(effect.get("modifier")): return "Incomplete or invalid effect data."
				for field in ["target","scaling"]:
					if effect.has(field) and not _integer(effect[field]): return "Invalid effect target or scaling."
	for id in snapshot.names:
		if not _valid_id(id) or not snapshot.names[id] is Array or snapshot.names[id].size() > 16: return "Invalid skill names."
		for name in snapshot.names[id]:
			if not name is String or name.length() > 512: return "Invalid skill name."
	for id in snapshot.meta:
		if not _valid_id(id) or not snapshot.meta[id] is Dictionary: return "Invalid skill metadata."
	for category in ["skills","outfits"]:
		if not snapshot.unavailable.get(category) is Array or snapshot.unavailable[category].size() > 15000: return "Invalid release availability list."
		for id in snapshot.unavailable[category]:
			if not _valid_id(id): return "Invalid availability ID."
	for id in snapshot.outfits:
		var character: Variant = snapshot.outfits[id]
		if not _valid_id(id) or not character is Dictionary or not character.get("name") is Array or not character.get("outfits") is Dictionary: return "Invalid outfit character."
		for outfit_id in character.outfits:
			if not _valid_id(outfit_id) or not character.outfits[outfit_id] is Dictionary and not character.outfits[outfit_id] is String: return "Invalid outfit."
	return ""


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _integer(value: Variant) -> bool:
	return _number(value) and float(value) == floorf(float(value))


static func _empty_diff() -> Dictionary:
	var result: Dictionary = {"changed":false,"counts":{},"diff":{}}
	for key in DIFF_KEYS:
		result.counts[key] = 0
		result.diff[key] = []
	return result


static func _display_name(names: Variant, fallback: String) -> String:
	if names is Array:
		for index in range(names.size() - 1,-1,-1):
			if names[index] is String and not names[index].is_empty():
				return str(names[index]).replace("\n"," ").replace("\r"," ").replace("\t"," ").left(256)
	return fallback


static func _add_diff(result: Dictionary, category: String, row: Dictionary) -> void:
	result.changed = true
	result.counts[category] += 1
	if result.diff[category].size() < MAX_REPORT_ROWS: result.diff[category].append(row)


static func _outfit_index(raw: Dictionary) -> Dictionary:
	var index: Dictionary = {}
	for character in raw.values():
		for id in character.outfits:
			var outfit: Variant = character.outfits[id]
			var epithet: String = str(outfit.get("epithet","")) if outfit is Dictionary else str(outfit)
			index[id] = {"name":_display_name(character.name,"Uma") + " " + epithet,"data":outfit,"aliases":character.name}
	return index


static func compare_snapshots(before: Dictionary, after: Dictionary) -> Dictionary:
	var result: Dictionary = _empty_diff()
	var ids: Array = after.skills.keys()
	ids.sort()
	for id in ids:
		var available: bool = not id in after.unavailable.skills
		var row: Dictionary = {"id":id,"name":_display_name(after.names.get(id,[]),"Skill " + id),"available":available}
		if not before.skills.has(id):
			_add_diff(result,"added",row)
			continue
		if before.skills[id] != after.skills[id]: _add_diff(result,"changed_definitions",row)
		if before.names.get(id,[]) != after.names.get(id,[]): _add_diff(result,"renamed",row)
		if before.meta.get(id,{}) != after.meta.get(id,{}): _add_diff(result,"metadata_changed",row)
		var was_available: bool = not id in before.unavailable.skills
		if available != was_available: _add_diff(result,"newly_available" if available else "newly_unavailable",row)
	ids = before.skills.keys()
	ids.sort()
	for id in ids:
		if not after.skills.has(id): _add_diff(result,"removed",{"id":id,"name":_display_name(before.names.get(id,[]),"Skill " + id),"available":false})
	var old_outfits: Dictionary = _outfit_index(before.outfits)
	var new_outfits: Dictionary = _outfit_index(after.outfits)
	ids = new_outfits.keys()
	ids.sort()
	for id in ids:
		var available: bool = not id in after.unavailable.outfits
		var row: Dictionary = {"id":id,"name":str(new_outfits[id].name).left(256),"available":available}
		if not old_outfits.has(id): _add_diff(result,"outfits_added",row)
		else:
			if old_outfits[id] != new_outfits[id]: _add_diff(result,"outfits_changed",row)
			if available != (not id in before.unavailable.outfits): _add_diff(result,"outfits_newly_available" if available else "outfits_newly_unavailable",row)
	ids = old_outfits.keys()
	ids.sort()
	for id in ids:
		if not new_outfits.has(id): _add_diff(result,"outfits_removed",{"id":id,"name":str(old_outfits[id].name).left(256),"available":false})
	return result


func _save_store() -> void:
	if _storage_path.is_empty(): return
	var output: Dictionary = {"schema_version":1,"automatic_enabled":automatic_enabled,"statuses":_statuses}
	var file := FileAccess.open(_storage_path,FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(output))
		file.close()


func _load_store() -> void:
	if _storage_path.is_empty() or not FileAccess.file_exists(_storage_path): return
	var file := FileAccess.open(_storage_path,FileAccess.READ)
	if file == null or file.get_length() > 1024 * 1024: return
	var saved: Variant = JSON.parse_string(file.get_as_text())
	if not saved is Dictionary or saved.get("schema_version") != 1: return
	if saved.get("automatic_enabled") is bool: automatic_enabled = saved.automatic_enabled
	if not saved.get("statuses") is Dictionary: return
	for region in REGIONS:
		var prior: Variant = saved.statuses.get(region)
		if not prior is Dictionary or not _finite_json(prior): continue
		if str(prior.get("bundled_revision","")) != str(_baselines.get(region,{}).get("revision","")):
			# Installed packs are validated and injected by the application just
			# after configure. Preserve their saved schedule until that handshake.
			_saved_statuses[region] = prior
		else: _restore_status(region,prior)


func _restore_status(region: String, prior: Dictionary) -> void:
	if str(prior.get("bundled_revision","")) != str(_baselines.get(region,{}).get("revision","")): return
	if prior.get("state") not in ["idle","checking","current","updates_available","error"] or not _finite_json(prior): return
	var state: Dictionary = _empty_status(region)
	for key in ["remote_revision","remote_committed_at","message","error","compatibility_note"]:
		if prior.get(key) is String: state[key] = str(prior[key]).left(2048)
	if not str(state.remote_revision).is_empty() and not _valid_sha(state.remote_revision): return
	for key in ["last_attempt_at","last_success_at","next_check_at"]:
		if prior.get(key) is int or prior.get(key) is float: state[key] = maxi(0,int(prior[key]))
	# A changed system clock must not suppress checks indefinitely.
	state.next_check_at = mini(int(state.next_check_at),_now() + DAY)
	state.state = "error" if prior.state == "checking" else prior.state
	state.stale = state.state == "error" and int(state.last_success_at) > 0
	if prior.state == "checking":
		state.error = "The previous update check was interrupted."
		state.message = "A previous check did not finish. Existing skills still work offline."
	for key in ["requires_app_update","code_compatible"]:
		if prior.get(key) is bool: state[key] = prior[key]
	if prior.get("counts") is Dictionary and prior.get("diff") is Dictionary:
		for category in DIFF_KEYS:
			var count: Variant = prior.counts.get(category,0)
			state.counts[category] = clampi(int(count),0,30000) if _integer(count) else 0
			state.diff[category] = []
			if prior.diff.get(category) is Array:
				for row in prior.diff[category].slice(0,MAX_REPORT_ROWS):
					if row is Dictionary and _valid_id(row.get("id")) and row.get("name") is String:
						state.diff[category].append({"id":row.id,"name":str(row.name).left(256),"available":row.get("available",false) == true})
	_statuses[region] = state
