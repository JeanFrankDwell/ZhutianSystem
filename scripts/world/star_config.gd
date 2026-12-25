class_name StarConfig
extends RefCounted
## 一至五星世界配置（data/world_stars.json）；六星仅保留扩展接口，抽取概率恒为 0。

const CONFIG_PATH := "res://data/world_stars.json"
const CULTIVATION_PATH := "res://data/cultivation_systems.json"
static var _cfg: Dictionary = {}
static var _cultivation_cfg: Dictionary = {}

static func reload() -> void:
	_cfg = {}
	_cultivation_cfg = {}

static func get_all() -> Dictionary:
	if _cfg.is_empty():
		if FileAccess.file_exists(CONFIG_PATH):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
			if typeof(parsed) == TYPE_DICTIONARY:
				_cfg = parsed
		if _cfg.is_empty():
			_cfg = {"stars": {}, "ascension_mapping": {"realm_names": {}}}
	return _cfg

static func get_config(stars: int) -> Dictionary:
	var all: Dictionary = get_all().get("stars", {})
	var key: String = str(clampi(stars, 1, 6))
	var cfg = all.get(key, all.get(stars, {}))
	return cfg if typeof(cfg) == TYPE_DICTIONARY else {}

static func id_for(stars: int) -> String:
	return "star_%d" % clampi(stars, 1, 6)

static func star_name(stars: int) -> String:
	return str(get_config(stars).get("name", "%d星世界" % stars))

static func _get_default_realm_definitions() -> Array:
	var raw = get_all().get("realm_definitions", [])
	return raw if typeof(raw) == TYPE_ARRAY else []

static func get_cultivation_config() -> Dictionary:
	if _cultivation_cfg.is_empty():
		if FileAccess.file_exists(CULTIVATION_PATH):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(CULTIVATION_PATH))
			if typeof(parsed) == TYPE_DICTIONARY:
				_cultivation_cfg = parsed
		if _cultivation_cfg.is_empty():
			_cultivation_cfg = {"default_id": "spirit_qi", "systems": [], "template_weights": {}}
	return _cultivation_cfg

static func get_all_cultivation_systems() -> Array:
	var raw = get_cultivation_config().get("systems", [])
	return raw if typeof(raw) == TYPE_ARRAY else []

static func get_default_cultivation_system_id() -> String:
	return str(get_cultivation_config().get("default_id", "spirit_qi"))

static func get_cultivation_system(system_id: String = "") -> Dictionary:
	var wanted: String = system_id if system_id != "" else get_default_cultivation_system_id()
	for raw in get_all_cultivation_systems():
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("id", "")) == wanted:
			var sys: Dictionary = raw.duplicate(true)
			sys["id"] = wanted
			return sys
	if wanted == "spirit_qi" or system_id == "":
		return {
			"id": "spirit_qi", "name": "灵脉修真", "energy_name": "灵气", "resource_name": "修为",
			"description": "以灵脉吐纳为根基的经典修真体系。",
			"realm_definitions": _get_default_realm_definitions().duplicate(true),
		}
	return {}

static func get_cultivation_system_ids() -> Array:
	var ids: Array = []
	for raw in get_all_cultivation_systems():
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("id", "")) != "":
			ids.append(str(raw.get("id", "")))
	if ids.is_empty():
		ids.append("spirit_qi")
	return ids

static func pick_cultivation_system(template_id: String, world_id: String, seed_value: int, stars: int) -> String:
	var ids: Array = get_cultivation_system_ids()
	if ids.is_empty():
		return "spirit_qi"
	var weights_cfg = get_cultivation_config().get("template_weights", {})
	var template_weights: Dictionary = {}
	var defaults: Dictionary = {}
	if typeof(weights_cfg) == TYPE_DICTIONARY:
		var raw_t = weights_cfg.get(template_id, {})
		template_weights = raw_t if typeof(raw_t) == TYPE_DICTIONARY else {}
		var raw_d = weights_cfg.get("default", {})
		defaults = raw_d if typeof(raw_d) == TYPE_DICTIONARY else {}
	var rng := RandomNumberGenerator.new()
	var seed_i: int = int(hash("%s|%s|%d|%d|cultivation" % [template_id, world_id, seed_value, stars])) & 0x7FFFFFFF
	rng.seed = seed_i if seed_i != 0 else 1
	var total: float = 0.0
	for sid in ids:
		var w: float = float(template_weights.get(str(sid), defaults.get(str(sid), 1.0)))
		total += maxf(0.0, w)
	if total <= 0.0:
		return str(ids[rng.randi_range(0, ids.size() - 1)])
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for sid2 in ids:
		var w2: float = maxf(0.0, float(template_weights.get(str(sid2), defaults.get(str(sid2), 1.0))))
		acc += w2
		if roll <= acc:
			return str(sid2)
	return str(ids[ids.size() - 1])

static func get_realm_definitions(path_id: String = "") -> Array:
	if path_id != "":
		var sys: Dictionary = get_cultivation_system(path_id)
		var raw = sys.get("realm_definitions", [])
		if typeof(raw) == TYPE_ARRAY and not raw.is_empty():
			return raw
	return _get_default_realm_definitions()

static func get_realm_name(realm_index: int, path_id: String = "") -> String:
	var defs: Array = get_realm_definitions(path_id)
	if realm_index >= 0 and realm_index < defs.size() and typeof(defs[realm_index]) == TYPE_DICTIONARY:
		return str(defs[realm_index].get("name", "未知境界"))
	return "未知境界"

static func get_realm_required_progress(realm_index: int, path_id: String = "") -> int:
	var defs: Array = get_realm_definitions(path_id)
	if realm_index >= 0 and realm_index < defs.size() and typeof(defs[realm_index]) == TYPE_DICTIONARY:
		return maxi(1, int(defs[realm_index].get("required_progress", 100)))
	return 100

static func get_supported_stars() -> Array:
	var out: Array = []
	for i in range(1, 6):
		var cfg := get_config(i)
		if bool(cfg.get("enabled", true)):
			out.append(i)
	return out

## 抽取概率：六星入口保留，但正式抽取概率始终为 0。
static func get_draw_chance(stars: int) -> float:
	if stars < 1 or stars > 5:
		return 0.0
	var cfg := get_config(stars)
	if not bool(cfg.get("enabled", true)):
		return 0.0
	return clampf(float(cfg.get("draw_chance", 1.0)), 0.0, 1.0)

static func get_max_star() -> int:
	return 5

static func get_realm_limit(stars: int) -> int:
	return clampi(int(get_config(stars).get("realm_limit", 3)), 0, 7)

static func get_realm_limit_name(stars: int, path_id: String = "") -> String:
	var limit: int = get_realm_limit(stars)
	if path_id != "":
		return get_realm_name(limit, path_id)
	return str(get_config(stars).get("realm_limit_name", get_realm_name(limit, "spirit_qi")))

static func get_faith_multiplier(stars: int) -> float:
	return maxf(0.0, float(get_config(stars).get("faith_multiplier", 1.0)))

static func get_resource_multiplier(stars: int) -> float:
	return maxf(0.1, float(get_config(stars).get("resource_multiplier", 1.0)))

static func get_ascension_rank(stars: int) -> String:
	return str(get_config(stars).get("ascension_rank", "A"))

static func get_ascension_title(stars: int) -> String:
	var mapping: Dictionary = get_all().get("ascension_mapping", {})
	var names = mapping.get("realm_names", {})
	if typeof(names) == TYPE_DICTIONARY:
		return str(names.get(str(get_realm_limit(stars)), get_realm_limit_name(stars) + "圆满"))
	return get_realm_limit_name(stars) + "圆满"

static func get_initial_realm_distribution(stars: int) -> Array:
	var raw = get_config(stars).get("initial_realm_distribution", [1.0])
	return raw if typeof(raw) == TYPE_ARRAY else [1.0]

static func get_faction_strength_range(stars: int) -> Array:
	var raw = get_config(stars).get("faction_strength_range", [0.7, 1.0])
	return raw if typeof(raw) == TYPE_ARRAY and raw.size() >= 2 else [0.7, 1.0]

static func get_rival_host_strength_range(stars: int) -> Array:
	var raw = get_config(stars).get("rival_host_strength_range", [0.7, 1.0])
	return raw if typeof(raw) == TYPE_ARRAY and raw.size() >= 2 else [0.7, 1.0]

static func get_corruption_strength(stars: int) -> float:
	return maxf(0.1, float(get_config(stars).get("corruption_strength", 1.0)))

static func get_special_item_pool(stars: int) -> Array:
	var raw = get_config(stars).get("special_item_pool", [])
	return raw.duplicate() if typeof(raw) == TYPE_ARRAY else []

## 按星级初始境界分布抽取（不超过 realm_limit）。
static func pick_initial_realm(stars: int, rng: RandomNumberGenerator) -> int:
	var dist: Array = get_initial_realm_distribution(stars)
	var limit: int = get_realm_limit(stars)
	var total: float = 0.0
	for i in range(mini(dist.size(), limit + 1)):
		total += maxf(0.0, float(dist[i]))
	if total <= 0.0:
		return 0
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for i in range(mini(dist.size(), limit + 1)):
		var w: float = maxf(0.0, float(dist[i]))
		if w <= 0.0:
			continue
		acc += w
		if roll <= acc:
			return i
	return 0

## 记录飞升资格与潜在评级（0.7 不执行真正飞升）。
static func evaluate_ascension(character: CharacterInstance, stars: int, required_progress: int) -> bool:
	if character == null:
		return false
	var limit: int = get_realm_limit(stars)
	if int(character.realm) >= limit and int(character.cultivation_progress) >= maxi(1, required_progress):
		character.ascension_eligible = true
		character.ascension_rank = get_ascension_rank(stars)
		return true
	return false
