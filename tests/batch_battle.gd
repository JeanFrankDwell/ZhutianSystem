extends SceneTree
## 《诸天系统供应商》MVP 0.6 批量战斗工具（固定种子，≥1000 场）
## 运行：Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/batch_battle.gd --fixed-fps 60 -- --count 1000 --seed 20261223
## 输出：控制台摘要 + res://tests/battle_balance_report.json（真实模拟统计，不写死结果）

const DEFAULT_COUNT := 1000
const DEFAULT_SEED := 20261223
const SCHOOLS := ["sword", "body", "mage", "poison"]
const SCHOOL_NAMES := {"sword": "剑修", "body": "体修", "mage": "法修", "poison": "毒修"}

func _initialize() -> void:
	var count: int = DEFAULT_COUNT
	var base_seed: int = DEFAULT_SEED
	var life_guard_mode: bool = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--count" and i + 1 < args.size():
			count = maxi(1, int(args[i + 1]))
		elif args[i] == "--seed" and i + 1 < args.size():
			base_seed = int(args[i + 1])
		elif args[i] == "--life-guard":
			life_guard_mode = true
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var wm = main.get_node("WorldManager")
	var def = wm.get_definition("cultivation_world")
	if def == null:
		def = wm.get_all_definitions()[0]
	var world: WorldInstance = WorldGenerator.generate(def, base_seed, "batch_world", 3, {"competition": true, "competitor_count": 2})
	var pools: Dictionary = _build_pools(world)
	# 护命词条批量模式：为每名参战人物挂载带 life_guard 词条的真实系统，并在开战时标记护命生效
	var life_guard_systems: Dictionary = {}
	var life_guard_active: Dictionary = {}
	if life_guard_mode:
		for sc_lg in SCHOOLS:
			for c_lg in pools[sc_lg]:
				var sys_lg := SystemInstance.new()
				sys_lg.system_id = "batch_lg_" + c_lg.character_id
				sys_lg.system_type_id = "combat_aux_system"
				sys_lg.affixes = ["life_guard"]
				sys_lg.research_state = SystemInstance.RESEARCH_COMPLETED
				sys_lg.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
				sys_lg.bound_host_id = c_lg.character_id
				life_guard_systems[c_lg.character_id] = sys_lg
				life_guard_active[c_lg.character_id] = true
	var pairs: Array = [["sword", "body"], ["sword", "mage"], ["sword", "poison"], ["body", "mage"], ["body", "poison"], ["mage", "poison"]]
	var stats: Dictionary = {
		"tool": "batch_battle", "simulation_version": SkillDefinition.get_simulation_version(),
		"life_guard_equipped": life_guard_mode,
		"seed_base": base_seed, "requested_battles": count, "computed_battles": 0,
		"fixed_timestep": SkillDefinition.get_timestep(), "max_battle_seconds": float(SkillDefinition.get_config().get("max_battle_seconds", 40.0)),
		"schools": {}, "outcomes": {"victory": 0, "retreat": 0, "draw": 0, "timeout": 0},
		"battles_with_death": 0, "battles_with_escaped": 0, "battles_with_life_guard_trigger": 0,
		"total_duration": 0.0, "durations": [], "total_steps": 0, "total_actions": 0, "total_damage_events": 0,
		"errors": 0, "determinism_check": {"checked": 0, "mismatches": 0},
		"matchups": {},
	}
	for sc in SCHOOLS:
		stats["schools"][sc] = {"name": SCHOOL_NAMES[sc], "matches": 0, "wins": 0, "losses": 0, "draws": 0, "retreat_wins": 0, "timeout_matches": 0, "deaths": 0, "escapes": 0}
	var t0: int = Time.get_ticks_msec()
	var sample_records: Array = []
	for i in range(count):
		var pr: Array = pairs[i % pairs.size()]
		var s0: String = str(pr[0])
		var s1: String = str(pr[1])
		var swap: bool = (i / pairs.size()) % 2 == 1
		if swap:
			var tmp: String = s0
			s0 = s1
			s1 = tmp
		var left_pool: Array = pools[s0]
		var right_pool: Array = pools[s1]
		var left_c: CharacterInstance = left_pool[(i / pairs.size()) % left_pool.size()]
		var right_c: CharacterInstance = right_pool[((i / pairs.size()) + i) % right_pool.size()]
		if left_c.character_id == right_c.character_id:
			right_c = right_pool[(right_pool.find(right_c) + 1) % right_pool.size()]
		var seed_i: int = base_seed + i * 7919 + 17
		var sim := CombatSimulation.new()
		var sim_opts: Dictionary = {"battle_id": "batch_%05d" % i, "seed": seed_i, "world_id": world.world_id}
		if life_guard_mode:
			sim_opts["systems"] = {left_c.character_id: life_guard_systems[left_c.character_id], right_c.character_id: life_guard_systems[right_c.character_id]}
			sim_opts["life_guard_active"] = {left_c.character_id: true, right_c.character_id: true}
		sim.setup(world, [{"character_id": left_c.character_id, "team_id": 0}, {"character_id": right_c.character_id, "team_id": 1}], sim_opts)
		if sim.combatants.size() != 2:
			stats["errors"] = int(stats["errors"]) + 1
			continue
		sim.run_to_end()
		if sim.state != "finished" or sim.result.is_empty():
			stats["errors"] = int(stats["errors"]) + 1
			continue
		var res: Dictionary = sim.result
		var outcome: String = str(res.get("outcome", ""))
		if stats["outcomes"].has(outcome):
			stats["outcomes"][outcome] = int(stats["outcomes"][outcome]) + 1
		else:
			stats["outcomes"]["timeout"] = int(stats["outcomes"]["timeout"]) + 1
		var dur: float = float(res.get("duration", 0.0))
		stats["total_duration"] = float(stats["total_duration"]) + dur
		(stats["durations"] as Array).append(dur)
		stats["total_steps"] = int(stats["total_steps"]) + int(res.get("steps", 0))
		stats["total_actions"] = int(stats["total_actions"]) + sim.actions.size()
		stats["total_damage_events"] = int(stats["total_damage_events"]) + sim.damage_events.size()
		var dead: Array = res.get("dead", [])
		var escaped: Array = res.get("escaped", [])
		if not dead.is_empty():
			stats["battles_with_death"] = int(stats["battles_with_death"]) + 1
		if not escaped.is_empty():
			stats["battles_with_escaped"] = int(stats["battles_with_escaped"]) + 1
		for e in sim.damage_events:
			if typeof(e) == TYPE_DICTIONARY and bool(e.get("life_guard_triggered", false)):
				stats["battles_with_life_guard_trigger"] = int(stats["battles_with_life_guard_trigger"]) + 1
				break
		var winner_id: String = str(res.get("winner_id", ""))
		var left_won: bool = winner_id == left_c.character_id
		var right_won: bool = winner_id == right_c.character_id
		var mk: String = s0 + "_vs_" + s1
		if not stats["matchups"].has(mk):
			stats["matchups"][mk] = {"count": 0, "left_wins": 0, "right_wins": 0, "draws": 0, "avg_duration": 0.0}
		var mrec: Dictionary = stats["matchups"][mk]
		mrec["count"] = int(mrec["count"]) + 1
		mrec["avg_duration"] = float(mrec["avg_duration"]) + dur
		if left_won:
			mrec["left_wins"] = int(mrec["left_wins"]) + 1
		elif right_won:
			mrec["right_wins"] = int(mrec["right_wins"]) + 1
		else:
			mrec["draws"] = int(mrec["draws"]) + 1
		var rec0: Dictionary = stats["schools"][s0]
		var rec1: Dictionary = stats["schools"][s1]
		rec0["matches"] = int(rec0["matches"]) + 1
		rec1["matches"] = int(rec1["matches"]) + 1
		if left_won:
			rec0["wins"] = int(rec0["wins"]) + 1
			rec1["losses"] = int(rec1["losses"]) + 1
			if outcome == "retreat":
				rec0["retreat_wins"] = int(rec0["retreat_wins"]) + 1
		elif right_won:
			rec1["wins"] = int(rec1["wins"]) + 1
			rec0["losses"] = int(rec0["losses"]) + 1
			if outcome == "retreat":
				rec1["retreat_wins"] = int(rec1["retreat_wins"]) + 1
		else:
			rec0["draws"] = int(rec0["draws"]) + 1
			rec1["draws"] = int(rec1["draws"]) + 1
		if outcome == "timeout" or bool(res.get("timeout", false)):
			rec0["timeout_matches"] = int(rec0["timeout_matches"]) + 1
			rec1["timeout_matches"] = int(rec1["timeout_matches"]) + 1
		for d in dead:
			if str(d) == left_c.character_id:
				rec0["deaths"] = int(rec0["deaths"]) + 1
			elif str(d) == right_c.character_id:
				rec1["deaths"] = int(rec1["deaths"]) + 1
		for e2 in escaped:
			if str(e2) == left_c.character_id:
				rec0["escapes"] = int(rec0["escapes"]) + 1
			elif str(e2) == right_c.character_id:
				rec1["escapes"] = int(rec1["escapes"]) + 1
		stats["computed_battles"] = int(stats["computed_battles"]) + 1
		if i < 20:
			sample_records.append({"i": i, "seed": seed_i, "left": left_c.character_id, "left_school": s0, "right": right_c.character_id, "right_school": s1, "outcome": outcome, "winner_id": winner_id, "duration": dur, "final_hp": res.get("final_hp", {}), "actions": sim.actions.size()})
	# 固定种子确定性抽检：重跑前 20 场，结果必须完全一致
	for sr in sample_records:
		var i2: int = int(sr["i"])
		var seed2: int = int(sr["seed"])
		var sim2 := CombatSimulation.new()
		var sim2_opts: Dictionary = {"battle_id": "batch_re_%05d" % i2, "seed": seed2, "world_id": world.world_id}
		if life_guard_mode:
			sim2_opts["systems"] = {str(sr["left"]): life_guard_systems[str(sr["left"])], str(sr["right"]): life_guard_systems[str(sr["right"])]}
			sim2_opts["life_guard_active"] = {str(sr["left"]): true, str(sr["right"]): true}
		sim2.setup(world, [{"character_id": str(sr["left"]), "team_id": 0}, {"character_id": str(sr["right"]), "team_id": 1}], sim2_opts)
		sim2.run_to_end()
		stats["determinism_check"]["checked"] = int(stats["determinism_check"]["checked"]) + 1
		if str(sim2.result.get("outcome", "")) != str(sr["outcome"]) or str(sim2.result.get("winner_id", "")) != str(sr["winner_id"]) or not is_equal_approx(float(sim2.result.get("duration", 0.0)), float(sr["duration"])) or sim2.result.get("final_hp", {}) != sr["final_hp"]:
			stats["determinism_check"]["mismatches"] = int(stats["determinism_check"]["mismatches"]) + 1
	var elapsed: int = Time.get_ticks_msec() - t0
	var computed: int = int(stats["computed_battles"])
	var durations: Array = stats["durations"]
	durations.sort()
	var avg_dur: float = float(stats["total_duration"]) / maxf(1.0, float(computed))
	var p95_dur: float = float(durations[clampi(int(floor(float(durations.size()) * 0.95)), 0, maxi(0, durations.size() - 1))]) if not durations.is_empty() else 0.0
	for sc2 in SCHOOLS:
		var rec: Dictionary = stats["schools"][sc2]
		var m: int = maxi(1, int(rec["matches"]))
		var decisive: int = maxi(1, int(rec["matches"]) - int(rec["draws"]))
		rec["win_rate"] = float(rec["wins"]) / float(decisive)
		rec["overall_win_rate"] = float(rec["wins"]) / float(m)
		rec["death_rate"] = float(rec["deaths"]) / float(m)
		rec["escape_rate"] = float(rec["escapes"]) / float(m)
		rec["timeout_rate"] = float(rec["timeout_matches"]) / float(m)
	stats["avg_duration"] = avg_dur
	stats["p95_duration"] = p95_dur
	stats["avg_steps"] = float(stats["total_steps"]) / maxf(1.0, float(computed))
	stats["avg_actions"] = float(stats["total_actions"]) / maxf(1.0, float(computed))
	stats["death_battle_rate"] = float(stats["battles_with_death"]) / maxf(1.0, float(computed))
	stats["escape_battle_rate"] = float(stats["battles_with_escaped"]) / maxf(1.0, float(computed))
	stats["timeout_rate"] = float(stats["outcomes"]["timeout"]) / maxf(1.0, float(computed))
	stats["retreat_rate"] = float(stats["outcomes"]["retreat"]) / maxf(1.0, float(computed))
	stats["elapsed_ms"] = elapsed
	stats["battles_per_second"] = float(computed) / maxf(0.001, float(elapsed) / 1000.0)
	stats["samples"] = sample_records
	stats["pools"] = {}
	for sc3 in SCHOOLS:
		var names: Array = []
		for c3 in pools[sc3]:
			names.append("%s(%s,realm=%d)" % [c3.name, c3.character_id, c3.realm])
		stats["pools"][sc3] = names
	for mk_norm in stats["matchups"].keys():
		var mr_norm: Dictionary = stats["matchups"][mk_norm]
		mr_norm["avg_duration"] = float(mr_norm["avg_duration"]) / maxf(1.0, float(mr_norm["count"]))
	# 4 流派交叉胜率矩阵（左侧流派对右侧流派，来自真实对局统计）
	var matrix: Dictionary = {}
	for s_a in SCHOOLS:
		var row: Dictionary = {}
		for s_b in SCHOOLS:
			if s_a == s_b:
				continue
			var m_ab: Dictionary = stats["matchups"].get(s_a + "_vs_" + s_b, {})
			if m_ab.is_empty():
				continue
			var n_ab: int = int(m_ab["count"])
			row[s_b] = {
				"matches": n_ab, "left_wins": int(m_ab["left_wins"]), "right_wins": int(m_ab["right_wins"]),
				"draws": int(m_ab["draws"]), "avg_duration": float(m_ab["avg_duration"]),
				"left_win_rate": float(m_ab["left_wins"]) / maxf(1.0, float(n_ab - int(m_ab["draws"]))),
			}
		matrix[s_a] = row
	stats["cross_matrix"] = matrix
	stats["life_guard_battle_rate"] = float(stats["battles_with_life_guard_trigger"]) / maxf(1.0, float(computed))
	var out_path: String = ProjectSettings.globalize_path("res://tests/battle_balance_report_life_guard.json" if life_guard_mode else "res://tests/battle_balance_report.json")
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(stats, "  "))
		f.close()
	print("===== 批量战斗统计（%d 场，固定种子，用时 %.1fs）=====" % [computed, float(elapsed) / 1000.0])
	print("模拟版本 %s ｜ 固定步长 %.2fs ｜ 最大时长 %.0fs ｜ 错误 %d ｜ 确定性抽检 %d/%d 一致" % [SkillDefinition.get_simulation_version(), SkillDefinition.get_timestep(), float(SkillDefinition.get_config().get("max_battle_seconds", 40.0)), int(stats["errors"]), int(stats["determinism_check"]["checked"]) - int(stats["determinism_check"]["mismatches"]), int(stats["determinism_check"]["checked"])])
	print("结果分布：victory=%d retreat=%d draw=%d timeout=%d ｜ 阵亡场次 %.1f%% ｜ 脱离场次 %.1f%% ｜ 平均时长 %.2fs（P95 %.2fs）" % [int(stats["outcomes"]["victory"]), int(stats["outcomes"]["retreat"]), int(stats["outcomes"]["draw"]), int(stats["outcomes"]["timeout"]), float(stats["death_battle_rate"]) * 100.0, float(stats["escape_battle_rate"]) * 100.0, avg_dur, p95_dur])
	print("护命词条模式：%s ｜ 护命触发场次 %d（%.1f%%）" % ["已装备并生效" if life_guard_mode else "未装备", int(stats["battles_with_life_guard_trigger"]), float(stats["life_guard_battle_rate"]) * 100.0])
	for sc4 in SCHOOLS:
		var r4: Dictionary = stats["schools"][sc4]
		print("  %s(%s)：场次 %d ｜ 胜 %d 负 %d 平 %d ｜ 胜率(非平) %.1f%% ｜ 阵亡率 %.1f%% ｜ 脱离率 %.1f%% ｜ 超时率 %.1f%%" % [SCHOOL_NAMES[sc4], sc4, int(r4["matches"]), int(r4["wins"]), int(r4["losses"]), int(r4["draws"]), float(r4["win_rate"]) * 100.0, float(r4["death_rate"]) * 100.0, float(r4["escape_rate"]) * 100.0, float(r4["timeout_rate"]) * 100.0])
	print("对位明细（左侧胜/右侧胜/平/均时）：")
	for mk3 in stats["matchups"]:
		var m3: Dictionary = stats["matchups"][mk3]
		print("  %s：%d / %d / %d / %.2fs（n=%d）" % [mk3, int(m3["left_wins"]), int(m3["right_wins"]), int(m3["draws"]), float(m3["avg_duration"]), int(m3["count"])])
	print("报告已写入：", out_path)
	quit(0 if int(stats["errors"]) == 0 and int(stats["determinism_check"]["mismatches"]) == 0 and computed >= 1000 else 1)

func _build_pools(world: WorldInstance) -> Dictionary:
	var pools: Dictionary = {}
	for sc in SCHOOLS:
		pools[sc] = []
	for c in world.characters:
		if not (c is CharacterInstance) or not c.alive:
			continue
		var school: String = c.combat_school
		if not pools.has(school):
			school = SCHOOLS[absi(hash(c.character_id)) % SCHOOLS.size()]
			c.combat_school = school
		c.combat_skills = (CharacterInstance.SCHOOL_SKILLS.get(school, CharacterInstance.SCHOOL_SKILLS["sword"]) as Array).duplicate()
		c.ensure_extended_defaults(0)
		pools[school].append(c)
	# 若某个流派在真实人物中缺失，用真实人物数据克隆一名（保持属性/装备/境界来源真实）并加入世界
	for sc2 in SCHOOLS:
		if (pools[sc2] as Array).is_empty():
			var src: CharacterInstance = world.characters[0]
			var clone := CharacterInstance.from_dict(src.to_dict())
			clone.character_id = "bench_" + sc2
			clone.name = "演武_" + SCHOOL_NAMES[sc2]
			clone.combat_school = sc2
			clone.combat_skills = (CharacterInstance.SCHOOL_SKILLS.get(sc2, CharacterInstance.SCHOOL_SKILLS["sword"]) as Array).duplicate()
			clone.is_competitor = false
			clone.system_id = ""
			clone.supplier_id = ""
			clone.equipment = {}
			clone.ensure_extended_defaults(0)
			world.characters.append(clone)
			if not world.candidate_host_ids.has(clone.character_id):
				pass
			pools[sc2].append(clone)
	world.rebuild_indices()
	return pools
