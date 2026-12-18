extends SceneTree

const Service = preload("res://scripts/skill_update_service.gd")
const OLD: String = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const NEW: String = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const BLOB: String = "cccccccccccccccccccccccccccccccccccccccc"
const TREE: String = "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
const TEST_SAVE: String = "res://builds/test-reports/test-skill-update-service.json"
var checks: int = 0
var failures: int = 0
var requests: Array[String] = []
var replies: Dictionary = {}
var candidates: Array[Dictionary] = []
var events: Array[Dictionary] = []
var now: int = 1800000000
var pause_fetch: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_packaged_baselines()
	_test_diff()
	_test_guards()
	await _test_same_head()
	await _test_compatible_candidate()
	await _test_incompatible_engine()
	await _test_failures_and_persistence()
	await _test_daily_and_busy()
	await _test_rollback_and_installed_restart()
	await _test_jp()
	if FileAccess.file_exists(TEST_SAVE): DirAccess.remove_absolute(TEST_SAVE)
	print("%s: %d skill update service checks" % ["PASS" if failures == 0 else "FAIL",checks])
	quit(0 if failures == 0 else 1)


func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func _skill(modifier: float = 1500.0) -> Dictionary:
	return {"rarity":1,"alternatives":[{"baseDuration":30000,"precondition":"","condition":"always==1","durationScaling":1,"effects":[{"type":27,"modifier":modifier,"scaling":1,"target":1}]}]}


func _snapshot(region: String = "global") -> Dictionary:
	return {"schema_version":1,"region":region,"revision":OLD,"engine_revision":OLD,
		"skills":{"200001":_skill(),"200002":_skill(),"200003":_skill()},
		"names":{"200001":["","One"],"200002":["","Two"],"200003":["","Three"]},
		"meta":{"200001":{"groupId":"20000","iconId":"20013"}},
		"outfits":{"1001":{"name":["","Runner"],"outfits":{"100101":{"epithet":"[First]","rarity":3},"100102":"[Second]"}}},
		"unavailable":{"skills":["200002"],"outfits":["100102"]},
		"engine_files":[{"path":"uma-skill-tools/RaceSolver.ts","git_blob_sha":BLOB}]}


func _changed(region: String = "global") -> Dictionary:
	var data: Dictionary = _snapshot(region)
	data.revision = NEW
	data.skills["200001"] = _skill(2200)
	data.names["200001"] = ["","Renamed"]
	data.meta["200001"].iconId = "20014"
	data.skills.erase("200003")
	data.skills["200004"] = _skill()
	data.names["200004"] = ["","Four"]
	data.unavailable.skills = ["200001"]
	data.outfits["1001"].outfits["100101"].epithet = "[Updated]"
	data.outfits["1001"].outfits["100103"] = "[Third]"
	data.unavailable.outfits = ["100101"]
	return data


func _response(data: Variant, status: int = 200) -> Dictionary:
	return {"result":HTTPRequest.RESULT_SUCCESS,"response_code":status,"body":JSON.stringify(data).to_utf8_buffer()}


func _fixtures(snapshot: Dictionary, revision: String = NEW, compatible: bool = true) -> void:
	requests.clear()
	replies.clear()
	candidates.clear()
	events.clear()
	replies[Service.API + "/commits?per_page=1"] = _response([{"sha":revision,"commit":{"tree":{"sha":TREE},"committer":{"date":"2026-10-25T00:00:00Z"}}}])
	var entries: Array = [{"path":"uma-skill-tools/RaceSolver.ts","type":"blob","sha":BLOB if compatible else NEW}]
	for key in Service.FILES[snapshot.region]:
		var response: Dictionary = _response(snapshot[key])
		replies[Service.RAW + revision + "/" + Service.FILES[snapshot.region][key]] = response
		entries.append({"path":Service.FILES[snapshot.region][key],"type":"blob","sha":Service._git_blob_sha(response.body)})
	replies[Service.API + "/git/trees/" + TREE + "?recursive=1"] = _response({"sha":TREE,"truncated":false,"tree":entries})


func _fetch(url: String, limit: int, timeout: float) -> Dictionary:
	requests.append(url)
	_expect(limit <= Service.MAX_FILE_BYTES and timeout > 0 and timeout <= Service.REQUEST_TIMEOUT,"Every request has bounded bytes and time")
	if pause_fetch: await process_frame
	return replies.get(url,{"result":HTTPRequest.RESULT_CANT_CONNECT,"response_code":0,"body":PackedByteArray()})


func _service(baseline: Dictionary = {}, storage: String = "") -> Node:
	var service := Service.new()
	service.clock_override = func() -> int: return now
	service.fetch_override = _fetch
	service.configure({"global":_snapshot(),"jp":_snapshot("jp")} if baseline.is_empty() else baseline,storage,false)
	service.candidate_ready.connect(func(region: String, pack: Dictionary) -> void: candidates.append({"region":region,"pack":pack.duplicate(true)}))
	service.check_finished.connect(func(region: String, status: Dictionary) -> void: events.append({"region":region,"status":status.duplicate(true)}))
	root.add_child(service)
	return service


func _test_packaged_baselines() -> void:
	for region in ["global","jp"]:
		var baseline: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/skill-update-baseline_%s.json" % region))
		_expect(Service._validate_snapshot(baseline,region).is_empty(),"Packaged %s baseline passes discovery schema" % region)
		_expect(baseline.engine_files.size() == 29,"Packaged baseline includes the fixed engine/course, ingest pipeline and master cooldown fingerprint")
		var entries: Array = []
		for file in baseline.engine_files: entries.append({"path":file.path,"type":"blob","sha":file.git_blob_sha})
		var match: Dictionary = Service._check_engine_files(baseline,{"sha":TREE,"truncated":false,"tree":entries},TREE)
		_expect(match.compatible,"Complete packaged fixed-file fingerprint is accepted")
		var generator_path: String = "uma-skill-tools/tools/make_skill_data.pl"
		var generator_index: int = -1
		for index in range(entries.size()):
			if entries[index].path == generator_path: generator_index = index
		_expect(generator_index >= 0,"Data encoder normalization is a protected compatibility input")
		if generator_index >= 0:
			var changed: Array = entries.duplicate(true)
			changed[generator_index].sha = "0000000000000000000000000000000000000000"
			var rejected: Dictionary = Service._check_engine_files(baseline,{"sha":TREE,"truncated":false,"tree":changed},TREE)
			_expect(not rejected.compatible,"Changed data encoder blocks automatic installation even with unchanged solver")
			changed.remove_at(generator_index)
			_expect(not Service._check_engine_files(baseline,{"sha":TREE,"truncated":false,"tree":changed},TREE).compatible,"Missing data encoder blocks automatic installation")
		var master_index: int = -1
		for index in range(entries.size()):
			if entries[index].path == "umalator-global/global-master-snapshot.json": master_index = index
		_expect(master_index >= 0,"Master cooldown database is a protected compatibility input")
		if master_index >= 0:
			var changed: Array = entries.duplicate(true)
			changed[master_index].sha = "0000000000000000000000000000000000000000"
			_expect(not Service._check_engine_files(baseline,{"sha":TREE,"truncated":false,"tree":changed},TREE).compatible,"Changed master cooldowns block data-only installation even with unchanged JSON definitions")
			changed.remove_at(master_index)
			_expect(not Service._check_engine_files(baseline,{"sha":TREE,"truncated":false,"tree":changed},TREE).compatible,"Missing master cooldowns block automatic installation")


func _test_diff() -> void:
	var before: Dictionary = _snapshot()
	var unchanged: Dictionary = before.duplicate(true)
	var after: Dictionary = _changed()
	var result: Dictionary = Service.compare_snapshots(before,after)
	for key in ["added","changed_definitions","renamed","metadata_changed","newly_available","removed","newly_unavailable","outfits_added","outfits_changed","outfits_newly_available","outfits_newly_unavailable"]:
		_expect(result.counts[key] == 1,"Reports exact difference category " + key)
	_expect(result.counts.outfits_removed == 0,"Unremoved outfits remain present")
	_expect(result.diff.added[0] == {"id":"200004","name":"Four","available":true},"Diff uses real IDs, display names and availability")
	_expect(before == unchanged,"Discovery comparison never mutates installed data")
	_expect(not Service.compare_snapshots(before,unchanged).changed,"Identical snapshots have no differences")
	after.outfits["1001"].outfits.erase("100102")
	_expect(Service.compare_snapshots(before,after).counts.outfits_removed == 1,"Removed outfits are reported")
	for index in range(200):
		var id: String = str(300000 + index)
		after.skills[id] = _skill()
		after.names[id] = ["","Added " + id]
	result = Service.compare_snapshots(before,after)
	_expect(result.counts.added == 201 and result.diff.added.size() == Service.MAX_REPORT_ROWS,"Large updates retain exact counts with bounded UI rows")


func _test_guards() -> void:
	_expect(Service._git_blob_sha("hello\n".to_utf8_buffer()) == "ce013625030ba8dba906f756967f9e9ca394464a","Git blob digest includes exact bytes, size and NUL header")
	_expect(Service._allowed_url(Service.API + "/commits?per_page=1"),"Fixed commit discovery URL is allowed")
	_expect(Service._allowed_url(Service.RAW + NEW + "/umalator-global/skill_data.json"),"Immutable allowlisted data URL is allowed")
	for url in ["http://api.github.com/repos/TheCing/uma-tools/commits?per_page=1",Service.RAW + "master/umalator-global/skill_data.json",Service.RAW + NEW + "/RaceSolver.ts",Service.RAW + NEW + "/../skill_data.json","https://example.com/skill_data.json"]:
		_expect(not Service._allowed_url(url),"Rejects nonfixed source or executable URL: " + url)
	for field in ["skills","names","meta","outfits","unavailable"]:
		var bad: Dictionary = _snapshot()
		bad.erase(field)
		_expect(not Service._validate_snapshot(bad,"global").is_empty(),"Missing " + field + " is rejected")
	for value in [INF,NAN,"1500",null,true]:
		var bad: Dictionary = _snapshot()
		bad.skills["200001"].alternatives[0].effects[0].modifier = value
		_expect(not Service._validate_snapshot(bad,"global").is_empty(),"Malformed or nonfinite modifiers are rejected")
	var wrong_region: Dictionary = _snapshot()
	wrong_region.region = "jp"
	_expect(not Service._validate_snapshot(wrong_region,"global").is_empty(),"Data cannot cross regional profiles")
	for tree in [{"sha":TREE,"truncated":true,"tree":[]},{"sha":OLD,"truncated":false,"tree":[]},{"sha":TREE,"truncated":false,"tree":[{"path":"x","type":"blob","sha":"invalid"}]}]:
		_expect(not Service._check_engine_files(_snapshot(),tree,TREE).valid_tree,"Incomplete or invalid source tree cannot yield candidates")
	_expect(not Service._check_engine_files(_snapshot(),{"sha":TREE,"truncated":false,"tree":[]},TREE).compatible,"Missing engine file blocks automatic installation")


func _test_same_head() -> void:
	_fixtures(_snapshot(),OLD)
	var service: Node = _service()
	_expect(await service.check_now("global",true),"A current immutable snapshot completes")
	_expect(requests.size() == 1,"Same revision needs only the commit request")
	var status: Dictionary = service.get_status()
	_expect(status.state == "current" and not status.stale and status.last_success_at == now,"Success records check time separately from source time")
	_expect(status.remote_committed_at == "2026-10-25T00:00:00Z" and status.message.contains("does not verify the live game"),"Current means source current, not official game current")
	_expect(candidates.is_empty() and events.size() == 1,"Unchanged head produces one completion and no redundant candidate")
	service.free()


func _test_compatible_candidate() -> void:
	_fixtures(_changed())
	var service: Node = _service()
	_expect(await service.check_now(),"A compatible new data snapshot completes")
	_expect(requests.size() == 7,"Global checks pin a tree and five data files")
	_expect(candidates.size() == 1,"Only complete compatible data emits an installation candidate")
	var pack: Dictionary = candidates[0].pack
	_expect(pack.schema_version == 1 and pack.region == "global" and pack.source_revision == NEW and pack.engine_revision == OLD,"Candidate identifies source and original engine independently")
	_expect(pack.keys().size() == 9 and not pack.has("course") and not pack.has("engine_files"),"Candidate contains data only, no engine or course code")
	_expect(service.get_status().state == "updates_available" and not service.get_status().requires_app_update,"Compatible data waits for native validation and installation")
	_expect(service.update_installed_baseline("global",pack),"Accepted native pack updates the comparison baseline")
	_expect(service.get_status().bundled_revision == NEW and service.get_status().state == "current","Installed snapshot becomes the last-checked current baseline")
	_expect(service._baselines.global.engine_files == _snapshot().engine_files,"Installing data preserves the original engine fingerprint")
	requests.clear()
	_expect(await service.check_now(),"Installed snapshot can be checked again")
	_expect(requests.size() == 1,"Installed revision avoids repeating unchanged downloads")
	_expect(service.update_installed_baseline("global",{}),"Empty pack restores packaged data baseline")
	_expect(service.get_status().bundled_revision == OLD and service.get_status().state == "idle","Rollback does not falsely label old bundled data current")
	var bad: Dictionary = pack.duplicate(true)
	bad.engine_revision = NEW
	_expect(not service.update_installed_baseline("global",bad),"Wrong engine revision cannot replace installed baseline")
	service.free()


func _test_incompatible_engine() -> void:
	_fixtures(_changed(),NEW,false)
	var service: Node = _service()
	_expect(await service.check_now(),"Engine-incompatible data can still be discovered")
	_expect(service.get_status().requires_app_update and not service.get_status().code_compatible,"Changed fixed engine files require an app update")
	_expect(service.get_status().counts.added == 1 and candidates.is_empty(),"Incompatible update reports additions without offering installation")
	service.free()
	_fixtures(_snapshot(),NEW,false)
	service = _service()
	_expect(await service.check_now(),"An engine-only source change can be checked")
	_expect(service.get_status().state == "updates_available" and service.get_status().requires_app_update,"Engine-only changes are not labeled current")
	service.free()


func _test_failures_and_persistence() -> void:
	if FileAccess.file_exists(TEST_SAVE): DirAccess.remove_absolute(TEST_SAVE)
	_fixtures(_changed())
	var service: Node = _service({},TEST_SAVE)
	_expect(await service.check_now(),"Initial successful check is available for stale-state tests")
	var success_time: int = now
	var old_diff: Dictionary = service.get_status().diff.duplicate(true)
	var candidate_count: int = candidates.size()
	var head_url: String = Service.API + "/commits?per_page=1"
	var tree_url: String = Service.API + "/git/trees/" + TREE + "?recursive=1"
	var data_url: String = Service.RAW + NEW + "/umalator-global/skill_data.json"
	var failures_to_try: Array[Dictionary] = [
		{"url":head_url,"reply":_response({},403)},
		{"url":head_url,"reply":_response({},429)},
		{"url":head_url,"reply":_response({},301)},
		{"url":head_url,"reply":{"result":HTTPRequest.RESULT_TIMEOUT,"response_code":0,"body":PackedByteArray()}},
		{"url":head_url,"reply":{"result":HTTPRequest.RESULT_SUCCESS,"response_code":200,"body":"{broken".to_utf8_buffer()}},
		{"url":tree_url,"reply":_response({"sha":TREE,"truncated":true,"tree":[]})},
		{"url":tree_url,"reply":_response({"sha":TREE,"truncated":false,"tree":[{"path":"uma-skill-tools/RaceSolver.ts","type":"blob","sha":BLOB}]})},
		{"url":data_url,"reply":_response(_snapshot().skills)},
		{"url":data_url,"reply":_response({"200001":{"rarity":1,"alternatives":[]}})},
		{"url":data_url,"reply":{"result":HTTPRequest.RESULT_SUCCESS,"response_code":200,"body":"x".repeat(Service.MAX_FILE_BYTES + 1).to_utf8_buffer()}}
	]
	for scenario in failures_to_try:
		var original: Dictionary = replies[scenario.url]
		replies[scenario.url] = scenario.reply
		now += 1
		_expect(not await service.check_now(),"Failed or incomplete request fails the whole check")
		var status: Dictionary = service.get_status()
		_expect(status.state == "error" and status.stale and status.last_success_at == success_time,"Failure preserves successful timestamp as stale, never current")
		_expect(status.diff == old_diff and not status.error.is_empty(),"Failure retains prior findings and explains the current error")
		_expect(candidates.size() == candidate_count,"Failure cannot emit a partial installation candidate")
		replies[scenario.url] = original
	service.set_auto_check(false)
	_expect(not service.auto_check_enabled,"Automatic-check preference has a public readable getter")
	service.free()
	var restored: Node = _service({},TEST_SAVE)
	_expect(not restored.auto_check_enabled,"Automatic-check preference persists")
	_expect(restored.get_status().state == "error" and restored.get_status().stale and restored.get_status().diff == old_diff,"Cached failure and stale successful findings survive restart honestly")
	var restored_candidates: int = candidates.size()
	await process_frame
	_expect(candidates.size() == restored_candidates,"Cached status never emits a cached data candidate")
	var pack: Dictionary = {"schema_version":1,"region":"global","engine_revision":OLD,"source_revision":NEW}
	for field in ["skills","names","meta","outfits","unavailable"]: pack[field] = _changed()[field]
	_expect(restored.update_installed_baseline("global",pack),"Validated installation can be acknowledged after a later failed check")
	_expect(restored.get_status().state == "error" and restored.get_status().stale,"Installation acknowledgement cannot hide a later failed source check")
	restored.free()
	# An interrupted request is explicitly failed on restart.
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE))
	saved.statuses.global.state = "checking"
	saved.statuses.global.bundled_revision = OLD
	saved.statuses.global.counts.added = "malformed cached count"
	var file := FileAccess.open(TEST_SAVE,FileAccess.WRITE)
	file.store_string(JSON.stringify(saved))
	file.close()
	var interrupted: Node = _service({},TEST_SAVE)
	_expect(interrupted.get_status().state == "error" and interrupted.get_status().error.contains("interrupted"),"Interrupted checks cannot persist a misleading checking/current state")
	_expect(interrupted.get_status().counts.added == 0,"Malformed cache counts are safely ignored")
	interrupted.free()


func _test_daily_and_busy() -> void:
	_fixtures(_snapshot(),OLD)
	var service: Node = _service()
	service.set_auto_check(false)
	_expect(not await service.check_now("global",false) and requests.is_empty(),"Disabled automatic checks make no network requests")
	_expect(await service.check_now("global",true),"Manual check still works when automatic checks are disabled")
	service.automatic_enabled = true
	var previous: int = requests.size()
	_expect(not await service.check_now("global",false) and requests.size() == previous,"Automatic checks honor the daily schedule")
	now += Service.DAY
	pause_fetch = true
	service._check_due()
	_expect(service.is_checking(),"Asynchronous fetch does not block the scene while a daily check runs")
	_expect(not await service.check_now("jp",true),"A second check cannot overlap the active request")
	await process_frame
	await process_frame
	_expect(not service.is_checking() and requests.size() == previous + 1,"Due daily check completes once")
	service._check_due()
	_expect(requests.size() == previous + 1,"Minute timer cannot duplicate a completed daily check")
	pause_fetch = false
	_expect(not await service.check_now("unknown",true),"Unknown region cannot start a check")
	service.free()


func _test_jp() -> void:
	var baseline: Dictionary = _snapshot("jp")
	baseline.unavailable = {"skills":[],"outfits":[]}
	var incoming: Dictionary = _changed("jp")
	incoming.unavailable = {"skills":[],"outfits":[]}
	_fixtures(incoming)
	var service: Node = _service({"global":_snapshot(),"jp":baseline})
	_expect(await service.check_now("jp",true),"JP can be checked separately")
	_expect(requests.size() == 6 and candidates.size() == 1 and candidates[0].region == "jp","JP uses its four own data files")
	_expect(not requests.any(func(url: String) -> bool: return url.contains("umalator-global")),"JP checking never substitutes Global availability")
	_expect(service.get_status("global").state == "idle","Checking JP does not claim Global was checked")
	service.free()


func _test_rollback_and_installed_restart() -> void:
	_fixtures(_changed())
	var service: Node = _service()
	pause_fetch = true
	service.check_now()
	_expect(service.is_checking(),"Rollback regression starts with an in-flight request")
	service.set_auto_check(false)
	_expect(service.update_installed_baseline("global",{}),"User can return to bundled data during a check")
	await process_frame
	await process_frame
	_expect(candidates.is_empty() and not service.is_checking(),"Rollback invalidates a late update candidate")
	_expect(service.get_status().state == "idle" and service.get_status().bundled_revision == OLD,"Cancelled check cannot overwrite the rollback status")
	pause_fetch = false
	service.free()
	if FileAccess.file_exists(TEST_SAVE): DirAccess.remove_absolute(TEST_SAVE)
	_fixtures(_changed())
	service = _service({},TEST_SAVE)
	_expect(await service.check_now(),"Installation restart test discovers a candidate")
	var pack: Dictionary = candidates[0].pack
	_expect(service.update_installed_baseline("global",pack),"Installed data is acknowledged before restart")
	var next_check: int = service.get_status().next_check_at
	var last_success: int = service.get_status().last_success_at
	service.free()
	var restored: Node = _service({},TEST_SAVE)
	_expect(restored.update_installed_baseline("global",pack),"App injects its validated installed pack after configure")
	_expect(restored.get_status().next_check_at == next_check and restored.get_status().last_success_at == last_success,"Installed pack restart preserves daily schedule and prior successful check")
	var request_count: int = requests.size()
	_expect(not await restored.check_now("global",false) and requests.size() == request_count,"Restart with an installed pack does not trigger a redundant daily request")
	restored.free()
