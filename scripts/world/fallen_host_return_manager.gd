class_name FallenHostReturnManager
extends RefCounted
## 特殊事件《故人归来》：查找堕魔宿主，保留其完整身份/记忆/关系/原世界作为后续入侵特殊敌人，
## 击败后依据真实状态结算：击败 / 封印 / 净化 / 逃脱。

var records: Array = []
var last_candidate: Dictionary = {}

func reset_state() -> void:
	records = []
	last_candidate = {}

func find_candidate(world_manager) -> Dictionary:
	last_candidate = {}
	if world_manager == null:
		return {}
	var worlds: Array = []
	if world_manager.has_method("get_connected_worlds"):
		worlds.append_array(world_manager.get_connected_worlds())
	if world_manager.has_method("get_archived_worlds"):
		worlds.append_array(world_manager.get_archived_worlds())
	var best: Dictionary = {}
	var best_score: int = -9999
	for w in worlds:
		if w == null:
			continue
		for raw in w.characters:
			if not (raw is CharacterInstance):
				continue
			var host: CharacterInstance = raw
			if not host.alive or not host.demon_fallen:
				continue
			var score: int = 0
			score += int(host.corruption_stage) * 10
			score += mini(host.important_memories.size(), 10)
			if world_manager.has_method("get_connected_world") and world_manager.get_connected_world(w.world_id) != null:
				score += 15
			if host.system_id != "":
				score += 5
			if score > best_score:
				best_score = score
				best = {"world": w, "host": host, "score": score}
	if not best.is_empty():
		last_candidate = best
	return best

func build_enemy_data(world_manager, candidate: Dictionary, campaign_id: String) -> Dictionary:
	if candidate.is_empty():
		return {}
	var world: WorldInstance = candidate.get("world", null)
	var host: CharacterInstance = candidate.get("host", null)
	if world == null or host == null:
		return {}
	host.ensure_extended_defaults(world.world_time)
	var base: CombatantState = CombatantState.from_character(host, world, 1, {})
	var max_hp: int = int(round(float(base.max_hp) * 1.9 + 80.0))
	var max_mp: int = int(round(float(base.max_mp) * 1.5 + 40.0))
	var skills: Array = []
	for sid in host.combat_skills:
		var s: String = str(sid)
		if not SkillDefinition.get_skill(s).is_empty() and not skills.has(s):
			skills.append(s)
	if skills.is_empty():
		skills = SkillDefinition.get_school_skill_ids(host.combat_school if host.combat_school != "" else "sword")
	for demon_skill in ["demon_qi_strike", "demon_domain", "demon_possession", "demon_berserk"]:
		if not skills.has(demon_skill) and not SkillDefinition.get_skill(demon_skill).is_empty():
			skills.append(demon_skill)
	var portrait_spec: Dictionary = PortraitComposer.resolve_character(host, world)
	var enemy: Dictionary = {
		"_custom": true, "character_id": "fallen_" + host.character_id, "name": host.name,
		"team_id": 1, "school": "corrupted" if host.combat_school == "" else host.combat_school, "realm": maxi(3, host.realm),
		"max_hp": max_hp, "current_hp": max_hp, "max_mp": max_mp, "current_mp": max_mp,
		"attack": float(base.attack) * 1.55, "defense": float(base.defense) * 1.25,
		"move_speed": float(base.move_speed) * 1.05, "attack_range": float(base.attack_range),
		"critical_rate": float(base.critical_rate) + 0.04, "critical_multiplier": float(base.critical_multiplier) + 0.08,
		"dodge": float(base.dodge), "accuracy": float(base.accuracy),
		"equipped_skills": skills,
		"combat_preferences": {"aggression": 0.82, "caution": 0.35, "preferred_range": float(base.combat_preferences.get("preferred_range", 120.0)), "retreat_hp_ratio": 0.2},
		"is_demon": true, "is_boss": true, "tags": ["demon", "fallen_host", "boss"],
		"origin_world_id": world.world_id, "origin_character_id": host.character_id,
		"portrait_spec": portrait_spec,
		"visual": {"shape": "fallen_host", "color": "#7a1fff", "accent": "#ff3dd8"},
		"target_weights": {"low_hp": 1.2, "barrier": 0.25, "threat": 1.0}, "prefer_barrier": false,
		"fallen_world_id": world.world_id, "fallen_character_id": host.character_id, "fallen_name": host.name,
	}
	return enemy

func compose_prebattle_story(candidate: Dictionary, inv_cfg: Dictionary = {}) -> Dictionary:
	if candidate.is_empty():
		return {}
	var world: WorldInstance = candidate.get("world", null)
	var host: CharacterInstance = candidate.get("host", null)
	if world == null or host == null:
		return {}
	var rr: Dictionary = inv_cfg.get("fallen_host_return", {}) if typeof(inv_cfg.get("fallen_host_return", {})) == TYPE_DICTIONARY else {}
	var title: String = str(rr.get("title", "故人归来"))
	var mem_lines: Array = []
	var limit: int = int(rr.get("memory_count", 3))
	for i in range(host.important_memories.size() - 1, -1, -1):
		if mem_lines.size() >= limit:
			break
		var m = host.important_memories[i]
		var t: String = ""
		if typeof(m) == TYPE_DICTIONARY:
			for k in ["text", "summary", "content", "description", "narrative"]:
				if m.has(k) and str(m.get(k, "")) != "":
					t = str(m.get(k, ""))
					break
		else:
			t = str(m)
		t = t.strip_edges()
		if t != "":
			mem_lines.append(t)
	if mem_lines.is_empty():
		for i in range(host.memories.size() - 1, -1, -1):
			if mem_lines.size() >= limit:
				break
			var m2 = host.memories[i]
			var t2: String = str(m2.get("text", m2.get("content", ""))) if typeof(m2) == TYPE_DICTIONARY else str(m2)
			if t2.strip_edges() != "":
				mem_lines.append(t2.strip_edges())
	var rel_names: Array = []
	for tid in host.relationships:
		if int(host.relationships[tid]) >= 20 and rel_names.size() < 3:
			var other: CharacterInstance = world.get_character(str(tid))
			if other != null:
				rel_names.append(other.name)
	var paragraphs: Array = []
	paragraphs.append("《%s》｜%s · %s\n%s 曾是 %s 的宿主，如今魔气缠身，以堕魔之姿随天外之魔重返神域门前。" % [title, world.name, StarConfig.get_realm_name(host.realm), host.name, world.name])
	if mem_lines.size() > 0:
		paragraphs.append("战前，主神看见 %s 残存的记忆：" % host.name)
		for line in mem_lines:
			paragraphs.append("· " + line)
	if rel_names.size() > 0:
		paragraphs.append("仍被 %s 记得的故人：%s。他们尚未知道归来者已非昔日的他。" % [host.name, "、".join(rel_names)])
	else:
		paragraphs.append("原世界中关于 %s 的关系记录仍在，只是已无人能够唤回他的神志。" % host.name)
	if host.corruption_stage > 0 or host.corruption_history.size() > 0:
		paragraphs.append("真实状态：污染阶段 %d，意识 %.0f，净化状态 %s。战斗结果将依据这些状态结算，而非预设剧情。" % [host.corruption_stage, host.consciousness, host.purification_state])
	paragraphs.append("这不是主世界对原世界人物的抹除——%s 仍保留其人物档案与曾在原世界的全部经历。" % host.name)
	return {"title": title, "world_id": world.world_id, "character_id": host.character_id, "name": host.name, "paragraphs": paragraphs}

func resolve_outcome(host: CharacterInstance, world: WorldInstance, fallen_combatant, victory: bool) -> String:
	if host == null:
		return "逃脱"
	if fallen_combatant == null:
		return "未参战"
	if fallen_combatant.escaped:
		return "逃脱"
	if fallen_combatant.alive:
		return "逃脱" if not victory else "未决"
	if host.purification_state == "purified" or host.consciousness >= 45.0:
		return "净化"
	if host.corruption_stage <= 4:
		return "封印"
	return "击败"

func apply_outcome(world_manager, host: CharacterInstance, world: WorldInstance, outcome: String, battle_id: String, tick: int) -> Dictionary:
	var rec: Dictionary = {
		"event_id": "fallen_return_%d" % (records.size() + 1),
		"world_id": world.world_id if world != null else "",
		"character_id": host.character_id if host != null else "",
		"name": host.name if host != null else "",
		"outcome": outcome, "battle_id": battle_id, "tick": tick,
	}
	if host == null or world == null:
		records.append(rec)
		return rec
	var text: String = ""
	match outcome:
		"净化":
			host.purification_state = "purified"
			host.demon_fallen = false
			host.system_suspended = false
			host.corruption_stage = maxi(0, host.corruption_stage - 1)
			host.consciousness = minf(100.0, maxf(60.0, host.consciousness))
			host.corruption_history.append({"type": "purified", "event": "purified", "day": world.world_time, "source": "故人归来", "battle_id": battle_id})
			text = "%s 在神域门前被净化，残存的意识重新清明；他仍留在原世界，没有被删除或替换。" % host.name
		"封印":
			host.purification_state = "sealed"
			host.consciousness = maxf(20.0, host.consciousness)
			host.corruption_history.append({"type": "sealed", "day": world.world_time, "source": "故人归来", "battle_id": battle_id})
			text = "%s 被神域之力封印，魔气暂被压制，但其堕魔之身与记忆仍被保留。" % host.name
		"逃脱":
			host.corruption_history.append({"type": "escaped", "day": world.world_time, "source": "故人归来", "battle_id": battle_id})
			text = "%s 从神域门前逃脱，仍带着残存记忆与魔气游荡。" % host.name
		_:
			host.corruption_history.append({"type": "defeated", "day": world.world_time, "source": "故人归来", "battle_id": battle_id})
			text = "%s 的魔躯被击溃；其人物档案、原世界关系与记忆记录仍被完整保留。" % host.name
	host.add_memory(world.world_time, "fallen_return", text, 30)
	host.personal_history.append({"type": "fallen_return_" + outcome, "day": world.world_time, "text": text, "battle_id": battle_id})
	rec["text"] = text
	rec["purification_state"] = host.purification_state
	rec["corruption_stage"] = host.corruption_stage
	records.append(rec)
	return rec

func get_records() -> Array:
	return records.duplicate(true)

func collect_save_state() -> Dictionary:
	return {"records": records.duplicate(true), "last_candidate": _candidate_meta(last_candidate)}

func restore_save_state(data: Dictionary) -> void:
	reset_state()
	if typeof(data.get("records", [])) == TYPE_ARRAY:
		records = (data["records"] as Array).duplicate(true)

func _candidate_meta(c: Dictionary) -> Dictionary:
	if c.is_empty():
		return {}
	var w = c.get("world", null)
	var h = c.get("host", null)
	return {"world_id": w.world_id if w != null else "", "character_id": h.character_id if h != null else ""}
