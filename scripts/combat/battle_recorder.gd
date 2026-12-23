class_name BattleRecorder
extends RefCounted
## 战斗记录 / 回放：记录真实模拟过程；回放只读，不允许重新修改 HP/物品/奖励或再次结算。
## 世界长期保存有限数量的完整记录，较早记录保留简要战报（结果/参与者/时间/结算 ID）。

const MAX_FULL_RECORDS := 8

static func build_record(sim: CombatSimulation, settlement_id: String = "") -> Dictionary:
	if sim == null:
		return {}
	var rec: Dictionary = sim.to_record(settlement_id)
	rec["record_type"] = "full"
	rec["read_only"] = true
	return rec

static func make_brief(record: Dictionary) -> Dictionary:
	var fr: Dictionary = record.get("final_result", {}) if typeof(record.get("final_result", {})) == TYPE_DICTIONARY else {}
	return {
		"record_type": "brief",
		"read_only": true,
		"settled": true,
		"battle_id": str(record.get("battle_id", "")),
		"world_id": str(record.get("world_id", "")),
		"battle_seed": int(record.get("battle_seed", 0)),
		"world_day": int(record.get("world_day", 0)),
		"simulation_version": str(record.get("simulation_version", "")),
		"combatants": (record.get("combatants", []) as Array).duplicate(true) if typeof(record.get("combatants", [])) == TYPE_ARRAY else [],
		"final_result": fr.duplicate(true),
		"settlement_id": str(record.get("settlement_id", "")),
		"source": (record.get("source", {}) as Dictionary).duplicate(true) if typeof(record.get("source", {})) == TYPE_DICTIONARY else {},
		"summary": brief_text(fr),
	}

static func brief_text(result: Dictionary) -> String:
	if result.is_empty():
		return "战斗尚未结束"
	var outcome: String = str(result.get("outcome", ""))
	if outcome == "draw" or bool(result.get("draw", false)):
		return "双方战平（%s）" % ("超时" if bool(result.get("timeout", false)) else "同时倒下")
	if outcome == "timeout":
		return "战斗超时（胜者：%s）" % str(result.get("winner_id", ""))
	if outcome == "retreat":
		return "对手脱离战斗，%s 获胜" % str(result.get("winner_id", ""))
	return "胜者 %s 击败 %s（用时 %.1f 秒）" % [str(result.get("winner_id", "")), str(result.get("loser_id", "")), float(result.get("duration", 0.0))]

## 维护世界战斗历史：保留最近 MAX_FULL_RECORDS 条完整记录，更早的压缩为简要战报（不删除重要历史）。
static func append_to_world(world: WorldInstance, record: Dictionary) -> void:
	if world == null or record.is_empty():
		return
	var full_count: int = 0
	for rec in world.battle_history:
		if typeof(rec) == TYPE_DICTIONARY and str(rec.get("record_type", "full")) == "full":
			full_count += 1
	while full_count >= MAX_FULL_RECORDS:
		for i in range(world.battle_history.size()):
			var old = world.battle_history[i]
			if typeof(old) == TYPE_DICTIONARY and str(old.get("record_type", "full")) == "full":
				world.battle_history[i] = make_brief(old)
				full_count -= 1
				break
		if full_count >= MAX_FULL_RECORDS:
			break
	world.battle_history.append(record.duplicate(true))
	if world.battle_history.size() > 200:
		world.battle_history.pop_front()

static func get_replay_copy(world: WorldInstance, battle_id: String) -> Dictionary:
	if world == null:
		return {}
	for rec in world.battle_history:
		if typeof(rec) == TYPE_DICTIONARY and str(rec.get("battle_id", "")) == battle_id:
			var copy: Dictionary = rec.duplicate(true)
			copy["read_only"] = true
			return copy
	return {}

static func get_replay_text(record: Dictionary) -> String:
	if record.is_empty():
		return "无可用战斗记录"
	if str(record.get("record_type", "full")) == "brief":
		return "【简要战报】%s" % str(record.get("summary", ""))
	var lines: Array = []
	lines.append("战斗 %s（世界 %s，第 %d 日，种子 %d，模拟版本 %s）" % [str(record.get("battle_id", "")), str(record.get("world_id", "")), int(record.get("world_day", 0)), int(record.get("battle_seed", 0)), str(record.get("simulation_version", ""))])
	for c in record.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY:
			lines.append("  %s [%s] 队伍%d 境界%d" % [str(c.get("name", c.get("character_id", ""))), SkillDefinition.get_school_name(str(c.get("school", ""))), int(c.get("team_id", 0)), int(c.get("realm", 0))])
	for a in record.get("actions", []):
		if typeof(a) == TYPE_DICTIONARY:
			var t: String = str(a.get("type", ""))
			if t in ["cast_start", "basic_attack", "dash", "zone_created", "dodge_start", "retreat_start", "retreat_escaped"]:
				lines.append("  [%.2fs] %s %s %s" % [float(a.get("time", 0.0)), str(a.get("actor_id", "")), t, str(a.get("skill_name", a.get("skill_id", "")))])
	lines.append("结果：%s" % brief_text(record.get("final_result", {})))
	return "\n".join(lines)
