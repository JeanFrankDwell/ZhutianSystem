extends SceneTree
## MVP 0.8 批量性能 / 平衡模拟（真实 CombatSimulation，不伪造结果）
## 运行：Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path <game> --script res://tests/batch_mvp08_balance.gd
## 输出：tests/mvp08_balance_report.json

const OUT_PATH := "res://tests/mvp08_balance_report.json"
const SEED_BASE := 20261223

var _asc_cfg: Dictionary = {}
var _inv_cfg: Dictionary = {}
var _eq_cfg: Dictionary = {}
var _report: Dictionary = {}

func _initialize() -> void:
	_run()
	quit(0)

func _load_json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _unit_data(unit_id: String, cid: String, team: int, wave_idx: int) -> Dictionary:
	var u: Dictionary = _inv_cfg.get("demon_units", {}).get(unit_id, {})
	if u.is_empty():
		return {}
	return {
		"_custom": true, "character_id": cid, "name": str(u.get("name", unit_id)), "team_id": team,
		"school": str(u.get("school", "body")), "realm": int(u.get("realm", 2)),
		"max_hp": int(u.get("max_hp", 150)), "current_hp": int(u.get("max_hp", 150)),
		"max_mp": int(u.get("max_mp", 60)), "current_mp": int(u.get("max_mp", 60)),
		"attack": float(u.get("attack", 18.0)), "defense": float(u.get("defense", 6.0)),
		"move_speed": float(u.get("move_speed", 120.0)), "attack_range": float(u.get("attack_range", 78.0)),
		"critical_rate": float(u.get("critical_rate", 0.06)), "critical_multiplier": float(u.get("critical_multiplier", 1.5)),
		"dodge": float(u.get("dodge", 0.04)), "accuracy": float(u.get("accuracy", 0.92)),
		"equipped_skills": (u.get("equipped_skills", []) as Array).duplicate(),
		"combat_preferences": {"aggression": float(u.get("aggression", 0.7)), "caution": float(u.get("caution", 0.35)), "preferred_range": float(u.get("preferred_range", 80.0)), "retreat_hp_ratio": 0.12},
		"is_demon": true, "is_boss": bool(u.get("is_boss", false)), "tags": (u.get("tags", ["demon"]) as Array).duplicate(),
		"visual": (u.get("visual", {}) as Dictionary).duplicate(true),
		"target_weights": (u.get("target_weights", {}) as Dictionary).duplicate(true),
		"prefer_barrier": bool(u.get("prefer_barrier", false)),
		"ai_role": "guard" if unit_id == "demon_guard" else "",
	}

func _waves_for(campaign_id: String) -> Array:
	var cfg_camp: Dictionary = {}
	for c in _inv_cfg.get("campaigns", []):
		if str(c.get("id", "")) == campaign_id:
			cfg_camp = c
			break
	var out: Array = []
	var wi: int = 0
	for wcfg in cfg_camp.get("waves", []):
		var parts: Array = []
		var idx: int = 0
		for entry in wcfg.get("enemies", []):
			for i in range(maxi(1, int(entry.get("count", 1)))):
				idx += 1
				var ed: Dictionary = _unit_data(str(entry.get("unit", "")), "inv_%s_w%d_%d" % [campaign_id, wi, idx], 1, wi)
				if not ed.is_empty():
					parts.append(ed)
		out.append({"delay": float(wcfg.get("delay", 0.0)), "participants": parts, "wave_index": wi})
		wi += 1
	return out

func _barrier_data(max_hp: int = 420, reduction: float = 0.0, bundle: Dictionary = {}) -> Dictionary:
	return {
		"_custom": true, "character_id": "__barrier__", "name": "神域结界", "team_id": 0, "school": "barrier", "realm": 2,
		"max_hp": max_hp, "current_hp": max_hp, "max_mp": 0, "current_mp": 0,
		"attack": 0.0, "defense": 0.0, "move_speed": 0.0, "attack_range": 0.0,
		"critical_rate": 0.0, "critical_multiplier": 1.0, "dodge": 0.0, "accuracy": 0.0,
		"radius": 38.0, "equipped_skills": [], "is_barrier": true, "tags": ["barrier", "structure"],
		"damage_reduction": reduction, "position": {"x": 96.0, "y": 270.0},
	}

func _asc_data(cid: String, rank_coef: float, slot: String, bundle: Dictionary = {}, life_guard: bool = false) -> Dictionary:
	var mult: float = float(_asc_cfg.get("ascended_stat_multiplier", 1.5)) * rank_coef
	var x: float = 288.0 if slot == "front" else (365.0 if slot == "mid" else 422.0)
	var y: float = 270.0 if slot == "front" else (174.0 if slot == "mid" else 366.0)
	var d: Dictionary = {
		"_custom": true, "character_id": cid, "name": cid, "team_id": 0, "school": "sword", "realm": 2,
		"max_hp": int(round(220.0 * mult)), "current_hp": int(round(220.0 * mult)),
		"max_mp": int(round(96.0 * mult)), "current_mp": int(round(96.0 * mult)),
		"attack": 24.0 * mult, "defense": 12.0 * mult, "move_speed": 140.0, "attack_range": 150.0,
		"critical_rate": 0.08, "critical_multiplier": 1.6, "dodge": 0.06, "accuracy": 0.94,
		"equipped_skills": ["qingfeng_qi", "liuguang_3", "taying_step", "wanjian_chaos"],
		"combat_preferences": {"aggression": 0.72, "caution": 0.4, "preferred_range": 150.0, "retreat_hp_ratio": 0.25},
		"is_ascended": true, "formation_slot": slot, "damage_reduction": 0.08 if slot == "front" else 0.0,
		"position": {"x": x, "y": y}, "equipment_bundle": bundle,
		"life_guard_active": life_guard, "life_guard_config": {"type": "combat_life_guard", "hp_after": 1, "auto_retreat": true} if life_guard else {},
		"target_weights": {"low_hp": 1.0, "barrier": 0.0}, "tags": ["ascended"],
	}
	return d

func _run_battle(seed_val: int, participants: Array, waves: Array, max_seconds: float = 80.0, objective: String = "defend_barrier") -> Dictionary:
	var sim := CombatSimulation.new()
	sim.setup(null, participants, {"battle_id": "batch_%d" % seed_val, "seed": seed_val, "max_seconds": max_seconds, "objective": objective, "waves": waves})
	sim.run_to_end()
	var actions: Array = sim.actions
	var trigger_counts: Dictionary = {}
	var revives: int = 0
	for a in actions:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		if str(a.get("type", "")) == "equipment_trigger":
			var k: String = str(a.get("trigger_type", ""))
			trigger_counts[k] = int(trigger_counts.get(k, 0)) + 1
		elif str(a.get("type", "")) == "equipment_revive":
			revives += 1
	return {
		"victory": str(sim.result.get("outcome", "")) == "victory" and int(sim.result.get("winner_team_id", -1)) == 0,
		"outcome": str(sim.result.get("outcome", "")),
		"finish_reason": str(sim.result.get("finish_reason", "")),
		"duration": float(sim.result.get("duration", 0.0)),
		"steps": int(sim.result.get("steps", 0)),
		"barrier_hp": int(sim.result.get("barrier_hp", 0)),
		"trigger_counts": trigger_counts,
		"revives": revives,
		"sim": sim,
	}

func _agg(results: Array) -> Dictionary:
	var wins: int = 0
	var dur: float = 0.0
	var bhp: float = 0.0
	for r in results:
		if bool(r["victory"]):
			wins += 1
		dur += float(r["duration"])
		bhp += float(r["barrier_hp"])
	var n: int = maxi(1, results.size())
	return {"battles": results.size(), "win_rate": float(wins) / float(n), "avg_duration": dur / float(n), "avg_barrier_hp": bhp / float(n)}

func _bundle_for_def(def_id: String) -> Dictionary:
	var def: Dictionary = {}
	for d in _eq_cfg.get("items", []):
		if str(d.get("id", "")) == def_id:
			def = d
			break
	var bundle: Dictionary = {
		"items": [{"definition_id": def_id}], "attack_multiplier": 1.0, "defense_multiplier": 1.0,
		"basic_attack_pierce": 0.0, "projectile_pierce": 0, "demon_damage_bonus": 0.0,
		"poison_duration_multiplier": 1.0, "poison_damage_multiplier": 1.0,
		"corruption_exposure_multiplier": 1.0, "revive_once": false, "revive_hp_ratio": 0.35, "triggers": [],
	}
	var p: Dictionary = def.get("passive_effects", {})
	bundle["attack_multiplier"] = float(p.get("attack_multiplier", 1.0))
	bundle["defense_multiplier"] = float(p.get("defense_multiplier", 1.0))
	bundle["basic_attack_pierce"] = float(p.get("basic_attack_pierce", 0.0))
	bundle["projectile_pierce"] = int(p.get("projectile_pierce", 0))
	bundle["demon_damage_bonus"] = float(p.get("demon_damage_bonus", 0.0))
	bundle["poison_duration_multiplier"] = float(p.get("poison_duration_multiplier", 1.0))
	bundle["poison_damage_multiplier"] = float(p.get("poison_damage_multiplier", 1.0))
	bundle["corruption_exposure_multiplier"] = float(p.get("corruption_exposure_multiplier", 1.0))
	for t in def.get("active_triggers", []):
		if typeof(t) == TYPE_DICTIONARY:
			bundle["triggers"].append(t.duplicate(true))
			if str(t.get("type", "")) == "revive_once":
				bundle["revive_once"] = true
				bundle["revive_hp_ratio"] = float(t.get("hp_ratio", 0.35))
	return bundle

func _run() -> void:
	_asc_cfg = _load_json("res://data/ascension.json")
	_inv_cfg = _load_json("res://data/invasion.json")
	_eq_cfg = _load_json("res://data/equipment.json")
	var t_start: int = Time.get_ticks_msec()
	_report["version"] = "0.8.0"
	_report["seed_base"] = SEED_BASE
	_report["simulation_version"] = str(SkillDefinition.get_config().get("simulation_version", ""))
	# 1) 评级战斗性能：A/S/SS/SSR/UR 各 200 场 1v1（真实战斗）
	var rank_cfg: Dictionary = _asc_cfg.get("ranks", {})
	var rank_perf: Dictionary = {}
	for rank in ["A", "S", "SS", "SSR", "UR"]:
		var coef: float = float((rank_cfg.get(rank, {}) as Dictionary).get("coefficient", 1.0))
		var results: Array = []
		for i in range(200):
			var p: Array = [
				_asc_data("rank_asc", coef, "front"),
				_unit_data("void_soldier", "rank_enemy", 1, 0),
			]
			results.append(_run_battle(SEED_BASE + 1000 + i, p, [], 30.0, "defeat_all"))
		var agg: Dictionary = _agg(results)
		agg["coefficient"] = coef
		rank_perf[rank] = agg
	_report["rank_combat_perf"] = rank_perf
	# 2) 1000 场虚空斥候（1 名 A 级飞升者 + 结界）
	var void_waves: Array = _waves_for("void_scout")
	var void_results: Array = []
	var void_start: int = Time.get_ticks_msec()
	for i in range(1000):
		var parts: Array = [_barrier_data(), _asc_data("asc_a", 1.0, "front")]
		void_results.append(_run_battle(SEED_BASE + 2000 + i, parts, void_waves, 65.0))
	var void_ms: int = Time.get_ticks_msec() - void_start
	var void_agg: Dictionary = _agg(void_results)
	void_agg["elapsed_ms"] = void_ms
	void_agg["battles_per_second"] = 1000.0 / maxf(0.001, float(void_ms) / 1000.0)
	var reasons: Dictionary = {}
	for r in void_results:
		var key: String = str(r["outcome"]) + ":" + str(r["finish_reason"])
		reasons[key] = int(reasons.get(key, 0)) + 1
	void_agg["outcomes"] = reasons
	_report["void_scout_1000_seeds"] = void_agg
	# 3) 阵型防守率：均衡/突击/守护/自由（3 名 A 级 + 结界）对黑潮来袭 300 场
	var presets: Dictionary = _asc_cfg.get("formation", {}).get("presets", {})
	var formation_report: Dictionary = {}
	var black_waves: Array = _waves_for("black_tide")
	for pid in ["balanced", "assault", "guard", "custom"]:
		var pcfg: Dictionary = presets.get(pid, {})
		var eff: Dictionary = pcfg.get("effect", {})
		var atk_m: float = 1.0
		var def_m: float = 1.0
		var barrier_m: float = 1.0
		match str(eff.get("type", "")):
			"team_attack_multiplier":
				atk_m = float(eff.get("value", 1.0))
			"team_defense_multiplier":
				def_m = float(eff.get("value", 1.0))
			"barrier_damage_multiplier":
				barrier_m = float(eff.get("value", 1.0))
		var results2: Array = []
		for i in range(300):
			var a1: Dictionary = _asc_data("f_front", 1.0, "front")
			var a2: Dictionary = _asc_data("f_mid", 1.0, "mid")
			var a3: Dictionary = _asc_data("f_rear", 1.0, "rear")
			for ad in [a1, a2, a3]:
				ad["attack"] = float(ad["attack"]) * atk_m
				ad["defense"] = float(ad["defense"]) * def_m
			var barrier: Dictionary = _barrier_data(420, clampf(1.0 - barrier_m, 0.0, 0.9))
			var parts2: Array = [barrier, a1, a2, a3]
			results2.append(_run_battle(SEED_BASE + 5000 + i, parts2, black_waves, 80.0))
		var agg2: Dictionary = _agg(results2)
		agg2["attack_multiplier"] = atk_m
		agg2["defense_multiplier"] = def_m
		agg2["barrier_damage_multiplier"] = barrier_m
		formation_report[pid] = agg2
	_report["formation_defense_300_seeds"] = formation_report
	# 4) 装备前后对比：每件超品道具 100 场（2 名 A 级 + 结界 vs 黑潮来袭，含完整两波）
	var equip_report: Dictionary = {}
	var eq_ids: Array = ["none", "star_slayer_sword", "zhenyue_ding", "jiuxiao_leiyin", "wandu_zhu", "huisheng_lian", "pomo_gong", "xinghe_zhenpan", "changming_deng"]
	for eid in eq_ids:
		var results3: Array = []
		for i in range(100):
			var bundle: Dictionary = {} if eid == "none" else _bundle_for_def(eid)
			var barrier: Dictionary = _barrier_data()
			if eid == "xinghe_zhenpan":
				barrier = _barrier_data(546, 0.25)
			elif eid == "changming_deng":
				barrier = _barrier_data(420, 0.15)
			var parts3: Array = [barrier, _asc_data("eq_asc", 1.0, "front", bundle), _asc_data("eq_ally", 1.0, "rear")]
			results3.append(_run_battle(SEED_BASE + 9000 + i, parts3, black_waves, 80.0))
		var agg3: Dictionary = _agg(results3)
		equip_report[eid] = agg3
	_report["equipment_before_after_100_seeds_black_tide"] = equip_report
	# 5) 装备触发与护命统计：3 名 A 级（斩星剑/回生莲/破魔弓/万毒珠/镇岳鼎/九霄雷印 + 护命）对天魔统领 100 场
	var trigger_totals: Dictionary = {}
	var revive_total: int = 0
	var lg_results: Array = []
	var overlord_waves: Array = _waves_for("demon_overlord")
	for i in range(100):
		var a1b: Dictionary = _asc_data("t_front", 1.0, "front", _bundle_for_def("huisheng_lian"), true)
		var a2b: Dictionary = _asc_data("t_mid", 1.0, "mid", _bundle_for_def("zhenyue_ding"))
		var thunder_bundle: Dictionary = _bundle_for_def("jiuxiao_leiyin")
		for t_trig in thunder_bundle.get("triggers", []):
			(a2b["equipment_bundle"]["triggers"] as Array).append(t_trig)
		var a3b: Dictionary = _asc_data("t_rear", 1.0, "rear", _bundle_for_def("pomo_gong"))
		a3b["equipment_bundle"]["attack_multiplier"] = float(a3b["equipment_bundle"].get("attack_multiplier", 1.0)) * 1.08
		a3b["equipment_bundle"]["basic_attack_pierce"] = 1
		var parts4: Array = [_barrier_data(546, 0.25), a1b, a2b, a3b]
		var res4: Dictionary = _run_battle(SEED_BASE + 15000 + i, parts4, overlord_waves, 95.0)
		lg_results.append(res4)
		revive_total += int(res4["revives"])
		for k in res4["trigger_counts"]:
			trigger_totals[k] = int(trigger_totals.get(k, 0)) + int(res4["trigger_counts"][k])
	var trig_agg: Dictionary = _agg(lg_results)
	trig_agg["trigger_totals"] = trigger_totals
	trig_agg["revive_total"] = revive_total
	_report["triggers_life_guard_100_seeds"] = trig_agg
	# 6) 存档体积与内存估算（完整 v7 状态示例）
	var sample_state: Dictionary = {"ascension": {"ascended": 3, "stories": 20, "invitations": 5}, "equipment": {"instances": 8}, "invasion": {"campaigns": 3, "battle_records": 10}, "payload": []}
	for i in range(3):
		var mem_arr: Array = []
		for j in range(20):
			mem_arr.append({"day": j, "text": "记忆文本占位 %d" % j})
		var imp_arr: Array = []
		for j2 in range(5):
			imp_arr.append({"text": "重要记忆"})
		(sample_state["payload"] as Array).append({"ascended_id": "asc_%d" % i, "memories": mem_arr, "important_memories": imp_arr})
	var save_json: String = JSON.stringify(sample_state)
	_report["save_v7_sample"] = {"sample_json_bytes": save_json.to_utf8_buffer().size(), "note": "示例估算，实际体积随飞升者记忆/历史与战报数量线性增长"}
	_report["elapsed_ms"] = Time.get_ticks_msec() - t_start
	var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_report, "  "))
		f.close()
	print("[batch08] report written: ", OUT_PATH, " elapsed_ms=", _report["elapsed_ms"])
	print("[batch08] void_scout 1000 win_rate=%.3f  formation balanced=%.3f  elapsed=%dms" % [float(void_agg["win_rate"]), float(formation_report.get("balanced", {}).get("win_rate", 0.0)), _report["elapsed_ms"]])
