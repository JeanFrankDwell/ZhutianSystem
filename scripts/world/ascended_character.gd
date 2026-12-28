class_name AscendedCharacter
extends RefCounted
## 飞升者：从真实宿主人生、属性、系统、记忆、关系、物品与污染历史中派生。
## 飞升后人物仍保留在原世界用于关系/历史查询（host.ascended=true 冻结行动），
## 神域中的战斗与编队使用本快照，不重新生成人物。

var ascended_id: String = ""
var origin_world_id: String = ""
var origin_world_name: String = ""
var origin_world_stars: int = 1
var origin_character_id: String = ""
var name: String = ""
var gender: String = "male"
var age: int = 18
var original_traits: Dictionary = {}
var personality: String = ""
var life_stage: String = ""
var social_status: String = ""
var faction_id: String = ""
var faction_name: String = ""
var original_alignment: String = ""

var ascension_rank: String = "A"
var ascension_title: String = "A级飞升者"
var rank_coefficient: float = 1.0
var stat_multiplier: float = 1.5
var normalized_realm: int = 2
var original_realm: int = 0
var original_realm_name: String = ""

var combat_school: String = "sword"
var combat_skills: Array = []
var original_system_id: String = ""
var system_type_id: String = ""
var inherited_affixes: Array = []
var life_guard_charges: int = 0
var life_guard_config: Dictionary = {}
var combat_stats: Dictionary = {}

var portrait: String = ""
var portrait_spec: Dictionary = {}
var memories: Array = []
var important_memories: Array = []
var relationship_snapshot: Dictionary = {}
var relationship_records: Array = []
var personal_goals: Array = []
var inventory_snapshot: Dictionary = {}
var original_equipment: Dictionary = {}
var corruption_history: Array = []
var corruption_value: float = 0.0
var purification_state: String = "none"
var was_purified: bool = false
var faith_contribution: int = 0
var combat_history: Array = []
var memory_count: int = 0
var parting_words: String = ""
var gift_instance_id: String = ""
var parting_story_id: String = ""

var ascension_tick: int = 0
var ascension_world_day: int = 0
var attitude: int = 0
var attitude_label: String = "平静"
var current_role: String = "新晋飞升者"
var deployment_state: String = "idle"
var injury_state: String = "healthy"
var injury_until_tick: int = 0
var location_id: String = "main_temple"
var map_position: Dictionary = {"x": 0.0, "y": 0.0}
var target_position: Dictionary = {"x": 0.0, "y": 0.0}
var activity: String = "idle"
var activity_timer: float = 0.0
var facing: int = 1

static func create_from_host(host: CharacterInstance, world: WorldInstance, rank: String, cfg: Dictionary, tick: int, manager = null) -> AscendedCharacter:
	var a := AscendedCharacter.new()
	a.ascended_id = "asc_%s_%s" % [world.world_id if world != null else "w", host.character_id]
	a.origin_world_id = world.world_id if world != null else host.world_id
	a.origin_world_name = world.name if world != null else ""
	a.origin_world_stars = world.stars if world != null else 1
	a.origin_character_id = host.character_id
	a.name = host.name
	a.gender = host.resolved_gender()
	a.age = host.age
	a.personality = host.personality
	a.original_traits = host.personality_traits.duplicate(true)
	a.life_stage = host.life_stage
	a.social_status = host.social_status
	a.faction_id = host.faction_id
	a.faction_name = str(host.faction_name) if host.get("faction_name") != null else ""
	a.original_alignment = host.original_alignment
	a.original_realm = host.realm
	a.original_realm_name = StarConfig.get_realm_name(host.realm)
	if world != null and manager != null and manager.get("world_manager") != null:
		var origin_def: WorldDefinition = manager.world_manager.get_world_definition(world)
		if origin_def != null:
			a.original_realm_name = origin_def.get_realm_name(host.realm)
	a.ascension_rank = rank if rank in ["A", "S", "SS", "SSR", "UR"] else "A"
	var ranks: Dictionary = cfg.get("ranks", {}) if typeof(cfg.get("ranks", {})) == TYPE_DICTIONARY else {}
	var rank_cfg: Dictionary = ranks.get(a.ascension_rank, {}) if typeof(ranks.get(a.ascension_rank, {})) == TYPE_DICTIONARY else {}
	a.rank_coefficient = float(rank_cfg.get("coefficient", 1.0))
	a.stat_multiplier = maxf(1.0, float(cfg.get("ascended_stat_multiplier", 1.5)))
	a.ascension_title = str(rank_cfg.get("title", a.ascension_rank + "级飞升者"))
	a.normalized_realm = int(rank_cfg.get("normalized_realm", 2))
	a.combat_school = host.combat_school if host.combat_school != "" else "sword"
	a.combat_skills = host.combat_skills.duplicate()
	a.original_system_id = host.system_id
	a.original_equipment = host.equipment.duplicate(true)
	a.portrait = ""
	a.portrait_spec = PortraitComposer.resolve_character(host, world) if world != null else {}
	if manager != null and manager.has_method("find_system_by_id"):
		var sys: SystemInstance = manager.find_system_by_id(host.system_id)
		if sys != null:
			a.system_type_id = sys.system_type_id
			var inh: Dictionary = cfg.get("inheritance", {}) if typeof(cfg.get("inheritance", {})) == TYPE_DICTIONARY else {}
			var allowed: Array = inh.get("carry_system_affixes", []) if typeof(inh.get("carry_system_affixes", [])) == TYPE_ARRAY else []
			for raw in sys.affixes:
				var aid: String = str(raw)
				var adef: Dictionary = CompetitionManager.get_system_affix_def(aid)
				if adef.is_empty() and manager.has_method("get_system_affix_definition"):
					var sm = manager.get("system_manager")
					if sm != null and sm.has_method("get_affix_definition"):
						adef = sm.get_affix_definition(aid)
				var eff: Dictionary = adef.get("effect", {}) if typeof(adef.get("effect", {})) == TYPE_DICTIONARY else {}
				var et: String = str(eff.get("type", ""))
				if et == "combat_life_guard":
					if bool(inh.get("carry_life_guard", true)):
						a.life_guard_charges = maxi(0, int(host.get_combat_affix_charge("life_guard")))
						a.life_guard_config = eff.duplicate(true)
						a.inherited_affixes.append(aid)
				elif allowed.has(et) or allowed.has(aid):
					a.inherited_affixes.append(aid)
	a.memories = host.memories.duplicate(true)
	a.important_memories = host.important_memories.duplicate(true)
	a.memory_count = host.memories.size()
	a.relationship_snapshot = host.relationships.duplicate(true)
	for tid in host.relations:
		var rec = host.relations[tid]
		if typeof(rec) == TYPE_DICTIONARY:
			a.relationship_records.append({"id": str(tid), "affection": int(rec.get("affection", 0)), "trust": int(rec.get("trust", 0)), "hostility": int(rec.get("hostility", 0))})
	a.personal_goals = host.personal_goals.duplicate()
	a.inventory_snapshot = host.inventory.duplicate(true)
	a.corruption_history = host.corruption_history.duplicate(true)
	a.corruption_value = host.corruption_value
	a.purification_state = host.purification_state
	for entry in host.corruption_history:
		if typeof(entry) == TYPE_DICTIONARY and (str(entry.get("event", "")) == "purified" or str(entry.get("type", "")) == "purified" or str(entry.get("action", "")) == "purified"):
			a.was_purified = true
	if host.purification_state == "purified":
		a.was_purified = true
	a.faith_contribution = world.faith_contribution if world != null else 0
	a.combat_history = _extract_combat_history(host, world)
	a.ascension_tick = tick
	a.ascension_world_day = world.world_time if world != null else 0
	a.parting_words = _pick_parting_words(host)
	a.attitude = _compute_attitude(host, world)
	a.attitude_label = attitude_text(a.attitude)
	a.refresh_combat_stats()
	a.portrait = "%s|%s|%s" % [a.origin_world_id, a.origin_character_id, a.name]
	return a

static func _extract_combat_history(host: CharacterInstance, world: WorldInstance) -> Array:
	var out: Array = []
	if world != null:
		for rec in world.battle_history:
			if typeof(rec) == TYPE_DICTIONARY:
				var ids: Array = []
				for key in ["team0", "team1"]:
					if typeof(rec.get(key, [])) == TYPE_ARRAY:
						ids.append_array(rec.get(key, []))
				if ids.has(host.character_id):
					out.append({"battle_id": str(rec.get("battle_id", "")), "world_day": int(rec.get("world_day", 0)), "outcome": str(rec.get("final_result", rec.get("outcome", "")))})
	for ev in host.personal_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("type", "")) in ["battle_won", "battle_lost", "battle_escaped", "host_battle"]:
			out.append({"type": str(ev.get("type", "")), "day": int(ev.get("day", ev.get("world_day", 0))), "text": str(ev.get("text", ev.get("description", "")))})
	return out

static func _pick_parting_words(host: CharacterInstance) -> String:
	if typeof(host.personality_traits) == TYPE_DICTIONARY:
		var warmth: float = float(host.personality_traits.get("warmth", 50))
		var ambition: float = float(host.personality_traits.get("ambition", 50))
		if ambition >= warmth + 15:
			return "大道未尽，我愿随主神去看看更高的天。"
		if warmth >= 65:
			return "此去并非永别，只是换一种方式守护。"
	return "我已走到此界尽头，愿入神域。"

static func _compute_attitude(host: CharacterInstance, world: WorldInstance) -> int:
	var score: int = 0
	score += int(host.system_trust) / 3
	var help_count: int = 0
	for ev in host.personal_history:
		if typeof(ev) == TYPE_DICTIONARY:
			var t: String = str(ev.get("type", ""))
			if t in ["host_purified", "advice_accepted", "quest_rewarded", "system_help", "host_rescued"]:
				help_count += 1
	score += mini(help_count * 4, 24)
	if world != null:
		score += mini(int(float(world.faith_contribution) * 0.5), 12)
	if host.host_corruption_refused_advice:
		score -= 8
	if host.corruption_stage >= 3:
		score -= 5
	return clampi(score, -100, 100)

static func attitude_text(value: int) -> String:
	if value >= 55:
		return "敬仰"
	if value >= 25:
		return "信任"
	if value >= 5:
		return "感激"
	if value > -15:
		return "平静"
	if value > -40:
		return "疏离"
	return "警惕"

func refresh_combat_stats() -> void:
	var base: Dictionary = SkillDefinition.get_base_stats()
	var r: int = normalized_realm
	var hp: float = float(base.get("base_hp", 130)) + float(r) * float(base.get("hp_per_realm", 45))
	var mp: float = float(base.get("base_mp", 60)) + float(r) * float(base.get("mp_per_realm", 18))
	var atk: float = float(base.get("base_attack", 14)) + float(r) * float(base.get("attack_per_realm", 5))
	var def: float = float(base.get("base_defense", 6)) + float(r) * float(base.get("defense_per_realm", 3))
	var spd: float = float(base.get("base_move_speed", 130)) + float(r) * float(base.get("move_speed_per_realm", 6))
	var school_cfg: Dictionary = SkillDefinition.get_school_config(combat_school)
	spd *= float(school_cfg.get("move_speed_multiplier", 1.0))
	var coef: float = rank_coefficient
	var base_mult: float = maxf(1.0, stat_multiplier)
	var injury_mult: float = 0.7 if injury_state == "injured" else (0.85 if injury_state == "recovering" else 1.0)
	combat_stats = {
		"max_hp": int(round(hp * coef * base_mult * injury_mult)),
		"max_mp": int(round(mp * coef * base_mult)),
		"attack": atk * coef * base_mult * injury_mult,
		"defense": def * coef * base_mult * injury_mult,
		"move_speed": spd,
		"attack_range": float(base.get("base_attack_range", 78.0)),
		"critical_rate": float(base.get("base_crit_rate", 0.08)),
		"critical_multiplier": float(base.get("base_crit_multiplier", 1.6)),
		"dodge": float(base.get("base_dodge", 0.06)),
		"accuracy": float(base.get("base_accuracy", 0.94)),
		"realm": r,
		"rank_coefficient": coef,
		"injury_multiplier": injury_mult,
	}

func get_power_score() -> float:
	if combat_stats.is_empty():
		refresh_combat_stats()
	return float(combat_stats.get("max_hp", 100)) * 0.35 + float(combat_stats.get("attack", 10)) * 4.0 + float(combat_stats.get("defense", 5)) * 3.0 + rank_coefficient * 20.0

func is_injured() -> bool:
	return injury_state == "injured" or injury_state == "recovering"

func get_injury_penalty() -> float:
	if injury_state == "injured":
		return 0.7
	if injury_state == "recovering":
		return 0.85
	return 1.0

func to_dict() -> Dictionary:
	return {
		"ascended_id": ascended_id, "origin_world_id": origin_world_id, "origin_world_name": origin_world_name,
		"origin_world_stars": origin_world_stars, "origin_character_id": origin_character_id,
		"name": name, "gender": gender, "age": age, "original_traits": original_traits.duplicate(true),
		"personality": personality, "life_stage": life_stage, "social_status": social_status,
		"faction_id": faction_id, "faction_name": faction_name, "original_alignment": original_alignment,
		"ascension_rank": ascension_rank, "ascension_title": ascension_title, "rank_coefficient": rank_coefficient,
		"stat_multiplier": stat_multiplier, "normalized_realm": normalized_realm, "original_realm": original_realm, "original_realm_name": original_realm_name,
		"combat_school": combat_school, "combat_skills": combat_skills.duplicate(),
		"original_system_id": original_system_id, "system_type_id": system_type_id,
		"inherited_affixes": inherited_affixes.duplicate(), "life_guard_charges": life_guard_charges,
		"life_guard_config": life_guard_config.duplicate(true), "combat_stats": combat_stats.duplicate(true),
		"portrait": portrait, "portrait_spec": portrait_spec.duplicate(true),
		"memories": memories.duplicate(true), "important_memories": important_memories.duplicate(true),
		"relationship_snapshot": relationship_snapshot.duplicate(true), "relationship_records": relationship_records.duplicate(true),
		"personal_goals": personal_goals.duplicate(true), "inventory_snapshot": inventory_snapshot.duplicate(true),
		"original_equipment": original_equipment.duplicate(true), "corruption_history": corruption_history.duplicate(true),
		"corruption_value": corruption_value, "purification_state": purification_state, "was_purified": was_purified,
		"faith_contribution": faith_contribution, "combat_history": combat_history.duplicate(true),
		"memory_count": memory_count, "parting_words": parting_words,
		"gift_instance_id": gift_instance_id, "parting_story_id": parting_story_id,
		"ascension_tick": ascension_tick, "ascension_world_day": ascension_world_day,
		"attitude": attitude, "attitude_label": attitude_label, "current_role": current_role,
		"deployment_state": deployment_state, "injury_state": injury_state, "injury_until_tick": injury_until_tick,
		"location_id": location_id, "map_position": map_position.duplicate(true), "target_position": target_position.duplicate(true),
		"activity": activity, "activity_timer": activity_timer, "facing": facing,
	}

static func from_dict(data: Dictionary) -> AscendedCharacter:
	var a := AscendedCharacter.new()
	a.ascended_id = str(data.get("ascended_id", ""))
	a.origin_world_id = str(data.get("origin_world_id", ""))
	a.origin_world_name = str(data.get("origin_world_name", ""))
	a.origin_world_stars = int(data.get("origin_world_stars", 1))
	a.origin_character_id = str(data.get("origin_character_id", ""))
	a.name = str(data.get("name", ""))
	a.gender = PortraitComposer.snapshot_gender(data)
	a.age = int(data.get("age", 18))
	a.original_traits = (data.get("original_traits", {}) as Dictionary).duplicate(true) if typeof(data.get("original_traits", {})) == TYPE_DICTIONARY else {}
	a.personality = str(data.get("personality", ""))
	a.life_stage = str(data.get("life_stage", ""))
	a.social_status = str(data.get("social_status", ""))
	a.faction_id = str(data.get("faction_id", ""))
	a.faction_name = str(data.get("faction_name", ""))
	a.original_alignment = str(data.get("original_alignment", ""))
	a.ascension_rank = str(data.get("ascension_rank", "A"))
	a.ascension_title = str(data.get("ascension_title", "A级飞升者"))
	a.rank_coefficient = float(data.get("rank_coefficient", 1.0))
	a.stat_multiplier = maxf(1.0, float(data.get("stat_multiplier", 1.5)))
	a.normalized_realm = int(data.get("normalized_realm", 2))
	a.original_realm = int(data.get("original_realm", 0))
	a.original_realm_name = str(data.get("original_realm_name", ""))
	a.combat_school = str(data.get("combat_school", "sword"))
	a.combat_skills = (data.get("combat_skills", []) as Array).duplicate() if typeof(data.get("combat_skills", [])) == TYPE_ARRAY else []
	a.original_system_id = str(data.get("original_system_id", ""))
	a.system_type_id = str(data.get("system_type_id", ""))
	a.inherited_affixes = (data.get("inherited_affixes", []) as Array).duplicate() if typeof(data.get("inherited_affixes", [])) == TYPE_ARRAY else []
	a.life_guard_charges = int(data.get("life_guard_charges", 0))
	a.life_guard_config = (data.get("life_guard_config", {}) as Dictionary).duplicate(true) if typeof(data.get("life_guard_config", {})) == TYPE_DICTIONARY else {}
	a.combat_stats = (data.get("combat_stats", {}) as Dictionary).duplicate(true) if typeof(data.get("combat_stats", {})) == TYPE_DICTIONARY else {}
	a.portrait = str(data.get("portrait", ""))
	a.portrait_spec = (data.get("portrait_spec", {}) as Dictionary).duplicate(true) if typeof(data.get("portrait_spec", {})) == TYPE_DICTIONARY else {}
	if not PortraitComposer.matches_gender(a.portrait_spec, a.gender):
		a.portrait_spec = PortraitComposer.resolve_from_snapshot(a.to_snapshot_dict())
	a.memories = (data.get("memories", []) as Array).duplicate(true) if typeof(data.get("memories", [])) == TYPE_ARRAY else []
	a.important_memories = (data.get("important_memories", []) as Array).duplicate(true) if typeof(data.get("important_memories", [])) == TYPE_ARRAY else []
	a.relationship_snapshot = (data.get("relationship_snapshot", {}) as Dictionary).duplicate(true) if typeof(data.get("relationship_snapshot", {})) == TYPE_DICTIONARY else {}
	a.relationship_records = (data.get("relationship_records", []) as Array).duplicate(true) if typeof(data.get("relationship_records", [])) == TYPE_ARRAY else []
	a.personal_goals = (data.get("personal_goals", []) as Array).duplicate(true) if typeof(data.get("personal_goals", [])) == TYPE_ARRAY else []
	a.inventory_snapshot = (data.get("inventory_snapshot", {}) as Dictionary).duplicate(true) if typeof(data.get("inventory_snapshot", {})) == TYPE_DICTIONARY else {}
	a.original_equipment = (data.get("original_equipment", {}) as Dictionary).duplicate(true) if typeof(data.get("original_equipment", {})) == TYPE_DICTIONARY else {}
	a.corruption_history = (data.get("corruption_history", []) as Array).duplicate(true) if typeof(data.get("corruption_history", [])) == TYPE_ARRAY else []
	a.corruption_value = float(data.get("corruption_value", 0.0))
	a.purification_state = str(data.get("purification_state", "none"))
	a.was_purified = bool(data.get("was_purified", false))
	a.faith_contribution = int(data.get("faith_contribution", 0))
	a.combat_history = (data.get("combat_history", []) as Array).duplicate(true) if typeof(data.get("combat_history", [])) == TYPE_ARRAY else []
	a.memory_count = int(data.get("memory_count", a.memories.size()))
	a.parting_words = str(data.get("parting_words", ""))
	a.gift_instance_id = str(data.get("gift_instance_id", ""))
	a.parting_story_id = str(data.get("parting_story_id", ""))
	a.ascension_tick = int(data.get("ascension_tick", 0))
	a.ascension_world_day = int(data.get("ascension_world_day", 0))
	a.attitude = int(data.get("attitude", 0))
	a.attitude_label = str(data.get("attitude_label", "平静"))
	a.current_role = str(data.get("current_role", "新晋飞升者"))
	a.deployment_state = str(data.get("deployment_state", "idle"))
	a.injury_state = str(data.get("injury_state", "healthy"))
	a.injury_until_tick = int(data.get("injury_until_tick", 0))
	a.location_id = str(data.get("location_id", "main_temple"))
	a.map_position = (data.get("map_position", {"x": 0.0, "y": 0.0}) as Dictionary).duplicate(true) if typeof(data.get("map_position", {})) == TYPE_DICTIONARY else {"x": 0.0, "y": 0.0}
	a.target_position = (data.get("target_position", a.map_position) as Dictionary).duplicate(true) if typeof(data.get("target_position", {})) == TYPE_DICTIONARY else {"x": 0.0, "y": 0.0}
	a.activity = str(data.get("activity", "idle"))
	a.activity_timer = float(data.get("activity_timer", 0.0))
	a.facing = int(data.get("facing", 1))
	if a.combat_stats.is_empty():
		a.refresh_combat_stats()
	return a

func to_snapshot_dict() -> Dictionary:
	return {
		"character_id": ascended_id, "name": name, "gender": gender, "school": combat_school, "team_id": 0,
		"portrait_spec": portrait_spec.duplicate(true), "origin_world_id": origin_world_id,
		"origin_character_id": origin_character_id, "ascension_rank": ascension_rank, "is_ascended": true,
		"system_type_id": system_type_id, "alive": true,
	}
