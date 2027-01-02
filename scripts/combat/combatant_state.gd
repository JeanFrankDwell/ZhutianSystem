class_name CombatantState
extends RefCounted
## 战斗者状态：由真实人物（境界/装备/技能/系统词条/健康）派生，不另起一套独立战斗数值。
## 固定字段与需求一致；所有数值可追溯到人物与系统配置。

var character_id: String = ""
var name: String = ""
var team_id: int = 0
var school: String = "sword"
var realm: int = 0
var max_hp: int = 100
var current_hp: int = 100
var max_mp: int = 60
var current_mp: int = 60
var attack: float = 14.0
var defense: float = 6.0
var move_speed: float = 130.0
var attack_range: float = 78.0
var critical_rate: float = 0.08
var critical_multiplier: float = 1.6
var dodge: float = 0.06
var accuracy: float = 0.94
var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var radius: float = 18.0
var facing: Vector2 = Vector2.RIGHT
var alive: bool = true
var escaped: bool = false
var allow_escape: bool = true
var active_status_effects: Array = []
var equipped_skills: Array = []
var momentum := 0
const FINISHERS := ["wanjian_chaos","jinshen_zhenyue","jiuxiao_lei_yu","wandu_shixin"]
var skill_cooldowns: Dictionary = {}
var combat_preferences: Dictionary = {}
# 运行时 AI / 施法 / 词条状态
var ai_state: String = "Idle"
var target_id: String = ""
var decision_timer: float = 0.0
var reaction_timer: float = 0.0
var pending_cast: Dictionary = {}
var attack_cooldown: float = 0.0
var dodge_cooldown: float = 0.0
var dodge_timer: float = 0.0
var dodge_direction: Vector2 = Vector2.ZERO
var move_direction: Vector2 = Vector2.ZERO
var state_timer: float = 0.0
var shield: float = 0.0
# 词条
var life_guard_active: bool = false
var life_guard_triggered: bool = false
var life_guard_config: Dictionary = {}
var reaction_multiplier: float = 1.0
var zone_warning_lead: float = 0.0
var aggression_bonus: float = 0.0
var desperate_config: Dictionary = {}
var buffs: Array = []  # [{id, remaining, attack_multiplier, defense_multiplier, move_speed_multiplier, dodge_bonus}]
var system_type_id: String = ""
var system_affixes: Array = []
var equipment_snapshot: Dictionary = {}
# ---- MVP 0.7：污染技能/战斗内魔气暴露/魔化与附体一次性标记 ----
var corrupted_skills: Array = []
var corruption_exposure: float = 0.0
var demon_berserk_triggered: bool = false
var demon_possession_used: bool = false
# ---- MVP 0.8：飞升者/魔族/结界/超品道具 ----
var is_barrier: bool = false
var is_demon: bool = false
var is_ascended: bool = false
var is_training_dummy: bool = false
var is_boss: bool = false
var barrier_index: int = 0
var barrier_total: int = 0
var origin_world_id: String = ""
var origin_character_id: String = ""
var ascension_rank: String = ""
var formation_slot: String = ""
var role: String = ""
var ai_role: String = ""
var tags: Array = []
var visual: Dictionary = {}
var portrait_spec: Dictionary = {}
var target_weights: Dictionary = {}
var prefer_barrier: bool = false
var equipment_bundle: Dictionary = {}
var equipment_trigger_state: Dictionary = {}
var revive_available: bool = false
var revive_used: bool = false
var revive_hp_ratio: float = 0.35
var damage_reduction: float = 0.0
var demon_damage_bonus: float = 0.0
var basic_attack_pierce: int = 0
var poison_duration_multiplier: float = 1.0
var poison_damage_multiplier: float = 1.0
var corruption_exposure_multiplier: float = 1.0

static func from_character(character: CharacterInstance, world: WorldInstance, team: int, options: Dictionary = {}) -> CombatantState:
	var cs := CombatantState.new()
	if character == null:
		return cs
	character.ensure_extended_defaults(0)
	var base := SkillDefinition.get_base_stats()
	var realm: int = maxi(0, int(character.realm))
	cs.character_id = character.character_id
	cs.name = character.name
	cs.portrait_spec = PortraitComposer.resolve_character(character, world)
	cs.team_id = team
	cs.school = character.combat_school if character.combat_school != "" else "sword"
	cs.realm = realm
	var school_cfg := SkillDefinition.get_school_config(cs.school)
	cs.radius = float(base.get("combatant_radius", 18.0))
	cs.max_hp = int(base.get("base_hp", 100)) + realm * int(base.get("hp_per_realm", 35))
	cs.max_mp = int(base.get("base_mp", 60)) + realm * int(base.get("mp_per_realm", 18))
	cs.attack = float(base.get("base_attack", 14)) + float(realm) * float(base.get("attack_per_realm", 5))
	cs.defense = float(base.get("base_defense", 6)) + float(realm) * float(base.get("defense_per_realm", 3))
	cs.move_speed = float(base.get("base_move_speed", 130)) + float(realm) * float(base.get("move_speed_per_realm", 6))
	cs.move_speed *= float(school_cfg.get("move_speed_multiplier", 1.0))
	cs.attack_range = float(base.get("base_attack_range", 78))
	cs.critical_rate = float(base.get("base_crit_rate", 0.08))
	cs.critical_multiplier = float(base.get("base_crit_multiplier", 1.6))
	cs.dodge = float(base.get("base_dodge", 0.06))
	cs.accuracy = float(base.get("base_accuracy", 0.94))
	# 装备（真实人物装备字典）
	cs.attack += int(character.divine_help.get("attack", 0))
	cs.defense += int(character.divine_help.get("defense", 0))
	cs.max_hp += 10 * int(character.divine_help.get("health", 0))
	cs.equipment_snapshot = character.equipment.duplicate(true)
	for slot in character.equipment:
		var item = character.equipment[slot]
		if typeof(item) == TYPE_DICTIONARY:
			cs.attack += float(item.get("attack_bonus", 0))
			cs.defense += float(item.get("defense_bonus", 0))
			cs.max_hp += int(item.get("hp_bonus", 0))
			cs.critical_rate += float(item.get("crit_bonus", 0))
	# 技能
	var skill_ids: Array = []
	if typeof(character.combat_skills) == TYPE_ARRAY and not character.combat_skills.is_empty():
		for sid in character.combat_skills:
			if not SkillDefinition.get_skill(str(sid)).is_empty():
				skill_ids.append(str(sid))
	if skill_ids.is_empty():
		skill_ids = SkillDefinition.get_school_skill_ids(cs.school)
	# 污染技能：由人物污染阶段获得（仅追加，不替换原有流派技能）
	if typeof(character.corrupted_skills) == TYPE_ARRAY:
		for csid in character.corrupted_skills:
			var cskill_id: String = str(csid)
			if not SkillDefinition.get_skill(cskill_id).is_empty() and not skill_ids.has(cskill_id):
				skill_ids.append(cskill_id)
				cs.corrupted_skills.append(cskill_id)
	cs.equipped_skills = skill_ids
	for sid2 in skill_ids:
		cs.skill_cooldowns[sid2] = 0.0
	cs.combat_preferences["corruption_stage"] = int(character.corruption_stage)
	# 系统（玩家或竞争对手）与词条
	var system: SystemInstance = null
	if options.get("system", null) is SystemInstance:
		system = options["system"]
	elif world != null:
		system = world.get_system_for_host(character)
		if system == null and options.get("system_manager", null) != null:
			var sm = options["system_manager"]
			if sm.has_method("get_system") and character.system_id != "":
				system = sm.get_system(character.system_id)
	if system != null:
		cs.system_type_id = system.system_type_id
		cs.system_affixes = system.affixes.duplicate()
		if system.system_type_id == "combat_aux_system":
			cs.attack *= 1.05
			cs.defense *= 1.05
		for raw_affix in system.affixes:
			var adef := CompetitionManager.get_system_affix_def(str(raw_affix))
			if adef.is_empty() and options.get("system_manager", null) != null:
				var sm2 = options["system_manager"]
				if sm2.has_method("get_affix_definition"):
					adef = sm2.get_affix_definition(str(raw_affix))
			if adef.is_empty():
				continue
			var eff = adef.get("effect", {})
			if typeof(eff) != TYPE_DICTIONARY:
				continue
			match str(eff.get("type", "")):
				"combat_danger_sense":
					cs.reaction_multiplier *= float(eff.get("reaction_multiplier", 0.65))
					cs.zone_warning_lead = maxf(cs.zone_warning_lead, float(eff.get("zone_warning_lead", 0.35)))
				"combat_swift":
					cs.reaction_multiplier *= float(eff.get("reaction_multiplier", 0.75))
					cs.move_speed *= float(eff.get("move_speed_multiplier", 1.1))
				"combat_battle_lust":
					cs.aggression_bonus += float(eff.get("aggression_bonus", 0.25))
					cs.attack *= float(eff.get("attack_multiplier", 1.15))
				"combat_desperate":
					cs.desperate_config = eff.duplicate(true)
				"combat_life_guard":
					cs.life_guard_config = eff.duplicate(true)
	# 健康：以真实人物健康比例缩放初始生命（不低于 35%）
	var health_ratio: float = clampf(float(character.health) / 100.0, 0.35, 1.0)
	cs.current_hp = maxi(1, int(round(float(cs.max_hp) * health_ratio)))
	cs.current_mp = cs.max_mp
	# 性格 → 战斗偏好（真实六维性格）
	var traits: Dictionary = character.personality_traits if typeof(character.personality_traits) == TYPE_DICTIONARY else {}
	var bravery: float = float(traits.get("bravery", 0)) / 100.0
	var ambition: float = float(traits.get("ambition", 0)) / 100.0
	var discipline: float = float(traits.get("discipline", 0)) / 100.0
	var warmth: float = float(traits.get("warmth", 0)) / 100.0
	var school_aggr: float = float(school_cfg.get("aggression", 0.6))
	var aggression: float = clampf(school_aggr + bravery * 0.25 + ambition * 0.18 - warmth * 0.08 + cs.aggression_bonus, 0.05, 1.5)
	var caution: float = clampf(0.4 + discipline * 0.25 - bravery * 0.18, 0.05, 1.0)
	cs.combat_preferences = {
		"school": cs.school,
		"aggression": aggression,
		"caution": caution,
		"risk_preference": clampf(bravery + ambition * 0.5, -1.0, 1.0),
		"preferred_range": float(school_cfg.get("preferred_range", 120.0)),
		"retreat_bias": float(school_cfg.get("retreat_bias", 0.0)),
		"retreat_hp_ratio": float(SkillDefinition.get_ai_config().get("retreat_hp_ratio", 0.25)) + float(school_cfg.get("retreat_bias", 0.0)),
		"protection_affix": cs.life_guard_active or (cs.life_guard_config.size() > 0),
		"opponent_id": str(options.get("opponent_id", "")),
		"historical_hatred": int(options.get("historical_hatred", 0)),
	}
	# 位置：按队伍左右分布
	var arena: Dictionary = SkillDefinition.get_config().get("arena", {}) if typeof(SkillDefinition.get_config().get("arena", {})) == TYPE_DICTIONARY else {}
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var margin: float = float(arena.get("margin", 36.0))
	if options.has("position") and options["position"] is Vector2:
		cs.position = options["position"]
	else:
		var ratio: float = float(base.get("team_a_x_ratio", 0.22)) if team == 0 else float(base.get("team_b_x_ratio", 0.78))
		var slot: int = int(options.get("slot_index", 0))
		cs.position = Vector2(w * ratio, h * 0.5 + (float(slot) - 0.5) * 90.0)
	cs.position.x = clampf(cs.position.x, margin + cs.radius, w - margin - cs.radius)
	cs.position.y = clampf(cs.position.y, margin + cs.radius, h - margin - cs.radius)
	cs.facing = Vector2.RIGHT if team == 0 else Vector2.LEFT
	cs.decision_timer = 0.0
	cs.reaction_timer = 0.0
	cs.attack_cooldown = 0.0
	cs.dodge_cooldown = 0.0
	return cs

static func from_custom(data: Dictionary, options: Dictionary = {}) -> CombatantState:
	var base := SkillDefinition.get_base_stats()
	var cs := CombatantState.new()
	cs.character_id = str(data.get("character_id", ""))
	cs.name = str(data.get("name", cs.character_id))
	cs.team_id = int(data.get("team_id", 0))
	cs.school = str(data.get("school", "sword"))
	cs.realm = int(data.get("realm", 0))
	cs.max_hp = int(data.get("max_hp", int(base.get("base_hp", 100)) + cs.realm * int(base.get("hp_per_realm", 35))))
	cs.current_hp = int(data.get("current_hp", cs.max_hp))
	if bool(data.get("full_hp", false)):
		cs.current_hp = cs.max_hp
	cs.max_mp = int(data.get("max_mp", 60))
	cs.current_mp = int(data.get("current_mp", cs.max_mp))
	cs.attack = float(data.get("attack", 14.0))
	cs.defense = float(data.get("defense", 6.0))
	cs.move_speed = float(data.get("move_speed", 130.0))
	cs.attack_range = float(data.get("attack_range", 78.0))
	cs.critical_rate = float(data.get("critical_rate", 0.08))
	cs.critical_multiplier = float(data.get("critical_multiplier", 1.6))
	cs.dodge = float(data.get("dodge", 0.06))
	cs.accuracy = float(data.get("accuracy", 0.94))
	cs.radius = float(data.get("radius", float(base.get("combatant_radius", 18.0))))
	cs.is_barrier = bool(data.get("is_barrier", false))
	cs.barrier_index = int(data.get("barrier_index", 0))
	cs.barrier_total = int(data.get("barrier_total", 0))
	cs.is_demon = bool(data.get("is_demon", false))
	cs.is_ascended = bool(data.get("is_ascended", false))
	cs.is_training_dummy = bool(data.get("is_training_dummy", false))
	cs.is_boss = bool(data.get("is_boss", false))
	cs.origin_world_id = str(data.get("origin_world_id", ""))
	cs.origin_character_id = str(data.get("origin_character_id", ""))
	cs.ascension_rank = str(data.get("ascension_rank", ""))
	cs.formation_slot = str(data.get("formation_slot", ""))
	cs.role = str(data.get("role", ""))
	cs.ai_role = str(data.get("ai_role", ""))
	cs.tags = (data.get("tags", []) as Array).duplicate() if typeof(data.get("tags", [])) == TYPE_ARRAY else []
	cs.visual = (data.get("visual", {}) as Dictionary).duplicate(true) if typeof(data.get("visual", {})) == TYPE_DICTIONARY else {}
	cs.portrait_spec = (data.get("portrait_spec", {}) as Dictionary).duplicate(true) if typeof(data.get("portrait_spec", {})) == TYPE_DICTIONARY else {}
	if data.has("gender") and not PortraitComposer.matches_gender(cs.portrait_spec, PortraitComposer.snapshot_gender(data)):
		cs.portrait_spec = PortraitComposer.resolve_from_snapshot(data)
	cs.target_weights = (data.get("target_weights", {}) as Dictionary).duplicate(true) if typeof(data.get("target_weights", {})) == TYPE_DICTIONARY else {}
	cs.prefer_barrier = bool(data.get("prefer_barrier", false))
	cs.equipment_bundle = (data.get("equipment_bundle", {}) as Dictionary).duplicate(true) if typeof(data.get("equipment_bundle", {})) == TYPE_DICTIONARY else {}
	cs.equipment_snapshot = (data.get("equipment_snapshot", {}) as Dictionary).duplicate(true) if typeof(data.get("equipment_snapshot", {})) == TYPE_DICTIONARY else {}
	cs.system_affixes = (data.get("system_affixes", []) as Array).duplicate() if typeof(data.get("system_affixes", [])) == TYPE_ARRAY else []
	cs.life_guard_config = (data.get("life_guard_config", {}) as Dictionary).duplicate(true) if typeof(data.get("life_guard_config", {})) == TYPE_DICTIONARY else {}
	cs.life_guard_active = bool(data.get("life_guard_active", false)) and not cs.life_guard_config.is_empty()
	cs.life_guard_triggered = false
	cs.revive_available = bool(cs.equipment_bundle.get("revive_once", false))
	cs.revive_used = false
	cs.revive_hp_ratio = float(cs.equipment_bundle.get("revive_hp_ratio", 0.35))
	cs.attack *= float(cs.equipment_bundle.get("attack_multiplier", 1.0))
	cs.defense *= float(cs.equipment_bundle.get("defense_multiplier", 1.0))
	cs.demon_damage_bonus = float(cs.equipment_bundle.get("demon_damage_bonus", 0.0))
	cs.basic_attack_pierce = int(cs.equipment_bundle.get("basic_attack_pierce", 0))
	cs.poison_duration_multiplier = float(cs.equipment_bundle.get("poison_duration_multiplier", 1.0))
	cs.poison_damage_multiplier = float(cs.equipment_bundle.get("poison_damage_multiplier", 1.0))
	cs.corruption_exposure_multiplier = float(cs.equipment_bundle.get("corruption_exposure_multiplier", 1.0))
	cs.damage_reduction = clampf(float(data.get("damage_reduction", 0.0)), 0.0, 0.9)
	cs.reaction_multiplier = float(data.get("reaction_multiplier", 1.0))
	cs.zone_warning_lead = float(data.get("zone_warning_lead", 0.0))
	cs.aggression_bonus = float(data.get("aggression_bonus", 0.0))
	if data.has("desperate_config") and typeof(data.get("desperate_config")) == TYPE_DICTIONARY:
		cs.desperate_config = (data["desperate_config"] as Dictionary).duplicate(true)
	var skill_ids: Array = []
	if typeof(data.get("equipped_skills", [])) == TYPE_ARRAY:
		for sid in data["equipped_skills"]:
			var s: String = str(sid)
			if not SkillDefinition.get_skill(s).is_empty() and not skill_ids.has(s):
				skill_ids.append(s)
	if skill_ids.is_empty():
		skill_ids = SkillDefinition.get_school_skill_ids(cs.school)
	cs.equipped_skills = skill_ids
	for sid2 in skill_ids:
		cs.skill_cooldowns[sid2] = 0.0
	var pref: Dictionary = (data.get("combat_preferences", {}) as Dictionary).duplicate(true) if typeof(data.get("combat_preferences", {})) == TYPE_DICTIONARY else {}
	if pref.is_empty():
		var scfg := SkillDefinition.get_school_config(cs.school)
		pref = {"aggression": float(scfg.get("aggression", 0.6)), "caution": 0.4, "preferred_range": float(scfg.get("preferred_range", 120.0)), "retreat_hp_ratio": 0.25}
	cs.combat_preferences = pref
	if cs.is_barrier:
		cs.combat_preferences["preferred_range"] = 0.0
		cs.combat_preferences["aggression"] = 0.0
		cs.combat_preferences["retreat_hp_ratio"] = 0.0
	if cs.is_barrier or data.has("position") or options.has("position"):
		cs.combat_preferences["_fixed_position"] = true
	var arena: Dictionary = SkillDefinition.get_config().get("arena", {}) if typeof(SkillDefinition.get_config().get("arena", {})) == TYPE_DICTIONARY else {}
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var margin: float = float(arena.get("margin", 36.0))
	if data.has("position") and typeof(data.get("position")) == TYPE_DICTIONARY:
		cs.position = Vector2(float(data["position"].get("x", 0.0)), float(data["position"].get("y", 0.0)))
	elif options.has("position") and options["position"] is Vector2:
		cs.position = options["position"]
	else:
		var ratio: float = float(base.get("team_a_x_ratio", 0.22)) if cs.team_id == 0 else float(base.get("team_b_x_ratio", 0.78))
		var slot: int = int(options.get("slot_index", 0))
		cs.position = Vector2(w * ratio, h * 0.5 + (float(slot) - 0.5) * 90.0)
	cs.position.x = clampf(cs.position.x, margin + cs.radius, w - margin - cs.radius)
	cs.position.y = clampf(cs.position.y, margin + cs.radius, h - margin - cs.radius)
	cs.facing = Vector2.RIGHT if cs.team_id == 0 else Vector2.LEFT
	return cs

func is_active() -> bool:
	return alive and not escaped

func hp_ratio() -> float:
	return clampf(float(current_hp) / maxf(1.0, float(max_hp)), 0.0, 1.0)

func mp_ratio() -> float:
	return clampf(float(current_mp) / maxf(1.0, float(max_mp)), 0.0, 1.0)

func get_effective_attack() -> float:
	var atk: float = attack
	if not desperate_config.is_empty():
		var threshold: float = float(desperate_config.get("hp_threshold", 0.35))
		if hp_ratio() <= threshold:
			atk *= float(desperate_config.get("attack_multiplier", 1.5))
	for b in buffs:
		if typeof(b) == TYPE_DICTIONARY:
			atk *= float(b.get("attack_multiplier", 1.0))
	return atk

func get_effective_defense() -> float:
	var def: float = defense
	for b in buffs:
		if typeof(b) == TYPE_DICTIONARY:
			def *= float(b.get("defense_multiplier", 1.0))
	return def

func get_effective_move_speed(status_manager = null) -> float:
	var spd: float = move_speed
	for b in buffs:
		if typeof(b) == TYPE_DICTIONARY:
			spd *= float(b.get("move_speed_multiplier", 1.0))
	if status_manager != null:
		spd *= float(status_manager.get_move_speed_multiplier(self))
	return spd

func get_effective_dodge() -> float:
	var d: float = dodge
	for b in buffs:
		if typeof(b) == TYPE_DICTIONARY:
			d += float(b.get("dodge_bonus", 0.0))
	return clampf(d, 0.0, 0.75)

func get_skill_cooldown(skill_id: String) -> float:
	return float(skill_cooldowns.get(skill_id, 0.0))

func set_skill_cooldown(skill_id: String, seconds: float) -> void:
	skill_cooldowns[skill_id] = maxf(0.0, seconds)

func get_status(status_id: String) -> Dictionary:
	for s in active_status_effects:
		if typeof(s) == TYPE_DICTIONARY and str(s.get("id", "")) == status_id:
			return s
	return {}

func has_status(status_id: String) -> bool:
	return not get_status(status_id).is_empty()

func to_dict() -> Dictionary:
	return {
		"character_id": character_id, "name": name, "team_id": team_id, "school": school, "realm": realm,
		"max_hp": max_hp, "current_hp": current_hp, "max_mp": max_mp, "current_mp": current_mp,
		"attack": attack, "defense": defense, "move_speed": move_speed, "attack_range": attack_range,
		"critical_rate": critical_rate, "critical_multiplier": critical_multiplier, "dodge": dodge, "accuracy": accuracy,
		"position": {"x": position.x, "y": position.y}, "velocity": {"x": velocity.x, "y": velocity.y},
		"radius": radius, "facing": {"x": facing.x, "y": facing.y}, "alive": alive, "escaped": escaped, "allow_escape": allow_escape,
		"active_status_effects": active_status_effects.duplicate(true), "equipped_skills": equipped_skills.duplicate(),
		"momentum": momentum, "mp_acc": get_meta("mp_acc",0.0), "skill_cooldowns": skill_cooldowns.duplicate(true), "combat_preferences": combat_preferences.duplicate(true),
		"ai_state": ai_state, "target_id": target_id, "decision_timer": decision_timer, "reaction_timer": reaction_timer,
		"pending_cast": pending_cast.duplicate(true), "attack_cooldown": attack_cooldown, "dodge_cooldown": dodge_cooldown,
		"dodge_timer": dodge_timer, "dodge_direction": {"x": dodge_direction.x, "y": dodge_direction.y},
		"move_direction": {"x": move_direction.x, "y": move_direction.y}, "state_timer": state_timer, "shield": shield,
		"life_guard_active": life_guard_active, "life_guard_triggered": life_guard_triggered,
		"life_guard_config": life_guard_config.duplicate(true), "reaction_multiplier": reaction_multiplier,
		"zone_warning_lead": zone_warning_lead, "aggression_bonus": aggression_bonus, "desperate_config": desperate_config.duplicate(true),
		"buffs": buffs.duplicate(true), "system_type_id": system_type_id, "system_affixes": system_affixes.duplicate(),
		"equipment_snapshot": equipment_snapshot.duplicate(true),
		"corrupted_skills": corrupted_skills.duplicate(), "corruption_exposure": corruption_exposure,
		"demon_berserk_triggered": demon_berserk_triggered, "demon_possession_used": demon_possession_used,
		"is_barrier": is_barrier, "is_demon": is_demon, "is_ascended": is_ascended, "is_training_dummy": is_training_dummy, "is_boss": is_boss,
		"barrier_index": barrier_index, "barrier_total": barrier_total, "origin_world_id": origin_world_id, "origin_character_id": origin_character_id,
		"ascension_rank": ascension_rank, "formation_slot": formation_slot, "role": role, "ai_role": ai_role,
		"tags": tags.duplicate(), "visual": visual.duplicate(true), "portrait_spec": portrait_spec.duplicate(true),
		"target_weights": target_weights.duplicate(true), "prefer_barrier": prefer_barrier,
		"equipment_bundle": equipment_bundle.duplicate(true), "equipment_trigger_state": equipment_trigger_state.duplicate(true),
		"revive_available": revive_available, "revive_used": revive_used, "revive_hp_ratio": revive_hp_ratio,
		"damage_reduction": damage_reduction, "demon_damage_bonus": demon_damage_bonus, "basic_attack_pierce": basic_attack_pierce,
		"poison_duration_multiplier": poison_duration_multiplier, "poison_damage_multiplier": poison_damage_multiplier,
		"corruption_exposure_multiplier": corruption_exposure_multiplier,
	}

static func from_dict(data: Dictionary) -> CombatantState:
	var c := CombatantState.new()
	c.character_id = str(data.get("character_id", ""))
	c.name = str(data.get("name", ""))
	c.team_id = int(data.get("team_id", 0))
	c.school = str(data.get("school", "sword"))
	c.momentum = clampi(int(data.get("momentum",0)),0,3)
	c.set_meta("mp_acc",float(data.get("mp_acc",0.0)))
	c.realm = int(data.get("realm", 0))
	c.max_hp = int(data.get("max_hp", 100))
	c.current_hp = int(data.get("current_hp", c.max_hp))
	c.max_mp = int(data.get("max_mp", 60))
	c.current_mp = int(data.get("current_mp", c.max_mp))
	c.attack = float(data.get("attack", 14.0))
	c.defense = float(data.get("defense", 6.0))
	c.move_speed = float(data.get("move_speed", 130.0))
	c.attack_range = float(data.get("attack_range", 78.0))
	c.critical_rate = float(data.get("critical_rate", 0.08))
	c.critical_multiplier = float(data.get("critical_multiplier", 1.6))
	c.dodge = float(data.get("dodge", 0.06))
	c.accuracy = float(data.get("accuracy", 0.94))
	c.position = _vec2(data.get("position", {}))
	c.velocity = _vec2(data.get("velocity", {}))
	c.radius = float(data.get("radius", 18.0))
	c.facing = _vec2(data.get("facing", {"x": 1, "y": 0}))
	c.alive = bool(data.get("alive", true))
	c.escaped = bool(data.get("escaped", false))
	c.allow_escape = bool(data.get("allow_escape", true))
	var raw_status = data.get("active_status_effects", [])
	if typeof(raw_status) == TYPE_ARRAY:
		c.active_status_effects = raw_status.duplicate(true)
	var raw_skills = data.get("equipped_skills", [])
	if typeof(raw_skills) == TYPE_ARRAY:
		c.equipped_skills = raw_skills.duplicate()
	var raw_cd = data.get("skill_cooldowns", {})
	if typeof(raw_cd) == TYPE_DICTIONARY:
		c.skill_cooldowns = raw_cd.duplicate(true)
	var raw_pref = data.get("combat_preferences", {})
	if typeof(raw_pref) == TYPE_DICTIONARY:
		c.combat_preferences = raw_pref.duplicate(true)
	c.ai_state = str(data.get("ai_state", "Idle"))
	c.target_id = str(data.get("target_id", ""))
	c.decision_timer = float(data.get("decision_timer", 0.0))
	c.reaction_timer = float(data.get("reaction_timer", 0.0))
	var raw_cast = data.get("pending_cast", {})
	if typeof(raw_cast) == TYPE_DICTIONARY:
		c.pending_cast = raw_cast.duplicate(true)
	c.attack_cooldown = float(data.get("attack_cooldown", 0.0))
	c.dodge_cooldown = float(data.get("dodge_cooldown", 0.0))
	c.dodge_timer = float(data.get("dodge_timer", 0.0))
	c.dodge_direction = _vec2(data.get("dodge_direction", {}))
	c.move_direction = _vec2(data.get("move_direction", {}))
	c.state_timer = float(data.get("state_timer", 0.0))
	c.shield = float(data.get("shield", 0.0))
	c.life_guard_active = bool(data.get("life_guard_active", false))
	c.life_guard_triggered = bool(data.get("life_guard_triggered", false))
	var raw_lg = data.get("life_guard_config", {})
	if typeof(raw_lg) == TYPE_DICTIONARY:
		c.life_guard_config = raw_lg.duplicate(true)
	c.reaction_multiplier = float(data.get("reaction_multiplier", 1.0))
	c.zone_warning_lead = float(data.get("zone_warning_lead", 0.0))
	c.aggression_bonus = float(data.get("aggression_bonus", 0.0))
	var raw_desp = data.get("desperate_config", {})
	if typeof(raw_desp) == TYPE_DICTIONARY:
		c.desperate_config = raw_desp.duplicate(true)
	var raw_buffs = data.get("buffs", [])
	if typeof(raw_buffs) == TYPE_ARRAY:
		c.buffs = raw_buffs.duplicate(true)
	c.system_type_id = str(data.get("system_type_id", ""))
	var raw_aff = data.get("system_affixes", [])
	if typeof(raw_aff) == TYPE_ARRAY:
		c.system_affixes = raw_aff.duplicate()
	var raw_eq = data.get("equipment_snapshot", {})
	if typeof(raw_eq) == TYPE_DICTIONARY:
		c.equipment_snapshot = raw_eq.duplicate(true)
	var raw_corr_skills = data.get("corrupted_skills", [])
	if typeof(raw_corr_skills) == TYPE_ARRAY:
		c.corrupted_skills = raw_corr_skills.duplicate()
	c.corruption_exposure = float(data.get("corruption_exposure", 0.0))
	c.demon_berserk_triggered = bool(data.get("demon_berserk_triggered", false))
	c.demon_possession_used = bool(data.get("demon_possession_used", false))
	c.is_barrier = bool(data.get("is_barrier", false))
	c.is_demon = bool(data.get("is_demon", false))
	c.is_ascended = bool(data.get("is_ascended", false))
	c.is_training_dummy = bool(data.get("is_training_dummy", false))
	c.is_boss = bool(data.get("is_boss", false))
	c.barrier_index = int(data.get("barrier_index", 0))
	c.barrier_total = int(data.get("barrier_total", 0))
	c.origin_world_id = str(data.get("origin_world_id", ""))
	c.origin_character_id = str(data.get("origin_character_id", ""))
	c.ascension_rank = str(data.get("ascension_rank", ""))
	c.formation_slot = str(data.get("formation_slot", ""))
	c.role = str(data.get("role", ""))
	c.ai_role = str(data.get("ai_role", ""))
	if typeof(data.get("tags", [])) == TYPE_ARRAY:
		c.tags = (data["tags"] as Array).duplicate()
	if typeof(data.get("visual", {})) == TYPE_DICTIONARY:
		c.visual = (data["visual"] as Dictionary).duplicate(true)
	if data.get("portrait_spec") is Dictionary:
		c.portrait_spec = data.portrait_spec.duplicate(true)
	if data.has("gender") and not PortraitComposer.matches_gender(c.portrait_spec, PortraitComposer.snapshot_gender(data)):
		c.portrait_spec = PortraitComposer.resolve_from_snapshot(data)
	if typeof(data.get("target_weights", {})) == TYPE_DICTIONARY:
		c.target_weights = (data["target_weights"] as Dictionary).duplicate(true)
	c.prefer_barrier = bool(data.get("prefer_barrier", false))
	if typeof(data.get("equipment_bundle", {})) == TYPE_DICTIONARY:
		c.equipment_bundle = (data["equipment_bundle"] as Dictionary).duplicate(true)
	if typeof(data.get("equipment_trigger_state", {})) == TYPE_DICTIONARY:
		c.equipment_trigger_state = (data["equipment_trigger_state"] as Dictionary).duplicate(true)
	c.revive_available = bool(data.get("revive_available", false))
	c.revive_used = bool(data.get("revive_used", false))
	c.revive_hp_ratio = float(data.get("revive_hp_ratio", 0.35))
	c.damage_reduction = float(data.get("damage_reduction", 0.0))
	c.demon_damage_bonus = float(data.get("demon_damage_bonus", 0.0))
	c.basic_attack_pierce = int(data.get("basic_attack_pierce", 0))
	c.poison_duration_multiplier = float(data.get("poison_duration_multiplier", 1.0))
	c.poison_damage_multiplier = float(data.get("poison_damage_multiplier", 1.0))
	c.corruption_exposure_multiplier = float(data.get("corruption_exposure_multiplier", 1.0))
	return c

static func _vec2(v) -> Vector2:
	if typeof(v) == TYPE_DICTIONARY:
		return Vector2(float(v.get("x", 0.0)), float(v.get("y", 0.0)))
	if v is Vector2:
		return v
	return Vector2.ZERO
