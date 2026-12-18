extends RefCounted
## Display data from a pinned Umalator source snapshot; formulas use the same
## region's original source data through the native simulation bridge.

static var _catalogs: Dictionary = {}
static var _indexes: Dictionary = {}
const SkillDataStore = preload("res://scripts/skill_data_store.gd")
const REGIONS: Array[String] = ["global", "jp"]
const APTITUDES: Array[String] = ["S", "A", "B", "C", "D", "E", "F", "G"]


static func _catalog(region: String) -> Dictionary:
	if not REGIONS.has(region):
		return {}
	var updated: Dictionary = SkillDataStore.catalog_for(region)
	if not updated.is_empty():
		return updated
	if not _catalogs.has(region):
		var path: String = "res://data/catalog_%s.json" % region
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			push_error("Could not load the %s game-data catalog." % region)
			return {}
		_catalogs[region] = parsed
	return _catalogs[region]


static func invalidate(region: String) -> void:
	for category in ["skills", "outfits", "courses"]:
		_indexes.erase(region + "/" + category)


static func _rows(category: String, region: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var values: Array = _catalog(region).get(category, [])
	rows.assign(values)
	return rows


static func courses(region: String = "global") -> Array[Dictionary]:
	return _rows("courses", region)


static func skill_catalog(region: String = "global") -> Array[Dictionary]:
	return _rows("skills", region)


static func outfits(region: String = "global") -> Array[Dictionary]:
	return _rows("outfits", region)


static func metadata(region: String = "global") -> Dictionary:
	return _catalog(region).get("metadata", {})


static func _find(category: String, id: String, region: String) -> Dictionary:
	var key: String = region + "/" + category
	if not _indexes.has(key):
		var index: Dictionary = {}
		for row in _rows(category, region):
			index[str(row.id)] = row
		_indexes[key] = index
	return _indexes[key].get(id, {})


static func skill_by_id(id: String, region: String = "global") -> Dictionary:
	return _find("skills", id, region)


static func outfit_by_id(id: String, region: String = "global") -> Dictionary:
	return _find("outfits", id, region)


static func course_by_id(id: String, region: String = "global") -> Dictionary:
	return _find("courses", id, region)


static func unique_skill_id(outfit_id: String, star_count: int = 3, region: String = "global") -> String:
	var outfit: Dictionary = outfit_by_id(outfit_id, region)
	return str(outfit.get("unique_skill_id" if star_count > 2 else "low_star_unique_skill_id", ""))


static func skill_allowed_for_outfit(skill_id: String, outfit_id: String, star_count: int = 3, region: String = "global") -> bool:
	var skill: Dictionary = skill_by_id(skill_id, region)
	if skill.is_empty():
		return false
	if bool(skill.unique):
		return skill_id == unique_skill_id(outfit_id, star_count, region)
	if bool(skill.evolution):
		if skill.has("evolution_outfit_id"):
			return str(skill.evolution_outfit_id).is_empty() or str(skill.evolution_outfit_id) == outfit_id
		return skill_id == "92111091" or skill_id.begins_with("4") or (not outfit_id.is_empty() and skill_id.begins_with(outfit_id))
	return true


static func setup_issues(roster: Array, region: String = "global", mode: String = "field", options: Dictionary = {}) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	for index in range(roster.size() if mode == "field" else mini(2,roster.size())):
		var runner: Dictionary = roster[index]
		var outfit_id: String = str(runner.get("outfit_id",""))
		var outfit: Dictionary = outfit_by_id(outfit_id,region)
		if not outfit_id.is_empty() and (outfit.is_empty() or not bool(outfit.get("available",false))):
			issues.append({"runner_index":index,"runner_name":str(runner.name),"skill_id":"","skill_name":str(outfit.get("name","Outfit " + outfit_id)),"kind":"outfit","reason":"This outfit is missing from the current data." if outfit.is_empty() else "This outfit is not available in the selected game profile."})
		var groups: Dictionary = {}
		for id in runner.get("skills",[]):
			var info: Dictionary = skill_by_id(str(id),region)
			if not info.is_empty():
				var group: String = str(info.get("group_id",id))
				groups[group] = int(groups.get(group,0))+1
		for id in runner.get("skills",[]):
			var info: Dictionary = skill_by_id(str(id),region)
			var reasons: PackedStringArray = []
			var kind: String = "skill"
			if info.is_empty():
				kind = "unknown"
				reasons.append("Missing from the current skill data. The saved ID has been kept; check for a data update or correct it.")
			else:
				if not bool(info.get("available",true)): reasons.append("Not available in the selected game profile's data.")
				if not bool(info.get("supported",true)): reasons.append("Its effect is not implemented in this simulator yet.")
				elif mode == "field" and not bool(info.get("field_supported",false)): reasons.append("Not supported in shared races yet. It can be used in Compare builds for runners 01 and 02.")
				elif mode == "comparison" and not bool(info.get("comparison_supported",info.get("supported",true))): reasons.append("This skill currently works in shared races only. Use Start race instead of Compare builds.")
				if not skill_allowed_for_outfit(str(id),outfit_id,int(runner.get("star_count",3)),region): reasons.append("Requires its matching outfit and star count. An inherited version uses a different skill ID.")
				if int(groups.get(str(info.get("group_id",id)),0)) > 1: reasons.append("Another version from the same skill family is selected. Keep only one version.")
			if not reasons.is_empty():
				issues.append({"runner_index":index,"runner_name":str(runner.name),"skill_id":str(id),"skill_name":str(info.get("name","Unknown skill " + str(id))),"kind":kind,"reason":" ".join(reasons),"details":str(info.get("field_support_note", "")) if mode == "field" else str(info.get("support_note",""))})
			for required in skill_required_inputs(str(id),region):
				if required == "popularity" and mode == "field":
					issues.append({"runner_index":index,"runner_name":str(runner.name),"skill_id":str(id),"skill_name":str(info.get("name",id)),"kind":"input","severity":"info","reason":"Popularity defaults to 1. Set the pre-race popularity rank for every runner in Skill details, including opponents without this skill; favorite-dependent conditions can read the whole field."})
				if int(runner.get(required,1 if required == "popularity" else 0)) == 0:
					var field_name: String = {"training_wins":"training wins","fan_count":"fan count","team_id":"team","team_rank_s":"Career team rank S or higher","legendary_inn":"Legendary inn reached","performance_levels":"total performance level"}.get(required,str(required))
					var reason: String = "Team 0 means free-for-all; Unity uses only this runner's own base stat. Enter a matching positive team number for allies if needed." if required == "team_id" else "%s is 0 / not entered. This skill will use that value; enter your %s in Skill details if needed." % [field_name.capitalize(),field_name]
					issues.append({"runner_index":index,"runner_name":str(runner.name),"skill_id":str(id),"skill_name":str(info.get("name",id)),"kind":"input","severity":"info","reason":reason})
			if mode == "field" and "dueling" in info.get("field_required_features",[]) and not bool(options.get("field_dueling",options.get("dueling",true))):
				issues.append({"runner_index":index,"runner_name":str(runner.name),"skill_id":str(id),"skill_name":str(info.get("name",id)),"kind":"feature","severity":"info","reason":"This skill needs dueling, which is switched off for shared races. Enable Shared race: dueling in simulation settings if you want it to activate."})
			if mode == "field" and "jp_full_throttle_upper" in info.get("field_required_features",[]) and not bool(options.get("jp_full_throttle_upper",false)):
				issues.append({"runner_index":index,"runner_name":str(runner.name),"skill_id":str(id),"skill_name":str(info.get("name",id)),"kind":"feature","severity":"info","reason":"This skill has a Full-Throttle effect or trigger. Enable the JP Full-Throttle upper estimate in Simulation settings to model that stage."})
	return issues


static func skill_required_inputs(id: String, region: String = "global") -> Array:
	var supplied: Variant = skill_by_id(id,region).get("field_required_inputs",[])
	if supplied is Array and not supplied.is_empty(): return supplied
	if id in ["210061","210062"]: return ["training_wins"]
	if id in ["210071","210072"]: return ["fan_count"]
	if id in ["210011","210012","210021","210022","210031","210032","210041","210042","210051","210052"]: return ["team_id"]
	if "popularity" in str(skill_by_id(id,region).get("trigger","")): return ["popularity"]
	return []


static func default_roster(_region: String = "global") -> Array[Dictionary]:
	# These are editable example values, not canonical trained character builds.
	return [
		_sample_build(0, "Build A · sample", "#57d9d0", "#aa775b"),
		_sample_build(1, "Build B · sample", "#ff897f", "#514357"),
	]


static func default_field_roster(count: int = 9, region: String = "global") -> Array[Dictionary]:
	var field: Array[Dictionary] = default_roster(region)
	var colors: Array[String] = ["#7fa7ff","#edc46b","#be8ce8","#82ce7b","#ed8bbb","#73b8cf","#d6a46e","#90a7ed","#c6bc72","#9bd1b5","#df958b","#a5a0d5","#b8d583","#e0a8cc","#88c9c0","#d2b09a"]
	for index in range(2,clampi(count,2,18)):
		var example: Dictionary = _sample_build(index,"Sample opponent %02d" % (index + 1),colors[index - 2],"#66514b" if index % 2 == 0 else "#9a7958")
		example.strategy = index % 4
		example.speed = 1100 + (index % 4) * 50
		example.stamina = 950 + (index % 3) * 75
		example.power = 1000 + (index % 3) * 50
		field.append(example)
	return field


static func _sample_build(id: int, title: String, color: String, hair: String) -> Dictionary:
	var skills: Array[String] = []
	return {
		"id": id, "name": title, "color": color, "hair": hair, "model": "",
		"outfit_id": "", "star_count": 3, "unique_level": 1,
		"strategy": 1, "speed": 1200, "stamina": 1000,
		"power": 1000, "guts": 800, "wisdom": 1000,
		"surface_aptitude": "A", "distance_aptitude": "A", "strategy_aptitude": "A",
		"mood": 2, "skills": skills,
		"training_wins":0,"fan_count":0,"team_id":0,"popularity":1,"arc_potential":0,"legendary_inn":0,"team_rank_s":0,"performance_levels":0,
		"game_rating":0,"game_rating_region":"","game_rating_signature":"",
	}
