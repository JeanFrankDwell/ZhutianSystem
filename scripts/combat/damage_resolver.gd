class_name DamageResolver
extends RefCounted
## 伤害结算：公式与数值全部来自 data/combat.json。
## 基础公式：damage = attack × skill_multiplier × 100 / (100 + defense)
## 顺序：命中/闪避 → 暴击 → 防御减伤 → 取整与最小伤害 → 护盾吸收 → 生命扣除 → 护命触发/死亡。

static func _round_damage(value: float, cfg: Dictionary) -> int:
	var mode: String = str(cfg.get("rounding", "floor"))
	var rounded: int = 0
	match mode:
		"round":
			rounded = int(round(value))
		"ceil":
			rounded = int(ceil(value))
		_:
			rounded = int(floor(value))
	return maxi(int(cfg.get("minimum_damage", 1)), rounded)

static func resolve_hit(attacker: CombatantState, defender: CombatantState, skill: Dictionary, rng: RandomNumberGenerator, time: float, step: int) -> Dictionary:
	var cfg := SkillDefinition.get_damage_config()
	var skill_id: String = str(skill.get("skill_id", "basic_attack"))
	var multiplier: float = float(skill.get("damage_multiplier", 1.0))
	var event: Dictionary = {
		"time": time, "step": step, "attacker_id": attacker.character_id if attacker != null else "",
		"defender_id": defender.character_id if defender != null else "", "skill_id": skill_id,
		"skill_name": str(skill.get("name", "普通攻击")), "dodged": false, "crit": false,
		"shield_absorbed": 0.0, "final_damage": 0, "lethal": false, "life_guard_triggered": false,
		"hp_before": defender.current_hp if defender != null else 0, "hp_after": defender.current_hp if defender != null else 0,
		"status_effect": str(skill.get("status_effect", "")), "status_applied": "",
		"equipment_revive_triggered": false, "damage_reduction": 0.0, "demon_bonus_applied": 0.0,
	}
	if attacker == null or defender == null or not defender.is_active() or not attacker.alive:
		event["dodged"] = true
		event["reason"] = "target_inactive"
		return event
	# 命中 / 闪避
	var eff_dodge: float = minf(defender.get_effective_dodge(), float(cfg.get("dodge_cap", 0.35)))
	var hit_chance: float = clampf(attacker.accuracy - eff_dodge, float(cfg.get("accuracy_min", 0.5)), 0.99)
	if rng.randf() > hit_chance:
		event["dodged"] = true
		event["hit_chance"] = hit_chance
		return event
	# 破魔：对魔族/魔化目标额外伤害
	var demon_bonus: float = 0.0
	if attacker.demon_damage_bonus > 0.0 and (defender.is_demon or defender.tags.has("demon")):
		demon_bonus = attacker.demon_damage_bonus
	# 基础伤害公式（外部配置）
	var raw: float = attacker.get_effective_attack() * multiplier * (1.0 + demon_bonus) * 100.0 / (100.0 + maxf(0.0, defender.get_effective_defense()))
	event["demon_bonus_applied"] = demon_bonus
	# 暴击
	var crit_rate: float = minf(attacker.critical_rate, float(cfg.get("crit_chance_cap", 0.6)))
	if rng.randf() < crit_rate:
		event["crit"] = true
		raw *= attacker.critical_multiplier
	var dmg_int: int = _round_damage(raw, cfg)
	event["raw_damage"] = raw
	event["pre_shield_damage"] = dmg_int
	# 护盾吸收
	var shield_res: Dictionary = StatusEffectManager.absorb_damage(defender, float(dmg_int), time, step)
	var absorbed: float = float(shield_res.get("absorbed", 0.0))
	var remaining: float = float(shield_res.get("remaining_damage", 0.0))
	# 伤害减免（护盾之后、实际生命扣除之前）
	var reduction: float = clampf(defender.damage_reduction, 0.0, 0.9)
	var hp_damage: int = maxi(0, int(round(remaining * (1.0 - reduction))))
	event["damage_reduction"] = reduction
	event["shield_absorbed"] = absorbed
	event["shield_events"] = shield_res.get("events", [])
	event["final_damage"] = hp_damage
	event["hp_before"] = defender.current_hp
	_apply_hp_loss(defender, hp_damage, event)
	return event

static func apply_dot(defender: CombatantState, raw_damage: float, source_id: String, status_id: String, time: float, step: int) -> Dictionary:
	var event: Dictionary = {
		"time": time, "step": step, "attacker_id": source_id, "defender_id": defender.character_id if defender != null else "",
		"skill_id": status_id, "skill_name": str(SkillDefinition.get_status_config(status_id).get("name", status_id)),
		"dodged": false, "crit": false, "dot": true, "shield_absorbed": 0.0, "final_damage": 0, "lethal": false,
		"life_guard_triggered": false, "hp_before": defender.current_hp if defender != null else 0, "hp_after": defender.current_hp if defender != null else 0,
	}
	if defender == null or not defender.is_active():
		return event
	var shield_res: Dictionary = StatusEffectManager.absorb_damage(defender, raw_damage, time, step)
	var absorbed: float = float(shield_res.get("absorbed", 0.0))
	var remaining: float = float(shield_res.get("remaining_damage", 0.0))
	var hp_damage: int = maxi(0, int(round(remaining * (1.0 - clampf(defender.damage_reduction, 0.0, 0.9)))))
	event["shield_absorbed"] = absorbed
	event["shield_events"] = shield_res.get("events", [])
	event["final_damage"] = hp_damage
	event["hp_before"] = defender.current_hp
	_apply_hp_loss(defender, hp_damage, event)
	return event

## 致命伤结算顺序：致命伤检查 → 装备保命（回生莲）→ 系统护命词条 → 死亡/撤离。
## 装备保命与系统护命互斥：同一次致命伤只触发其中一个，且每场战斗各自最多一次。
static func _apply_hp_loss(defender: CombatantState, hp_damage: int, event: Dictionary) -> void:
	var before: int = defender.current_hp
	var after: int = before - hp_damage
	if after <= 0:
		if defender.revive_available and not defender.revive_used:
			defender.revive_used = true
			defender.current_hp = maxi(1, int(round(float(defender.max_hp) * defender.revive_hp_ratio)))
			defender.alive = true
			defender.escaped = false
			defender.life_guard_active = false
			event["equipment_revive_triggered"] = true
			event["lethal"] = false
			event["final_damage"] = maxi(0, before - defender.current_hp)
			event["hp_after"] = defender.current_hp
			return
		if defender.life_guard_active and not defender.life_guard_triggered:
			# 护命：首次致命伤害保留 1 点生命并自动脱离战斗
			var hp_after_cfg: int = maxi(1, int(defender.life_guard_config.get("hp_after", 1)))
			defender.current_hp = mini(before, hp_after_cfg)
			defender.life_guard_triggered = true
			defender.life_guard_active = false
			event["life_guard_triggered"] = true
			event["lethal"] = false
			event["final_damage"] = maxi(0, before - defender.current_hp)
			event["hp_after"] = defender.current_hp
			if bool(defender.life_guard_config.get("auto_retreat", true)) and defender.allow_escape:
				defender.escaped = true
				defender.ai_state = "Escaped"
				event["auto_retreat"] = true
			return
		defender.current_hp = 0
		defender.alive = false
		event["lethal"] = true
		event["hp_after"] = 0
		return
	defender.current_hp = after
	event["hp_after"] = after
