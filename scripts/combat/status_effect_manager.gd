class_name StatusEffectManager
extends RefCounted
## 状态效果：持续伤害（中毒/魔气侵蚀等，由 dot_per_sec 配置驱动）、迟缓、护盾、眩晕、魔化/附体标记。
## 规则全部由 data/combat.json 配置驱动；持续时间按固定战斗步长递减。

static func apply_status(combatant: CombatantState, status_id: String, duration: float, stacks: int, source_id: String, time: float, step: int) -> Dictionary:
	if combatant == null or not combatant.alive or status_id == "":
		return {}
	var cfg := SkillDefinition.get_status_config(status_id)
	if cfg.is_empty():
		return {}
	var max_stacks: int = maxi(1, int(cfg.get("max_stacks", 1)))
	var add_stacks: int = maxi(1, stacks)
	if status_id == "shield":
		# 护盾吸收值由调用方通过 absorb_amount 传入（这里用 stacks 作为吸收量时由 apply_shield 处理）
		pass
	var existing := combatant.get_status(status_id)
	var event: Dictionary = {"time": time, "step": step, "target_id": combatant.character_id, "source_id": source_id, "status_id": status_id, "kind": "applied"}
	if not existing.is_empty():
		var refresh: bool = bool(cfg.get("refresh_duration", true))
		var old_stacks: int = int(existing.get("stacks", 1))
		existing["stacks"] = mini(max_stacks, old_stacks + add_stacks)
		if refresh:
			existing["remaining"] = maxf(float(existing.get("remaining", 0.0)), duration)
		existing["source_id"] = source_id
		event["stacks"] = int(existing["stacks"])
		event["remaining"] = float(existing["remaining"])
		event["refreshed"] = true
	else:
		var entry: Dictionary = {"id": status_id, "remaining": duration, "stacks": mini(max_stacks, add_stacks), "source_id": source_id, "dot_accum": 0.0, "absorb": 0.0}
		if status_id == "shield":
			entry["absorb"] = float(stacks)
			entry["stacks"] = 1
		combatant.active_status_effects.append(entry)
		event["stacks"] = int(entry["stacks"])
		event["remaining"] = duration
		event["refreshed"] = false
	if status_id == "shield":
		_sync_shield(combatant)
	return event

static func apply_shield(combatant: CombatantState, absorb: float, duration: float, source_id: String, time: float, step: int) -> Dictionary:
	if combatant == null or not combatant.alive or absorb <= 0.0:
		return {}
	var existing := combatant.get_status("shield")
	var ev: Dictionary = {"time": time, "step": step, "target_id": combatant.character_id, "source_id": source_id, "status_id": "shield", "kind": "applied"}
	if not existing.is_empty():
		existing["absorb"] = float(existing.get("absorb", 0.0)) + absorb
		existing["remaining"] = maxf(float(existing.get("remaining", 0.0)), duration)
		ev["absorb"] = float(existing["absorb"])
		ev["refreshed"] = true
	else:
		combatant.active_status_effects.append({"id": "shield", "remaining": duration, "stacks": 1, "source_id": source_id, "dot_accum": 0.0, "absorb": absorb})
		ev["absorb"] = absorb
		ev["refreshed"] = false
	_sync_shield(combatant)
	return ev

static func _sync_shield(combatant: CombatantState) -> void:
	var total: float = 0.0
	for s in combatant.active_status_effects:
		if typeof(s) == TYPE_DICTIONARY and str(s.get("id", "")) == "shield":
			total += maxf(0.0, float(s.get("absorb", 0.0)))
	combatant.shield = total

static func update(combatant: CombatantState, dt: float, time: float, step: int) -> Dictionary:
	var out: Dictionary = {"dot_events": [], "expired": [], "events": []}
	if combatant == null or not combatant.alive:
		return out
	var kept: Array = []
	for raw in combatant.active_status_effects:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = raw
		var sid: String = str(s.get("id", ""))
		var cfg := SkillDefinition.get_status_config(sid)
		var stacks: int = maxi(1, int(s.get("stacks", 1)))
		if float(cfg.get("dot_per_sec", 0.0)) > 0.0:
			var dps: float = float(cfg.get("dot_per_sec", 0.0)) * float(stacks) * float(s.get("dot_multiplier", 1.0))
			var accum: float = float(s.get("dot_accum", 0.0)) + dps * dt
			if accum >= 1.0:
				var dmg: int = int(floor(accum))
				s["dot_accum"] = accum - float(dmg)
				out["dot_events"].append({"status_id": sid, "source_id": str(s.get("source_id", "")), "damage": dmg, "stacks": stacks})
			else:
				s["dot_accum"] = accum
		s["remaining"] = float(s.get("remaining", 0.0)) - dt
		if float(s["remaining"]) <= 0.0:
			out["expired"].append(sid)
			out["events"].append({"time": time, "step": step, "target_id": combatant.character_id, "status_id": sid, "kind": "expired"})
			if sid == "shield":
				combatant.shield = 0.0
		else:
			kept.append(s)
	combatant.active_status_effects = kept
	return out

static func is_stunned(combatant: CombatantState) -> bool:
	if combatant == null:
		return false
	for s in combatant.active_status_effects:
		if typeof(s) == TYPE_DICTIONARY and str(s.get("id", "")) == "stun" and float(s.get("remaining", 0.0)) > 0.0:
			return true
	return false

static func get_move_speed_multiplier(combatant: CombatantState) -> float:
	if combatant == null:
		return 1.0
	var mult: float = 1.0
	for s in combatant.active_status_effects:
		if typeof(s) == TYPE_DICTIONARY and str(s.get("id", "")) == "slow" and float(s.get("remaining", 0.0)) > 0.0:
			var cfg := SkillDefinition.get_status_config("slow")
			mult *= float(cfg.get("move_speed_multiplier", 0.55))
	return mult

static func absorb_damage(combatant: CombatantState, damage: float, time: float, step: int) -> Dictionary:
	var result: Dictionary = {"absorbed": 0.0, "remaining_damage": damage, "events": []}
	if combatant == null or damage <= 0.0:
		return result
	var remaining: float = damage
	var kept: Array = []
	for raw in combatant.active_status_effects:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = raw
		if str(s.get("id", "")) == "shield" and float(s.get("absorb", 0.0)) > 0.0 and remaining > 0.0:
			var absorb: float = minf(float(s["absorb"]), remaining)
			s["absorb"] = float(s["absorb"]) - absorb
			remaining -= absorb
			result["absorbed"] = float(result["absorbed"]) + absorb
			result["events"].append({"time": time, "step": step, "target_id": combatant.character_id, "status_id": "shield", "kind": "absorbed", "amount": absorb})
			if float(s["absorb"]) > 0.0001:
				kept.append(s)
			else:
				result["events"].append({"time": time, "step": step, "target_id": combatant.character_id, "status_id": "shield", "kind": "broken"})
			continue
		kept.append(s)
	combatant.active_status_effects = kept
	_sync_shield(combatant)
	result["remaining_damage"] = maxf(0.0, remaining)
	return result

static func get_status_summary(combatant: CombatantState) -> Array:
	var out: Array = []
	if combatant == null:
		return out
	for s in combatant.active_status_effects:
		if typeof(s) == TYPE_DICTIONARY:
			out.append({"id": str(s.get("id", "")), "name": str(SkillDefinition.get_status_config(str(s.get("id", ""))).get("name", s.get("id", ""))), "stacks": int(s.get("stacks", 1)), "remaining": float(s.get("remaining", 0.0)), "absorb": float(s.get("absorb", 0.0))})
	return out
