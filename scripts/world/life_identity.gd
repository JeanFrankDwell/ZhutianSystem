class_name LifeIdentity
extends RefCounted
## 人物人生身份：初始身份与多年后的职业/人生道路变化。只由年龄、境界、势力、性格与真实经历推导。

const CONFIG_PATH := "res://data/life.json"
const TRAIT_FIELDS := ["bravery", "warmth", "integrity", "discipline", "ambition", "system_reliance"]
static var _config_cache: Dictionary = {}

static func reload_config() -> void:
	_config_cache = {}

static func get_config() -> Dictionary:
	if _config_cache.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) if FileAccess.file_exists(CONFIG_PATH) else null
		_config_cache = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _config_cache

static func get_professions() -> Array:
	var raw = get_config().get("professions", [])
	return raw if typeof(raw) == TYPE_ARRAY else []

static func get_profession(profession_id: String) -> Dictionary:
	for raw in get_professions():
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("id", "")) == profession_id:
			return raw
	return {}

static func _seed_from(text: String) -> int:
	var value: int = int(hash(text)) & 0x7FFFFFFF
	return value if value != 0 else 1

static func _eligible(character, prof: Dictionary) -> bool:
	if character == null or prof.is_empty():
		return false
	var age: int = int(character.age)
	if age < int(prof.get("min_age", 16)) or age > int(prof.get("max_age", 999)):
		return false
	var realm: int = int(character.realm)
	if realm < int(prof.get("min_realm", 0)) or realm > int(prof.get("max_realm", 99)):
		return false
	if bool(prof.get("faction_required", false)) and str(character.faction_id) == "":
		return false
	if bool(prof.get("faction_forbidden", false)) and str(character.faction_id) != "":
		return false
	if bool(prof.get("system_required", false)) and str(character.system_id) == "":
		return false
	var traits: Dictionary = character.personality_traits if typeof(character.personality_traits) == TYPE_DICTIONARY else {}
	var min_traits = prof.get("min_trait", {})
	if typeof(min_traits) == TYPE_DICTIONARY:
		for key in min_traits:
			if int(traits.get(str(key), 0)) < int(min_traits[key]):
				return false
	var max_traits = prof.get("max_trait", {})
	if typeof(max_traits) == TYPE_DICTIONARY:
		for key in max_traits:
			if int(traits.get(str(key), 0)) > int(max_traits[key]):
				return false
	return true

static func _weight_for(character, prof: Dictionary) -> float:
	var w: float = maxf(0.0, float(prof.get("weight", 1.0)))
	var pid: String = str(prof.get("id", ""))
	if pid == "system_envoy" and str(character.system_id) != "":
		w += 12.0
	if pid == "sect_guardian" and str(character.social_status) in ["elder", "inner_disciple"]:
		w += 5.0
	if pid == "lore_keeper" and int(character.realm) >= 2:
		w += 3.0
	if pid == "wandering_cultivator" and str(character.faction_id) == "":
		w += 4.0
	return w

static func choose_profession(character, rng: RandomNumberGenerator, exclude_id: String = "") -> Dictionary:
	var candidates: Array = []
	var total: float = 0.0
	for raw in get_professions():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var prof: Dictionary = raw
		var pid: String = str(prof.get("id", ""))
		if pid == "" or pid == exclude_id or not _eligible(character, prof):
			continue
		var w: float = _weight_for(character, prof)
		if w <= 0.0:
			continue
		candidates.append({"prof": prof, "weight": w})
		total += w
	if candidates.is_empty() or total <= 0.0:
		return {}
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for entry in candidates:
		acc += float(entry.get("weight", 0.0))
		if roll <= acc:
			return entry.get("prof", {})
	return candidates[candidates.size() - 1].get("prof", {})

static func ensure_initial(character) -> void:
	if character == null:
		return
	var current: Dictionary = get_profession(str(character.profession_id))
	if current.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = _seed_from("%s|%s|profession|%d" % [str(character.character_id), str(character.world_id), int(character.age)])
		var prof: Dictionary = choose_profession(character, rng)
		if prof.is_empty():
			prof = {"id": "wanderer", "name": "江湖散客", "description": "在尘世与修行之间寻找自己的道路。"}
		character.profession_id = str(prof.get("id", "wanderer"))
		character.profession_name = str(prof.get("name", "江湖散客"))
		character.profession_description = str(prof.get("description", ""))
		if not character.identity_history.is_empty():
			character.identity_history.clear()
		character.identity_history.append({"world_day": 0, "from": "", "to": character.profession_id, "name": character.profession_name, "text": "人生身份：%s" % character.profession_name})
	if int(character.last_identity_change_day) < 0:
		character.last_identity_change_day = 0

static func maybe_transition(world, character, ctx: Dictionary = {}) -> bool:
	if world == null or character == null or not character.alive or character.ascended:
		return false
	ensure_initial(character)
	var cfg: Dictionary = get_config()
	var interval: int = maxi(30, int(cfg.get("identity_change_interval_days", 1080)))
	var now: int = int(world.world_time)
	if now - int(character.last_identity_change_day) < interval:
		return false
	character.last_identity_change_day = now
	var chance: float = clampf(float(cfg.get("identity_change_chance", 0.4)), 0.0, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_from("%s|%s|identity_change|%d|%s" % [str(character.character_id), str(world.world_id), now, str(character.profession_id)])
	if rng.randf() > chance:
		return false
	var old_id: String = str(character.profession_id)
	var old_name: String = str(character.profession_name) if str(character.profession_name) != "" else character.identity_name()
	var next_prof: Dictionary = choose_profession(character, rng, old_id)
	if next_prof.is_empty() or str(next_prof.get("id", "")) == old_id:
		return false
	character.profession_id = str(next_prof.get("id", old_id))
	character.profession_name = str(next_prof.get("name", old_name))
	character.profession_description = str(next_prof.get("description", ""))
	var text: String = "%s 在人生辗转后，从「%s」转为「%s」。" % [str(character.name), old_name, str(character.profession_name)]
	character.identity_history.append({"world_day": now, "from": old_id, "to": str(character.profession_id), "name": str(character.profession_name), "text": text})
	while character.identity_history.size() > 16:
		character.identity_history.pop_front()
	character.personal_history.append({"world_day": now, "type": "identity_changed", "from": old_id, "to": str(character.profession_id), "text": text})
	character.add_memory(now, "identity_changed", text, 30)
	var em = ctx.get("event_manager", null)
	if em != null and em.has_method("record_event"):
		em.record_event(world, "identity_changed", [character.character_id], character.location_id, {"from": old_id, "to": str(character.profession_id)}, {"character_name": str(character.name), "old_identity": old_name, "new_identity": str(character.profession_name), "_narrative": text})
	return true
