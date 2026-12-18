extends SceneTree

const SetupStore = preload("res://scripts/setup_store.gd")
const RaceData = preload("res://scripts/race_data.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_test_catalogs()
	_test_round_trip()
	_test_invalid_shapes()
	_test_numeric_validation()
	_test_migration()
	_test_options()
	_test_atomic_storage()
	print("%s: %d catalog and setup checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)


func _expect(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func _save_data(region: String = "global") -> Dictionary:
	return {
		"version": 2, "region": region, "roster": RaceData.default_roster(region),
		"course": 0, "course_id": "10606", "condition": "Heavy", "seed": 8341,
		"race_options": SetupStore.default_race_options(),
	}


func _validate(data: Variant) -> Dictionary:
	return SetupStore.validate(data, RaceData.default_roster(), RaceData.courses())


func _test_catalogs() -> void:
	_expect(RaceData.default_roster().size() == 2, "Comparison starts with exactly two editable sample builds")
	_expect(RaceData.default_roster()[0].skills.is_empty(), "Samples must not contain invented or assumed learned skills")
	_expect(RaceData.courses()[0].id == "10606", "Default course uses the real Tokyo 2400m ID")
	_expect(RaceData.course_by_id("10606").slopes.size() > 0, "Real track slopes must survive catalog generation")
	_expect(RaceData.unique_skill_id("100201", 3) == "100021", "Outfit-to-unique mapping must match Silence Suzuka")
	_expect(RaceData.skill_by_id("200352").group_id == RaceData.skill_by_id("200351").group_id, "White/gold upgrades must retain mutual exclusion groups")
	_expect(RaceData.skill_allowed_for_outfit("100021", "100201"), "An outfit can select its own unique")
	_expect(not RaceData.skill_allowed_for_outfit("100021", "100101"), "An outfit cannot select another outfit's native unique")
	_expect(RaceData.skill_allowed_for_outfit("900021", "100101"), "Inherited uniques remain selectable")
	_expect(RaceData.courses("unknown").is_empty(), "Unknown region must not silently become another profile")
	for region in ["global", "jp"]:
		var metadata: Dictionary = RaceData.metadata(region)
		var skills: Array[Dictionary] = RaceData.skill_catalog(region)
		_expect(int(metadata.skill_count) == skills.size(), "Catalog manifest counts must agree")
		_expect(str(metadata.revision).length() == 40, "Catalog data must identify its exact upstream revision")
		var ids: Dictionary = {}
		var missing_names: int = 0
		for skill in skills:
			ids[str(skill.id)] = true
			if str(skill.name).is_empty():
				missing_names += 1
		_expect(ids.size() == skills.size() and missing_names == 0, "Every skill must have a unique stable ID and a display name")
		_expect(int(metadata.sampled_skill_count) > 0 and not str(metadata.get("support_note","")).is_empty(), "Known reference-model limitations remain visible even when field coverage is complete")
	_expect(int(RaceData.metadata().available_skill_count) < int(RaceData.metadata().skill_count), "Global must not label all forward-ported JP skills as released")


func _test_round_trip() -> void:
	for region in ["global", "jp"]:
		var source: Dictionary = _save_data(region)
		source.roster[0].skills = ["200352", "200331"]
		source.roster[0].outfit_id = "100201"
		source.roster[0].unique_level = 5
		source.roster[0].speed = 1800
		source.roster[0].surface_aptitude = "G"
		source.roster[0].strategy_aptitude = "S"
		source.roster[0].strategy = 4
		var loaded: Dictionary = _validate(JSON.parse_string(JSON.stringify(source)))
		_expect(not loaded.is_empty(), "Version 2 JSON must round-trip")
		_expect(loaded.roster == source.roster, "Raw stats, three grades, real skills, outfit and unique level must round-trip unchanged")
		_expect(loaded.region == region and loaded.course_id == "10606" and loaded.condition == "Heavy", "Region and stable course identity must round-trip")
		_expect(loaded.race_options == source.race_options, "Race assumptions must remain reproducible")
		loaded.roster[0].name = "Changed"
		_expect(source.roster[0].name != "Changed", "Validator must not alias mutable input")


func _test_invalid_shapes() -> void:
	for data in [null, false, 12, "saved", [], {}, {"roster": {}}, {"roster": []}]:
		_expect(_validate(data).is_empty(), "Malformed saves must be rejected")
	for key in ["region", "course_id"]:
		var source: Dictionary = _save_data()
		source[key] = []
		_expect(_validate(source).is_empty(), "Profile and course IDs require strings")
	var source: Dictionary = _save_data()
	source.region = "korea"
	_expect(_validate(source).is_empty(), "Unknown regions must be rejected")
	source = _save_data()
	source.version = 8
	_expect(_validate(source).is_empty(), "Future formats must not be misread")
	source = _save_data()
	source.roster[0].skills = ["200352", {}]
	_expect(_validate(source).is_empty(), "Non-string skill IDs must be rejected")
	source = _save_data()
	source.roster[0].surface_aptitude = "SS"
	_expect(_validate(source).is_empty(), "Aptitudes only accept S through G")
	source = _save_data()
	source.roster[0].erase("speed")
	_expect(_validate(source).is_empty(), "Missing raw stats must be rejected")
	_expect(SetupStore.validate(_save_data(), [], RaceData.courses()).is_empty(), "Empty defaults must fail safely")


func _test_numeric_validation() -> void:
	for key in ["speed", "stamina", "power", "guts", "wisdom", "strategy", "mood", "star_count", "unique_level"]:
		for invalid in [{}, [], "1000", true, null, INF, -INF, NAN]:
			var source: Dictionary = _save_data()
			source.roster[0][key] = invalid
			_expect(_validate(source).is_empty(), "Invalid numeric fields must be rejected before conversion")
	var source: Dictionary = _save_data()
	source.roster[0].speed = 1.0e200
	source.roster[0].stamina = -1.0e200
	source.roster[0].mood = -1.0e200
	source.roster[0].strategy = 100
	source.roster[0].unique_level = 100
	source.roster[0].skills = ["200352", "200352", "fake_future_skill"]
	source.roster[0].id = 88
	source.roster[0].color = "invalid"
	var clean: Dictionary = _validate(source)
	_expect(clean.roster[0].speed == 3000 and clean.roster[0].stamina == 1, "Finite out-of-range stats clamp without overflowing")
	_expect(clean.roster[0].mood == -2 and clean.roster[0].strategy == 4 and clean.roster[0].unique_level == 6, "Bounded game settings clamp correctly")
	_expect(clean.roster[0].skills == ["200352","fake_future_skill"] and "kept" in clean.migration_notice, "Unknown saved skills are retained with an explicit review notice")
	_expect(clean.roster[0].id == 0 and clean.roster[0].color != "invalid", "Saved JSON cannot override renderer identity/assets")
	source = _save_data()
	source.roster[0].skills = ["200352", "200351"]
	clean = _validate(source)
	_expect(clean.roster[0].skills.size() == 2 and "conflicting" in clean.migration_notice, "Conflicting learned upgrades must be preserved and flagged instead of silently discarded")
	source.roster[0].skills = ["201011", "201012"]
	clean = _validate(source)
	_expect(clean.roster[0].skills.size() == 2 and "conflicting" in clean.migration_notice, "Saved debuff upgrade conflicts must remain intact with a visible correction notice")
	source.roster[0].skills = ["201012", "201082"]
	clean = _validate(source)
	_expect(clean.roster[0].skills.size() == 2 and not "conflicting" in clean.migration_notice, "Distinct debuff families must remain valid learned skills")
	source.roster[0].outfit_id = "106301"
	clean = _validate(source)
	_expect(clean.roster[0].outfit_id == "106301" and "outfit unavailable" in clean.migration_notice, "Unavailable saved outfits must be retained with a visible correction notice")
	source.roster[0].outfit_id = "100201"
	source.roster[0].skills = ["100011"]
	clean = _validate(source)
	_expect("do not match" in clean.migration_notice, "Mismatched native uniques must be explained before runtime rejection")


func _test_migration() -> void:
	var old_roster: Array = []
	for index in range(8):
		old_roster.append({"name": "Prototype %d" % index, "speed": 1200, "stamina": 1000, "power": 1000, "guts": 900, "wisdom": 1100, "strategy": 1, "aptitude": 0.93, "mood": 1.04, "skills": ["final_spark", "corner_ace"]})
	var source: Dictionary = {"version": 1, "roster": old_roster, "course": 3, "seed": 44, "condition": "Good"}
	var loaded: Dictionary = _validate(source)
	_expect(not loaded.is_empty() and loaded.version == 2 and loaded.roster.size() == 2, "An eight-runner prototype save migrates to two comparison builds")
	_expect(loaded.roster[0].skills.is_empty(), "Prototype-only invented skills must not survive as game skills")
	_expect(loaded.roster[0].mood == 2 and loaded.roster[0].surface_aptitude == "B", "Legacy multipliers convert to explicit mood and provisional grades")
	_expect(loaded.migration_notice.length() > 30, "Migration must visibly explain removed skills and provisional aptitudes")
	_expect(RaceData.course_by_id(loaded.course_id).distance == 1600, "Legacy course index must map to its original distance")


func _test_options() -> void:
	var options: Dictionary = SetupStore.validate_race_options({"num_umas": 10, "order_min": 15, "order_max": 2, "popularity": 18, "weather": 9, "grade": 101, "dueling": true})
	_expect(options.num_umas == 9 and options.order_min == 2 and options.order_max == 9, "Unsupported field sizes must normalize to a supported field and valid rank bounds")
	_expect(options.popularity == 1 and options.weather == 4 and options.grade == 100, "Saved options must match the reference G1 and popularity1 assumptions")
	_expect(SetupStore.validate_race_options({"field_grade":300}).field_grade == 300, "Shared-race G3 grade survives validation")
	_expect(SetupStore.validate_race_options({"field_grade":101}).is_empty(), "Unknown field grade cannot become a different race")
	_expect(not options.jp_full_throttle_upper and options.jp_stamina_contest_factor == "reference", "Old scenarios retain conservative JP defaults")
	_expect(SetupStore.validate_race_options({"jp_full_throttle_upper":"on"}).is_empty(), "JP spurt assumption requires a boolean")
	_expect(SetupStore.validate_race_options({"jp_stamina_contest_factor":"random"}).is_empty(), "Stamina Contest requires a documented sensitivity case")
	for factor in ["low", "reference", "high"]:
		var stored: Dictionary = _save_data()
		stored.race_options.merge({"jp_full_throttle_upper":true,"jp_stamina_contest_factor":factor},true)
		var restored: Dictionary = _validate(JSON.parse_string(JSON.stringify(stored)))
		_expect(restored.race_options.jp_full_throttle_upper and restored.race_options.jp_stamina_contest_factor == factor, "Scenario JSON preserves JP assumptions")
	_expect(options.dueling, "Explicit simulation assumptions must survive validation")
	_expect(SetupStore.validate_race_options({"dueling": "true"}).is_empty(), "Boolean assumptions require boolean values")
	_expect(SetupStore.validate_race_options({"weather": NAN}).is_empty(), "Race conditions reject non-finite numbers")
	for size in [9,12,18]:
		options = SetupStore.validate_race_options({"num_umas":size,"order_max":size})
		_expect(options.num_umas == size and options.order_max == size, "Each supported field size must survive persistence")
	var source: Dictionary = _save_data()
	source.race_options.merge({"num_umas":10,"order_max":10,"grade":200,"popularity":2},true)
	var loaded: Dictionary = _validate(source)
	_expect(loaded.race_options.num_umas == 9 and loaded.race_options.grade == 100 and loaded.race_options.popularity == 1, "Old unsupported assumptions must become runnable")
	_expect("num umas changed from 10 to 9" in loaded.migration_notice and "grade changed" in loaded.migration_notice and "popularity changed" in loaded.migration_notice, "Every corrected unsupported assumption must be disclosed")


func _test_atomic_storage() -> void:
	var folder: String = "user://setup-store-tests-%d" % Time.get_ticks_usec()
	var path: String = folder.path_join("setup.json")
	var source: Dictionary = _save_data()
	source.version = 3
	source.reserve_roster = RaceData.default_field_roster(18)
	source.reserve_roster[17].name = "Reserved Uma"
	source.reserve_roster[17].skills = ["future-unknown-id"]
	source.roster[0].training_wins = 28
	source.roster[0].fan_count = 250000
	source.roster[0].team_id = 2
	var first: Dictionary = SetupStore.save_atomic(path,source,RaceData.default_roster(),RaceData.courses())
	_expect(first.ok,"Atomic save creates a verified setup in a new directory")
	var load_result: Dictionary = SetupStore.read_saved(path,RaceData.default_roster(),RaceData.courses())
	_expect(load_result.ok and load_result.data.reserve_roster.size() == 18 and load_result.data.reserve_roster[17].skills == ["future-unknown-id"],"Inactive runners and unknown IDs survive disk persistence")
	_expect(load_result.data.roster[0].training_wins == 28 and load_result.data.roster[0].fan_count == 250000 and load_result.data.roster[0].team_id == 2,"Skill-specific inputs survive storage")
	source.seed = 9876
	_expect(SetupStore.save_atomic(path,source,RaceData.default_roster(),RaceData.courses()).ok,"Atomic replacement works over an existing save")
	_expect(SetupStore.read_saved(path,RaceData.default_roster(),RaceData.courses()).data.seed == 9876,"Primary file contains the latest verified edit")
	var broken = FileAccess.open(path,FileAccess.WRITE)
	broken.store_string("{ interrupted save")
	broken.close()
	load_result = SetupStore.read_saved(path,RaceData.default_roster(),RaceData.courses())
	_expect(load_result.ok and load_result.recovered and load_result.data.seed == 8341,"A corrupt primary recovers the prior valid backup with a visible recovery flag")
	_expect(FileAccess.get_file_as_string(path) == "{ interrupted save","Recovery reads do not erase the corrupt source")
	_expect(SetupStore.save_atomic(path,source,RaceData.default_roster(),RaceData.courses()).ok and FileAccess.get_file_as_string(path + ".corrupt") == "{ interrupted save","The next save preserves corrupt input separately and retains the valid backup")
	DirAccess.make_dir_absolute(folder.path_join("directory.json"))
	var failure: Dictionary = SetupStore.save_atomic(folder.path_join("directory.json"),source,RaceData.default_roster(),RaceData.courses())
	_expect(not failure.ok and not str(failure.error).is_empty(),"A replacement failure is reported instead of claiming Saved")
	var invalid: Dictionary = source.duplicate(true)
	invalid.reserve_roster = [{}]
	_expect(_validate(invalid).is_empty(),"Malformed reserve fields are rejected rather than silently lost")
