extends SceneTree
const Rating = preload("res://scripts/build_rating.gd")
const Data = preload("res://scripts/race_data.gd")
const Store = preload("res://scripts/setup_store.gd")
const Builds = preload("res://scripts/uma_build_store.gd")
const Scenarios = preload("res://scripts/scenario_store.gd")
const Main = preload("res://scripts/main.gd")
const RaceEngine = preload("res://scripts/race_engine.gd")
var checks: int = 0
var failures: int = 0
var app
var directory: String

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test-size="):
			var dimensions: PackedStringArray = arg.trim_prefix("--test-size=").split("x")
			root.size = Vector2i(int(dimensions[0]), int(dimensions[1]))
	_test_table_validation()
	_test_calculation()
	_test_grade_boundaries()
	_test_race_independence()
	await _test_editor_and_storage()
	print("%s: %d build grade/rating checks" % ["PASS" if failures == 0 else "FAIL", checks])
	quit(0 if failures == 0 else 1)

func _test_table_validation() -> void:
	_expect(Rating.available(), "Bundled rating tables load and validate")
	for damaged in [null, "", [], {}, {"profiles": {}}, {"profiles": {}, "stat_scores": [1, 2, 3]}, {"profiles": [], "stat_scores": range(2501)}]:
		_expect(not Rating.tables_valid(damaged), "Damaged rating tables are rejected instead of crashing: " + str(damaged).left(40))

func _test_calculation() -> void:
	var build: Dictionary = Data.default_roster()[0]
	var base: Dictionary = Rating.calculate(build)
	_expect(base.stat_points == 13554 and base.rating == 13554 and base.grade == "A+", "Independent raw-stat fixture: 3841 + 2635 + 2635 + 1808 + 2635 = 13554 (A+)")
	_expect(base.kind == "estimate" and "est." in base.text and "aptitude sheets" in base.tooltip, "Computed values always identify themselves as estimates and disclose missing aptitude inputs")
	for stat in ["speed", "stamina", "power", "guts", "wisdom"]: build[stat] = 1200
	_expect(Rating.calculate(build).rating == 19205, "Five displayed 1200 stats contribute 5 × 3841, independently of race scaling")
	build.speed = 1201
	_expect(Rating.calculate(build).rating == 19213, "1200 to 1201 adds 8 rating points; race above-1200 scaling is not reused")
	for fixture in [[100,66],[600,1143],[1000,2635],[1500,6773],[2000,14280],[2500,23905]]:
		var example: Dictionary = build.duplicate(true)
		for stat in ["speed", "stamina", "power", "guts", "wisdom"]: example[stat] = fixture[0]
		_expect(Rating.calculate(example).stat_points == int(fixture[1]) * 5, "Published independent stat-score fixture " + str(fixture[0]))
	build = Data.default_roster()[0]
	build.outfit_id = "100201"
	build.star_count = 5
	build.unique_level = 6
	build.skills = ["100021", "200351"]
	var rating: Dictionary = Rating.calculate(build)
	_expect(rating.unique_points == 1020 and rating.skill_points == 508 and rating.rating == 15082, "Native unique is counted once at 170 per level, with Maestro's master-data value of 508")
	build.skills.append("200352")
	_expect(Rating.calculate(build).skill_points == 508, "Equipping conflicting gold/white upgrades cannot inflate the rating by double counting")
	build.skills = ["200532"]
	build.strategy_aptitude = "A"
	_expect(Rating.calculate(build).skill_points == 239, "Early Lead uses its 217 master value and style A's 1.1 multiplier")
	build.strategy_aptitude = "G"
	_expect(Rating.calculate(build).skill_points == 152, "Style G uses 0.7 with one final integer rounding step")
	build.skills = ["200682"]
	build.distance_aptitude = "B"
	_expect(Rating.calculate(build).skill_points == 195, "Productive Plan uses distance B's 0.9 multiplier")
	build.skills = ["200433"]
	_expect(Rating.calculate(build).skill_points == -174 and Rating.number(-174) == "-174", "Negative skill values reduce the estimate and format correctly")
	build.skills = ["910081"]
	_expect(Rating.calculate(build).skill_points == 180 and Rating.calculate(build).missing_skills.is_empty(), "Inherited Into High Gear uses its December Global master rating")
	build.strategy_aptitude = "A"
	build.skills = ["201351", "100101111"]
	_expect(Rating.calculate(build).skill_points == 696, "The evolved Pace Chaser skill contributes 633 × 1.1 rounded, including an imported build that still has its parent")
	build.skills = ["future-skill-999"]
	rating = Rating.calculate(build)
	_expect(rating.missing_skills == PackedStringArray(["future-skill-999"]) and "partial estimate" in rating.tooltip, "Unknown rating metadata is omitted with an explicit partial-estimate notice")
	build.skills = []
	var unchanged: int = int(Rating.calculate(build).estimate)
	build.mood = -2
	build.strategy = 3
	build.team_id = 4
	build.fan_count = 999999
	_expect(Rating.calculate(build).estimate == unchanged, "Race mood, chosen race strategy, team and fans do not change career evaluation")
	build.speed = 2600
	_expect("2,500" in Rating.calculate(build).tooltip, "Stats beyond the sourced table are explicitly capped in the estimate")
	_expect(Rating.number(123456) == "123,456", "Rating numbers have readable thousands separators")
	Rating.set_entered(build, 29400, "global")
	_expect(Rating.calculate(build).rating == 29400 and Rating.calculate(build).grade == "UE1" and Rating.calculate(build).kind == "in_game", "An entered game score replaces the displayed estimate and selects its grade")
	build.name = "Renamed"
	build.mood = 2
	_expect(Rating.entered_matches(build), "Renaming and race mood preserve the recorded game rating")
	build.speed += 1
	_expect(not Rating.entered_matches(build) and Rating.calculate(build).kind == "estimate", "A changed stat invalidates an old entered rating")
	Rating.set_entered(build, 68600, "global")
	_expect(Rating.calculate(build, "jp").grade == "US6" and Rating.calculate(build, "jp").region == "global", "An entered Global score keeps its original grade scale when reused in a JP race")
	Rating.set_entered(build, 68600, "jp")
	_expect(Rating.calculate(build, "global").grade == "US4", "JP and Global upper-grade thresholds remain distinct")
	Rating.clear_entered(build)
	_expect(build.game_rating == 0 and not Rating.entered_matches(build), "Clearing a recorded score returns to the estimate")

func _test_grade_boundaries() -> void:
	# Independent master rows and original-author extension checkpoints.
	var fixtures: Array = [[0,"G"],[300,"G+"],[600,"F"],[900,"F+"],[1300,"E"],[1800,"E+"],[2300,"D"],[2900,"D+"],[3500,"C"],[4900,"C+"],[6500,"B"],[8200,"B+"],[10000,"A"],[12100,"A+"],[14500,"S"],[15900,"S+"],[17500,"SS"],[19200,"SS+"],[19600,"UG"],[20000,"UG1"],[23900,"UF"],[28800,"UE"],[34400,"UD"],[40700,"UC"],[47600,"UB"],[55200,"UA"],[63400,"US"]]
	for region in ["global", "jp"]:
		for fixture in fixtures:
			_expect(Rating.grade_for(fixture[0], region).grade == fixture[1], region + " grade starts exactly at " + str(fixture[0]))
			if fixture[0] > 0: _expect(Rating.grade_for(fixture[0] - 1, region).grade != fixture[1], region + " grade is not awarded one point early")
	_expect(Rating.grade_for(68600, "global").grade == "US6" and Rating.grade_for(68600, "jp").grade == "US4", "Snapshot-specific US grade boundaries are not mixed")
	_expect(Rating.grade_for(76000, "jp").grade == "LG" and Rating.grade_for(190400, "jp").grade == "LS24", "JP extended grade checkpoints use the separately sourced table")
	_expect(not Rating.grade_for(100000, "global").known, "An out-of-range Global grade is unavailable instead of inventing a badge")

func _new_app() -> void:
	app = Main.new()
	app.test_mode = true
	app.allow_test_persistence = true
	app.audio_enabled = false
	app.setup_storage_path = directory.path_join("setup.json")
	app.scenarios_directory = directory.path_join("scenarios")
	app.uma_builds_directory = directory.path_join("umas")
	root.add_child(app)
	app.set_process(false)

func _test_race_independence() -> void:
	var roster: Array = Data.default_roster()
	var course: Dictionary = Data.courses()[0].duplicate(true)
	course.region = "global"
	course.race_options = Store.default_race_options()
	course.race_options.simulation_mode = "field"
	course.race_options.num_umas = 2
	course.race_options.order_max = 2
	var plain = RaceEngine.new()
	plain.setup(roster, course, "Good", 9981)
	Rating.set_entered(roster[0], 29400, "global")
	var rated = RaceEngine.new()
	rated.setup(roster, course, "Good", 9981)
	_expect(plain.error.is_empty() and rated.error.is_empty() and plain._trace == rated._trace, "Entered grade/rating metadata leaves the complete native race trace byte-for-byte equivalent")

func _test_editor_and_storage() -> void:
	directory = ProjectSettings.globalize_path("res://builds/test-reports/build-rating-%d" % Time.get_ticks_usec())
	_new_app()
	await process_frame
	app._open_runner_editor(0)
	_expect("A+" in app.build_rating_button.text and "est." in app.board_rows[0].button.text, "Current editor and every pre-race entrant show grade and rating")
	var initial: Dictionary = app._setup_payload().duplicate(true)
	app._show_build_rating()
	await _layout("rating details")
	app.rating_game_input.text = "29400"
	app._apply_entered_rating()
	_expect("UE1" in app.build_rating_button.text and "in-game" in app.board_rows[0].button.text and app.roster[0].game_rating == 29400, "Entering a rating immediately updates editor and field labels")
	for field in ["course_id", "condition", "seed", "race_options"]: _expect(app._setup_payload()[field] == initial[field], "Rating metadata leaves race setting unchanged: " + field)
	app.rating_game_input.text = "not a number"
	app._apply_entered_rating()
	_expect(app.roster[0].game_rating == 29400 and "whole-number" in app.rating_message_label.text, "Invalid rating text keeps the previous valid score")
	app.modal.hide()
	app._open_uma_builds()
	app._save_uma_build_copy()
	var saved: Dictionary = Builds.list_saved(app.uma_builds_directory).rows[0].data
	_expect(saved.uma.game_rating == 29400 and Rating.entered_matches(saved.uma), "An individual build JSON retains the entered value and its binding to the build")
	_expect("UE1" in _text(app.uma_build_list) and "in-game" in _text(app.uma_build_list), "The saved-build list displays the recorded grade and rating")
	app._show_uma_build_preview(saved)
	await _layout("rated Uma preview")
	_expect("UE1" in _text(app.modal_content) and "29,400" in _text(app.modal_content), "Import preview shows the source Uma's grade and rating")
	app.modal.hide()
	app._select_runner(1)
	_expect(app._load_uma_build_document(saved, 1) and Rating.entered_matches(app.roster[1]), "Loading into another slot preserves the entered rating")
	app._rename_runner("Name changed only")
	app._set_mood(4)
	_expect(app.roster[1].game_rating == 29400, "Runner names and race mood do not invalidate a recorded career score")
	app._set_stat(1301, "power")
	_expect(app.roster[1].game_rating == 0 and "est." in app.build_rating_button.text, "Editing a stat clears the stale recorded rating immediately")
	app._select_runner(0)
	app._change_region(1)
	_expect(app.roster[0].game_rating_region == "global" and Rating.entered_matches(app.roster[0]), "Switching the race profile preserves the score's recorded source profile")
	var scenario: Dictionary = Scenarios.document(app._setup_payload(), "Rated scenario")
	var restored: Dictionary = Scenarios.decode(JSON.stringify(scenario)).data
	_expect(restored.roster[0].game_rating == 29400 and Rating.entered_matches(restored.roster[0]), "Scenario JSON round trips preserve entered ratings")
	var altered: Dictionary = saved.duplicate(true)
	altered.uma.speed += 1
	var validated: Dictionary = Builds.validate_document(altered)
	_expect(validated.ok and validated.data.uma.game_rating == 0 and not validated.warnings.is_empty(), "Editing a saved JSON cannot leave a stale rating marked as current")
	var legacy: Dictionary = saved.duplicate(true)
	for key in ["game_rating", "game_rating_region", "game_rating_signature"]: legacy.uma.erase(key)
	_expect(Builds.validate_document(legacy).ok and Builds.validate_document(legacy).data.uma.game_rating == 0, "Older Uma files without rating fields remain compatible")
	app._flush_setup()
	app.queue_free()
	await process_frame
	_new_app()
	await process_frame
	_expect(app.roster[0].game_rating == 29400 and Rating.entered_matches(app.roster[0]), "Closing and reopening restores entered game ratings")
	app._show_build_rating()
	app._clear_entered_rating()
	_expect(app.roster[0].game_rating == 0 and "est." in app.build_rating_button.text, "Use calculated estimate clears a recorded value and saves the choice")
	app.modal.hide()
	app._change_region(0)
	app._open_runner_editor(0)
	app._select_outfit("100101")
	app._set_skill(true, "201351")
	app._set_skill(true, "100101111")
	_expect("100101111" in app.roster[0].skills and "201351" not in app.roster[0].skills, "Selecting Gluttonous Ruler replaces Gourmand on the trained build")
	var invalid_pair: Dictionary = app.roster[0].duplicate(true)
	invalid_pair.skills = ["100101111", "201351"]
	var evolved_only: Dictionary = invalid_pair.duplicate(true)
	evolved_only.skills = ["100101111"]
	_expect(Rating.calculate(invalid_pair).skill_points == Rating.calculate(evolved_only).skill_points, "A conflicting evolution in an imported setup cannot double its rating points")
	_expect(not Data.setup_issues([invalid_pair], "global", "field").is_empty(), "Imported parent and evolution remain visible for correction")
	app._set_skill(true, "201352")
	_expect("201352" in app.roster[0].skills and "100101111" not in app.roster[0].skills, "Selecting a lower version also replaces the evolution")
	app._show_skill_picker()
	app.catalog_search.text = "gourmand"
	app._refresh_catalog()
	_expect("Replaces Gourmand" in _text(app.catalog_list), "Searching for a base skill exposes its evolution and names the replaced skill")
	app.queue_free()
	await process_frame

func _layout(context: String) -> void:
	await process_frame
	await process_frame
	_expect(Rect2(Vector2.ZERO, app.ui.size).encloses(app.modal.get_global_rect()), context + " fits the viewport")
	for child in app.modal_content.get_children(): _expect(app.modal.get_global_rect().grow(1).encloses(child.get_global_rect()), context + " content fits")

func _text(node: Node) -> String:
	var text: String = node.text + "\n" if node is Label else ""
	for child in node.get_children(): text += _text(child)
	return text
