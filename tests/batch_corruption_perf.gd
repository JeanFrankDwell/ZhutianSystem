extends SceneTree
## MVP 0.7 污染对世界模拟性能影响（同一批种子/模板/星级：正常世界 vs 污染世界，真实 WorldSimulation）。
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/batch_corruption_perf.gd --fixed-fps 60 -- --worlds 10 --days 90 --seed 20261223 --out tests/pollution_perf_report.json
## 输出：基线（正常世界）与污染世界各自的模拟耗时、每日耗时、事件数、自主抵抗记录数、终局污染等真实统计。

const TEMPLATES := ["qingyun_world", "cangxuan_world", "chiyuan_world"]

func _initialize() -> void:
	await _run()

func _run() -> void:
	var worlds_n: int = 10
	var days: int = 90
	var npcs: int = 0
	var base_seed: int = 20261223
	var out_path: String = "res://tests/pollution_perf_report.json"
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--worlds" and i + 1 < args.size():
			worlds_n = maxi(1, int(args[i + 1]))
		elif args[i] == "--days" and i + 1 < args.size():
			days = maxi(1, int(args[i + 1]))
		elif args[i] == "--npcs" and i + 1 < args.size():
			npcs = maxi(0, int(args[i + 1]))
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
	var baseline: Dictionary = _run_case("normal_baseline", false, worlds_n, days, npcs, base_seed, wm, sm, sim, gs)
	var polluted: Dictionary = _run_case("corrupted_worlds", true, worlds_n, days, npcs, base_seed, wm, sm, sim, gs)
	var report: Dictionary = {
		"tool": "batch_corruption_perf", "worlds": worlds_n, "days": days, "npcs_per_world": maxi(0, npcs), "seed_base": base_seed,
		"ai_enabled": false, "baseline": baseline, "polluted": polluted,
		"overhead": {
			"sim_ms_ratio": float(polluted["sim_ms"]) / maxf(1.0, float(baseline["sim_ms"])),
			"avg_day_ms_ratio": float(polluted["avg_world_day_ms"]) / maxf(0.001, float(baseline["avg_world_day_ms"])),
			"avg_day_ms_delta": float(polluted["avg_world_day_ms"]) - float(baseline["avg_world_day_ms"]),
			"events_ratio": float(polluted["events_total"]) / maxf(1.0, float(baseline["events_total"])),
		},
	}
	var abs_out: String = ProjectSettings.globalize_path(out_path) if out_path.begins_with("res://") or out_path.begins_with("user://") else out_path
	var f := FileAccess.open(abs_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("===== 污染对世界模拟性能影响（%d 世界 × %d 天，真实模拟）=====" % [worlds_n, days])
	print("基线正常世界：sim=%dms 平均世界日=%.4fms P95 全局tick=%.4fms 事件=%d 自主抵抗=0 终局污染=%.1f" % [int(baseline["sim_ms"]), float(baseline["avg_world_day_ms"]), float(baseline["p95_tick_ms"]), int(baseline["events_total"]), float(baseline["avg_final_corruption"])])
	print("污染世界：sim=%dms 平均世界日=%.4fms P95 全局tick=%.4fms 事件=%d 自主抵抗=%d 终局污染=%.1f 结局=%s" % [int(polluted["sim_ms"]), float(polluted["avg_world_day_ms"]), float(polluted["p95_tick_ms"]), int(polluted["events_total"]), int(polluted["response_log_total"]), float(polluted["avg_final_corruption"]), str(polluted["world_outcomes"])])
	print("污染额外开销：模拟耗时 %.2fx ｜ 平均世界日 +%.4fms（%.2fx）｜ 事件 %.2fx" % [float(report["overhead"]["sim_ms_ratio"]), float(report["overhead"]["avg_day_ms_delta"]), float(report["overhead"]["avg_day_ms_ratio"]), float(report["overhead"]["events_ratio"])])
	print("报告已写入：", abs_out)
	quit(0)

func _run_case(case_name: String, polluted: bool, worlds_n: int, days: int, npcs: int, base_seed: int, wm, sm, sim, gs) -> Dictionary:
	sm.new_game()
	gs.add_faith(1000000000)
	gs.mark_first_faith_return()
	wm._connected_worlds.clear()
	wm._candidate_worlds.clear()
	wm._archived_worlds.clear()
	var worlds: Array[WorldInstance] = []
	var setup_t0: int = Time.get_ticks_msec()
	for i in range(worlds_n):
		var tid: String = TEMPLATES[i % TEMPLATES.size()]
		var def: WorldDefinition = wm.get_definition(tid)
		if def == null:
			def = wm.get_default_definition()
		var is_comp: bool = (i % 2 == 0)
		var stars_i: int = (i % 5) + 1
		var wid: String = "perf_%s_%02d" % [case_name, i + 1]
		var w: WorldInstance = WorldGenerator.generate(def, base_seed + i * 7919 + 13, wid, stars_i, {"competition": is_comp, "corruption": polluted, "corruption_roll": polluted})
		if npcs > w.characters.size():
			var src_list: Array = w.characters.duplicate()
			var base_count: int = src_list.size()
			while w.characters.size() < npcs:
				var idx: int = w.characters.size()
				var src: CharacterInstance = src_list[idx % base_count]
				var cd: Dictionary = src.to_dict()
				cd["character_id"] = "char_%04d" % (idx + 1)
				cd["name"] = "%s%d" % [src.name, idx + 1]
				cd["world_id"] = wid
				var clone_c: CharacterInstance = CharacterInstance.from_dict(cd)
				clone_c.ensure_extended_defaults(0)
				clone_c.birth_was_unset = false
				w.characters.append(clone_c)
		w.connection_state = WorldInstance.CONNECTION_CONNECTED
		w.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
		wm._initialize_world_runtime(w)
		wm._connected_worlds[wid] = w
		worlds.append(w)
	var setup_ms: int = Time.get_ticks_msec() - setup_t0
	var tick_usecs: Array = []
	var sim_t0: int = Time.get_ticks_msec()
	for day_i in range(days):
		var t0: int = Time.get_ticks_usec()
		var advanced: int = 0
		for w in worlds:
			if wm.get_connected_world(w.world_id) == null:
				continue
			if sim.advance_world_days(w.world_id, 1) > 0:
				advanced += 1
		if advanced > 0:
			tick_usecs.append(Time.get_ticks_usec() - t0)
	var sim_ms: int = Time.get_ticks_msec() - sim_t0
	tick_usecs.sort()
	var tick_n: int = tick_usecs.size()
	var avg_tick_ms: float = 0.0
	var p95_tick_ms: float = 0.0
	var sum_u: int = 0
	for tu in tick_usecs:
		sum_u += int(tu)
	if tick_n > 0:
		avg_tick_ms = float(sum_u) / float(tick_n) / 1000.0
		p95_tick_ms = float(tick_usecs[clampi(int(ceil(float(tick_n) * 0.95)) - 1, 0, tick_n - 1)]) / 1000.0
	var events_total: int = 0
	var response_log_total: int = 0
	var final_value_sum: float = 0.0
	var world_outcomes: Dictionary = {}
	var living_total: int = 0
	var chars_total: int = 0
	for w in worlds:
		events_total += w.event_history.size()
		chars_total += w.characters.size()
		for c in w.characters:
			if c is CharacterInstance and c.alive:
				living_total += 1
		var st: Dictionary = CorruptionManager.ensure_state(w)
		final_value_sum += float(st.get("corruption_value", 0.0))
		response_log_total += (st.get("response_log", []) as Array).size() if typeof(st.get("response_log", [])) == TYPE_ARRAY else 0
		var wo: String = str(st.get("world_outcome", ""))
		if wo == "":
			wo = "unresolved"
		world_outcomes[wo] = int(world_outcomes.get(wo, 0)) + 1
	return {
		"case": case_name, "polluted_case": polluted, "worlds": worlds_n, "days": days,
		"setup_ms": setup_ms, "sim_ms": sim_ms, "simulated_ticks": tick_n,
		"avg_tick_ms": avg_tick_ms, "p95_tick_ms": p95_tick_ms,
		"avg_world_day_ms": avg_tick_ms / maxf(1.0, float(maxi(1, worlds_n))),
		"events_total": events_total, "response_log_total": response_log_total,
		"avg_final_corruption": final_value_sum / maxf(1.0, float(maxi(1, worlds_n))),
		"world_outcomes": world_outcomes, "chars_total": chars_total, "living_total": living_total,
		"static_mem_mb": float(OS.get_static_memory_usage()) / 1048576.0,
		"peak_mem_mb": float(OS.get_static_memory_peak_usage()) / 1048576.0,
	}
