extends SceneTree
## MVP 0.5.1 性能分析脚本（真实主场景 + 真实 WorldSimulation，可开关计数器）。
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/profile_runner.gd
## 可选环境变量：
##   PROFILE_WORLDS=1  PROFILE_NPC=100  PROFILE_DAYS=360  PROFILE_WARMUP=30

var main: Node

func _initialize() -> void:
	await _run()

func _run() -> void:
	var worlds_n: int = _env_int("PROFILE_WORLDS", 1)
	var npc_n: int = _env_int("PROFILE_NPC", 100)
	var days: int = _env_int("PROFILE_DAYS", 360)
	var warmup: int = _env_int("PROFILE_WARMUP", 30)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var wm: Node = main.get_node("WorldManager")
	var sm: Node = main.get_node("SaveManager")
	var sim: Node = main.get_node("WorldSimulation")
	var ai: Node = main.get_node("AIServiceClient")
	sm.save_path = "user://profile_savegame.json"
	ai.debug_handler = Callable()
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.new_game()
	wm._connected_worlds.clear()
	var def: WorldDefinition = wm.get_default_definition()
	var worlds: Array[WorldInstance] = []
	var t0: int = Time.get_ticks_usec()
	for i in range(worlds_n):
		var wid: String = "profile_%02d" % (i + 1)
		var w: WorldInstance = WorldGenerator.generate(def, 1000 + i * 97, wid, 1)
		w.connection_state = WorldInstance.CONNECTION_CONNECTED
		w.interaction_mode = WorldInstance.INTERACTION_INTERACTIVE
		if npc_n > w.characters.size():
			var base: Array = w.characters.duplicate()
			while w.characters.size() < npc_n:
				var idx: int = w.characters.size()
				var src: CharacterInstance = base[idx % base.size()]
				var d: Dictionary = src.to_dict()
				d["character_id"] = "char_%04d" % (idx + 1)
				d["name"] = "%s%d" % [src.name, idx + 1]
				d["world_id"] = wid
				var c: CharacterInstance = CharacterInstance.from_dict(d)
				c.ensure_extended_defaults(0)
				c.birth_was_unset = false
				w.characters.append(c)
		wm._initialize_world_runtime(w)
		wm._connected_worlds[wid] = w
		worlds.append(w)
	var init_ms: int = int((Time.get_ticks_usec() - t0) / 1000)
	print("[profile] setup worlds=%d npc=%d days=%d init_ms=%d index_valid=%s" % [worlds_n, npc_n, days, init_ms, str(worlds[0].validate_indices())])
	if warmup > 0:
		for w in worlds:
			sim.advance_world_days(w.world_id, warmup)
	sim.profile_enabled = true
	sim.reset_profile()
	for w in worlds:
		w.profile_counters_enabled = true
		w.profile_counters.clear()
	var sim_t0: int = Time.get_ticks_usec()
	for w in worlds:
		sim.advance_world_days(w.world_id, days)
	var total_usec: int = Time.get_ticks_usec() - sim_t0
	print("[profile] simulated %d world-days in %.1f ms  (%.2f world-days/s)" % [worlds_n * days, float(total_usec) / 1000.0, float(worlds_n * days) / maxf(0.001, float(total_usec) / 1000000.0)])
	var tot_short := 0
	var tot_long := 0
	var tot_memids := 0
	var tot_hist := 0
	var tot_rel := 0
	var tot_chars := 0
	for w in worlds:
		for c in w.characters:
			if c is CharacterInstance:
				tot_chars += 1
				tot_short += c.short_term_goals.size()
				tot_long += c.long_term_goals.size()
				tot_memids += c.memory_ids.size()
				tot_hist += c.personal_history.size()
				tot_rel += c.relations.size()
	if tot_chars > 0:
		print("[profile] char avg: short_goals=%.1f long_goals=%.1f memory_ids=%.1f personal_history=%.1f relations=%.1f" % [float(tot_short) / tot_chars, float(tot_long) / tot_chars, float(tot_memids) / tot_chars, float(tot_hist) / tot_chars, float(tot_rel) / tot_chars])
	var sections: Array = []
	for k in sim.profile_stats:
		sections.append([str(k), int(sim.profile_stats[k])])
	sections.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	var total_sections: int = 0
	for s in sections:
		total_sections += int(s[1])
	print("[profile] --- section timings (sum of sections may exceed total due to nesting) ---")
	for s in sections:
		print("[profile]   %-24s %10.1f ms  %5.1f%% of section-sum" % [s[0], float(s[1]) / 1000.0, 100.0 * float(s[1]) / maxf(1.0, float(total_sections))])
	var counts: Dictionary = {}
	for k in sim.profile_counts:
		counts["sim." + str(k)] = sim.profile_counts[k]
	for w in worlds:
		for k in w.profile_counters:
			counts[str(k)] = int(counts.get(str(k), 0)) + int(w.profile_counters[k])
	var ckeys: Array = counts.keys()
	ckeys.sort()
	print("[profile] --- counters ---")
	for k in ckeys:
		print("[profile]   %-42s %d" % [k, int(counts[k])])
	if FileAccess.file_exists(sm.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(sm.save_path))
	quit(0)

func _env_int(key: String, fallback: int) -> int:
	var s: String = OS.get_environment(key)
	return int(s) if s.is_valid_int() else fallback
