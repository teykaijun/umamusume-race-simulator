extends RefCounted
## Career evaluation display, independent of the race calculation.
const RaceData = preload("res://scripts/race_data.gd")
const CORE_FIELDS: Array[String] = ["speed", "stamina", "power", "guts", "wisdom", "outfit_id", "star_count", "unique_level", "surface_aptitude", "distance_aptitude", "strategy_aptitude"]
static var _data: Dictionary = {}
static var _cache: Dictionary = {}

const TABLE_PATH: String = "res://data/build-rating.json"
const MAX_TABLE_STAT: int = 2500

static func _tables() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
		if tables_valid(parsed):
			_data = parsed
		else:
			push_warning("Build rating tables are missing or damaged: " + TABLE_PATH)
			# An empty profile set yields "—" grades instead of a script error.
			return {"profiles": {}, "stat_scores": [], "unavailable": true}
	return _data

static func tables_valid(parsed: Variant) -> bool:
	return parsed is Dictionary and parsed.get("profiles") is Dictionary and parsed.get("stat_scores") is Array and parsed.stat_scores.size() > MAX_TABLE_STAT

static func available() -> bool:
	return not bool(_tables().get("unavailable", false))

static func signature(build: Dictionary) -> String:
	var core: Dictionary = {}
	for key in CORE_FIELDS: core[key] = build.get(key, "" if key.ends_with("aptitude") or key == "outfit_id" else 0)
	var skills: Array = build.get("skills", []).duplicate()
	skills.sort()
	core.skills = skills
	return JSON.stringify(core).sha256_text()

static func entered_matches(build: Dictionary) -> bool:
	return int(build.get("game_rating", 0)) > 0 and str(build.get("game_rating_region", "")) in RaceData.REGIONS and str(build.get("game_rating_signature", "")) == signature(build)

static func set_entered(build: Dictionary, rating: int, region: String) -> void:
	build.game_rating = clampi(rating, 0, 999999)
	build.game_rating_region = region if rating > 0 else ""
	build.game_rating_signature = signature(build) if rating > 0 else ""

static func clear_entered(build: Dictionary) -> void:
	build.game_rating = 0
	build.game_rating_region = ""
	build.game_rating_signature = ""

static func grade_for(rating: int, region: String = "global") -> Dictionary:
	var profile: Dictionary = _tables().profiles.get(region, {})
	if profile.is_empty() or rating < 0 or rating > int(profile.grade_max): return {"grade": "—", "next": -1, "next_grade": "", "known": false}
	var grade: String = "G"
	for row in profile.grades:
		if rating < int(row.min): return {"grade": grade, "next": int(row.min), "next_grade": str(row.label), "known": true}
		grade = str(row.label)
	return {"grade": grade, "next": -1, "next_grade": "", "known": true}

static func calculate(build: Dictionary, region: String = "global") -> Dictionary:
	var cache_key: String = region + "/" + signature(build) + "/" + str(build.get("game_rating", 0)) + "/" + str(build.get("game_rating_signature", "")) + "/" + str(build.get("game_rating_region", "")) + "/" + str(RaceData.metadata(region).get("revision", ""))
	if _cache.has(cache_key): return _cache[cache_key].duplicate(true)
	var profile: Dictionary = _tables().profiles.get(region, {})
	var notes: PackedStringArray = ["Estimate from bundled rating tables. Full aptitude sheets are not recorded: every distance-tagged skill uses the entered distance grade, and every style-tagged skill uses the entered strategy grade."]
	var stat_points: int = 0
	var tables: Dictionary = _tables()
	if bool(tables.get("unavailable", false)): notes.append("The bundled rating tables could not be read, so this estimate is unavailable. Reinstall the app or enter the in-game rating.")
	for stat in ["speed", "stamina", "power", "guts", "wisdom"]:
		var value: int = int(build.get(stat, 0))
		if tables.stat_scores.size() > MAX_TABLE_STAT: stat_points += int(tables.stat_scores[clampi(value, 0, MAX_TABLE_STAT)])
		if value > 2500: notes.append("%s exceeds the 2,500-stat rating table; its estimate is capped at 2,500. Enter the in-game rating for this build." % str(stat).capitalize())
	var missing: PackedStringArray = []
	var groups: Dictionary = {}
	var counts: Dictionary = {}
	var unique_points: int = 0
	var unique_id: String = RaceData.unique_skill_id(str(build.get("outfit_id", "")), int(build.get("star_count", 3)), region)
	var learned: Array = build.get("skills", [])
	var seen: Dictionary = {}
	for skill_value in learned:
		var id: String = str(skill_value)
		if seen.has(id): continue
		seen[id] = true
		# The matching native unique's level bonus is known even when a newer
		# skill has no per-skill master row in the bundled snapshot.
		if not unique_id.is_empty() and id == unique_id:
			unique_points = int(build.get("unique_level", 1)) * (120 if int(build.get("star_count", 3)) <= 2 else 170)
			continue
		var entry: Dictionary = profile.get("skills", {}).get(id, {})
		if entry.is_empty(): missing.append(id); continue
		if int(entry.rarity) in [3, 4, 5]:
			notes.append("Native unique %s does not match the chosen outfit; it is omitted from the estimate." % id)
			continue
		var points: float = float(entry.points)
		if bool(entry.get("distance", false)): points = _f32(points * _f32(_aptitude_factor(str(build.get("distance_aptitude", "A")))))
		if bool(entry.get("style", false)): points = _f32(points * _f32(_aptitude_factor(str(build.get("strategy_aptitude", "A")))))
		var value: int = int(floorf(points + 0.5))
		var group: String = str(RaceData.skill_by_id(id, region).get("group_id", entry.group))
		groups[group] = maxi(int(groups.get(group, value)), value)
		counts[group] = int(counts.get(group, 0)) + 1
	var skill_points: int = 0
	for group in groups:
		skill_points += int(groups[group])
		if int(counts[group]) > 1: notes.append("Conflicting skill upgrades in group %s: only the highest point value is counted." % group)
	if not missing.is_empty(): notes.append("Rating metadata is missing for %d selected skill(s), omitted from this partial estimate: %s." % [missing.size(), ", ".join(missing)])
	if not unique_id.is_empty() and not learned.has(unique_id): notes.append("The outfit's native unique is not selected; no native unique points are added.")
	var estimate: int = maxi(0, stat_points + unique_points + skill_points)
	var manual: bool = entered_matches(build)
	var displayed: int = int(build.game_rating) if manual else estimate
	var grading_region: String = str(build.game_rating_region) if manual else region
	var grade: Dictionary = grade_for(displayed, grading_region)
	if not bool(grade.known): notes.append("The rating is outside the bundled %s grade scale; its grade is unavailable." % grading_region.to_upper())
	var result: Dictionary = {"rating": displayed, "estimate": estimate, "grade": str(grade.grade), "next": int(grade.next), "next_grade": str(grade.next_grade), "kind": "in_game" if manual else "estimate", "region": grading_region, "stat_points": stat_points, "unique_points": unique_points, "skill_points": skill_points, "missing_skills": missing, "notes": notes}
	result.text = "%s · %s %s" % [result.grade, number(displayed), "in-game" if manual else "est."]
	result.tooltip = ("In-game rating entered by you (%s)." % grading_region.to_upper() if manual else "Estimated career rating, not a confirmed in-game value.") + "\n" + "\n".join(notes)
	if _cache.size() >= 512: _cache.clear()
	_cache[cache_key] = result.duplicate(true)
	return result

static func _aptitude_factor(grade: String) -> float:
	if grade in ["S", "A"]: return 1.1
	if grade in ["B", "C"]: return 0.9
	if grade in ["D", "E", "F"]: return 0.8
	return 0.7

static func _f32(value: float) -> float:
	return PackedFloat32Array([value])[0]

static func number(value: int) -> String:
	if value < 0: return "-" + number(-value)
	var digits: String = str(value)
	var result: String = ""
	for index in range(digits.length()):
		if index > 0 and (digits.length() - index) % 3 == 0: result += ","
		result += digits[index]
	return result
