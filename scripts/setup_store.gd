extends RefCounted
## Validate versioned local setups before they reach the editor or native bridge.

const RaceData = preload("res://scripts/race_data.gd")
const BuildRating = preload("res://scripts/build_rating.gd")
const VrmLibrary = preload("res://scripts/vrm_library.gd")
const STAT_KEYS: Array[String] = ["speed", "stamina", "power", "guts", "wisdom"]
const APTITUDE_KEYS: Array[String] = ["surface_aptitude", "distance_aptitude", "strategy_aptitude"]
const CONDITIONS: Array[String] = ["Good", "Yielding", "Soft", "Heavy"]
const FIELD_SIZES: Array[int] = [9, 12, 18]
const ACTUAL_FIELD_SIZES: Array[int] = [2, 9, 12, 18]
const RACE_GRADES: Array[int] = [100,200,300,400,700,800,900,999]


static func default_race_options() -> Dictionary:
	return {
		"weather": 1, "season": 1, "time": 2, "num_umas": 9,
		"order_min": 1, "order_max": 9, "position_keep": "approximate",
		"skill_wisdom_check": true, "rushed": true, "sync_rng": true,
		"lead_competition": false, "dueling": false, "field_dueling": true, "field_spot_struggle": true, "lane_movement": true,
		"jp_full_throttle_upper": false,
		"jp_stamina_contest_factor": "reference",
		"grade": 100, "field_grade": 100, "popularity": 1,
		"simulation_mode": "comparison",
	}


static func validate(data: Variant, default_roster: Array, courses: Array) -> Dictionary:
	if not data is Dictionary or courses.is_empty() or default_roster.is_empty():
		return {}
	var version_value: Variant = data.get("version", 1)
	if not _is_number(version_value) or not float(version_value) in [1.0, 2.0, 3.0]:
		return {}
	var version: int = int(version_value)
	var region_value: Variant = data.get("region", "global")
	if not region_value is String or not RaceData.REGIONS.has(region_value):
		return {}
	var region: String = str(region_value)
	var selected_courses: Array = courses
	if str(courses[0].get("region", "global")) != region:
		selected_courses = RaceData.courses(region)
	var saved: Variant = data.get("roster")
	if not saved is Array or saved.size() < 2:
		return {}
	if version == 2 and saved.size() != 2:
		return {}
	if version == 3 and not ACTUAL_FIELD_SIZES.has(saved.size()): return {}
	var roster_count: int = saved.size() if version == 3 else 2
	var identity_defaults: Array[Dictionary] = RaceData.default_field_roster(roster_count,region)
	for index in range(mini(default_roster.size(),identity_defaults.size())):
		identity_defaults[index] = default_roster[index].duplicate(true)
	var notices: Array[String] = []
	if version == 1:
		notices.append("Migrated the first two prototype runners. Removed invented skill IDs; converted the old shared aptitude into three provisional grades and converted mood. Check these against your in-game builds.")
	var clean_roster: Array[Dictionary] = []
	for index in range(roster_count):
		var raw: Variant = saved[index]
		if not raw is Dictionary or not raw.get("name") is String or not raw.get("skills") is Array:
			return {}
		var clean: Dictionary = identity_defaults[index].duplicate(true)
		clean.id = index
		for key in STAT_KEYS:
			if not _is_number(raw.get(key)):
				return {}
			clean[key] = _clamped_int(raw[key], 1, 3000)
		for key in ["strategy", "mood"]:
			if not _is_number(raw.get(key)):
				return {}
		clean.strategy = _clamped_int(raw.strategy, 0, 4)
		if version == 1:
			if not _is_number(raw.get("aptitude")):
				return {}
			var legacy_grade: String = _legacy_aptitude(float(raw.aptitude))
			for key in APTITUDE_KEYS:
				clean[key] = legacy_grade
			clean.mood = clampi(roundi((clampf(float(raw.mood), 0.96, 1.04) - 1.0) / 0.02), -2, 2)
		else:
			clean.mood = _clamped_int(raw.mood, -2, 2)
			for key in APTITUDE_KEYS:
				var aptitude: Variant = raw.get(key)
				if not aptitude is String or not RaceData.APTITUDES.has(aptitude):
					return {}
				clean[key] = str(aptitude)
		var title: String = str(raw.name).replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().left(64)
		clean.name = str(identity_defaults[index].name) if title.is_empty() else title
		var outfit_value: Variant = raw.get("outfit_id", "")
		if not outfit_value is String:
			return {}
		var outfit: Dictionary = RaceData.outfit_by_id(str(outfit_value), region)
		clean.outfit_id = str(outfit_value)
		if not str(outfit_value).is_empty() and outfit.is_empty():
			notices.append("%s: an outfit outside this data snapshot was kept for review." % clean.name)
		elif not outfit.is_empty() and not bool(outfit.get("available", true)):
			notices.append("%s has an outfit unavailable in this region's snapshot. Select an available outfit before comparing." % clean.name)
		for key in ["star_count", "unique_level"]:
			if not _is_number(raw.get(key, clean[key])):
				return {}
		clean.star_count = _clamped_int(raw.get("star_count", 3), maxi(1, int(outfit.get("rarity", 1))), 5)
		clean.unique_level = _clamped_int(raw.get("unique_level", 1), 1, 6)
		for key in ["training_wins","fan_count","team_id","arc_potential","legendary_inn","team_rank_s","performance_levels"]:
			if not _is_number(raw.get(key,0)): return {}
			clean[key] = _clamped_int(raw.get(key,0),0,{"training_wins":999,"fan_count":1000000000,"team_id":18,"arc_potential":100,"legendary_inn":1,"team_rank_s":1,"performance_levels":999}[key])
		if not _is_number(raw.get("popularity",1)): return {}
		clean.popularity = _clamped_int(raw.get("popularity",1),1,18)
		# Appearance only: a VRM model id ("" is the built-in runner).
		var model_value: Variant = raw.get("model", "")
		clean.model = VrmLibrary.clean_model_id(model_value)
		if model_value is String and not str(model_value).is_empty() and str(clean.model).is_empty():
			notices.append("%s: an unsupported character model reference was replaced by the built-in runner." % clean.name)
		var skills: Array[String] = []
		var dropped: int = 0
		var unavailable: bool = false
		var groups: Dictionary = {}
		var conflict: bool = false
		var mismatched: bool = false
		for skill_value in raw.skills:
			if not skill_value is String:
				return {}
			var skill: Dictionary = RaceData.skill_by_id(str(skill_value), region)
			if skill.is_empty():
				dropped += 1
				if version != 1 and not skills.has(skill_value): skills.append(str(skill_value))
				continue
			if skills.has(skill_value):
				continue
			skills.append(str(skill_value))
			mismatched = mismatched or not RaceData.skill_allowed_for_outfit(str(skill_value), str(clean.outfit_id), int(clean.star_count), region)
			unavailable = unavailable or not bool(skill.available)
			var group: String = str(skill.group_id)
			if groups.has(group):
				conflict = true
			groups[group] = str(skill_value)
		clean.skills = skills
		if not _is_number(raw.get("game_rating", 0)) or not raw.get("game_rating_region", "") is String or not raw.get("game_rating_signature", "") is String: return {}
		clean.game_rating = _clamped_int(raw.get("game_rating", 0), 0, 999999)
		clean.game_rating_region = str(raw.get("game_rating_region", ""))
		clean.game_rating_signature = str(raw.get("game_rating_signature", ""))
		if not BuildRating.entered_matches(clean):
			if int(clean.game_rating) > 0: notices.append("%s: the saved in-game rating no longer matches this build. Showing an estimate instead." % clean.name)
			BuildRating.clear_entered(clean)
		if dropped > 0 and version != 1:
			notices.append("%s: kept %d skill ID(s) missing from this data snapshot. Review them before racing." % [clean.name, dropped])
		if unavailable:
			notices.append("%s contains skills not marked available in this region's snapshot." % clean.name)
		if conflict:
			notices.append("%s has conflicting skill upgrades. Select one skill per group before comparing." % clean.name)
		if mismatched:
			notices.append("%s has unique or evolved skills that do not match its outfit and stars. Review those skills before comparing." % clean.name)
		clean_roster.append(clean)
	var course_value: Variant = data.get("course", 0)
	var course_id_value: Variant = data.get("course_id", "")
	var seed_number: Variant = data.get("seed", 2026)
	var sample_number: Variant = data.get("sample_count", 50)
	var track_condition: Variant = data.get("condition", "Good")
	if not _is_number(course_value) or not _is_number(seed_number) or not _is_number(sample_number) or not track_condition is String or not course_id_value is String:
		return {}
	var selected_index: int = _clamped_int(course_value, 0, selected_courses.size() - 1)
	if version == 1:
		selected_index = _legacy_course(_clamped_int(course_value, 0, 5), selected_courses)
	elif not str(course_id_value).is_empty():
		var found: bool = false
		for index in range(selected_courses.size()):
			if str(selected_courses[index].id) == str(course_id_value):
				selected_index = index
				found = true
				break
		if not found:
			notices.append("Saved course ID was unavailable; selected the saved course index instead.")
	var options: Dictionary = validate_race_options(data.get("race_options", {}))
	if options.is_empty():
		return {}
	var original_options: Dictionary = data.get("race_options", {})
	for key in options:
		if original_options.has(key) and original_options[key] != options[key]:
			notices.append("Race setting %s changed from %s to %s to match the supported assumptions." % [str(key).replace("_", " "), str(original_options[key]), str(options[key])])
	var result: Dictionary = {
		"version": 3 if version == 3 else 2, "region": region, "roster": clean_roster,
		"course": selected_index, "course_id": str(selected_courses[selected_index].id),
		"condition": track_condition if CONDITIONS.has(track_condition) else "Good",
		"seed": _clamped_int(seed_number, 1, 999999999), "race_options": options,
		"sample_count": _clamped_int(sample_number, 10, 1000),
		"migration_notice": " ".join(notices), "migration_warnings": notices,
	}
	result.selected_runner = _clamped_int(data.get("selected_runner",0),0,roster_count-1) if _is_number(data.get("selected_runner",0)) else 0
	result.setup_tab = _clamped_int(data.get("setup_tab",0),0,1) if _is_number(data.get("setup_tab",0)) else 0
	result.reserve_roster = clean_roster.duplicate(true)
	if data.has("reserve_roster"):
		if not data.reserve_roster is Array or not ACTUAL_FIELD_SIZES.has(data.reserve_roster.size()) or data.reserve_roster.size() < roster_count: return {}
		var reserve_source: Dictionary = data.duplicate(true)
		reserve_source.erase("reserve_roster")
		reserve_source.version = 3
		reserve_source.roster = data.reserve_roster
		var reserve: Dictionary = validate(reserve_source,RaceData.default_field_roster(data.reserve_roster.size(),region),selected_courses)
		if reserve.is_empty(): return {}
		result.reserve_roster = reserve.roster
		for index in range(roster_count): result.reserve_roster[index] = clean_roster[index].duplicate(true)
	return result


static func read_saved(path: String, defaults: Array, courses: Array) -> Dictionary:
	var primary: Dictionary = _read_valid(path,defaults,courses)
	if not primary.is_empty(): return {"ok":true,"data":primary,"recovered":false,"exists":true,"error":""}
	var backup: Dictionary = _read_valid(path + ".bak",defaults,courses)
	if not backup.is_empty(): return {"ok":true,"data":backup,"recovered":true,"exists":true,"error":"","notice":"Recovered the previous saved setup from its backup. Your next edit will save normally."}
	var exists: bool = FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")
	return {"ok":false,"data":{},"recovered":false,"exists":exists,"error":"The saved setup and its backup could not be read. They have been left unchanged." if exists else ""}


static func save_atomic(path: String, data: Dictionary, defaults: Array, courses: Array) -> Dictionary:
	if path.is_empty() or validate(data,defaults,courses).is_empty(): return {"ok":false,"error":"This setup could not be validated for saving."}
	var directory: String = path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(directory) != OK: return {"ok":false,"error":"The setup folder could not be created."}
	var previous: Dictionary = _read_valid(path,defaults,courses)
	if not previous.is_empty():
		var backup_error: String = _replace_text(path + ".bak",FileAccess.get_file_as_string(path))
		if not backup_error.is_empty(): return {"ok":false,"error":"The backup could not be saved. " + backup_error}
	elif FileAccess.file_exists(path):
		# Keep unreadable content for recovery instead of replacing the only copy.
		if DirAccess.copy_absolute(path,path + ".corrupt") != OK: return {"ok":false,"error":"The unreadable setup could not be preserved; saving was stopped."}
	var error: String = _replace_text(path,JSON.stringify(data,"\t"))
	if not error.is_empty(): return {"ok":false,"error":error}
	if _read_valid(path,defaults,courses).is_empty(): return {"ok":false,"error":"The saved setup could not be verified."}
	if not FileAccess.file_exists(path + ".bak"):
		var backup_error: String = _replace_text(path + ".bak",FileAccess.get_file_as_string(path))
		if not backup_error.is_empty(): return {"ok":false,"error":"The setup was written, but its backup could not be created. " + backup_error}
	return {"ok":true,"error":""}


static func _read_valid(path: String, defaults: Array, courses: Array) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var file = FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length() > 16 * 1024 * 1024: return {}
	var json := JSON.new()
	var parsed_ok: bool = json.parse(file.get_as_text()) == OK
	file.close()
	return validate(json.data,defaults,courses) if parsed_ok else {}


static func _replace_text(path: String, text: String) -> String:
	var temporary: String = path + ".tmp"
	var file = FileAccess.open(temporary,FileAccess.WRITE)
	if file == null: return "The temporary save could not be opened."
	file.store_string(text)
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK or FileAccess.get_file_as_string(temporary) != text: return "The temporary save could not be verified."
	# Same-directory rename replaces the destination atomically on supported hosts.
	if DirAccess.rename_absolute(temporary,path) != OK: return "The saved setup could not be replaced."
	return ""


static func validate_race_options(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var clean: Dictionary = default_race_options()
	if value.has("simulation_mode"):
		if value.simulation_mode not in ["comparison","field"]: return {}
		clean.simulation_mode = value.simulation_mode
	var limits: Dictionary = {
		"weather": [1, 4], "season": [1, 5], "time": [0, 4], "num_umas": [2, 18],
		"order_min": [1, 18], "order_max": [1, 18], "grade": [100, 999], "popularity": [1, 18],
	}
	for key in limits:
		if value.has(key):
			if not _is_number(value[key]):
				return {}
			clean[key] = _clamped_int(value[key], int(limits[key][0]), int(limits[key][1]))
	for key in ["skill_wisdom_check", "rushed", "sync_rng", "lead_competition", "dueling", "field_dueling", "field_spot_struggle", "lane_movement", "jp_full_throttle_upper"]:
		if value.has(key):
			if not value[key] is bool:
				return {}
			clean[key] = value[key]
	if not value.has("field_dueling") and value.has("dueling"): clean.field_dueling = value.dueling
	if value.has("jp_stamina_contest_factor"):
		if value.jp_stamina_contest_factor not in ["low", "reference", "high"]: return {}
		clean.jp_stamina_contest_factor = value.jp_stamina_contest_factor
	if value.has("position_keep"):
		if not value.position_keep is String:
			return {}
		clean.position_keep = "off" if value.position_keep == "off" else "approximate"
	var supported_sizes: Array[int] = ACTUAL_FIELD_SIZES if clean.simulation_mode == "field" else FIELD_SIZES
	if not supported_sizes.has(int(clean.num_umas)):
		clean.num_umas = 9
	clean.order_min = mini(int(clean.order_min), int(clean.num_umas))
	clean.order_max = mini(int(clean.order_max), int(clean.num_umas))
	if int(clean.order_min) > int(clean.order_max):
		var previous_min: int = int(clean.order_min)
		clean.order_min = clean.order_max
		clean.order_max = previous_min
	# The pinned comparison function fixes these values internally.
	clean.popularity = 1
	clean.grade = 100
	if value.has("field_grade"):
		if not _is_number(value.field_grade) or not RACE_GRADES.has(int(value.field_grade)) or float(value.field_grade) != int(value.field_grade): return {}
		clean.field_grade = int(value.field_grade)
	return clean


static func _legacy_aptitude(value: float) -> String:
	var old_values: Array[float] = [1.1, 1.0, 0.93, 0.85]
	var best: int = 0
	for index in range(1, old_values.size()):
		if absf(value - old_values[index]) < absf(value - old_values[best]):
			best = index
	return RaceData.APTITUDES[best]


static func _legacy_course(index: int, courses: Array) -> int:
	var old_tracks: Array[int] = [10006, 10005, 10008, 10006, 10007, 10101]
	var old_distances: Array[int] = [2400, 2500, 3200, 1600, 1200, 2000]
	for current in range(courses.size()):
		if int(courses[current].track_id) == old_tracks[index] and int(courses[current].distance) == old_distances[index]:
			if str(courses[current].surface) == ("Dirt" if index == 5 else "Turf"):
				return current
	return 0


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _clamped_int(value: Variant, minimum: int, maximum: int) -> int:
	return int(clampf(float(value), float(minimum), float(maximum)))
