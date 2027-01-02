class_name CombatPowerCalculator
extends RefCounted
## 人物战力：由境界、基础属性、装备、已习技能和背包中的丹药/符箓/功法/法宝共同计算。

static func get_breakdown(character) -> Dictionary:
	if character == null:
		return {"total": 0, "base": 0, "equipment": 0, "skills": 0, "items": 0}
	var base_cfg: Dictionary = SkillDefinition.get_base_stats()
	var realm: int = maxi(0, int(character.realm))
	var max_hp: float = float(base_cfg.get("base_hp", 130)) + float(realm) * float(base_cfg.get("hp_per_realm", 45))
	var attack: float = float(base_cfg.get("base_attack", 14)) + float(realm) * float(base_cfg.get("attack_per_realm", 5))
	var defense: float = float(base_cfg.get("base_defense", 6)) + float(realm) * float(base_cfg.get("defense_per_realm", 3))
	var move_speed: float = float(base_cfg.get("base_move_speed", 130)) + float(realm) * float(base_cfg.get("move_speed_per_realm", 6))
	var school_cfg: Dictionary = SkillDefinition.get_school_config(str(character.combat_school))
	move_speed *= float(school_cfg.get("move_speed_multiplier", 1.0))
	if character is CharacterInstance:
		attack += int(character.divine_help.get("attack", 0))
		defense += int(character.divine_help.get("defense", 0))
		max_hp += 10 * int(character.divine_help.get("health", 0))
	var equipment_power: float = 0.0
	var equipment: Dictionary = character.equipment if typeof(character.equipment) == TYPE_DICTIONARY else {}
	for slot in equipment:
		var item = equipment[slot]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		attack += float(item.get("attack_bonus", 0.0))
		defense += float(item.get("defense_bonus", 0.0))
		max_hp += float(item.get("hp_bonus", 0.0))
		equipment_power += float(item.get("attack_bonus", 0.0)) * 7.0 + float(item.get("defense_bonus", 0.0)) * 4.5 + float(item.get("hp_bonus", 0.0)) * 0.45 + float(item.get("crit_bonus", 0.0)) * 260.0
	var skill_power: float = 0.0
	var skill_ids: Array = []
	if typeof(character.combat_skills) == TYPE_ARRAY:
		skill_ids = character.combat_skills.duplicate()
	if skill_ids.is_empty():
		skill_ids = SkillDefinition.get_school_skill_ids(str(character.combat_school))
	for raw_sid in skill_ids:
		var skill: Dictionary = SkillDefinition.get_skill(str(raw_sid))
		if skill.is_empty():
			continue
		var mult: float = maxf(0.0, float(skill.get("damage_multiplier", 0.0)))
		var cooldown: float = maxf(1.0, float(skill.get("cooldown", 4.0)))
		var utility_bonus: float = 15.0 if str(skill.get("type", "")) in ["buff", "ally_shield"] else 0.0
		skill_power += 18.0 + mult * 34.0 / sqrt(cooldown) + utility_bonus
	var health_ratio: float = clampf(float(character.health) / 100.0, 0.35, 1.0)
	var base_power: float = (max_hp * 0.45 + attack * 7.0 + defense * 4.5 + move_speed * 0.15) * (0.8 + 0.2 * health_ratio)
	var item_power: float = float(ItemCatalog.get_inventory_power_bonus(character.inventory if typeof(character.inventory) == TYPE_DICTIONARY else {}))
	var absorbed: int = maxi(0, int(character.absorbed_power)) if character is CharacterInstance else 0
	var total: float = base_power + equipment_power + skill_power + item_power + float(absorbed)
	return {
		"total": maxi(1, int(round(total))),
		"base": maxi(1, int(round(base_power))),
		"equipment": int(round(equipment_power)),
		"skills": int(round(skill_power)),
		"items": int(round(item_power)),
		"absorbed": absorbed,
	}

static func get_total(character) -> int:
	return int(get_breakdown(character).get("total", 0))

static func get_short_text(character) -> String:
	return "战力 %d" % get_total(character)

static func get_detail_text(character) -> String:
	var d: Dictionary = get_breakdown(character)
	var absorbed: int = int(d.get("absorbed", 0))
	var extra: String = (" ｜ 系统吞噬 +%d" % absorbed) if absorbed > 0 else ""
	return "战力 %d（基础 %d ｜ 装备 %d ｜ 技能 %d ｜ 道具法宝 +%d%s）" % [int(d.get("total", 0)), int(d.get("base", 0)), int(d.get("equipment", 0)), int(d.get("skills", 0)), int(d.get("items", 0)), extra]
