extends SceneTree
## MVP 0.9 NPC 人生模拟真实性审查（真实 WorldSimulation，12 名宿主 × 4 个不同世界/星级，30 年与 100 年）
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path . --script res://tests/audit_npc_life_09.gd
## 说明：
## - 审计夹具：独立存档 user://audit09_npc_save.json；用测试资金建造投射门/研究院、脚本内研发系统并投放，
##   便于在 4 个世界建立 12 名宿主；之后全部人生推进只调用真实 WorldSimulation.advance_world_days。
## - 不直接改人物属性/性格/境界/寿命/事件；不做假数据。第 30 年附近做一次“建议影响”对照观察（真实 InterventionManager.give_advice）。
## - 输出 tests/audit_npc_life_09.json。

const SAVE_PATH := "user://audit09_npc_save.json"
const OUT_PATH := "res://tests/audit_npc_life_09.json"
const DAYS_PER_YEAR := 360
const SYSTEM_TYPES := ["checkin_system", "treasure_system", "quest_system", "combat_aux_system"]
const ROUTINE_ACTIONS := ["checkin", "cultivate", "rest", "use_item", "move", "idle"]
const SOCIAL_GOAL_ACTIONS := ["interact", "social", "consult", "trade", "work", "explore", "pursue_goal", "seek_treasure", "system_quest", "combat_patrol"]

var main: Node
var gs: Node
var bm: Node
var tm: Node
var sm: Node
var wm: Node
var sysm: Node
var qm: Node
var em: Node
var sim: Node
var session: Node
var intervention: Node
var ai: Node

var _worlds: Array = []
var _hosts: Array = []  # [{world, host, system, type}]
var _advice: Dictionary = {}
var _phase_ms: Dictionary = {}

func _initialize() -> void:
	await _run()

func _load_json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _select_hosts(w: WorldInstance, n: int) -> Array:
	var out: Array = []
	for cid in w.candidate_host_ids:
		var c: CharacterInstance = w.get_character(str(cid))
		if c != null and c.alive and out.size() < n:
			out.append(c)
	if out.size() < n:
		for c in w.characters:
			if c is CharacterInstance and c.alive and not out.has(c) and out.size() < n:
				out.append(c)
	return out

func _action_stats(c: CharacterInstance) -> Dictionary:
	var counts: Dictionary = c.action_counters.duplicate(true)
	var total: int = 0
	var routine: int = 0
	var social_goal: int = 0
	for k in counts:
		var v: int = int(counts[k])
		if str(k).begins_with("help:"):
			continue
		total += v
		if ROUTINE_ACTIONS.has(str(k)):
			routine += v
		if SOCIAL_GOAL_ACTIONS.has(str(k)):
			social_goal += v
	var top: Array = []
	var keys: Array = counts.keys()
	keys.sort_custom(func(a, b): return int(counts[a]) > int(counts[b]))
	for i in range(mini(8, keys.size())):
		if not str(keys[i]).begins_with("help:"):
			top.append({"action": str(keys[i]), "count": int(counts[keys[i]])})
	return {
		"counts": counts, "total_non_help": total, "routine": routine, "social_goal": social_goal,
		"routine_ratio": float(routine) / maxf(1.0, float(total)),
		"social_goal_ratio": float(social_goal) / maxf(1.0, float(total)), "top": top,
		"distinct_action_types": keys.size(),
	}

func _relation_stats(c: CharacterInstance) -> Dictionary:
	var total: int = 0
	var positive: int = 0
	var negative: int = 0
	var friends: int = 0
	var enemies: int = 0
	var tag_counts: Dictionary = {}
	for tid in c.relations:
		var r = c.relations[tid]
		if typeof(r) != TYPE_DICTIONARY:
			continue
		total += 1
		if int(r.get("affection", 0)) >= 20:
			positive += 1
		if int(r.get("hostility", 0)) >= 20:
			negative += 1
		var tags = r.get("relationship_tags", [])
		if typeof(tags) == TYPE_ARRAY:
			for t in tags:
				tag_counts[str(t)] = int(tag_counts.get(str(t), 0)) + 1
				if str(t) in ["friend", "friendship", "confidant", "master", "disciple", "ally"]:
					friends += 1
				if str(t) in ["enemy", "enemies", "rival", "hostile"]:
					enemies += 1
	return {"relations": total, "positive_affection": positive, "negative_hostility": negative, "friend_tag_edges": friends, "enemy_tag_edges": enemies, "tag_counts": tag_counts, "known_characters": c.known_characters.size(), "master_id": c.master_id, "apprentices": c.apprentices.size()}

func _goal_stats(c: CharacterInstance) -> Dictionary:
	var completed: Array = []
	var failed: Array = []
	var active: Array = []
	for raw in c.long_term_goals + c.short_term_goals + c.personal_goals:
		var g = raw
		var st: String = ""
		var nm: String = ""
		if typeof(g) == TYPE_DICTIONARY:
			st = str(g.get("state", g.get("status", "")))
			nm = str(g.get("name", g.get("title", g.get("goal", g.get("text", g.get("id", ""))))))
		else:
			nm = str(g)
		if st in ["completed", "done", "achieved"]:
			completed.append(nm)
		elif st in ["failed", "abandoned"]:
			failed.append(nm)
		else:
			active.append(nm)
	return {"long_term": c.long_term_goals.duplicate(true), "short_term": c.short_term_goals.duplicate(true), "personal_goals": c.personal_goals.duplicate(true), "completed": completed, "failed": failed, "active": active, "completed_count": completed.size(), "failed_count": failed.size()}

func _memory_stats(c: CharacterInstance) -> Dictionary:
	var imp_types: Dictionary = {}
	var imp_texts: Array = []
	for m in c.important_memories:
		if typeof(m) == TYPE_DICTIONARY:
			var k: String = str(m.get("event_type", m.get("type", "unknown")))
			imp_types[k] = int(imp_types.get(k, 0)) + 1
			imp_texts.append({"day": int(m.get("world_time", m.get("day", 0))), "type": k, "text": str(m.get("text", "")), "importance": int(m.get("importance", 0))})
	var recent_types: Dictionary = {}
	for m in c.memories:
		if typeof(m) == TYPE_DICTIONARY:
			var k2: String = str(m.get("event_type", m.get("type", "unknown")))
			recent_types[k2] = int(recent_types.get(k2, 0)) + 1
	return {"recent_count": c.memories.size(), "important_count": c.important_memories.size(), "important_types": imp_types, "recent_types": recent_types, "important_memories": imp_texts, "life_summary": c.life_summary, "life_summary_day": c.life_summary_day}

func _history_stats(c: CharacterInstance) -> Dictionary:
	var types: Dictionary = {}
	for h in c.personal_history:
		if typeof(h) == TYPE_DICTIONARY:
			var k: String = str(h.get("type", "unknown"))
			types[k] = int(types.get(k, 0)) + 1
	return {"count": c.personal_history.size(), "types": types}

func _quest_stats(w: WorldInstance, c: CharacterInstance) -> Dictionary:
	var by_state: Dictionary = {}
	var by_source: Dictionary = {}
	for q in qm.get_quests_for_host(w.world_id, c.character_id):
		if typeof(q) != TYPE_DICTIONARY:
			continue
		var st: String = str(q.get("state", "unknown"))
		by_state[st] = int(by_state.get(st, 0)) + 1
		var src: String = str(q.get("source", "unknown"))
		by_source[src] = int(by_source.get(src, 0)) + 1
	return {"total": qm.get_quests_for_host(w.world_id, c.character_id).size(), "by_state": by_state, "by_source": by_source}

func _age_years(c: CharacterInstance, day: int) -> float:
	if c.has_method("get_age_years"):
		return float(c.get_age_years(day, DAYS_PER_YEAR))
	if c.birth_world_day != 0:
		return float(day - c.birth_world_day) / float(DAYS_PER_YEAR)
	return float(c.age)

func _snapshot_host(w: WorldInstance, c: CharacterInstance, day: int) -> Dictionary:
	var lifespan_years: float = float(c.lifespan) / float(DAYS_PER_YEAR) if c.lifespan > 0 else 0.0
	var alive_now: bool = c.alive
	var death_day: int = c.death_day
	var death_age: float = 0.0
	if not alive_now and death_day >= 0:
		death_age = float(death_day - c.birth_world_day) / float(DAYS_PER_YEAR) if c.birth_world_day != 0 else float(c.age)
	var adv: Dictionary = c.pending_advice.duplicate(true)
	return {
		"character_id": c.character_id, "name": c.name, "gender": c.gender,
		"world_id": w.world_id, "world_name": w.name, "template": w.template_id, "stars": w.stars,
		"world_day": day, "world_time": w.world_time,
		"age_years": _age_years(c, day), "birth_world_day": c.birth_world_day,
		"lifespan_years": lifespan_years, "life_stage": c.life_stage,
		"personality": c.personality, "traits": c.personality_traits.duplicate(true),
		"talent": c.talent.duplicate(true), "values": c.values.duplicate(true),
		"social_status": c.social_status, "faction_id": c.faction_id, "location_id": c.location_id,
		"reputation": c.reputation, "combat_school": c.combat_school, "combat_skills": c.combat_skills.duplicate(),
		"system_type": str(_system_type_of(c)), "system_trust": c.system_trust,
		"realm": c.realm, "realm_limit": w.get_realm_limit(), "cultivation_progress": c.cultivation_progress,
		"breakthrough_count": c.breakthrough_count, "checkin_total": c.checkin_total,
		"alive": alive_now, "death_day": death_day, "death_cause": c.death_cause, "death_age_years": death_age,
		"corruption_value": c.corruption_value, "corruption_stage": c.corruption_stage,
		"purification_state": c.purification_state, "demon_fallen": c.demon_fallen,
		"corruption_history_count": c.corruption_history.size(), "ascension_eligible": c.ascension_eligible,
		"ascended": c.ascended, "actions": _action_stats(c), "relations": _relation_stats(c),
		"goals": _goal_stats(c), "memories": _memory_stats(c), "history": _history_stats(c),
		"quests": _quest_stats(w, c), "pending_advice": adv, "needs": c.needs.duplicate(true),
		"emotional_state": c.emotional_state.duplicate(true),
	}

func _system_type_of(c: CharacterInstance) -> String:
	if c.system_id == "":
		return ""
	var s: SystemInstance = sysm.get_system(c.system_id)
	return s.system_type_id if s != null else ""

func _world_summary(w: WorldInstance) -> Dictionary:
	var alive: int = 0
	var dead: int = 0
	var corrupted: int = 0
	var fallen: int = 0
	var deaths_by_cause: Dictionary = {}
	for c in w.characters:
		if not (c is CharacterInstance):
			continue
		if c.alive:
			alive += 1
		else:
			dead += 1
			var cause: String = str(c.death_cause)
			deaths_by_cause[cause] = int(deaths_by_cause.get(cause, 0)) + 1
		if c.corruption_stage > 0:
			corrupted += 1
		if c.demon_fallen:
			fallen += 1
	var ev_types: Dictionary = {}
	for ev in w.event_history:
		if typeof(ev) == TYPE_DICTIONARY:
			var et: String = str(ev.get("event_type", "unknown"))
			ev_types[et] = int(ev_types.get(et, 0)) + 1
	return {
		"world_id": w.world_id, "name": w.name, "template": w.template_id, "stars": w.stars,
		"world_time": w.world_time, "world_state": str(w.world_flags.get("world_state", "normal")),
		"world_flags": _safe_flags(w.world_flags), "corruption_state": _safe_corruption(w.corruption_state),
		"characters_total": w.characters.size(), "alive": alive, "dead": dead, "deaths_by_cause": deaths_by_cause,
		"corrupted_characters": corrupted, "fallen_hosts": fallen,
		"event_history_retained": w.event_history.size(), "event_history_types": ev_types,
		"faith_contribution": w.faith_contribution, "decisions": w.decisions.size(),
	}

func _safe_flags(flags: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in flags:
		var v = flags[k]
		if typeof(v) in [TYPE_STRING, TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
			out[str(k)] = v
	return out

func _safe_corruption(cs: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in cs:
		var v = cs[k]
		if typeof(v) in [TYPE_STRING, TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
			out[str(k)] = v
		elif typeof(v) == TYPE_DICTIONARY and str(k) in ["ending", "world_ending", "final_ending"]:
			out[str(k)] = v.duplicate(true)
	return out

func _snapshot_all(label: String, year: float) -> Dictionary:
	var hosts_out: Array = []
	for h in _hosts:
		hosts_out.append(_snapshot_host(h["world"], h["host"], int(year * DAYS_PER_YEAR)))
	# 汇总统计
	var routine_ratios: Array = []
	var social_ratios: Array = []
	var action_totals: Array = []
	var available_actions: Dictionary = {}
	for x in hosts_out:
		routine_ratios.append(float(x["actions"]["routine_ratio"]))
		social_ratios.append(float(x["actions"]["social_goal_ratio"]))
		action_totals.append(int(x["actions"]["total_non_help"]))
		for t in x["actions"]["top"]:
			available_actions[str(t["action"])] = int(available_actions.get(str(t["action"]), 0)) + int(t["count"])
	var avg_routine: float = 0.0
	var avg_social: float = 0.0
	var avg_total: float = 0.0
	if not hosts_out.is_empty():
		for v in routine_ratios:
			avg_routine += float(v)
		for v in social_ratios:
			avg_social += float(v)
		for v in action_totals:
			avg_total += float(v)
		avg_routine /= float(hosts_out.size())
		avg_social /= float(hosts_out.size())
		avg_total /= float(hosts_out.size())
	return {
		"label": label, "year": year, "hosts": hosts_out,
		"aggregate": {
			"host_count": hosts_out.size(),
			"avg_routine_ratio": avg_routine, "avg_social_goal_ratio": avg_social, "avg_action_total": avg_total,
			"hosts_alive": hosts_out.filter(func(h): return bool(h["alive"])).size(),
			"distinct_dominant_actions": _dominant_action_set(hosts_out),
			"action_totals_top8": available_actions,
		},
		"worlds": _worlds.map(func(w): return _world_summary(w)),
	}

func _dominant_action_set(hosts_out: Array) -> Array:
	var out: Dictionary = {}
	for h in hosts_out:
		var top = h["actions"]["top"]
		if typeof(top) == TYPE_ARRAY and not top.is_empty():
			out[str(top[0]["action"])] = true
	return out.keys()

func _advance_all_years(years: float) -> void:
	var days: int = int(round(years * float(DAYS_PER_YEAR)))
	for w in _worlds:
		sim.advance_world_days(w.world_id, days)

func _advance_all_days(days: int) -> void:
	for w in _worlds:
		sim.advance_world_days(w.world_id, days)

func _advice_delta(pre: Dictionary, post: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var keys: Dictionary = {}
	for k in pre:
		keys[str(k)] = true
	for k in post:
		keys[str(k)] = true
	for k in keys:
		if str(k).begins_with("help:"):
			continue
		out[str(k)] = int(post.get(k, 0)) - int(pre.get(k, 0))
	return out

func _setup_fixture() -> bool:
	sm.save_path = SAVE_PATH
	sm.new_game()
	await process_frame
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	# 审计夹具资金与基础建筑（仅用于建立 12 名宿主；不参与正常玩家经济结论）
	gs.add_faith(10000000)
	bm.build("projection_gate")
	bm.build("system_lab")
	if bm.get_instance_by_building_id("projection_gate") == null or bm.get_instance_by_building_id("system_lab") == null:
		print("[audit09 npc] 夹具建筑失败")
		return false
	var specs: Array = [
		{"template": "qingyun_world", "seed": 910101, "stars": 1, "wid": "npc_w1", "opts": {"competition": false, "corruption": false, "corruption_roll": false}},
		{"template": "cangxuan_world", "seed": 910202, "stars": 2, "wid": "npc_w2", "opts": {"competition": false, "corruption": false, "corruption_roll": false}},
		{"template": "chiyuan_world", "seed": 910303, "stars": 4, "wid": "npc_w3", "opts": {"competition": false, "corruption": false, "corruption_roll": true}},
		{"template": "qingyun_world", "seed": 910404, "stars": 5, "wid": "npc_w4", "opts": {"competition": false, "corruption": true, "corruption_roll": true}},
	]
	_worlds.clear()
	for sp in specs:
		var def: WorldDefinition = wm.get_definition(str(sp["template"]))
		if def == null:
			print("[audit09 npc] 模板缺失 " + str(sp["template"]))
			return false
		var w: WorldInstance = WorldGenerator.generate(def, int(sp["seed"]), str(sp["wid"]), int(sp["stars"]), sp["opts"])
		w.interaction_mode = WorldInstance.INTERACTION_OBSERVING
		_worlds.append(w)
	wm.restore_state([], _worlds, 100, "", _worlds.size())
	# 研究 12 个系统（4 类型循环）
	var systems: Array = []
	for i in range(12):
		var t: String = SYSTEM_TYPES[i % 4]
		if not sysm.start_research(t):
			print("[audit09 npc] 研发失败 %s: %s" % [t, sysm.get_research_block_reason(t)])
			return false
		var guard: int = 0
		while sysm.get_researching_system() != null and guard < 20:
			sysm.on_main_tick()
			guard += 1
		var found: SystemInstance = null
		for s in sysm.get_all_systems():
			if s.system_type_id == t and s.is_researched() and not systems.has(s) and s.bound_host_id == "":
				found = s
				break
		if found == null:
			print("[audit09 npc] 找不到研发完成的系统 " + t)
			return false
		systems.append(found)
	# 连接世界并投放
	var idx: int = 0
	_hosts.clear()
	for w in _worlds:
		w.connection_state = WorldInstance.CONNECTION_CONNECTED
		var hs: Array = _select_hosts(w, 3)
		for c in hs:
			var s_inst: SystemInstance = systems[idx]
			var ok: bool = sysm.deploy_system(s_inst.system_id, w.world_id, c.character_id)
			if not ok:
				print("[audit09 npc] 投放失败 world=%s host=%s reason=%s" % [w.world_id, c.character_id, sysm.get_deploy_block_reason(s_inst.system_id, w.world_id, c.character_id)])
				return false
			_hosts.append({"world": w, "host": c, "system": s_inst, "type": s_inst.system_type_id})
			idx += 1
	return true

func _run() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(SAVE_PATH + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH + suffix))
	var wall0: int = Time.get_ticks_msec()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	gs = main.get_node("GameState")
	bm = main.get_node("BuildingManager")
	tm = main.get_node("TickManager")
	sm = main.get_node("SaveManager")
	wm = main.get_node("WorldManager")
	sysm = main.get_node("SystemManager")
	qm = main.get_node("QuestManager")
	em = main.get_node("EventManager")
	sim = main.get_node("WorldSimulation")
	session = main.get_node("WorldSessionController")
	intervention = main.get_node("InterventionManager")
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	tm.set_paused(true)
	var ok: bool = await _setup_fixture()
	if not ok:
		quit(1)
		return
	var initial: Dictionary = _snapshot_all("initial", 0.0)
	print("[audit09 npc] 初始宿主 %d 名，世界 %d 个" % [_hosts.size(), _worlds.size()])
	for h in _hosts:
		var c: CharacterInstance = h["host"]
		print("  - %s (%s) world=%s stars=%d personality=%s talent=%s school=%s status=%s type=%s realm=%d age=%d lifespan=%.0fy" % [c.name, c.character_id, h["world"].world_id, h["world"].stars, c.personality, str(c.talent.get("name", c.talent.get("id", ""))), c.combat_school, c.social_status, h["type"], c.realm, c.age, float(c.lifespan) / 360.0])
	# ---- 到 30 年还差 21 天时，做建议影响对照 ----
	var t0: int = Time.get_ticks_msec()
	_advance_all_years(30.0 - 21.0 / float(DAYS_PER_YEAR))
	_phase_ms["to_30y_minus_21d"] = Time.get_ticks_msec() - t0
	print("[audit09 npc] 推进至约 30 年-21天 耗时 %d ms" % _phase_ms["to_30y_minus_21d"])
	# 建议对照：对每个世界第 1 名存活宿主给 “cultivate” 建议；第 2/3 名作为同世界对照
	var advice_pre: Dictionary = {}
	var advice_ok: Array = []
	for wi in range(mini(3, _worlds.size())):
		var w: WorldInstance = _worlds[wi]
		if not bool(gs.request_enter_world(w.world_id)):
			advice_ok.append({"world": w.world_id, "ok": false, "reason": "enter_world failed"})
			continue
		var target: CharacterInstance = null
		for h in _hosts:
			if h["world"] == w and bool(h["host"].alive) and not bool(h["host"].ascended):
				target = h["host"]
				break
		if target == null:
			advice_ok.append({"world": w.world_id, "ok": false, "reason": "无存活宿主"})
			continue
		var pre: Dictionary = target.action_counters.duplicate(true)
		advice_pre[target.character_id] = pre
		var res: Dictionary = intervention.give_advice(w.world_id, target.character_id, "cultivate")
		advice_ok.append({"world": w.world_id, "host_id": target.character_id, "host_name": target.name, "ok": bool(res.get("ok", false)), "reason": str(res.get("reason", "")), "advice": res.get("advice", {})})
	# 同世界未给建议的其他宿主也记录基线
	for h in _hosts:
		var c: CharacterInstance = h["host"]
		if not advice_pre.has(c.character_id):
			advice_pre[c.character_id] = c.action_counters.duplicate(true)
	_advance_all_days(21)
	var advice_effects: Array = []
	for h in _hosts:
		var c: CharacterInstance = h["host"]
		var is_treated: bool = false
		var treated_world: String = ""
		for a in advice_ok:
			if str(a.get("host_id", "")) == c.character_id and bool(a.get("ok", false)):
				is_treated = true
				treated_world = str(a.get("world", ""))
		var delta: Dictionary = _advice_delta(advice_pre.get(c.character_id, {}), c.action_counters)
		var adv_events: int = 0
		for ev in h["world"].event_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "advice_given":
				if (ev.get("involved_ids", []) as Array).has(c.character_id):
					adv_events += 1
		if is_treated or delta.get("cultivate", 0) != 0 or adv_events > 0:
			advice_effects.append({"host_id": c.character_id, "host_name": c.name, "world": treated_world if is_treated else str(h["world"].world_id), "treated": is_treated, "delta_21d": delta, "advice_event_in_recent_history": adv_events})
	var year30: Dictionary = _snapshot_all("30y", 30.0)
	year30["advice_control"] = {"advice_calls": advice_ok, "effects_21d": advice_effects}
	print("[audit09 npc] 30 年快照完成，总耗时 %d ms" % (Time.get_ticks_msec() - wall0))
	# ---- 继续到 100 年 ----
	var t1: int = Time.get_ticks_msec()
	_advance_all_years(70.0)
	_phase_ms["30y_to_100y"] = Time.get_ticks_msec() - t1
	print("[audit09 npc] 推进 70 年耗时 %d ms" % _phase_ms["30y_to_100y"])
	var year100: Dictionary = _snapshot_all("100y", 100.0)
	# ---- 汇总 ----
	var summary: Dictionary = _build_summary(initial, year30, year100)
	var report: Dictionary = {
		"audit": "MVP 0.9 NPC 人生模拟真实性审查",
		"version": "0.9.0-audit",
		"run_utc": Time.get_datetime_string_from_system(true),
		"engine": Engine.get_version_info().get("string", "?"),
		"method": "真实 WorldSimulation.advance_world_days；4 世界（1/2/4/5 星）× 3 候选宿主 = 12 名宿主；第 4 世界为强制天魔污染世界以观察堕落/结局；AI 关闭。收割/研发/投放为审计夹具。",
		"fixture_note": "系统/建筑/信仰投放使用测试夹具（非正常玩家经济评分）；人物属性、性格、天赋、关系、目标、事件、死亡、污染全部由真实模拟产生。",
		"host_count": _hosts.size(),
		"world_specs": _worlds.map(func(w): return {"world_id": w.world_id, "name": w.name, "template": w.template_id, "stars": w.stars, "seed": w.seed}),
		"phase_ms": _phase_ms, "cpu_ms_total": Time.get_ticks_msec() - wall0,
		"initial": initial, "year30": year30, "year100": year100, "summary": summary,
		"ai_disabled": true,
	}
	var f: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("[audit09 npc] DONE hosts=%d summary=%s -> %s" % [_hosts.size(), str(summary.get("verdict", {})), OUT_PATH])
	quit(0)

func _build_summary(initial: Dictionary, y30: Dictionary, y100: Dictionary) -> Dictionary:
	var hosts100: Array = y100["hosts"]
	var hosts30: Array = y30["hosts"]
	# 事件类型并集与频率
	var hist_types: Dictionary = {}
	var hist_total: int = 0
	var goals_completed: int = 0
	var goals_failed: int = 0
	var relation_edges: Array = []
	var deaths: Array = []
	var endings_notes: Array = []
	var distinct_routine: Array = []
	var dominant_set: Array = []
	for i in range(hosts100.size()):
		var h: Dictionary = hosts100[i]
		var ht: Dictionary = h["history"]["types"]
		for k in ht:
			hist_types[k] = int(hist_types.get(k, 0)) + int(ht[k])
			hist_total += int(ht[k])
		goals_completed += int(h["goals"]["completed_count"])
		goals_failed += int(h["goals"]["failed_count"])
		relation_edges.append(int(h["relations"]["relations"]))
		distinct_routine.append(float(h["actions"]["routine_ratio"]))
		dominant_set.append(str(h["actions"]["top"][0]["action"]) if not (h["actions"]["top"] as Array).is_empty() else "none")
		if not bool(h["alive"]):
			deaths.append({"name": h["name"], "host_id": h["character_id"], "world": h["world_id"], "age": snappedf(float(h["death_age_years"]), 0.1), "death_day": int(h["death_day"]), "cause": str(h["death_cause"]), "realm": int(h["realm"]), "breakthroughs": int(h["breakthrough_count"]), "history_events": int(h["history"]["count"])})
		if int(h["corruption_stage"]) > 0 or bool(h["demon_fallen"]) or str(h["purification_state"]) != "none":
			endings_notes.append({"name": h["name"], "corruption_stage": h["corruption_stage"], "demon_fallen": h["demon_fallen"], "purification_state": h["purification_state"], "corruption_history": h["corruption_history_count"]})
	var routine_min: float = 1.0
	var routine_max: float = 0.0
	var routine_sum: float = 0.0
	for r in distinct_routine:
		routine_min = minf(routine_min, float(r))
		routine_max = maxf(routine_max, float(r))
		routine_sum += float(r)
	if not distinct_routine.is_empty():
		routine_min = routine_min
		routine_sum /= float(distinct_routine.size())
	var world_outcomes: Array = []
	for w in y100["worlds"]:
		world_outcomes.append({"world_id": w["world_id"], "stars": w["stars"], "world_state": w["world_state"], "world_flags": w["world_flags"], "corruption_state": w["corruption_state"], "alive": w["alive"], "dead": w["dead"], "deaths_by_cause": w["deaths_by_cause"], "corrupted": w["corrupted_characters"], "fallen": w["fallen_hosts"], "faith_contribution": w["faith_contribution"]})
	var verdict: Dictionary = {
		"host_count": hosts100.size(),
		"alive_at_100y": hosts100.filter(func(h): return bool(h["alive"])).size(),
		"deaths_recorded": deaths.size(),
		"hosts_with_breakthroughs": hosts100.filter(func(h): return int(h["breakthrough_count"]) > 0).size(),
		"hosts_with_quests_rewarded": hosts100.filter(func(h): return int((h["quests"]["by_state"] as Dictionary).get("rewarded", 0)) > 0).size(),
		"hosts_with_failed_quests": hosts100.filter(func(h): return int((h["quests"]["by_state"] as Dictionary).get("failed", 0)) > 0).size(),
		"hosts_with_completed_goals": hosts100.filter(func(h): return int(h["goals"]["completed_count"]) > 0).size(),
		"hosts_with_failed_goals": hosts100.filter(func(h): return int(h["goals"]["failed_count"]) > 0).size(),
		"hosts_with_relations": hosts100.filter(func(h): return int(h["relations"]["relations"]) > 0).size(),
		"hosts_with_master_or_apprentices": hosts100.filter(func(h): return str(h["relations"]["master_id"]) != "" or int(h["relations"]["apprentices"]) > 0).size(),
		"hosts_with_important_memories": hosts100.filter(func(h): return int(h["memories"]["important_count"]) > 0).size(),
		"distinct_action_signatures": dominant_set,
		"routine_ratio_min": routine_min, "routine_ratio_max": routine_max, "routine_ratio_avg": routine_sum,
		"goal_completed_total": goals_completed, "goal_failed_total": goals_failed,
		"history_events_total": hist_total, "history_event_types": hist_types,
		"relation_edges": relation_edges, "deaths": deaths, "corruption_or_purification": endings_notes,
		"world_outcomes": world_outcomes,
	}
	return verdict
