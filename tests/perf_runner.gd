extends SceneTree
## MVP 0.5 批量人生模拟性能/压力测试工具（真实主场景 + 真实 WorldSimulation，AI 关闭走规则）。
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/perf_runner.gd
## 可选环境变量：
##   PERF_SCENARIO=all|one|five|stress   默认 all
##   PERF_MAX_SECONDS=<秒>               单个场景模拟时间上限（0=不限制，默认 0）；达到上限会记录已模拟天数并按吞吐估算完整耗时
##   PERF_SAVE=0|1                       是否在场景结束后保存并统计存档大小（默认 1）
##
## 场景：
##   one    : 1 世界 × 20 NPC × 100 年（36500 世界日）
##   five   : 5 世界 × 100 NPC × 10 年（3650 世界日/世界）
##   stress : 10 世界 × 1000 NPC × 10 年（3650 世界日/世界）

var main: Node
var gs: Node
var wm: Node
var sm: Node
var em: Node
var sim: Node
var ai: Node

func _initialize() -> void:
	await _run()

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	gs = main.get_node("GameState")
	wm = main.get_node("WorldManager")
	sm = main.get_node("SaveManager")
	em = main.get_node("EventManager")
	sim = main.get_node("WorldSimulation")
	ai = main.get_node("AIServiceClient")
	sm.save_path = "user://perf_savegame.json"
	ai.debug_handler = Callable()
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	var which: String = OS.get_environment("PERF_SCENARIO")
	if which == "":
		which = "all"
	print("[perf] Godot=%s  scenario=%s  max_seconds=%s  save=%s" % [Engine.get_version_info().get("string", "?"), which, OS.get_environment("PERF_MAX_SECONDS"), OS.get_environment("PERF_SAVE")])
	if which == "all" or which == "one":
		await _run_scenario("one", 1, 20, 100)
	if which == "all" or which == "five":
		await _run_scenario("five", 5, 100, 10)
	if which == "all" or which == "ten":
		await _run_scenario("ten", 10, 100, 10)
	if which == "all" or which == "stress":
		await _run_scenario("stress", 10, 1000, 10)
	print("[perf] done")
	quit(0)

func _make_world(def: WorldDefinition, world_id: String, seed_value: int, target_npcs: int) -> WorldInstance:
	var w: WorldInstance = WorldGenerator.generate(def, seed_value, world_id, 1)
	w.connection_state = WorldInstance.CONNECTION_CONNECTED
	w.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
	var base_count: int = w.characters.size()
	if base_count > 0:
		var src_list: Array = w.characters.duplicate()
		while w.characters.size() < target_npcs:
			var idx: int = w.characters.size()
			var src: CharacterInstance = src_list[idx % base_count]
			var d: Dictionary = src.to_dict()
			d["character_id"] = "char_%04d" % (idx + 1)
			d["name"] = "%s%d" % [src.name, idx + 1]
			d["world_id"] = world_id
			var c: CharacterInstance = CharacterInstance.from_dict(d)
			c.ensure_extended_defaults(0)
			c.birth_was_unset = false
			w.characters.append(c)
	# 重新指派势力成员/关系（只对已有关系做方向化，不生成全量两两关系）
	wm._initialize_world_runtime(w)
	wm._connected_worlds[world_id] = w
	return w

func _run_scenario(scenario_name: String, world_count: int, npc_count: int, years: int) -> void:
	sm.new_game()
	await process_frame
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	wm._connected_worlds.clear()
	var def: WorldDefinition = wm.get_default_definition()
	if def == null:
		print("[perf] ERROR 无法获取世界模板")
		return
	var worlds: Array[WorldInstance] = []
	var setup_t0: int = Time.get_ticks_msec()
	for i in range(world_count):
		var wid: String = "perf_%s_%02d" % [scenario_name, i + 1]
		worlds.append(_make_world(def, wid, 1000 + i * 97, npc_count))
	var setup_ms: int = Time.get_ticks_msec() - setup_t0
	var days_total: int = years * 365
	var max_seconds: int = int(OS.get_environment("PERF_MAX_SECONDS")) if OS.get_environment("PERF_MAX_SECONDS").is_valid_int() else 0
	var sim_t0: int = Time.get_ticks_msec()
	var simulated_days_total: int = 0
	var capped: bool = false
	# 按“全局 tick”推进：每个全局 tick 让所有已连接世界各推进 1 世界日（与 WorldSimulation.on_main_tick 一致）
	# 记录每次全局 tick 耗时，用于平均值 / P95 / 最大值统计。
	var tick_usecs: Array = []
	for day_index in range(days_total):
		if max_seconds > 0 and (Time.get_ticks_msec() - sim_t0) >= max_seconds * 1000:
			capped = true
			break
		var tick_t0: int = Time.get_ticks_usec()
		var advanced_this_tick: int = 0
		for world in worlds:
			var simulated: int = sim.advance_world_days(world.world_id, 1)
			if simulated > 0:
				advanced_this_tick += 1
				simulated_days_total += 1
		var tick_usec: int = Time.get_ticks_usec() - tick_t0
		if advanced_this_tick == worlds.size():
			tick_usecs.append(tick_usec)
		if advanced_this_tick == 0:
			break
	var sim_ms: int = Time.get_ticks_msec() - sim_t0
	# 汇总统计
	var events: int = 0
	var decisions: int = 0
	var pending: int = 0
	var living: int = 0
	var total_chars: int = 0
	var important_memories: int = 0
	var realm_sum: int = 0
	var breakthrough_sum: int = 0
	var total_relations: int = 0
	for w in worlds:
		events += w.event_history.size()
		decisions += w.decisions.size()
		for did in w.decisions:
			var d = w.decisions[did]
			if typeof(d) == TYPE_DICTIONARY and str(d.get("state", "")) == "pending":
				pending += 1
		for c in w.characters:
			if c is CharacterInstance:
				total_chars += 1
				if c.alive:
					living += 1
				important_memories += c.important_memories.size()
				realm_sum += int(c.realm)
				breakthrough_sum += int(c.breakthrough_count)
				total_relations += c.relations.size()
	var avg_realm: float = float(realm_sum) / maxf(1.0, float(total_chars))
	# 全局 tick 耗时统计（毫秒）
	tick_usecs.sort()
	var tick_count: int = tick_usecs.size()
	var avg_tick_ms: float = 0.0
	var p95_tick_ms: float = 0.0
	var max_tick_ms: float = 0.0
	var sum_tick_usec: int = 0
	for tu in tick_usecs:
		sum_tick_usec += int(tu)
	if tick_count > 0:
		avg_tick_ms = float(sum_tick_usec) / float(tick_count) / 1000.0
		var p95_idx: int = clampi(int(ceil(float(tick_count) * 0.95)) - 1, 0, tick_count - 1)
		p95_tick_ms = float(tick_usecs[p95_idx]) / 1000.0
		max_tick_ms = float(tick_usecs[tick_count - 1]) / 1000.0
	var avg_world_day_ms: float = avg_tick_ms / maxf(1.0, float(worlds.size()))
	var ai_status: Dictionary = ai.get_status()
	var ai_requests: int = int(ai_status.get("stats", {}).get("total_requests", 0)) if typeof(ai_status.get("stats", {})) == TYPE_DICTIONARY else 0
	var save_bytes: int = -1
	var save_ms: int = 0
	var do_save: bool = OS.get_environment("PERF_SAVE") != "0"
	if do_save:
		var save_t0: int = Time.get_ticks_msec()
		var saved: bool = sm.save_game()
		save_ms = Time.get_ticks_msec() - save_t0
		if saved and FileAccess.file_exists(sm.save_path):
			var f: FileAccess = FileAccess.open(sm.save_path, FileAccess.READ)
			if f != null:
				save_bytes = f.get_length()
				f.close()
		for suffix in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(sm.save_path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(sm.save_path + suffix))
	var full_days: int = world_count * days_total
	var speed_days_per_sec: float = float(simulated_days_total) / maxf(0.001, float(sim_ms) / 1000.0)
	var est_full_ms: int = -1
	if capped and simulated_days_total > 0:
		est_full_ms = int(float(full_days) / maxf(0.001, speed_days_per_sec) * 1000.0)
	print("[perf] RESULT scenario=%s worlds=%d npc_per_world=%d years=%d days_per_world=%d setup_ms=%d sim_ms=%d simulated_days=%d/%d capped=%s speed_world_days_per_sec=%.2f global_ticks=%d avg_global_tick_ms=%.4f p95_tick_ms=%.4f max_tick_ms=%.4f avg_world_day_ms=%.4f events_retained=%d decisions=%d pending_decisions=%d living=%d/%d deaths=%d avg_realm=%.3f breakthroughs=%d total_relations=%d important_memories=%d ai_requests=%d save_bytes=%d save_ms=%d static_mem_mb=%.1f peak_mem_mb=%.1f est_full_ms=%d" % [
		scenario_name, world_count, npc_count, years, days_total, setup_ms, sim_ms,
		simulated_days_total, full_days, str(capped), speed_days_per_sec,
		tick_count, avg_tick_ms, p95_tick_ms, max_tick_ms, avg_world_day_ms,
		events, decisions, pending, living, total_chars, total_chars - living, avg_realm, breakthrough_sum, total_relations, important_memories, ai_requests,
		save_bytes, save_ms,
		float(OS.get_static_memory_usage()) / 1048576.0, float(OS.get_static_memory_peak_usage()) / 1048576.0, est_full_ms,
	])
