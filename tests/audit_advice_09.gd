extends SceneTree
## MVP 0.9 玩家建议影响对照实验（同一存档快照重放：control vs cultivate/rest/system_task）
## 运行：Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path . --script res://tests/audit_advice_09.gd
## 输出：tests/audit_advice_09.json
## 方法：建立 1 个 1★ 世界（qingyun_world seed 930202），投放签到系统给候选宿主，先推进 15 天对齐；
## 保存到独立存档 user://audit09_advice_save.json（真实 SaveManager，含 RNG 状态）；
## 每个分支都从同一存档重新读取，保证宿主/世界/随机数完全一致：
##   control 不给建议；其余分支调用真实 InterventionManager.give_advice(world,host,type) 后推进 6 天；
## 比较 action_counters 增量与宿主/世界事件。独立测试存档，不触碰正式存档。

const OUT_PATH := "res://tests/audit_advice_09.json"
const SAVE_PATH := "user://audit09_advice_save.json"
const ADVICE_CASES := ["cultivate", "rest", "system_task"]

var main: Node
var gs: Node
var bm: Node
var sm: Node
var wm: Node
var sysm: Node
var sim: Node
var qm: Node
var session: Node
var intervention: Node
var ai: Node

func _initialize() -> void:
	await _run()

func _delta(pre: Dictionary, post: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var keys: Dictionary = {}
	for k in pre:
		keys[str(k)] = true
	for k in post:
		keys[str(k)] = true
	for k in keys:
		if not str(k).begins_with("help:"):
			out[str(k)] = int(post.get(k, 0)) - int(pre.get(k, 0))
	return out

func _advice_events(world: WorldInstance, host_id: String) -> Array:
	var out: Array = []
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "advice_given":
			if (ev.get("involved_ids", []) as Array).has(host_id):
				out.append({"day": int(ev.get("world_time", ev.get("day", 0))), "text": str(ev.get("_narrative", ev.get("narrative", ""))), "changes": ev.get("changes", {})})
	return out

func _run() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(SAVE_PATH + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH + suffix))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	gs = main.get_node("GameState")
	bm = main.get_node("BuildingManager")
	sm = main.get_node("SaveManager")
	wm = main.get_node("WorldManager")
	sysm = main.get_node("SystemManager")
	sim = main.get_node("WorldSimulation")
	qm = main.get_node("QuestManager")
	session = main.get_node("WorldSessionController")
	intervention = main.get_node("InterventionManager")
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.save_path = SAVE_PATH
	sm.new_game()
	await process_frame
	gs.add_faith(1000000)
	bm.build("projection_gate")
	bm.build("system_lab")
	var def: WorldDefinition = wm.get_definition("qingyun_world")
	var w: WorldInstance = WorldGenerator.generate(def, 930202, "adv_world", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	w.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
	wm.restore_state([], [w], 20, "", 1)
	if not sysm.start_research("checkin_system"):
		print("[audit09 advice] research fail")
		quit(1)
		return
	while sysm.get_researching_system() != null:
		sysm.on_main_tick()
	var sys_inst: SystemInstance = null
	for s in sysm.get_all_systems():
		if s.system_type_id == "checkin_system" and s.is_researched():
			sys_inst = s
			break
	var hid: String = str(w.candidate_host_ids[0])
	var host: CharacterInstance = w.get_character(hid)
	var deploy_ok: bool = sysm.deploy_system(sys_inst.system_id, w.world_id, hid)
	# 基线推进 15 天（宿主自主行动、可能移动到可签到区域）
	sim.advance_world_days(w.world_id, 15)
	w = wm.get_connected_world("adv_world")
	host = w.get_character(hid)
	var snap_actions: Dictionary = host.action_counters.duplicate(true)
	var snap_day: int = w.world_time
	var snap_state: Dictionary = {
		"host_name": host.name, "host_id": hid, "host_location": host.location_id,
		"location_supports_checkin": bool(w.get_region(host.location_id).get("supports_checkin", false)),
		"trust": host.system_trust, "health": host.health, "system_type": sys_inst.system_type_id,
		"world_day": snap_day, "world_rng_state": w.rng_state,
		"host_personality": host.personality, "host_traits": host.personality_traits.duplicate(true),
		"host_talent": host.talent.duplicate(true),
	}
	var save_ok: bool = sm.save_game()
	print("[audit09 advice] baseline saved=%s day=%d host=%s trust=%d loc=%s supports_checkin=%s actions=%s" % [str(save_ok), snap_day, host.name, host.system_trust, host.location_id, str(snap_state["location_supports_checkin"]), str(snap_actions)])
	var cases: Array = ["control"] + ADVICE_CASES
	var results: Array = []
	var control_delta: Dictionary = {}
	for c in cases:
		# 每次都从同一存档重读
		if not sm.load_game():
			print("[audit09 advice] load_game failed for " + str(c))
			break
		await process_frame
		var lw: WorldInstance = wm.get_connected_world("adv_world")
		var lh: CharacterInstance = lw.get_character(hid)
		var pre_actions: Dictionary = lh.action_counters.duplicate(true)
		var pre_realm: int = lh.realm
		var pre_health: int = lh.health
		var pre_day: int = lw.world_time
		var advice_res: Dictionary = {"skipped": true}
		if str(c) != "control":
			lw.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
			session.current_world_id = lw.world_id
			var block: String = intervention.get_intervention_block_reason(lw.world_id)
			if block != "":
				advice_res = {"ok": false, "reason": block}
			else:
				advice_res = intervention.give_advice(lw.world_id, hid, str(c))
				advice_res["pending_advice"] = lh.pending_advice.duplicate(true)
		# 推进 6 天（建议有效期 3 天）
		sim.advance_world_days(lw.world_id, 6)
		lw = wm.get_connected_world("adv_world")
		lh = lw.get_character(hid)
		var delta: Dictionary = _delta(pre_actions, lh.action_counters)
		var adv_events: Array = []
		for ev in lw.event_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "advice_given":
				if int(ev.get("world_time", ev.get("day", 0))) > pre_day:
					adv_events.append({"day": int(ev.get("world_time", 0)), "changes": ev.get("changes", {})})
		if str(c) == "control":
			control_delta = delta.duplicate(true)
		results.append({
			"case": c, "advice_result": advice_res, "host_id": hid, "host_name": lh.name,
			"start_day": pre_day, "end_day": lw.world_time, "delta_6d": delta,
			"realm_before": pre_realm, "realm_after": lh.realm, "health_before": pre_health, "health_after": lh.health,
			"location_after": lh.location_id, "checkin_total_after": lh.checkin_total,
			"advice_given_events_after": adv_events,
			"pending_advice_after": lh.pending_advice.duplicate(true),
		})
		print("[audit09 advice] case=%s pre_day=%d delta=%s realm=%d->%d health=%d->%d adv_ok=%s" % [str(c), pre_day, str(delta), pre_realm, lh.realm, pre_health, lh.health, str(advice_res.get("ok", "n/a"))])
	var comparisons: Array = []
	for r in results:
		if str(r["case"]) == "control":
			continue
		var cmp: Dictionary = {"case": r["case"], "vs_control": {}}
		var keys: Dictionary = {}
		for k in control_delta:
			keys[str(k)] = true
		for k in r["delta_6d"]:
			keys[str(k)] = true
		for k in keys:
			cmp["vs_control"][str(k)] = int((r["delta_6d"] as Dictionary).get(k, 0)) - int(control_delta.get(k, 0))
		var advised_action: String = ""
		var pa: Dictionary = r["advice_result"].get("pending_advice", {}) if typeof(r["advice_result"].get("pending_advice", {})) == TYPE_DICTIONARY else {}
		advised_action = str(pa.get("action", ""))
		cmp["advised_action"] = advised_action
		if advised_action != "":
			cmp["advised_action_delta_extra"] = int((r["delta_6d"] as Dictionary).get(advised_action, 0)) - int(control_delta.get(advised_action, 0))
		comparisons.append(cmp)
	var report: Dictionary = {
		"audit": "MVP 0.9 玩家建议影响对照实验（同一存档快照重放）",
		"run_utc": Time.get_datetime_string_from_system(true),
		"method": "同一存档快照（真实 SaveManager）重放：control / cultivate / rest / system_task；每次读档后推进 6 个世界日；建议有效期 3 天。",
		"fixture_note": "审计夹具：信仰/投射门/研究院/签到系统为脚本夹具；人物、存档、读档、建议、宿主行动全部真实模拟。独立存档 user://audit09_advice_save.json。",
		"baseline": snap_state, "baseline_actions": snap_actions,
		"control_delta_6d": control_delta, "results": results, "comparisons_vs_control": comparisons,
	}
	var f: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("[audit09 advice] DONE -> " + OUT_PATH)
	quit(0)
