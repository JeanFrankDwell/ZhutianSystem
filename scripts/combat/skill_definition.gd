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
	return str(get_school_config(school_id).get("name", CharacterInstance.SCHOOL_NAMES.get(school_id, "散修")))

static func get_school_skill_ids(school_id: String) -> Array:
	var sc := get_school_config(school_id)
	var raw = sc.get("skills", [])
	if typeof(raw) == TYPE_ARRAY and not raw.is_empty():
		return raw.duplicate()
	return (CharacterInstance.SCHOOL_SKILLS.get(school_id, CharacterInstance.SCHOOL_SKILLS["sword"]) as Array).duplicate()

## 流派完整技能池（16 式：凡/黄/玄/地/天五阶）；兼容旧“skills”字段。
static func get_school_skill_pool(school_id: String) -> Array:
	var sc := get_school_config(school_id)
	var out: Array = []
	for raw_list in [sc.get("skill_pool", []), sc.get("skills", [])]:
		if typeof(raw_list) != TYPE_ARRAY:
			continue
		for raw_id in raw_list:
			var sid: String = str(raw_id)
			if sid != "" and not out.has(sid) and not get_skill(sid).is_empty():
				out.append(sid)
	if out.is_empty():
		out = get_school_skill_ids(school_id)
	return out

static func get_skill_grade(skill_id: String) -> String:
	var sk: Dictionary = get_skill(skill_id)
	return str(sk.get("grade", "凡阶"))

static func get_grade_color(grade: String) -> String:
	var colors = get_config().get("skill_grades", {})
	if typeof(colors) == TYPE_DICTIONARY:
		return str(colors.get(grade, colors.get("凡阶", "#c7ced8")))
	return str({"凡阶":"#c7ced8","黄阶":"#8fd8ff","玄阶":"#7be38f","地阶":"#ffd76a","天阶":"#ff9b5c","仙阶":"#ff6ad5","魔阶":"#d06cff"}.get(grade, "#c7ced8"))

static func get_grade_rank(grade: String) -> int:
	return int({"凡阶":0, "黄阶":1, "玄阶":2, "地阶":3, "天阶":4, "仙阶":5, "魔阶":6}.get(grade, 0))

static func get_skill_color(skill_id: String) -> Color:
	return Color(get_grade_color(get_skill_grade(skill_id)))

static func get_skill_bbcode(skill_id: String, include_grade: bool = true) -> String:
	var sk: Dictionary = get_skill(skill_id)
	if sk.is_empty():
		return "未知招式"
	var grade: String = get_skill_grade(skill_id)
	var color: String = get_grade_color(grade)
	if include_grade:
		return "[color=%s]【%s】%s[/color]" % [color, grade, str(sk.get("name", skill_id))]
	return "[color=%s]%s[/color]" % [color, str(sk.get("name", skill_id))]

static func format_skill_list_bbcode(skill_ids: Array, include_grade: bool = true, separator: String = "  ") -> String:
	var parts: Array[String] = []
	for raw_id in skill_ids:
		var sid: String = str(raw_id)
		if sid == "" or get_skill(sid).is_empty():
			continue
		parts.append(get_skill_bbcode(sid, include_grade))
	return separator.join(parts)

## 境界决定可掌握技能数量：低境少而精，高境逐步掌握完整技能池。
static func desired_skill_count_for_realm(realm_index: int) -> int:
	const COUNTS := [4, 5, 6, 8, 10, 12, 14, 16]
	return int(COUNTS[clampi(realm_index, 0, COUNTS.size() - 1)])

static func _ordered_pool_by_grade(pool: Array, seed_value: int) -> Array:
	var seed_i: int = absi(seed_value) & 0x7FFFFFFF
	if seed_i == 0:
		seed_i = 1
	var ordered: Array = []
	for rank in range(0, 7):
		var group: Array = []
		for raw_id in pool:
			var sid: String = str(raw_id)
			if sid == "" or get_skill(sid).is_empty():
				continue
			if get_grade_rank(get_skill_grade(sid)) != rank:
				continue
			var key: int = int(hash("%s|%d|skill_order" % [sid, seed_i])) & 0x7FFFFFFF
			group.append({"id": sid, "key": key})
		group.sort_custom(func(a, b):
			var ka: int = int(a.get("key", 0))
			var kb: int = int(b.get("key", 0))
			if ka == kb:
				return str(a.get("id", "")) < str(b.get("id", ""))
			return ka < kb
		)
		for entry in group:
			ordered.append(str(entry.get("id", "")))
	for raw_other in pool:
		var sid2: String = str(raw_other)
		if sid2 != "" and not ordered.has(sid2) and not get_skill(sid2).is_empty():
			ordered.append(sid2)
	return ordered

static func _fill_skills_from_pool(pool: Array, seed_value: int, target: int, existing: Array = []) -> Array:
	var result: Array = []
	for raw_id in existing:
		var sid: String = str(raw_id)
		if sid != "" and not result.has(sid) and not get_skill(sid).is_empty() and result.size() < target:
			result.append(sid)
	if result.size() >= target:
		return result
	for raw_pick in _ordered_pool_by_grade(pool, seed_value):
		var sid2: String = str(raw_pick)
		if sid2 != "" and not result.has(sid2) and not get_skill(sid2).is_empty():
			result.append(sid2)
		if result.size() >= target:
			break
	return result

## 按境界构建人物技能组：保留旧技能并在高境时补入更高品阶招式，同境界仍按人物种子个性化。
static func build_character_skills(school_id: String, realm_index: int, seed_value: int, existing: Array = []) -> Array:
	var target: int = desired_skill_count_for_realm(realm_index)
	var pool: Array = get_school_skill_pool(school_id)
	return _fill_skills_from_pool(pool, seed_value, target, existing)

## 指定数量选招（用于测试、竞争宿主预设或特殊事件）；默认仍选 6 式。
static func pick_character_skills(school_id: String, seed_value: int, count: int = 6) -> Array:
	var target: int = maxi(1, count)
	var pool: Array = get_school_skill_pool(school_id)
	var core: Array = []
	for raw_id in get_school_skill_ids(school_id):
		if core.size() < target:
			core.append(raw_id)
	return _fill_skills_from_pool(pool, seed_value, target, core)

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
	if typeof(statuses) == TYPE_DICTIONARY and typeof(statuses.get(status_id, null)) == TYPE_DICTIONARY:
		return statuses[status_id]
	return {}

static func get_simulation_version() -> String:
	return str(get_config().get("simulation_version", "0.6.0"))

static func get_timestep() -> float:
	return clampf(float(get_config().get("timestep", 0.05)), 0.01, 0.5)
