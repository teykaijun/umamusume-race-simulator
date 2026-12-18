extends SceneTree
const RaceEngine = preload("res://scripts/race_engine.gd")
const RaceData = preload("res://scripts/race_data.gd")

func _initialize() -> void:
	var engine: RefCounted = RaceEngine.new()
	var roster: Array = RaceData.default_roster()
	for runner in roster:
		runner.skills = ["200332", "200352"]
	var started: int = Time.get_ticks_msec()
	var rows: Array = engine.run_batch(roster, RaceData.course_by_id("10606"), "Good", 12345, 1000)
	if not engine.error.is_empty() or rows.size() != 2:
		push_error(engine.error)
		quit(1)
		return
	print("PASS: 1000 paired comparisons with skills in %.3f seconds" % [float(Time.get_ticks_msec() - started) / 1000.0])
	quit(0)
