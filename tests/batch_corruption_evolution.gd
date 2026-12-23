extends SceneTree
## MVP 0.7 污染世界演化批量统计（100 个真实污染世界，真实 WorldSimulation + CorruptionManager 演化）。
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/batch_corruption_evolution.gd --fixed-fps 60 -- --count 100 --days 180 --seed 20261223 --out tests/polluted_world_evolution_stats.json
## 说明：全部世界由真实 WorldGenerator 生成并注册到 WorldManager，按世界逐日推进真实模拟；
## 统计成功净化/暂时封印/撤离/世界崩溃/宿主死亡/宿主堕魔等真实结局比例，不写死任何结果。

const TEMPLATES := ["qingyun_world", "cangxuan_world", "chiyuan_world"]

func _initialize() -> void:
	await _run()

func _run() -> void:
	var count: int = 100
	var days: int = 180
	var base_seed: int = 20261223
	var out_path: String = "res://tests/polluted_world_evolution_stats.json"
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--count" and i + 1 < args.size():
			count = maxi(1, int(args[i + 1]))
		elif args[i] == "--days" and i + 1 < args.size():
			days = maxi(1, int(args[i + 1]))
		elif args[i] == "--seed" and i + 1 < args.size():
			base_seed = int(args[i + 1])
		elif args[i] == "--out" and i + 1 < args.size():
			out_path = str(args[i + 1])
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var gs = main.get_node("GameState")
	var wm = main.get_node("WorldManager")
	var sm = main.get_node("SaveManager")
	var sim = main.get_node("WorldSimulation")
	var ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.new_game()
	gs.add_faith(1000000000)
	gs.mark_first_faith_return()
	wm._connected_worlds.clear()
	wm._candidate_worlds.clear()
	wm._archived_worlds.clear()
	var world_outcomes: Dictionary = {}
	var host_outcomes: Dictionary = {}
	var state_combos: Dictionary = {"corruption": 0, "both": 0}
	var by_stars: Dictionary = {}
	var by_template: Dictionary = {}
	for s in range(1, 6):
		by_stars[str(s)] = {"count": 0, "purified": 0, "sealed": 0, "evacuated": 0, "collapsed": 0, "joint_resistance": 0, "unresolved": 0}
	for tid in TEMPLATES:
		by_template[tid] = {"count": 0, "purified": 0, "sealed": 0, "evacuated": 0, "collapsed": 0, "joint_resistance": 0, "unresolved": 0}
	var records: Array = []
	var t0: int = Time.get_ticks_msec()
	var total_final_value: float = 0.0
	var total_response_logs: int = 0
	var total_events: int = 0
	var total_sources_sealed: int = 0
	var total_corrupted_chars_end: int = 0
	var total_ending_days: int = 0
	var ended_count: int = 0
	var total_days_run: int = 0
	for i in range(count):
		var tid: String = TEMPLATES[i % TEMPLATES.size()]
		var def: WorldDefinition = wm.get_definition(tid)
		if def == null:
			def = wm.get_definition(TEMPLATES[0])
		var stars_i: int = (i % 5) + 1
		var is_comp: bool = (i % 2 == 0)
		var seed_i: int = base_seed + i * 7919 + 13
		var wid: String = "evo_%03d" % (i + 1)
		var world: WorldInstance = WorldGenerator.generate(def, seed_i, wid, stars_i, {"competition": is_comp, "corruption": true, "corruption_roll": true, "competitor_count": 2})
		world.connection_state = WorldInstance.CONNECTION_CONNECTED
		world.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
		wm._initialize_world_runtime(world)
		wm._connected_worlds[wid] = world
		var st_init: Dictionary = CorruptionManager.ensure_state(world)
		var init_value: float = float(st_init.get("corruption_value", 0.0))
		var init_sources: int = CorruptionManager.get_all_sources(world).size()
		var init_corrupted_chars: int = int(st_init.get("corrupted_characters", {}).size()) if typeof(st_init.get("corrupted_characters", {})) == TYPE_DICTIONARY else 0
		state_combos["both" if is_comp else "corruption"] = int(state_combos["both" if is_comp else "corruption"]) + 1
		# 逐日真实推进；世界崩溃归档后停止
		var days_run: int = 0
		for d in range(days):
			if wm.get_connected_world(wid) == null:
				break
			var adv: int = sim.advance_world_days(wid, 1)
			if adv <= 0:
				break
			days_run += 1
		total_days_run += days_run
		var st: Dictionary = CorruptionManager.ensure_state(world)
		var wo: String = str(st.get("world_outcome", ""))
		var ho: String = str(st.get("host_outcome", ""))
		var wo_key: String = wo if wo != "" else "unresolved"
		var ho_key: String = ho if ho != "" else "none"
		world_outcomes[wo_key] = int(world_outcomes.get(wo_key, 0)) + 1
		host_outcomes[ho_key] = int(host_outcomes.get(ho_key, 0)) + 1
		var fv: float = float(st.get("corruption_value", 0.0))
		total_final_value += fv
		var rlog: Array = st.get("response_log", []) if typeof(st.get("response_log", [])) == TYPE_ARRAY else []
		total_response_logs += rlog.size()
		total_events += world.event_history.size()
		var active_n: int = CorruptionManager.get_active_sources(world).size()
		var all_n: int = CorruptionManager.get_all_sources(world).size()
		total_sources_sealed += maxi(0, all_n - active_n)
		var cc_end: int = int((st.get("corrupted_characters", {}) as Dictionary).size()) if typeof(st.get("corrupted_characters", {})) == TYPE_DICTIONARY else 0
		total_corrupted_chars_end += cc_end
		var ending_day: int = -1
		var ehist: Array = st.get("endings_history", []) if typeof(st.get("endings_history", [])) == TYPE_ARRAY else []
		for eh in ehist:
			if typeof(eh) == TYPE_DICTIONARY and str(eh.get("type", "")) == "world":
				ending_day = int(eh.get("day", -1))
				break
		if wo_key != "unresolved":
			ended_count += 1
			if ending_day >= 0:
				total_ending_days += ending_day
			if by_stars.has(str(stars_i)):
				by_stars[str(stars_i)][wo_key] = int(by_stars[str(stars_i)].get(wo_key, 0)) + 1
			if by_template.has(tid):
				by_template[tid][wo_key] = int(by_template[tid].get(wo_key, 0)) + 1
		if by_stars.has(str(stars_i)):
			by_stars[str(stars_i)]["count"] = int(by_stars[str(stars_i)]["count"]) + 1
		if by_template.has(tid):
			by_template[tid]["count"] = int(by_template[tid]["count"]) + 1
		records.append({
			"world_id": wid, "seed": seed_i, "template_id": tid, "stars": stars_i, "competition": is_comp,
			"days_run": days_run, "initial_value": init_value, "final_value": fv, "final_stage": int(st.get("corruption_stage", 0)),
			"initial_sources": init_sources, "active_sources_end": active_n, "sealed_sources_end": maxi(0, all_n - active_n),
			"initial_corrupted_chars": init_corrupted_chars, "corrupted_chars_end": cc_end,
			"world_outcome": wo_key, "host_outcome": ho_key, "host_outcome_name": CorruptionManager.host_ending_name(ho),
			"ending_day": ending_day, "response_log_entries": rlog.size(), "events": world.event_history.size(),
			"rescue_interface": (st.get("rescue_interface", {}) as Dictionary).duplicate(true) if typeof(st.get("rescue_interface", {})) == TYPE_DICTIONARY else {},
		})
	stats_finalize(records, world_outcomes, host_outcomes, state_combos, by_stars, by_template, count, days, base_seed, total_final_value, total_response_logs, total_events, total_sources_sealed, total_corrupted_chars_end, ended_count, total_ending_days, total_days_run, t0, out_path)

func stats_finalize(records: Array, world_outcomes: Dictionary, host_outcomes: Dictionary, state_combos: Dictionary, by_stars: Dictionary, by_template: Dictionary, count: int, days: int, base_seed: int, total_final_value: float, total_response_logs: int, total_events: int, total_sources_sealed: int, total_corrupted_chars_end: int, ended_count: int, total_ending_days: int, total_days_run: int, t0: int, out_path: String) -> void:
	var elapsed: int = Time.get_ticks_msec() - t0
	var total: int = maxi(1, int(records.size()))
	var rates: Dictionary = {}
	for k in ["purified", "sealed", "evacuated", "collapsed", "joint_resistance", "unresolved"]:
		rates[k] = float(int(world_outcomes.get(k, 0))) / float(total)
	var host_rates: Dictionary = {}
	for k in ["host_saved", "host_sealed", "host_dead", "host_fallen", "host_polluted", "none"]:
		host_rates[k] = float(int(host_outcomes.get(k, 0))) / float(total)
	var stats: Dictionary = {
		"tool": "batch_corruption_evolution", "worlds": int(records.size()), "days_per_world": days, "seed_base": base_seed,
		"elapsed_ms": elapsed, "avg_days_run": float(total_days_run) / float(total),
		"state_combos": state_combos,
		"world_outcomes": world_outcomes, "world_outcome_rates": rates,
		"host_outcomes": host_outcomes, "host_outcome_rates": host_rates,
		"ended_worlds": ended_count, "avg_ending_day": float(total_ending_days) / maxf(1.0, float(ended_count)),
		"avg_final_corruption": total_final_value / float(total),
		"avg_events_per_world": float(total_events) / float(total),
		"avg_response_log_per_world": float(total_response_logs) / float(total),
		"avg_sources_sealed_per_world": float(total_sources_sealed) / float(total),
		"avg_corrupted_chars_end": float(total_corrupted_chars_end) / float(total),
		"by_stars": by_stars, "by_template": by_template,
		"records": records,
	}
	var abs_out: String = ProjectSettings.globalize_path(out_path) if out_path.begins_with("res://") or out_path.begins_with("user://") else out_path
	var f := FileAccess.open(abs_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(stats, "  "))
		f.close()
	print("===== 污染世界演化统计（%d 世界 × %d 天，真实模拟，用时 %.1fs）=====" % [int(records.size()), days, float(elapsed) / 1000.0])
	print("世界结局：", str(world_outcomes), " ｜ 比例：purified=%.1f%% sealed=%.1f%% evacuated=%.1f%% collapsed=%.1f%% joint=%.1f%% unresolved=%.1f%%" % [
		float(rates["purified"]) * 100.0, float(rates["sealed"]) * 100.0, float(rates["evacuated"]) * 100.0,
		float(rates["collapsed"]) * 100.0, float(rates["joint_resistance"]) * 100.0, float(rates["unresolved"]) * 100.0])
	print("宿主结局：", str(host_outcomes), " ｜ 比例：saved=%.1f%% sealed=%.1f%% dead=%.1f%% fallen=%.1f%% polluted=%.1f%%" % [
		float(host_rates["host_saved"]) * 100.0, float(host_rates["host_sealed"]) * 100.0, float(host_rates["host_dead"]) * 100.0,
		float(host_rates["host_fallen"]) * 100.0, float(host_rates["host_polluted"]) * 100.0])
	print("平均终局污染值 %.2f ｜ 平均事件 %.1f ｜ 平均自主抵抗记录 %.1f ｜ 已封印源 %.1f ｜ 结束世界 %d 平均结束日 %.1f" % [
		total_final_value / float(total), float(total_events) / float(total), float(total_response_logs) / float(total),
		float(total_sources_sealed) / float(total), ended_count, float(total_ending_days) / maxf(1.0, float(ended_count))])
	print("报告已写入：", abs_out)
	quit(0)
