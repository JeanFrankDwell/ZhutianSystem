extends SceneTree
## MVP 0.9 正常玩家流程可玩性审查（只走合法玩家操作/公开请求接口，不直接改信仰/境界/神器/强制飞升）。
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path . --script res://tests/audit_playthrough_09.gd
## 说明：
## - 独立测试存档 user://audit09_playthrough_save.json，不触碰正式存档。
## - 使用 TickManager._physics_process(tick_interval / 4.0) 以 4× 速 1 次推进 1 个真实 tick（真实玩家可选 4× 速，
##   真实时间 1 tick = 0.5 秒）；所有 tick 监听（GameState/SystemManager/WorldSimulation/Ascension/Invasion/主世界 UI）均真实触发。
## - 战斗通过 BattlePanel.open_invasion_battle + _skip_battle（玩家点击“跳过”）。
## - 输出 tests/audit_playthrough_09.json。

const SAVE_PATH := "user://audit09_playthrough_save.json"
const OUT_PATH := "res://tests/audit_playthrough_09.json"
const MAX_TICKS_PER_WAIT := 5000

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
var ml: Node
var asc: Node
var inv: Node
var panels: Control
var ui: Control
var bp: Control
var ai: Node
var controller: Node
var temple: BuildingInstance
var furnace: BuildingInstance

var _tick_total: int = 0
var _wall_start: int = 0
var _wall_step_start: int = 0
var _step_start_tick: int = 0
var _faith_start: int = 0
var _earned_start: int = 0
var _ui_ops: int = 0
var _current_step: Dictionary = {}
var _steps: Array = []
var _events: Array = []
var _blockers: Array = []
var _notes: Array = []
var _completed: bool = false

func _initialize() -> void:
	await _run()

func _now_ms() -> int:
	return Time.get_ticks_msec()

func _real_seconds_for_ticks(ticks: int, speed: int = 4) -> float:
	# 真实时间：tick_interval 秒 / 速度倍率（4× = 0.5 秒/tick，1× = 2 秒/tick）
	return float(ticks) * float(tm.tick_interval) / float(speed)

func _begin_step(step_no: int, name: String, data: Dictionary = {}) -> void:
	_current_step = {
		"no": step_no, "name": name, "data": data,
		"start_tick": _tick_total, "start_wall_ms": _now_ms(),
		"faith_before": gs.faith, "total_earned_before": gs.total_faith_earned,
		"ui_ops_before": _ui_ops, "result": "pending", "notes": [],
	}

func _end_step(result: Dictionary = {}) -> void:
	var ticks: int = _tick_total - int(_current_step.get("start_tick", 0))
	var rec: Dictionary = _current_step.duplicate(true)
	rec["end_tick"] = _tick_total
	rec["ticks"] = ticks
	rec["real_seconds_4x"] = _real_seconds_for_ticks(ticks, 4)
	rec["real_seconds_1x"] = _real_seconds_for_ticks(ticks, 1)
	rec["cpu_ms"] = _now_ms() - int(_current_step.get("start_wall_ms", 0))
	rec["faith_after"] = gs.faith
	rec["total_earned_after"] = gs.total_faith_earned
	rec["faith_gained"] = int(rec["total_earned_after"]) - int(rec["total_earned_before"])
	rec["faith_spent"] = int(rec["faith_gained"]) - (int(rec["faith_after"]) - int(rec["faith_before"]))
	rec["ui_ops"] = _ui_ops - int(_current_step.get("ui_ops_before", 0))
	rec["mainline_completed"] = ml.get_completed_count() if ml != null else 0
	rec["mainline_current"] = ml.get_current_step_id() if ml != null else ""
	rec["result_extra"] = result
	rec["result"] = str(result.get("result", "ok"))
	_steps.append(rec)
	print("[audit09 play] STEP %02d %s | ticks=%d(4x %.1fs) faith=%d->%d earned=%d spent=%d ui=%d mainline=%d/23 current=%s result=%s %s" % [
		rec["no"], rec["name"], ticks, rec["real_seconds_4x"], rec["faith_before"], rec["faith_after"],
		rec["faith_gained"], rec["faith_spent"], rec["ui_ops"], rec["mainline_completed"], rec["mainline_current"], rec["result"], str(result.get("detail", ""))])
	_current_step = {}

func _note(text: String) -> void:
	_notes.append(text)
	if not _current_step.is_empty():
		(_current_step["notes"] as Array).append(text)
	print("[audit09 note] " + text)

func _blocker(text: String) -> void:
	_blockers.append({"tick": _tick_total, "text": text, "step": int(_current_step.get("no", -1))})
	if not _current_step.is_empty():
		(_current_step["notes"] as Array).append("BLOCKER: " + text)
	print("[audit09 BLOCKER] " + text)

func _tick() -> void:
	# 4× 速下 dt=0.5 真实秒 → 恰好 1 个 tick（与 TickManager 正常逻辑完全一致）
	tm._physics_process(float(tm.tick_interval) / 4.0)
	_tick_total += 1

func _wait_faith(target: int, max_ticks: int = MAX_TICKS_PER_WAIT) -> int:
	var used: int = 0
	while gs.faith < target and used < max_ticks:
		_tick()
		used += 1
	return used

## 建造等待值只读配置，不在审查脚本里复制价格。
func _building_cost(building_id: String) -> int:
	var definition: BuildingDefinition = bm.get_definition(building_id) if bm != null else null
	if definition == null:
		_blocker("缺少建筑定义：%s" % building_id)
		return 0
	return int(definition.base_cost)

func _wait_until(cond_name: String, max_ticks: int = MAX_TICKS_PER_WAIT) -> int:
	# 不使用 lambda 闭包；由 cond_name 分支判断
	var used: int = 0
	while used < max_ticks and not _cond(cond_name):
		_tick()
		used += 1
	return used

func _cond(cond_name: String) -> bool:
	if cond_name.begins_with("eligible:"):
		var parts: PackedStringArray = cond_name.split(":")
		var ev: Dictionary = asc.evaluate_host(parts[1], parts[2])
		return bool(ev.get("eligible", false))
	return false

func _open_panel(method: String) -> void:
	_ui_ops += 1
	if panels.has_method(method):
		panels.call(method)
	else:
		_blocker("缺少面板方法 " + method)

func _find_researched(system_type_id: String) -> SystemInstance:
	for s in sysm.get_all_systems():
		if s.system_type_id == system_type_id and s.is_researched():
			return s
	return null

func _host_of(w: WorldInstance) -> CharacterInstance:
	if w == null or w.candidate_host_ids.is_empty():
		return null
	return w.get_character(str(w.candidate_host_ids[0]))

func _send_invite_until_accepted(wid: String, hid: String, max_invites: int = 16) -> Dictionary:
	var log: Array = []
	var invites: int = 0
	for attempt in range(max_invites):
		var rec: Dictionary = asc.get_candidate_record(wid, hid)
		var res: Dictionary = asc.invite_host(wid, hid)
		invites += 1
		_ui_ops += 1
		var entry: Dictionary = {"invite": invites, "tick": _tick_total, "ok": bool(res.get("ok", false)), "decision": str(res.get("decision", "")), "reason": str(res.get("reason", "")), "state": str(rec.get("state", ""))}
		if bool(res.get("ok", false)) and str(res.get("decision", "")) == "accepted":
			log.append(entry)
			return {"ok": true, "invites": invites, "log": log, "result": res}
		log.append(entry)
		if not bool(res.get("ok", false)):
			# 冷却或暂不可邀请：等待后重试
			if str(res.get("reason", "")).find("冷却") >= 0:
				for i in range(7):
					_tick()
			else:
				break
		else:
			for i in range(7):
				_tick()
	# 最后检查一次是否已是 accepted
	var last: Dictionary = asc.get_candidate_record(wid, hid)
	return {"ok": str(last.get("state", "")) == "accepted", "invites": invites, "log": log, "result": last}

func _ensure_connected_world(required_capacity: int) -> Dictionary:
	# 升级投射门到容量 >= required_capacity（真实建造/升级操作）
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	var upgrades: int = 0
	while bm.get_world_capacity() < required_capacity and gate != null and upgrades < 4:
		var cost: int = bm.get_upgrade_cost(gate.instance_id)
		var need: int = _wait_faith(cost)
		var ok: bool = gs.request_upgrade(gate.instance_id)
		_ui_ops += 1
		upgrades += 1
		_blocker_log("gate upgrade capacity=%d cost=%d ok=%s waited_ticks=%d reason=%s" % [bm.get_world_capacity(), cost, str(ok), need, bm.get_upgrade_block_reason(gate.instance_id)])
		if not ok:
			break
	# 正常玩家可查看候选迹象并放弃污染/竞争世界，继续花费信仰探索。
	# 审查目标是验证普通世界可培养第二、第三飞升者，不应要求玩家绑定首个危险候选。
	var total_wait: int = 0
	var abandoned_rounds: int = 0
	for attempt in range(12):
		total_wait += _wait_faith(wm.get_exploration_cost())
		var explored: Dictionary = gs.request_explore_world()
		_ui_ops += 1
		if not bool(explored.get("ok", false)):
			return {"ok": false, "reason": str(explored.get("reason", "")), "explore": explored}
		var safe_world: WorldInstance = null
		for candidate in explored.get("worlds", []):
			if candidate is WorldInstance and _is_safe_audit_world(candidate):
				safe_world = candidate
				break
		if safe_world == null:
			abandoned_rounds += 1
			var abandoned: bool = wm.abandon_candidate_round()
			_ui_ops += 1
			_blocker_log("放弃含污染/竞争候选的探索轮次 attempt=%d abandoned=%s" % [attempt + 1, str(abandoned)])
			if not abandoned:
				return {"ok": false, "reason": "无法放弃危险候选轮次"}
			continue
		var accepted: bool = gs.request_accept_candidate(safe_world.world_id)
		_ui_ops += 1
		if not accepted:
			return {"ok": false, "reason": "接受候选失败", "world_id": safe_world.world_id}
		return {
			"ok": true, "world": safe_world, "world_id": safe_world.world_id,
			"gate_capacity": bm.get_world_capacity(), "explore_cost": wm.get_exploration_cost() + 0,
			"wait_ticks": total_wait, "abandoned_rounds": abandoned_rounds,
		}
	return {"ok": false, "reason": "连续 12 轮探索未遇到适合审查的普通世界"}

func _is_safe_audit_world(world: WorldInstance) -> bool:
	return not bool(world.world_flags.get("demon_corruption", false)) \
		and not bool(world.world_flags.get("tianmo_corruption", false)) \
		and not bool(world.world_flags.get("system_competition", false))

func _blocker_log(text: String) -> void:
	_events.append({"tick": _tick_total, "event": text})
	print("[audit09 event] " + text)

func _wait_ascended_healthy(wait_max: int = 40) -> int:
	var used: int = 0
	while used < wait_max:
		var all_ok: bool = true
		for a in asc.get_all_ascended():
			if a is AscendedCharacter and a.is_injured():
				all_ok = false
				break
		if all_ok:
			break
		_tick()
		used += 1
	return used

func _watch_campaign(campaign_id: String, max_attempts: int = 6) -> Dictionary:
	var attempts: Array = []
	for attempt in range(max_attempts):
		var st: String = inv.get_campaign_state(campaign_id)
		if st == "victory":
			return {"ok": true, "attempts": attempts, "state": st}
		if st == "locked":
			_tick()
			st = inv.get_campaign_state(campaign_id)
			if st == "locked":
				return {"ok": false, "reason": "locked", "attempts": attempts, "state": st}
		if st == "warning":
			var prep: Dictionary = inv.begin_preparation(campaign_id)
			_ui_ops += 1
			if not bool(prep.get("ok", false)):
				return {"ok": false, "reason": "prepare:" + str(prep.get("reason", "")), "attempts": attempts, "state": st}
			st = inv.get_campaign_state(campaign_id)
		var bid: String = ""
		var start_res: Dictionary = {}
		if st in ["preparation", "recovery", "defeat"]:
			start_res = inv.start_defense(campaign_id)
			_ui_ops += 1
		else:
			var camp: Dictionary = inv.get_campaign(campaign_id)
			bid = str(camp.get("active_battle_id", ""))
			start_res = {"ok": bid != "", "battle_id": bid}
		if not bool(start_res.get("ok", false)):
			# 冷却/恢复：等待后重试
			_tick()
			continue
		bid = str(start_res.get("battle_id", ""))
		# 玩家打开观战并点击“跳过”（真实 BattlePanel 逻辑）
		_ui_ops += 1
		var opened: bool = bp.open_invasion_battle(bid)
		_ui_ops += 1
		if opened and bp.has_method("_skip_battle"):
			bp._skip_battle()
		var record: Dictionary = inv.get_campaign(campaign_id)
		var res_rec: Dictionary = record.get("last_result", {}) if typeof(record.get("last_result", {})) == TYPE_DICTIONARY else {}
		var outcome: String = str(res_rec.get("outcome", inv.get_campaign_state(campaign_id)))
		attempts.append({
			"attempt": attempt + 1, "battle_id": bid, "tick": _tick_total, "opened": opened,
			"outcome": outcome, "barrier_hp": int((res_rec.get("analysis", {}) as Dictionary).get("barrier_hp", -1)) if typeof(res_rec.get("analysis", {})) == TYPE_DICTIONARY else -1,
			"reason": str(res_rec.get("failure_reason", "")),
			"ascended": (res_rec.get("analysis", {}) as Dictionary).get("ascended", []) if typeof(res_rec.get("analysis", {})) == TYPE_DICTIONARY else [],
			"fallen_return": res_rec.get("fallen_return", {}),
		})
		_blocker_log("campaign %s attempt %d outcome=%s barrier=%s reason=%s" % [campaign_id, attempt + 1, outcome, str(attempts[-1]["barrier_hp"]), str(attempts[-1]["reason"])])
		if outcome == "victory":
			return {"ok": true, "attempts": attempts, "state": inv.get_campaign_state(campaign_id)}
		# 失败：等待恢复（真实时间推进）、修复重建（repair_and_retry 或下一轮 start_defense）
		var wait_ticks: int = _wait_ascended_healthy(40)
		_blocker("战役 %s 第 %d 次防守失败（%s），等待恢复 ticks=%d 后重试" % [campaign_id, attempt + 1, str(attempts[-1]["reason"]), wait_ticks])
		# 不反复用同一阵容硬闯。保留首次均衡阵结果，失败后按正常操作换阵、轮换前排。
		var roster: Array = asc.get_all_ascended()
		if roster.size() == 3:
			var preset := "assault" if attempt % 2 == 0 else "guard"
			var change: Dictionary = asc.set_formation(preset, {
				"front": roster[(attempt + 1) % 3].ascended_id,
				"mid": roster[(attempt + 2) % 3].ascended_id,
				"rear": roster[attempt % 3].ascended_id,
			})
			_ui_ops += 1
			_blocker_log("换阵 %s ok=%s" % [preset, change.get("ok", false)])
		var retry_res: Dictionary = inv.repair_and_retry(campaign_id)
		_ui_ops += 1
		if bool(retry_res.get("ok", false)):
			var bid2: String = str(retry_res.get("battle_id", ""))
			_ui_ops += 1
			var opened2: bool = bp.open_invasion_battle(bid2)
			_ui_ops += 1
			if opened2 and bp.has_method("_skip_battle"):
				bp._skip_battle()
			var rec2: Dictionary = inv.get_campaign(campaign_id)
			var res2: Dictionary = rec2.get("last_result", {}) if typeof(rec2.get("last_result", {})) == TYPE_DICTIONARY else {}
			var out2: String = str(res2.get("outcome", inv.get_campaign_state(campaign_id)))
			attempts.append({
				"attempt": attempt + 1.5, "battle_id": bid2, "tick": _tick_total, "opened": opened2, "outcome": out2,
				"barrier_hp": int((res2.get("analysis", {}) as Dictionary).get("barrier_hp", -1)) if typeof(res2.get("analysis", {})) == TYPE_DICTIONARY else -1,
				"reason": str(res2.get("failure_reason", "")), "retry": true,
			})
			_blocker_log("campaign %s retry outcome=%s barrier=%s" % [campaign_id, out2, str(attempts[-1]["barrier_hp"])])
			if out2 == "victory":
				return {"ok": true, "attempts": attempts, "state": inv.get_campaign_state(campaign_id)}
			_wait_ascended_healthy(40)
		_tick()
	return {"ok": inv.get_campaign_state(campaign_id) == "victory", "attempts": attempts, "state": inv.get_campaign_state(campaign_id)}

func _run() -> void:
	_wall_start = _now_ms()
	# 清理独立测试存档
	for suffix in ["", ".bak", ".tmp"]:
		var p: String = ProjectSettings.globalize_path(SAVE_PATH + suffix)
		if FileAccess.file_exists(SAVE_PATH + suffix):
			DirAccess.remove_absolute(p)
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
	ml = main.get_node("MainLineManager")
	asc = main.get_node("AscensionManager")
	inv = main.get_node("InvasionManager")
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")
	bp = main.get_node("BattleLayer/BattlePanel")
	controller = main.get_node("World/BuildModeController")
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.save_path = SAVE_PATH
	sm.new_game()
	await process_frame
	tm.set_speed(4)
	tm.set_paused(false)
	temple = bm.get_instance_by_building_id("main_temple")
	furnace = bm.get_instance_by_building_id("faith_furnace")
	print("[audit09 play] 起始：tick_interval=%.2fs speed=%d faith=%d 主线=%d/23 已连接世界=%d 飞升者=%d" % [tm.tick_interval, tm.get_speed(), gs.faith, ml.get_completed_count(), wm.get_connected_count(), asc.get_all_ascended().size()])

	# ---- 1 初始观察 ----
	_begin_step(1, "初始观察（主世界/主线/建筑/资源UI）")
	_open_panel("open_observatory")
	_open_panel("open_lab")
	_open_panel("open_gate")
	_open_panel("open_ascension_platform")
	var ui_obs_ok: bool = panels.is_open()
	_end_step({"result": "ok" if ui_obs_ok else "partial", "detail": "未建造建筑的面板可打开=%s，主线当前=%s" % [str(ui_obs_ok), ml.get_current_step_id()], "tick": _tick_total})

	# ---- 2 积累 10 信仰 ----
	_begin_step(2, "等待信仰熔炉自然产出到 10 信仰")
	var used2: int = _wait_faith(10)
	var done2: bool = gs.faith >= 10 and ml.is_step_completed("accumulate_faith")
	if not done2:
		_blocker("未能靠自然产出达到 10 信仰")
	_end_step({"result": "ok" if done2 else "blocked", "detail": "ticks=%d faith=%d total_earned=%d" % [used2, gs.faith, gs.total_faith_earned]})

	# ---- 3 升级信仰熔炉 ----
	_begin_step(3, "升级信仰熔炉 Lv.2（10 信仰）", {"cost": bm.get_upgrade_cost(furnace.instance_id)})
	var c3: int = bm.get_upgrade_cost(furnace.instance_id)
	var w3: int = _wait_faith(c3)
	var ok3: bool = gs.request_upgrade(furnace.instance_id)
	_ui_ops += 1
	if not ok3:
		_blocker("熔炉升级失败 reason=" + bm.get_upgrade_block_reason(furnace.instance_id))
	_end_step({"result": "ok" if ok3 else "blocked", "detail": "wait_ticks=%d cost=%d level=%d production/tick=%d" % [w3, c3, furnace.level, gs.get_faith_per_tick()]})

	# ---- 4 建造诸天观测台 ----
	var cost4: int = _building_cost("observatory")
	_begin_step(4, "建造诸天观测台（%d 信仰）" % cost4)
	var w4: int = _wait_faith(cost4)
	_open_panel("open_observatory")
	var ok4: bool = gs.request_build("observatory")
	_ui_ops += 1
	if not ok4:
		_blocker("观测台建造失败：" + str(bm.get_build_block_reason("observatory") if bm.has_method("get_build_block_reason") else ""))
	_end_step({"result": "ok" if ok4 else "blocked", "detail": "wait_ticks=%d faith=%d observatory=%s" % [w4, gs.faith, str(bm.get_instance_by_building_id("observatory") != null)]})

	# ---- 5 探索第一世界 ----
	_begin_step(5, "探索第一候选世界", {"explore_cost": wm.get_exploration_cost()})
	_open_panel("open_observatory")
	var cost5: int = wm.get_exploration_cost()
	var w5: int = _wait_faith(cost5)
	var faith_before5: int = gs.faith
	var r5: Dictionary = gs.request_explore_world()
	_ui_ops += 1
	var w1: WorldInstance = r5.get("world", null)
	var ok5: bool = bool(r5.get("ok", false)) and w1 != null
	if not ok5:
		_blocker("首次探索失败：" + str(r5.get("reason", "")))
	_end_step({"result": "ok" if ok5 else "blocked", "detail": "wait_ticks=%d cost=%d spent=%d world=%s template=%s stars=%s" % [w5, cost5, faith_before5 - gs.faith, w1.name if w1 != null else "无", str(w1.template_id) if w1 != null else "", str(w1.stars) if w1 != null else ""]})

	# ---- 6 接受候选世界 ----
	_begin_step(6, "接受候选世界建立连接")
	var ok6: bool = false
	if w1 != null:
		ok6 = gs.request_accept_candidate(w1.world_id)
		_ui_ops += 1
	if not ok6:
		_blocker("接受候选失败，原因：未建投射门或容量不足")
	_end_step({"result": "ok" if ok6 else "blocked", "detail": "connected=%d capacity=%d（此时投射门未建，容量 0，需先建投射门才能接受——观察玩家流程顺序）" % [wm.get_connected_count(), bm.get_world_capacity()]})

	# ---- 7 建造诸天投射门（若上一步失败，则先建门再接受） ----
	var cost7: int = _building_cost("projection_gate")
	_begin_step(7, "建造诸天投射门（%d 信仰）并连接世界" % cost7)
	var w7: int = _wait_faith(cost7)
	_open_panel("open_gate")
	var ok7: bool = gs.request_build("projection_gate")
	_ui_ops += 1
	if ok7 and w1 != null and not w1.is_connected_world():
		ok7 = gs.request_accept_candidate(w1.world_id)
		_ui_ops += 1
	if not ok7:
		_blocker("投射门建造或连接失败")
	_end_step({"result": "ok" if ok7 else "blocked", "detail": "wait_ticks=%d gate=%s connected=%d capacity=%d" % [w7, str(bm.get_instance_by_building_id("projection_gate") != null), wm.get_connected_count(), bm.get_world_capacity()]})

	# ---- 8 建造系统研究院 ----
	var cost8: int = _building_cost("system_lab")
	_begin_step(8, "建造系统研究院（%d 信仰）" % cost8)
	var w8: int = _wait_faith(cost8)
	_open_panel("open_lab")
	var ok8: bool = gs.request_build("system_lab")
	_ui_ops += 1
	if not ok8:
		_blocker("研究院建造失败")
	_end_step({"result": "ok" if ok8 else "blocked", "detail": "wait_ticks=%d lab=%s" % [w8, str(bm.get_instance_by_building_id("system_lab") != null)]})

	# ---- 9 研发签到系统 ----
	var cost9: int = sysm.get_research_cost("checkin_system")
	_begin_step(9, "研发签到系统（%d 信仰）" % cost9)
	var w9: int = _wait_faith(cost9)
	_open_panel("open_lab")
	var ok9: bool = gs.request_start_research("checkin_system")
	_ui_ops += 1
	var research_ticks: int = 0
	if ok9:
		for i in range(200):
			if sysm.has_researched_type("checkin_system"):
				break
			_tick()
			research_ticks += 1
	ok9 = ok9 and sysm.has_researched_type("checkin_system")
	var sys_inst: SystemInstance = _find_researched("checkin_system")
	if not ok9:
		_blocker("研发签到系统失败")
	_end_step({"result": "ok" if ok9 else "blocked", "detail": "wait_ticks=%d research_ticks=%d system=%s affixes=%s" % [w9, research_ticks, sys_inst.system_id if sys_inst != null else "无", str(sys_inst.affixes) if sys_inst != null else "[]"]})

	# ---- 10 选择宿主并投放系统 ----
	var cost10: int = sysm.get_deploy_cost()
	_begin_step(10, "选择候选宿主并投放签到系统（%d 信仰）" % cost10)
	var w10: int = _wait_faith(cost10)
	var host1: CharacterInstance = _host_of(w1)
	var ok10: bool = false
	if sys_inst != null and w1 != null and host1 != null:
		_open_panel("open_gate")
		ok10 = gs.request_deploy_system(sys_inst.system_id, w1.world_id, host1.character_id)
		_ui_ops += 1
	if ok10 and sys_inst != null:
		var bound_id: String = sys_inst.bound_host_id
		var actual_host: CharacterInstance = w1.get_character(bound_id) if w1 != null and bound_id != "" else null
		if actual_host == null:
			ok10 = false
			_blocker("投放成功后无法取得实际绑定宿主：bound_host_id=%s" % bound_id)
		else:
			host1 = actual_host
	if not ok10:
		_blocker("投放系统失败 host=%s" % (host1.name if host1 != null else "无"))
	_end_step({"result": "ok" if ok10 else "blocked", "detail": "wait_ticks=%d host=%s host_realm=%s host_goals=%d quests=%d" % [w10, host1.name if host1 != null else "无", str(host1.realm) if host1 != null else "-", host1.long_term_goals.size() if host1 != null else 0, qm.get_quests_for_host(w1.world_id, host1.character_id).size() if host1 != null else 0]})

	# ---- 11 等待宿主自主完成首次任务/首次信仰回流 ----
	_begin_step(11, "等待宿主自主行动完成首次任务并首次信仰回流")
	var used11: int = _wait_until_manual("first_faith_return", 200)
	var ok11: bool = gs.first_faith_return_done
	if not ok11:
		_blocker("等待 200 tick 后首次信仰回流未完成；host alive=%s action=%s checkin=%s realm=%s quests=%s" % [str(host1.alive) if host1 != null else "-", host1.action_state if host1 != null else "-", str(host1.checkin_total) if host1 != null else "-", str(host1.realm) if host1 != null else "-", str(qm.get_quests_for_host(w1.world_id, host1.character_id)) if host1 != null and w1 != null else "-"])
	var w_contrib: int = w1.faith_contribution if w1 != null else 0
	_end_step({"result": "ok" if ok11 else "blocked", "detail": "extra_ticks=%d world_time=%d host_realm=%s checkin=%d action=%s faith_contribution=%d quests_done=%d" % [used11, w1.world_time, str(host1.realm) if host1 != null else "-", host1.checkin_total if host1 != null else 0, host1.action_state if host1 != null else "-", w_contrib, qm.get_quests_for_host(w1.world_id, host1.character_id).size() if host1 != null and w1 != null else 0]})

	# ---- 12 升级主神殿 Lv.2 ----
	_begin_step(12, "升级主神殿至 Lv.2（解锁飞升台）")
	var cost12: int = bm.get_upgrade_cost(temple.instance_id)
	var w12: int = _wait_faith(cost12)
	var ok12: bool = gs.request_upgrade(temple.instance_id)
	_ui_ops += 1
	if not ok12:
		_blocker("主神殿升级失败：" + bm.get_upgrade_block_reason(temple.instance_id))
	_end_step({"result": "ok" if ok12 else "blocked", "detail": "wait_ticks=%d cost=%d temple_level=%d reason=%s" % [w12, cost12, temple.level, bm.get_upgrade_block_reason(temple.instance_id)]})

	# ---- 13 建造飞升台 ----
	var cost13: int = _building_cost("ascension_platform")
	_begin_step(13, "建造飞升台（%d 信仰）" % cost13)
	var w13: int = _wait_faith(cost13)
	var ok13: bool = gs.request_build("ascension_platform")
	_ui_ops += 1
	if not ok13:
		_blocker("飞升台建造失败 reason=" + str(bm.get_build_block_reason("ascension_platform") if bm.has_method("get_build_block_reason") else ""))
	_end_step({"result": "ok" if ok13 else "blocked", "detail": "wait_ticks=%d platform=%s quota=unlimited" % [w13, str(bm.get_instance_by_building_id("ascension_platform") != null)]})

	# ---- 14 培养宿主达到飞升资格 ----
	_begin_step(14, "等待宿主自主修炼至本界最高境界圆满并达成替代目标")
	_open_panel("open_ascension_platform")
	var used14: int = 0
	var elig14: Dictionary = {}
	if host1 != null:
		for i in range(MAX_TICKS_PER_WAIT):
			elig14 = asc.evaluate_host(w1.world_id, host1.character_id)
			if bool(elig14.get("eligible", false)):
				break
			if not host1.alive:
				break
			_tick()
			used14 += 1
	var ok14: bool = bool(elig14.get("eligible", false))
	if not ok14:
		_blocker("5000 tick 内未达成飞升资格：host alive=%s realm=%s/%s progress=%s/%s fallen=%s reasons=%s" % [str(host1.alive) if host1 != null else "-", str(host1.realm) if host1 != null else "-", str(w1.get_realm_limit()) if w1 != null else "-", str(host1.cultivation_progress) if host1 != null else "-", str(StarConfig.get_realm_required_progress(host1.realm)) if host1 != null else "-", str(host1.demon_fallen) if host1 != null else "-", str(elig14.get("reasons", []))])
	_end_step({"result": "ok" if ok14 else "blocked", "detail": "extra_ticks=%d world_time=%d world_stars=%d realm=%s/%s progress=%s breakthroughs=%d reputation=%d checks=%s" % [used14, w1.world_time, w1.stars, str(host1.realm) if host1 != null else "-", str(w1.get_realm_limit()), str(host1.cultivation_progress) if host1 != null else "-", host1.breakthrough_count if host1 != null else 0, host1.reputation if host1 != null else 0, str(elig14.get("checks", {}))]})

	# ---- 15 发出飞升邀请（可能多次/暂缓/婉拒） ----
	_begin_step(15, "在飞升台向合格宿主发出接引邀请（宿主自主决定）")
	var invite_res: Dictionary = {"ok": false, "invites": 0, "log": []}
	if ok14 and host1 != null:
		invite_res = _send_invite_until_accepted(w1.world_id, host1.character_id, 16)
	_open_panel("open_ascension_platform")
	var ok15: bool = bool(invite_res.get("ok", false))
	if not ok15:
		_blocker("多次邀请后宿主仍未接受：" + str(invite_res.get("log", [])))
	_end_step({"result": "ok" if ok15 else "blocked", "detail": "invites=%d decisions=%s" % [int(invite_res.get("invites", 0)), str((invite_res.get("log", []) as Array).map(func(e): return e.get("decision", e.get("reason", ""))))]})

	# ---- 16 接引飞升 ----
	_begin_step(16, "举行接引仪式完成首位宿主飞升")
	var ok16: bool = false
	var asc1: AscendedCharacter = null
	var asc_detail: String = ""
	if ok15 and host1 != null:
		var cr: Dictionary = asc.confirm_ascension(w1.world_id, host1.character_id)
		_ui_ops += 1
		asc1 = cr.get("ascended", null)
		ok16 = bool(cr.get("ok", false)) and asc1 != null
		asc_detail = "ascended_id=%s rank=%s school=%s stats=%s stories=%d settlement=%s" % [asc1.ascended_id if asc1 != null else "无", asc1.ascension_rank if asc1 != null else "-", asc1.combat_school if asc1 != null else "-", str(asc1.combat_stats) if asc1 != null else "-", asc.get_story_log().size(), str(cr.get("settlement_id", ""))]
		if not ok16:
			_blocker("接引失败：" + str(cr.get("reason", "")))
	if not ok16:
		_blocker("未完成首次飞升")
	_end_step({"result": "ok" if ok16 else "blocked", "detail": asc_detail})

	# ---- 17 查看飞升者名录/档案/纪事/世界层 ----
	_begin_step(17, "查看飞升者名录、档案、飞升纪事与主世界飞升者层")
	_open_panel("open_ascended_list")
	_open_panel("open_ascension_story")
	if asc1 != null:
		_open_panel("open_ascended_profile")
	_ui_ops += 1
	var ritual_ok: bool = main.get_node_or_null("UI/AscensionRitual") != null
	var overlay_ok: bool = main.get_node_or_null("World/AscendedOverlay") != null
	var equip_owned: bool = EquipmentManager.has_any_owned()
	var inst_list: Array = EquipmentManager.get_all_instances()
	_end_step({"result": "ok" if asc1 != null else "partial", "detail": "ascended=%d stories=%d ritual_layer=%s overlay_layer=%s first_equipment_owned=%s instances=%s" % [asc.get_all_ascended().size(), asc.get_story_log().size(), str(ritual_ok), str(overlay_ok), str(equip_owned), str(inst_list.map(func(x): return "%s@%s" % [x.get("definition_id", ""), x.get("location", "")]))]})

	# ---- 18 建造神庭宝库 ----
	var cost18: int = _building_cost("celestial_treasury")
	_begin_step(18, "建造神庭宝库（%d 信仰）" % cost18)
	var w18: int = _wait_faith(cost18)
	var ok18: bool = gs.request_build("celestial_treasury")
	_ui_ops += 1
	if not ok18:
		_blocker("宝库建造失败")
	else:
		_open_panel("open_celestial_treasury")
	_end_step({"result": "ok" if ok18 else "blocked", "detail": "wait_ticks=%d treasury=%s" % [w18, str(bm.get_instance_by_building_id("celestial_treasury") != null)]})

	# ---- 19 首件超品道具（飞升赠礼）/ 装备 ----
	_begin_step(19, "查看/装备首件超品道具（宝库归属）")
	var equip_before: int = EquipmentManager.get_all_instances().size()
	var er: Dictionary = {}
	var first_inst_id: String = ""
	for inst in EquipmentManager.get_all_instances():
		if str(inst.get("location", "")) == "treasury":
			first_inst_id = str(inst.get("instance_id", ""))
			break
	if first_inst_id != "" and asc1 != null:
		_ui_ops += 1
		er = EquipmentManager.equip(first_inst_id, asc1.ascended_id)
	_open_panel("open_celestial_treasury")
	_end_step({"result": "ok" if equip_before > 0 else "blocked", "detail": "instances=%d equip_result=%s source=%s" % [equip_before, str(er), str(EquipmentManager.get_instance(first_inst_id).get("acquisition_source", "")) if first_inst_id != "" else "无"]})
	if equip_before == 0:
		_blocker("飞升后未自动获得任何超品道具")

	# ---- 20 建造神庭演武场 ----
	var cost20: int = _building_cost("training_arena")
	_begin_step(20, "建造神庭演武场（%d 信仰）" % cost20)
	var w20: int = _wait_faith(cost20)
	var ok20: bool = gs.request_build("training_arena")
	_ui_ops += 1
	if not ok20:
		_blocker("演武场建造失败")
	_end_step({"result": "ok" if ok20 else "blocked", "detail": "wait_ticks=%d arena=%s" % [w20, str(bm.get_instance_by_building_id("training_arena") != null)]})

	# ---- 21 编队 ----
	_begin_step(21, "在演武场将飞升者编入前卫并选择阵型")
	var form_res: Dictionary = {}
	if asc1 != null:
		_open_panel("open_training_arena")
		form_res = asc.set_formation("balanced", {"front": asc1.ascended_id})
		_ui_ops += 1
	var ok21: bool = not asc.get_formation_members().is_empty()
	if not ok21:
		_blocker("编队失败：" + str(form_res))
	_end_step({"result": "ok" if ok21 else "blocked", "detail": "members=%d preset=%s effects=%s" % [asc.get_formation_members().size(), str(asc.get_formation().get("preset", "")), str(asc.get_formation_effects())]})

	# ---- 22 演武场只读模拟战 ----
	_begin_step(22, "在演武场进行只读模拟战")
	_open_panel("open_training_arena")
	var arena_res: Dictionary = asc.simulate_arena_battle()
	_ui_ops += 1
	var ok22: bool = bool(arena_res.get("ok", false))
	if not ok22:
		_blocker("演武场模拟战失败：" + str(arena_res.get("reason", "unknown")))
	_end_step({"result": "ok" if ok22 else "blocked", "detail": "reports=%d outcome=%s" % [asc.get_arena_reports().size(), str(arena_res.get("report", {}).get("result", {}).get("outcome", "")) if typeof(arena_res.get("report", {})) == TYPE_DICTIONARY else ""]})

	# ---- 23 建造神域结界 ----
	var cost23: int = _building_cost("divine_barrier")
	_begin_step(23, "建造神域结界（%d 信仰）" % cost23)
	var w23: int = _wait_faith(cost23)
	var ok23: bool = gs.request_build("divine_barrier")
	_ui_ops += 1
	if not ok23:
		_blocker("神域结界建造失败")
	_end_step({"result": "ok" if ok23 else "blocked", "detail": "wait_ticks=%d barrier=%s state=%s" % [w23, str(bm.get_instance_by_building_id("divine_barrier") != null), str(inv.get_barrier_state())]})

	# ---- 24 虚空斥候来袭与防守 ----
	_begin_step(24, "备战并观战击退虚空斥候（首次神域防守）")
	_tick()
	var camp24_before: String = inv.get_campaign_state("void_scout")
	var camp24: Dictionary = {}
	if ok23:
		camp24 = _watch_campaign("void_scout", 5)
	var ok24: bool = bool(camp24.get("ok", false))
	_open_panel("open_divine_barrier")
	if not ok24:
		_blocker("虚空斥候防守未通过：state=%s attempts=%s" % [inv.get_campaign_state("void_scout"), str(camp24.get("attempts", []))])
	_end_step({"result": "ok" if ok24 else "blocked", "detail": "state_before=%s state_after=%s attempts=%s" % [camp24_before, inv.get_campaign_state("void_scout"), str(camp24.get("attempts", []))]})

	# ---- 25 培养第二飞升者（升级投射门+探索第二世界） ----
	_begin_step(25, "升级投射门至 Lv.2，探索并连接第二世界")
	var conn2: Dictionary = {}
	var ok25: bool = false
	var w2: WorldInstance = null
	if ok24:
		conn2 = _ensure_connected_world(2)
		ok25 = bool(conn2.get("ok", false))
		w2 = conn2.get("world", null)
	if not ok25:
		_blocker("第二世界连接失败：" + str(conn2.get("reason", "")))
	_end_step({"result": "ok" if ok25 else "blocked", "detail": "connected=%d capacity=%d world=%s stars=%s template=%s" % [wm.get_connected_count(), bm.get_world_capacity(), w2.name if w2 != null else "无", str(w2.stars) if w2 != null else "-", str(w2.template_id) if w2 != null else "-"]})

	# ---- 26 培养第二飞升者 ----
	_begin_step(26, "向第二世界投放系统并培养第二飞升者（自主决定）")
	var host2: CharacterInstance = _host_of(w2)
	var ok26: bool = false
	var ok26_detail: String = ""
	var asc2: AscendedCharacter = null
	if ok25 and host2 != null and sys_inst != null:
		var wf: int = _wait_faith(sysm.get_deploy_cost())
		var dep_ok: bool = gs.request_deploy_system(sys_inst.system_id, w2.world_id, host2.character_id)
		_ui_ops += 1
		if not dep_ok:
			ok26_detail += " deploy=false"
		else:
			# 未持有三生司命盘时由管理器随缘选宿主，后续流程必须跟随实际绑定宿主。
			var actual2: CharacterInstance = w2.get_character(sys_inst.bound_host_id) if sys_inst.bound_host_id != "" else null
			if actual2 == null:
				ok26_detail += " actual_host_missing=%s" % sys_inst.bound_host_id
			else:
				host2 = actual2
				var used26: int = 0
				var elig26: Dictionary = {}
				for i in range(MAX_TICKS_PER_WAIT):
					elig26 = asc.evaluate_host(w2.world_id, host2.character_id)
					if bool(elig26.get("eligible", false)) or not host2.alive:
						break
					_tick()
					used26 += 1
				ok26_detail += " host=%s wait_faith=%d wait_eligible_ticks=%d eligible=%s realm=%s progress=%s" % [host2.character_id, wf, used26, str(elig26.get("eligible", false)), str(host2.realm), str(host2.cultivation_progress)]
				if bool(elig26.get("eligible", false)):
					var invr: Dictionary = _send_invite_until_accepted(w2.world_id, host2.character_id, 16)
					ok26_detail += " invites=%d accepted=%s" % [int(invr.get("invites", 0)), str(invr.get("ok", false))]
					if bool(invr.get("ok", false)):
						var cr2: Dictionary = asc.confirm_ascension(w2.world_id, host2.character_id)
						_ui_ops += 1
						asc2 = cr2.get("ascended", null)
						ok26 = bool(cr2.get("ok", false)) and asc2 != null
	if not ok26:
		_blocker("第二飞升者未成功：" + ok26_detail + " host_realm=%s/%s alive=%s" % [str(host2.realm) if host2 != null else "-", str(w2.get_realm_limit()) if w2 != null else "-", str(host2.alive) if host2 != null else "-"])
	_end_step({"result": "ok" if ok26 else "blocked", "detail": "ascended=%d%s" % [asc.get_all_ascended().size(), ok26_detail]})

	# ---- 27 培养第三飞升者 ----
	_begin_step(27, "升级投射门至 Lv.3，探索并培养第三飞升者")
	var conn3: Dictionary = {}
	var ok27: bool = false
	var world3: WorldInstance = null
	var asc3: AscendedCharacter = null
	var ok27_detail: String = ""
	if ok26:
		conn3 = _ensure_connected_world(3)
		if bool(conn3.get("ok", false)):
			world3 = conn3.get("world", null)
			# 失联系统保留原绑定。在已完成飞升的世界用新系统继续，不复活或修改人物。
			var next_system := sys_inst
			for target in [world3, w1, w2]:
				if next_system == null or target == null:
					break
				if next_system.is_lost_contact():
					if sysm.host_pool(target).is_empty() or target.focus_host() != null:
						continue
					_wait_faith(sysm.get_research_cost("checkin_system"))
					_ui_ops += 1
					if not gs.request_start_research("checkin_system"):
						ok27_detail += " research_failed"
						break
					next_system = sysm.get_researching_system()
					for i in range(MAX_TICKS_PER_WAIT):
						if next_system.is_researched():
							break
						_tick()
				var pool: Array = sysm.host_pool(target)
				_wait_faith(sysm.get_deploy_cost())
				_ui_ops += 1
				if pool.is_empty() or not gs.request_deploy_system(next_system.system_id, target.world_id, pool[0]):
					ok27_detail += " deploy_failed"
					break
				var actual: CharacterInstance = target.get_character(next_system.bound_host_id)
				if actual == null:
					ok27_detail += " actual_host_missing"
					break
				var started := _tick_total
				for i in range(MAX_TICKS_PER_WAIT):
					if not actual.alive:
						break
					if asc.evaluate_host(target.world_id, actual.character_id).get("eligible", false):
						var invite := _send_invite_until_accepted(target.world_id, actual.character_id, 16)
						if invite.get("ok", false):
							var result: Dictionary = asc.confirm_ascension(target.world_id, actual.character_id)
							_ui_ops += 1
							asc3 = result.get("ascended", null)
							ok27 = result.get("ok", false) and asc3 != null
						break
					_tick()
				ok27_detail += " world=%s host=%s ticks=%d alive=%s realm=%d lost=%s" % [
					target.world_id, actual.character_id, _tick_total - started, actual.alive, actual.realm, next_system.is_lost_contact()]
				if ok27 or not next_system.is_lost_contact():
					break
		else:
			ok27_detail = " connect3_failed=" + str(conn3.get("reason", ""))
	if not ok27:
		_blocker("第三飞升者未成功：" + ok27_detail)
	# 满员 3 人编队
	if asc.get_all_ascended().size() >= 3:
		_open_panel("open_training_arena")
		var a_list: Array = asc.get_all_ascended()
		var f3: Dictionary = asc.set_formation("balanced", {"front": a_list[0].ascended_id, "mid": a_list[1].ascended_id, "rear": a_list[2].ascended_id})
		_ui_ops += 1
		ok27_detail += " formation=" + str(f3.get("ok", false)) + "/" + str(asc.get_formation_members().size())
	_end_step({"result": "ok" if ok27 else "blocked", "detail": "ascended=%d connected=%d%s" % [asc.get_all_ascended().size(), wm.get_connected_count(), ok27_detail]})

	# ---- 28 黑潮来袭 ----
	_begin_step(28, "备战并观战击退黑潮来袭（第二次神域防守）")
	_tick()
	var camp28_before: String = inv.get_campaign_state("black_tide")
	var camp28: Dictionary = {}
	var ok28: bool = false
	if asc.get_all_ascended().size() >= 3:
		camp28 = _watch_campaign("black_tide", 6)
		ok28 = bool(camp28.get("ok", false))
	else:
		_blocker("飞升者不足 3 人（%d），黑潮来袭 3A 配置被卡" % asc.get_all_ascended().size())
	if not ok28:
		_blocker("黑潮来袭未通过：state=%s attempts=%s" % [inv.get_campaign_state("black_tide"), str(camp28.get("attempts", []))])
	_end_step({"result": "ok" if ok28 else "blocked", "detail": "state_before=%s state_after=%s attempts=%s" % [camp28_before, inv.get_campaign_state("black_tide"), str(camp28.get("attempts", []))]})

	# ---- 29 天魔统领来袭 ----
	_begin_step(29, "备战并观战击退天魔统领（终局防守/故人归来）")
	_tick()
	var camp29_before: String = inv.get_campaign_state("demon_overlord")
	var camp29: Dictionary = {}
	var ok29: bool = false
	if ok28:
		camp29 = _watch_campaign("demon_overlord", 6)
		ok29 = bool(camp29.get("ok", false))
	if not ok29:
		_blocker("天魔统领未通过：state=%s attempts=%s" % [inv.get_campaign_state("demon_overlord"), str(camp29.get("attempts", []))])
	var completed29: bool = ok29 and ml.is_step_completed("defeat_demon_overlord")
	_end_step({"result": "ok" if completed29 else "blocked", "detail": "state_before=%s state_after=%s attempts=%s mainline=%d/23" % [camp29_before, inv.get_campaign_state("demon_overlord"), str(camp29.get("attempts", [])), ml.get_completed_count()]})

	# ---- 30 存档/读档验证 ----
	_begin_step(30, "保存、新游戏、读档验证全部进度")
	var save_ok: bool = sm.save_game()
	var save_bytes: int = -1
	if save_ok and FileAccess.file_exists(SAVE_PATH):
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
		if f != null:
			save_bytes = f.get_length()
			f.close()
	var snap_ml: int = ml.get_completed_count()
	var snap_asc: int = asc.get_all_ascended().size()
	var snap_worlds: int = wm.get_connected_count()
	var snap_faith: int = gs.faith
	var snap_equip: int = EquipmentManager.get_all_instances().size()
	sm.new_game()
	await process_frame
	var load_ok: bool = sm.load_game()
	var restored_ok: bool = load_ok and ml.get_completed_count() == snap_ml and asc.get_all_ascended().size() == snap_asc and wm.get_connected_count() == snap_worlds and gs.faith == snap_faith and EquipmentManager.get_all_instances().size() == snap_equip
	_completed = ml.get_completed_count() >= 23
	_end_step({"result": "ok" if restored_ok else "blocked", "detail": "save_ok=%s bytes=%d load_ok=%s restored=%s mainline=%d/23 ascended=%d worlds=%d faith=%d equipment=%d" % [str(save_ok), save_bytes, str(load_ok), str(restored_ok), ml.get_completed_count(), asc.get_all_ascended().size(), wm.get_connected_count(), gs.faith, EquipmentManager.get_all_instances().size()]})
	if not restored_ok:
		_blocker("存档/读档后状态未完整恢复")

	# ---- 汇总输出 ----
	var total_ticks: int = _tick_total
	var world_times: Dictionary = {}
	for w in wm.get_connected_worlds():
		world_times[w.world_id] = {"name": w.name, "stars": w.stars, "template": w.template_id, "world_time": w.world_time, "world_state": str(w.world_flags.get("world_state", "")), "faith_contribution": w.faith_contribution, "characters_alive": _count_alive(w)}
	var report: Dictionary = {
		"audit": "MVP 0.9 正常玩家流程可玩性验收",
		"version": "0.9.0-audit",
		"run_utc": Time.get_datetime_string_from_system(true),
		"engine": Engine.get_version_info().get("string", "?"),
		"save_path": SAVE_PATH,
		"mode": "正常玩家操作 + 4×速真实 tick（TickManager._physics_process(dt=tick_interval/4)，每 tick 真实时间 0.5s@4x / 2.0s@1x）；无任何 add_faith/直接设境界/强制飞升/强行加装备",
		"total_ticks": total_ticks,
		"real_seconds_4x": _real_seconds_for_ticks(total_ticks, 4),
		"real_seconds_1x": _real_seconds_for_ticks(total_ticks, 1),
		"cpu_ms_total": _now_ms() - _wall_start,
		"ui_ops": _ui_ops,
		"steps": _steps,
		"blockers": _blockers,
		"events": _events,
		"notes": _notes,
		"final": {
			"completed_30_steps": restored_ok, "mainline_completed": snap_ml, "mainline_total": 23,
			"ascended": snap_asc, "connected_worlds": snap_worlds, "faith": snap_faith, "equipment_instances": snap_equip,
			"save_bytes": save_bytes,
			"campaigns": {"void_scout": inv.get_campaign_state("void_scout"), "black_tide": inv.get_campaign_state("black_tide"), "demon_overlord": inv.get_campaign_state("demon_overlord")},
			"worlds": world_times,
			"ascended_names": asc.get_all_ascended().map(func(a): return {"name": a.name, "rank": a.ascension_rank, "school": a.combat_school, "origin_world": a.origin_world_id, "stories": a.ascension_tick}),
			"mainline_steps": ml.get_steps(),
			"invasion_logs": inv.get_logs().size(),
			"ascension_story_log": asc.get_story_log().size(),
		},
		"normal_player_30_steps": _completed,
	}
	var fout: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if fout != null:
		fout.store_string(JSON.stringify(report, "  "))
		fout.close()
	print("[audit09 play] DONE ticks=%d real_time_4x=%.1fs mainline=%d/23 ascended=%d blockers=%d completed=%s -> %s" % [total_ticks, _real_seconds_for_ticks(total_ticks, 4), snap_ml, snap_asc, _blockers.size(), str(_completed), OUT_PATH])
	# 流程未完成必须返回非零，避免旧的 0 退出码掩盖夹具阻塞。
	quit(0 if restored_ok and _completed else 1)

func _count_alive(w: WorldInstance) -> int:
	var n: int = 0
	for c in w.characters:
		if c is CharacterInstance and c.alive:
			n += 1
	return n

func _wait_until_manual(cond_name: String, max_ticks: int) -> int:
	var used: int = 0
	while used < max_ticks:
		if cond_name == "first_faith_return" and gs.first_faith_return_done:
			break
		_tick()
		used += 1
	return used
