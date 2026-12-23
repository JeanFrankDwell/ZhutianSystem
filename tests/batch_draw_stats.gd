extends SceneTree
## MVP 0.7 世界抽取概率批量统计（真实主场景 + 真实 WorldManager.explore_world + 真实 WorldGenerator 判定）。
## 运行：
##   Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/batch_draw_stats.gd -- --mode plain --count 10000 --out tests/world_draw_stats_plain.json
##   ... --mode mirror --count 10000 --out tests/world_draw_stats_mirror.json
## plain ：观测台等级 1→5 平均轮换，每次探索产出 1 个候选世界（10000 次抽取 = 10000 个世界）。
## mirror：拥有诸天镜、观测台 Lv5，每次探索产出 3 个固定候选（首候选为星级上限 5★，其余 2 个在 1..5★ 随机），统计每个候选世界。
## 所有概率均来自真实随机抽取与真实配置，不写死结果。

const TEMPLATES := ["qingyun_world", "cangxuan_world", "chiyuan_world"]

func _initialize() -> void:
	await _run()

func _run() -> void:
	var mode: String = "plain"
	var count: int = 10000
	var out_path: String = ""
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--mode" and i + 1 < args.size():
			mode = str(args[i + 1])
		elif args[i] == "--count" and i + 1 < args.size():
			count = maxi(1, int(args[i + 1]))
		elif args[i] == "--out" and i + 1 < args.size():
			out_path = str(args[i + 1])
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var gs = main.get_node("GameState")
	var wm = main.get_node("WorldManager")
	var bm = main.get_node("BuildingManager")
	var ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	gs.add_faith(1000000000)
	gs.mark_first_faith_return()
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	if obs != null:
		obs.enabled = true
		obs.level = 5
	if mode == "mirror":
		# 批量统计工具：直接授权诸天镜以走真实 3 候选探索路径（正常玩法仍需满足解锁条件与遗迹领取）
		ArtifactManager.grant_artifact_scoped("heavenly_mirror", "批量抽取统计", "batch_mirror_grant", 0)
	var stats: Dictionary = {
		"tool": "batch_draw_stats", "mode": mode, "requested_world_draws": count,
		"explorations": 0, "worlds_drawn": 0, "failed_explorations": 0,
		"stars": {}, "states": {"normal": 0, "competition": 0, "corruption": 0, "both": 0},
		"templates": {}, "star_state": {}, "template_state": {},
		"six_star": 0, "six_star_extension_chance": StarConfig.get_draw_chance(6),
		"candidate_round_sizes": {}, "elapsed_ms": 0,
		"observed_rates": {}, "configured": {
			"competition_chance": CompetitionManager.get_competition_chance(),
			"corruption_chance": CorruptionManager.get_corruption_chance(),
			"independent_expected": {
				"normal": (1.0 - CompetitionManager.get_competition_chance()) * (1.0 - CorruptionManager.get_corruption_chance()),
				"competition": CompetitionManager.get_competition_chance() * (1.0 - CorruptionManager.get_corruption_chance()),
				"corruption": (1.0 - CompetitionManager.get_competition_chance()) * CorruptionManager.get_corruption_chance(),
				"both": CompetitionManager.get_competition_chance() * CorruptionManager.get_corruption_chance(),
			},
			"max_world_star": bm.get_max_world_star(),
		},
	}
	for s in range(1, 7):
		stats["stars"][str(s)] = 0
	for tid in TEMPLATES:
		stats["templates"][tid] = 0
		stats["template_state"][tid] = {"normal": 0, "competition": 0, "corruption": 0, "both": 0}
		stats["star_state"][str(1)] = {"normal": 0, "competition": 0, "corruption": 0, "both": 0}
	# 星级与四态矩阵：1-5 星 × 4 状态
	for s2 in range(1, 6):
		stats["star_state"][str(s2)] = {"normal": 0, "competition": 0, "corruption": 0, "both": 0}
	var state_keys: Array = ["normal", "competition", "corruption", "both"]
	var rounds_needed: int = count if mode != "mirror" else int(ceil(float(count) / 3.0))
	var t0: int = Time.get_ticks_msec()
	for round_i in range(rounds_needed):
		if mode != "mirror" and obs != null:
			# 平均轮换观测台 1-5 级，覆盖 1★ 至 5★
			obs.level = clampi(1 + int(floor(float(round_i) * 5.0 / float(maxi(1, rounds_needed)))), 1, 5)
		var res: Dictionary = wm.explore_world()
		stats["explorations"] = int(stats["explorations"]) + 1
		if not bool(res.get("ok", false)):
			stats["failed_explorations"] = int(stats["failed_explorations"]) + 1
			# 清理候选轮次后重试，避免卡死
			wm.abandon_candidate_round()
			continue
		var worlds: Array = res.get("worlds", [])
		stats["candidate_round_sizes"][str(worlds.size())] = int(stats["candidate_round_sizes"].get(str(worlds.size()), 0)) + 1
		for w in worlds:
			if not (w is WorldInstance):
				continue
			var wi: WorldInstance = w
			stats["worlds_drawn"] = int(stats["worlds_drawn"]) + 1
			var st_i: int = int(wi.stars)
			var star_key: String = str(st_i)
			stats["stars"][star_key] = int(stats["stars"].get(star_key, 0)) + 1
			if st_i >= 6:
				stats["six_star"] = int(stats["six_star"]) + 1
			var comp: bool = bool(wi.world_flags.get("system_competition", false))
			var corr: bool = bool(wi.world_flags.get("demon_corruption", false))
			var sk: String = "both" if (comp and corr) else ("competition" if comp else ("corruption" if corr else "normal"))
			stats["states"][sk] = int(stats["states"][sk]) + 1
			var tid: String = str(wi.template_id)
			stats["templates"][tid] = int(stats["templates"].get(tid, 0)) + 1
			if typeof(stats["template_state"][tid]) == TYPE_DICTIONARY:
				stats["template_state"][tid][sk] = int(stats["template_state"][tid][sk]) + 1
			if typeof(stats["star_state"].get(star_key, null)) == TYPE_DICTIONARY:
				stats["star_state"][star_key][sk] = int(stats["star_state"][star_key][sk]) + 1
		wm.abandon_candidate_round()
	stats["elapsed_ms"] = Time.get_ticks_msec() - t0
	var total: int = maxi(1, int(stats["worlds_drawn"]))
	for sk2 in state_keys:
		stats["observed_rates"][sk2] = float(stats["states"][sk2]) / float(total)
	stats["observed_rates"]["stars"] = {}
	for s3 in range(1, 7):
		var k3: String = str(s3)
		stats["observed_rates"]["stars"][k3] = float(stats["stars"].get(k3, 0)) / float(total)
	stats["avg_ms_per_world"] = float(stats["elapsed_ms"]) / float(total)
	if out_path == "":
		out_path = "res://tests/world_draw_stats_%s.json" % mode
	var abs_out: String = ProjectSettings.globalize_path(out_path) if out_path.begins_with("res://") or out_path.begins_with("user://") else out_path
	var f := FileAccess.open(abs_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(stats, "  "))
		f.close()
	print("===== 世界抽取概率统计（mode=%s，目标 %d 次，实际 %d 世界，探索 %d 次，失败 %d，用时 %.1fs）=====" % [mode, count, int(stats["worlds_drawn"]), int(stats["explorations"]), int(stats["failed_explorations"]), float(stats["elapsed_ms"]) / 1000.0])
	print("星级分布：", str(stats["stars"]), " ｜ 6★ 数量：", int(stats["six_star"]), " ｜ 6★ 抽取概率配置：", float(stats["six_star_extension_chance"]))
	print("四态分布：normal=%d(%.1f%%) competition=%d(%.1f%%) corruption=%d(%.1f%%) both=%d(%.1f%%)" % [
		int(stats["states"]["normal"]), float(stats["observed_rates"]["normal"]) * 100.0,
		int(stats["states"]["competition"]), float(stats["observed_rates"]["competition"]) * 100.0,
		int(stats["states"]["corruption"]), float(stats["observed_rates"]["corruption"]) * 100.0,
		int(stats["states"]["both"]), float(stats["observed_rates"]["both"]) * 100.0,
	])
	print("配置期望：竞争 %.1f%% 污染 %.1f%% ｜ 理论四态 56/24/14/6" % [CompetitionManager.get_competition_chance() * 100.0, CorruptionManager.get_corruption_chance() * 100.0])
	print("模板分布：", str(stats["templates"]), " ｜ 候选轮次规模：", str(stats["candidate_round_sizes"]))
	print("报告已写入：", abs_out)
	quit(0 if int(stats["failed_explorations"]) == 0 and int(stats["six_star"]) == 0 else 1)
