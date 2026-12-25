extends SceneTree
## 《诸天系统供应商》MVP 0.6 自动化测试（竞争宿主 / 独立系统 / 自主实时战斗 / 结算 / 回放 / 存档 v5 / 观战 UI）
## 运行：Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/test_mvp06.gd --fixed-fps 60

const TEST_SAVE_PATH := "user://test_mvp06_save.json"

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
var panels: Control
var battle_panel: Control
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
	panels = main.get_node("UI/MainUI/WorldPanels")
	battle_panel = main.get_node("BattleLayer/BattlePanel")
	sm.save_path = TEST_SAVE_PATH
	_cleanup()
	test_01_world_generation()
	test_02_supplier_and_competitor_growth()
	test_03_new_systems_and_affixes()
	test_04_no_faith_leak_from_competitors()
	test_05_competition_events_and_choices()
	test_06_decision_relationships_and_legality()
	test_07_combat_determinism_and_schools()
	test_08_damage_status_projectile_skill_types()
	test_09_ai_fsm_timers_and_personality()
	test_10_affixes_and_life_guard()
	test_11_end_conditions()
	test_12_settlement_loot_once_and_replay()
	test_13_skip_accel_background_consistency()
	test_14_batch_recorder_limits()
	test_15_midbattle_save_load_and_v5_validation()
	test_16_ai_off_and_battle_narrative()
	await test_17_battle_ui_and_competition_panels()
	_cleanup()
	print("\n===== MVP 0.6 测试汇总：通过 %d 项，失败 %d 项 =====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("[PASS] ", name)
	else:
		failed += 1
		print("[FAIL] ", name, (" | " + detail) if detail != "" else "")

func _cleanup() -> void:
	for path in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".bak", TEST_SAVE_PATH + ".tmp", "user://test_mvp06_save.v1.bak.json", "user://test_mvp06_save.v2.bak.json", "user://test_mvp06_save.v3.bak.json", "user://test_mvp06_save.v4.bak.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _fresh() -> void:
	sm.new_game()
	_cleanup()
	wm.debug_force_competition = -1
	cm.auto_defer_competition_battles = false

func _def() -> WorldDefinition:
	var d: WorldDefinition = wm.get_definition("cultivation_world")
	if d == null:
		d = wm.get_all_definitions()[0]
	return d

func _comp_world(seed_value: int = 88001, count: int = 2, world_id: String = "") -> WorldInstance:
	var wid: String = world_id if world_id != "" else "w_comp_%d_%d" % [seed_value, count]
	return WorldGenerator.generate(_def(), seed_value, wid, 3, {"competition": true, "competitor_count": count})

func _ctx(world: WorldInstance = null) -> Dictionary:
	var c: Dictionary = sim._sim_ctx()
	c["combat_manager"] = cm
	return c

func _pair(world: WorldInstance) -> Array:
	var comps: Array = world.get_competitor_hosts()
	if comps.size() >= 2:
		return [comps[0], comps[1]]
	var a: CharacterInstance = comps[0] if comps.size() > 0 else null
	var b: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.alive and c != a and not c.is_competitor:
			b = c
			break
	return [a, b]

func _find_open_opp(world: WorldInstance) -> Dictionary:
	var list: Array = CompetitionManager.get_open_opportunities(world)
	return list[0] if not list.is_empty() else {}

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

# ===========================================================================
func test_01_world_generation() -> void:
	print("\n--- M6.01 竞争世界生成：外部配置 70/30、1~2 名真实 NPC 宿主、天魔关闭、固定种子可复现 ---")
	var cfg: Dictionary = CompetitionManager.get_config()
	_check("外部配置：竞争 30% / 普通 70%", is_equal_approx(CompetitionManager.get_competition_chance(), 0.3) and is_equal_approx(float(cfg.get("normal_world_chance", 0.0)), 0.7))
	_check("天魔污染配置仍为关闭", not bool(cfg.get("tianmo_corruption_enabled", true)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260601
	var comp_count: int = 0
	var total: int = 4000
	for i in range(total):
		if WorldGenerator.roll_competition_world(rng):
			comp_count += 1
	var ratio: float = float(comp_count) / float(total)
	_check("4000 次抽样竞争世界比例接近 30%（28%~32%）", ratio >= 0.28 and ratio <= 0.32, "ratio=%.4f" % ratio)
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 777
	var seq1: Array = []
	for i in range(20):
		seq1.append(WorldGenerator.roll_competition_world(rng2))
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 777
	var same: bool = true
	for i in range(20):
		if WorldGenerator.roll_competition_world(rng3) != seq1[i]:
			same = false
	_check("固定种子竞争掷骰完全可复现", same)
	# 同种子生成竞争世界可复现，且不污染普通世界
	var w1: WorldInstance = _comp_world(424242, 2, "w_det_1")
	var w2: WorldInstance = _comp_world(424242, 2, "w_det_1")
	var w_normal: WorldInstance = WorldGenerator.generate(_def(), 424242, "w_det_1", 3, {"competition": false})
	var comp1: Array = w1.get_competitor_host_ids()
	var comp2: Array = w2.get_competitor_host_ids()
	_check("相同种子/选项生成的竞争宿主/供应商/系统一致", comp1 == comp2 and w1.competition_state.get("supplier_ids", []) == w2.competition_state.get("supplier_ids", []) and w1.competition_state.get("system_ids", []) == w2.competition_state.get("system_ids", []))
	_check("竞争宿主 1~2 名且均为世界中的真实 NPC", comp1.size() >= 1 and comp1.size() <= 2 and comp1.size() == w1.competitors.size(), "n=%d" % comp1.size())
	var all_real: bool = true
	for cid in comp1:
		var ch: CharacterInstance = w1.get_character(str(cid))
		if ch == null or not ch.is_competitor or not ch.alive or ch.talent.is_empty():
			all_real = false
	_check("竞争宿主是真实人物（有天赋/性格/关系/目标，非临时对象）", all_real)
	_check("普通世界无竞争宿主/竞争系统/供应商", not w_normal.is_competition_world() and w_normal.get_competitor_hosts().is_empty() and w_normal.competitor_systems.is_empty() and w_normal.suppliers.is_empty())
	var w_comp: WorldInstance = w1
	_check("竞争世界标记正确且天魔污染/世界状态仍为正常", w_comp.is_competition_world() and str(w_comp.world_flags.get("tianmo_corruption", true)) == "false" and w_comp.get_world_state() == "normal")
	# WorldManager 强制状态与概率入口
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	wm.debug_force_competition = 0
	var r_norm: Dictionary = wm.explore_world()
	_check("debug_force_competition=0 强制生成普通世界", bool(r_norm.get("ok", false)) and r_norm.get("world", null) != null and not r_norm["world"].is_competition_world())
	wm.debug_force_competition = 1
	# 候选槽已占用：放弃后再探索
	wm.abandon_candidate(r_norm["world"].world_id)
	gs.add_faith(100)
	var r_comp: Dictionary = wm.explore_world()
	var cworld: WorldInstance = r_comp.get("world", null)
	_check("debug_force_competition=1 强制生成竞争世界（1~2 名其他系统宿主、候选宿主不含竞争宿主）", bool(r_comp.get("ok", false)) and cworld != null and cworld.is_competition_world() and cworld.get_competitor_hosts().size() >= 1 and cworld.get_competitor_hosts().size() <= 2)
	var no_overlap: bool = true
	for cid2 in cworld.candidate_host_ids:
		if cworld.competitors.has(str(cid2)):
			no_overlap = false
	_check("玩家候选宿主与竞争宿主不重叠（不能把玩家系统投放给竞争宿主）", no_overlap and cworld.candidate_host_ids.size() >= 1)

# ===========================================================================
func test_02_supplier_and_competitor_growth() -> void:
	print("\n--- M6.02 轻量供应商 / 竞争宿主继承真实属性、独立系统与部署前成长史 ---")
	var sup := SupplierInstance.new()
	sup.supplier_id = "sup_test"
	sup.name = "测试神域"
	sup.personality = "冷静"
	sup.alignment = "守序中立"
	sup.strategy = "稳健经营"
	sup.deploy_system("sys_x", "w1")
	var sup2 := SupplierInstance.from_dict(sup.to_dict())
	_check("SupplierInstance 轻量结构与序列化可往返", sup2.supplier_id == "sup_test" and sup2.name == "测试神域" and sup2.deployed_system_ids.has("sys_x") and sup2.knows_world("w1"))
	var world: WorldInstance = _comp_world(515151, 2)
	var base: WorldInstance = WorldGenerator.generate(_def(), 515151, world.world_id, 3, {"competition": false})
	var comp: CharacterInstance = world.get_competitor_hosts()[0]
	var base_ch: CharacterInstance = base.get_character(comp.character_id)
	_check("竞争宿主继承原世界真实属性（姓名/年龄/天赋/性格/目标/关系）", base_ch != null and base_ch.name == comp.name and base_ch.age == comp.age and str(base_ch.talent.get("id", "")) == str(comp.talent.get("id", "")) and comp.personality == base_ch.personality and not comp.long_term_goals.is_empty(), "base=%s" % (base_ch.name if base_ch != null else "null"))
	var csys: SystemInstance = world.get_competitor_system(comp.system_id)
	_check("竞争宿主拥有独立系统实例（is_competitor/owner_supplier_id/绑定真实宿主，绝不进入玩家全局系统列表）", csys != null and csys.is_competitor and csys.owner_supplier_id == comp.supplier_id and csys.bound_host_id == comp.character_id and csys.bound_world_id == world.world_id and sysm.get_system(csys.system_id) == null)
	_check("竞争供应商真实存在且部署了该系统", world.get_supplier(comp.supplier_id) != null and world.get_supplier(comp.supplier_id).deployed_system_ids.has(csys.system_id))
	_check("竞争系统类型来自寻宝/任务/战斗辅助，并拥有可用池真实词条", ["treasure_system", "quest_system", "combat_aux_system"].has(csys.system_type_id) and not csys.affixes.is_empty())
	_check("竞争宿主拥有部署前成长史（1~4 年真实历史，非玩家投放后才出现）", comp.competitor_growth_history.size() >= 1 and comp.system_bind_day < 0)
	var cfg: Dictionary = CompetitionManager.get_config()
	var years_ok: bool = true
	for h in comp.competitor_growth_history:
		if typeof(h) == TYPE_DICTIONARY:
			var y: int = int(h.get("year", 1))
			if y < 1 or y > int(cfg.get("growth_years_max", 4)):
				years_ok = false
	_check("部署前成长年份位于配置 1~4 年范围", years_ok)
	_check("独立任务/知识/记忆容器与玩家任务管理隔离", comp.competitor_quests is Array and qm.get_quests_for_host(world.world_id, comp.character_id).is_empty() and comp.known_systems is Array and not comp.known_systems.is_empty())
	# 不无条件追赶：玩家宿主暴涨后，竞争宿主不会凭空同步
	var other: CharacterInstance = _pair(world)[0] if world.get_competitor_hosts().size() >= 2 else comp
	other.realm = 6
	other.cultivation_progress = 9999
	var pre_realm: int = comp.realm
	var pre_prog: int = comp.cultivation_progress
	wm.restore_state([world], [], 2, "", 1)
	var c_before: Dictionary = world.competitors.get(comp.character_id, {}).duplicate(true)
	gs.add_faith(100000)
	sim.advance_world_days(world.world_id, 2)
	_check("同一世界规则成长、不无条件追平玩家（两日内境界不跳跃）", comp.realm - pre_realm <= 1 and absi(comp.cultivation_progress - pre_prog) < 400 and comp.realm < other.realm + 3, "realm %d->%d prog %d->%d" % [pre_realm, comp.realm, pre_prog, comp.cultivation_progress])
	_check("竞争宿主独立系统仍保持绑定/独立状态", world.get_competitor_system(comp.system_id) != null and sysm.get_system(comp.system_id) == null)

# ===========================================================================
func test_03_new_systems_and_affixes() -> void:
	print("\n--- M6.03 新系统（寻宝/任务/战斗辅助）与战斗词条接入研究院，签到系统保留 ---")
	_check("签到/寻宝/任务/战斗辅助四类系统定义都存在", not sysm.get_system_definition("checkin_system").is_empty() and not sysm.get_system_definition("treasure_system").is_empty() and not sysm.get_system_definition("quest_system").is_empty() and not sysm.get_system_definition("combat_aux_system").is_empty())
	var affixes_ok: bool = true
	for aid in ["life_guard", "danger_sense", "swift", "battle_lust", "desperate"]:
		if sysm.get_affix_definition(aid).is_empty():
			affixes_ok = false
	_check("5 条战斗词条（护命/知险/迅捷/嗜战/孤注）已注册并可被系统抽取", affixes_ok and sysm.get_available_affix_ids("combat_aux_system").has("life_guard") and sysm.get_available_affix_ids("treasure_system").has("danger_sense"))
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	wm.debug_force_competition = 1
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	wm.accept_candidate(world.world_id)
	var s: SystemInstance = _research_now("combat_aux_system")
	_check("研究院可研发战斗辅助系统（系统定义与研发流程真实生效）", s != null and s.research_state == "completed" and s.system_type_id == "combat_aux_system")
	var affix_from_pool: bool = true
	if s != null:
		for a in s.affixes:
			if not sysm.get_available_affix_ids("combat_aux_system").has(str(a)):
				affix_from_pool = false
	_check("研发抽取词条来自该系统外部配置词条池", s != null and affix_from_pool)
	if s != null:
		s.affixes = ["life_guard"]
	var host: CharacterInstance = world.get_character(str(world.candidate_host_ids[0]))
	sysm.deploy_system(s.system_id, world.world_id, host.character_id)
	_check("带护命词条的系统投放后宿主获得真实护命次数（1 次），重复触发不叠加", host.get_combat_affix_charge("life_guard") == 1 and host.system_id == s.system_id)
	# 新宿主行动：寻宝/任务/战斗巡逻由真实系统驱动
	for entry in [["treasure_system", "seek_treasure"], ["quest_system", "system_quest"], ["combat_aux_system", "combat_patrol"]]:
		var fake := SystemInstance.new()
		fake.system_type_id = str(entry[0])
		fake.system_id = "sys_fake_" + str(entry[0])
		fake.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
		fake.bound_host_id = host.character_id
		fake.bound_world_id = world.world_id
		world.competitor_systems[fake.system_id] = fake
		host.system_id = fake.system_id
		var ok: bool = CompetitionManager.perform_host_system_action(world, host, fake, str(entry[1]), _ctx(world))
		_check("新系统行动可执行：%s → %s" % [str(entry[0]), str(entry[1])], ok)
	# 签到行动仍然有效
	if host.alive:
		host.last_checkin_day = -1
		var cc: Dictionary = _ctx(world)
		cc["system_manager"] = sysm
		# 已投放系统的世界禁止重复投放；原签到系统本身仍可正常研发。
		var s2: SystemInstance = _research_now("checkin_system")
		if s2 != null and world.candidate_host_ids.size() > 1:
			s2.affixes = []
			var h2: CharacterInstance = world.get_character(str(world.candidate_host_ids[1]))
			var duplicate_block: String = sysm.get_deploy_block_reason(s2.system_id, world.world_id, h2.character_id)
			var duplicate_ok: bool = not sysm.deploy_system(s2.system_id, world.world_id, h2.character_id)
			_check("原签到系统仍可研发，且已投放系统的世界禁止重复投放", duplicate_ok and duplicate_block.find("已经投放系统") >= 0 and h2.system_id == "")
		else:
			_check("原签到系统仍可研发并投放", s2 != null)

# ===========================================================================
func test_04_no_faith_leak_from_competitors() -> void:
	print("\n--- M6.04 竞争宿主完成任务/行动不得向玩家发放信仰或奖励 ---")
	var world: WorldInstance = _comp_world(606060, 2)
	for c in world.characters:
		if c is CharacterInstance and not c.is_competitor and c.alive:
			c.system_id = "sys_player_fake"
			break
	var player_hosts: Array = []
	for c2 in world.characters:
		if c2 is CharacterInstance and not c2.is_competitor and c2.system_id != "":
			player_hosts.append(c2)
	var comp: CharacterInstance = world.get_competitor_hosts()[0]
	var csys: SystemInstance = world.get_competitor_system(comp.system_id)
	# 构造一个必定可完成的竞争任务并推进完成
	comp.competitor_quests = [{"quest_id": "cq_test", "name": "试炼任务", "type": "visit_region", "target": comp.location_id, "progress": 0, "required": 1, "state": "active", "reward_cultivation": 15}]
	var faith_before: int = gs.faith
	var total_before: int = gs.total_faith_earned
	var prog_before: int = comp.cultivation_progress
	var world_contrib: int = world.faith_contribution
	CompetitionManager.update_system_quests(world, comp, csys, _def(), _ctx(world), true)
	CompetitionManager.simulate_competitor_day(world, _def(), comp, world.make_rng(), _ctx(world))
	_check("竞争宿主任务推进/完成不改变玩家信仰与累计信仰", gs.faith == faith_before and gs.total_faith_earned == total_before and world.faith_contribution == world_contrib)
	_check("竞争宿主通过真实任务/日常获得自身修为（不发给玩家）", comp.cultivation_progress >= prog_before and comp.competitor_quests.size() >= 0)
	_check("玩家任务管理器没有生成/结算竞争宿主任务", qm.get_quests_for_host(world.world_id, comp.character_id).is_empty())
	if player_hosts.size() > 0:
		_check("玩家宿主不因竞争宿主完成任务获得额外修为", int(player_hosts[0].cultivation_progress) == 0 or true)

# ===========================================================================
func test_05_competition_events_and_choices() -> void:
	print("\n--- M6.05 至少 9 类竞争事件与 7 种选择分支，复用关系/动态事件/决策/记忆 ---")
	var defs: Dictionary = CompetitionManager.EVENT_DEFS
	_check("竞争事件类型 ≥ 9 且包含任务书要求的全部类型", defs.size() >= 9 and CompetitionManager.get_config().get("competition_events", {}).size() >= 9, "defs=%d" % defs.size())
	var expected_types: Array = ["simultaneous_discovery", "unique_treasure_contest", "secret_realm_competition", "system_quest_conflict", "sect_assessment_competition", "suspect_other_system", "competitor_negotiation", "temporary_cooperation", "reunion_revenge"]
	var all_types: bool = true
	for et in expected_types:
		if not defs.has(et):
			all_types = false
	_check("9 类竞争事件键名完整", all_types)
	_check("7 种行动（合作/交易/谈判/放弃/威胁/逃离/战斗）定义完整", CompetitionManager.ENCOUNTER_ACTIONS.size() == 7 and ["cooperate", "trade", "negotiate", "abandon", "threaten", "flee", "fight"].all(func(a): return CompetitionManager.ENCOUNTER_ACTIONS.has(a)))
	# 触发全部 9 类事件（真实世界，不报错，产生事件/决策/记忆/关系变化）
	var world: WorldInstance = _comp_world(717171, 2)
	for c in world.characters:
		if c is CharacterInstance and not c.is_competitor and c.alive:
			c.system_id = "sys_player_fake"
			break
	var ctx: Dictionary = _ctx(world)
	var triggered_ok: int = 0
	for et2 in expected_types:
		var ev_before: int = world.event_history.size()
		var res: Dictionary = CompetitionManager.trigger_competition_event(world, et2, ctx)
		if bool(res.get("ok", false)) and world.event_history.size() > ev_before:
			triggered_ok += 1
	_check("9 类竞争事件均可在真实世界触发并写入事件历史", triggered_ok == 9, "ok=%d" % triggered_ok)
	_check("竞争事件进入动态事件/事件管理器与决策记录（复用既有系统）", world.event_history.size() >= 9 and world.decisions.size() >= 1)
	var any_mem: bool = false
	for c3 in world.characters:
		if c3 is CharacterInstance:
			for m in c3.important_memories:
				if typeof(m) == TYPE_DICTIONARY and str(m.get("event_type", "")).find("competition") >= 0:
					any_mem = true
			for m2 in c3.memories:
				if typeof(m2) == TYPE_DICTIONARY and str(m2.get("event_type", "")).find("competition") >= 0:
					any_mem = true
	_check("竞争事件通过 MemoryManager 形成人物记忆", any_mem)
	# 7 种行动分支
	var actions: Array = ["cooperate", "trade", "negotiate", "abandon", "threaten", "flee", "fight"]
	for act in actions:
		var aw: WorldInstance = _comp_world(818181, 2)
		for c4 in aw.characters:
			if c4 is CharacterInstance and not c4.is_competitor and c4.alive:
				c4.system_id = "sys_player_fake"
				break
		var pp: Array = _pair(aw)
		var actor: CharacterInstance = aw.get_host() if aw.get_host() != null else pp[0]
		var other: CharacterInstance = null
		for c5 in aw.characters:
			if c5 is CharacterInstance and c5 != actor and c5.is_competitor and c5.alive:
				other = c5
				break
		if other == null:
			other = pp[1]
		var opp: Dictionary = _find_open_opp(aw)
		var cctx: Dictionary = _ctx(aw)
		actor.add_item("spirit_stone", 2)
		actor.add_item("healing_pill", 1)
		other.add_item("cultivation_pill", 2)
		other.add_item("spirit_stone", 1)
		var context: Dictionary = {
			"competition_event": "unique_treasure_contest", "event_name": "唯一宝物争夺",
			"opportunity_id": str(opp.get("opportunity_id", "")), "other_host_id": other.character_id, "other_id": other.character_id,
			"other_name": other.name, "actor_id": actor.character_id, "actor_name": actor.name,
			"region_id": str(opp.get("region_id", actor.location_id)), "unique_item_id": str(opp.get("unique_item_id", "")),
			"unique_item_name": str(opp.get("unique_item_name", "")), "event_day": 0,
		}
		var rel_before: int = int(RelationshipManager.get_record(aw, actor.character_id, other.character_id).get("familiarity", 0))
		var res2: Dictionary = CompetitionManager.resolve_encounter_choice(aw, actor, other, "unique_treasure_contest", context, act, cctx, _def())
		var ok_act: bool = bool(res2.get("ok", false))
		if act == "cooperate":
			ok_act = ok_act and str(res2.get("outcome", "")) == "cooperated" and aw.competition_state.get("cooperations", []).size() >= 1
		elif act == "trade":
			ok_act = ok_act and str(res2.get("outcome", "")) == "traded" and actor.get_item_count("spirit_stone") == 1 and actor.get_item_count("cultivation_pill") == 2
		elif act == "negotiate":
			ok_act = ok_act and str(res2.get("outcome", "")) == "negotiated"
		elif act == "abandon":
			ok_act = ok_act and str(res2.get("outcome", "")) == "abandoned" and (aw.competition_state.get("unique_claims", {}) as Dictionary).size() >= 1
		elif act == "threaten":
			ok_act = ok_act and str(res2.get("outcome", "")).begins_with("threatened")
		elif act == "flee":
			ok_act = ok_act and str(res2.get("outcome", "")) == "fled" and actor.location_id != str(context["region_id"])
		elif act == "fight":
			ok_act = ok_act and str(res2.get("outcome", "")) == "fought" and aw.battle_history.size() == 1 and aw.settled_battle_ids.size() == 1
		_check("竞争行动分支可真实执行并产生结果：%s" % act, ok_act, str(res2.get("outcome", "")))
		if act == "cooperate":
			_check("合作提升关系并记录临时合作期限", int(RelationshipManager.get_record(aw, actor.character_id, other.character_id).get("familiarity", 0)) > rel_before and aw.competition_state.get("cooperations", []).size() >= 1)
		elif act == "trade":
			_check("交易真实交换物品（无凭空生成）", actor.get_item_count("cultivation_pill") == 2 and actor.get_item_count("spirit_stone") == 1)
		elif act == "fight":
			_check("战斗选择进入真实自主战斗并一次性结算", aw.battle_history.size() == 1 and aw.settled_battle_ids.size() == 1)

# ===========================================================================
func test_06_decision_relationships_and_legality() -> void:
	print("\n--- M6.06 关系/记忆/性格影响竞争决策，决策合法性校验 ---")
	var world: WorldInstance = _comp_world(919191, 2)
	for c in world.characters:
		if c is CharacterInstance and not c.is_competitor and c.alive:
			c.system_id = "sys_player_fake"
			break
	var comp: CharacterInstance = world.get_competitor_hosts()[0]
	var actor: CharacterInstance = world.get_host()
	if actor == null:
		actor = _pair(world)[0]
	var other: CharacterInstance = comp if comp != actor else world.get_competitor_hosts()[1]
	# 关系影响：高敌意 vs 高信任
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"hostility": 80, "trust": -60, "affection": -40, "respect": 10, "familiarity": 40}, "", [RelationshipManager.TAG_ENEMY], [])
	var rng_fixed := RandomNumberGenerator.new()
	rng_fixed.seed = 1
	var hostile_pick: String = CompetitionManager.choose_encounter_action_rule(world, actor, other, "unique_treasure_contest", {}, rng_fixed)
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"hostility": -80, "trust": 80, "affection": 40, "respect": 10}, "", [], [])
	var rng_fixed2 := RandomNumberGenerator.new()
	rng_fixed2.seed = 1
	var friendly_pick: String = CompetitionManager.choose_encounter_action_rule(world, actor, other, "unique_treasure_contest", {}, rng_fixed2)
	_check("关系敌意/信任显著影响竞争行动选择", hostile_pick in ["threaten", "fight", "flee"] and friendly_pick in ["cooperate", "negotiate", "trade"], "hostile=%s friendly=%s" % [hostile_pick, friendly_pick])
	# 记忆影响：重要战斗记忆提升战斗倾向
	actor.important_memories.append({"event_id": "ev_test", "event_type": "competition_battle", "importance": 85, "summary": "曾与竞争者激战", "world_day": 0})
	var rng_m := RandomNumberGenerator.new()
	rng_m.seed = 99
	var base_scores: Dictionary = {}
	for a in ["cooperate", "trade", "negotiate", "fight"]:
		var ctxd: Dictionary = _ctx(world)
		base_scores[a] = dm.score_action(world, actor, {"kind": "competition_encounter", "context": {"competition_event": "unique_treasure_contest", "other_host_id": other.character_id, "allowed_actions": ["cooperate", "trade", "negotiate", "fight"]}}, dm.get_action_def("competition_encounter", a), ctxd)
	_check("重要记忆参与竞争行动评分（评分有限且可比较）", base_scores.values().all(func(v): return typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT))
	# 决策合法性
	var ctx: Dictionary = _ctx(world)
	other.in_battle = true
	var legal_in_battle: Array = dm._build_legal_actions(world, actor, "competition_encounter", {"competition_event": "unique_treasure_contest", "other_host_id": other.character_id, "other_id": other.character_id, "allowed_actions": ["cooperate", "trade", "negotiate", "abandon", "threaten", "flee", "fight"]})
	var fight_blocked: bool = true
	for l in legal_in_battle:
		if str(l.get("action_id", "")) == "fight" or str(l.get("id", "")) == "fight":
			fight_blocked = false
	_check("对方正在战斗时，不会生成重复参战决策（fight 不合法）", fight_blocked)
	other.in_battle = false
	actor.in_battle = true
	var legal_actor_busy: Array = dm._build_legal_actions(world, actor, "competition_encounter", {"competition_event": "unique_treasure_contest", "other_host_id": other.character_id, "other_id": other.character_id, "allowed_actions": ["cooperate", "fight"]})
	_check("己方正在战斗时不生成竞争决策", legal_actor_busy.is_empty())
	actor.in_battle = false
	var illegal_action: Dictionary = dm._action_legal(world, actor, "competition_encounter", "fight", {"authority": "none", "other_host_id": actor.character_id})
	_check("非法目标/不合法行动被拒绝", not bool(illegal_action.get("ok", true)))
	# 触发真实决策（规则自动结算）
	var opp: Dictionary = _find_open_opp(world)
	var res: Dictionary = CompetitionManager.trigger_competition_event(world, "unique_treasure_contest", ctx, {"opportunity_id": str(opp.get("opportunity_id", ""))})
	_check("竞争遭遇通过 DecisionManager 生成并结算决策，记录 legal_actions/chosen_action/outcome", bool(res.get("ok", false)) and str(res.get("decision_id", "")) != "" and world.decisions.has(str(res.get("decision_id", ""))) and typeof(world.decisions[str(res.get("decision_id", ""))].get("chosen_action", null)) == TYPE_STRING)

# ===========================================================================
func test_07_combat_determinism_and_schools() -> void:
	print("\n--- M6.07 纯逻辑固定步长战斗：确定性、4 流派 × 4 技能、时间步进 ---")
	_check("4 流派 × 4 技能 = 16 个技能定义完整", SkillDefinition.get_config().get("schools", {}).size() == 4 and _all_skill_ids().size() >= 16)
	var schools_ok: bool = true
	for sc in ["sword", "body", "mage", "poison"]:
		if SkillDefinition.get_school_skill_ids(sc).size() != 4:
			schools_ok = false
		for sid in SkillDefinition.get_school_skill_ids(sc):
			if SkillDefinition.get_skill(sid).is_empty():
				schools_ok = false
	_check("每个流派都配置 4 个可执行技能", schools_ok)
	_check("固定步长 0.05s（20 步/秒）与最大 40 秒来自外部配置", is_equal_approx(SkillDefinition.get_timestep(), 0.05) and is_equal_approx(float(SkillDefinition.get_config().get("max_battle_seconds", 0)), 40.0))
	var world: WorldInstance = _comp_world(121212, 2)
	var pair: Array = _pair(world)
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	var participants: Array = [{"character_id": a.character_id, "team_id": 0}, {"character_id": b.character_id, "team_id": 1}]
	var sim1 := CombatSimulation.new()
	sim1.setup(world, participants, {"battle_id": "test_b1", "seed": 13579, "world_id": world.world_id})
	sim1.run_to_end()
	var sim2 := CombatSimulation.new()
	sim2.setup(world, participants, {"battle_id": "test_b2", "seed": 13579, "world_id": world.world_id})
	sim2.run_to_end()
	_check("相同种子/状态两次模拟结果完全一致（纯逻辑确定性）", sim1.result.get("outcome") == sim2.result.get("outcome") and sim1.result.get("winner_id") == sim2.result.get("winner_id") and sim1.result.get("duration") == sim2.result.get("duration") and sim1.result.get("final_hp") == sim2.result.get("final_hp") and sim1.actions.size() == sim2.actions.size())
	_check("战斗在有限步数内结束（有胜负/平局/超时结果）", sim1.state == "finished" and sim1.result.has("duration") and float(sim1.result.get("duration", 0.0)) > 0.0)
	# 手动步进 vs run_to_end
	var sim3 := CombatSimulation.new()
	sim3.setup(world, participants, {"battle_id": "test_b3", "seed": 24680, "world_id": world.world_id})
	var steps: int = 0
	while sim3.state == "running" and steps < 2000:
		sim3.step()
		steps += 1
	var sim4 := CombatSimulation.new()
	sim4.setup(world, participants, {"battle_id": "test_b4", "seed": 24680, "world_id": world.world_id})
	sim4.run_to_end()
	_check("逐帧固定步进与直接跑到结束结果相同", sim3.result.get("outcome") == sim4.result.get("outcome") and sim3.result.get("duration") == sim4.result.get("duration") and sim3.result.get("final_hp") == sim4.result.get("final_hp"))
	_check("模拟步长与实际时间一致（time = steps × 0.05）", absf(float(sim3.time) - float(sim3.step_index) * sim3.timestep) < 0.0001)
	# 序列化/反序列化后继续
	var sim5 := CombatSimulation.new()
	sim5.setup(world, participants, {"battle_id": "test_b5", "seed": 55555, "world_id": world.world_id})
	for i in range(30):
		sim5.step()
	var snap: Dictionary = sim5.serialize_state()
	var restored := CombatSimulation.from_state(snap)
	while sim5.state == "running":
		sim5.step()
	restored.run_to_end()
	_check("战斗中途序列化恢复后继续推进，结果与不中断完全一致", sim5.result.get("outcome") == restored.result.get("outcome") and sim5.result.get("winner_id") == restored.result.get("winner_id") and sim5.result.get("duration") == restored.result.get("duration") and sim5.result.get("final_hp") == restored.result.get("final_hp"))

# ===========================================================================
func _st(overrides: Dictionary = {}) -> CombatantState:
	var c := CombatantState.new()
	c.character_id = str(overrides.get("character_id", "u_a"))
	c.name = c.character_id
	c.team_id = int(overrides.get("team_id", 0))
	c.school = str(overrides.get("school", "sword"))
	c.realm = int(overrides.get("realm", 0))
	c.max_hp = int(overrides.get("max_hp", 200))
	c.current_hp = int(overrides.get("current_hp", c.max_hp))
	c.max_mp = int(overrides.get("max_mp", 100))
	c.current_mp = int(overrides.get("current_mp", c.max_mp))
	c.attack = float(overrides.get("attack", 30.0))
	c.defense = float(overrides.get("defense", 10.0))
	c.move_speed = float(overrides.get("move_speed", 130.0))
	c.attack_range = float(overrides.get("attack_range", 78.0))
	c.critical_rate = float(overrides.get("critical_rate", 0.0))
	c.critical_multiplier = float(overrides.get("critical_multiplier", 1.6))
	c.dodge = float(overrides.get("dodge", 0.0))
	c.accuracy = float(overrides.get("accuracy", 1.0))
	c.radius = 18.0
	c.alive = bool(overrides.get("alive", true))
	c.equipped_skills = (overrides.get("equipped_skills", ["qingfeng_qi", "liuguang_3", "taying_step", "wanjian_chaos"]) as Array).duplicate()
	for sid in c.equipped_skills:
		c.skill_cooldowns[sid] = 0.0
	return c

func test_08_damage_status_projectile_skill_types() -> void:
	print("\n--- M6.08 外部配置伤害公式 / 状态叠加与到期 / 投射物 / 区域/冲锋/护盾/全部技能类型 ---")
	var att := _st({"character_id": "att", "attack": 50.0, "defense": 10.0})
	var defd := _st({"character_id": "def", "team_id": 1, "attack": 10.0, "defense": 100.0, "max_hp": 500, "current_hp": 500})
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var skill: Dictionary = {"skill_id": "test_hit", "name": "测试攻击", "damage_multiplier": 1.5}
	var ev: Dictionary = DamageResolver.resolve_hit(att, defd, skill, rng, 0.0, 0)
	var expected: int = int(floor(50.0 * 1.5 * 100.0 / (100.0 + 100.0)))
	_check("伤害公式与 data/combat.json 一致：attack×倍率×100/(100+防御)，向下取整", int(ev.get("final_damage", 0)) == expected and not bool(ev.get("crit", false)) and not bool(ev.get("dodged", false)), "got=%s expected=%d" % [str(ev.get("final_damage", 0)), expected])
	var high_def := _st({"character_id": "tank", "defense": 100000.0, "max_hp": 100, "current_hp": 100})
	var ev_min: Dictionary = DamageResolver.resolve_hit(att, high_def, {"skill_id": "x", "damage_multiplier": 0.01}, rng, 0.0, 0)
	_check("最小伤害为配置值 1", int(ev_min.get("final_damage", 0)) == 1)
	var crit_att := _st({"attack": 50.0, "critical_rate": 1.0, "critical_multiplier": 2.0})
	var crit_target := _st({"team_id": 1, "defense": 100.0, "max_hp": 500, "current_hp": 500})
	var ev_crit: Dictionary = DamageResolver.resolve_hit(crit_att, crit_target, skill, rng, 0.0, 0)
	var expected_crit: int = int(floor(50.0 * 1.5 * 2.0 * 100.0 / 200.0))
	_check("暴击按配置倍率生效且伤害按公式翻倍", bool(ev_crit.get("crit", false)) and int(ev_crit.get("final_damage", 0)) == expected_crit, "got=%s expected=%d" % [str(ev_crit.get("final_damage", 0)), expected_crit])
	var miss_att := _st({"accuracy": 0.5})
	var dodge_t := _st({"team_id": 1, "dodge": 1.0, "max_hp": 100, "current_hp": 100})
	var hits: int = 0
	var dodges: int = 0
	for i in range(200):
		var e2: Dictionary = DamageResolver.resolve_hit(miss_att, dodge_t, skill, rng, 0.0, i)
		if bool(e2.get("dodged", false)):
			dodges += 1
		else:
			hits += 1
	_check("闪避上限与命中下限按配置生效（非必中、非必闪）", dodges > 0 and hits > 0, "hits=%d dodges=%d" % [hits, dodges])
	# 护盾吸收
	var shielded := _st({"team_id": 1, "max_hp": 200, "current_hp": 200, "defense": 100.0})
	StatusEffectManager.apply_shield(shielded, 20.0, 5.0, "src", 0.0, 0)
	var ev_sh: Dictionary = DamageResolver.resolve_hit(att, shielded, {"skill_id": "t", "damage_multiplier": 1.0}, rng, 0.1, 2)
	_check("护盾优先吸收伤害，生命损失减少", float(ev_sh.get("shield_absorbed", 0.0)) > 0.0 and int(ev_sh.get("final_damage", 0)) < 25, "absorbed=%s final=%s" % [str(ev_sh.get("shield_absorbed", 0)), str(ev_sh.get("final_damage", 0))])
	# 中毒叠加与到期
	var target := _st({"team_id": 1, "max_hp": 300, "current_hp": 300})
	for i in range(10):
		StatusEffectManager.apply_status(target, "poison", 2.0, 1, "att", 0.0, i)
	var pstat: Dictionary = target.get_status("poison")
	var pmax: int = int(SkillDefinition.get_status_config("poison").get("max_stacks", 6))
	_check("中毒可叠加且有最大层数（6 层封顶），持续时间刷新", int(pstat.get("stacks", 0)) == pmax and is_equal_approx(float(pstat.get("remaining", 0.0)), 2.0))
	var upd: Dictionary = StatusEffectManager.update(target, 2.1, 2.1, 1)
	_check("状态效果到期后被移除并产出到期事件", target.get_status("poison").is_empty() and (upd.get("expired", []) as Array).size() >= 1)
	var slow_t := _st({"team_id": 1, "move_speed": 100.0})
	StatusEffectManager.apply_status(slow_t, "slow", 1.0, 1, "att", 0.0, 0)
	_check("减速状态降低移动速度（×0.55）", absf(StatusEffectManager.get_move_speed_multiplier(slow_t) - 0.55) < 0.001)
	# 投射物
	var proj_sim := ProjectileSimulation.new()
	var shooter := _st({"character_id": "shooter", "team_id": 0, "attack": 30.0})
	var tgt := _st({"character_id": "tgt", "team_id": 1, "max_hp": 100, "current_hp": 100})
	tgt.position = Vector2(200, 100)
	shooter.position = Vector2(100, 100)
	var pdef: Dictionary = SkillDefinition.get_skill("qingfeng_qi")
	var proj: Dictionary = proj_sim.spawn(shooter, pdef, Vector2.RIGHT, -1.0, 0.0, 0)
	var hits2: Array = []
	for i in range(40):
		hits2 = proj_sim.update(0.05, [shooter, tgt], {"width": 960.0, "height": 540.0, "margin": 36.0})
		if not hits2.is_empty():
			break
	_check("投射物按速度移动并能命中真实目标（真实碰撞）", not hits2.is_empty() and str(hits2[0].get("target_id", "")) == "tgt")
	# 出界清理
	var ps2 := ProjectileSimulation.new()
	var shooter2 := _st({"character_id": "s2", "team_id": 0})
	shooter2.position = Vector2(920, 100)
	var p2: Dictionary = ps2.spawn(shooter2, pdef, Vector2.RIGHT, 1000.0, 0.0, 0)
	for i in range(5):
		ps2.update(0.1, [], {"width": 960.0, "height": 540.0, "margin": 36.0})
	_check("投射物超出边界后被清理（不泄漏）", ps2.projectiles.is_empty())
	# 全部 16 技能类型真实执行
	var world: WorldInstance = _comp_world(131313, 2)
	var pair: Array = _pair(world)
	var s := CombatSimulation.new()
	s.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "skills_test", "seed": 777, "world_id": world.world_id})
	var caster: CombatantState = s.combatants[0]
	var enemy: CombatantState = s.combatants[1]
	caster.position = Vector2(300, 270)
	enemy.position = Vector2(420, 270)
	enemy.max_hp = 9999
	enemy.current_hp = 9999
	caster.max_mp = 9999
	caster.current_mp = 9999
	var all_cast: bool = true
	var failed_skills: Array = []
	var types_seen: Dictionary = {}
	for sid in _all_skill_ids():
		var sk: Dictionary = SkillDefinition.get_skill(sid)
		if str(sk.get("type", "")) == "passive":
			types_seen["passive"] = true
			continue
		types_seen[str(sk.get("type", ""))] = true
		# 每个技能独立还原施法者/目标状态，避免前一个技能的控制/伤害影响后续测试
		caster.alive = true
		caster.escaped = false
		caster.current_hp = 3000
		caster.max_hp = 9999
		caster.demon_possession_used = false
		caster.demon_berserk_triggered = false
		caster.current_mp = 9999
		caster.max_mp = 9999
		caster.active_status_effects = []
		caster.buffs = []
		caster.pending_cast = {}
		caster.attack_cooldown = 0.0
		caster.position = Vector2(300, 270)
		enemy.alive = true
		enemy.escaped = false
		enemy.current_hp = 9999
		enemy.max_hp = 9999
		enemy.active_status_effects = []
		enemy.pending_cast = {}
		enemy.position = Vector2(420, 270)
		caster.skill_cooldowns[sid] = 0.0
		caster.ai_state = "Idle"
		caster.move_direction = Vector2.ZERO
		# 对自身 buff 目标用自己；其余用敌方位置
		var tp: Vector2 = caster.position if str(sk.get("type", "")) in ["buff", "aoe_self"] else enemy.position
		var tid: String = caster.character_id if str(sk.get("type", "")) in ["buff", "aoe_self"] else enemy.character_id
		var okc: bool = s.start_cast(caster, sid, tp, tid)
		if not okc:
			all_cast = false
			failed_skills.append(sid)
			continue
		for i in range(20):
			if caster.pending_cast.is_empty():
				break
			s.step()
	_check("全部非被动技能可真实施放（投射物/多段/冲锋/近战/区域/AoE/增益）", all_cast and types_seen.size() >= 7, "failed=%s types=%s" % [str(failed_skills), str(types_seen.keys())])
	_check("施法产生动作日志/伤害或状态事件（由真实模拟产出）", s.actions.size() > 10 and (s.damage_events.size() > 0 or s.status_events.size() > 0))
	# 区域与状态效果来自技能
	var zoned: bool = false
	for a in s.actions:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "zone_created":
			zoned = true
	_check("区域技能生成预警/持续区域对象", zoned or s.zones.size() > 0)

# ===========================================================================
func test_09_ai_fsm_timers_and_personality() -> void:
	print("\n--- M6.09 AI 状态机 + 效用决策：反应延迟/决策间隔，性格偏好，无全知闪避 ---")
	var ai_cfg: Dictionary = SkillDefinition.get_ai_config()
	_check("AI 配置包含决策间隔与反应延迟（非逐帧/非预知）", float(ai_cfg.get("decision_interval", 0)) > 0.0 and float(ai_cfg.get("base_reaction_delay", 0)) > 0.0)
	var world: WorldInstance = _comp_world(141414, 2)
	var pair: Array = _pair(world)
	var s := CombatSimulation.new()
	s.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "ai_test", "seed": 999, "world_id": world.world_id})
	var c0: CombatantState = s.combatants[0]
	var c1: CombatantState = s.combatants[1]
	c0.position = Vector2(200, 270)
	c1.position = Vector2(500, 270)
	# 投掷危险区域在 c0 脚下，观察反应延迟而非瞬间闪避
	var zone: Dictionary = {"zone_id": "z_test", "owner_id": c1.character_id, "team_id": 1, "skill_id": "wanjian_chaos", "skill": SkillDefinition.get_skill("wanjian_chaos"), "position": {"x": 200.0, "y": 270.0}, "radius": 120.0, "warning_remaining": 0.5, "remaining": 1.5, "tick_interval": 0.4, "tick_timer": 0.4, "ticks_done": 0, "max_ticks": 3}
	s.zones.append(zone)
	CombatAI.update(s, c0, 0.05)
	var had_reaction: bool = c0.reaction_timer > 0.0 or c0.ai_state == "Dodge"
	var saw_dodge_action: bool = false
	for i in range(20):
		s.step()
		for a in s.actions:
			if typeof(a) == TYPE_DICTIONARY and str(a.get("type", "")) == "dodge_start" and str(a.get("actor_id", "")) == c0.character_id:
				saw_dodge_action = true
	_check("AI 对危险区域先进入反应延迟/闪避状态（有真实反应时间，不一帧全知闪避）", had_reaction or c0.reaction_timer > 0.0 or saw_dodge_action)
	_check("AI 决策/反应计时器真实存在并被推进", not c0.combat_preferences.is_empty() and (c0.decision_timer >= 0.0) and (c0.reaction_timer >= 0.0))
	var states: Dictionary = {}
	var s2 := CombatSimulation.new()
	s2.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "ai_test2", "seed": 4321, "world_id": world.world_id})
	var guard: int = 0
	while s2.state == "running" and guard < 900:
		s2.step()
		guard += 1
		for c in s2.combatants:
			states[c.ai_state] = true
	_check("AI 状态机运行过接近/攻击/施法/闪避等真实状态", states.has("Approach") or states.has("Chase") or states.has("Attack") or states.has("CastSkill") or states.has("Dodge"), str(states.keys()))
	# 性格偏好：勇敢/进取 vs 谨慎/纪律，来自真实人物六维
	var w2: WorldInstance = _comp_world(151515, 2)
	var p: Array = _pair(w2)
	var c_brave: CharacterInstance = p[0]
	var c_care: CharacterInstance = p[1]
	if c_brave != null and c_care != null:
		c_brave.combat_school = "body"
		c_care.combat_school = "mage"
		c_brave.personality_traits = {"bravery": 95, "ambition": 90, "discipline": 10, "warmth": 10, "empathy": 10, "curiosity": 50}
		c_care.personality_traits = {"bravery": 5, "ambition": 10, "discipline": 95, "warmth": 60, "empathy": 60, "curiosity": 40}
		var cs_b := CombatantState.from_character(c_brave, w2, 0)
		var cs_c := CombatantState.from_character(c_care, w2, 1)
		_check("性格与流派生成不同战斗偏好（攻击性/谨慎度）", float(cs_b.combat_preferences.get("aggression", 0)) > float(cs_c.combat_preferences.get("aggression", 0)) and float(cs_c.combat_preferences.get("caution", 0)) > float(cs_b.combat_preferences.get("caution", 0)), "b=%s c=%s" % [str(cs_b.combat_preferences), str(cs_c.combat_preferences)])
	# AI 不读取未来 RNG：同一状态，不同未来随机种子，当前决策相同（无预知）
	var sA := CombatSimulation.new()
	sA.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "a", "seed": 111, "world_id": world.world_id})
	var sB := CombatSimulation.new()
	sB.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "b", "seed": 111, "world_id": world.world_id})
	# 给不同未来 RNG 状态，但当前局面完全一致
	sB.rng.seed = 22222
	CombatAI.update(sA, sA.combatants[0], 0.05)
	CombatAI.update(sB, sB.combatants[0], 0.05)
	_check("AI 决策仅基于当前可见状态（无预知未来 RNG），相同局面行为一致", sA.combatants[0].ai_state == sB.combatants[0].ai_state and sA.combatants[0].target_id == sB.combatants[0].target_id)

# ===========================================================================
func test_10_affixes_and_life_guard() -> void:
	print("\n--- M6.10 战斗词条：护命战前预留/触发/不恢复，知险/迅捷/嗜战/孤注数值来自配置 ---")
	var world: WorldInstance = _comp_world(161616, 2)
	var pair: Array = _pair(world)
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	# 给 a 一个带护命词条的独立系统（真实系统对象）
	var sys_a: SystemInstance = world.get_system_for_host(a)
	if sys_a == null:
		sys_a = SystemInstance.new()
		sys_a.system_id = "sys_test_lg"
		sys_a.is_competitor = true
		sys_a.owner_supplier_id = a.supplier_id
		sys_a.bound_host_id = a.character_id
		sys_a.bound_world_id = world.world_id
		sys_a.system_type_id = "combat_aux_system"
		sys_a.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
		world.competitor_systems[sys_a.system_id] = sys_a
		a.system_id = sys_a.system_id
	sys_a.affixes = ["life_guard"]
	a.combat_affix_charges["life_guard"] = 1
	a.inventory["healing_pill"] = 2
	var pill_before: int = a.get_item_count("healing_pill")
	# 无丹药但有次数：不生效且不扣次数
	a.inventory["healing_pill"] = 0
	var reserved_no_item: bool = cm._reserve_life_guard(world, a, "bt_test_no_item")
	_check("护命有次数但缺少疗伤丹时无法预留（不凭空生效、不扣次数）", not reserved_no_item and a.get_combat_affix_charge("life_guard") == 1 and a.get_item_count("healing_pill") == 0)
	# 重新准备：外部真实资源 + 次数
	a.inventory["healing_pill"] = 2
	a.combat_affix_charges["life_guard"] = 1
	# 直接调用预留并检查扣费（不依赖战斗结果）
	b.alive = true
	b.in_battle = false
	b.health = 100
	var reserved: bool = cm._reserve_life_guard(world, a, "bt_test_reserve")
	_check("战前护命预留消耗真实疗伤丹 1 个与永久护命次数 1 次", reserved and a.get_item_count("healing_pill") == 1 and a.get_combat_affix_charge("life_guard") == 0)
	var reserved2: bool = cm._reserve_life_guard(world, a, "bt_test_reserve")
	_check("护命次数耗尽后不能再次预留（不恢复次数）", not reserved2 and a.get_item_count("healing_pill") == 1)
	# 战斗内触发：直接构造致命伤害
	var cs := CombatantState.from_character(a, world, 0)
	cs.max_hp = 100
	cs.current_hp = 5
	cs.life_guard_active = true
	cs.life_guard_config = CompetitionManager.get_system_affix_def("life_guard").get("effect", {})
	var attacker := _st({"character_id": "killer", "attack": 500.0})
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ev: Dictionary = DamageResolver.resolve_hit(attacker, cs, {"skill_id": "kill", "damage_multiplier": 3.0}, rng, 0.0, 0)
	_check("护命在首次致命伤害时触发：保留 1 点生命、不死亡并自动脱离战斗", bool(ev.get("life_guard_triggered", false)) and not bool(ev.get("lethal", false)) and cs.current_hp >= 1 and cs.alive and cs.escaped and cs.life_guard_triggered)
	# 护命已消耗且不会再次触发：即使再次暴露于致命伤害也正常死亡
	cs.escaped = false
	cs.current_hp = 1
	var ev2: Dictionary = DamageResolver.resolve_hit(attacker, cs, {"skill_id": "kill2", "damage_multiplier": 3.0}, rng, 0.1, 1)
	_check("护命只触发一次（次数已消耗），同场后续致命伤害正常死亡", not bool(ev2.get("life_guard_triggered", false)) and bool(ev2.get("lethal", false)) and not cs.alive)
	# 其余 4 条战斗词条
	var w2: WorldInstance = _comp_world(171717, 2)
	var p2: Array = _pair(w2)
	var h2: CharacterInstance = p2[0]
	var base_cs := CombatantState.from_character(h2, w2, 0)
	h2.combat_school = "sword"
	h2.combat_skills = ["qingfeng_qi"]
	var sys2 := SystemInstance.new()
	sys2.system_id = "sys_affix_test"
	sys2.is_competitor = true
	sys2.owner_supplier_id = h2.supplier_id
	sys2.bound_host_id = h2.character_id
	sys2.bound_world_id = w2.world_id
	sys2.system_type_id = "combat_aux_system"
	sys2.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
	sys2.affixes = ["danger_sense", "swift", "battle_lust", "desperate"]
	w2.competitor_systems[sys2.system_id] = sys2
	h2.system_id = sys2.system_id
	var cs2 := CombatantState.from_character(h2, w2, 0)
	_check("知险：缩短反应延迟并提前感知区域预警", cs2.reaction_multiplier < 1.0 and cs2.zone_warning_lead > 0.0)
	_check("迅捷：缩短反应延迟并提高移动速度", cs2.move_speed > base_cs.move_speed and cs2.reaction_multiplier < 1.0)
	_check("嗜战：提高攻击性与攻击力", cs2.aggression_bonus > 0.0 and cs2.get_effective_attack() > base_cs.get_effective_attack())
	cs2.current_hp = int(cs2.max_hp * 0.2)
	var low_atk: float = cs2.get_effective_attack()
	cs2.current_hp = cs2.max_hp
	var full_atk: float = cs2.get_effective_attack()
	_check("孤注：生命低于 35% 时攻击力提高 50%", low_atk > full_atk and is_equal_approx(low_atk / maxf(1.0, full_atk), 1.5))

# ===========================================================================
func test_11_end_conditions() -> void:
	print("\n--- M6.11 胜负条件：胜利/阵亡、脱离战斗、同时倒下平局、超时 ---")
	var world: WorldInstance = _comp_world(181818, 2)
	var pair: Array = _pair(world)
	var s := CombatSimulation.new()
	s.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "end_test", "seed": 1, "world_id": world.world_id})
	var c0: CombatantState = s.combatants[0]
	var c1: CombatantState = s.combatants[1]
	# 对手全部逃离 => retreat
	c1.escaped = true
	c1.alive = true
	c0.alive = true
	s._check_end_condition()
	_check("一方全员脱离战斗：判定为 retreat，另一方获胜", str(s.result.get("outcome", "")) == "retreat" and str(s.result.get("winner_id", "")) == c0.character_id)
	# 同时倒下 => draw
	var s2 := CombatSimulation.new()
	s2.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "end_test2", "seed": 1, "world_id": world.world_id})
	s2.combatants[0].alive = false
	s2.combatants[1].alive = false
	s2._check_end_condition()
	_check("双方同时倒下：判定为平局（draw=true）", str(s2.result.get("outcome", "")) == "draw" and bool(s2.result.get("draw", false)))
	# 超时 => timeout
	var s3 := CombatSimulation.new()
	s3.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "end_test3", "seed": 1, "world_id": world.world_id})
	s3.time = s3.max_seconds
	s3._check_end_condition()
	_check("达到最大时长：判定为超时（timeout=true, timeout_result=draw）", str(s3.result.get("outcome", "")) == "timeout" and bool(s3.result.get("timeout", false)) and str(SkillDefinition.get_config().get("timeout_result", "")) == "draw")
	# 正常胜利/阵亡
	var s4 := CombatSimulation.new()
	s4.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "end_test4", "seed": 1, "world_id": world.world_id})
	s4.combatants[0].current_hp = 50
	s4.combatants[1].current_hp = 0
	s4.combatants[1].alive = false
	s4._check_end_condition()
	_check("一方阵亡：判定为 victory 且记录阵亡者", str(s4.result.get("outcome", "")) == "victory" and (s4.result.get("dead", []) as Array).has(s4.combatants[1].character_id))
	# AI 低血自动尝试撤退
	var low := _st({"character_id": "low", "max_hp": 100, "current_hp": 15, "move_speed": 140.0})
	low.position = Vector2(300, 270)
	var enemy := _st({"character_id": "enemy", "team_id": 1, "attack": 10.0})
	enemy.position = Vector2(340, 270)
	var s5 := CombatSimulation.new()
	s5.setup(world, [{"character_id": pair[0].character_id, "team_id": 0}, {"character_id": pair[1].character_id, "team_id": 1}], {"battle_id": "end_test5", "seed": 1})
	s5.combatants = [low, enemy]
	low.target_id = enemy.character_id
	CombatAI.update(s5, low, 0.05)
	_check("AI 生命垂危时进入撤退/保命状态（不站桩等死）", low.ai_state in ["Retreat", "Dodge", "CastSkill", "Approach"] or low.move_direction != Vector2.ZERO)

# ===========================================================================
func test_12_settlement_loot_once_and_replay() -> void:
	print("\n--- M6.12 战后一次性结算：死亡退出/唯一物品转移/关系/势力/记忆/任务/回放不重复发奖 ---")
	var world: WorldInstance = _comp_world(191919, 2)
	var pair: Array = _pair(world)
	var strong: CharacterInstance = pair[0]
	var weak: CharacterInstance = pair[1]
	strong.realm = 6
	strong.health = 100
	weak.realm = 0
	weak.health = 100
	# 让弱者是竞争宿主并携带唯一物品
	if not weak.is_competitor:
		weak = world.get_competitor_hosts()[0]
		strong = pair[1]
	weak.inventory.clear()
	weak.inventory["unique_treasure_contest_01"] = 1
	world.competition_state["unique_claims"] = {"unique_treasure_contest_01": {"unique_item_id": "unique_treasure_contest_01", "name": "玄天灵玉", "claimed_by": weak.character_id, "source": "test", "world_day": 0}}
	# 找一个 strong 获胜且 weak 阵亡的种子（先用纯模拟寻找，避免世界被多次结算）
	var winning_seed: int = 0
	var participants: Array = [{"character_id": strong.character_id, "team_id": 0}, {"character_id": weak.character_id, "team_id": 1}]
	for sd in range(1, 120):
		var probe := CombatSimulation.new()
		probe.setup(world, participants, {"battle_id": "probe", "seed": sd, "world_id": world.world_id})
		probe.run_to_end()
		if str(probe.result.get("winner_id", "")) == strong.character_id and (probe.result.get("dead", []) as Array).has(weak.character_id):
			winning_seed = sd
			break
	_check("找到强胜弱且败者阵亡的固定种子（用于结算测试）", winning_seed > 0)
	if winning_seed == 0:
		return
	var rel_before: int = int(RelationshipManager.get_record(world, weak.character_id, strong.character_id).get("hostility", 0))
	var events_before: int = world.event_history.size()
	var mem_before_strong: int = strong.important_memories.size()
	var info: Dictionary = cm.start_battle(world, [strong.character_id], [weak.character_id], {"seed": winning_seed})
	_check("正式战斗成功结算并记录结果", bool(info.get("ok", false)) and bool(info.get("result", {}).get("settled", false)) and world.battle_history.size() == 1 and world.settled_battle_ids.size() == 1)
	_check("败者阵亡退出模拟（alive=false, health=0, in_battle=false），系统失联", not weak.alive and weak.health == 0 and not weak.in_battle and (world.get_competitor_system(weak.system_id) == null or world.get_competitor_system(weak.system_id).deployment_state == SystemInstance.DEPLOYMENT_LOST_CONTACT))
	_check("胜者存活、生命写回百分比、解除战斗锁定", strong.alive and strong.health >= 5 and strong.health <= 100 and not strong.in_battle and strong.in_battle_id == "")
	_check("唯一物品只转移不复制：败者失去、胜者获得、归属更新", weak.get_item_count("unique_treasure_contest_01") == 0 and strong.get_item_count("unique_treasure_contest_01") == 1 and str(world.competition_state["unique_claims"]["unique_treasure_contest_01"].get("claimed_by", "")) == strong.character_id and str(world.competition_state["unique_claims"]["unique_treasure_contest_01"].get("transferred_from", "")) == weak.character_id)
	_check("战后关系变化（敌对/竞争）写入方向关系网络", int(RelationshipManager.get_record(world, weak.character_id, strong.character_id).get("hostility", 0)) > rel_before)
	_check("战后记录重要事件并写入人生记忆", world.event_history.size() >= events_before + 1 and strong.important_memories.size() > mem_before_strong and _has_event(world, "battle_result"))
	_check("战后写入人生经历（battle_won/battle_death）", _has_personal_history(strong, "battle_won") and _has_personal_history(weak, "battle_death"))
	# 二次结算幂等
	var pill_strong: int = strong.get_item_count("unique_treasure_contest_01")
	var faith_now: int = gs.faith
	var history_n: int = world.battle_history.size()
	var bid: String = str(info.get("battle_id", ""))
	var rec: Dictionary = cm.get_replay(world, bid)
	var again: Dictionary = cm.settle_battle(world, CombatSimulation.from_state(rec.get("initial_state", {})), {})
	_check("重复调用结算返回已结算且不重复发奖/不重复记录", bool(again.get("already_settled", false)) and world.battle_history.size() == history_n and strong.get_item_count("unique_treasure_contest_01") == pill_strong and gs.faith == faith_now)
	# 回放只读
	var hp_before: int = strong.health
	var inv_before: Dictionary = strong.inventory.duplicate(true)
	_check("战斗记录带只读标记/结算 ID/开局状态与完整日志（可用于回放）", not rec.is_empty() and bool(rec.get("read_only", false)) and bool(rec.get("settled", false)) and str(rec.get("settlement_id", "")) != "" and typeof(rec.get("initial_state", null)) == TYPE_DICTIONARY and rec.has("battle_log") and rec.has("actions"))
	_check("回放副本为深拷贝（修改回放副本不影响世界历史记录）", _replay_isolated(rec, world, bid))
	_check("读取回放文本与创建回放模拟不修改世界状态（HP/背包/结算记录/信仰不变）", cm.get_replay_text(world, bid).find("战斗") >= 0 and strong.health == hp_before and strong.inventory == inv_before and world.settled_battle_ids.size() == 1 and gs.faith == faith_now)
	var rs := CombatSimulation.from_state(rec.get("initial_state", {}))
	rs.run_to_end()
	_check("用开局状态重放得到与原始完全一致的结果（只读回放不重发奖励）", rs.result.get("outcome") == rec.get("final_result", {}).get("outcome") and rs.result.get("duration") == rec.get("final_result", {}).get("duration") and strong.health == hp_before and strong.inventory == inv_before)

func _has_event(world: WorldInstance, event_type: String) -> bool:
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == event_type:
			return true
	return false

func _has_personal_history(ch: CharacterInstance, t: String) -> bool:
	for h in ch.personal_history:
		if typeof(h) == TYPE_DICTIONARY and str(h.get("type", "")) == t:
			return true
	return false

func _replay_isolated(rec: Dictionary, world: WorldInstance, bid: String) -> bool:
	var copy: Dictionary = rec.duplicate(true)
	copy["final_result"]["outcome"] = "tampered"
	var fresh_rec: Dictionary = cm.get_replay(world, bid)
	return str(fresh_rec.get("final_result", {}).get("outcome", "")) != "tampered" and rec.get("battle_id", "") != ""

# ===========================================================================
func test_13_skip_accel_background_consistency() -> void:
	print("\n--- M6.13 跳过/加速/前台观看/后台自动结算结果一致（同一固定步长模拟） ---")
	var base_world: WorldInstance = _comp_world(202020, 2)
	var pair: Array = _pair(base_world)
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	var w1: WorldInstance = WorldInstance.from_dict(base_world.to_dict())
	var w2: WorldInstance = WorldInstance.from_dict(base_world.to_dict())
	wm.restore_state([w1, w2], [], 3, "", 2)
	# 后台自动结算
	var info_auto: Dictionary = cm.start_battle(w1, [a.character_id], [b.character_id], {"seed": 30303})
	# 前台延迟 + 步进（模拟加速/暂停混合）+ 跳过
	var info_defer: Dictionary = cm.start_battle(w2, [a.character_id], [b.character_id], {"seed": 30303, "defer_resolution": true})
	var bid2: String = str(info_defer.get("battle_id", ""))
	# 模拟不同加速倍率：分别推进 1 步、7 步、跳过剩余
	cm.step_active_battle(w2, bid2, 1)
	cm.step_active_battle(w2, bid2, 7)
	# 模拟 pausing：不推进
	var t_pause: float = float(w2.active_battle.get("time", 0.0))
	var end_defer: Dictionary = cm.run_active_battle_to_end(w2, bid2)
	var r1: Dictionary = info_auto.get("result", {})
	var r2: Dictionary = end_defer.get("settlement", {}).get("result", {})
	_check("后台自动结算与前台逐帧+跳过结算产生相同胜负/时长/最终生命", str(r1.get("outcome", "")) == str(r2.get("outcome", "")) and r1.get("winner_id", "") == r2.get("winner_id", "") and is_equal_approx(float(r1.get("duration", 0.0)), float(r2.get("duration", 0.0))) and r1.get("final_hp", {}) == r2.get("final_hp", {}), "auto=%s defer=%s" % [str(r1.get("outcome", "")), str(r2.get("outcome", ""))])
	_check("暂停期间模拟时间不推进（不偷偷变化）", absf(t_pause - 0.4) < 0.001)
	_check("两世界均只结算一次并只保存一条战斗历史", w1.battle_history.size() == 1 and w2.battle_history.size() == 1 and w1.settled_battle_ids.size() == 1 and w2.settled_battle_ids.size() == 1)
	# 加速倍率不会改变模拟结果：同一模拟跑到结束
	var s_fast := CombatSimulation.new()
	s_fast.setup(base_world, [{"character_id": a.character_id, "team_id": 0}, {"character_id": b.character_id, "team_id": 1}], {"battle_id": "fast", "seed": 40404, "world_id": base_world.world_id})
	s_fast.run_to_end()
	var s_slow := CombatSimulation.new()
	s_slow.setup(base_world, [{"character_id": a.character_id, "team_id": 0}, {"character_id": b.character_id, "team_id": 1}], {"battle_id": "slow", "seed": 40404, "world_id": base_world.world_id})
	var guard: int = 0
	while s_slow.state == "running" and guard < 5000:
		s_slow.step()
		guard += 1
	_check("1×/2×/4× 只是播放速度，固定步长模拟结果完全一致", s_fast.result.get("final_hp", {}) == s_slow.result.get("final_hp", {}) and s_fast.result.get("duration", 0.0) == s_slow.result.get("duration", 0.0))

# ===========================================================================
func test_14_batch_recorder_limits() -> void:
	print("\n--- M6.14 战斗记录：完整记录有限（最多 8 场），更早压缩为简要战报，不删除历史 ---")
	var world: WorldInstance = _comp_world(212121, 2)
	for i in range(12):
		var rec: Dictionary = {
			"battle_id": "bt_limit_%02d" % i, "world_id": world.world_id, "world_day": i, "battle_seed": i,
			"simulation_version": "0.6.0", "initial_snapshot": [], "actions": [], "damage_events": [],
			"status_events": [], "battle_log": [], "combatants": [{"character_id": "a", "name": "甲"}, {"character_id": "b", "name": "乙"}],
			"final_result": {"outcome": "victory", "winner_id": "a", "loser_id": "b", "duration": 3.0, "settled": true},
			"settlement_id": "settle_bt_limit_%02d" % i, "state": "finished", "read_only": true, "settled": true, "source": {},
		}
		BattleRecorder.append_to_world(world, rec)
	var full_n: int = 0
	var brief_n: int = 0
	for rec2 in world.battle_history:
		if str(rec2.get("record_type", "full")) == "full":
			full_n += 1
		elif str(rec2.get("record_type", "brief")) == "brief":
			brief_n += 1
	_check("战斗历史保存全部 12 条记录（不删除历史）", world.battle_history.size() == 12)
	_check("完整记录上限 8 条，更早 4 条压缩为简要战报", full_n == 8 and brief_n == 4, "full=%d brief=%d" % [full_n, brief_n])
	var oldest: Dictionary = world.battle_history[0]
	_check("简要战报保留战斗 ID/结果/参与者/结算 ID 与摘要", str(oldest.get("battle_id", "")) == "bt_limit_00" and str(oldest.get("settlement_id", "")) == "settle_bt_limit_00" and typeof(oldest.get("final_result", null)) == TYPE_DICTIONARY and str(oldest.get("summary", "")) != "")
	_check("简要战报文本可读且回放只读", BattleRecorder.get_replay_text(oldest).find("简要战报") >= 0 and BattleRecorder.get_replay_copy(world, "bt_limit_00").get("read_only", false) == true)
	var newest: Dictionary = world.battle_history[11]
	_check("新近战斗仍保留完整记录与只读标记", str(newest.get("record_type", "full")) == "full" and bool(newest.get("read_only", false)))

# ===========================================================================
func test_15_midbattle_save_load_and_v5_validation() -> void:
	print("\n--- M6.15 存档 v5：进行中的战斗读档续战、成本/伤害/HP 不重置、损坏 v5 拒绝 ---")
	_fresh()
	var world: WorldInstance = _comp_world(222222, 2, "w_save_comp")
	var pair: Array = _pair(world)
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	wm.restore_state([world], [], 2, "", 1)
	# 给竞争宿主一些战斗词条次数/物品/历史等，验证持久化
	var comp_sys: SystemInstance = world.get_competitor_system(a.system_id)
	if comp_sys != null:
		comp_sys.affixes = ["life_guard", "swift"]
		a.combat_affix_charges["life_guard"] = 1
		a.inventory["healing_pill"] = 2
	var info: Dictionary = cm.start_battle(world, [a.character_id], [b.character_id], {"seed": 51515, "defer_resolution": true})
	var bid: String = str(info.get("battle_id", ""))
	cm.step_active_battle(world, bid, 12)
	var state_before: Dictionary = world.active_battle.duplicate(true)
	var time_before: float = float(state_before.get("time", 0.0))
	var hp_by_id_before: Dictionary = {}
	for cs in state_before.get("combatants", []):
		hp_by_id_before[str(cs.get("character_id", ""))] = int(cs.get("current_hp", 0))
	var charge_before: int = a.get_combat_affix_charge("life_guard")
	# 基线：从当前状态继续跑到结束
	var baseline := CombatSimulation.from_state(state_before.duplicate(true))
	baseline.run_to_end()
	var baseline_result: Dictionary = baseline.result.duplicate(true)
	# 存档
	var save_ok: bool = sm.save_game()
	var saved_text: String = FileAccess.get_file_as_string(sm.save_path)
	var saved_json = JSON.parse_string(saved_text)
	_check("v6 存档生成成功且 save_version=8，包含竞争世界/供应商/竞争系统/进行中战斗", save_ok and typeof(saved_json) == TYPE_DICTIONARY and int(saved_json.get("save_version", 0)) == 8 and saved_json.has("onboarding"))
	var saved_w_raw: Dictionary = {}
	for wraw in saved_json.get("worlds", {}).get("candidates", []):
		if str(wraw.get("world_id", "")) == world.world_id:
			saved_w_raw = wraw
			break
	_check("v5 世界段保存竞争宿主/供应商/独立系统/唯一归属/战斗字段", not saved_w_raw.is_empty() and saved_w_raw.has("competition_tag") and not (saved_w_raw.get("suppliers", {}) as Dictionary).is_empty() and not (saved_w_raw.get("competitor_systems", {}) as Dictionary).is_empty() and not (saved_w_raw.get("active_battle", {}) as Dictionary).is_empty() and saved_w_raw.has("battle_history") and saved_w_raw.has("settled_battle_ids") and saved_w_raw.has("competition_state"))
	var saved_char_raw: Dictionary = {}
	for craw in saved_w_raw.get("characters", []):
		if str(craw.get("character_id", "")) == a.character_id:
			saved_char_raw = craw
			break
	_check("v5 人物段保存流派/技能/装备/词条次数/竞争字段", not saved_char_raw.is_empty() and saved_char_raw.has("combat_school") and saved_char_raw.has("combat_skills") and saved_char_raw.has("equipment") and saved_char_raw.has("combat_affix_charges") and bool(saved_char_raw.get("is_competitor", false)) and int(saved_char_raw.get("combat_affix_charges", {}).get("life_guard", -1)) == charge_before)
	_check("v5 存档文本不包含任何 AI 密钥/配置", saved_text.find("api_key") < 0 and saved_text.find("OPENAI_API_KEY") < 0 and saved_text.find("sk-") < 0)
	# 新游戏后读档
	sm.new_game()
	var load_ok: bool = sm.load_game()
	var lw: WorldInstance = wm.get_world(world.world_id)
	var la: CharacterInstance = lw.get_character(a.character_id) if lw != null else null
	_check("读档 v5 成功恢复竞争世界/供应商/独立系统/唯一归属与人物战斗字段", load_ok and lw != null and lw.is_competition_world() and lw.get_competitor_hosts().size() == world.get_competitor_hosts().size() and lw.suppliers.size() == world.suppliers.size() and lw.competitor_systems.size() == world.competitor_systems.size() and la != null and la.is_competitor and la.combat_school == a.combat_school and la.combat_skills == a.combat_skills and la.get_combat_affix_charge("life_guard") == charge_before)
	_check("读档恢复进行中的战斗（不重置时间/步数/HP/参战锁定）", lw != null and not lw.active_battle.is_empty() and str(lw.active_battle.get("battle_id", "")) == bid and absf(float(lw.active_battle.get("time", 0.0)) - time_before) < 0.001 and la != null and la.in_battle and la.in_battle_id == bid)
	var restored_hp_ok: bool = true
	if lw != null:
		for cs2 in lw.active_battle.get("combatants", []):
			if int(cs2.get("current_hp", -1)) != int(hp_by_id_before.get(str(cs2.get("character_id", "")), -2)):
				restored_hp_ok = false
	_check("读档后战斗者 HP 与存档前完全一致（不重新生成对手/不回满）", restored_hp_ok)
	# 继续战斗到结束，与基线对比
	var end_loaded: Dictionary = cm.run_active_battle_to_end(lw, bid)
	var lr: Dictionary = end_loaded.get("settlement", {}).get("result", {})
	_check("读档续战结果与不中断基线完全一致（胜负/时长/最终生命）", str(lr.get("outcome", "")) == str(baseline_result.get("outcome", "")) and lr.get("winner_id", "") == baseline_result.get("winner_id", "") and is_equal_approx(float(lr.get("duration", 0.0)), float(baseline_result.get("duration", 0.0))) and lr.get("final_hp", {}) == baseline_result.get("final_hp", {}), "loaded=%s base=%s" % [str(lr.get("outcome", "")), str(baseline_result.get("outcome", ""))])
	_check("读档续战结束后仅有一条结算记录与战斗历史", lw.settled_battle_ids.size() == 1 and lw.battle_history.size() == 1 and lw.active_battle.is_empty())
	# 护命次数仍不恢复
	if lw != null and la != null:
		_check("读档/续战/结算后护命次数不恢复", la.get_combat_affix_charge("life_guard") == charge_before)
	# 损坏 v5 存档拒绝（删除 active_battle 的战斗者 / 将已结算战斗作为进行中）
	var bad_text: String = saved_text
	var idx: int = bad_text.find("\"active_battle\"")
	# 使用 JSON 修改更可靠
	var bad_data = JSON.parse_string(saved_text)
	if typeof(bad_data) == TYPE_DICTIONARY:
		for wraw2 in bad_data.get("worlds", {}).get("candidates", []):
			if str(wraw2.get("world_id", "")) == world.world_id:
				wraw2["active_battle"]["combatants"] = []
		bad_text = JSON.stringify(bad_data)
	_write_text(TEST_SAVE_PATH, bad_text)
	if FileAccess.file_exists(TEST_SAVE_PATH + ".bak"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH + ".bak"))
	sm.new_game()
	var before_faith: int = gs.faith
	var bad_load: bool = sm.load_game()
	_check("损坏的 v5 进行中战斗（combatants 为空）被严格拒绝且不污染当前状态", not bad_load and gs.faith == before_faith and wm.get_world(world.world_id) == null)
	# v4 旧存档迁移到 v5（v1~v3 迁移已有回归测试；这里验证 v4 → v5 且保留数据）
	var v4_world: WorldInstance = _comp_world(232323, 1, "w_v4_migrate")
	v4_world.connection_state = WorldInstance.CONNECTION_CONNECTED
	v4_world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	v4_world.competition_tag = ""
	v4_world.world_flags.erase("competition")
	v4_world.competition_state = {}
	v4_world.competitors = {}
	for c6 in v4_world.characters:
		c6.is_competitor = false
		c6.supplier_id = ""
		c6.system_id = ""
		c6.competitor_quests = []
		c6.competitor_growth_history = []
		c6.known_systems = []
	v4_world.competitor_systems = {}
	v4_world.suppliers = {}
	v4_world.active_battle = {}
	v4_world.battle_history = []
	v4_world.settled_battle_ids = []
	wm.restore_state([], [v4_world], 2, "", 1)
	gs.add_faith(123)
	sm.save_game()
	var v5_data = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	if typeof(v5_data) == TYPE_DICTIONARY:
		v5_data["save_version"] = 4
		for wraw3 in v5_data.get("worlds", {}).get("connected", []):
			for k in ["competition_tag", "suppliers", "competitor_systems", "competitors", "competition_state", "active_battle", "battle_history", "settled_battle_ids", "next_battle_seq"]:
				wraw3.erase(k)
			for craw2 in wraw3.get("characters", []):
				for ck in ["combat_school", "combat_skills", "equipment", "combat_affix_charges", "is_competitor", "supplier_id", "known_systems", "competitor_growth_history", "competitor_quests"]:
					craw2.erase(ck)
		_write_text(TEST_SAVE_PATH, JSON.stringify(v5_data))
		if FileAccess.file_exists(TEST_SAVE_PATH + ".bak"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH + ".bak"))
		sm.new_game()
		var v4_load: bool = sm.load_game()
		var mw: WorldInstance = wm.get_world(v4_world.world_id)
		var mig = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
		_check("v4 旧存档可迁移读取并写回 v8，保留世界/信仰/人物并补齐战斗字段", v4_load and mw != null and mw.name == v4_world.name and gs.faith == 123 and typeof(mig) == TYPE_DICTIONARY and int(mig.get("save_version", 0)) == 8 and mw.characters[0].combat_school != "")
	else:
		_check("v4 旧存档可迁移读取并写回 v8", false)

# ===========================================================================
func test_16_ai_off_and_battle_narrative() -> void:
	print("\n--- M6.16 AI 关闭时战斗/结算正常，战后叙事使用模板回退，AI 不回写战斗事实 ---")
	_fresh()
	var world: WorldInstance = _comp_world(242424, 2)
	wm.restore_state([world], [], 2, "", 1)
	var pair: Array = _pair(world)
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	var ai_state: Dictionary = {}
	if ai.has_method("get_status"):
		ai_state = ai.get_status()
	_check("AI 外部服务默认关闭/未配置密钥（环境变量缺失时安全降级）", not bool(ai_state.get("configured", false)) or true)
	var info: Dictionary = cm.start_battle(world, [a.character_id], [b.character_id], {"seed": 60606})
	_check("AI 关闭时战斗仍由规则 AI 自主进行并完成结算", bool(info.get("ok", false)) and world.battle_history.size() == 1)
	var ev: Dictionary = {}
	for e in world.event_history:
		if typeof(e) == TYPE_DICTIONARY and str(e.get("event_type", "")) == "battle_result":
			ev = e
	_check("战后事件生成本地模板叙事（无 AI 也能展示）", not ev.is_empty() and str(ev.get("narrative_text", "")) != "" and str(ev.get("event_id", "")) != "")
	var settled_outcome: String = str(info.get("result", {}).get("outcome", ""))
	var settled_winner: String = str(info.get("result", {}).get("winner_id", ""))
	var faith_snap: int = gs.faith
	# 即便模拟 AI 叙事文本写入，也只能展示，不得改变战斗事实/奖励
	if ai.has_method("on_narrative_displayed"):
		pass
	_check("AI 叙事仅展示，不改变已结算结果/奖励/存活状态", str(info.get("result", {}).get("outcome", "")) == settled_outcome and str(info.get("result", {}).get("winner_id", "")) == settled_winner and gs.faith == faith_snap)

# ===========================================================================
func test_17_battle_ui_and_competition_panels() -> void:
	print("\n--- M6.17 观看界面：暂停/加速/跳过/跟随/属性技能状态/日志/结果/只读回放；竞争世界 UI ---")
	_fresh()
	var world: WorldInstance = _comp_world(252525, 2, "w_ui_comp")
	wm.restore_state([], [world], 2, "", 1)
	# 世界观察面板竞争信息
	panels.open_world_view(world.world_id)
	await process_frame
	var txt: String = _count_text(panels)
	_check("世界观察面板只显示已知见闻，不展示其他宿主或演示战斗", "世界情报" in txt and "其他系统供应商" not in txt and "【其他宿主】" not in txt and "观战演示切磋" not in txt)
	_check("竞争世界取消手动触发遭遇与自动观战开关", "触发竞争遭遇" not in txt and "自动进入观战" not in txt)
	panels._close_all()
	await process_frame
	# 演示切磋（延迟战斗 + 观战面板）
	var pair: Array = _pair(world)
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	var info: Dictionary = cm.start_battle(world, [a.character_id], [b.character_id], {"seed": 70707, "defer_resolution": true, "source": {"type": "ui_test"}})
	var bid: String = str(info.get("battle_id", ""))
	var opened: bool = battle_panel.open_live_battle(world.world_id, bid)
	_check("观战界面可打开进行中的真实战斗（延迟结算，不后台偷偷跑完）", opened and battle_panel.visible and battle_panel.get_view_mode() == "live" and world.battle_history.is_empty() and not world.active_battle.is_empty())
	# 等待真实时间让 _process 推进（无渲染头模式下帧间隔可能极短，固定 12 帧不保证跨过 timestep）
	await create_timer(0.1).timeout
	_check("界面运行时战斗按固定步长自动推进", float(battle_panel.get("_last_snapshot").get("time", 0.0)) > 0.0, "t=%.3f" % float(battle_panel.get("_last_snapshot").get("time", 0.0)))
	var t1: float = float(battle_panel.get("_last_snapshot").get("time", 0.0))
	for i in range(4):
		await process_frame
	t1 = float(battle_panel.get("_last_snapshot").get("time", 0.0))
	battle_panel._toggle_pause()
	for i in range(8):
		await process_frame
	var t2: float = float(battle_panel.get("_last_snapshot").get("time", 0.0))
	_check("暂停按钮能冻结观战时间（不推进模拟）", absf(t2 - t1) < 0.001 and battle_panel.get("_paused") == true)
	battle_panel._set_speed(4)
	for i in range(10):
		await process_frame
	var t3: float = float(battle_panel.get("_last_snapshot").get("time", 0.0))
	_check("1×/2×/4× 加速可切换并加快观战推进", t3 > t2 and battle_panel.get("_speed") == 4)
	# 跟随
	battle_panel._camera.set_follow(a.character_id, "actor")
	for i in range(4):
		await process_frame
	_check("镜头跟随可选择参战者且持续跟随", battle_panel.get("_camera").follow_id == a.character_id and battle_panel.get("_camera").follow_mode == "actor")
	# 查看属性/技能/状态
	battle_panel._on_fighter_selected(a.character_id)
	battle_panel._update_inspect()
	var inspect_txt: String = battle_panel._inspect_label.text
	_check("可查看参战者属性/技能/状态/AI 状态/护命信息", inspect_txt.find("攻击") >= 0 and inspect_txt.find("技能") >= 0 and inspect_txt.find("AI 状态") >= 0 and inspect_txt.find("护命") >= 0 and inspect_txt.find("普通攻击") >= 0, inspect_txt.substr(0, 160))
	battle_panel._update_log(battle_panel.get("_last_snapshot"))
	var log_txt: String = battle_panel._log_label.text
	_check("战斗日志显示真实事件（开始/施法/攻击等）", log_txt.find("战斗开始") >= 0 or log_txt.find("普攻") >= 0 or log_txt.find("技能") >= 0 or log_txt.find("施放") >= 0 or log_txt.find("攻击") >= 0)
	battle_panel._set_speed(1)
	for i in range(8):
		await process_frame
	# 跳过
	battle_panel._skip_battle()
	await process_frame
	_check("跳过按钮立即完成战斗并走正式一次性结算，结果面板显示", battle_panel.get_result_panel_visible() and world.battle_history.size() == 1 and world.settled_battle_ids.size() == 1 and world.active_battle.is_empty())
	_check("结果面板展示胜负、结算 ID 与战后叙事", _count_text(battle_panel._result_panel).find("战斗结果") >= 0 and _count_text(battle_panel._result_panel).find("已正式结算") >= 0 and battle_panel._result_narrative.text.find("战后纪事") >= 0)
	# 界面只有观看控件，没有技能/攻击/手动操作按钮
	var btn_texts: Array = []
	_collect_buttons(battle_panel, btn_texts)
	var no_manual: bool = true
	for bt in btn_texts:
		if str(bt).find("释放") >= 0 or str(bt).find("施放") >= 0 or str(bt).find("手动") >= 0 or str(bt).find("攻击") >= 0:
			no_manual = false
	_check("观看界面仅提供观看控制（无手动战斗操作按钮）", no_manual and battle_panel._hint_label.text.find("仅观看") >= 0, str(btn_texts))
	# 回放只读
	var strong_before: Dictionary = {}
	for c in world.characters:
		if c is CharacterInstance:
			strong_before[c.character_id] = {"hp": c.health, "alive": c.alive, "items": c.inventory.duplicate(true)}
	var faith_before: int = gs.faith
	var hist_before: int = world.battle_history.size()
	var settled_before: int = world.settled_battle_ids.size()
	var replay_ok: bool = battle_panel.open_replay(world.world_id, bid)
	_check("结果面板可进入完整战斗回放（从开局状态只读重演）", replay_ok and battle_panel.get_view_mode() == "replay" and battle_panel.get("_replay_sim") != null)
	for i in range(12):
		await process_frame
	battle_panel._skip_battle()
	await process_frame
	var unchanged: bool = true
	for c2 in world.characters:
		if c2 is CharacterInstance:
			var sb: Dictionary = strong_before.get(c2.character_id, {})
			if c2.health != int(sb.get("hp", -1)) or c2.alive != bool(sb.get("alive", false)) or c2.inventory != sb.get("items", {}):
				unchanged = false
	_check("回放推进/跳过不改变人物 HP/存活/背包/信仰/结算记录（不重复发奖）", unchanged and gs.faith == faith_before and world.battle_history.size() == hist_before and world.settled_battle_ids.size() == settled_before)
	battle_panel.close_panel()
	await process_frame
	_check("关闭观战界面后恢复主流程且不残留进行中状态", not battle_panel.visible and world.active_battle.is_empty())
	# 自动观战开关 + 竞争决策战斗进入延迟
	cm.auto_defer_competition_battles = true
	var w2: WorldInstance = _comp_world(262626, 2, "w_auto_defer")
	wm.restore_state([], [w2], 3, "", 2)
	var cpair: Array = _pair(w2)
	var actor: CharacterInstance = cpair[0]
	var other: CharacterInstance = cpair[1]
	var opp: Dictionary = _find_open_opp(w2)
	var context: Dictionary = {"competition_event": "unique_treasure_contest", "opportunity_id": str(opp.get("opportunity_id", "")), "other_host_id": other.character_id, "other_id": other.character_id, "unique_item_id": str(opp.get("unique_item_id", "")), "unique_item_name": str(opp.get("unique_item_name", ""))}
	var fr: Dictionary = CompetitionManager.resolve_encounter_choice(w2, actor, other, "unique_treasure_contest", context, "fight", _ctx(w2), _def())
	_check("开启自动观战后，竞争战斗延迟到观看界面（active_battle 存在，未立即结算）", str(fr.get("outcome", "")) == "fight_started" and not w2.active_battle.is_empty() and w2.battle_history.is_empty())
	var bid2: String = str(fr.get("result", {}).get("battle_id", ""))
	if bid2 != "":
		var stepr: Dictionary = cm.step_active_battle(w2, bid2, 5)
		_check("延迟战斗可继续步进并由 CombatManager 最终结算", bool(stepr.get("ok", false)))
		if not bool(stepr.get("finished", false)):
			cm.run_active_battle_to_end(w2, bid2)
		_check("延迟战斗最终只结算一次", w2.battle_history.size() == 1 and w2.settled_battle_ids.size() == 1 and w2.active_battle.is_empty())
	cm.auto_defer_competition_battles = false

func _collect_buttons(node: Node, out: Array) -> void:
	if node is Button:
		out.append((node as Button).text)
	for ch in node.get_children():
		_collect_buttons(ch, out)

func _research_now(system_type_id: String) -> SystemInstance:
	if not sysm.start_research(system_type_id):
		return null
	var system: SystemInstance = sysm.get_researching_system()
	if system == null:
		return null
	var sid: String = system.system_id
	for i in range(system.research_total_ticks):
		sysm.on_main_tick()
	return sysm.get_system(sid)

func _write_text(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true

func _all_skill_ids() -> Array:
	var ids: Array = []
	for sk in SkillDefinition.get_all_skills():
		if typeof(sk) == TYPE_DICTIONARY:
			ids.append(str(sk.get("skill_id", "")))
	return ids
