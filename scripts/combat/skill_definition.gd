class_name SkillDefinition
extends RefCounted
## 技能定义与配置读取（data/combat.json）。
## 16 个技能全部由数据驱动，共用投射物/范围/位移/近战/状态等通用机制，无重复实现。

const CONFIG_PATH := "res://data/combat.json"
static var _cfg_cache: Dictionary = {}
static var _skills_cache: Dictionary = {}

static func reload_config() -> void:
	_cfg_cache = {}
	_skills_cache = {}

static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		_cfg_cache = _read_json(CONFIG_PATH)
	return _cfg_cache

static func _ensure_skills() -> void:
	if _skills_cache.is_empty():
		var cfg := get_config()
		var raw = cfg.get("skills", [])
		if typeof(raw) == TYPE_ARRAY:
			for entry in raw:
				if typeof(entry) == TYPE_DICTIONARY and str(entry.get("skill_id", "")) != "":
					_skills_cache[str(entry["skill_id"])] = entry

static func get_skill(skill_id: String) -> Dictionary:
	_ensure_skills()
	return _skills_cache.get(skill_id, {})

static func get_all_skills() -> Array:
	_ensure_skills()
	var out: Array = []
	for sid in _skills_cache:
		out.append(_skills_cache[sid])
	return out

static func get_school_config(school_id: String) -> Dictionary:
	var schools = get_config().get("schools", {})
	if typeof(schools) == TYPE_DICTIONARY and schools.has(school_id) and typeof(schools.get(school_id, null)) == TYPE_DICTIONARY:
		return schools[school_id]
	return {}

static func get_school_name(school_id: String) -> String:
	return str(get_school_config(school_id).get("name", CharacterInstance.SCHOOL_NAMES.get(school_id, school_id)))

static func get_school_skill_ids(school_id: String) -> Array:
	var sc := get_school_config(school_id)
	var raw = sc.get("skills", [])
	if typeof(raw) == TYPE_ARRAY and not raw.is_empty():
		return raw.duplicate()
	return (CharacterInstance.SCHOOL_SKILLS.get(school_id, CharacterInstance.SCHOOL_SKILLS["sword"]) as Array).duplicate()

static func get_damage_config() -> Dictionary:
	var d = get_config().get("damage", {})
	return d if typeof(d) == TYPE_DICTIONARY else {}

static func get_base_stats() -> Dictionary:
	var b = get_config().get("base_stats", {})
	return b if typeof(b) == TYPE_DICTIONARY else {}

static func get_ai_config() -> Dictionary:
	var a = get_config().get("ai", {})
	return a if typeof(a) == TYPE_DICTIONARY else {}

static func get_status_config(status_id: String) -> Dictionary:
	var statuses = get_config().get("statuses", {})
	if typeof(statuses) == TYPE_DICTIONARY and typeof(statuses.get(status_id, {})) == TYPE_DICTIONARY:
		return statuses[status_id]
	return {}

static func get_simulation_version() -> String:
	return str(get_config().get("simulation_version", "0.6.0"))

static func get_timestep() -> float:
	return clampf(float(get_config().get("timestep", 0.05)), 0.01, 0.5)
