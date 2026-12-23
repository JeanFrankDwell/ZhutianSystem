extends SceneTree
## MVP 0.9 战斗平衡矩阵（真实 CombatSimulation，不修改平衡值）
## 运行：Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path . --script res://tests/audit_balance_09.gd
## 输出：tests/audit_balance_09.json
## 覆盖：评级人数矩阵（1A/2A/3A/3S/3SS/3SSR/3UR/A+S+SS 混合）× 三战役；
##       流派组合（剑/体/法/毒、三流派混合）；阵型（均衡/突击/守护/自由）；超品装备（8 件+无装备）；
##       护命 有/无；并统计真实战斗动作（普攻/技能/位移/闪避/护盾/投射物/触发）。

const OUT_PATH := "res://tests/audit_balance_09.json"
const SEED_BASE := 20261223
const CAMPAIGNS := ["void_scout", "black_tide", "demon_overlord"]
const SCHOOLS := ["sword", "body", "mage", "poison"]
const SLOTS := ["front", "mid", "rear"]

var _asc_cfg: Dictionary = {}
var _inv_cfg: Dictionary = {}
var _eq_cfg: Dictionary = {}
var _combat_cfg: Dictionary = {}
var _bundles: Dictionary = {}
var _max_seconds: Dictionary = {}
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
	_max_seconds[campaign_id] = float(cfg_camp.get("max_seconds", 75.0))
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

func _barrier_data(max_hp: int = 420, reduction: float = 0.0) -> Dictionary:
	return {
		"_custom": true, "character_id": "__barrier__", "name": "神域结界", "team_id": 0, "school": "barrier", "realm": 2,
		"max_hp": max_hp, "current_hp": max_hp, "max_mp": 0, "current_mp": 0,
		"attack": 0.0, "defense": 0.0, "move_speed": 0.0, "attack_range": 0.0,
		"critical_rate": 0.0, "critical_multiplier": 1.0, "dodge": 0.0, "accuracy": 0.0,
		"radius": 38.0, "equipped_skills": [], "is_barrier": true, "tags": ["barrier", "structure"],
		"damage_reduction": reduction, "position": {"x": 96.0, "y": 270.0},
	}

func _rank_coef(rank: String) -> float:
	return float(_asc_cfg.get("ranks", {}).get(rank, {}).get("coefficient", 1.0))

func _asc_data(cid: String, rank: String, slot: String, school: String, bundle: Dictionary, life_guard: bool, atk_mult: float = 1.0, def_mult: float = 1.0) -> Dictionary:
	var mult: float = float(_asc_cfg.get("ascended_stat_multiplier", 1.5)) * _rank_coef(rank)
	var x: float = 288.0 if slot == "front" else (365.0 if slot == "mid" else 422.0)
	var y: float = 270.0 if slot == "front" else (174.0 if slot == "mid" else 366.0)
	var skill_ids: Array = []
	var sc = CharacterInstance.SCHOOL_SKILLS.get(school, CharacterInstance.SCHOOL_SKILLS["sword"])
	if typeof(sc) == TYPE_ARRAY:
		skill_ids = sc.duplicate()
	var pref_range: float = 150.0
	var scfg = SkillDefinition.get_school_config(school)
	if typeof(scfg) == TYPE_DICTIONARY:
		pref_range = float(scfg.get("preferred_range", 150.0))
	var d: Dictionary = {
		"_custom": true, "character_id": cid, "name": "%s_%s" % [rank, school], "team_id": 0, "school": school, "realm": 2,
		"max_hp": int(round(220.0 * mult)), "current_hp": int(round(220.0 * mult)),
		"max_mp": int(round(96.0 * mult)), "current_mp": int(round(96.0 * mult)),
		"attack": 24.0 * mult * atk_mult, "defense": 12.0 * mult * def_mult, "move_speed": 140.0, "attack_range": pref_range,
		"critical_rate": 0.08, "critical_multiplier": 1.6, "dodge": 0.06, "accuracy": 0.94,
		"equipped_skills": skill_ids,
		"combat_preferences": {"aggression": 0.72, "caution": 0.4, "preferred_range": pref_range, "retreat_hp_ratio": 0.25},
		"is_ascended": true, "formation_slot": slot, "damage_reduction": 0.08 if slot == "front" else 0.0,
		"position": {"x": x, "y": y}, "equipment_bundle": bundle,
		"life_guard_active": life_guard, "life_guard_config": {"type": "combat_life_guard", "hp_after": 1, "auto_retreat": true} if life_guard else {},
		"target_weights": {"low_hp": 1.0, "barrier": 0.0}, "tags": ["ascended"],
	}
	return d

func _build_bundles() -> void:
	_bundles.clear()
	_bundles["__none__"] = {}
	for def in _eq_cfg.get("items", []):
		var def_id: String = str(def.get("id", ""))
		var bundle: Dictionary = {
			"items": [{"definition_id": def_id}], "attack_multiplier": 1.0, "defense_multiplier": 1.0,
			"basic_attack_pierce": 0.0, "projectile_pierce": 0, "demon_damage_bonus": 0.0,
			"poison_duration_multiplier": 1.0, "poison_damage_multiplier": 1.0,
			"corruption_exposure_multiplier": 1.0, "revive_once": false, "revive_hp_ratio": 0.35, "triggers": [],
		}
		var p: Dictionary = def.get("passive_effects", {}) if typeof(def.get("passive_effects", {})) == TYPE_DICTIONARY else {}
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
		_bundles[def_id] = bundle

## team_def: {"ranks":[..], "schools":[..], "bundle_by_slot":{slot:def_id}, "life_guard":bool, "preset":str}
func _team_participants(team_def: Dictionary, barrier_hp: int = 420) -> Array:
	var ranks: Array = team_def.get("ranks", ["A"])
	var schools: Array = team_def.get("schools", ["sword"])
	var preset: String = str(team_def.get("preset", "balanced"))
	var atk_m: float = 1.0
	var def_m: float = 1.0
	var barrier_dmg_m: float = 1.0
	match preset:
		"balanced":
			def_m *= 1.05
		"assault":
			atk_m *= 1.10
		"guard":
			barrier_dmg_m *= 0.90
		"custom":
			pass
	# 三人组合阵（真实规则：三人不同流派 → 三才合阵 +3% 攻/防；三人同流派 → 同心阵列 +2% 防）
	var combo_name: String = "无"
	if ranks.size() >= 3:
		var uniq: Dictionary = {}
		for i in range(3):
			uniq[str(schools[i % schools.size()])] = true
		if uniq.size() >= 3:
			atk_m *= 1.03
			def_m *= 1.03
			combo_name = "三才合阵"
		else:
			def_m *= 1.02
			combo_name = "同心阵列"
	var participants: Array = [_barrier_data(barrier_hp, clampf(1.0 - barrier_dmg_m, 0.0, 0.9))]
	var slots: Array = SLOTS.slice(0, ranks.size())
	var bundle_map: Dictionary = team_def.get("bundle_by_slot", {}) if typeof(team_def.get("bundle_by_slot", {})) == TYPE_DICTIONARY else {}
	var lg: bool = bool(team_def.get("life_guard", false))
	for i in range(ranks.size()):
		var slot: String = str(slots[i])
		var bundle: Dictionary = _bundles.get(str(bundle_map.get(slot, "__none__")), {})
		participants.append(_asc_data("asc_%d" % i, str(ranks[i]), slot, str(schools[i % schools.size()]), bundle, lg, atk_m, def_m))
	return participants

func _run_battle(seed_val: int, participants: Array, waves: Array, max_seconds: float, objective: String = "defend_barrier", collect_stats: bool = false) -> Dictionary:
	var sim := CombatSimulation.new()
	sim.setup(null, participants, {"battle_id": "ab_%d" % seed_val, "seed": seed_val, "max_seconds": max_seconds, "objective": objective, "waves": waves})
	sim.run_to_end()
	var out: Dictionary = {
		"victory": str(sim.result.get("outcome", "")) == "victory" and int(sim.result.get("winner_team_id", -1)) == 0,
		"outcome": str(sim.result.get("outcome", "")),
		"finish_reason": str(sim.result.get("finish_reason", "")),
		"duration": float(sim.result.get("duration", 0.0)),
		"steps": int(sim.result.get("steps", 0)),
		"barrier_hp": int(sim.result.get("barrier_hp", 0)),
	}
	if collect_stats:
		out["stats"] = _action_stats(sim)
	return out

func _action_stats(sim: CombatSimulation) -> Dictionary:
	var action_counts: Dictionary = {}
	var cast_skills: Dictionary = {}
	var basic: int = 0
	var pierce: int = 0
	var dash: int = 0
	var shield: int = 0
	var cast_start: int = 0
	var cast_execute: int = 0
	var equipment_trigger: int = 0
	for a in sim.actions:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var t: String = str(a.get("type", ""))
		action_counts[t] = int(action_counts.get(t, 0)) + 1
		if t == "basic_attack":
			basic += 1
		elif t == "basic_attack_pierce":
			pierce += 1
		elif t == "dash":
			dash += 1
		elif t == "ally_shield":
			shield += 1
		elif t == "cast_start":
			cast_start += 1
			var sk: String = str(a.get("skill_id", ""))
			cast_skills[sk] = int(cast_skills.get(sk, 0)) + 1
		elif t == "cast_execute":
			cast_execute += 1
		elif t == "equipment_trigger":
			equipment_trigger += 1
	var log_counts: Dictionary = {}
	for l in sim.battle_log:
		if typeof(l) == TYPE_DICTIONARY:
			var k: String = str(l.get("kind", ""))
			log_counts[k] = int(log_counts.get(k, 0)) + 1
	# 闪避：damage_events 里常见字段（evaded/hit=false 等）——按真实事件字段统计
	var evades: int = 0
	var damage_events_total: int = sim.damage_events.size()
	for ev in sim.damage_events:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		if bool(ev.get("evaded", false)) or bool(ev.get("dodged", false)) or bool(ev.get("miss", false)) or str(ev.get("result", "")) == "evade" or str(ev.get("roll_result", "")) == "evade":
			evades += 1
		if typeof(ev.get("evaded_by")) == TYPE_STRING and str(ev.get("evaded_by")) != "":
			evades += 1
	return {
		"action_types": action_counts, "cast_by_skill": cast_skills, "basic_attacks": basic, "basic_pierce": pierce,
		"dash_count": dash, "ally_shield": shield, "cast_start": cast_start, "cast_execute": cast_execute,
		"equipment_triggers": equipment_trigger, "log_kinds": log_counts, "evades_counted_from_damage_events": evades,
		"damage_events_retained": damage_events_total, "actions_total": sim.actions.size(),
	}

func _agg(results: Array, keep_stats: bool = false) -> Dictionary:
	var wins: int = 0
	var dur: float = 0.0
	var bhp: float = 0.0
	var outcomes: Dictionary = {}
	var reasons: Dictionary = {}
	var stats_sum: Dictionary = {}
	for r in results:
		if bool(r["victory"]):
			wins += 1
		dur += float(r["duration"])
		bhp += float(r["barrier_hp"])
		var key: String = str(r["outcome"]) + ":" + str(r["finish_reason"])
		outcomes[key] = int(outcomes.get(key, 0)) + 1
		if keep_stats and r.has("stats"):
			var st: Dictionary = r["stats"]
			for k in ["basic_attacks", "basic_pierce", "dash_count", "ally_shield", "cast_start", "cast_execute", "equipment_triggers", "actions_total", "damage_events_retained"]:
				stats_sum[k] = int(stats_sum.get(k, 0)) + int(st.get(k, 0)) + 0
			var sk: Dictionary = st.get("cast_by_skill", {})
			for k2 in sk:
				stats_sum["skill:" + str(k2)] = int(stats_sum.get("skill:" + str(k2), 0)) + int(sk[k2])
			var lk: Dictionary = st.get("log_kinds", {})
			for k3 in lk:
				stats_sum["log:" + str(k3)] = int(stats_sum.get("log:" + str(k3), 0)) + int(lk[k3])
	var n: int = maxi(1, results.size())
	var out: Dictionary = {"battles": results.size(), "win_rate": float(wins) / float(n), "avg_duration": dur / float(n), "avg_barrier_hp": bhp / float(n), "outcomes": outcomes}
	if keep_stats and not stats_sum.is_empty():
		for k in stats_sum:
			out["avg_" + str(k)] = float(stats_sum[k]) / float(n)
	return out

func _run_campaign_cell(team_def: Dictionary, campaign_id: String, seeds: int, stats: bool = false) -> Dictionary:
	var waves: Array = _waves_for(campaign_id)
	var parts: Array = _team_participants(team_def)
	var results: Array = []
	var t0: int = Time.get_ticks_msec()
	for i in range(seeds):
		results.append(_run_battle(SEED_BASE + 7000 + i, parts, waves, float(_max_seconds.get(campaign_id, 75.0)), "defend_barrier", stats))
	var agg: Dictionary = _agg(results, stats)
	agg["elapsed_ms"] = Time.get_ticks_msec() - t0
	return agg

func _team(ranks: Array, schools: Array, preset: String = "balanced", bundle_slot: Dictionary = {}, life_guard: bool = false) -> Dictionary:
	return {"ranks": ranks, "schools": schools, "preset": preset, "bundle_by_slot": bundle_slot, "life_guard": life_guard}

func _run() -> void:
	var t_start: int = Time.get_ticks_msec()
	_asc_cfg = _load_json("res://data/ascension.json")
	_inv_cfg = _load_json("res://data/invasion.json")
	_eq_cfg = _load_json("res://data/equipment.json")
	_combat_cfg = _load_json("res://data/combat.json")
	_build_bundles()
	_report["version"] = "0.9.0-audit"
	_report["seed_base"] = SEED_BASE
	_report["note"] = "真实 CombatSimulation；默认 3 人阵型=均衡(+5% 防御)+三人组合阵(同流派+2%防/三派+3%攻防)；结界 Lv.1 420 HP；不修改任何平衡配置。"
	_report["common_equipment_note"] = "普通装备（CharacterInstance.equipment 仅武器/护甲名称，无 attack_bonus/defense_bonus/hp_bonus/crit_bonus 字段）在战斗构建中不提供任何数值加成，因此“普通装备”数值等价于“无装备”；未发现独立传世装备数值。"
	_report["rank_coefficients"] = {"A": _rank_coef("A"), "S": _rank_coef("S"), "SS": _rank_coef("SS"), "SSR": _rank_coef("SSR"), "UR": _rank_coef("UR")}
	_report["ascended_stat_multiplier"] = float(_asc_cfg.get("ascended_stat_multiplier", 1.5))
	# 1) 评级/人数矩阵 × 3 战役
	var rank_teams: Array = [
		{"id": "1A", "ranks": ["A"], "schools": ["sword"]},
		{"id": "2A", "ranks": ["A", "A"], "schools": ["sword", "sword"]},
		{"id": "3A", "ranks": ["A", "A", "A"], "schools": ["sword", "sword", "sword"]},
		{"id": "3S", "ranks": ["S", "S", "S"], "schools": ["sword", "sword", "sword"]},
		{"id": "3SS", "ranks": ["SS", "SS", "SS"], "schools": ["sword", "sword", "sword"]},
		{"id": "3SSR", "ranks": ["SSR", "SSR", "SSR"], "schools": ["sword", "sword", "sword"]},
		{"id": "3UR", "ranks": ["UR", "UR", "UR"], "schools": ["sword", "sword", "sword"]},
		{"id": "mixed_A_S_SS", "ranks": ["A", "S", "SS"], "schools": ["sword", "body", "mage"]},
	]
	var rank_matrix: Dictionary = {}
	for rt in rank_teams:
		var tid: String = str(rt["id"])
		rank_matrix[tid] = {}
		for cid in CAMPAIGNS:
			rank_matrix[tid][cid] = _run_campaign_cell(_team(rt["ranks"], rt["schools"]), cid, 40, tid in ["1A", "3A", "mixed_A_S_SS"])
		print("[audit09 balance] rank %s done (%d ms)" % [tid, Time.get_ticks_msec() - t_start])
	_report["rank_matrix"] = rank_matrix
	_report["rank_teams"] = rank_teams
	# 2) 流派组合（3A 三同名流派 / 三流派混合）
	var school_teams: Array = [
		{"id": "mono_sword", "schools": ["sword", "sword", "sword"]},
		{"id": "mono_body", "schools": ["body", "body", "body"]},
		{"id": "mono_mage", "schools": ["mage", "mage", "mage"]},
		{"id": "mono_poison", "schools": ["poison", "poison", "poison"]},
		{"id": "mixed_sword_body_mage", "schools": ["sword", "body", "mage"]},
		{"id": "mixed_body_mage_poison", "schools": ["body", "mage", "poison"]},
	]
	var school_matrix: Dictionary = {}
	for st in school_teams:
		var sid: String = str(st["id"])
		school_matrix[sid] = {}
		for cid in CAMPAIGNS:
			school_matrix[sid][cid] = _run_campaign_cell(_team(["A", "A", "A"], st["schools"]), cid, 40, sid == "mono_sword")
		print("[audit09 balance] school %s done (%d ms)" % [sid, Time.get_ticks_msec() - t_start])
	_report["school_matrix"] = school_matrix
	_report["school_teams"] = school_teams
	# 3) 阵型（3A 剑修）
	var formation_matrix: Dictionary = {}
	for preset in ["balanced", "assault", "guard", "custom"]:
		formation_matrix[preset] = {}
		for cid in CAMPAIGNS:
			formation_matrix[preset][cid] = _run_campaign_cell(_team(["A", "A", "A"], ["sword", "sword", "sword"], preset), cid, 60)
	_report["formation_matrix"] = formation_matrix
	print("[audit09 balance] formation done (%d ms)" % (Time.get_ticks_msec() - t_start))
	# 4) 超品装备（2A vs 黑潮；3A vs 天魔统领），单件装备挂在前卫（真实最简：只有 1 名飞升者携带）
	var item_ids: Array = ["__none__"]
	for def in _eq_cfg.get("items", []):
		item_ids.append(str(def.get("id", "")))
	var equipment_2A_black: Dictionary = {}
	var equipment_3A_overlord: Dictionary = {}
	for iid in item_ids:
		var bundle_map: Dictionary = {} if iid == "__none__" else {"front": iid}
		equipment_2A_black[iid] = _run_campaign_cell(_team(["A", "A"], ["sword", "sword"], "balanced", bundle_map), "black_tide", 60)
		equipment_3A_overlord[iid] = _run_campaign_cell(_team(["A", "A", "A"], ["sword", "sword", "sword"], "balanced", bundle_map), "demon_overlord", 30)
	_report["equipment_2A_vs_black_tide"] = equipment_2A_black
	_report["equipment_3A_vs_demon_overlord"] = equipment_3A_overlord
	_report["equipment_single_front_note"] = "每格只有前卫携带该件超品道具（单一归属，不是全队生效；星河阵盘/长明灯的结界被动在单件测试中按携带者 bundle 生效范围需以真实装备管线的 get_barrier_bundle 为准）。"
	print("[audit09 balance] equipment done (%d ms)" % (Time.get_ticks_msec() - t_start))
	# 5) 护命 有/无
	var lifeguard: Dictionary = {}
	for lg in [false, true]:
		var key: String = "life_guard" if lg else "no_life_guard"
		lifeguard[key] = {}
		for cid in CAMPAIGNS:
			lifeguard[key][cid] = _run_campaign_cell(_team(["A", "A", "A"], ["sword", "sword", "sword"], "balanced", {}, lg), cid, 40)
		lifeguard[key]["1A_vs_void_scout"] = _run_campaign_cell(_team(["A"], ["sword"], "balanced", {}, lg), "void_scout", 80)
		lifeguard[key]["1A_vs_black_tide"] = _run_campaign_cell(_team(["A"], ["sword"], "balanced", {}, lg), "black_tide", 40)
	_report["life_guard_matrix"] = lifeguard
	# 6) 1v1 流派克制（无结界，直接对决，defeat_all）
	var duel_matrix: Dictionary = {}
	var duel_count: int = 0
	for s1 in SCHOOLS:
		duel_matrix[s1] = {}
		for s2 in SCHOOLS:
			if s1 == s2:
				continue
			var results: Array = []
			for i in range(60):
				var parts: Array = [
					_asc_data("a", "A", "front", s1, {}, false),
					_asc_data("b", "A", "front", s2, {}, false),
				]
				(parts[1] as Dictionary)["team_id"] = 1
				results.append(_run_battle(SEED_BASE + 9000 + i, parts, [], 40.0, "defeat_all", false))
			var agg: Dictionary = _agg(results)
			duel_matrix[s1][s2] = agg
			duel_count += 1
	_report["duel_1v1_school_matrix"] = {"order": "row=school1(team0) vs col=school2(team1)", "win_rate_for_row": duel_matrix, "pairs": duel_count * 60}
	print("[audit09 balance] done total_ms=%d" % (Time.get_ticks_msec() - t_start))
	_report["elapsed_ms"] = Time.get_ticks_msec() - t_start
	var f: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_report, "  "))
		f.close()
	quit(0)
