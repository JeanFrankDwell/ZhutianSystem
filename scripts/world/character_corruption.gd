class_name CharacterCorruption
extends RefCounted
## 人物污染计算与状态变更。保留人物原始 ID、姓名、出身、性格、关系、经历与记忆，不删除后生成怪物替代。

static func stage_for_value(value: float) -> int:
	var thresholds: Array = CorruptionManager.get_config().get("character_stage_thresholds", [0, 20, 50, 80, 100])
	var v: float = clampf(value, 0.0, 100.0)
	var stage: int = 0
	for i in range(thresholds.size()):
		if v >= float(thresholds[i]):
			stage = i
	if v >= 100.0:
		stage = 5
	return clampi(stage, 0, 5)

static func stage_name(stage: int) -> String:
	var defs: Array = CorruptionManager.get_config().get("character_stages", [])
	for d in defs:
		if typeof(d) == TYPE_DICTIONARY and int(d.get("stage", -1)) == stage:
			return str(d.get("name", "未知"))
	return "未知"

static func get_modifiers(character: CharacterInstance) -> Dictionary:
	if character == null:
		return {}
	var stage: int = int(character.corruption_stage)
	var factor: float = clampf(float(character.corruption_value) / 100.0, 0.0, 1.0)
	return {
		"stage": stage,
		"action_aggression": 0.2 * factor,
		"action_caution": -0.15 * factor,
		"mood_delta": -18.0 * factor,
		"stress_delta": 28.0 * factor,
		"hostility_delta": 12.0 * factor,
		"loyalty_multiplier": maxf(0.35, 1.0 - 0.55 * factor),
		"self_control": clampf(float(character.consciousness) / 100.0, 0.0, 1.0),
		"attack_bonus": 0.08 * stage,
		"defense_penalty": 0.04 * stage,
	}

static func apply(world: WorldInstance, character: CharacterInstance, amount: float, source_id: String = "", ctx: Dictionary = {}) -> Dictionary:
	if world == null or character == null or not character.alive or amount <= 0.0:
		return {}
	CorruptionManager.ensure_state(world)
	if character.original_alignment == "":
		character.original_alignment = character.faction_id if character.faction_id != "" else "散修"
	var before: float = character.corruption_value
	var resistance_scale: float = 1.0 - clampf(character.corruption_resistance, 0.0, 0.8)
	var delta: float = amount * resistance_scale
	character.corruption_value = clampf(character.corruption_value + delta, 0.0, 100.0)
	var old_stage: int = int(character.corruption_stage)
	var new_stage: int = stage_for_value(character.corruption_value)
	character.corruption_stage = new_stage
	if source_id != "":
		character.corruption_source_id = source_id
	character.consciousness = clampf(100.0 - float(character.corruption_value) * 0.92, 0.0, 100.0)
	# 性格/情绪/关系/势力倾向随污染变化，但原始性格字段 personality_traits 保留
	var traits: Dictionary = character.corrupted_traits
	if traits.is_empty():
		traits = character.personality_traits.duplicate(true)
	var mod: Dictionary = get_modifiers(character)
	traits["warmth_shift"] = -1.0 * float(character.corruption_value) * 0.25
	traits["aggression_shift"] = float(character.corruption_value) * 0.30
	character.corrupted_traits = traits
	character.emotional_state["mood"] = clampi(int(character.emotional_state.get("mood", 0)) + int(round(float(mod.get("mood_delta", 0.0)) * 0.08)), -100, 100)
	character.emotional_state["stress"] = clampi(int(character.emotional_state.get("stress", 0)) + int(round(float(mod.get("stress_delta", 0.0)) * 0.08)), 0, 100)
	if character.purification_state == "none" or character.purification_state == "purified":
		character.purification_state = "resisting" if new_stage < 4 else "fallen"
	var history_entry: Dictionary = {
		"world_day": int(world.world_time), "type": "corrupted", "delta": delta,
		"value_before": before, "value_after": float(character.corruption_value),
		"stage": new_stage, "source_id": source_id,
	}
	character.corruption_history.append(history_entry)
	while character.corruption_history.size() > 40:
		character.corruption_history.pop_front()
	# 人物污染索引（仅记录被污染者，不保存全部人物映射）
	var cc_map: Dictionary = world.corruption_state.get("corrupted_characters", {})
	cc_map[character.character_id] = {"character_id": character.character_id, "value": character.corruption_value, "stage": new_stage, "source_id": character.corruption_source_id, "purification_state": character.purification_state}
	world.corruption_state["corrupted_characters"] = cc_map
	# 战斗技能变化：按阶段赋予污染技能（不替换原有技能；战斗状态中另行映射）
	_sync_corrupted_skills(character)
	if new_stage != old_stage:
		_emit_event(world, "corruption_character_eroded", [character.character_id], character.location_id, {
			"character_id": character.character_id, "value": character.corruption_value, "stage": new_stage,
			"stage_name": stage_name(new_stage), "source_id": source_id,
		}, {
			"character_name": character.name, "source_name": _source_name(source_id),
			"value": int(round(character.corruption_value)), "stage_name": stage_name(new_stage),
		}, ctx)
		character.add_memory(int(world.world_time), "corruption_eroded", "魔气侵蚀加深（%s），但我仍记得自己是谁。" % stage_name(new_stage), 30, str(ctx.get("event_id", "")))
	# 宿主堕魔 / 危险提示 / 净化任务
	CorruptionManager.on_character_corruption_changed(world, character, old_stage, new_stage, ctx)
	return {"character_id": character.character_id, "delta": delta, "value": character.corruption_value, "stage": new_stage, "stage_changed": new_stage != old_stage, "reached_fallen": new_stage >= 5}

static func _sync_corrupted_skills(character: CharacterInstance) -> void:
	var cfg: Dictionary = CorruptionManager.get_config().get("combat", {})
	var stage_skills: Dictionary = cfg.get("stage_skills", {}) if typeof(cfg.get("stage_skills", {})) == TYPE_DICTIONARY else {}
	var out: Array = []
	for st in range(1, 5):
		if int(character.corruption_stage) >= st:
			for sid in stage_skills.get(str(st), []):
				if not out.has(str(sid)):
					out.append(str(sid))
	character.corrupted_skills = out

static func purify(world: WorldInstance, character: CharacterInstance, amount: float, reason: String = "purification", ctx: Dictionary = {}) -> Dictionary:
	if world == null or character == null or amount <= 0.0:
		return {}
	CorruptionManager.ensure_state(world)
	if character.original_alignment == "":
		character.original_alignment = character.faction_id if character.faction_id != "" else "散修"
	var before: float = character.corruption_value
	character.corruption_value = clampf(character.corruption_value - amount, 0.0, 100.0)
	var old_stage: int = int(character.corruption_stage)
	character.corruption_stage = stage_for_value(character.corruption_value)
	character.consciousness = clampf(100.0 - float(character.corruption_value) * 0.92, 0.0, 100.0)
	if character.corruption_stage < 5 and character.demon_fallen:
		character.demon_fallen = false
		character.system_suspended = false
	if character.corruption_value <= 0.0:
		character.purification_state = "purified"
		character.corruption_source_id = ""
	else:
		character.purification_state = "resisting"
	_sync_corrupted_skills(character)
	character.corruption_history.append({
		"world_day": int(world.world_time), "type": "purified", "delta": -amount, "reason": reason,
		"value_before": before, "value_after": character.corruption_value, "stage": character.corruption_stage,
	})
	while character.corruption_history.size() > 40:
		character.corruption_history.pop_front()
	var cc_map: Dictionary = world.corruption_state.get("corrupted_characters", {})
	if character.corruption_value <= 0.0:
		cc_map.erase(character.character_id)
	else:
		cc_map[character.character_id] = {"character_id": character.character_id, "value": character.corruption_value, "stage": character.corruption_stage, "source_id": character.corruption_source_id, "purification_state": character.purification_state}
	world.corruption_state["corrupted_characters"] = cc_map
	character.add_memory(int(world.world_time), "purification", "接受净化（%s），污染降至 %d；不会忘记被侵蚀的经历。" % [reason, int(round(character.corruption_value))], 30, str(ctx.get("event_id", "")))
	CorruptionManager.on_character_purified(world, character, before, ctx)
	return {"character_id": character.character_id, "purified": amount, "value": character.corruption_value, "stage": character.corruption_stage, "stage_changed": old_stage != character.corruption_stage, "cleansed": character.corruption_value <= 0.0}

static func _source_name(source_id: String) -> String:
	if source_id == "":
		return "未知魔气"
	return "污染源 " + source_id

static func _emit_event(world: WorldInstance, event_type: String, participants: Array, location_id: String, changes: Dictionary, params: Dictionary, ctx: Dictionary) -> void:
	var em = ctx.get("event_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	if em != null and em.has_method("record_event"):
		var tpl: WorldDefinition = null
		var wm = ctx.get("world_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
		if wm != null and wm.has_method("get_world_definition"):
			tpl = wm.get_world_definition(world)
		em.record_event(world, event_type, participants, location_id, changes, params, tpl)
