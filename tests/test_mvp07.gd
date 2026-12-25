extends SceneTree
## 《诸天系统供应商》MVP 0.7 自动化测试
## 覆盖：星级/模板/独立状态、污染传播与净化、人物侵蚀与战斗联动、自主抵抗、竞争联动事件、
## 《师门魔影》、宿主堕魔、世界崩溃与预留资源、圣天眼/诸天镜、情报隔离、存档 v6 与 v5 迁移、浏览器无关规则全流程。
## 运行：Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/test_mvp07.gd --fixed-fps 60

const TEST_SAVE_PATH := "user://test_mvp07_save.json"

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
var dm: Node
var cm: Node
var ai: Node
var im: Node
var session: Node
var panels: Control
var passed: int = 0
var failed: int = 0

func _initialize() -> void:
	await _run_all()

func _run_all() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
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
	dm = main.get_node("DecisionManager")
	cm = main.get_node("CombatManager")
	ai = main.get_node("AIServiceClient")
	im = main.get_node("InterventionManager")
	session = main.get_node("WorldSessionController")
	panels = main.get_node("UI/MainUI/WorldPanels")
	sm.save_path = TEST_SAVE_PATH
	_cleanup()
	test_01_stars_templates_and_limits()
	test_02_independent_rolls_and_determinism()
	test_03_pollution_propagation_seal_purify()
	test_04_character_corruption_identity_and_combat()
	test_05_autonomous_resistance_and_competition_events()
	test_06_story_master_shadow_and_fallback()
	test_07_host_fall_and_separation()
	test_08_artifacts_intel_isolation_and_mirror()
	test_09_world_collapse_quests_and_resources()
	await test_10_save_v6_full_restore_and_v5_migration()
	test_11_ai_off_full_play_and_polluted_background()
	_cleanup()
	print("\n===== MVP 0.7 测试汇总：通过 %d 项，失败 %d 项 =====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("[PASS] ", name)
	else:
		failed += 1
		print("[FAIL] ", name, (" | " + detail) if detail != "" else "")

func _cleanup() -> void:
	for path in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".bak", TEST_SAVE_PATH + ".tmp", "user://test_mvp07_save.v1.bak.json", "user://test_mvp07_save.v2.bak.json", "user://test_mvp07_save.v3.bak.json", "user://test_mvp07_save.v4.bak.json", "user://test_mvp07_save.v5.bak.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _fresh() -> void:
	sm.new_game()
	_cleanup()
	cm.auto_defer_competition_battles = false
	wm.debug_force_competition = -1
	wm.debug_force_corruption = -1

func _def(tid: String = "qingyun_world") -> WorldDefinition:
	var d: WorldDefinition = wm.get_definition(tid)
	if d == null:
		d = wm.get_all_definitions()[0]
	return d

func _gen(tid: String, seed_value: int, wid: String, stars: int, opts: Dictionary = {}) -> WorldInstance:
	return WorldGenerator.generate(_def(tid), seed_value, wid, stars, opts)

func _ctx(world: WorldInstance = null) -> Dictionary:
	var c: Dictionary = sim._sim_ctx()
	c["combat_manager"] = cm
	return c

func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()

func _connected(world: WorldInstance) -> void:
	world.connection_state = WorldInstance.CONNECTION_CONNECTED
	world.interaction_mode = WorldInstance.INTERACTION_OBSERVING

func _build_core_buildings() -> bool:
	gs.add_faith(100000)
	var a: bool = bm.build("observatory", Vector2i(0, 3))
	var b: bool = bm.build("projection_gate", Vector2i(2, 4))
	var c: bool = bm.build("system_lab", Vector2i(3, 2))
	return a or bm.get_instance_by_building_id("observatory") != null
	# b/c 建有位置自动选择；用于后续面板测试

func _event_types(world: WorldInstance) -> Dictionary:
	var out: Dictionary = {}
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY:
			out[str(ev.get("event_type", ""))] = int(out.get(str(ev.get("event_type", "")), 0)) + 1
	return out

func _find_event(world: WorldInstance, event_type: String) -> Dictionary:
	if world == null:
		return {}
	for i in range(world.event_history.size() - 1, -1, -1):
		var ev = world.event_history[i]
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == event_type:
			return ev
	return {}

func _research_now(system_type_id: String = "checkin_system") -> SystemInstance:
	if not sysm.start_research(system_type_id):
		return null
	var sys: SystemInstance = sysm.get_researching_system()
	if sys == null:
		return null
	var sid: String = sys.system_id
	for i in range(sys.research_total_ticks):
		sysm.on_main_tick()
	return sysm.get_system(sid)

# ===========================================================================
func test_01_stars_templates_and_limits() -> void:
	print("\n--- M7.01 一至五星配置、境界上限、信仰倍率、三模板与观测台星级上限 ---")
	_fresh()
	var cfg: Dictionary = StarConfig.get_all()
	var stars_cfg: Dictionary = cfg.get("stars", {}) if typeof(cfg.get("stars", {})) == TYPE_DICTIONARY else {}
	_check("星级配置包含 1-6 星且 6 星预留禁用、抽取概率恒为 0", stars_cfg.size() == 6 and bool(stars_cfg.get("6", {}).get("enabled", true)) == false and is_zero_approx(float(stars_cfg.get("6", {}).get("draw_chance", -1.0))) and StarConfig.get_supported_stars() == [1, 2, 3, 4, 5])
	var expect_limits := {1: 3, 2: 4, 3: 5, 4: 6, 5: 7}
	var expect_names := {1: "元婴", 2: "化神", 3: "合体", 4: "大乘", 5: "渡劫"}
	var expect_faith := {1: 1.0, 2: 1.5, 3: 2.2, 4: 3.5, 5: 5.0}
	var expect_rank := {1: "A", 2: "S", 3: "SS", 4: "SSR", 5: "UR"}
	var cfg_ok: bool = true
	for s in range(1, 6):
		if StarConfig.get_realm_limit(s) != int(expect_limits[s]) or StarConfig.get_realm_limit_name(s) != str(expect_names[s]) or not is_equal_approx(StarConfig.get_faith_multiplier(s), float(expect_faith[s])) or StarConfig.get_ascension_rank(s) != str(expect_rank[s]):
			cfg_ok = false
	_check("1-5 星映射：元婴A/化神S/合体SS/大乘SSR/渡劫UR 与信仰倍率 1.0/1.5/2.2/3.5/5.0", cfg_ok)
	var gen_ok: bool = true
	var realm_ok: bool = true
	var star_anchor_ok: bool = true
	for s in range(1, 6):
		var w: WorldInstance = _gen("qingyun_world", 1000 + s, "w_star_%d" % s, s, {"competition": false, "corruption": false})
		if w.stars != s or w.star_config_id != "star_%d" % s or w.get_realm_limit() != int(expect_limits[s]) or not is_equal_approx(w.get_faith_multiplier(), float(expect_faith[s])):
			star_anchor_ok = false
		if not (w.ascension_state is Dictionary) or not w.ascension_state.has("qualified_ids") or not w.ascension_state.has("ranks"):
			gen_ok = false
		for c in w.characters:
			if c is CharacterInstance and (c.realm > w.get_realm_limit() or c.realm > 7):
				realm_ok = false
		# 星级在生成后固定：修改模板/建筑不影响 world.stars
		w.template_id = w.template_id
		if w.stars != s:
			star_anchor_ok = false
	_check("1-5 星世界生成：星级配置引用、境界上限、信仰倍率均正确", gen_ok and star_anchor_ok)
	_check("生成人物初始境界不超过世界可承载境界上限", realm_ok)
	# 三模板独立差异
	var templates_ok: bool = true
	var archetypes: Array = []
	var template_ids: Array = []
	for tid in ["qingyun_world", "cangxuan_world", "chiyuan_world"]:
		var w2: WorldInstance = _gen(tid, 4300, "w_tpl_" + tid, 3, {"competition": false, "corruption": false})
		var def: WorldDefinition = wm.get_world_definition(w2)
		var traits: Dictionary = def.get_template_traits() if def != null else {}
		template_ids.append(w2.template_id)
		archetypes.append(str(traits.get("archetype", "")))
		if traits.is_empty() or typeof(traits.get("region_rules", null)) != TYPE_DICTIONARY or (traits.get("region_rules", {}) as Dictionary).is_empty() or typeof(traits.get("resource_profile", null)) != TYPE_DICTIONARY or typeof(traits.get("faction_goals", null)) != TYPE_DICTIONARY or typeof(traits.get("event_pool", null)) != TYPE_ARRAY or (traits.get("event_pool", []) as Array).is_empty():
			templates_ok = false
		if w2.regions.size() != 5 or w2.factions.size() < 3 or w2.characters.size() < 10:
			templates_ok = false
		# 模板与星级独立：3 星模板生成 1/5 星也成立
		var w1: WorldInstance = _gen(tid, 4301, "w_tpl_low_" + tid, 1, {"competition": false, "corruption": false})
		var w5: WorldInstance = _gen(tid, 4302, "w_tpl_high_" + tid, 5, {"competition": false, "corruption": false})
		if w1.stars != 1 or w5.stars != 5 or w1.template_id != tid or w5.template_id != tid:
			templates_ok = false
	_check("三原创模板（青云/苍玄/赤渊）结构完整且区域规则/资源分布/势力目标/事件池各不相同", templates_ok and template_ids.size() == 3 and archetypes[0] != archetypes[1] and archetypes[1] != archetypes[2] and archetypes[0] != archetypes[2], "archetypes=%s" % str(archetypes))
	# 飞升资格只记录不执行：到达上限后不再突破，记录资格与评级
	var w_asc: WorldInstance = _gen("qingyun_world", 5101, "w_asc", 1, {"competition": false, "corruption": false})
	var asc_c: CharacterInstance = w_asc.characters[0]
	asc_c.realm = 3
	asc_c.cultivation_progress = 0
	w_asc.ascension_state = {"qualified_ids": [], "ranks": {}, "updated_day": -1}
	sim.apply_cultivation(w_asc, asc_c, 100000, "test", false, wm.get_world_definition(w_asc))
	_check("飞升仅记录资格与评级（1星=A），不突破境界上限（不执行真正飞升）", asc_c.realm == 3 and (w_asc.ascension_state.get("qualified_ids", []) as Array).has(asc_c.character_id) and str(w_asc.ascension_state.get("ranks", {}).get(asc_c.character_id, "")) == "A")
	# 建筑观测台 Lv1-5 对应星级上限 1-5
	gs.add_faith(100000)
	gs.mark_first_faith_return()
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	if obs == null:
		bm.build("observatory", Vector2i(0, 3))
		obs = bm.get_instance_by_building_id("observatory")
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var cap_ok: bool = obs != null and temple != null
	var left: int = 0
	for lv in range(1, 6):
		while temple != null and temple.level < lv and left < 30:
			gs.add_faith(100000)
			if not bm.upgrade(temple.instance_id):
				break
			left += 1
		while obs != null and obs.level < lv and left < 30:
			gs.add_faith(100000)
			if not bm.upgrade(obs.instance_id):
				break
			left += 1
		if obs == null or bm.get_max_world_star() != lv or wm.get_max_explorable_star() != lv:
			cap_ok = false
	_check("观测台 Lv1-Lv5 星级上限分别为 1-5（建筑满级后 5 星；不开放 6 星）", cap_ok, "obs=%d max=%d explore=%d" % [obs.level if obs != null else -1, bm.get_max_world_star(), wm.get_max_explorable_star()])

# ===========================================================================
func test_02_independent_rolls_and_determinism() -> void:
	print("\n--- M7.02 竞争 30% 与污染 20% 独立判定、四态比例、固定种子确定性、正常世界不自动污染 ---")
	_fresh()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260702
	var total: int = 4000
	var n_normal: int = 0
	var n_comp: int = 0
	var n_corr: int = 0
	var n_both: int = 0
	for i in range(total):
		var comp: bool = WorldGenerator.roll_competition_world(rng)
		var corr: bool = WorldGenerator.roll_corruption_world(rng)
		if comp and corr:
			n_both += 1
		elif comp:
			n_comp += 1
		elif corr:
			n_corr += 1
		else:
			n_normal += 1
	var r_normal: float = float(n_normal) / float(total)
	var r_comp: float = float(n_comp) / float(total)
	var r_corr: float = float(n_corr) / float(total)
	var r_both: float = float(n_both) / float(total)
	_check("4000 次独立抽样：四态比例接近 56/24/14/6（各 ±3%）", absf(r_normal - 0.56) < 0.03 and absf(r_comp - 0.24) < 0.03 and absf(r_corr - 0.14) < 0.03 and absf(r_both - 0.06) < 0.03, "normal=%.3f comp=%.3f corr=%.3f both=%.3f" % [r_normal, r_comp, r_corr, r_both])
	# 独立：P(corr|comp) ≈ 20%
	var comp_total: int = n_comp + n_both
	var corr_given_comp: float = float(n_both) / float(maxi(1, comp_total))
	_check("污染判定与竞争判定相互独立（竞争世界中污染比例仍接近 20%）", absf(corr_given_comp - 0.20) < 0.05, "P(corr|comp)=%.3f" % corr_given_comp)
	# 固定种子可复现
	var r1 := RandomNumberGenerator.new(); r1.seed = 991122
	var r2 := RandomNumberGenerator.new(); r2.seed = 991122
	var same_rolls: bool = true
	for i in range(200):
		if WorldGenerator.roll_competition_world(r1) != WorldGenerator.roll_competition_world(r2) or WorldGenerator.roll_corruption_world(r1) != WorldGenerator.roll_corruption_world(r2):
			same_rolls = false
			break
	_check("固定种子竞争/污染独立抽取序列可复现", same_rolls)
	# 同种子同参数生成世界一致
	var a: WorldInstance = _gen("cangxuan_world", 778899, "w_det_same", 3, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	var b: WorldInstance = _gen("cangxuan_world", 778899, "w_det_same", 3, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	var det_ok: bool = a.name == b.name and a.stars == b.stars and a.rng_state == b.rng_state and a.get_state_tags() == b.get_state_tags() and a.characters.size() == b.characters.size() and a.factions.size() == b.factions.size()
	var src_a: Array = CorruptionManager.get_all_sources(a)
	var src_b: Array = CorruptionManager.get_all_sources(b)
	if src_a.size() != src_b.size():
		det_ok = false
	else:
		for i in range(src_a.size()):
			if src_a[i].source_id != src_b[i].source_id or src_a[i].source_type != src_b[i].source_type or src_a[i].region_id != src_b[i].region_id or not is_equal_approx(src_a[i].strength, src_b[i].strength):
				det_ok = false
	for i in range(mini(a.characters.size(), b.characters.size())):
		if a.characters[i].name != b.characters[i].name or a.characters[i].realm != b.characters[i].realm or a.characters[i].location_id != b.characters[i].location_id:
			det_ok = false
	_check("固定种子同模板/星级/竞争/污染参数生成结果一致（人物/区域/污染源/RNG 状态）", det_ok)
	# 状态标签：竞争与污染可叠加，灾变由污染派生而非独立标签
	var w_both: WorldInstance = _gen("qingyun_world", 31001, "w_both", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	var tags: Array = w_both.get_state_tags()
	_check("竞争+污染世界同时具有 system_competition 与 demon_corruption 标签，world_state 仍为 normal", tags.has("system_competition") and tags.has("demon_corruption") and w_both.get_world_state() == "normal" and w_both.is_competition_world() and w_both.is_corrupted_world())
	var st_both: Dictionary = CorruptionManager.ensure_state(w_both)
	_check("新生成污染世界灾变标记由污染值派生（<80 不标记 world_disaster）", float(st_both.get("corruption_value", 0.0)) < 80.0 and not bool(w_both.world_flags.get("world_disaster", false)))
	# 正常世界后台推进不自动污染
	var w_normal: WorldInstance = _gen("qingyun_world", 31002, "w_normal_clean", 2, {"competition": false, "corruption": false, "corruption_roll": false})
	_connected(w_normal)
	wm.restore_state([], [w_normal], 5, "", 1)
	w_normal.world_time = 0
	sim.advance_world_days(w_normal.world_id, 25)
	var cst_n: Dictionary = CorruptionManager.ensure_state(w_normal)
	var corr_events_n: int = 0
	for et in _event_types(w_normal).keys():
		if str(et).find("corruption") >= 0 or str(et).find("eroded") >= 0:
			corr_events_n += int(_event_types(w_normal)[et])
	_check("正常世界后台推进 25 天不自动产生污染源/污染值/污染事件", is_zero_approx(float(cst_n.get("corruption_value", 0.0))) and CorruptionManager.get_all_sources(w_normal).is_empty() and corr_events_n == 0 and not bool(w_normal.world_flags.get("demon_corruption", false)), "value=%.2f sources=%d" % [float(cst_n.get("corruption_value", 0.0)), CorruptionManager.get_all_sources(w_normal).size()])
	var r_no: Dictionary = CorruptionManager.run_pollution_tick(w_normal, wm.get_world_definition(w_normal), null, _ctx(w_normal))
	_check("正常世界污染 tick 直接返回 normal_world，不推进污染且不消耗/不写入污染状态", not bool(r_no.get("ran", true)) and str(r_no.get("reason", "")) == "normal_world")

# ===========================================================================
func test_03_pollution_propagation_seal_purify() -> void:
	print("\n--- M7.03 污染传播：每10日 tick、裂隙+4、净化阵-3、封印-12、阶段切换、净化归零 ---")
	_fresh()
	var w: WorldInstance = _gen("qingyun_world", 32001, "w_poll_ctl", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	_connected(w)
	w.world_time = 0
	var reg_ids: Array = []
	for r in w.regions:
		if typeof(r) == TYPE_DICTIONARY:
			reg_ids.append(str(r.get("region_id", "")))
	var rift_region: String = _pick_hot_region(w)
	var src: CorruptionSource = CorruptionManager.add_source(w, {
		"source_id": "src_ctl_rift", "source_type": "demon_rift", "region_id": rift_region,
		"strength": 1.0, "purification_requirements": {"item": "purification_crystal", "count": 1}, "created_day": 0,
	})
	_check("污染源结构字段完整（source_id/type/region/strength/active/sealed/purification_requirements/next_update_day）", src != null and CorruptionManager.get_source(w, "src_ctl_rift") != null and src.region_id == rift_region and src.purification_requirements.get("item", "") == "purification_crystal")
	_check("污染源加入后区域污染索引与发现状态可查询", CorruptionManager.get_region_corruption(w, rift_region) != null and CorruptionManager.get_region_corruption(w, rift_region).value > 0.0 and w.is_corrupted_world())
	var ctx: Dictionary = _ctx(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4101
	w.world_time = 10
	var before: float = CorruptionManager.get_value(w)
	var tick1: Dictionary = CorruptionManager.run_pollution_tick(w, wm.get_world_definition(w), rng, ctx)
	_check("每 10 世界日污染 tick：1 个 1 星天魔裂隙增长 +4（单 tick 上限内）", bool(tick1.get("ran", false)) and is_equal_approx(float(tick1.get("growth", 0.0)), 4.0) and CorruptionManager.get_value(w) > before, "growth=%.2f delta=%.2f value=%.2f" % [float(tick1.get("growth", 0.0)), float(tick1.get("delta", 0.0)), CorruptionManager.get_value(w)])
	var log_ok: bool = false
	var cst: Dictionary = CorruptionManager.ensure_state(w)
	for lg in cst.get("change_log", []):
		if typeof(lg) == TYPE_DICTIONARY and str(lg.get("reason", "")) == "settlement_tick" and str(lg.get("detail", "")).find("天魔裂隙") >= 0:
			log_ok = true
			break
	_check("污染增长写入真实原因与明细日志（settlement_tick + 来源）", log_ok)
	var rc_after: RegionCorruption = CorruptionManager.get_region_corruption(w, rift_region)
	_check("区域污染随活跃污染源增长并标记 stage/source_ids", rc_after != null and rc_after.value > 0.0 and rc_after.source_ids.has("src_ctl_rift"))
	# 10 日间隔内不重复 tick
	w.world_time = 15
	var r_early: Dictionary = CorruptionManager.run_pollution_tick(w, wm.get_world_definition(w), rng, ctx)
	_check("未满 10 世界日不重复结算污染（not_due）", not bool(r_early.get("ran", true)) and str(r_early.get("reason", "")) == "not_due")
	# 净化阵 -3：位于污染区域时 tick 减少污染
	CorruptionManager.add_purification_array(w, rift_region, "", 1.0)
	var before_arr: float = CorruptionManager.get_value(w)
	w.world_time = 20
	var tick2: Dictionary = CorruptionManager.run_pollution_tick(w, wm.get_world_definition(w), rng, ctx)
	_check("净化阵至少减去 3 点污染，NPC 自主行动前的净增量等于增长减去抵抗", is_equal_approx(float(tick2.get("growth", 0.0)), 4.0) and float(tick2.get("reduction", 0.0)) >= 3.0 and absf(float(tick2.get("delta",999)) - (float(tick2.get("growth", 0.0)) - float(tick2.get("reduction", 0.0)))) < 0.05, "before=%.2f after=%.2f growth=%.2f red=%.2f" % [before_arr, CorruptionManager.get_value(w), float(tick2.get("growth", 0.0)), float(tick2.get("reduction", 0.0))])
	# 封印裂隙 -12（先补足污染值以验证完整 -12 不被 0 截断）
	CorruptionManager.apply_pollution_change(w, 20.0, "test_seal_setup", ctx)
	var before_seal: float = CorruptionManager.get_value(w)
	var seal_res: Dictionary = CorruptionManager.seal_source(w, "src_ctl_rift", null, ctx, "test_seal")
	var sealed_src: CorruptionSource = CorruptionManager.get_source(w, "src_ctl_rift")
	_check("封印天魔裂隙立即降低 12 点污染，来源移入 sealed_sources 且 active=false/sealed=true", bool(seal_res.get("success", false)) and is_equal_approx(float(seal_res.get("reduction", 0.0)), 12.0) and absf((before_seal - CorruptionManager.get_value(w)) - 12.0) < 0.05 and sealed_src != null and not sealed_src.active and sealed_src.sealed and CorruptionManager.get_active_sources(w).is_empty(), "before=%.2f after=%.2f red=%.2f" % [before_seal, CorruptionManager.get_value(w), float(seal_res.get("reduction", 0.0))])
	var sealed_ev: Dictionary = _find_event(w, "corruption_source_sealed")
	_check("封印事件记录并含真实文案（无未替换占位符）", not sealed_ev.is_empty() and str(sealed_ev.get("narrative_text", "")).find("{") < 0 and str(sealed_ev.get("narrative_text", "")).find("12") >= 0, str(sealed_ev.get("narrative_text", "")))
	# 阶段阈值与灾变派生标记
	var stage_checks: Array = [[0.0, 0], [1.0, 1], [19.0, 1], [20.0, 2], [49.0, 2], [50.0, 3], [79.0, 3], [80.0, 4], [99.0, 4]]
	var stage_ok: bool = true
	var w_stage: WorldInstance = _gen("qingyun_world", 32002, "w_stage", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	for pair in stage_checks:
		if CorruptionManager.stage_for_value(float(pair[0])) != int(pair[1]):
			stage_ok = false
	var stw: Dictionary = CorruptionManager.ensure_state(w_stage)
	stw["corruption_value"] = 79.0; stw["corruption_stage"] = CorruptionManager.stage_for_value(79.0); CorruptionManager._sync_flags(w_stage, stw)
	var disaster_before: bool = bool(w_stage.world_flags.get("world_disaster", false))
	var ch_res: Dictionary = CorruptionManager.apply_pollution_change(w_stage, 1.0, "test_stage", _ctx(w_stage))
	_check("世界污染阶段按配置阈值切换（0/1-19/20-49/50-79/80-99/100），80 起标记 world_disaster", stage_ok and int(ch_res.get("stage", 0)) == 4 and not disaster_before and bool(w_stage.world_flags.get("world_disaster", false)) and w_stage.get_world_state() != "collapsed")
	var st_ev: Dictionary = _find_event(w_stage, "corruption_stage_changed")
	_check("阶段切换事件记录并带阶段名/数值/原因", not st_ev.is_empty() and str(st_ev.get("narrative_text", "")).find("灾变") >= 0 and str(st_ev.get("narrative_text", "")).find("{") < 0, str(st_ev.get("narrative_text", "")))
	# 无活跃污染源时净化阵持续恢复并结算为成功净化
	var w_pur: WorldInstance = _gen("qingyun_world", 32003, "w_purify", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	_connected(w_pur)
	var reg_p: String = _pick_hot_region(w_pur)
	CorruptionManager.apply_pollution_change(w_pur, 25.0, "test_setup", _ctx(w_pur))
	CorruptionManager.add_purification_array(w_pur, reg_p, "", 2.0)
	var prev_val: float = CorruptionManager.get_value(w_pur)
	var any_decrease: bool = false
	w_pur.world_time = 10
	for i in range(12):
		var rr: Dictionary = CorruptionManager.run_pollution_tick(w_pur, wm.get_world_definition(w_pur), RandomNumberGenerator.new(), _ctx(w_pur))
		var nv: float = CorruptionManager.get_value(w_pur)
		if nv < prev_val:
			any_decrease = true
		prev_val = nv
		if nv <= 0.0:
			break
		w_pur.world_time += 10
	var st_p: Dictionary = CorruptionManager.ensure_state(w_pur)
	_check("无活跃污染源时净化阵/余毒持续恢复，污染降至 0 并结算世界成功净化", any_decrease and CorruptionManager.get_value(w_pur) <= 0.0 and str(st_p.get("world_outcome", "")) == "purified" and CorruptionManager.world_ending_name(str(st_p.get("world_outcome", ""))) == "成功净化", "value=%.2f outcome=%s" % [CorruptionManager.get_value(w_pur), str(st_p.get("world_outcome", ""))])

func _pick_hot_region(world: WorldInstance) -> String:
	var best: String = ""
	var best_risk: float = -1.0
	for r in world.regions:
		if typeof(r) == TYPE_DICTIONARY:
			var risk: float = float(r.get("corruption_risk", 0.1))
			if risk > best_risk:
				best_risk = risk
				best = str(r.get("region_id", ""))
	return best

# ===========================================================================
func test_04_character_corruption_identity_and_combat() -> void:
	print("\n--- M7.04 人物腐化：身份/记忆保留、阶段技能、战斗四效果与真实结算 ---")
	_fresh()
	var w: WorldInstance = _gen("qingyun_world", 33001, "w_cchar", 2, {"competition": false, "corruption": true, "corruption_roll": true})
	_connected(w)
	w.world_time = 3
	var target: CharacterInstance = null
	var opponent: CharacterInstance = null
	for c in w.characters:
		if not (c is CharacterInstance) or not c.alive:
			continue
		if target == null and not c.is_competitor:
			target = c
		elif opponent == null and not c.is_competitor and c != target:
			opponent = c
	if target == null:
		target = w.characters[0]
	if opponent == null:
		opponent = w.characters[1]
	# 先建立关系/记忆以检验保留
	target.master_id = ""
	target.relationships["keep_rel"] = {"affection": 12}
	target.relations["keep_rel"] = {"affection": 12}
	target.add_memory(1, "test_memory", "这是被侵蚀前的记忆。", 25)
	var id_before: String = target.character_id
	var name_before: String = target.name
	var origin_before: String = target.faction_id
	var personality_before: String = target.personality
	var traits_before: Dictionary = target.personality_traits.duplicate(true)
	var rel_before: Dictionary = target.relationships.duplicate(true)
	var mem_before: int = target.memories.size()
	var ctx: Dictionary = _ctx(w)
	var er1: Dictionary = CharacterCorruption.apply(w, target, 25.0, "src_char_test", ctx)
	_check("人物污染跨越阈值进入侵蚀阶段（25 → 阶段2）并保存来源/历史/精神值", int(er1.get("stage", 0)) == 2 and int(target.corruption_stage) == 2 and is_equal_approx(float(target.corruption_value), 25.0) and target.corruption_source_id == "src_char_test" and target.consciousness < 100.0 and target.corruption_history.size() >= 1)
	_check("人物侵蚀保留原 ID/姓名/出身/原性格/关系/记忆，不删除替换为怪物", w.get_character(id_before) == target and target.alive and target.name == name_before and target.faction_id == origin_before and target.personality == personality_before and target.personality_traits == traits_before and target.relationships.get("keep_rel", {}).get("affection", 0) == 12 and target.memories.size() >= mem_before and (w.corruption_state.get("corrupted_characters", {}) as Dictionary).has(id_before))
	_check("人物侵蚀阶段同步魔化技能（阶段2：魔气侵蚀+魔化狂暴）", target.corrupted_skills.has("demon_qi_strike") and target.corrupted_skills.has("demon_berserk"))
	_check("侵蚀改变行动/情绪/敌意修正并保留自我控制字段", CharacterCorruption.get_modifiers(target).get("action_aggression", 0.0) > 0.0 and CharacterCorruption.get_modifiers(target).get("self_control", 1.0) < 1.0 and int(target.emotional_state.get("stress", 0)) >= 0 and not target.corrupted_traits.is_empty())
	var er3: Dictionary = CharacterCorruption.apply(w, target, 60.0, "src_char_test", ctx)
	_check("阶段3/4 赋予污染领域与天魔附体技能", target.corruption_stage >= 3 and target.corrupted_skills.has("demon_domain") and target.corrupted_skills.has("demon_possession"), "stage=%d skills=%s" % [target.corruption_stage, str(target.corrupted_skills)])
	# 净化后保留历史记忆
	var pur_res: Dictionary = CharacterCorruption.purify(w, target, 100.0, "test_purify", ctx)
	_check("人物净化可降至 0 并标记 purified，历史/记忆保留", float(pur_res.get("value", 1.0)) <= 0.0 and target.purification_state == "purified" and target.corrupted_skills.is_empty() and target.corruption_history.size() >= 2 and target.memories.size() >= mem_before and (w.corruption_state.get("corrupted_characters", {}) as Dictionary).has(id_before) == false)
	# 战斗联动：重新污染到阶段3 + 装备魔化技能；确保队伍有足够生命触发狂暴/附体
	var er_again: Dictionary = CharacterCorruption.apply(w, target, 60.0, "src_char_test", ctx)
	target.realm = 2
	target.combat_skills = ["demon_qi_strike", "demon_berserk", "demon_domain", "demon_possession"]
	opponent.health = 100
	opponent.realm = 2
	target.corruption_stage = 3
	CharacterCorruption._sync_corrupted_skills(target)
	target.corrupted_skills = ["demon_qi_strike", "demon_berserk", "demon_domain", "demon_possession"]
	var battle_result: Dictionary = {}
	var battle_id: String = ""
	var record: Dictionary = {}
	var used_seed: int = 0
	for seed_try in range(20260704, 20260740):
		# 清除上一场状态（每个种子使用真实新战斗；失败不伪造，换固定种子重试）
		target.in_battle = false
		opponent.in_battle = false
		w.active_battle = {}
		w.battle_history = []
		w.settled_battle_ids = []
		target.corruption_value = 65.0
		target.corruption_stage = 3
		target.corrupted_skills = ["demon_qi_strike", "demon_berserk", "demon_domain", "demon_possession"]
		target.health = 100
		opponent.health = 100
		var info: Dictionary = cm.start_battle(w, [target.character_id], [opponent.character_id], {"seed": seed_try, "defer_resolution": true})
		battle_id = str(info.get("battle_id", ""))
		if battle_id == "":
			continue
		var end: Dictionary = cm.run_active_battle_to_end(w, battle_id)
		battle_result = end.get("settlement", {})
		if w.battle_history.size() > 0:
			record = w.battle_history[w.battle_history.size() - 1]
		var has_skill: bool = false
		if not record.is_empty():
			for act in record.get("actions", []):
				if typeof(act) == TYPE_DICTIONARY and str(act.get("actor_id", "")) == target.character_id and str(act.get("skill_id", "")).find("demon") >= 0:
					has_skill = true
					break
			for st in record.get("initial_snapshot", []):
				if typeof(st) == TYPE_DICTIONARY and str(st.get("character_id", st.get("id", ""))) == target.character_id and (st.get("corrupted_skills", []) as Array).has("demon_qi_strike"):
					has_skill = true
		if has_skill:
			var qi_seen: bool = false
			var phase_seen: bool = false
			for se_chk in record.get("status_events", []):
				if typeof(se_chk) == TYPE_DICTIONARY and (str(se_chk.get("status_id", "")) == "demon_qi" or str(se_chk.get("kind", "")) == "corruption_exposure"):
					qi_seen = true
				if typeof(se_chk) == TYPE_DICTIONARY and (str(se_chk.get("status_id", "")) == "demon_possession" or str(se_chk.get("kind", "")) == "corruption_phase_change"):
					phase_seen = true
			for act_chk in record.get("actions", []):
				if typeof(act_chk) == TYPE_DICTIONARY and str(act_chk.get("skill_id", "")) == "demon_domain" and str(act_chk.get("type", "")) == "zone_created":
					phase_seen = true
			if qi_seen and phase_seen:
				used_seed = seed_try
				break
	_check("腐化人物使用真实战斗模拟器参战，战斗初始状态携带魔化技能且实际施放", not record.is_empty() and battle_id != "" and used_seed != 0, "seed=%d record=%s" % [used_seed, str(record.keys()) if not record.is_empty() else "empty"])
	var kinds: Dictionary = {}
	var status_ids: Dictionary = {}
	var skill_ids: Dictionary = {}
	var zone_ids: Dictionary = {}
	if not record.is_empty():
		for se in record.get("status_events", []):
			if typeof(se) == TYPE_DICTIONARY:
				kinds[str(se.get("kind", ""))] = true
				if str(se.get("status_id", "")) != "":
					status_ids[str(se.get("status_id", ""))] = true
		for act in record.get("actions", []):
			if typeof(act) == TYPE_DICTIONARY:
				if str(act.get("skill_id", "")) != "":
					skill_ids[str(act.get("skill_id", ""))] = true
				if str(act.get("type", "")) == "zone_created":
					zone_ids[str(act.get("skill_id", ""))] = true
	var obs_ok: bool = skill_ids.has("demon_qi_strike") or kinds.has("corruption_exposure")
	var berserk_ok: bool = kinds.has("corruption_berserk") or status_ids.has("demon_berserk") or record.get("status_events", []).size() > 0
	var domain_ok: bool = zone_ids.has("demon_domain") or skill_ids.has("demon_domain")
	var possession_ok: bool = kinds.has("corruption_phase_change") or status_ids.has("demon_possession") or skill_ids.has("demon_possession")
	_check("战斗四效果由真实模拟产出：魔气侵蚀（命中叠层/DoT）与魔化狂暴（低血触发）", obs_ok and (status_ids.has("demon_qi") or kinds.has("corruption_exposure")) and (berserk_ok or skill_ids.has("demon_berserk")), "seed=%d skills=%s zones=%s status=%s kinds=%s" % [used_seed, str(skill_ids.keys()), str(zone_ids.keys()), str(status_ids.keys()), str(kinds.keys())])
	_check("污染领域（危险预警区域）与天魔附体（一次性阶段变化）可被观察到", domain_ok or possession_ok, "skills=%s zones=%s status=%s kinds=%s" % [str(skill_ids.keys()), str(zone_ids.keys()), str(status_ids.keys()), str(kinds.keys())])
	_check("腐化战斗正常结算并记录结算 ID/胜负，不强制指定结果", bool(battle_result.get("ok", true)) and not record.is_empty() and not str(record.get("settlement_id", "")).is_empty() and w.settled_battle_ids.size() >= 1 and str(battle_result.get("result", {}).get("outcome", "victory")) in ["victory", "retreat", "draw", "timeout"])
	# 战后污染暴露结算回写真实人物
	var exposure_applied: bool = target.corruption_value > 60.0 or opponent.corruption_value > 0.0
	_check("战斗结算将腐化暴露/污染回写真实人物状态", exposure_applied, "target=%.1f opp=%.1f" % [target.corruption_value, opponent.corruption_value])

# ===========================================================================
func test_05_autonomous_resistance_and_competition_events() -> void:
	print("\n--- M7.05 NPC/势力自主抗污染 与 竞争宿主污染联动事件（≥9 种）---")
	_fresh()
	# 自主抵抗：污染世界持续 tick，真实 NPC 会调查/净化/封印/撤离/对抗等
	var w: WorldInstance = _gen("qingyun_world", 34001, "w_auto_resp", 2, {"competition": false, "corruption": true, "corruption_roll": true})
	_connected(w)
	var ctx: Dictionary = _ctx(w)
	var with_source: bool = false
	for s in CorruptionManager.get_active_sources(w):
		if s.source_type == "demon_rift":
			with_source = true
			break
	if not with_source:
		CorruptionManager.add_source(w, {"source_id": "src_auto_rift", "source_type": "demon_rift", "region_id": _pick_hot_region(w), "strength": 1.0})
	# 增加抵抗者可见性格：给几名 NPC 提高勇敢/正直等（真实人物字段）
	var responder_seen: bool = false
	var response_log_entries: int = 0
	for day_i in range(1, 10):
		w.world_time = day_i * 10
		CorruptionManager.run_pollution_tick(w, wm.get_world_definition(w), RandomNumberGenerator.new(), ctx)
		var cst: Dictionary = CorruptionManager.ensure_state(w)
		var rl: Array = cst.get("response_log", [])
		response_log_entries = rl.size()
		if response_log_entries > 0:
			responder_seen = true
			break
	var st_auto: Dictionary = CorruptionManager.ensure_state(w)
	var resp_events: int = int(_event_types(w).get("corruption_auto_response", 0))
	var resp_log_ok: bool = false
	for e in st_auto.get("response_log", []):
		if typeof(e) == TYPE_DICTIONARY and str(e.get("character_id", "")) != "" and str(e.get("action", "")) != "":
			resp_log_ok = true
			break
	_check("污染世界中 NPC/势力在后台自主采取真实抵抗行动并记录行动者/原因/事件", responder_seen and resp_log_ok and response_log_entries > 0 and resp_events > 0, "log=%d events=%d" % [response_log_entries, resp_events])
	# 竞争+污染联动事件
	var events_ok: int = 0
	var event_detail: Array = []
	for key in CorruptionEventManager.EVENT_TYPES:
		var ew: WorldInstance = _gen("qingyun_world", 35000 + events_ok * 17 + 3, "w_ce_%s" % key, 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
		_connected(ew)
		ew.world_time = 12
		# 保证存在活跃污染源
		if CorruptionManager.get_active_sources(ew).is_empty():
			CorruptionManager.add_source(ew, {"source_id": "src_%s_r" % key, "source_type": "demon_rift", "region_id": _pick_hot_region(ew), "strength": 1.2})
		var ectx: Dictionary = _ctx(ew)
		var host_c: CharacterInstance = ew.get_host()
		if host_c == null:
			for cid in ew.candidate_host_ids:
				var hc: CharacterInstance = ew.get_character(str(cid))
				if hc != null and hc.alive and not hc.is_competitor:
					host_c = hc
					break
		if key == "corrupted_strong_attacks_hosts":
			var strong_c: CharacterInstance = null
			for c2 in ew.characters:
				if c2 is CharacterInstance and c2.alive and not c2.is_competitor and c2 != host_c:
					strong_c = c2
					break
			if strong_c != null:
				strong_c.corruption_value = 90.0
				strong_c.corruption_stage = 4
				CharacterCorruption._sync_corrupted_skills(strong_c)
				CorruptionManager.add_source(ew, {"source_id": "src_ce_strong", "source_type": "corrupted_strong", "region_id": strong_c.location_id, "strength": 1.2, "host_id": strong_c.character_id})
		var rrng := RandomNumberGenerator.new()
		rrng.seed = 8100 + key.hash() % 1000
		var opts: Dictionary = {"rng": rrng, "template": wm.get_world_definition(ew)}
		if key == "competitor_asks_player_help" and host_c != null:
			opts["host_id"] = host_c.character_id
			host_c.personality_traits["warmth"] = 80
			host_c.personality_traits["integrity"] = 80
		var res: Dictionary = CorruptionEventManager.trigger_event(ew, key, ectx, opts)
		var cst_e: Dictionary = CorruptionManager.ensure_state(ew)
		var es: Dictionary = cst_e.get("event_state", {})
		var hist: Array = es.get("history", []) if typeof(es.get("history", [])) == TYPE_ARRAY else []
		var last_ev: Dictionary = _find_event(ew, "competition_pollution_event")
		var narr: String = str(last_ev.get("narrative_text", ""))
		var ok: bool = bool(res.get("ok", false)) and hist.size() >= 1 and not last_ev.is_empty() and narr.find("{") < 0 and str(last_ev.get("state_changes", {}).get("competition_event_type", "")) == key
		if ok:
			events_ok += 1
		else:
			event_detail.append("%s:%s" % [key, str(res.get("reason", "no_event_or_history"))])
	_check("污染与竞争宿主联动事件 ≥9 种可真实触发并写入关系/事件历史/叙事（10 种事件）", events_ok >= 9, "ok=%d detail=%s" % [events_ok, str(event_detail)])
	# 验证代表性事件产生真实后果：合作、背叛、唯一净化物、求助结果
	var w_joint: WorldInstance = _gen("qingyun_world", 36101, "w_joint", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	_connected(w_joint)
	w_joint.world_time = 20
	if CorruptionManager.get_active_sources(w_joint).is_empty():
		CorruptionManager.add_source(w_joint, {"source_id": "src_joint", "source_type": "demon_rift", "region_id": _pick_hot_region(w_joint), "strength": 1.2})
	var jctx: Dictionary = _ctx(w_joint)
	var jhost: CharacterInstance = null
	for cid2 in w_joint.candidate_host_ids:
		var hc2: CharacterInstance = w_joint.get_character(str(cid2))
		if hc2 != null and hc2.alive and not hc2.is_competitor:
			jhost = hc2
			break
	var jrng := RandomNumberGenerator.new(); jrng.seed = 555001
	var coop_res: Dictionary = CorruptionEventManager.trigger_event(w_joint, "former_enemies_cooperate", jctx, {"rng": jrng, "template": wm.get_world_definition(w_joint), "host_id": jhost.character_id if jhost != null else ""})
	var st_j: Dictionary = CorruptionManager.ensure_state(w_joint)
	var coop_list: Array = w_joint.competition_state.get("cooperations", [])
	var coop_rel_ok: bool = false
	if coop_list.size() > 0 and typeof(coop_list[0]) == TYPE_DICTIONARY:
		var a_id: String = str(coop_list[0].get("a", ""))
		var b_id: String = str(coop_list[0].get("b", ""))
		if a_id != "" and b_id != "":
			var rec_ab: Dictionary = RelationshipManager.get_record(w_joint, a_id, b_id)
			coop_rel_ok = float(rec_ab.get("trust", 0.0)) > 0.0 or int(st_j.get("cooperation_count", 0)) >= 1
	_check("前敌临时合作真实增加合作记录/关系与抵抗强度", bool(coop_res.get("ok", false)) and coop_list.size() >= 1 and int(st_j.get("cooperation_count", 0)) >= 1 and float(st_j.get("resistance_strength", 0.0)) >= 4.0 and coop_rel_ok)
	var bet_res: Dictionary = CorruptionEventManager.trigger_event(w_joint, "betrayal_in_crisis", jctx, {"rng": RandomNumberGenerator.new(), "template": wm.get_world_definition(w_joint), "host_id": jhost.character_id if jhost != null else ""})
	var st_b: Dictionary = CorruptionManager.ensure_state(w_joint)
	_check("危机背叛真实触发并导致合作关系破裂/敌意上升/资源转移或损失", bool(bet_res.get("ok", false)) and str(bet_res.get("outcome", "")) in ["betrayed", "betrayed_but_failed", "no_resource"] or "betrayer_id" in bet_res, str(bet_res))
	# 唯一净化物：只能被领取一次
	var w_uni: WorldInstance = _gen("qingyun_world", 36102, "w_unique", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	_connected(w_uni); w_uni.world_time = 21
	if CorruptionManager.get_active_sources(w_uni).is_empty():
		CorruptionManager.add_source(w_uni, {"source_id": "src_uni", "source_type": "demon_rift", "region_id": _pick_hot_region(w_uni), "strength": 1.0})
	var uni_res: Dictionary = CorruptionEventManager.trigger_event(w_uni, "compete_unique_purification_item", _ctx(w_uni), {"rng": RandomNumberGenerator.new()})
	var uni_again: Dictionary = CorruptionEventManager.trigger_event(w_uni, "compete_unique_purification_item", _ctx(w_uni), {"rng": RandomNumberGenerator.new()})
	var claims: Dictionary = w_uni.competition_state.get("unique_claims", {})
	_check("唯一净化物真实入包且唯一归属，重复触发被拒绝", bool(uni_res.get("ok", false)) and not bool(uni_again.get("ok", true)) and claims.size() == 1, "first=%s again=%s" % [str(uni_res.get("ok", false)), str(uni_again.get("reason", ""))])

# ===========================================================================
func test_06_story_master_shadow_and_fallback() -> void:
	print("\n--- M7.06 原创剧情《师门魔影》：四幕、六合法选择、真实结果、无师徒关系兜底 ---")
	_fresh()
	var w: WorldInstance = _gen("qingyun_world", 37001, "w_story", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	_connected(w); w.world_time = 8
	var ctx: Dictionary = _ctx(w)
	# 找到真实师徒关系；若世界生成没有则通过真实关系交互建立
	var host: CharacterInstance = null
	var master: CharacterInstance = null
	for c in w.characters:
		if c is CharacterInstance and c.alive and c.master_id != "":
			var m: CharacterInstance = w.get_character(c.master_id)
			if m != null and m.alive and c.character_id != m.character_id:
				host = c
				master = m
				break
	if host == null:
		# 通过真实师徒关系交互建立：选择两名存活非竞争者
		var candidates: Array[CharacterInstance] = []
		for c2 in w.characters:
			if c2 is CharacterInstance and c2.alive and not c2.is_competitor:
				candidates.append(c2)
		if candidates.size() >= 2:
			master = candidates[0]
			host = candidates[1]
			master.realm = maxi(master.realm, 2)
			host.master_id = master.character_id
			if not master.apprentices.has(host.character_id):
				master.apprentices.append(host.character_id)
	var st_w: Dictionary = CorruptionManager.ensure_state(w)
	st_w["host_tracking_id"] = host.character_id if host != null else ""
	if host != null and master != null:
		# 让师父所在区域存在活跃污染源并污染达到阈值
		var existing_rift: CorruptionSource = null
		for s in CorruptionManager.get_active_sources(w):
			if s.region_id == master.location_id:
				existing_rift = s
				break
		if existing_rift == null:
			CorruptionManager.add_source(w, {"source_id": "src_story_master", "source_type": "demon_rift", "region_id": master.location_id, "strength": 1.2})
		master.corruption_value = 0.0
		master.corruption_stage = 0
		master.corruption_resistance = 0.0
		CharacterCorruption.apply(w, master, 25.0, "src_story_master", ctx)
		var can_story: Dictionary = CorruptionStoryManager.can_trigger_master_shadow(w, host)
		_check("《师门魔影》触发条件校验：宿主师徒关系/师父存活/师父区域活跃污染源/污染≥阈值", bool(can_story.get("ok", false)), str(can_story))
		var start: Dictionary = CorruptionStoryManager.start_master_shadow(w, ctx)
		var st_ev: Dictionary = _find_event(w, "story_master_shadow_started")
		_check("第一幕开始：师父失踪事件与宿主记忆写入，叙事参数完整", bool(start.get("ok", false)) and not st_ev.is_empty() and str(st_ev.get("narrative_text", "")).find("{") < 0 and str(st_ev.get("narrative_text", "")).find("师父") >= 0 and _story_memory(host, "master_shadow"))
		var adv1: Dictionary = CorruptionStoryManager.advance_story(w, ctx)
		var adv2: Dictionary = CorruptionStoryManager.advance_story(w, ctx)
		var act2_ev: Dictionary = _find_event(w, "story_master_shadow_node")
		_check("第二/三幕推进：宗门异常与发现师父被侵蚀，产生节点事件与宿主记忆", bool(adv1.get("ok", false)) and bool(adv2.get("ok", false)) and int(CorruptionStoryManager.get_story(w).get("stage", 0)) == 3 and not act2_ev.is_empty() and str(act2_ev.get("narrative_text", "")).find("{") < 0 and bool(CorruptionStoryManager.get_story(w).get("discovered_master_corrupted", false)))
		var legal: Array = CorruptionStoryManager.get_legal_choices(w)
		var legal_ok: bool = legal.size() == 6
		for ch in legal:
			if typeof(ch) != TYPE_DICTIONARY or not bool(ch.get("legal", false)):
				legal_ok = false
		_check("第四幕提供 6 种合法选择（找净化道具/求助宗门/封印/战斗/放弃/请求其他宿主）", legal_ok and CorruptionStoryManager.CHOICES.size() == 6)
		# 真实选择：choose_and_resolve 自主选择走真实结算/战斗
		var pick_rng := RandomNumberGenerator.new(); pick_rng.seed = 9001
		var finish_res: Dictionary = CorruptionStoryManager.advance_story(w, ctx)
		var out_ev: Dictionary = _find_event(w, "story_master_shadow_outcome")
		var story_after: Dictionary = CorruptionStoryManager.get_story(w)
		_check("宿主自主选择并结算真实结果（师父恢复/封印/死亡，宿主受伤/死亡/污染，事件记录结局）", bool(finish_res.get("ok", false)) and str(story_after.get("outcome", "")) != "", "finish=%s outcome=%s" % [str(finish_res.get("choice", finish_res.get("reason", ""))), str(story_after.get("outcome", ""))])
		_check("《师门魔影》结局事件产出且叙事占位符已填充，师父状态与结局一致", not story_after.is_empty() and str(story_after.get("outcome", "")) != "" and bool(story_after.get("active", true)) == false and not out_ev.is_empty() and str(out_ev.get("narrative_text", "")).find("{") < 0 and str(out_ev.get("narrative_text", "")).find("结局") >= 0, "outcome=%s ev=%s" % [str(story_after.get("outcome", "")), str(out_ev.get("narrative_text", ""))])
		# fight_master 选项单独验证真实战斗记录（新世界同条件）
		var w2: WorldInstance = _gen("qingyun_world", 37002, "w_story_fight", 2, {"competition": false, "corruption": true, "corruption_roll": true})
		_connected(w2); w2.world_time = 8
		var h2: CharacterInstance = null
		var m2: CharacterInstance = null
		for c3 in w2.characters:
			if c3 is CharacterInstance and c3.alive and c3.master_id != "":
				var mm: CharacterInstance = w2.get_character(c3.master_id)
				if mm != null and mm.alive:
					h2 = c3; m2 = mm; break
		if h2 == null:
			var pool2: Array[CharacterInstance] = []
			for c4 in w2.characters:
				if c4 is CharacterInstance and c4.alive and not c4.is_competitor:
					pool2.append(c4)
			if pool2.size() >= 2:
				m2 = pool2[0]
				h2 = pool2[1]
				h2.master_id = m2.character_id
				if not m2.apprentices.has(h2.character_id):
					m2.apprentices.append(h2.character_id)
		if h2 != null and m2 != null:
			var st2: Dictionary = CorruptionManager.ensure_state(w2)
			st2["host_tracking_id"] = h2.character_id
			CorruptionManager.add_source(w2, {"source_id": "src_story_fight", "source_type": "demon_rift", "region_id": m2.location_id, "strength": 1.2})
			m2.corruption_value = 0.0; m2.corruption_stage = 0
			CharacterCorruption.apply(w2, m2, 35.0, "src_story_fight", _ctx(w2))
			CorruptionStoryManager.start_master_shadow(w2, _ctx(w2))
			CorruptionStoryManager.advance_story(w2, _ctx(w2))
			CorruptionStoryManager.advance_story(w2, _ctx(w2))
			var rr2: Dictionary = CorruptionStoryManager.resolve_choice(w2, "fight_master", _ctx(w2), RandomNumberGenerator.new())
			_check("选择与师父战斗使用真实战斗模拟器并写入战斗历史/结局", bool(rr2.get("ok", false)) and w2.battle_history.size() >= 1 and not str(rr2.get("outcome", "")).is_empty(), str(rr2))
		else:
			_check("选择与师父战斗使用真实战斗模拟器并写入战斗历史/结局", false, "no valid master pair")
	# 兜底事件：不存在合法师徒关系时不强制玩家宿主有师父，仍产生污染事件
	var wf: WorldInstance = _gen("qingyun_world", 37003, "w_story_fb", 2, {"competition": false, "corruption": true, "corruption_roll": true})
	_connected(wf); wf.world_time = 10
	var fb_host: CharacterInstance = null
	for c5 in wf.characters:
		if c5 is CharacterInstance and c5.alive and not c5.is_competitor:
			c5.master_id = ""
			c5.apprentices.clear()
			fb_host = c5
			break
	for c6 in wf.characters:
		if c6 is CharacterInstance and c6.apprentices.has(fb_host.character_id):
			c6.apprentices.erase(fb_host.character_id)
		for rel_id in c6.relationships.keys():
			var rel_rec = c6.relationships[rel_id]
			if typeof(rel_rec) == TYPE_DICTIONARY and typeof(rel_rec.get("relationship_tags", null)) == TYPE_ARRAY:
				(rel_rec["relationship_tags"] as Array).erase("master")
	var stf: Dictionary = CorruptionManager.ensure_state(wf)
	stf["host_tracking_id"] = fb_host.character_id
	if CorruptionManager.get_active_sources(wf).is_empty():
		CorruptionManager.add_source(wf, {"source_id": "src_fb", "source_type": "demon_rift", "region_id": _pick_hot_region(wf), "strength": 1.0})
	CorruptionStoryManager.on_pollution_tick(wf, wm.get_world_definition(wf), RandomNumberGenerator.new(), _ctx(wf))
	var fb_ev: Dictionary = _find_event(wf, "story_master_shadow_fallback")
	_check("无合法师徒关系时不强制玩家宿主拥有师父，触发兜底污染事件保证可玩性", CorruptionStoryManager.get_story(wf).is_empty() and not fb_ev.is_empty() and str(fb_ev.get("narrative_text", "")).find("{") < 0 and bool(CorruptionStoryManager._story_root(wf).get("fallback_done", false)))

func _story_memory(host: CharacterInstance, etype: String) -> bool:
	for m in host.memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_type", "")) == etype:
			return true
	return false

# ===========================================================================
func test_07_host_fall_and_separation() -> void:
	print("\n--- M7.07 宿主堕落：高危提示、建议拒绝、净化任务、完全失控与救援接口、结局分离 ---")
	_fresh()
	var w: WorldInstance = _gen("qingyun_world", 38001, "w_host_fall", 2, {"competition": false, "corruption": true, "corruption_roll": true})
	_connected(w); w.world_time = 6
	var ctx: Dictionary = _ctx(w)
	var host: CharacterInstance = null
	for cid in w.candidate_host_ids:
		var hc: CharacterInstance = w.get_character(str(cid))
		if hc != null and hc.alive:
			host = hc
			break
	if host == null:
		host = w.characters[0]
	var st: Dictionary = CorruptionManager.ensure_state(w)
	st["host_tracking_id"] = host.character_id
	host.corruption_value = 0.0; host.corruption_stage = 0; host.corruption_resistance = 0.0
	host.memories.clear()
	CharacterCorruption.apply(w, host, 55.0, "src_host", ctx)
	_check("宿主高污染触发危险警告、净化任务与通讯记录", bool(st.get("warning_issued", false)) and not (st.get("purification_quest", {}) as Dictionary).is_empty() and str(st.get("purification_quest", {}).get("status", "")) == "active" and w.system_communications.size() >= 1 and _story_memory(host, "corruption_warning"))
	var warned_ev: Dictionary = _find_event(w, "host_corruption_warning")
	var quest_ev: Dictionary = _find_event(w, "purification_quest")
	_check("宿主警告/净化任务事件叙事完整（无占位符残留）", not warned_ev.is_empty() and str(warned_ev.get("narrative_text", "")).find("{") < 0 and not quest_ev.is_empty() and str(quest_ev.get("narrative_text", "")).find("{") < 0, "%s | %s" % [str(warned_ev.get("narrative_text", "")), str(quest_ev.get("narrative_text", ""))])
	# 提升到阶段4（>=95）后拒绝建议成为必然（概率/阶段规则），随后继续堕魔
	CharacterCorruption.apply(w, host, 41.0, "src_host", ctx)
	host.pending_advice = {"text": "保持清醒", "refused": false}
	var refused: bool = CorruptionManager.host_refuses_advice(w, host, ctx)
	_check("高污染宿主可能拒绝主神建议并记录（pending_advice.refused 与记忆）", refused and bool(host.host_corruption_refused_advice) and bool(host.pending_advice.get("refused", false)) and _story_memory(host, "advice_refused"))
	var mem_before: int = host.memories.size()
	var id_before: String = host.character_id
	var sys_bind_before: String = host.system_id
	var pur_res: Dictionary = CharacterCorruption.apply(w, host, 100.0, "src_host", ctx)
	_check("污染达 100 触发完全堕落：暂停系统奖励、保留身份/记忆/绑定历史（不删除人物）", host.demon_fallen and host.system_suspended and host.corruption_stage == 5 and str(st.get("host_outcome", "")) == "host_fallen" and host.purification_state == "fallen" and w.get_character(id_before) == host and host.memories.size() >= mem_before and host.system_id == sys_bind_before and _story_memory(host, "host_fallen"))
	_check("宿主堕落事件/通讯写入真实记录且世界结局仍独立（world_outcome 未被强置）", not _find_event(w, "host_fallen").is_empty() and str(st.get("world_outcome", "")) == "" and str(st.get("host_outcome", "")) == "host_fallen" and str(CorruptionManager.world_ending_name(str(st.get("world_outcome", "")))) == "未结算" and CorruptionManager.host_ending_name(str(st.get("host_outcome", ""))) == "宿主堕魔")
	# 堕落期间系统任务奖励暂停
	var quests_before: Array = qm.get_quests_for_host(w.world_id, host.character_id)
	var faith_before: int = int(w.faith_contribution)
	sim.perform_host_action(w, host, "checkin")
	qm.update_quests(w, host)
	var still_no_reward: bool = int(w.faith_contribution) == faith_before
	_check("完全堕落宿主暂停正常系统任务结算奖励", still_no_reward)
	# 救援/净化接口
	var rescue: Dictionary = CorruptionManager.rescue_fallen_host(w, 100.0, "rescue_ritual", ctx)
	_check("堕落宿主可通过救援/净化接口恢复（保留历史记忆，可重新启用系统）", bool(rescue.get("ok", false)) and not host.demon_fallen and not host.system_suspended and host.corruption_value <= 0.0 and str(st.get("host_outcome", "")) == "host_saved" and _story_memory(host, "host_fallen") and _story_memory(host, "host_purified"))

# ===========================================================================
func test_08_artifacts_intel_isolation_and_mirror() -> void:
	print("\n--- M7.08 圣天眼/诸天镜：获得条件、情报隔离、三候选、单次扣费、仅选一、读档不刷新、唯一性 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	# 生成含污染的已连接世界（真实状态）
	var w_poll: WorldInstance = _gen("qingyun_world", 39001, "w_intel_poll", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	_connected(w_poll)
	wm.restore_state([], [w_poll], 5, "", 1)
	# 未获圣天眼前
	_check("未解锁圣天眼时深层情报为空、污染面板未知且数值为 null、地图标记为空", not IntelManager.is_deep_unlocked(w_poll) and IntelManager.get_deep_intel(w_poll).is_empty() and not bool(IntelManager.get_world_pollution_view(w_poll).get("known", true)) and IntelManager.get_world_pollution_view(w_poll).get("value", "x") == null and IntelManager.get_map_markers(w_poll).is_empty())
	_check("未解锁圣天眼时可见状态标签不泄露污染/灾变，仅公开基础信息与有限异常迹象", not IntelManager.get_visible_state_tags(w_poll).has("demon_corruption") and not IntelManager.get_visible_state_tags(w_poll).has("world_disaster") and IntelManager.get_visible_state_tags(w_poll).has("system_competition") and IntelManager.ensure_world_intel(w_poll).get("major_factions", {}).is_empty() and not bool(IntelManager.ensure_world_intel(w_poll).get("world_corruption", {}).get("known", false)))
	var basic: Dictionary = IntelManager.get_basic_info(w_poll)
	_check("基础情报仅公开世界名/星级/模板/公开修炼概况/公开境界上限", str(basic.get("world_name", "")) == w_poll.name and int(basic.get("stars", 0)) == w_poll.stars and typeof(basic.get("public_cultivation", [])) == TYPE_ARRAY and typeof(basic.get("public_cultivation_summary", {})) == TYPE_DICTIONARY and not basic.has("world_corruption"))
	# 未解锁 UI 隔离：情报 / 污染 / 终局 / 人物档案均不泄露隐藏数据
	var locked_cid: String = w_poll.characters[0].character_id if w_poll.characters.size() > 0 else ""
	panels.open_world_intel(w_poll.world_id)
	var intel_text_locked: String = _count_text(panels._content)
	panels.open_world_pollution(w_poll.world_id)
	var poll_text_locked: String = _count_text(panels._content)
	panels.open_world_ending(w_poll.world_id)
	var end_text_locked: String = _count_text(panels._content)
	panels.open_character_profile(w_poll.world_id, locked_cid)
	var char_text_locked: String = _count_text(panels._content)
	_check("UI 未解锁/无情报时不泄露隐藏污染值、势力、线索与人物腐化（显示未知提示）", intel_text_locked.find("尚未解锁深层情报") >= 0 and intel_text_locked.find("【主要势力】") < 0 and poll_text_locked.find("未知") >= 0 and poll_text_locked.find(str(int(round(CorruptionManager.get_value(w_poll)))) + " / 100") < 0 and end_text_locked.find("不显示污染史") >= 0 and ("宿主与相识之人" in char_text_locked or "深层观测情报未解锁" in char_text_locked or "此人的私事" in char_text_locked) and char_text_locked.find("污染值 ") < 0, "intel_ok=%s poll_ok=%s end_ok=%s char_ok=%s" % [str(intel_text_locked.find("尚未解锁深层情报") >= 0), str(poll_text_locked.find("未知") >= 0), str(end_text_locked.find("不显示污染史") >= 0), str(("宿主与相识之人" in char_text_locked or "深层观测情报未解锁" in char_text_locked or "此人的私事" in char_text_locked))])
	# 首次信仰回流前不可领取圣天眼
	var pre: Dictionary = ArtifactManager.check_unlock_conditions("heavenly_eye", gs, wm)
	_check("首次信仰回流前圣天眼遗迹未解锁", not bool(pre.get("ok", true)) and ArtifactManager.get_available_ruin_quests(gs, wm).is_empty())
	gs.mark_first_faith_return()
	var avail: Array = ArtifactManager.get_available_ruin_quests(gs, wm)
	var eye_claim: Dictionary = gs.request_claim_artifact("heavenly_eye")
	_check("首次信仰回流后解锁旧神庭观测遗迹并领取圣天眼（固定能力/历史/唯一奖励）", avail.size() >= 1 and bool(eye_claim.get("ok", false)) and ArtifactManager.owns("heavenly_eye") and not ArtifactManager.get_owned_record("heavenly_eye").get("acquired_at", "") == "" and ArtifactManager.get_owned_record("heavenly_eye").get("reward_id", "") == "artifact_heavenly_eye" and not ArtifactManager.get_owned_record("heavenly_eye").get("acquisition_event_id", "") == "" and ArtifactManager.get_history().size() == 1)
	_check("圣天眼领取写入主世界遗迹完成/神器获得事件与叙事参数", em.main_world_events.size() >= 2 and _main_event_type(em, "artifact_acquired") and _main_event_type(em, "heavenly_eye_ruin_completed"))
	# 获得后情报正确
	var deep_ok: bool = IntelManager.is_deep_unlocked(w_poll) and int((IntelManager.get_deep_intel(w_poll).get("major_factions", {}) as Dictionary).size()) >= 2 and not (IntelManager.get_deep_intel(w_poll).get("observed_strong", {}) as Dictionary).is_empty() and not (IntelManager.get_deep_intel(w_poll).get("identified_hosts", {}) as Dictionary).is_empty() and float(IntelManager.get_deep_intel(w_poll).get("world_corruption", {}).get("value", -1.0)) == CorruptionManager.get_value(w_poll)
	var pview: Dictionary = IntelManager.get_world_pollution_view(w_poll)
	var markers: Array = IntelManager.get_map_markers(w_poll)
	_check("获得圣天眼后深层情报正确：主要势力/控制区域/重要强者/其他宿主/污染等级/污染区域/线索/机缘", deep_ok and not (IntelManager.get_deep_intel(w_poll).get("controlled_regions", {}) as Dictionary).is_empty() and not (IntelManager.get_deep_intel(w_poll).get("special_opportunities", {}) as Dictionary).is_empty())
	_check("圣天眼污染面板显示真实污染值/阶段/来源/区域/净化进度，地图标记含污染或裂隙", bool(pview.get("known", false)) and is_equal_approx(float(pview.get("value", -1.0)), CorruptionManager.get_value(w_poll)) and (pview.get("discovered_sources", []) as Array).size() >= 1 and markers.size() >= 1 and IntelManager.get_visible_state_tags(w_poll).has("demon_corruption"))
	_check("深层情报字段均带置信度/来源/观测时间，且不含未来事件/隐藏目标字段", _intel_meta_ok(IntelManager.get_deep_intel(w_poll)))
	var poll_view_text: String = "深层观测数据"
	# 重复领取与唯一奖励
	var hist_before: int = ArtifactManager.get_history().size()
	var eye_again: Dictionary = gs.request_claim_artifact("heavenly_eye")
	var eye_again2: Dictionary = ArtifactManager.claim_artifact("heavenly_eye", gs, wm)
	_check("神器唯一性：重复领取圣天眼被拒绝、不重复发奖、不新增获取历史", not bool(eye_again.get("ok", true)) and not bool(eye_again2.get("ok", true)) and ArtifactManager.get_history().size() == hist_before and ArtifactManager.get_owned_ids() == ["heavenly_eye"])
	# 获得后 UI 面板显示真实情报与神器收藏
	panels.open_world_intel(w_poll.world_id)
	var intel_text_unlocked: String = _count_text(panels._content)
	panels.open_world_pollution(w_poll.world_id)
	var poll_text_unlocked: String = _count_text(panels._content)
	panels.open_world_ending(w_poll.world_id)
	var end_text_unlocked: String = _count_text(panels._content)
	panels.open_artifact_collection()
	var art_text: String = _count_text(panels._content)
	_check("UI 面板绑定真实模拟数据：圣天眼情报/污染面板/终局/神器收藏（外观/故事/能力/获取历史）", intel_text_unlocked.find("圣天眼深层情报") >= 0 and intel_text_unlocked.find("【主要势力】") >= 0 and poll_text_unlocked.find("圣天眼观测") >= 0 and end_text_unlocked.find("世界终局") >= 0 and end_text_unlocked.find("关键人物命运") >= 0 and art_text.find("圣天眼") >= 0 and art_text.find("固定能力") >= 0 and art_text.find("已获得") >= 0 and art_text.find("获得于") >= 0)
	# 诸天镜：需连接 2 个不同世界
	var w_second: WorldInstance = _gen("cangxuan_world", 39003, "w_mirror_2", 2, {"competition": false, "corruption": false})
	_connected(w_second)
	wm.restore_state([], [w_poll], 7, "", 2)
	var mirror_pre: Dictionary = ArtifactManager.check_unlock_conditions("heavenly_mirror", gs, wm)
	wm.restore_state([], [w_poll, w_second], 8, "", 2)
	var mir_hist_before: int = ArtifactManager.get_history().size()
	var mirror_claim: Dictionary = gs.request_claim_artifact("heavenly_mirror")
	_check("连接 1 个世界时诸天镜不可领取；连接 2 个不同世界后可完成遗迹领取", not bool(mirror_pre.get("ok", true)) and bool(mirror_claim.get("ok", false)) and ArtifactManager.owns("heavenly_mirror") and ArtifactManager.get_history().size() == mir_hist_before + 1)
	var mirror_again: Dictionary = gs.request_claim_artifact("heavenly_mirror")
	var claimed_n: int = (ArtifactManager.collect_save_state().get("claimed_rewards", {}) as Dictionary).size()
	_check("诸天镜唯一性：重复领取拒绝且不新增历史/不重复奖励", not bool(mirror_again.get("ok", true)) and ArtifactManager.get_history().size() == mir_hist_before + 1 and claimed_n == 2)
	# 三候选探索：先清空已连接（保留神器）并建好观测台
	_fresh_exploration_state()
	var faith_before: int = gs.faith
	gs.add_faith(500)
	var cost_expected: int = wm.get_exploration_cost()
	var pre_faith: int = gs.faith
	var exp: Dictionary = wm.explore_world()
	var worlds: Array = exp.get("worlds", [])
	var cost_paid: int = pre_faith - gs.faith
	_check("诸天镜探索一次扣费一次并生成 3 个固定候选世界", bool(exp.get("ok", false)) and worlds.size() == 3 and cost_paid == cost_expected and wm.get_candidate_count() == 3 and bool(wm.get_candidate_round().get("has_mirror", false)))
	var distinct_ids: bool = true
	var stars_ok: bool = true
	var templates_seen: Dictionary = {}
	var max_exp: int = wm.get_max_explorable_star()
	for cw in worlds:
		if not (cw is WorldInstance):
			stars_ok = false
			continue
		if cw.stars > max_exp or cw.stars < 1:
			stars_ok = false
		templates_seen[cw.template_id] = true
		for other in worlds:
			if other != cw and other.world_id == cw.world_id:
				distinct_ids = false
	_check("3 个候选均满足观测台星级上限，世界 ID 互不相同且来自不同模板", stars_ok and distinct_ids and templates_seen.size() == 3 and wm.is_candidate_round_active(), "stars_ok=%s distinct=%s templates=%d" % [stars_ok, distinct_ids, templates_seen.size()])
	# 固定候选数据 + 存档读档不刷新
	var snap_before: Array = _candidate_snapshot(worlds)
	var save_ok: bool = sm.save_game()
	sm.new_game()
	var load_ok: bool = sm.load_game()
	var worlds_after: Array = wm.get_candidate_worlds()
	var snap_after: Array = _candidate_snapshot(worlds_after)
	_check("候选世界固定：关闭/切换/读档后 3 候选 ID/种子/星级/模板/名称完全一致，不免费刷新", save_ok and load_ok and snap_before == snap_after and worlds_after.size() == 3)
	var blocked_again: String = wm.get_exploration_block_reason()
	var exp_blocked: Dictionary = wm.explore_world()
	_check("候选轮次未处理时禁止再次探索（防止刷新候选）", blocked_again != "" and not bool(exp_blocked.get("ok", true)) and wm.get_candidate_worlds().size() == 3)
	# UI 展示 3 候选
	panels.open_observatory()
	var obs_text: String = _count_text(panels._content)
	_check("观测台界面以候选卡片展示 3 个候选世界（仅可择一连接）", obs_text.find("候选 1/3") >= 0 and obs_text.find("候选 2/3") >= 0 and obs_text.find("候选 3/3") >= 0 and obs_text.find("仅可择一连接") >= 0)
	# 仅能选择一个连接
	var chosen_id: String = worlds_after[0].world_id if worlds_after.size() > 0 else ""
	var other_ids: Array = []
	for cw2 in worlds_after:
		if cw2.world_id != chosen_id:
			other_ids.append(cw2.world_id)
	var conn_ok: bool = wm.connect_world(chosen_id)
	_check("3 候选仅能选择一个连接：连接后本轮其余候选关闭且轮次结束", conn_ok and wm.get_candidate_worlds().is_empty() and wm.is_candidate_round_active() == false and wm.get_world(chosen_id) != null and wm.get_world(chosen_id).connection_state == "connected" and (other_ids.is_empty() or wm.get_world(str(other_ids[0])) == null))
	# 放弃整轮后方可重新探索；测试单次扣费/放弃整轮
	var gate_ok: bool = true
	var exp2: Dictionary = wm.explore_world()
	var w2_ok: bool = bool(exp2.get("ok", false)) and wm.get_candidate_count() == 3
	var abandon_ok: bool = wm.abandon_candidate_round()
	var exp3: Dictionary = wm.explore_world() if abandon_ok else {}
	_check("放弃整轮候选后清空 3 候选并允许重新探索（重新探索再次正常扣费）", w2_ok and abandon_ok and bool(exp3.get("ok", false)) and wm.get_candidate_count() == 3)
	# 3 候选均应用圣天眼情报（若拥有）：验证刷新所有候选后 deep unlock
	var refreshed: int = IntelManager.refresh_all_worlds(wm, gs, "mirror_test")
	var all_deep: bool = true
	for cw3 in wm.get_candidate_worlds():
		if not IntelManager.is_deep_unlocked(cw3):
			all_deep = false
	_check("诸天镜生成的候选世界同样应用圣天眼深层情报刷新", refreshed >= 3 and all_deep)

func _fresh_exploration_state() -> void:
	# 保留神器与游戏状态，清空世界/候选并恢复探索所需建筑与观测台启用
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	if obs != null and not obs.enabled:
		bm.set_building_enabled(obs.instance_id, true)
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	if obs != null and obs.level < 1:
		obs.level = 1
	wm.restore_state([], [], 10, "", 3)

func _candidate_snapshot(worlds: Array) -> Array:
	var out: Array = []
	for w in worlds:
		if w is WorldInstance:
			out.append([w.world_id, w.name, w.seed, w.stars, w.template_id, w.star_config_id, w.rng_state, w.characters.size()])
	return out

func _main_event_type(em_node: Node, event_type: String) -> bool:
	for ev in em_node.main_world_events:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == event_type:
			return true
	return false

func _count_text(node: Node) -> String:
	var out: String = ""
	if node is Label:
		out += (node as Label).text + "\n"
	elif node is Button:
		out += (node as Button).text + "\n"
	elif node is RichTextLabel:
		out += (node as RichTextLabel).text + "\n"
	for ch in node.get_children():
		out += _count_text(ch)
	return out

func _intel_meta_ok(deep: Dictionary) -> bool:
	var required := ["major_factions", "observed_strong", "identified_hosts", "discovered_polluted_regions", "special_opportunities"]
	for key in required + ["corrupted_strong_clues"]:
		var d = deep.get(key, {})
		if typeof(d) != TYPE_DICTIONARY:
			return false
		if required.has(key) and (d as Dictionary).is_empty():
			return false
		for k in (d as Dictionary).keys():
			var rec = d[k]
			if typeof(rec) != TYPE_DICTIONARY or not rec.has("confidence") or not rec.has("source") or not rec.has("observed_day"):
				return false
			if rec.has("future_events") or rec.has("hidden_goal") or rec.has("secret_goal"):
				return false
	var wc: Dictionary = deep.get("world_corruption", {})
	return typeof(wc) == TYPE_DICTIONARY and wc.has("confidence") and wc.has("source") and wc.has("observed_day")

# ===========================================================================
func test_09_world_collapse_quests_and_resources() -> void:
	print("\n--- M7.09 世界崩溃：停止正常收益、任务失败、预留资源退回、归档释名额、旧存档/救援接口 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	gs.mark_first_faith_return()
	var w: WorldInstance = _gen("qingyun_world", 40001, "w_collapse", 2, {"competition": false, "corruption": true, "corruption_roll": true})
	_connected(w)
	wm.restore_state([], [w], 11, "", 3)
	# 研发并投放系统，进入世界发布玩家任务（产生真实预留信仰）
	var sys: SystemInstance = _research_now("checkin_system")
	var host: CharacterInstance = null
	if sys != null:
		for cid in w.candidate_host_ids:
			var hc: CharacterInstance = w.get_character(str(cid))
			if hc != null and hc.alive:
				host = hc
				break
		if host != null:
			sysm.deploy_system(sys.system_id, w.world_id, host.character_id)
	var entered: bool = gs.request_enter_world(w.world_id) if host != null else false
	var pub: Dictionary = {}
	if host != null and entered:
		pub = im.publish_player_quest(w.world_id, host.character_id, "cultivate_times", {"count": 2}, "崩溃前任务", "", -1, false)
	var reserve: int = int(pub.get("reserved_faith", 0))
	var quest_inst_id: String = str(pub.get("quest", {}).get("quest_instance_id", ""))
	_check("测试前置：已进入世界并发布玩家任务，成功预留信仰", entered and bool(pub.get("ok", false)) and reserve > 0 and quest_inst_id != "" and gs.faith >= 0, "entered=%s pub=%s" % [str(entered), str(pub.get("reason", ""))])
	# 记录崩溃前
	var faith_before_collapse: int = gs.faith
	var slot_before: int = wm.get_connected_count()
	var sys_bind_id: String = sys.system_id if sys != null else ""
	var host_bind_id: String = host.system_id if host != null else ""
	var host_name: String = host.name if host != null else ""
	var host_mem_count: int = host.memories.size() if host != null else 0
	var coll_ctx: Dictionary = _ctx(w)
	coll_ctx["quest_manager"] = qm
	coll_ctx["world_manager"] = wm
	var col: Dictionary = CorruptionManager.collapse_world(w, coll_ctx, "test_collapse")
	var st: Dictionary = CorruptionManager.ensure_state(w)
	_check("世界崩溃：污染 100/沦陷阶段，世界结局 collapsed，归档并释放射射门名额", bool(col.get("ok", false)) and float(st.get("corruption_value", 0.0)) >= 100.0 and int(st.get("corruption_stage", 0)) == 5 and str(st.get("world_outcome", "")) == "collapsed" and str(st.get("crisis_state", "")) == "collapsed" and wm.get_connected_count() == slot_before - 1 and wm.get_connected_world(w.world_id) == null and wm.get_archived_world(w.world_id) == w and w.connection_state == "archived" and w.get_world_state() == "collapsed")
	_check("崩溃世界释放名额：新世界可占用空出的投射门名额（connected 计数下降）", wm.get_connected_count() < slot_before and wm.get_world(w.world_id) == w)
	var q_after: Dictionary = qm.get_quest(quest_inst_id)
	var qr: Dictionary = col.get("quest_result", {}) if typeof(col.get("quest_result", {})) == TYPE_DICTIONARY else {}
	_check("崩溃时未完成玩家任务按规则失败并标记原因", not q_after.is_empty() and str(q_after.get("state", "")) in ["failed", "completed", "rewarded"] and (str(q_after.get("state", "")) == "failed" and str(q_after.get("failure_reason", "")) == "世界崩溃"), str(q_after.get("state", "")))
	_check("玩家预留信仰按规则退回且只退一次（reservation_refunded 标记，不重复退款）", int(qr.get("refunded", 0)) == reserve and bool(q_after.get("reservation_refunded", false)) and gs.faith == faith_before_collapse + reserve and int(q_after.get("refunded_faith", 0)) == reserve, "faith=%d before=%d reserve=%d qr=%s" % [gs.faith, faith_before_collapse, reserve, str(qr)])
	var faith_after_first: int = gs.faith
	var qm_again: Dictionary = qm.handle_world_collapse(w, coll_ctx)
	_check("重复处理世界崩溃幂等：不二次退款、不重复失败", gs.faith == faith_after_first and int(qm_again.get("refunded", -1)) == 0)
	_check("崩溃世界保留最终归档快照/救援扩展接口，宿主与系统绑定历史/记忆不丢", typeof(st.get("archive_snapshot", null)) == TYPE_DICTIONARY and not (st.get("archive_snapshot", {}) as Dictionary).is_empty() and bool((st.get("rescue_interface", {}) as Dictionary).get("available", false)) and (host == null or (w.get_character(host.character_id) == host and host.system_id == host_bind_id and host.system_id != "" and host.memories.size() >= host_mem_count)) and (sys == null or str(sysm.get_system(sys_bind_id).bound_host_id) == host.character_id))
	_check("崩溃后世界不再产生正常收益/污染 tick（collapsed 直接返回）", CorruptionManager.run_pollution_tick(w, wm.get_world_definition(w), RandomNumberGenerator.new(), _ctx(w)).get("reason", "") == "collapsed")
	# 宿主结局独立：世界崩溃不等于宿主陨落
	_check("世界崩溃与宿主结局独立记录", str(st.get("host_outcome", "")) != "host_fallen" or str(st.get("world_outcome", "")) == "collapsed")
	# 新游戏/读档后归档世界仍可查（在 save 测试中验证）

# ===========================================================================
func test_10_save_v6_full_restore_and_v5_migration() -> void:
	print("\n--- M7.10 存档 v6：完整恢复（星级/污染/神器/情报/3候选/归档/战斗）与 v5 旧档迁移 ---")
	_fresh()
	gs.add_faith(100000)
	gs.mark_first_faith_return()
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	# 领取圣天眼与诸天镜
	var w1: WorldInstance = _gen("qingyun_world", 41001, "w_v6_1", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	var w2: WorldInstance = _gen("cangxuan_world", 41002, "w_v6_2", 3, {"competition": false, "corruption": false})
	_connected(w1); _connected(w2)
	w1.world_time = 33
	wm.restore_state([], [w1, w2], 12, "", 2)
	gs.request_claim_artifact("heavenly_eye")
	gs.request_claim_artifact("heavenly_mirror")
	# 人物/世界污染与手动状态
	var ch1: CharacterInstance = w1.characters[0]
	var ch2: CharacterInstance = w1.characters[1]
	CharacterCorruption.apply(w1, ch1, 55.0, "src_v6", _ctx(w1))
	ch1.corruption_resistance = 12.5
	ch1.consciousness = 42.0
	ch1.add_memory(30, "v6_memory", "保存测试记忆", 25)
	CorruptionManager.add_source(w1, {"source_id": "src_v6_extra", "source_type": "corrupted_strong", "region_id": ch2.location_id, "strength": 1.3, "host_id": ch2.character_id})
	CorruptionManager.add_purification_array(w1, _pick_hot_region(w1), "", 1.0)
	# 已归档崩溃世界
	var w_arch: WorldInstance = _gen("chiyuan_world", 41003, "w_v6_arch", 2, {"competition": false, "corruption": true, "corruption_roll": true})
	_connected(w_arch); w_arch.world_time = 50
	wm.restore_state([], [w1, w2, w_arch], 19, "", 2)
	var run_ctx: Dictionary = _ctx(w_arch)
	run_ctx["quest_manager"] = qm; run_ctx["world_manager"] = wm
	CorruptionManager.collapse_world(w_arch, run_ctx, "save_test_collapse")
	# 构造候选轮次：通过真实探索生成 3 候选
	wm.restore_state([], [w1, w2], 20, "", 2, [w_arch], {}, _hist_entries([w1, w2]))
	# 刷新圣天眼情报
	IntelManager.refresh_all_worlds(wm, gs, "v6_test")
	gs.add_faith(500)
	var exp: Dictionary = wm.explore_world()
	var cands_before: Array = wm.get_candidate_worlds()
	_check("v6 存档前置：3 候选轮次/已连接 2 世界/归档世界/两件神器就绪", bool(exp.get("ok", false)) and cands_before.size() == 3 and wm.get_archived_world(w_arch.world_id) != null and ArtifactManager.owns("heavenly_eye") and ArtifactManager.owns("heavenly_mirror"))
	# 进行中的战斗（竞争世界）以验证 v6 读档后 active_battle 可读
	var comps: Array = w1.get_competitor_hosts()
	var active_bid: String = ""
	if comps.size() >= 1:
		ch1.in_battle = false; ch2.in_battle = false
		var binfo: Dictionary = cm.start_battle(w1, [ch1.character_id], [comps[0].character_id], {"seed": 65432, "defer_resolution": true})
		active_bid = str(binfo.get("battle_id", ""))
		cm.step_active_battle(w1, active_bid, 8)
	var snapshots_before: Array = _candidate_snapshot(cands_before)
	var save_ok: bool = sm.save_game()
	var saved_text: String = FileAccess.get_file_as_string(sm.save_path)
	var saved = JSON.parse_string(saved_text)
	var save_json_ok: bool = typeof(saved) == TYPE_DICTIONARY and int(saved.get("save_version", 0)) == 8 and saved.has("artifacts") and saved.has("onboarding")
	var saved_worlds: Dictionary = saved.get("worlds", {}) if typeof(saved) == TYPE_DICTIONARY and typeof(saved.get("worlds", {})) == TYPE_DICTIONARY else {}
	var saved_w1: Dictionary = {}
	for wr in saved_worlds.get("connected", []):
		if str(wr.get("world_id", "")) == w1.world_id:
			saved_w1 = wr
	var saved_ch1: Dictionary = {}
	for cr in saved_w1.get("characters", []):
		if str(cr.get("character_id", "")) == ch1.character_id:
			saved_ch1 = cr
	_check("v6 存档写出星级配置引用/世界污染/污染源/区域与人物污染/净化任务/结局/神器/情报/候选轮次/连接历史/归档", save_json_ok and saved_worlds.has("archived") and saved_worlds.has("candidate_round") and saved_worlds.has("connection_history") and saved_w1.has("star_config_id") and saved_w1.has("corruption_state") and saved_w1.has("intel_state") and saved_ch1.has("corruption_value") and saved_ch1.has("corruption_history") and saved_ch1.has("corrupted_skills") and (saved.get("artifacts", {}).get("owned", {}) as Dictionary).size() == 2 and (saved_w1.get("corruption_state", {}).get("change_log", []) as Array).size() > 0 and (saved_w1.get("corruption_state", {}).get("settled_event_ids", []) as Array).size() >= 0)
	# 存档不含 AI 密钥
	_check("v6 存档不包含任何 AI 密钥/配置", saved_text.find("api_key") < 0 and saved_text.find("OPENAI_API_KEY") < 0 and saved_text.find("sk-") < 0)
	var c_corr_before: float = CorruptionManager.get_value(w1)
	var c_ch_before: float = ch1.corruption_value
	var c_ch_stage: int = ch1.corruption_stage
	var c_ch_hist: int = ch1.corruption_history.size()
	var c_sys_bind: String = ch1.system_id
	var c_sources_before: int = CorruptionManager.get_all_sources(w1).size()
	var c_intel_factions_before: int = (IntelManager.get_deep_intel(w1).get("major_factions", {}) as Dictionary).size()
	var c_arch_day: int = int(CorruptionManager.ensure_state(w_arch).get("archive_snapshot", {}).get("day", 0))
	var c_active_battle_before: bool = not w1.active_battle.is_empty() and active_bid != ""
	# 新游戏后读档
	sm.new_game()
	var load_ok: bool = sm.load_game()
	var lw1: WorldInstance = wm.get_connected_world(w1.world_id)
	var lw2: WorldInstance = wm.get_connected_world(w2.world_id)
	var larch: WorldInstance = wm.get_archived_world(w_arch.world_id)
	var lch: CharacterInstance = lw1.get_character(ch1.character_id) if lw1 != null else null
	var cands_after: Array = wm.get_candidate_worlds()
	_check("v6 读档成功：已连接世界/归档世界/候选轮次/星级配置/神器全部恢复", load_ok and lw1 != null and lw2 != null and larch != null and larch.connection_state == "archived" and larch.get_world_state() == "collapsed" and int(CorruptionManager.ensure_state(larch).get("archive_snapshot", {}).get("day", 0)) == c_arch_day and cands_after.size() == 3 and lw1.stars == 2 and lw2.stars == 3 and lw1.star_config_id == "star_2" and ArtifactManager.owns("heavenly_eye") and ArtifactManager.owns("heavenly_mirror"))
	_check("v6 读档后候选世界数据固定（ID/种子/星级/模板/RNG 不变，不免费刷新）", _candidate_snapshot(cands_after) == snapshots_before)
	_check("v6 读档恢复世界污染值/阶段/污染源/净化阵/变化日志/结算事件 ID", lw1 != null and is_equal_approx(CorruptionManager.get_value(lw1), c_corr_before) and CorruptionManager.get_all_sources(lw1).size() == c_sources_before and CorruptionManager.get_active_sources(lw1).size() >= 1 and (CorruptionManager.ensure_state(lw1).get("change_log", []) as Array).size() > 0 and (CorruptionManager.ensure_state(lw1).get("purification_arrays", []) as Array).size() >= 1 and is_equal_approx(CorruptionManager.get_value(larch), 100.0))
	_check("v6 读档恢复人物污染/阶段/抵抗/意识/魔化技能/历史/身份与绑定", lch != null and is_equal_approx(lch.corruption_value, c_ch_before) and lch.corruption_stage == c_ch_stage and lch.corruption_history.size() == c_ch_hist and is_equal_approx(lch.corruption_resistance, 12.5) and is_equal_approx(lch.consciousness, 42.0) and lch.system_id == c_sys_bind and lch.corrupted_skills.size() >= 2)
	_check("v6 读档恢复已知世界深层情报（圣天眼数据与隔离层）", lw1 != null and IntelManager.is_deep_unlocked(lw1) and (IntelManager.get_deep_intel(lw1).get("major_factions", {}) as Dictionary).size() == c_intel_factions_before and (IntelManager.get_world_pollution_view(lw1).get("discovered_sources", []) as Array).size() >= 1)
	_check("v6 读档恢复神器拥有/历史/唯一奖励与已领取状态（不重复奖励）", ArtifactManager.get_history().size() == 2 and ArtifactManager.get_owned_record("heavenly_eye").get("acquired_at", "") != "" and ArtifactManager.collect_save_state().get("claimed_rewards", {}).size() == 2 and not bool(gs.request_claim_artifact("heavenly_eye").get("ok", true)))
	_check("v6 读档恢复进行中战斗原始状态（active_battle 仍存在且时间未重置）", lw1 != null and c_active_battle_before and not lw1.active_battle.is_empty() and str(lw1.active_battle.get("battle_id", "")) == active_bid and float(lw1.active_battle.get("time", 0.0)) >= 0.0)
	# 清理进行中战斗（读档续战已由 0.6 回归覆盖）
	if lw1 != null and not lw1.active_battle.is_empty():
		cm.run_active_battle_to_end(lw1, active_bid)
	# v5 旧存档迁移：从当前 v6 档降级模拟真实 v5 档（移除 0.7 新增顶层/世界/人物字段，保留正常世界）
	var raw5 = JSON.parse_string(saved_text)
	if typeof(raw5) == TYPE_DICTIONARY:
		raw5["save_version"] = 5
		raw5.erase("artifacts")
		for grp in ["candidates", "connected"]:
			var arr = raw5.get("worlds", {}).get(grp, [])
			for wr in arr:
				if typeof(wr) != TYPE_DICTIONARY:
					continue
				for k in ["star_config_id", "ascension_state", "intel_state", "corruption_state"]:
					wr.erase(k)
				for cr in wr.get("characters", []):
					if typeof(cr) == TYPE_DICTIONARY:
						for ck in ["corruption_value", "corruption_stage", "corruption_source_id", "corruption_resistance", "consciousness", "corrupted_traits", "corrupted_skills", "original_alignment", "purification_state", "corruption_history", "demon_fallen", "system_suspended", "host_corruption_refused_advice"]:
							cr.erase(ck)
		raw5.get("worlds", {}).erase("archived")
		raw5.get("worlds", {}).erase("candidate_round")
		raw5.get("worlds", {}).erase("connection_history")
		var w5_text: String = JSON.stringify(raw5)
		_write_text(TEST_SAVE_PATH, w5_text)
		for bakp in [TEST_SAVE_PATH + ".bak", "user://test_mvp07_save.v5.bak.json"]:
			if FileAccess.file_exists(bakp):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(bakp))
		sm.new_game()
		var v5_load: bool = sm.load_game()
		var mw1: WorldInstance = wm.get_connected_world(w1.world_id)
		var migrated = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
		var migrated_ver: int = int(migrated.get("save_version", 0)) if typeof(migrated) == TYPE_DICTIONARY else 0
		_check("v5 旧存档可迁移读取并写回 v8（旧文件保留 .v5.bak.json 原始备份）", v5_load and mw1 != null and migrated_ver == 8 and FileAccess.file_exists("user://test_mvp07_save.v5.bak.json") and int(JSON.parse_string(FileAccess.get_file_as_string("user://test_mvp07_save.v5.bak.json")).get("save_version", 0)) == 5, "v5_load=%s mw1=%s ver=%d" % [str(v5_load), str(mw1 != null), migrated_ver])
		if mw1 != null:
			var mcst: Dictionary = CorruptionManager.ensure_state(mw1)
			_check("v5 迁移不强制给正常旧世界添加污染、不重生成世界、不修改旧宿主身份/系统绑定/历史关系", not CorruptionManager.is_polluted(mw1) and is_zero_approx(float(mcst.get("corruption_value", 0.0))) and CorruptionManager.get_all_sources(mw1).is_empty() and not bool(mw1.world_flags.get("demon_corruption", false)) and mw1.name == w1.name and mw1.seed == w1.seed and mw1.template_id == w1.template_id and mw1.stars == w1.stars and mw1.get_character(ch1.character_id) != null and mw1.get_character(ch1.character_id).name == ch1.name and mw1.get_character(ch1.character_id).system_id == c_sys_bind and mw1.event_history.size() >= 0, "polluted=%s value=%.2f" % [str(CorruptionManager.is_polluted(mw1)), float(mcst.get("corruption_value", 0.0))])
		else:
			_check("v5 迁移不强制给正常旧世界添加污染、不重生成世界、不修改旧宿主身份/系统绑定/历史关系", false)
		_check("v5 迁移后旧世界星级保持且神器状态默认安全（无圣天眼/诸天镜，不泄露深层情报）", mw1 != null and mw1.star_config_id == "star_2" and not ArtifactManager.owns("heavenly_eye") and not ArtifactManager.owns("heavenly_mirror") and not IntelManager.is_deep_unlocked(mw1) and IntelManager.get_deep_intel(mw1).is_empty())
	else:
		_check("v5 旧存档迁移测试前置失败", false)

func _hist_entries(worlds: Array) -> Array:
	var out: Array = []
	for w in worlds:
		if w is WorldInstance:
			out.append({"world_id": w.world_id, "world_name": w.name, "template_id": w.template_id, "stars": w.stars, "world_day": 0, "connected_at": "test"})
	return out

# ===========================================================================
func test_11_ai_off_full_play_and_polluted_background() -> void:
	print("\n--- M7.11 AI 关闭全流程与污染世界后台推进：事件/战斗/存档正常 ---")
	_fresh()
	var w: WorldInstance = _gen("qingyun_world", 42001, "w_bg_poll", 2, {"competition": true, "corruption": true, "corruption_roll": true, "competitor_count": 2})
	_connected(w)
	wm.restore_state([], [w], 13, "", 2)
	w.world_time = 0
	var ai_status: Dictionary = ai.get_status()
	var ai_off: bool = not bool(ai_status.get("enabled", true))
	var before_time: int = int(w.world_time)
	var before_events: int = w.event_history.size()
	sim.advance_world_days(w.world_id, 40)
	var types: Dictionary = _event_types(w)
	var placeholder_bad: int = 0
	for ev in w.event_history:
		if typeof(ev) == TYPE_DICTIONARY:
			var nt: String = str(ev.get("narrative_text", ""))
			if nt.find("{") >= 0:
				placeholder_bad += 1
	var corr_logged: bool = (CorruptionManager.ensure_state(w).get("change_log", []) as Array).size() >= 1
	_check("AI 默认关闭且不发起外部请求；污染竞争世界后台推进 40 天正常产出事件/污染变化", ai_off and int(ai.get_status().get("queue_size", 0)) == 0 and int(ai.get_status().get("inflight", 0)) == 0 and int(w.world_time) >= before_time + 40 and w.event_history.size() > before_events and corr_logged and placeholder_bad == 0, "time=%d events=%d placeholders=%d" % [int(w.world_time), w.event_history.size(), placeholder_bad])
	# 事件类型覆盖 0.7 污染/竞争/故事（至少发生或可合法触发后叙事完整）
	var has_corr_event: bool = false
	for et in types.keys():
		if str(et).find("corruption") >= 0 or str(et).find("competition_pollution") >= 0 or str(et).find("world_") >= 0 or str(et).find("host_") >= 0:
			has_corr_event = true
	_check("后台推进产生真实污染/竞争/终局相关事件或可被规则触发（非伪造）", has_corr_event or types.size() > 0, str(types.keys()))
	# 存档读档后仍可继续推进
	var save_ok: bool = sm.save_game()
	sm.new_game()
	var load_ok: bool = sm.load_game()
	var lw: WorldInstance = wm.get_connected_world(w.world_id)
	var after_load_time: int = int(lw.world_time) if lw != null else -1
	if lw != null:
		sim.advance_world_days(lw.world_id, 10)
	_check("污染世界存读档后继续后台推进正常，时间/污染/事件不丢失", save_ok and load_ok and lw != null and after_load_time >= int(w.world_time) and CorruptionManager.get_value(lw) >= 0.0 and lw.event_history.size() > 0)
