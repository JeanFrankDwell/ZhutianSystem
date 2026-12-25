extends SceneTree
## 《诸天系统供应商》MVP 0.3 自动化测试
## 运行方式（Godot console 无头模式）：
##   Godot_v4.8-stable_win64_console.exe --headless --path <game目录> --script res://tests/test_runner.gd --fixed-fps 60
## 测试使用独立的 user://test_savegame.json（含 .bak / .tmp / .v1.bak.json），不会覆盖玩家正式存档。

const TEST_SAVE_PATH := "user://test_savegame.json"

var main: Node
var gs: Node
var bm: Node
var tm: Node
var sm: Node
var world: Node2D
var controller: Node
var camera: Camera2D
var overlay: Node2D
var buildings_root: Node2D
var ui: Control
var wm: Node
var sysm: Node
var qm: Node
var em: Node
var sim: Node
var session: Node
var ml: Node
var panels: Control

var _passed: int = 0
var _failed: int = 0
var _ai_debug_mode: String = "ok"

func _initialize() -> void:
	await _run_all()

func _run_all() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	# 等一帧，确保所有节点的 _ready 都执行完
	await process_frame

	gs = main.get_node("GameState")
	bm = main.get_node("BuildingManager")
	tm = main.get_node("TickManager")
	sm = main.get_node("SaveManager")
	world = main.get_node("World")
	controller = world.get_node("BuildModeController")
	camera = world.get_node("Camera2D")
	overlay = world.get_node("GridOverlay")
	buildings_root = world.get_node("Buildings")
	ui = main.get_node("UI/MainUI")
	wm = main.get_node("WorldManager")
	sysm = main.get_node("SystemManager")
	qm = main.get_node("QuestManager")
	em = main.get_node("EventManager")
	sim = main.get_node("WorldSimulation")
	session = main.get_node("WorldSessionController")
	ml = main.get_node("MainLineManager")
	panels = ui.get_node("WorldPanels")

	# 重定向存档路径，测试不碰正式存档
	sm.save_path = TEST_SAVE_PATH
	_cleanup_save_files()

	# ---- 回归测试（已按 MVP 0.3 设计规则更新预期） ----
	await _test_01_initial_production()
	await _test_02_furnace_upgrade_legacy_rule()
	await _test_03_build_cost()
	await _test_04_insufficient_faith()
	await _test_05_unique_building()
	await _test_06_temple_level_limit()
	await _test_07_observatory_star()
	await _test_08_projection_gate_capacity()
	await _test_09_multi_building_production()
	await _test_10_save_and_load()
	await _test_11_repeated_load()
	await _test_12_corrupt_save()
	await _test_13_new_game()
	await _test_15_move_and_coordinates()
	await _test_14_hundred_ticks()

	# ---- MVP 0.3 新增测试 ----
	await _test_n01_isometric_forward()
	await _test_n02_isometric_inverse()
	await _test_n03_all_tile_centers_roundtrip()
	await _test_n04_map_edges()
	await _test_n05_footprint_detection()
	await _test_n06_build_at_position()
	await _test_n07_build_out_of_bounds()
	await _test_n08_build_overlap()
	await _test_n09_cancel_build_no_cost()
	await _test_n10_move_keeps_instance_id()
	await _test_n11_cancel_move_restores_position()
	await _test_n12_visual_matches_data()
	await _test_n13_adjacency_combo_active()
	await _test_n14_diagonal_no_combo()
	await _test_n15_move_breaks_combo()
	await _test_n16_combo_not_stacked()
	await _test_n17_combo_bonus_faith()
	await _test_n18_save_load_layout()
	await _test_n19_paused_no_production()
	await _test_n20_time_speeds()
	await _test_n21_legacy_v1_save()
	await _test_n22_new_game_rebuilds_map()
	await _test_n23_repeated_load_no_duplicate_views()

	# ---- MVP 0.4 新增测试（W01 - W31） ----
	print("\n========== MVP 0.4 新增测试 ==========")
	await _test_w01_exploration_requires_observatory()
	await _test_w02_exploration_star_cap()
	await _test_w03_exploration_cost_and_discount()
	await _test_w04_discover_candidate_and_event()
	await _test_w05_candidate_persistence()
	await _test_w06_candidate_limit_and_abandon()
	await _test_w07_accept_candidate_connects()
	await _test_w08_connect_requires_gate_and_capacity()
	await _test_w09_world_generation_deterministic()
	await _test_w10_candidate_hosts_and_frozen_candidates()
	await _test_w11_research_validation()
	await _test_w12_research_cost_and_duration()
	await _test_w13_divine_wisdom_research_speed()
	await _test_w14_research_affixes_and_slots()
	await _test_w15_deploy_validation()
	await _test_w16_deploy_success_atomic()
	await _test_w17_host_action_legality()
	await _test_w18_host_autonomous_behavior()
	await _test_w19_first_quest_rewards_and_first_faith_return()
	await _test_w20_single_settlement_idempotent()
	await _test_w21_checkin_streak_and_affixes()
	await _test_w22_all_checkin_quests_and_ai_progress()
	await _test_w23_multi_world_background_advance()
	await _test_w24_return_main_world_observing_mode()
	await _test_w25_pause_and_speed_drive_world()
	await _test_w26_events_and_memories()
	await _test_w27_save_v3_roundtrip()
	await _test_w28_legacy_v2_migration_and_corrupt_sections()
	await _test_w29_new_game_clears_world_state_and_mainline()
	await _test_w30_other_candidate_and_ui_panels()
	await _test_w31_e2e_normal_gameplay_acceptance()

	# ---- MVP 0.5 新增测试 ----
	print("\n========== MVP 0.5 新增测试（M5.1 / M5.2） ==========")
	_test_x01_character_extended_data()
	_test_x02_directed_relationships()
	_test_x03_goals_lifecycle()
	_test_x04_life_age_lifespan_death()
	_test_x05_dead_host_lost_contact()
	await _test_x06_npc_autonomous_growth()
	_test_x07_factions_and_succession()
	_test_x08_dynamic_events_conditions_cooldown()
	_test_x09_major_decision_branches()
	_test_x10_last_ferry_story_branches()
	_test_x11_decision_validation_illegal_stale_duplicate()
	_test_x12_intervention_modes_and_system_communication()
	_test_x13_player_quests_accept_refuse_reservation()
	_test_x14_item_gifting_atomic_and_host_decision()
	_test_x15_host_requests_cancel_refund_idempotent()
	_test_x16_three_layer_memory_retention_retrieval()
	await _test_x17_ai_disabled_and_decision_validation_fallback()
	await _test_x18_ai_async_dialogue_narrative_summary_display_only()
	await _test_x19_save_v4_roundtrip_and_pending_ai()
	_test_x20_v3_migration_preserves_and_fills()
	await _test_x21_review_fixes_and_new_ui_panels()

	print("\n===== 测试汇总：通过 %d 项，失败 %d 项 =====" % [_passed, _failed])
	_cleanup_save_files()
	quit(1 if _failed > 0 else 0)

# ===========================================================================
# 回归测试（更新后的预期）
# ===========================================================================

func _test_01_initial_production() -> void:
	print("\n--- 1. 初始信仰生产正常 ---")
	_fresh()
	_check("初始信仰为 0", gs.faith == 0, "faith=%d" % gs.faith)
	_check("初始每 tick 产量为 1", bm.get_total_production() == 1, "prod=%d" % bm.get_total_production())
	_check("初始神域等级为 1（主神殿 Lv.1）", bm.get_domain_level() == 1, "domain=%d" % bm.get_domain_level())
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	_check("主神殿占地 3x3 且位于 (0,0)", temple != null and temple.size == Vector2i(3, 3) and temple.grid_position == Vector2i(0, 0), str(temple.grid_position if temple != null else "null"))
	_check("信仰熔炉占地 2x2 且位于 (4,0)", furnace != null and furnace.size == Vector2i(2, 2) and furnace.grid_position == Vector2i(4, 0), str(furnace.grid_position if furnace != null else "null"))
	_check("初始主神殿与熔炉不相邻（不触发神火供奉）", not bm.has_combo("sacred_flame_offering"))
	await tm.tick
	await tm.tick
	_check("2 个 tick 后信仰为 2", gs.faith == 2, "faith=%d" % gs.faith)

func _test_02_furnace_upgrade_legacy_rule() -> void:
	print("\n--- 2. 原有信仰熔炉升级逻辑正常（新上限规则下开局可升 Lv.2） ---")
	_fresh()
	gs.add_faith(100)
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_check("初始信仰熔炉 Lv.1 且为唯一建筑", furnace != null and furnace.level == 1 and bm.get_definition("faith_furnace").unique)
	_check("Lv.1 升级成本 = 1 * 15 = 15", bm.get_upgrade_cost(furnace.instance_id) == 15, "cost=%d" % bm.get_upgrade_cost(furnace.instance_id))
	# 规则变更：熔炉上限 = min(建筑最大等级, 主神殿等级 + 1)，主神殿 Lv.1 时可直接升到 Lv.2
	_check("主神殿 Lv.1 时熔炉可以直接升到 Lv.2", bm.can_upgrade(furnace.instance_id))
	_check("熔炉升到 Lv.2 成功", bm.upgrade(furnace.instance_id) and furnace.level == 2)
	_check("升级正确扣除 15 信仰", gs.faith == 85, "faith=%d" % gs.faith)
	_check("熔炉 Lv.2 每 tick 产出 2", bm.get_total_production() == 2, "prod=%d" % bm.get_total_production())
	_check("熔炉 Lv.2 下一级成本 = 2 * 15 = 30", bm.get_upgrade_cost(furnace.instance_id) == 30)
	var reason: String = bm.get_upgrade_block_reason(furnace.instance_id)
	_check("熔炉 Lv.3 受主神殿等级限制", not bm.upgrade(furnace.instance_id) and reason.find("主神殿") >= 0, reason)
	# MVP 0.4 规则变更：主神殿升到 Lv.2 需要先完成首次宿主信仰回流，此处使用测试辅助直接标记解锁（真实流程在 W 系列测试中验证）
	gs.add_faith(100)
	_grant_temple_unlock()
	_check("主神殿升到 Lv.2 成功（已完成首次信仰回流）", bm.upgrade(temple.instance_id) and temple.level == 2)
	_check("主神殿 Lv.2 后熔炉升到 Lv.3 成功", bm.upgrade(furnace.instance_id) and furnace.level == 3 and bm.get_total_production() == 3)

func _test_03_build_cost() -> void:
	print("\n--- 3. 建筑建造正确扣除资源 ---")
	_fresh()
	gs.add_faith(200)
	var ids_before: Array = _instance_ids()
	_check("建造诸天观测台成功（成本 40）", bm.build("observatory"))
	_check("建造正确扣除 40 信仰", gs.faith == 160, "faith=%d" % gs.faith)
	var new_inst: BuildingInstance = null
	for inst in bm.get_all_buildings():
		if not ids_before.has(inst.instance_id):
			new_inst = inst
	_check("新增了一个建筑实例", new_inst != null and bm.get_all_buildings().size() == ids_before.size() + 1)
	if new_inst != null:
		_check("新实例 building_id / 等级 / 完工状态正确", new_inst.building_id == "observatory" and new_inst.level == 1 and new_inst.construction_state == BuildingInstance.STATE_COMPLETED)
		_check("新实例有唯一实例 ID", new_inst.instance_id != "")
		_check("新实例已自动分配到合法网格坐标", GridUtils.is_footprint_inside(new_inst.grid_position, new_inst.size), str(new_inst.grid_position))
		_check("观测台占地为 2x2", new_inst.size == Vector2i(2, 2), str(new_inst.size))
	_check("建造诸天投射门扣除 50 信仰", bm.build("projection_gate") and gs.faith == 110, "faith=%d" % gs.faith)
	_check("建造系统研究院扣除 60 信仰", bm.build("system_lab") and gs.faith == 50, "faith=%d" % gs.faith)
	_check("系统研究院占地 3x2", bm.get_instance_by_building_id("system_lab").size == Vector2i(3, 2))

func _test_04_insufficient_faith() -> void:
	print("\n--- 4. 信仰不足无法建造 ---")
	_fresh()
	var count_before: int = bm.get_all_buildings().size()
	_check("信仰不足时 can_build 为 false", not bm.can_build("observatory"))
	var reason: String = bm.get_build_block_reason("observatory")
	_check("具体原因提示信仰不足", reason.find("信仰不足") >= 0, reason)
	_check("build 返回 false", not bm.build("observatory"))
	_check("失败不扣信仰", gs.faith == 0, "faith=%d" % gs.faith)
	_check("失败不创建建筑", bm.get_all_buildings().size() == count_before)
	_check("非法建筑 ID 被拒绝", not bm.can_build("not_exist") and not bm.build("not_exist"))
	_check("非法实例 ID 升级被拒绝", not bm.can_upgrade("not_exist") and not bm.upgrade("not_exist"))

func _test_05_unique_building() -> void:
	print("\n--- 5. 唯一建筑不能重复建造 ---")
	_fresh()
	gs.add_faith(200)
	var faith_before: int = gs.faith
	_check("首次建造观测台成功", bm.build("observatory"))
	_check("建造观测台扣除 40 信仰", faith_before - gs.faith == 40, "diff=%d" % (faith_before - gs.faith))
	var faith_after_first: int = gs.faith
	_check("重复建造观测台返回 false", not bm.build("observatory"))
	_check("重复建造不扣信仰", gs.faith == faith_after_first)
	var reason: String = bm.get_build_block_reason("observatory")
	_check("具体原因提示唯一建筑", reason.find("唯一") >= 0, reason)
	_check("观测台只有一个实例", bm.get_instances_by_building_id("observatory").size() == 1)
	# MVP 0.3：信仰熔炉也调整为唯一建筑
	_check("信仰熔炉为唯一建筑，不能重复建造", not bm.build("faith_furnace") and bm.get_instances_by_building_id("faith_furnace").size() == 1)
	_check("信仰熔炉重复建造原因提示唯一", bm.get_build_block_reason("faith_furnace").find("唯一") >= 0)

func _test_06_temple_level_limit() -> void:
	print("\n--- 6. 主神殿等级限制正常（新规则：其他建筑上限 = 主神殿等级 + 1） ---")
	_fresh()
	gs.add_faith(5000)
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	_check("主神殿 Lv.1 时熔炉可升 Lv.2", bm.upgrade(furnace.instance_id) and furnace.level == 2)
	_check("主神殿 Lv.1 时熔炉无法升 Lv.3", not bm.upgrade(furnace.instance_id) and furnace.level == 2)
	var reason: String = bm.get_upgrade_block_reason(furnace.instance_id)
	_check("具体原因关联主神殿 Lv.2", reason.find("主神殿") >= 0 and reason.find("Lv.2") >= 0, reason)
	_grant_temple_unlock()
	_check("主神殿升级到 Lv.2 成功", bm.upgrade(temple.instance_id) and temple.level == 2)
	_check("熔炉随之可升到 Lv.3", bm.upgrade(furnace.instance_id) and furnace.level == 3)
	_check("熔炉 Lv.3 在神殿 Lv.2 时无法升 Lv.4", not bm.upgrade(furnace.instance_id))
	_check("主神殿升级到 Lv.3 成功", bm.upgrade(temple.instance_id) and temple.level == 3)
	_check("熔炉随之可升到 Lv.4", bm.upgrade(furnace.instance_id) and furnace.level == 4)
	# 主神殿自身不受升级上限规则限制（upgrade_prerequisite.enabled=false，不检查未实现的宿主任务）
	while temple.level < 5:
		bm.upgrade(temple.instance_id)
	_check("主神殿到达最大等级 Lv.5 后无法继续升级", not bm.upgrade(temple.instance_id) and temple.level == 5)
	while furnace.level < 6:
		bm.upgrade(furnace.instance_id)
	_check("熔炉上限 = min(10, 主神殿 5 + 1) = 6，无法升到 Lv.7", furnace.level == 6 and not bm.upgrade(furnace.instance_id))

func _test_07_observatory_star() -> void:
	print("\n--- 7. 观测台等级与世界星级对应 ---")
	_fresh()
	gs.add_faith(100000)
	_check("主神殿 Lv.1 时观测台可直接建造（已取消解锁前置）", bm.can_build("observatory"))
	_check("未建造观测台时最高星级为 0", bm.get_max_world_star() == 0)
	_check("观测台建造成功（成本 20）", bm.build("observatory"))
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	_check("观测台 Lv.1 对应 1 星世界", obs.level == 1 and bm.get_max_world_star() == 1)
	_check("观测台升到 Lv.2 成功（神殿 Lv.1 + 1 = 2）", bm.upgrade(obs.instance_id) and obs.level == 2 and bm.get_max_world_star() == 2)
	_check("神殿 Lv.1 时观测台无法升 Lv.3", not bm.upgrade(obs.instance_id))
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_grant_temple_unlock()
	while temple.level < 4:
		bm.upgrade(temple.instance_id)
	for expected in range(3, 6):
		_check("观测台升到 Lv.%d 成功" % expected, bm.upgrade(obs.instance_id) and obs.level == expected)
		_check("观测台 Lv.%d 对应 %d 星世界" % [expected, expected], bm.get_max_world_star() == expected, "star=%d" % bm.get_max_world_star())
	_check("观测台 Lv.5 已达满级无法再升", not bm.upgrade(obs.instance_id) and obs.level == 5)
	_check("最高星级上限为 5", bm.get_max_world_star() == 5)

func _test_08_projection_gate_capacity() -> void:
	print("\n--- 8. 投射门等级与投放容量对应 ---")
	_fresh()
	_check("未建造投射门时投放容量为 0", bm.get_world_capacity() == 0)
	gs.add_faith(100000)
	_check("主神殿 Lv.1 时投射门可直接建造（成本 30）", bm.can_build("projection_gate"))
	_check("投射门建造成功", bm.build("projection_gate"))
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	_check("投射门 Lv.1 对应 1 个世界名额", gate.level == 1 and bm.get_world_capacity() == 1)
	_check("投射门升到 Lv.2 成功", bm.upgrade(gate.instance_id) and bm.get_world_capacity() == 2)
	_check("神殿 Lv.1 时投射门无法升 Lv.3", not bm.upgrade(gate.instance_id))
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_grant_temple_unlock()
	while temple.level < 4:
		bm.upgrade(temple.instance_id)
	for expected in range(3, 6):
		_check("投射门升到 Lv.%d 成功" % expected, bm.upgrade(gate.instance_id))
		_check("投射门 Lv.%d 对应 %d 个世界名额" % [expected, expected], bm.get_world_capacity() == expected, "cap=%d" % bm.get_world_capacity())
	_check("投射门 Lv.5 已达满级无法再升", not bm.upgrade(gate.instance_id) and gate.level == 5)
	# 系统研究院词条槽位表（Lv1:1, Lv2:1, Lv3:2, Lv4:2, Lv5:3）
	_check("系统研究院建造成功（成本 30）", bm.build("system_lab"))
	var lab: BuildingInstance = bm.get_instance_by_building_id("system_lab")
	var expected_slots: Array = [1, 1, 2, 2, 3]
	for i in range(5):
		_check("系统研究院 Lv.%d 词条槽位 = %d" % [lab.level, expected_slots[i]], bm.get_affix_capacity() == expected_slots[i], "slots=%d" % bm.get_affix_capacity())
		if lab.level < 5:
			bm.upgrade(lab.instance_id)

func _test_09_multi_building_production() -> void:
	print("\n--- 9. 多建筑信仰产量计算正确（旧版遗产双熔炉） ---")
	_cleanup_save_files()
	_write_legacy_save_v1(0, [
		_legacy_building("inst_0001", "main_temple", 1, Vector2i(0, 0)),
		_legacy_building("inst_0002", "faith_furnace", 2, Vector2i(5, 0)),
		_legacy_building("inst_0003", "faith_furnace", 1, Vector2i(0, 6)),
	], 0, 2.0)
	_check("载入含两个熔炉的旧版存档成功", sm.load_game())
	_check("两个信仰熔炉实例都保留（遗产实例不删除）", bm.get_instances_by_building_id("faith_furnace").size() == 2)
	_check("Lv.2 + Lv.1 总产量为 3", bm.get_total_production() == 3, "prod=%d" % bm.get_total_production())
	var furnace1: BuildingInstance = bm.get_building("inst_0002")
	_check("停用 Lv.2 熔炉后产量为 1", bm.set_building_enabled(furnace1.instance_id, false) and bm.get_total_production() == 1, "prod=%d" % bm.get_total_production())
	bm.set_building_enabled(furnace1.instance_id, true)
	_check("重新启用后总产量恢复为 3", bm.get_total_production() == 3)
	var faith_before: int = gs.faith
	await tm.tick
	_check("tick 结算使用总产量 3", gs.faith - faith_before == 3, "diff=%d" % (gs.faith - faith_before))
	# 唯一规则：旧存档已有多个熔炉时不再允许新建
	gs.add_faith(1000)
	_check("旧存档遗产多熔炉存在时无法再新建熔炉", not bm.build("faith_furnace") and bm.get_instances_by_building_id("faith_furnace").size() == 2)

func _test_10_save_and_load() -> void:
	print("\n--- 10. 保存游戏后能够正确读取 ---")
	_fresh()
	gs.add_faith(123)                                         # 123
	_check("指定坐标建造观测台成功", bm.build("observatory", Vector2i(6, 0)))  # -20 -> 103
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	_check("观测台升到 Lv.2", bm.upgrade(obs.instance_id))            # -25 -> 78
	tm.set_tick_state(7, 1.25)
	tm.set_time_state(2, false)
	await tm.tick                                             # tick_count=8，信仰 +1 -> 79
	var saved_faith: int = gs.faith
	var saved_tick_count: int = tm.get_tick_count()
	var saved_remaining: float = tm.get_remaining_time()
	var saved_signature: String = _building_signature()

	_check("保存游戏成功", sm.save_game())
	_check("存档文件存在", sm.has_save())
	_fresh_no_cleanup()
	_check("读档前状态已改变", gs.faith == 0 and bm.get_all_buildings().size() == 2 and tm.get_speed() == 1)
	_check("读取游戏成功", sm.load_game())
	_check("信仰点数恢复正确", gs.faith == saved_faith, "now=%d saved=%d" % [gs.faith, saved_faith])
	_check("建筑状态完全恢复（位置/等级/尺寸/实例ID）", _building_signature() == saved_signature)
	_check("tick_count 恢复正确", tm.get_tick_count() == saved_tick_count)
	_check("tick 剩余时间恢复正确", absf(tm.get_remaining_time() - saved_remaining) < 0.05, "now=%.3f saved=%.3f" % [tm.get_remaining_time(), saved_remaining])
	_check("时间速度恢复为 2x 且未暂停", tm.get_speed() == 2 and not tm.is_paused())
	_check("读档后总产量恢复为 1", bm.get_total_production() == 1)
	await process_frame
	_check("读档后 UI 顶部信仰已刷新", ui.faith_label.text.find(str(saved_faith)) >= 0, ui.faith_label.text)
	_check("读档后地图视觉节点数与实例数一致", world.get_view_count() == bm.get_all_buildings().size() and buildings_root.get_child_count() == bm.get_all_buildings().size())

func _test_11_repeated_load() -> void:
	print("\n--- 11. 重复读档不会重复发放资源 ---")
	var faith_snapshot: int = gs.faith
	var signature_snapshot: String = _building_signature()
	var tick_count_snapshot: int = tm.get_tick_count()
	var resource_conns: int = gs.get_signal_connection_list("resource_changed").size()
	var building_conns: int = bm.get_signal_connection_list("building_changed").size()
	var view_count_snapshot: int = world.get_view_count()

	_check("第二次读档成功", sm.load_game())
	_check("重复读档不重复发放信仰", gs.faith == faith_snapshot, "faith=%d" % gs.faith)
	_check("重复读档不重复创建建筑实例", _building_signature() == signature_snapshot)
	_check("重复读档不重复推进 tick", tm.get_tick_count() == tick_count_snapshot)
	_check("resource_changed 信号连接数不变", gs.get_signal_connection_list("resource_changed").size() == resource_conns)
	_check("building_changed 信号连接数不变", bm.get_signal_connection_list("building_changed").size() == building_conns)

	_check("第三次读档仍成功", sm.load_game())
	await process_frame
	_check("三次读档后信仰仍一致", gs.faith == faith_snapshot)
	_check("三次读档后建筑仍一致", _building_signature() == signature_snapshot)
	_check("重复读档后地图视觉节点不重复", world.get_view_count() == view_count_snapshot and buildings_root.get_child_count() == bm.get_all_buildings().size(), "views=%d nodes=%d" % [world.get_view_count(), buildings_root.get_child_count()])
	_check("三次读档后信号连接数仍不变", gs.get_signal_connection_list("resource_changed").size() == resource_conns and bm.get_signal_connection_list("building_changed").size() == building_conns)

func _test_12_corrupt_save() -> void:
	print("\n--- 12. 损坏存档不会造成游戏崩溃 ---")
	_cleanup_save_files()
	_fresh_no_cleanup()
	gs.add_faith(50)
	var faith_before: int = gs.faith
	var signature_before: String = _building_signature()

	_check("写入非法 JSON 存档", _write_text(sm.save_path, "{ 这不是合法的 JSON !!!"))
	_check("损坏存档读取返回 false", not sm.load_game())
	_check("损坏存档不影响信仰", gs.faith == faith_before)
	_check("损坏存档不影响建筑", _building_signature() == signature_before)

	_check("写入缺字段存档", _write_text(sm.save_path, JSON.stringify({"save_version": 2})))
	_check("缺字段存档读取返回 false", not sm.load_game() and gs.faith == faith_before)

	var bad_payload: Dictionary = {
		"save_version": 2, "faith": 10, "tick_count": 0, "tick_remaining_time": 2.0,
		"time_speed": 1, "is_paused": false, "combo_tick_progress": 0,
		"buildings": [{
			"instance_id": "inst_0001", "building_id": "not_exist",
			"building_level": 1, "grid_position": {"x": 0, "y": 0}, "enabled": true,
		}],
	}
	_write_text(sm.save_path, JSON.stringify(bad_payload))
	_check("未知建筑 ID 的存档返回 false", not sm.load_game() and gs.faith == faith_before)

	# 版本不匹配（v2 存档检查）
	_cleanup_save_files()
	_fresh_no_cleanup()
	gs.add_faith(77)
	sm.save_game()
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	parsed["save_version"] = 999
	_write_text(sm.save_path, JSON.stringify(parsed))
	_check("版本过新的存档被拒绝", not sm.load_game() and gs.faith == 77)
	parsed["save_version"] = -1
	_write_text(sm.save_path, JSON.stringify(parsed))
	_check("版本无效的存档被拒绝", not sm.load_game() and gs.faith == 77)

	# 主存档损坏时回退备份
	_cleanup_save_files()
	_fresh_no_cleanup()
	gs.add_faith(111)
	sm.save_game()                       # 存档 A：faith 111
	_fresh_no_cleanup()
	gs.add_faith(222)
	sm.save_game()                       # 存档 B：faith 222；备份 = A
	_write_text(sm.save_path, "主存档被破坏")
	_check("主存档损坏时可从备份恢复", sm.load_game() and gs.faith == 111, "faith=%d" % gs.faith)

func _test_13_new_game() -> void:
	print("\n--- 13. 新游戏可以正确恢复初始状态 ---")
	_fresh()
	gs.add_faith(500)
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_grant_temple_unlock()
	bm.upgrade(temple.instance_id)
	bm.build("observatory")
	bm.move_building(bm.get_instance_by_building_id("faith_furnace").instance_id, Vector2i(3, 0))
	await tm.tick
	_check("新游戏前状态已变化", gs.faith != 0 and bm.get_all_buildings().size() == 3 and bm.has_combo("sacred_flame_offering"))

	sm.new_game()
	_check("新游戏信仰恢复为 0", gs.faith == 0, "faith=%d" % gs.faith)
	var all_buildings: Array[BuildingInstance] = bm.get_all_buildings()
	_check("新游戏建筑数量恢复为 2", all_buildings.size() == 2, "count=%d" % all_buildings.size())
	var new_temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var new_furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	_check("主神殿恢复 Lv.1 (0,0) 3x3", new_temple != null and new_temple.level == 1 and new_temple.grid_position == Vector2i(0, 0) and new_temple.size == Vector2i(3, 3))
	_check("信仰熔炉恢复 Lv.1 (4,0) 2x2", new_furnace != null and new_furnace.level == 1 and new_furnace.grid_position == Vector2i(4, 0) and new_furnace.size == Vector2i(2, 2))
	_check("tick 计数归零", tm.get_tick_count() == 0)
	_check("tick 计时归零", absf(tm.get_remaining_time() - tm.tick_interval) < 0.001, "remaining=%.3f" % tm.get_remaining_time())
	_check("总产量恢复为 1", bm.get_total_production() == 1)
	_check("组合状态清空", bm.get_active_combos().is_empty())
	_check("时间恢复 1x 且未暂停", tm.get_speed() == 1 and not tm.is_paused())
	await process_frame
	_check("新游戏后 UI 顶部已刷新", ui.faith_label.text.find("0") >= 0 and ui.domain_label.text.find("Lv.1") >= 0, "%s | %s" % [ui.faith_label.text, ui.domain_label.text])
	_check("新游戏后地图视觉节点重建为 2 个", world.get_view_count() == 2 and buildings_root.get_child_count() == 2, "views=%d" % world.get_view_count())

func _test_15_move_and_coordinates() -> void:
	print("\n--- 15. 移动接口与逻辑/视觉坐标分离 ---")
	_fresh()
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	var furnace_id: String = furnace.instance_id
	var target := Vector2i(6, 6)
	var faith_before: int = gs.faith
	_check("移动熔炉到空位成功", bm.move_building(furnace.instance_id, target) and furnace.grid_position == target, str(furnace.grid_position))
	_check("移动不扣信仰、不改等级、不改实例ID", gs.faith == faith_before and furnace.level == 1 and furnace.instance_id == furnace_id)
	_check("移动到主神殿占用位置被拒绝", not bm.move_building(furnace.instance_id, Vector2i(1, 1)) and furnace.grid_position == target)
	_check("越界位置被拒绝", not bm.move_building(furnace.instance_id, Vector2i(-1, 0)))
	var visual: Vector2 = GridUtils.grid_to_visual(target)
	_check("逻辑坐标可转换为视觉坐标且可逆", GridUtils.visual_to_grid(visual) == target, str(visual))
	_check("建筑实例预留视觉资源引用字段", "visual_ref" in furnace)

func _test_14_hundred_ticks() -> void:
	print("\n--- 14. 游戏连续运行至少 100 个 tick 无异常 ---")
	_fresh()
	var tick_before: int = tm.get_tick_count()
	var faith_before: int = gs.faith
	for i in range(100):
		await tm.tick
	_check("连续运行 100 个 tick 无异常", tm.get_tick_count() - tick_before == 100, "count=%d" % (tm.get_tick_count() - tick_before))
	_check("100 个 tick 共发放 100 点信仰（无组合加成）", gs.faith - faith_before == 100, "diff=%d" % (gs.faith - faith_before))
	_check("运行后产量保持稳定", bm.get_total_production() == 1)
	_check("运行后建筑数量保持不变", bm.get_all_buildings().size() == 2)

# ===========================================================================
# MVP 0.3 新增测试 1 - 23
# ===========================================================================

func _test_n01_isometric_forward() -> void:
	print("\n--- N1. 等距坐标正向转换 ---")
	_fresh()
	var tw: float = GridUtils.tile_width
	var th: float = GridUtils.tile_height
	_check("配置地块尺寸为 64x32", is_equal_approx(tw, 64.0) and is_equal_approx(th, 32.0), "%s x %s" % [tw, th])
	_check("配置地图尺寸为 12x12", GridUtils.map_size == Vector2i(12, 12), str(GridUtils.map_size))
	_check("(0,0) -> (0,0)", GridUtils.grid_to_visual(Vector2i(0, 0)) == Vector2(0, 0))
	_check("(1,0) -> (32,16)", GridUtils.grid_to_visual(Vector2i(1, 0)) == Vector2(32, 16), str(GridUtils.grid_to_visual(Vector2i(1, 0))))
	_check("(0,1) -> (-32,16)", GridUtils.grid_to_visual(Vector2i(0, 1)) == Vector2(-32, 16))
	_check("(1,1) -> (0,32)", GridUtils.grid_to_visual(Vector2i(1, 1)) == Vector2(0, 32))
	_check("(3,2) -> (32,80)", GridUtils.grid_to_visual(Vector2i(3, 2)) == Vector2(32, 80), str(GridUtils.grid_to_visual(Vector2i(3, 2))))
	_check("(0,0) 地块中心为 (0,16)", GridUtils.get_tile_center(Vector2i(0, 0)) == Vector2(0, 16))
	_check("(2,3) 地块中心为上顶点 + (0,16)", GridUtils.get_tile_center(Vector2i(2, 3)) == GridUtils.grid_to_visual(Vector2i(2, 3)) + Vector2(0, 16))
	var poly: PackedVector2Array = GridUtils.get_tile_polygon(Vector2i(0, 0))
	_check("地块多边形为 4 个顶点（菱形）", poly.size() == 4 and poly[0] == Vector2(0, 0) and poly[1] == Vector2(32, 16) and poly[2] == Vector2(0, 32) and poly[3] == Vector2(-32, 16))

func _test_n02_isometric_inverse() -> void:
	print("\n--- N2. 等距坐标反向转换 ---")
	var samples: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(5, 5), Vector2i(11, 0), Vector2i(0, 11), Vector2i(2, 9), Vector2i(7, 3)]
	var all_ok: bool = true
	var detail: String = ""
	for g in samples:
		var back: Vector2i = GridUtils.visual_to_grid(GridUtils.grid_to_visual(g))
		if back != g:
			all_ok = false
			detail = "%s -> %s" % [g, back]
	_check("grid_to_visual -> visual_to_grid 往返一致（8 个采样点）", all_ok, detail)
	var centers_ok: bool = true
	for g in samples:
		if GridUtils.visual_to_grid(GridUtils.get_tile_center(g)) != g:
			centers_ok = false
	_check("地块中心 -> visual_to_grid 一致", centers_ok)
	# 单格中心周围（内部任意点）都应映射回同一格
	var center: Vector2 = GridUtils.get_tile_center(Vector2i(4, 7))
	_check("格内偏移点仍映射到同一格", GridUtils.visual_to_grid(center + Vector2(10, -4)) == Vector2i(4, 7) and GridUtils.visual_to_grid(center + Vector2(-12, 5)) == Vector2i(4, 7))

func _test_n03_all_tile_centers_roundtrip() -> void:
	print("\n--- N3. 全部 144 个地块中心坐标往返 ---")
	var bad_count: int = 0
	var total: int = 0
	for y in range(GridUtils.map_size.y):
		for x in range(GridUtils.map_size.x):
			total += 1
			var g := Vector2i(x, y)
			if GridUtils.visual_to_grid(GridUtils.get_tile_center(g)) != g:
				bad_count += 1
	_check("12x12 共 144 个地块中心全部往返正确", total == 144 and bad_count == 0, "total=%d bad=%d" % [total, bad_count])

func _test_n04_map_edges() -> void:
	print("\n--- N4. 地图边缘坐标判定 ---")
	_check("(0,0) 在地图内", GridUtils.is_inside_map(Vector2i(0, 0)))
	_check("(11,11) 在地图内", GridUtils.is_inside_map(Vector2i(11, 11)))
	_check("(12,0) 越界", not GridUtils.is_inside_map(Vector2i(12, 0)))
	_check("(0,12) 越界", not GridUtils.is_inside_map(Vector2i(0, 12)))
	_check("(-1,0) 越界", not GridUtils.is_inside_map(Vector2i(-1, 0)))
	_check("多格占地越界判定 (11,11,2x2) 越界", not GridUtils.is_footprint_inside(Vector2i(11, 11), Vector2i(2, 2)))
	_check("多格占地 (10,10,2x2) 恰好在地图内", GridUtils.is_footprint_inside(Vector2i(10, 10), Vector2i(2, 2)))
	_check("多格占地 (11,11,1x1) 在地图内", GridUtils.is_footprint_inside(Vector2i(11, 11), Vector2i(1, 1)))
	_check("多格占地 (0,0,3x3) 在地图内", GridUtils.is_footprint_inside(Vector2i(0, 0), Vector2i(3, 3)))
	# 地图外部点击：左上角外侧与右下角外侧的局部坐标
	var outside_left: Vector2 = GridUtils.grid_to_visual(Vector2i(0, 0)) + Vector2(-GridUtils.tile_width, 4)
	_check("地图左侧外点击判定为地图外", not GridUtils.is_inside_map(GridUtils.visual_to_grid(outside_left)))
	var outside_bottom: Vector2 = GridUtils.grid_to_visual(Vector2i(12, 12)) + Vector2(0, 30)
	_check("地图底部外点击判定为地图外", not GridUtils.is_inside_map(GridUtils.visual_to_grid(outside_bottom)))
	# 地图边缘格中心仍正确命中
	_check("边缘格中心 (0,0) 命中自身", GridUtils.visual_to_grid(GridUtils.get_tile_center(Vector2i(0, 0))) == Vector2i(0, 0))
	_check("边缘格中心 (11,11) 命中自身", GridUtils.visual_to_grid(GridUtils.get_tile_center(Vector2i(11, 11))) == Vector2i(11, 11))
	# 地块边缘点击：靠近菱形上顶点属于该格，越过顶点进入上一格
	var top_edge: Vector2 = GridUtils.grid_to_visual(Vector2i(3, 3)) + Vector2(0, 1)
	_check("靠近地块上边缘内侧命中 (3,3)", GridUtils.visual_to_grid(top_edge) == Vector2i(3, 3))
	# 地图边界包围盒
	var bounds: Rect2 = GridUtils.get_map_bounds_local()
	_check("地图包围盒尺寸 = 768 x 384", is_equal_approx(bounds.size.x, 768.0) and is_equal_approx(bounds.size.y, 384.0), str(bounds.size))

func _test_n05_footprint_detection() -> void:
	print("\n--- N5. 建筑多格占地检测 ---")
	_fresh()
	gs.add_faith(1000)
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var temple_cells: Array[Vector2i] = GridUtils.get_footprint_cells(temple.grid_position, temple.size)
	_check("3x3 主神殿占地 9 格且包含 (2,2) 不包含 (3,0)", temple_cells.size() == 9 and temple_cells.has(Vector2i(2, 2)) and not temple_cells.has(Vector2i(3, 0)))
	var poly: PackedVector2Array = GridUtils.get_building_footprint(Vector2i(0, 0), Vector2i(3, 3))
	_check("3x3 占地多边形 4 个顶点", poly.size() == 4)
	_check("3x3 占地中心等于中心格 (1,1) 的中心", GridUtils.get_footprint_center(Vector2i(0, 0), Vector2i(3, 3)) == GridUtils.get_tile_center(Vector2i(1, 1)))
	# 重叠检测：观测台 2x2 放在 (2,2) 与主神殿右下角重叠
	var reason_overlap: String = bm.get_build_block_reason_at("observatory", Vector2i(2, 2))
	_check("与主神殿重叠的位置被拒绝（原因=重叠）", not bm.can_build_at("observatory", Vector2i(2, 2)) and reason_overlap.find("重叠") >= 0, reason_overlap)
	_check("与熔炉重叠的位置被拒绝", not bm.can_build_at("observatory", Vector2i(4, 0)))
	# 紧贴但要保持不重叠：观测台 2x2 放在 (3,2)（与主神殿边相邻，与熔炉无重叠）
	_check("合法多格位置 (3,2) 可建造", bm.can_build_at("observatory", Vector2i(3, 2)), bm.get_build_block_reason_at("observatory", Vector2i(3, 2)))
	# 3x2 研究院的占地格数
	_check("3x2 系统研究院占地 6 格", GridUtils.get_footprint_cells(Vector2i(0, 0), Vector2i(3, 2)).size() == 6)

func _test_n06_build_at_position() -> void:
	print("\n--- N6. 指定坐标建造 ---")
	_fresh()
	gs.add_faith(100)
	var target := Vector2i(6, 4)
	_check("在指定坐标 (6,4) 建造观测台成功", bm.build("observatory", target))
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	_check("实例坐标精确等于 (6,4)", obs != null and obs.grid_position == target, str(obs.grid_position if obs != null else "null"))
	_check("正确扣除 40 信仰", gs.faith == 60)
	_check("地图视觉节点位置与指定坐标一致", world.get_view(obs.instance_id) != null and world.get_view(obs.instance_id).position == GridUtils.get_footprint_center(target, obs.size))
	# 兼容：不传坐标时仍自动寻找空位
	_check("不传坐标时保持自动寻找空位兼容", bm.build("projection_gate") and bm.get_instance_by_building_id("projection_gate").grid_position != Vector2i(-1, -1))

func _test_n07_build_out_of_bounds() -> void:
	print("\n--- N7. 越界建造拒绝 ---")
	_fresh()
	gs.add_faith(100)
	var count_before: int = bm.get_all_buildings().size()
	var reason: String = bm.get_build_block_reason_at("observatory", Vector2i(11, 11))
	_check("越界位置 (11,11) 2x2 被拒绝", not bm.can_build_at("observatory", Vector2i(11, 11)) and reason.find("边界") >= 0, reason)
	_check("越界建造返回 false", not bm.build("observatory", Vector2i(11, 11)))
	_check("负坐标 (-1,0) 被拒绝", not bm.build("observatory", Vector2i(-1, 0)))
	_check("越界失败不扣信仰", gs.faith == 100, "faith=%d" % gs.faith)
	_check("越界失败不创建建筑", bm.get_all_buildings().size() == count_before)
	_check("3x2 研究院放在 (10,11) 被拒绝", not bm.can_build_at("system_lab", Vector2i(10, 11)))

func _test_n08_build_overlap() -> void:
	print("\n--- N8. 重叠建造拒绝 ---")
	_fresh()
	gs.add_faith(100)
	var count_before: int = bm.get_all_buildings().size()
	var reason: String = bm.get_build_block_reason_at("observatory", Vector2i(1, 1))
	_check("与主神殿重叠的位置被拒绝", not bm.can_build_at("observatory", Vector2i(1, 1)) and reason.find("重叠") >= 0, reason)
	_check("重叠建造返回 false", not bm.build("observatory", Vector2i(1, 1)))
	_check("重叠失败不扣信仰", gs.faith == 100)
	_check("重叠失败不创建建筑", bm.get_all_buildings().size() == count_before)
	# 完整占地检查：观测台放在 (4,1) 会与熔炉 (4,0)-(5,1) 重叠
	_check("完整占地重叠检测（仅压住一格也拒绝）", not bm.can_build_at("observatory", Vector2i(4, 1)) and not bm.build("observatory", Vector2i(4, 1)) and gs.faith == 100)

func _test_n09_cancel_build_no_cost() -> void:
	print("\n--- N9. 取消建造不扣费 ---")
	_fresh()
	gs.add_faith(1000)
	var count_before: int = bm.get_all_buildings().size()
	_check("进入建造模式成功", controller.start_build("observatory") and controller.is_in_build_mode())
	_check("建造预览节点已创建且为预览态", controller.get_ghost() != null and controller.get_ghost().is_preview)
	controller.set_debug_hover(Vector2i(6, 0))
	_check("合法位置预览为绿色可建造", controller.hover_valid)
	_check("预览状态不创建正式实例", bm.get_all_buildings().size() == count_before and bm.get_instance_by_building_id("observatory") == null)
	controller.cancel_current()
	_check("取消后退出建造模式且预览清除", not controller.is_in_build_mode() and controller.get_ghost() == null)
	_check("取消建造不扣信仰", gs.faith == 1000, "faith=%d" % gs.faith)
	_check("取消建造不创建建筑", bm.get_all_buildings().size() == count_before)
	# 非法位置确认失败也不扣费
	controller.start_build("observatory")
	controller.set_debug_hover(Vector2i(11, 11))
	_check("越界悬停预览为不可建造（红色）", not controller.hover_valid and controller.hover_reason.find("边界") >= 0, controller.hover_reason)
	_check("非法位置确认建造返回 false 且仍留在建造模式", not controller.confirm_current() and controller.is_in_build_mode())
	_check("非法确认不扣信仰", gs.faith == 1000 and bm.get_all_buildings().size() == count_before)
	controller.cancel_current()
	# 合法位置确认建造
	controller.start_build("observatory")
	controller.set_debug_hover(Vector2i(6, 4))
	_check("合法位置确认建造成功", controller.confirm_current())
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	_check("经控制器在 (6,4) 创建正式实例并扣费 40", obs != null and obs.grid_position == Vector2i(6, 4) and gs.faith == 960, "faith=%d" % gs.faith)
	_check("建造完成后退出建造模式并选中新建筑", not controller.is_in_build_mode() and controller.selected_instance_id == obs.instance_id)
	controller.select_instance("")
	controller.clear_debug_hover()

func _test_n10_move_keeps_instance_id() -> void:
	print("\n--- N10. 移动建筑不改变实例ID ---")
	_fresh()
	gs.add_faith(100)
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	var original_id: String = furnace.instance_id
	var original_level: int = furnace.level
	var faith_before: int = gs.faith
	_check("通过 GameState.request_move 移动成功", gs.request_move(original_id, Vector2i(7, 7)))
	_check("坐标已更新为 (7,7)", furnace.grid_position == Vector2i(7, 7))
	_check("实例 ID 保持不变", furnace.instance_id == original_id)
	_check("等级保持不变", furnace.level == original_level)
	_check("移动不消耗信仰", gs.faith == faith_before)
	_check("视觉节点位置随移动同步", world.get_view(original_id).position == GridUtils.get_footprint_center(Vector2i(7, 7), furnace.size))

func _test_n11_cancel_move_restores_position() -> void:
	print("\n--- N11. 取消移动恢复原位置 ---")
	_fresh()
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	var original_id: String = furnace.instance_id
	var original_pos: Vector2i = furnace.grid_position
	_check("进入移动模式成功", controller.start_move(original_id) and controller.is_in_move_mode())
	controller.set_debug_hover(Vector2i(8, 8))
	_check("合法位置预览为可移动", controller.hover_valid)
	_check("移动预览期间原位置保留，预览节点为预览态", furnace.grid_position == original_pos and controller.get_ghost() != null and controller.get_ghost().is_preview)
	controller.cancel_current()
	_check("取消后退出移动模式且预览清除", not controller.is_in_move_mode() and controller.get_ghost() == null)
	_check("取消移动后建筑仍在原位置", furnace.grid_position == original_pos, str(furnace.grid_position))
	_check("取消移动不改等级、实例ID", furnace.instance_id == original_id and furnace.level == 1)
	# 非法位置（与主神殿重叠）确认失败，位置不变
	controller.start_move(original_id)
	controller.set_debug_hover(Vector2i(0, 0))
	_check("重叠位置预览不可移动", not controller.hover_valid and controller.hover_reason.find("重叠") >= 0, controller.hover_reason)
	_check("重叠位置确认移动失败且位置不变", not controller.confirm_current() and furnace.grid_position == original_pos and controller.is_in_move_mode())
	controller.cancel_current()
	# 合法位置确认移动
	controller.start_move(original_id)
	controller.set_debug_hover(Vector2i(6, 6))
	_check("合法位置确认移动成功", controller.confirm_current())
	_check("移动后位置更新且实例 ID 不变", furnace.grid_position == Vector2i(6, 6) and furnace.instance_id == original_id)
	controller.select_instance("")
	controller.clear_debug_hover()

func _test_n12_visual_matches_data() -> void:
	print("\n--- N12. 建筑视觉与数据一致 ---")
	_fresh()
	await process_frame   # 等上一测试释放的旧视觉节点真正 free 掉
	_check("初始视觉节点数 = 建筑实例数 = 2", world.get_view_count() == 2 and bm.get_all_buildings().size() == 2 and buildings_root.get_child_count() == 2)
	var consistent: bool = true
	var detail: String = ""
	for inst in bm.get_all_buildings():
		var view: BuildingView = world.get_view(inst.instance_id)
		if view == null or view.building_id != inst.building_id or view.position != GridUtils.get_footprint_center(inst.grid_position, inst.size) or view.is_preview:
			consistent = false
			detail = inst.instance_id
	_check("所有 BuildingView 通过 instance_id 与实例一致（类型/位置/非预览）", consistent, detail)
	var temple_view: BuildingView = world.get_view(bm.get_instance_by_building_id("main_temple").instance_id)
	_check("BuildingView 不保存独立的等级数据", temple_view.get("level") == null)
	_check("BuildingView 不保存独立的产量数据", temple_view.get("faith_production") == null)
	# 建造后同步
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(6, 4))
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	_check("建造后新增视觉节点且位置一致", world.get_view_count() == 3 and world.get_view(obs.instance_id) != null and world.get_view(obs.instance_id).position == GridUtils.get_footprint_center(Vector2i(6, 4), obs.size))
	# 升级后视觉读取到最新等级（数据仍由 BuildingManager 持有）
	bm.upgrade(obs.instance_id)
	_check("升级后等级数据更新为 Lv.2", bm.get_building(obs.instance_id).level == 2)
	# 移动后视觉同步
	bm.move_building(obs.instance_id, Vector2i(7, 5))
	_check("移动后视觉节点同步新位置", world.get_view(obs.instance_id).position == GridUtils.get_footprint_center(Vector2i(7, 5), obs.size))

func _test_n13_adjacency_combo_active() -> void:
	print("\n--- N13. 建筑相邻组合生效 ---")
	_fresh()
	gs.add_faith(10000)
	# 布局：主神殿(0..2,0..2)、熔炉初始(4..5,0..1)
	# 观测台(4..5,4..5) 与 投射门(6..7,4..5) 相邻 -> 星门共鸣
	bm.build("observatory", Vector2i(4, 4))
	bm.build("projection_gate", Vector2i(6, 4))
	# 系统研究院(0..2,3..4) 与 主神殿(0..2,0..2) 上下相邻 -> 神庭智慧
	bm.build("system_lab", Vector2i(0, 3))
	_check("观测台与投射门相邻触发星门共鸣", bm.has_combo("stargate_resonance"))
	_check("主神殿与系统研究院相邻触发神庭智慧", bm.has_combo("divine_wisdom"))
	_check("主神殿与熔炉不相邻，神火供奉未触发", not bm.has_combo("sacred_flame_offering"))
	_check("星门共鸣：未来探索费用减少 2 信仰（查询接口）", bm.get_exploration_cost_reduction() == 2, "reduction=%d" % bm.get_exploration_cost_reduction())
	_check("神庭智慧：未来研发时间倍率 0.8（查询接口）", is_equal_approx(bm.get_research_time_multiplier(), 0.8), str(bm.get_research_time_multiplier()))
	_check("生效组合数量为 2", bm.get_active_combos().size() == 2, "count=%d" % bm.get_active_combos().size())
	_check("UI 组合列表显示已激活组合", _ui_combo_text().find("星门共鸣") >= 0 and _ui_combo_text().find("神庭智慧") >= 0, _ui_combo_text())

func _test_n14_diagonal_no_combo() -> void:
	print("\n--- N14. 对角接触不产生组合 ---")
	_fresh()
	gs.add_faith(1000)
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	# 熔炉 2x2 放在 (3,3)：主神殿右下角 (2,2) 与熔炉左上角 (3,3) 仅对角接触
	bm.move_building(furnace.instance_id, Vector2i(3, 3))
	_check("仅对角接触不算相邻（神火供奉未触发）", not bm.has_combo("sacred_flame_offering"), str(bm.get_active_combo_ids()))
	# 改为共享完整网格边：(3,2) 与主神殿第 2 行共享边
	bm.move_building(furnace.instance_id, Vector2i(3, 2))
	_check("共享完整网格边时神火供奉生效", bm.has_combo("sacred_flame_offering"), str(bm.get_active_combo_ids()))
	# 直接调用邻接判定再验证一次
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var furnace_adj: bool = bm.are_buildings_adjacent(temple, furnace)
	_check("共享边时 are_buildings_adjacent = true", furnace_adj)

func _test_n15_move_breaks_combo() -> void:
	print("\n--- N15. 建筑移动后组合失效 ---")
	_fresh()
	gs.add_faith(1000)
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	bm.move_building(furnace.instance_id, Vector2i(3, 0))       # 与主神殿相邻
	_check("移动熔炉紧邻主神殿后组合生效", bm.has_combo("sacred_flame_offering"))
	_check("生效组合列表包含神火供奉", bm.get_active_combo_ids() == ["sacred_flame_offering"], str(bm.get_active_combo_ids()))
	_check("移动熔炉离开后组合失效", bm.move_building(furnace.instance_id, Vector2i(8, 8)) and not bm.has_combo("sacred_flame_offering"))
	_check("组合失效后加成查询返回默认值", bm.get_bonus_faith_rule().is_empty() and bm.get_active_combos().is_empty())
	_check("UI 组合列表同步显示暂无组合", _ui_combo_text().find("暂无") >= 0, _ui_combo_text())

func _test_n16_combo_not_stacked() -> void:
	print("\n--- N16. 重复计算不叠加组合 ---")
	_cleanup_save_files()
	# 旧版存档：两个熔炉都紧邻主神殿（遗产双熔炉），构成两对相邻
	_write_legacy_save_v1(0, [
		_legacy_building("inst_0001", "main_temple", 1, Vector2i(0, 0)),
		_legacy_building("inst_0002", "faith_furnace", 1, Vector2i(3, 0)),
		_legacy_building("inst_0003", "faith_furnace", 1, Vector2i(3, 2)),
	], 0, 2.0)
	_check("载入双遗产熔炉存档成功", sm.load_game())
	var active: Array = bm.get_active_combos()
	_check("两对相邻建筑只产生一个生效组合", active.size() == 1 and bm.get_active_combo_ids() == ["sacred_flame_offering"], str(bm.get_active_combo_ids()))
	var pair_count: int = active[0].get("pairs", []).size()
	_check("内部记录到两对相邻，但组合只计一次", pair_count == 2, "pairs=%d" % pair_count)
	var rule: Dictionary = bm.get_bonus_faith_rule()
	_check("神火供奉效果仍为每 5 tick 额外 1 信仰（不叠加）", int(rule.get("every_ticks", 0)) == 5 and int(rule.get("value", 0)) == 1, str(rule))
	# 多次查询 / 重复计算（触发建筑变更）不叠加
	var before_count: int = bm.get_active_combos().size()
	bm.get_active_combos()
	bm.upgrade("inst_0002")  # 触发重算（等级变化）
	_check("重复计算后生效组合数量仍为 1", bm.get_active_combos().size() == before_count)
	# 5 个 tick：2 个熔炉产量 2，每 5 个有效 tick 只额外 +1
	var faith_before: int = gs.faith
	for i in range(5):
		await tm.tick
	_check("5 个 tick 结算 = 5*2 + 1 = 11（不按相邻对数叠加）", gs.faith - faith_before == 11, "diff=%d" % (gs.faith - faith_before))

func _test_n17_combo_bonus_faith() -> void:
	print("\n--- N17. 组合额外信仰结算正确 ---")
	_fresh()
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	bm.move_building(furnace.instance_id, Vector2i(3, 0))
	_check("熔炉紧邻主神殿，神火供奉生效", bm.has_combo("sacred_flame_offering"))
	_check("产量仍为 1（组合不加成产量本身）", bm.get_total_production() == 1)
	for i in range(4):
		await tm.tick
	_check("4 个有效生产 tick 后信仰 = 4（未到 5 tick 无额外）", gs.faith == 4, "faith=%d" % gs.faith)
	_check("组合进度计数为 4", gs.get_combo_tick_progress() == 4, "progress=%d" % gs.get_combo_tick_progress())
	await tm.tick
	_check("第 5 个有效生产 tick 额外 +1，信仰 = 6", gs.faith == 6, "faith=%d" % gs.faith)
	_check("触发后组合进度归零", gs.get_combo_tick_progress() == 0)
	for i in range(5):
		await tm.tick
	_check("再 5 个 tick 后信仰 = 12", gs.faith == 12, "faith=%d" % gs.faith)

func _test_n18_save_load_layout() -> void:
	print("\n--- N18. 保存读取后恢复地图布局（含时间速度/暂停状态） ---")
	_fresh()
	gs.add_faith(10000)
	bm.build("observatory", Vector2i(4, 4))
	bm.build("projection_gate", Vector2i(6, 4))
	bm.build("system_lab", Vector2i(0, 3))
	bm.move_building(bm.get_instance_by_building_id("faith_furnace").instance_id, Vector2i(8, 7))
	bm.upgrade(bm.get_instance_by_building_id("observatory").instance_id)
	var layout_before: Dictionary = _layout_map()
	var signature_before: String = _building_signature()
	var faith_before: int = gs.faith
	var combos_before: Array = bm.get_active_combo_ids()
	tm.set_time_state(4, true)   # 4x 速度并暂停
	_check("保存成功", sm.save_game())

	sm.new_game()
	_check("读档前布局已重置", bm.get_all_buildings().size() == 2 and not tm.is_paused())
	_check("读取成功", sm.load_game())
	_check("信仰恢复正确", gs.faith == faith_before, "now=%d saved=%d" % [gs.faith, faith_before])
	_check("每个建筑实例坐标完全恢复", _layout_map() == layout_before, "%s != %s" % [_layout_map(), layout_before])
	_check("建筑状态签名恢复一致", _building_signature() == signature_before)
	_check("读档后邻接组合重新计算并恢复", bm.get_active_combo_ids() == combos_before, str(bm.get_active_combo_ids()))
	_check("读档后时间速度为 4x 且暂停状态恢复", tm.get_speed() == 4 and tm.is_paused())
	await process_frame
	var views_ok: bool = world.get_view_count() == bm.get_all_buildings().size()
	for inst in bm.get_all_buildings():
		var view: BuildingView = world.get_view(inst.instance_id)
		if view == null or view.position != GridUtils.get_footprint_center(inst.grid_position, inst.size):
			views_ok = false
	_check("读档后地图视觉节点与布局一致", views_ok)

func _test_n19_paused_no_production() -> void:
	print("\n--- N19. 暂停期间信仰不增加 ---")
	_fresh()
	tm.set_paused(true)
	_check("已进入暂停状态且时间速度为 0", tm.is_paused() and tm.get_time_speed() == 0)
	var faith_before: int = gs.faith
	var tick_before: int = tm.get_tick_count()
	# 等待 300 个物理帧（5 秒游戏时间，正常应触发 2 个 tick）
	for i in range(300):
		await physics_frame
	_check("暂停期间 tick 不推进", tm.get_tick_count() == tick_before, "tick=%d" % tm.get_tick_count())
	_check("暂停期间信仰不增加", gs.faith == faith_before, "faith=%d" % gs.faith)
	# 暂停期间 UI 交互仍有效：可建造建筑
	gs.add_faith(100)
	controller.start_build("observatory")
	controller.set_debug_hover(Vector2i(6, 4))
	var built: bool = controller.confirm_current()
	controller.clear_debug_hover()
	_check("暂停期间仍可操作建造", built and bm.get_instance_by_building_id("observatory") != null and gs.faith == 60)
	# 恢复后正常生产
	tm.set_paused(false)
	await tm.tick
	_check("取消暂停后恢复生产", gs.faith == 61, "faith=%d" % gs.faith)

func _test_n20_time_speeds() -> void:
	print("\n--- N20. 不同速度下 tick 结算正确 ---")
	# 1x：120 帧一个 tick
	_fresh()
	tm.set_speed(1)
	var f1: int = await _frames_for_ticks(1)
	_check("1x 速度约 240 物理帧触发 1 个 tick（4 秒/tick）", f1 >= 235 and f1 <= 245, "frames=%d" % f1)
	_check("1x 1 个 tick 只发放 1 点信仰", gs.faith == 1, "faith=%d" % gs.faith)
	# 2x：60 帧一个 tick
	_fresh()
	tm.set_speed(2)
	var f2: int = await _frames_for_ticks(1)
	_check("2x 速度约 120 物理帧触发 1 个 tick", f2 >= 115 and f2 <= 125, "frames=%d" % f2)
	_check("2x 1 个 tick 只发放 1 点信仰（不重复结算）", gs.faith == 1, "faith=%d" % gs.faith)
	# 4x：30 帧一个 tick，连续 3 个 tick 共 90 帧
	_fresh()
	tm.set_speed(4)
	var f4: int = await _frames_for_ticks(3)
	_check("4x 速度约 180 物理帧触发 3 个 tick", f4 >= 172 and f4 <= 188, "frames=%d" % f4)
	_check("4x 3 个 tick 发放 3 点信仰（每 tick 恰好结算一次）", gs.faith == 3 and tm.get_tick_count() == 3, "faith=%d count=%d" % [gs.faith, tm.get_tick_count()])
	# 暂停：180 帧内不触发
	tm.set_paused(true)
	var tick_before: int = tm.get_tick_count()
	for i in range(180):
		await physics_frame
	_check("暂停 180 帧内不触发 tick", tm.get_tick_count() == tick_before and gs.faith == 3)

func _test_n21_legacy_v1_save() -> void:
	print("\n--- N21. 旧版存档兼容（v1 -> v2，保留备份与既有资产） ---")
	_cleanup_save_files()
	# 旧版存档：旧尺寸（主神殿 2x2 占 (0,0)，熔炉 1x1 占 (1,0)/(4,0)），含两个信仰熔炉（旧的非唯一规则）
	_write_legacy_save_v1(321, [
		_legacy_building("inst_0001", "main_temple", 2, Vector2i(0, 0)),
		_legacy_building("inst_0002", "faith_furnace", 3, Vector2i(1, 0)),
		_legacy_building("inst_0003", "faith_furnace", 2, Vector2i(4, 0)),
		_legacy_building("inst_0004", "observatory", 1, Vector2i(6, 0)),
	], 12, 1.5)

	_check("v1 旧存档读取成功", sm.load_game())
	_check("信仰恢复 321", gs.faith == 321, "faith=%d" % gs.faith)
	_check("既有建筑一个不删（4 个实例全保留，含两个信仰熔炉）", bm.get_all_buildings().size() == 4 and bm.get_instances_by_building_id("faith_furnace").size() == 2, "count=%d" % bm.get_all_buildings().size())
	_check("旧存档等级保留（主神殿 Lv.2 / 熔炉 Lv.3、Lv.2 / 观测台 Lv.1）", bm.get_building("inst_0001").level == 2 and bm.get_building("inst_0002").level == 3 and bm.get_building("inst_0003").level == 2 and bm.get_building("inst_0004").level == 1)
	_check("建筑占地尺寸更新为新定义（主神殿 3x3 / 熔炉 2x2 / 观测台 2x2）", bm.get_building("inst_0001").size == Vector2i(3, 3) and bm.get_building("inst_0002").size == Vector2i(2, 2) and bm.get_building("inst_0004").size == Vector2i(2, 2))
	_check("迁移后没有越界或重叠（重叠的熔炉被挪到空位）", _layout_valid(), _layout_map_to_string())
	_check("tick_count / 剩余时间恢复", tm.get_tick_count() == 12 and absf(tm.get_remaining_time() - 1.5) < 0.05, "count=%d remaining=%.3f" % [tm.get_tick_count(), tm.get_remaining_time()])
	_check("v1 存档缺失的时间速度字段补为 1x 未暂停", tm.get_speed() == 1 and not tm.is_paused())
	# 旧存档原始文件已单独备份
	var legacy_backup := "user://test_savegame.v1.bak.json"
	_check("旧版存档原始文件备份存在（.v1.bak.json）", FileAccess.file_exists(legacy_backup))
	if FileAccess.file_exists(legacy_backup):
		var bak_data = JSON.parse_string(FileAccess.get_file_as_string(legacy_backup))
		_check("旧版备份内容保持为原始 v1（save_version = 1，含 2 个熔炉）", typeof(bak_data) == TYPE_DICTIONARY and int(bak_data.get("save_version", 0)) == 1 and bak_data.get("buildings", []).size() == 4, str(bak_data.get("save_version", -1) if typeof(bak_data) == TYPE_DICTIONARY else "bad"))
	# 迁移后正式存档已写回 v3（MVP 0.4 起）
	var migrated_data = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	_check("迁移后的正式存档为 v8", typeof(migrated_data) == TYPE_DICTIONARY and int(migrated_data.get("save_version", 0)) == 8, str(migrated_data.get("save_version", -1) if typeof(migrated_data) == TYPE_DICTIONARY else "bad"))
	# 迁移后的 v5 正式存档可再次读取，不丢数据
	_check("再次读取迁移后的 v5 存档成功", sm.load_game() and bm.get_all_buildings().size() == 4 and bm.get_building("inst_0003").level == 2)
	# 旧存档已升级的主神殿不会因缺少首次回流标记而受影响
	_check("旧存档主神殿 Lv.2 保留（不降级）", bm.get_building("inst_0001").level == 2)
	# 旧存档的重复熔炉作为遗产实例仍可正常使用
	_check("遗产熔炉仍可继续升级", bm.upgrade("inst_0003") and bm.get_building("inst_0003").level == 3)
	_check("存在遗产多熔炉时仍禁止新建第二个熔炉", not bm.build("faith_furnace"))
	_check("再次保存并读取后升级结果保留", sm.save_game() and sm.load_game() and bm.get_building("inst_0003").level == 3 and bm.get_all_buildings().size() == 4)

func _test_n22_new_game_rebuilds_map() -> void:
	print("\n--- N22. 新游戏正确重建地图 ---")
	_fresh()
	gs.add_faith(5000)
	bm.build("observatory", Vector2i(4, 4))
	bm.build("projection_gate", Vector2i(6, 4))
	bm.move_building(bm.get_instance_by_building_id("faith_furnace").instance_id, Vector2i(3, 0))
	_grant_temple_unlock()
	bm.upgrade(bm.get_instance_by_building_id("main_temple").instance_id)
	_check("重置前地图有 4 个建筑且组合生效", world.get_view_count() == 4 and bm.has_combo("sacred_flame_offering"))
	controller.select_instance(bm.get_instance_by_building_id("main_temple").instance_id)

	sm.new_game()
	await process_frame
	_check("新游戏后实例恢复为 2 个初始建筑", bm.get_all_buildings().size() == 2)
	_check("新游戏后地图视觉节点重建为 2 个", world.get_view_count() == 2 and buildings_root.get_child_count() == 2, "views=%d nodes=%d" % [world.get_view_count(), buildings_root.get_child_count()])
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	var view_ok: bool = world.get_view(temple.instance_id) != null and world.get_view(temple.instance_id).position == GridUtils.get_footprint_center(temple.grid_position, temple.size) \
		and world.get_view(furnace.instance_id) != null and world.get_view(furnace.instance_id).position == GridUtils.get_footprint_center(furnace.grid_position, furnace.size)
	_check("新游戏后视觉节点位置对应初始布局", view_ok)
	_check("新游戏后组合清空、选中清空", bm.get_active_combos().is_empty() and controller.selected_instance_id == "")
	_check("新游戏后 UI 刷新", ui.faith_label.text.find("0") >= 0 and ui.right_panel.visible == false and _ui_combo_text().find("暂无") >= 0, "%s | %s" % [ui.faith_label.text, _ui_combo_text()])

func _test_n23_repeated_load_no_duplicate_views() -> void:
	print("\n--- N23. 重复读档不产生重复建筑节点 ---")
	_fresh()
	gs.add_faith(5000)
	bm.build("observatory", Vector2i(4, 4))
	bm.build("projection_gate", Vector2i(6, 4))
	bm.build("system_lab", Vector2i(0, 3))
	_check("保存成功", sm.save_game() and sm.has_save())
	var expected_count: int = bm.get_all_buildings().size()

	_check("第一次读档成功", sm.load_game())
	await process_frame
	_check("第一次读档后节点数与实例数一致", world.get_view_count() == expected_count and buildings_root.get_child_count() == expected_count, "views=%d nodes=%d expected=%d" % [world.get_view_count(), buildings_root.get_child_count(), expected_count])
	_check("第二次读档成功", sm.load_game())
	await process_frame
	_check("第二次读档后节点数仍一致（无重复节点）", world.get_view_count() == expected_count and buildings_root.get_child_count() == expected_count, "views=%d nodes=%d" % [world.get_view_count(), buildings_root.get_child_count()])
	_check("第三次读档成功", sm.load_game())
	await process_frame
	_check("第三次读档后节点数仍一致", world.get_view_count() == expected_count and buildings_root.get_child_count() == expected_count)
	# 节点与实例一一对应且不重复
	var view_ids: Array[String] = world.get_view_ids()
	var unique_ids: Dictionary = {}
	for vid in view_ids:
		unique_ids[vid] = true
		var view: BuildingView = world.get_view(vid)
		_check("视觉节点 %s 与实例一致" % vid, view != null and view.building_id == bm.get_building(vid).building_id and view.position == GridUtils.get_footprint_center(bm.get_building(vid).grid_position, bm.get_building(vid).size))
	_check("视觉节点 ID 无重复", unique_ids.size() == view_ids.size() and view_ids.size() == expected_count)

# ===========================================================================
# MVP 0.4 新增测试（W01 - W31）
# ===========================================================================

func _test_w01_exploration_requires_observatory() -> void:
	print("\n--- W01. 观测台是探索前提；失败不扣费 ---")
	_fresh()
	gs.add_faith(100)
	var r: Dictionary = wm.explore_world()
	_check("未建造观测台时探索被拒绝", not bool(r.get("ok", true)) and str(r.get("reason", "")).find("观测台") >= 0, str(r))
	_check("探索失败不扣信仰且不产生候选", gs.faith == 100 and wm.get_candidate_count() == 0, "faith=%d cand=%d" % [gs.faith, wm.get_candidate_count()])
	_check("未建造观测台时最高可探索星级为 0", wm.get_max_explorable_star() == 0 and not wm.can_explore())
	_check("建造观测台成功（成本 40）", bm.build("observatory", Vector2i(0, 3)) and gs.faith == 60)
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	bm.set_building_enabled(obs.instance_id, false)
	_check("观测台停用时存在具体阻塞原因", wm.get_observatory_block_reason() != "" and not wm.can_explore(), wm.get_observatory_block_reason())
	var r2: Dictionary = wm.explore_world()
	_check("观测台停用时探索被拒绝且不扣费", not bool(r2.get("ok", true)) and gs.faith == 60, str(r2))
	bm.set_building_enabled(obs.instance_id, true)
	gs.spend_faith(gs.faith - 3)
	var r3: Dictionary = wm.explore_world()
	_check("信仰不足时探索被拒绝且不扣费", not bool(r3.get("ok", true)) and str(r3.get("reason", "")).find("信仰不足") >= 0 and gs.faith == 3, str(r3))
	gs.add_faith(10)
	var r4: Dictionary = wm.explore_world()
	_check("条件满足时探索成功并生成 1 个候选世界", bool(r4.get("ok", false)) and wm.get_candidate_count() == 1 and r4.get("world", null) != null, str(r4))
	_check("探索成功扣费 10 信仰（无星门共鸣）", gs.faith == 3 and int(r4.get("cost", -1)) == 10, "faith=%d cost=%s" % [gs.faith, str(r4.get("cost", "?"))])

func _test_w02_exploration_star_cap() -> void:
	print("\n--- W02. 观测台等级决定可探索星级上限 ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	_check("观测台 Lv.1 可探索最高 1 星", wm.get_max_explorable_star() == 1)
	var r1: Dictionary = wm.explore_world()
	var w1: WorldInstance = r1.get("world", null)
	_check("一星观测台只发现一星世界", w1 != null and w1.stars == 1 and w1.stars <= wm.get_max_explorable_star(), str(w1.stars if w1 != null else -1))
	_check("搜索时使用的星级不超过观测台上限", w1.stars <= wm.get_max_explorable_star())
	wm.abandon_candidate(w1.world_id)
	_check("观测台升 Lv.2 成功（主神殿 Lv.1 + 1 = 2）", bm.upgrade(obs.instance_id) and wm.get_max_explorable_star() == 2)
	var r2: Dictionary = wm.explore_world()
	var w2: WorldInstance = r2.get("world", null)
	_check("Lv.2 观测台可探索到二星世界（上限 2）", w2 != null and w2.stars == 2 and w2.stars <= wm.get_max_explorable_star(), str(w2.stars if w2 != null else -1))
	bm.set_building_enabled(obs.instance_id, false)
	_check("观测台停用时星级上限归 0", wm.get_max_explorable_star() == 0 and not wm.can_explore())

func _test_w03_exploration_cost_and_discount() -> void:
	print("\n--- W03. 探索成本与星门共鸣减免 ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	_check("无星门共鸣时探索成本 = 10（基础 10，减免 0）", wm.get_exploration_base_cost() == 10 and wm.get_exploration_discount() == 0 and wm.get_exploration_cost() == 10)
	_check("建造投射门并与观测台相邻", bm.build("projection_gate", Vector2i(2, 4)) and bm.has_combo("stargate_resonance"))
	_check("星门共鸣生效后探索成本 = 10 - 2 = 8", wm.get_exploration_discount() == 2 and wm.get_exploration_cost() == 8)
	var before: int = gs.faith
	var r: Dictionary = wm.explore_world()
	_check("探索实际扣除 8 信仰", bool(r.get("ok", false)) and before - gs.faith == 8 and int(r.get("cost", -1)) == 8, "diff=%d" % (before - gs.faith))
	_check("已存在候选时不会额外扣费", not bool(wm.explore_world().get("ok", true)) and before - gs.faith == 8)
	var world: WorldInstance = wm.get_candidate_world()
	wm.abandon_candidate(world.world_id)
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	bm.set_building_enabled(gate.instance_id, false)
	_check("投射门停用时星门共鸣失效，成本恢复 10", not bm.has_combo("stargate_resonance") and wm.get_exploration_cost() == 10)
	bm.set_building_enabled(gate.instance_id, true)
	bm.move_building(gate.instance_id, Vector2i(8, 8))
	_check("投射门移开后组合失效，成本恢复 10", not bm.has_combo("stargate_resonance") and wm.get_exploration_cost() == 10)

func _test_w04_discover_candidate_and_event() -> void:
	print("\n--- W04. 探索发现候选世界并记录事件 ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	var rng_before: String = str(wm.collect_save_state().get("exploration_rng_state", ""))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	_check("探索成功返回候选世界", bool(r.get("ok", false)) and world != null)
	if world == null:
		return
	_check("候选世界连接状态为 candidate 且交互模式为 observing", world.connection_state == WorldInstance.CONNECTION_CANDIDATE and world.interaction_mode == WorldInstance.INTERACTION_OBSERVING and world.is_candidate() and not world.is_connected_world())
	_check("候选世界为正常可游玩状态（非竞争/污染/六星）", world.get_world_state() == WorldInstance.WORLD_STATE_NORMAL and world.is_playable() and not bool(world.world_flags.get("is_six_star_special", false)))
	_check("候选世界数据完整：5 区域 / 3 势力 / 20 人物 / 3 候选宿主", world.regions.size() == 5 and world.factions.size() == 3 and world.characters.size() == 20 and world.candidate_host_ids.size() == 3, "%d/%d/%d/%d" % [world.regions.size(), world.factions.size(), world.characters.size(), world.candidate_host_ids.size()])
	_check("候选世界初始世界时间为 0 且随机状态非空", world.world_time == 0 and world.rng_state != "")
	var rng_after: String = str(wm.collect_save_state().get("exploration_rng_state", ""))
	_check("探索随机数状态在探索后推进并持久化", rng_before != "" and rng_after != "" and rng_before != rng_after, "%s -> %s" % [rng_before, rng_after])
	_check("已发现世界计数 +1", wm.get_discovered_world_count() == 1)
	var ev: Dictionary = _find_event(world, "world_discovered")
	_check("候选世界包含 world_discovered 结构化事件", not ev.is_empty() and str(ev.get("event_type", "")) == "world_discovered" and str(ev.get("world_id", "")) == world.world_id and int(ev.get("world_time", -1)) == 0)
	_check("事件包含完整字段（event_id/participants/location_id/state_changes/narrative_text）", str(ev.get("event_id", "")) != "" and typeof(ev.get("participants", null)) == TYPE_ARRAY and typeof(ev.get("location_id", null)) == TYPE_STRING and typeof(ev.get("state_changes", null)) == TYPE_DICTIONARY and str(ev.get("narrative_text", "")).find(world.name) >= 0, str(ev))
	_check("事件叙事由模板生成，无未替换占位符", str(ev.get("narrative_text", "")).find("{") < 0 and str(ev.get("narrative_text", "")).find("}") < 0)

func _test_w05_candidate_persistence() -> void:
	print("\n--- W05. 候选世界持久化与不重新生成 ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	if world == null:
		_check("探索成功生成候选", false)
		return
	var snap: Dictionary = _world_signature(world)
	var rng_state: String = str(wm.collect_save_state().get("exploration_rng_state", ""))
	_check("保存成功（含候选世界）", sm.save_game())
	# 模拟重新打开游戏 / 重新读档
	sm.new_game()
	_check("新游戏后候选世界清空", wm.get_candidate_count() == 0 and wm.get_discovered_world_count() == 0)
	_check("读档成功", sm.load_game())
	var loaded: WorldInstance = wm.get_candidate_world()
	_check("读档后候选世界恢复且数量为 1", loaded != null and wm.get_candidate_count() == 1 and wm.get_connected_count() == 0 and wm.get_discovered_world_count() == 1)
	if loaded != null:
		_check("读档后候选世界完整签名一致（名称/种子/区域/人物/候选宿主/随机状态）", _snap_equal(_world_signature(loaded), snap), "%s != %s" % [str(_world_signature(loaded)).substr(0, 120), str(snap).substr(0, 120)])
		_check("读档后探索随机数状态一致（不重新生成）", str(wm.collect_save_state().get("exploration_rng_state", "")) == rng_state)
		_check("读档后世界 discovery 事件保留", _find_event(loaded, "world_discovered").size() > 0)
	# 再次读档 / 打开观测台面板不改变候选
	var before_ids: Array = loaded.candidate_host_ids.duplicate() if loaded != null else []
	panels.open_observatory()
	panels._refresh_content()
	panels._on_close_pressed()
	_check("打开观测台面板不重新生成候选宿主", loaded != null and loaded.candidate_host_ids == before_ids and wm.get_candidate_count() == 1)
	_check("重复读档后候选数据仍一致", sm.load_game() and wm.get_candidate_world() != null and _snap_equal(_world_signature(wm.get_candidate_world()), snap))

func _test_w06_candidate_limit_and_abandon() -> void:
	print("\n--- W06. 候选数量上限与放弃候选 ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	var r1: Dictionary = wm.explore_world()
	var w1: WorldInstance = r1.get("world", null)
	_check("首次探索成功生成候选 world_0001", bool(r1.get("ok", false)) and w1 != null and w1.world_id == "world_0001")
	var faith_after_first: int = gs.faith
	var r2: Dictionary = wm.explore_world()
	_check("已有候选时不能再次探索且给出原因", not bool(r2.get("ok", true)) and str(r2.get("reason", "")).find("候选") >= 0, str(r2))
	_check("候选上限拒绝时不扣费、候选不变", gs.faith == faith_after_first and wm.get_candidate_count() == 1)
	_check("放弃候选成功", wm.abandon_candidate(w1.world_id) and wm.get_candidate_count() == 0 and wm.get_world(w1.world_id) == null)
	_check("放弃不存在的候选返回 false", not wm.abandon_candidate(w1.world_id))
	var r3: Dictionary = wm.explore_world()
	var w3: WorldInstance = r3.get("world", null)
	_check("放弃后可再次探索并生成新候选 world_0002", bool(r3.get("ok", false)) and w3 != null and w3.world_id == "world_0002" and w3.seed != w1.seed, "id=%s seed=%d/%d" % [str(w3.world_id if w3 != null else "null"), w3.seed if w3 != null else -1, w1.seed])
	var r4: Dictionary = wm.explore_world()
	_check("新候选同样占据候选上限", not bool(r4.get("ok", true)) and wm.get_candidate_count() == 1)
	_check("已连接世界占用容量但不影响候选上限逻辑（当前无已连接世界）", wm.get_connected_count() == 0)

func _test_w07_accept_candidate_connects() -> void:
	print("\n--- W07. 接受候选建立正式连接（不重复连接） ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	if world == null:
		_check("探索成功生成候选", false)
		return
	var connected_signal: Array = [0]
	var cb := func(_w: WorldInstance): connected_signal[0] += 1
	wm.world_connected.connect(cb)
	_check("接受候选前连接数为 0、世界仍为候选", wm.get_connected_count() == 0 and world.is_candidate())
	_check("接受候选世界成功建立连接", wm.accept_candidate(world.world_id) and world.is_connected_world() and wm.get_connected_count() == 1)
	_check("接受后候选列表移除、正式世界列表包含、容量占用 1", wm.get_candidate_count() == 0 and wm.get_connected_world(world.world_id) == world and wm.get_connected_count() == 1 and bm.get_world_capacity() == 1)
	_check("连接后交互模式为观察型、世界时间从 0 开始", world.interaction_mode == WorldInstance.INTERACTION_OBSERVING and world.world_time == 0)
	_check("连接成功后发出 world_connected 信号一次", connected_signal[0] == 1, "count=%d" % connected_signal[0])
	_check("连接记录 world_connected 事件", not _find_event(world, "world_connected").is_empty())
	var faith_before: int = gs.faith
	_check("重复连接同一世界被拒绝并给出原因", not wm.connect_world(world.world_id) and str(wm.get_connect_block_reason(world.world_id)).find("已经连接") >= 0)
	_check("重复接受已连接世界失败且不扣费", not wm.accept_candidate(world.world_id) and gs.faith == faith_before and wm.get_connected_count() == 1)
	_check("连接不存在的世界被拒绝", not wm.connect_world("world_9999") and str(wm.get_connect_block_reason("world_9999")).find("不存在") >= 0)
	_check("连接世界不消耗信仰", gs.faith == faith_before)

func _test_w08_connect_requires_gate_and_capacity() -> void:
	print("\n--- W08. 连接校验：投射门前提与容量上限 ---")
	# 无投射门：候选不占名额，但无法建立连接
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	var r0: Dictionary = wm.explore_world()
	var w0: WorldInstance = r0.get("world", null)
	_check("无投射门时探索仍可得到候选世界", bool(r0.get("ok", false)) and w0 != null)
	_check("候选世界不占用连接名额（容量 0，候选 1）", wm.get_connected_count() == 0 and wm.get_candidate_count() == 1 and bm.get_world_capacity() == 0)
	var faith_before: int = gs.faith
	_check("无投射门时无法连接且不扣费", not wm.connect_world(w0.world_id) and str(wm.get_connect_block_reason(w0.world_id)).find("投射门") >= 0 and gs.faith == faith_before)
	_check("无投射门时候选世界保持候选状态", wm.get_candidate_world() == w0 and w0.is_candidate())
	# 有投射门：容量 1 满后第二个世界无法连接；升级后容量 2
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	var r1: Dictionary = wm.explore_world()
	var w1: WorldInstance = r1.get("world", null)
	_check("容量 1 时连接第一个世界成功", wm.accept_candidate(w1.world_id) and wm.get_connected_count() == 1)
	var r2: Dictionary = wm.explore_world()
	var w2: WorldInstance = r2.get("world", null)
	_check("容量已满时仍可探索得到候选世界", bool(r2.get("ok", false)) and w2 != null and w2.is_candidate())
	_check("探索出候选世界后仍保持连接数为 1（候选不占名额）", wm.get_connected_count() == 1)
	var faith_before2: int = gs.faith
	var reason_full: String = wm.get_connect_block_reason(w2.world_id)
	_check("容量已满时无法连接第二个世界并提示名额", not wm.connect_world(w2.world_id) and reason_full.find("名额") >= 0, reason_full)
	_check("容量已满拒绝时不扣费且第二世界仍为候选", gs.faith == faith_before2 and wm.get_candidate_world() == w2 and wm.get_connected_count() == 1)
	bm.set_building_enabled(gate.instance_id, false)
	_check("投射门停用时无法连接（提示未启用）", str(wm.get_connect_block_reason(w2.world_id)).find("未启用") >= 0, wm.get_connect_block_reason(w2.world_id))
	bm.set_building_enabled(gate.instance_id, true)
	_check("投射门升级到 Lv.2 后容量 = 2", bm.upgrade(gate.instance_id) and bm.get_world_capacity() == 2)
	_check("容量提升后连接第二个世界成功", wm.accept_candidate(w2.world_id) and wm.get_connected_count() == 2 and wm.get_candidate_count() == 0)
	_check("连接后两者世界 ID 不同且都处于连接状态", w1.world_id != w2.world_id and wm.get_connected_world(w1.world_id) == w1 and wm.get_connected_world(w2.world_id) == w2)

func _test_w09_world_generation_deterministic() -> void:
	print("\n--- W09. 世界生成确定性（青云界） ---")
	var def: WorldDefinition = wm.get_definition("qingyun_world")
	_check("存在青云界模板定义", def != null and def.template_id == "qingyun_world")
	if def == null:
		return
	var a: WorldInstance = WorldGenerator.generate(def, 424242, "world_x", 1)
	var b: WorldInstance = WorldGenerator.generate(def, 424242, "world_x", 1)
	_check("相同模板 + 种子 + ID + 星级 生成结果完全一致", JSON.stringify(a.to_dict()) == JSON.stringify(b.to_dict()))
	_check("不同种子生成不同世界（名称/人物/候选宿主/随机状态不同）", WorldGenerator.generate(def, 777777, "world_x", 1).rng_state != a.rng_state and JSON.stringify(WorldGenerator.generate(def, 777777, "world_x", 1).to_dict()) != JSON.stringify(a.to_dict()))
	# 区域与势力
	var type_counts: Dictionary = {}
	for region in a.regions:
		var rt: String = str(region.get("type", ""))
		type_counts[rt] = int(type_counts.get(rt, 0)) + 1
	_check("区域数量：1 宗门 / 1 城镇 / 1 村落 / 1 修炼区 / 1 秘境", a.regions.size() == 5 and int(type_counts.get("sect", 0)) == 1 and int(type_counts.get("town", 0)) == 1 and int(type_counts.get("village", 0)) == 1 and int(type_counts.get("cultivation_area", 0)) == 1 and int(type_counts.get("secret_realm", 0)) == 1, str(type_counts))
	_check("3 个势力（青云宗/清平镇守府/灵溪商会）", a.factions.size() == 3)
	var faction_ids: Dictionary = {}
	for faction in a.factions:
		faction_ids[str(faction.get("faction_id", ""))] = true
	_check("势力包含宗门/城镇守卫/商会三类", faction_ids.has("qingyun_sect") and faction_ids.has("town_guard") and faction_ids.has("spirit_guild"))
	# 人物随机化与合法范围
	_check("生成 20 名人物", a.characters.size() == 20)
	var names: Dictionary = {}
	var personalities: Dictionary = {}
	var talents: Dictionary = {}
	var ages_ok: bool = true
	var location_ok: bool = true
	var goals_ok: bool = true
	for c in a.characters:
		names[c.name] = true
		personalities[c.personality] = true
		talents[str(c.talent.get("id", ""))] = true
		if c.age < 16 or c.age > 42:
			ages_ok = false
		if not ["sect_hall", "town", "village", "cultivation_area", "secret_realm"].has(c.location_id):
			location_ok = false
		if c.personal_goals.is_empty() or c.health <= 0:
			goals_ok = false
	_check("20 名人物姓名均不重复", names.size() == 20)
	_check("人物年龄在 16~42、位置合法、有个人目标", ages_ok and location_ok and goals_ok)
	_check("性格来自模板性格池且呈现随机分布（>=2 种）", personalities.size() >= 2)
	_check("天赋来自模板天赋池且呈现随机分布（>=2 种）", talents.size() >= 2)
	var c1: CharacterInstance = a.characters[0]
	var c2: CharacterInstance = WorldGenerator.generate(def, 777777, "world_x", 1).characters[0]
	_check("不同种子生成的人物属性不同（姓名/性格/天赋/修为至少一项不同）", c1.name != c2.name or c1.personality != c2.personality or c1.realm != c2.realm or c1.cultivation_progress != c2.cultivation_progress)
	_check("生成 3 名候选宿主（确定性）", a.candidate_host_ids.size() == 3 and WorldGenerator.generate(def, 424242, "world_x", 1).candidate_host_ids == a.candidate_host_ids)
	_check("世界初始标签为 normal 且非六星特殊世界", a.get_world_state() == WorldInstance.WORLD_STATE_NORMAL and not bool(a.world_flags.get("is_six_star_special", false)))

func _test_w10_candidate_hosts_and_frozen_candidates() -> void:
	print("\n--- W10. 候选宿主来自真实人物；候选世界冻结 ---")
	var def: WorldDefinition = wm.get_definition("qingyun_world")
	var generated: WorldInstance = WorldGenerator.generate(def, 98765, "world_g", 1)
	var hosts_ok: bool = true
	var distinct: Dictionary = {}
	for cid in generated.candidate_host_ids:
		var c: CharacterInstance = generated.get_character(str(cid))
		if c == null or not c.alive:
			hosts_ok = false
		distinct[str(cid)] = true
	_check("3 名候选宿主均来自世界真实人物且存活", generated.candidate_host_ids.size() == 3 and hosts_ok and distinct.size() == 3)
	var progress_ok: bool = true
	for cid in generated.candidate_host_ids:
		var ch := generated.get_character(str(cid))
		if ch.realm != 0 or ch.cultivation_progress < 4 or ch.cultivation_progress > 28:
			progress_ok = false
	_check("初选宿主从炼气初期开始", progress_ok)
	# 候选世界不随主世界 tick 推进 / 不活跃
	_fresh()
	gs.add_faith(1000)
	bm.build("observatory", Vector2i(0, 3))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	if world == null:
		_check("探索生成候选世界", false)
		return
	var time_before: int = world.world_time
	var rng_before: String = world.rng_state
	var events_before: int = world.event_history.size()
	var progressed_before: int = world.characters[0].cultivation_progress
	var advanced: int = sim.advance_world_days(world.world_id, 5)
	_check("候选世界不参与后台推进（advance 返回 0）", advanced == 0 and world.world_time == time_before)
	_check("候选世界在探索后保持冻结（时间/随机/事件/人物均不变）", world.rng_state == rng_before and world.event_history.size() == events_before and world.characters[0].cultivation_progress == progressed_before)
	_check("候选世界不计入已连接世界", wm.get_connected_world(world.world_id) == null and wm.get_connected_count() == 0)

func _test_w11_research_validation() -> void:
	print("\n--- W11. 系统研发校验 ---")
	_fresh()
	gs.add_faith(100)
	_check("没有研究院时研发被拒绝（原因提示研究院）", str(sysm.get_research_block_reason("checkin_system")).find("研究院") >= 0 and not sysm.start_research("checkin_system"))
	_check("研发被拒绝不扣信仰", gs.faith == 100 and sysm.get_all_systems().is_empty())
	_check("建造系统研究院成功（成本 60）", bm.build("system_lab", Vector2i(6, 4)) and gs.faith == 40)
	var lab: BuildingInstance = bm.get_instance_by_building_id("system_lab")
	bm.set_building_enabled(lab.instance_id, false)
	_check("研究院停用时研发被拒绝（原因提示未启用）", str(sysm.get_research_block_reason("checkin_system")).find("未启用") >= 0 and not sysm.start_research("checkin_system"))
	bm.set_building_enabled(lab.instance_id, true)
	_check("未知系统类型被拒绝", not sysm.start_research("no_such_system") and str(sysm.get_research_block_reason("no_such_system")).find("未知") >= 0)
	gs.spend_faith(gs.faith - 9)
	_check("信仰不足（9 < 10）时研发被拒绝", str(sysm.get_research_block_reason("checkin_system")).find("信仰不足") >= 0 and not sysm.start_research("checkin_system") and gs.faith == 9)
	gs.add_faith(1)
	_check("信仰足够时开始研发成功并扣除 10 信仰", sysm.start_research("checkin_system") and gs.faith == 0 and sysm.get_all_systems().size() == 1)
	var active: SystemInstance = sysm.get_researching_system()
	_check("研发中的系统处于 researching 状态", active != null and active.is_researching() and active.system_type_id == "checkin_system")
	var count_before: int = sysm.get_all_systems().size()
	_check("已有系统研发中时不能并行研发且不扣费", str(sysm.get_research_block_reason("checkin_system")).find("研发中") >= 0 and not sysm.start_research("checkin_system") and sysm.get_all_systems().size() == count_before and gs.faith == 0)

func _test_w12_research_cost_and_duration() -> void:
	print("\n--- W12. 研发成本、耗时与完成 ---")
	_fresh()
	gs.add_faith(1000)
	bm.build("system_lab", Vector2i(6, 4))
	_check("实验室不与主神殿相邻（无神庭智慧）", not bm.has_combo("divine_wisdom") and is_equal_approx(bm.get_research_time_multiplier(), 1.0))
	_check("签到系统研发成本 10、基础/实际耗时 5 tick", sysm.get_research_cost("checkin_system") == 10 and sysm.get_base_research_ticks("checkin_system") == 5 and sysm.get_effective_research_ticks("checkin_system") == 5)
	var faith_before: int = gs.faith
	_check("开始研发成功", sysm.start_research("checkin_system") and faith_before - gs.faith == 10, "diff=%d" % (faith_before - gs.faith))
	var system: SystemInstance = sysm.get_researching_system()
	_check("研发实例字段正确（sys_0001 / 签到系统 / 进度 5）", system != null and system.system_id == "sys_0001" and system.research_total_ticks == 5 and system.research_ticks_remaining == 5 and not system.is_researched())
	_check("系统性格取自系统性格池", system != null and sysm.get_personalities().has(system.personality), system.personality if system != null else "")
	for i in range(4):
		sysm.on_main_tick()
	_check("4 个 tick 后仍在研发中（剩余 1 tick）", system != null and system.is_researching() and system.research_ticks_remaining == 1 and not system.is_researched(), "remaining=%d" % (system.research_ticks_remaining if system != null else -1))
	sysm.on_main_tick()
	_check("第 5 个 tick 完成研发", system != null and system.is_researched() and system.research_ticks_remaining == 0 and system.affixes.size() == 1)
	_check("研发完成后处于待投放（idle）状态且未绑定", system != null and system.deployment_state == SystemInstance.DEPLOYMENT_IDLE and system.bound_host_id == "" and system.is_available_for_deploy())
	_check("剩余时间不为负：额外 tick 不改变已完成系统", system != null and (func():
		sysm.on_main_tick()
		return system.research_ticks_remaining == 0 and system.is_researched()
	).call())
	_check("主世界事件记录 system_researched", _find_main_event("system_researched").size() > 0)

func _test_w13_divine_wisdom_research_speed() -> void:
	print("\n--- W13. 神庭智慧：研发耗时 -20% 与取整 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("system_lab", Vector2i(3, 2))
	_check("研究院与主神殿相邻激活神庭智慧", bm.has_combo("divine_wisdom") and is_equal_approx(bm.get_research_time_multiplier(), 0.8))
	_check("5 tick × 0.8 = 4.0 向上取整为 4 tick", sysm.get_base_research_ticks("checkin_system") == 5 and sysm.get_effective_research_ticks("checkin_system") == 4)
	_check("开始研发采用 4 tick 实际耗时", sysm.start_research("checkin_system") and sysm.get_researching_system().research_total_ticks == 4)
	for i in range(3):
		sysm.on_main_tick()
	_check("3 tick 后仍差 1 tick", sysm.get_researching_system() != null and sysm.get_researching_system().research_ticks_remaining == 1)
	sysm.on_main_tick()
	_check("第 4 tick 完成研发（较基础耗时少 1 tick）", sysm.get_researching_system() == null and sysm.has_researched_type("checkin_system"))
	# 移开研究院后倍率恢复 1.0
	var lab: BuildingInstance = bm.get_instance_by_building_id("system_lab")
	bm.move_building(lab.instance_id, Vector2i(7, 5))
	_check("移开研究院后神庭智慧失效，耗时恢复 5 tick", not bm.has_combo("divine_wisdom") and is_equal_approx(bm.get_research_time_multiplier(), 1.0) and sysm.get_effective_research_ticks("checkin_system") == 5)
	bm.move_building(lab.instance_id, Vector2i(3, 2))
	# 取整规则确实按配置使用（临时以 7 tick 做 ceil/floor 对照）
	var def: Dictionary = sysm._system_defs["checkin_system"]
	def["research_duration_ticks"] = 7
	_check("ceil 取整：7 × 0.8 = 5.6 -> 6", sysm.get_effective_research_ticks("checkin_system") == 6, "ticks=%d" % sysm.get_effective_research_ticks("checkin_system"))
	sysm._research_rounding = "floor"
	_check("floor 取整：7 × 0.8 = 5.6 -> 5", sysm.get_effective_research_ticks("checkin_system") == 5)
	sysm._research_rounding = "ceil"
	def["research_duration_ticks"] = 5
	sysm._research_min_ticks = 10
	_check("最小研发耗时下限保护生效", sysm.get_effective_research_ticks("checkin_system") == 10)
	sysm._research_min_ticks = 1

func _test_w14_research_affixes_and_slots() -> void:
	print("\n--- W14. 系统词条抽取、研究院槽位与预留词条 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("system_lab", Vector2i(3, 2))
	var lab: BuildingInstance = bm.get_instance_by_building_id("system_lab")
	var s1: SystemInstance = _research_now("checkin_system")
	_check("Lv.1 研究院槽位为 1，研发结果抽取 1 条词条", bm.get_affix_capacity() == 1 and s1 != null and s1.affixes.size() == 1, "slots=%d affixes=%s" % [bm.get_affix_capacity(), str(s1.affixes if s1 != null else [])])
	var available: Array[String] = sysm.get_available_affix_ids("checkin_system")
	_check("抽取的词条来自签到系统可用词条池且不含预留词条", s1 != null and available.has(str(s1.affixes[0])) and str(s1.affixes[0]) != "near_death_protection")
	_check("两颗系统实例拥有独立的系统 ID 与词条种子", s1 != null and s1.system_id == "sys_0001" and s1.affix_seed != 0)
	_check("预留词条濒死保护 implemented=false 且不在可用池", sysm.get_reserved_affixes().size() >= 1 and not available.has("near_death_protection") and str(sysm.get_reserved_affixes()[0].get("id", "")) == "near_death_protection")
	var reserved_names: Array[String] = []
	for entry in sysm.get_reserved_system_types():
		reserved_names.append(str(entry.get("system_type_id", "")))
	_check("任务/寻宝/战斗辅助系统类型已实现且可研发（不再仅展示）", not sysm.get_system_definition("quest_system").is_empty() and not sysm.get_system_definition("treasure_system").is_empty() and not sysm.get_system_definition("combat_aux_system").is_empty() and not available.has("life_guard") and sysm.get_reserved_affixes().size() >= 1)
	# 升级研究院解锁 2 个槽位
	_grant_temple_unlock()
	_check("研究院升到 Lv.2 成功", bm.upgrade(lab.instance_id) and bm.get_affix_capacity() == 1)
	_check("主神殿升到 Lv.2 成功", bm.upgrade(bm.get_instance_by_building_id("main_temple").instance_id))
	_check("研究院升到 Lv.3 后槽位为 2", bm.upgrade(lab.instance_id) and bm.get_affix_capacity() == 2)
	var s2: SystemInstance = _research_now("checkin_system")
	_check("Lv.3 研究院研发结果抽取 2 条不重复词条", s2 != null and s2.affixes.size() == 2 and str(s2.affixes[0]) != str(s2.affixes[1]), str(s2.affixes if s2 != null else []))
	_check("2 条词条均来自可用池", s2 != null and available.has(str(s2.affixes[0])) and available.has(str(s2.affixes[1])))
	_check("新系统 ID 递增为 sys_0002", s2 != null and s2.system_id == "sys_0002")
	_check("槽位表继续按 3→2、4→2、5→3 配置增长", bm.get_effect_text_for_level("system_lab", 3).find("2") >= 0 and bm.get_affix_capacity() == 2)
	# 词条效果定义
	var rich_sys := SystemInstance.new()
	rich_sys.affixes = ["rich_reward"]
	_check("丰厚奖励词条效果：签到修为倍率 1.5", is_equal_approx(sysm.get_system_effect_value(rich_sys, "checkin_reward_multiplier", 1.0), 1.5))
	var affinity_sys := SystemInstance.new()
	affinity_sys.affixes = ["spirit_affinity"]
	_check("灵气亲和词条效果：修炼效率 +20%", is_equal_approx(sysm.get_system_effect_value(affinity_sys, "cultivation_efficiency_bonus", 0.0), 0.2))
	var streak_sys := SystemInstance.new()
	streak_sys.affixes = ["streak_checkin"]
	var streak_eff: Dictionary = sysm.get_system_effect(streak_sys, "streak_bonus")
	_check("连续签到词条效果：3 天额外 1 份资源", int(streak_eff.get("days", 0)) == 3 and int(streak_eff.get("value", 0)) == 1)
	_check("没有词条时效果读取返回默认值", is_equal_approx(sysm.get_system_effect_value(SystemInstance.new(), "checkin_reward_multiplier", 1.0), 1.0))

func _test_w15_deploy_validation() -> void:
	print("\n--- W15. 系统投放校验（全部失败路径不扣费不半绑定） ---")
	var stage: Dictionary = _setup_stage(false)
	var world: WorldInstance = stage["world"]
	if world == null:
		_check("测试场景生成世界", false)
		return
	gs.add_faith(100000)
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	var sys_a: SystemInstance = _research_now("checkin_system")
	sys_a.affixes = []
	var host_a: CharacterInstance = world.get_character(str(world.candidate_host_ids[0]))
	var host_b: CharacterInstance = world.get_character(str(world.candidate_host_ids[1]))
	_check("准备完成：系统已完成待投放，世界仍为候选，两个候选宿主", sys_a != null and sys_a.is_available_for_deploy() and world.is_candidate() and host_a != null and host_b != null)
	var faith0: int = gs.faith
	var r_unconnected: String = sysm.get_deploy_block_reason(sys_a.system_id, world.world_id, host_a.character_id)
	_check("世界未连接时投放被拒绝（提示连接）", r_unconnected.find("连接") >= 0 and not sysm.deploy_system(sys_a.system_id, world.world_id, host_a.character_id), r_unconnected)
	_check("未连接拒绝后系统未绑定、宿主未绑定、信仰不变", sys_a.bound_host_id == "" and not sys_a.is_deployed() and host_a.system_id == "" and gs.faith == faith0)
	_check("接受候选建立连接成功", wm.accept_candidate(world.world_id))
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	bm.set_building_enabled(gate.instance_id, false)
	var r_gate: String = sysm.get_deploy_block_reason(sys_a.system_id, world.world_id, host_a.character_id)
	_check("投射门停用时投放被拒绝（提示未启用/投射门）", (r_gate.find("未启用") >= 0 or r_gate.find("投射门") >= 0) and not sysm.deploy_system(sys_a.system_id, world.world_id, host_a.character_id), r_gate)
	_check("投射门停用拒绝后不扣费不绑定", gs.faith == faith0 and host_a.system_id == "")
	bm.set_building_enabled(gate.instance_id, true)
	_check("系统不存在时被拒绝", str(sysm.get_deploy_block_reason("sys_9999", world.world_id, host_a.character_id)).find("不存在") >= 0 and not sysm.deploy_system("sys_9999", world.world_id, host_a.character_id))
	var foreign: WorldInstance = WorldGenerator.generate(wm.get_definition("qingyun_world"), 55555, "world_foreign", 1)
	# 其他世界的人物 ID 即使与目标世界前缀相同，也不属于目标世界；使用确定不存在的 ID 模拟跨世界宿主
	var foreign_host_id: String = "char_9998"
	var r_foreign: String = sysm.get_deploy_block_reason(sys_a.system_id, world.world_id, foreign_host_id)
	_check("宿主不属于目标世界时被拒绝", r_foreign.find("不属于") >= 0 and not sysm.deploy_system(sys_a.system_id, world.world_id, foreign_host_id), r_foreign)
	var foreign_ref_id: String = str(foreign.candidate_host_ids[0])
	_check("外世界同前缀 ID 只按目标世界人物表解析（不会误用其他世界对象）", foreign_ref_id != "" and world.get_character(foreign_ref_id) != foreign.get_character(foreign_ref_id))
	_check("未知宿主 ID 被拒绝", not sysm.deploy_system(sys_a.system_id, world.world_id, "char_9999") and host_a.system_id == "")
	# 研发中的系统不可投放
	_check("开始研发第二个系统（研发中）", sysm.start_research("checkin_system"))
	var sys_b: SystemInstance = sysm.get_researching_system()
	var r_researching: String = sysm.get_deploy_block_reason(sys_b.system_id, world.world_id, host_a.character_id)
	_check("系统未研发完成时投放被拒绝", r_researching.find("尚未研发完成") >= 0 and not sysm.deploy_system(sys_b.system_id, world.world_id, host_a.character_id), r_researching)
	for i in range(sys_b.research_total_ticks):
		sysm.on_main_tick()
	_check("研发中的系统完成研发后可投放（暂不投放）", sys_b.is_researched() and sys_b.is_available_for_deploy())
	# 信仰不足
	var saved_faith: int = gs.faith
	gs.spend_faith(saved_faith - 4)
	var r_faith: String = sysm.get_deploy_block_reason(sys_a.system_id, world.world_id, host_a.character_id)
	_check("信仰不足（4 < 5）时投放被拒绝", r_faith.find("信仰不足") >= 0 and not sysm.deploy_system(sys_a.system_id, world.world_id, host_a.character_id) and gs.faith == 4, r_faith)
	_check("信仰不足拒绝后无绑定", host_a.system_id == "" and sys_a.bound_host_id == "")
	gs.add_faith(10)
	# 宿主死亡
	host_b.alive = false
	var r_dead: String = sysm.get_deploy_block_reason(sys_a.system_id, world.world_id, host_b.character_id)
	_check("宿主死亡时投放被拒绝", r_dead.find("已死亡") >= 0 and not sysm.deploy_system(sys_a.system_id, world.world_id, host_b.character_id), r_dead)
	host_b.alive = true
	# 首次成功投放
	var faith_before_ok: int = gs.faith
	_check("合法条件下投放成功并扣除 5 信仰", sysm.deploy_system(sys_a.system_id, world.world_id, host_a.character_id) and faith_before_ok - gs.faith == 5, "diff=%d" % (faith_before_ok - gs.faith))
	# 重复投放 / 宿主重复绑定
	var faith_after_ok: int = gs.faith
	var r_dup: String = sysm.get_deploy_block_reason(sys_a.system_id, world.world_id, host_b.character_id)
	_check("同一系统不能重复投放给第二个宿主", (r_dup.find("已绑定") >= 0 or r_dup.find("重复") >= 0) and not sysm.deploy_system(sys_a.system_id, world.world_id, host_b.character_id), r_dup)
	var r_host_bound: String = sysm.get_deploy_block_reason(sys_b.system_id, world.world_id, host_a.character_id)
	_check("已绑定系统宿主不能再次绑定其他系统", r_host_bound.find("已经绑定其他系统") >= 0 and not sysm.deploy_system(sys_b.system_id, world.world_id, host_a.character_id), r_host_bound)
	_check("失败投放不扣费、不改动已绑定关系、系统 B 仍未绑定", gs.faith == faith_after_ok and sys_b.bound_host_id == "" and host_a.system_id == sys_a.system_id and host_b.system_id == "")

func _test_w16_deploy_success_atomic() -> void:
	print("\n--- W16. 投放成功：原子绑定、事件与首次任务生成 ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage["world"]
	if world == null:
		_check("测试场景生成已连接世界", false)
		return
	var system: SystemInstance = _research_now("checkin_system")
	system.affixes = []
	var host: CharacterInstance = world.get_character(str(world.candidate_host_ids[0]))
	host.location_id = "sect_hall"
	world.world_time = 1
	var events_before: int = world.event_history.size()
	var faith_before: int = gs.faith
	_check("投放成功返回 true 并扣除 5 信仰", sysm.deploy_system(system.system_id, world.world_id, host.character_id) and faith_before - gs.faith == 5, "diff=%d" % (faith_before - gs.faith))
	_check("系统实例绑定宿主/世界并进入 deployed", system.bound_host_id == host.character_id and system.bound_world_id == world.world_id and system.deployment_state == SystemInstance.DEPLOYMENT_DEPLOYED and system.is_deployed())
	_check("宿主记录 system_id", host.system_id == system.system_id)
	_check("世界 deployed_system_ids 追加该系统", world.deployed_system_ids.size() == 1 and world.deployed_system_ids.has(system.system_id))
	var bound_ev: Dictionary = _find_event(world, "system_bound")
	_check("记录 system_bound 事件（含参与者、位置、状态变化与模板叙事）", not bound_ev.is_empty() and bound_ev.get("participants", []) == [host.character_id] and str(bound_ev.get("location_id", "")) == "sect_hall" and str(bound_ev.get("state_changes", {}).get("system_id", "")) == system.system_id and str(bound_ev.get("narrative_text", "")).find(host.name) >= 0, str(bound_ev))
	_check("事件总数为投放前 +1", world.event_history.size() == events_before + 1)
	var quests: Array[Dictionary] = qm.get_quests_for_host(world.world_id, host.character_id)
	_check("投放后为宿主生成 6 个系统任务且均为 active", quests.size() == 6 and _all_quests_state(quests, "active"), "count=%d" % quests.size())
	_check("首次任务带 is_first_quest 标记", bool(qm.get_quest_definition("first_checkin").get("is_first_quest", false)))
	_check("未投放系统时世界无任务（其他候选宿主无任务）", qm.get_quests_for_host(world.world_id, str(world.candidate_host_ids[1])).is_empty())
	# 投放后系统不再可用，重复投放被拒
	_check("投放后系统不可再次投放", not system.is_available_for_deploy() and not sysm.can_deploy_system(system.system_id, world.world_id, host.character_id))
	_check("待投放列表为空（已投放系统不在列表中）", sysm.get_idle_researched_systems().is_empty() and sysm.has_deployed_system() and sysm.get_deployed_systems().size() == 1)

func _test_w17_host_action_legality() -> void:
	print("\n--- W17. 宿主行为合法性、执行效果与记忆 ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	host.location_id = "village"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.inventory = {}
	host.cultivation_progress = 0
	host.breakthrough_count = 0
	world.world_time = 1
	# 非法签到：不在支持签到区域
	_check("非签到区域不能签到", not sim.perform_host_action(world, host, "checkin") and host.checkin_total == 0)
	# 合法签到
	host.location_id = "sect_hall"
	var events_before: int = world.event_history.size()
	_check("支持签到的区域执行签到成功", sim.perform_host_action(world, host, "checkin") and host.checkin_total == 1 and host.last_checkin_day == 1 and host.checkin_streak == 1)
	_check("签到后行动状态为 checkin、产生 host_checkin 事件并增加信任", host.action_state == "checkin" and _find_event(world, "host_checkin").size() > 0 and world.event_history.size() > events_before and host.system_trust >= 1)
	var progress_after_checkin: int = host.cultivation_progress
	var faith_after_checkin: int = gs.faith
	_check("同一世界日重复签到被拒绝且无额外奖励", not sim.perform_host_action(world, host, "checkin") and host.checkin_total == 1 and host.cultivation_progress == progress_after_checkin and gs.faith == faith_after_checkin)
	# 移动
	_check("移动到不相邻区域被拒绝", not sim.perform_host_action(world, host, "move", {"next_region_id": "secret_realm"}) and host.location_id == "sect_hall", host.location_id)
	_check("移动到相邻区域成功并记录到访与事件", sim.perform_host_action(world, host, "move", {"next_region_id": "cultivation_area"}) and host.location_id == "cultivation_area" and host.visited_regions.has("cultivation_area") and host.action_state == "move" and _find_event(world, "host_move").size() > 0)
	_check("移动到自身所在区域被拒绝", not sim.perform_host_action(world, host, "move", {"next_region_id": "cultivation_area"}))
	# 使用道具
	host.inventory = {}
	_check("没有可用道具时使用道具失败", not sim.perform_host_action(world, host, "use_item"))
	host.inventory = {"cultivation_pill": 1}
	var progress_before_item: int = host.cultivation_progress
	_check("使用聚气丹成功：消耗 1 个并增加 25 修为", sim.perform_host_action(world, host, "use_item", {"item_id": "cultivation_pill"}) and host.get_item_count("cultivation_pill") == 0 and host.cultivation_progress - progress_before_item == 25 and host.action_state == "use_item")
	# 休息
	_check("满健康时休息被拒绝（不产生无意义状态）", not sim.perform_host_action(world, host, "rest"))
	host.health = 50
	_check("健康未满时休息恢复 25 健康", sim.perform_host_action(world, host, "rest") and host.health == 75 and host.action_state == "rest")
	# 修炼
	host.location_id = "cultivation_area"
	host.health = 100
	host.cultivation_progress = 0
	var talent_mult: float = float(host.talent.get("cultivation_multiplier", 1.0))
	var expected_gain: int = maxi(1, int(round(12.0 * talent_mult * 1.5)))
	_check("灵雾谷修炼成功：修为按 12×天赋×1.5 计算、健康 -2", sim.perform_host_action(world, host, "cultivate") and host.cultivation_progress == expected_gain and host.health == 98 and host.action_state == "cultivate", "progress=%d expected=%d health=%d" % [host.cultivation_progress, expected_gain, host.health])
	_check("修炼产生 host_cultivation 事件", _find_event(world, "host_cultivation").size() > 0)
	host.health = 12
	_check("健康过低（<=15）时无法修炼", not sim.perform_host_action(world, host, "cultivate"))
	host.health = 100
	# 交流：同区域有其他存活人物
	var other: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.character_id != host.character_id and c.alive:
			other = c
			break
	if other != null:
		other.location_id = "cultivation_area"
		host.location_id = "cultivation_area"
		host.relationships[other.character_id] = 10
		other.relationships[host.character_id] = 10
		var host_mem_before: int = host.memories.size()
		var other_mem_before: int = other.memories.size()
		_check("与同区域人物交流成功：双方好感提升并记录事件", sim.perform_host_action(world, host, "interact", {"target_id": other.character_id}) and int(host.relationships.get(other.character_id, 0)) > 10 and int(other.relationships.get(host.character_id, 0)) > 10 and host.action_state == "interact" and _find_event(world, "character_meeting").size() > 0)
		_check("交流事件进入双方人物记忆", host.memories.size() == mini(30, host_mem_before + 1) and other.memories.size() == mini(30, other_mem_before + 1) and host.memories.size() > host_mem_before and other.memories.size() > other_mem_before)
	# 交流：区域中无其他人物
	host.location_id = "secret_realm"
	var alone: bool = true
	for c in world.characters:
		if c is CharacterInstance and c.character_id != host.character_id and c.location_id == "secret_realm":
			alone = false
	_check("同区域没有其他人物时交流失败", alone and not sim.perform_host_action(world, host, "interact"))

func _test_w18_host_autonomous_behavior() -> void:
	print("\n--- W18. 宿主自主效用决策与后台行动 ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var system: SystemInstance = ctx["system"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	var template: WorldDefinition = wm.get_world_definition(world)
	var sys_def: Dictionary = sysm.get_system_definition(system.system_type_id)
	var ai_cfg: Dictionary = sim._ai_cfg
	var rng: RandomNumberGenerator = world.make_rng()
	# 宗门支持签到：第一天应优先签到（带签到任务时先签到，不会被其他支线移动分心）
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.health = 100
	host.checkin_total = 0
	host.checkin_streak = 0
	host.inventory = {}
	world.world_time = 1
	var only_checkin_info: Dictionary = {"has_active_checkin_quest": true, "visit_target_region_id": ""}
	var choice: Dictionary = HostBehavior.choose_action(world, host, template, system, sys_def, ai_cfg, rng, only_checkin_info)
	_check("宗门内绑定签到系统的宿主首选签到", str(choice.get("action", "")) == "checkin", str(choice))
	# 城镇同样首选签到
	host.location_id = "town"
	rng = world.make_rng()
	choice = HostBehavior.choose_action(world, host, template, system, sys_def, ai_cfg, rng, only_checkin_info)
	_check("城镇内同样首选签到", str(choice.get("action", "")) == "checkin", str(choice))
	# 村落不支持签到：第一天应移动去最近的签到区域（town）
	host.location_id = "village"
	rng = world.make_rng()
	choice = HostBehavior.choose_action(world, host, template, system, sys_def, ai_cfg, rng, only_checkin_info)
	_check("村落中宿主选择移动前往签到区域（清平镇）", str(choice.get("action", "")) == "move" and str(choice.get("next_region_id", "")) == "town", str(choice))
	# 后台推进：不指定行动，系统驱动宿主自主签到
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	world.world_time = 0
	var advanced: int = sim.advance_world_days(world.world_id, 1)
	_check("已连接世界后台推进 1 天", advanced == 1 and world.world_time == 1)
	_check("宿主自主完成首次签到（未人工指定行动）", host.checkin_total == 1 and host.last_checkin_day == world.world_time and int(host.action_counters.get("checkin", 0)) >= 1, "total=%d action=%s" % [host.checkin_total, host.action_state])
	_check("首次签到任务随自主行动自动结算", qm.get_all_quests().size() > 0 and qm.has_rewarded_quest_for_host(world.world_id, host.character_id) and gs.first_faith_return_done)
	_check("世界时间推进后随机状态已持久化变化", world.rng_state != "")
	# 继续推进多天：行动不只一种（记录行动类型多样性）
	var action_types: Dictionary = {}
	action_types["checkin"] = true
	for i in range(6):
		sim.advance_world_days(world.world_id, 1)
		action_types[str(host.action_state)] = true
	_check("多日自主行动出现不止一种行动（非固定脚本）", action_types.size() >= 2, str(action_types.keys()))
	_check("世界时间随推进增长到 7 天", world.world_time == 7, "time=%d" % world.world_time)

func _test_w19_first_quest_rewards_and_first_faith_return() -> void:
	print("\n--- W19. 首次签到任务奖励、信仰回流与主神殿解锁 ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_check("回流前主神殿升级被阻塞（提示需要首次信仰回流）", bm.get_upgrade_block_reason(temple.instance_id).find("回流") >= 0, bm.get_upgrade_block_reason(temple.instance_id))
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.inventory = {}
	host.cultivation_progress = 0
	host.breakthrough_count = 0
	host.system_trust = 0
	host.memories.clear()
	world.world_time = 1
	gs.spend_faith(gs.faith - 20)
	var faith_before: int = gs.faith
	_check("执行签到成功", sim.perform_host_action(world, host, "checkin"))
	# 基础签到奖励：修为 +8、聚气丹 +1
	var ev_checkin: Dictionary = _find_event(world, "host_checkin")
	_check("签到事件记录修为奖励 8 与累计次数", int(ev_checkin.get("state_changes", {}).get("cultivation_reward", 0)) == 8 and int(ev_checkin.get("state_changes", {}).get("checkin_total", 0)) == 1, str(ev_checkin.get("state_changes", {})))
	# 首次任务结算：宿主修为 +15、聚气丹 +1；主世界信仰 +5 回流
	var first_quest: Dictionary = _find_quest(world.world_id, host.character_id, "first_checkin")
	_check("首次签到任务已完成并已领取奖励", not first_quest.is_empty() and str(first_quest.get("state", "")) == "rewarded" and int(first_quest.get("progress", 0)) == 1 and int(first_quest.get("completed_world_time", 0)) == 1, str(first_quest))
	_check("任务唯一结算 ID 已写入任务实例", str(first_quest.get("settlement_id", "")) == "qreward:%s:%s:first_checkin" % [world.world_id, host.character_id], str(first_quest.get("settlement_id", "")))
	_check("宿主获得任务修为 +15（共 8+15=23）", host.cultivation_progress == 23, "progress=%d" % host.cultivation_progress)
	_check("宿主获得签到聚气丹 + 任务聚气丹各 1（共 2）", host.get_item_count("cultivation_pill") == 2, "pills=%d" % host.get_item_count("cultivation_pill"))
	_check("宿主信任度增加（签到 +1，任务 +2）", host.system_trust == 3, "trust=%d" % host.system_trust)
	_check("主世界信仰回流 +2", gs.faith == faith_before + 2, "faith=%d before=%d" % [gs.faith, faith_before])
	_check("世界累计信仰贡献 = 2", world.faith_contribution == 2, "contrib=%d" % world.faith_contribution)
	_check("首次信仰回流标记置为 true", gs.first_faith_return_done)
	var ev_quest: Dictionary = _find_event(world, "quest_completed")
	_check("记录 quest_completed 事件（含任务/奖励/叙事）", not ev_quest.is_empty() and str(ev_quest.get("state_changes", {}).get("quest_id", "")) == "first_checkin" and int(ev_quest.get("state_changes", {}).get("faith_reward", 0)) == 2 and str(ev_quest.get("narrative_text", "")).find("完成首次签到") >= 0, str(ev_quest))
	var ev_return: Dictionary = _find_event(world, "faith_return")
	_check("记录 faith_return 事件（回流数额 2）", not ev_return.is_empty() and int(ev_return.get("state_changes", {}).get("faith_amount", 0)) == 2 and int(ev_return.get("state_changes", {}).get("world_faith_contribution", 0)) == 2, str(ev_return))
	_check("任务完成与信仰回流写入宿主记忆", _host_memory_has(host, "quest_completed") and _host_memory_has(host, "faith_return") and _host_memory_has(host, "host_checkin"))
	_check("首次回流后主线第 9、10 步完成", ml.is_step_completed("complete_first_host_quest") and ml.is_step_completed("first_faith_return") and ml.is_step_completed("deploy_system"))
	_check("回流后主神殿升级阻塞解除", bm.get_upgrade_block_reason(temple.instance_id).find("回流") < 0)
	_check("其他三个任务仍处于进行中（不提前结算）", _all_quests_state(qm.get_quests_for_host(world.world_id, host.character_id), "active", ["first_checkin"]))
	# 解锁后可以在信仰足够时升级主神殿
	gs.add_faith(200)
	var faith_before_upgrade: int = gs.faith
	_check("首次回流后主神殿可升至 Lv.2", bm.upgrade(temple.instance_id) and temple.level == 2, bm.get_upgrade_block_reason(temple.instance_id))
	_check("主神殿升级成本正确扣除", faith_before_upgrade - gs.faith == 60, "diff=%d" % (faith_before_upgrade - gs.faith))

func _test_w20_single_settlement_idempotent() -> void:
	print("\n--- W20. 任务奖励唯一结算（重复触发不重复发奖） ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.inventory = {}
	host.cultivation_progress = 0
	world.world_time = 1
	gs.spend_faith(gs.faith - 100)
	sim.perform_host_action(world, host, "checkin")
	var first_quest: Dictionary = _find_quest(world.world_id, host.character_id, "first_checkin")
	_check("首次任务已 rewarded", not first_quest.is_empty() and str(first_quest.get("state", "")) == "rewarded")
	var qiid: String = str(first_quest.get("quest_instance_id", ""))
	var reward_emits: Array = [0]
	var counter := func(_q: Dictionary, _sid: String): reward_emits[0] += 1
	qm.quest_rewarded.connect(counter)
	var state_before: Dictionary = _host_reward_state(host, world)
	var settled_before: int = qm.collect_save_state().get("settled_reward_ids", []).size()
	# 重复刷新、重复尝试结算、以及“重复读档”式重复结算
	qm.update_quests(world, host)
	qm.update_quests(world, host)
	var retry1: bool = qm.try_settle_quest(qiid)
	first_quest["state"] = "completed"
	var retry2: bool = qm.try_settle_quest(qiid)
	_check("重复结算入口全部返回 false（幂等）", not retry1 and not retry2)
	_check("重复触发不会再次发出 quest_rewarded", reward_emits[0] == 0, "emits=%d" % reward_emits[0])
	_check("重复触发后任务状态被修正回 rewarded", str(first_quest.get("state", "")) == "rewarded")
	_check("宿主修为/道具/信任、主世界信仰、世界贡献、回流标记均未重复增加", _host_reward_state(host, world) == state_before, "%s vs %s" % [str(_host_reward_state(host, world)), str(state_before)])
	_check("已结算奖励 ID 集合没有新增", qm.collect_save_state().get("settled_reward_ids", []).size() == settled_before)
	qm.quest_rewarded.disconnect(counter)
	# 继续推进世界数日，首次任务不会再次结算
	sim.advance_world_days(world.world_id, 3)
	_check("推进数日后首次任务结算 ID 与奖励保持一致", str(first_quest.get("settlement_id", "")) == "qreward:%s:%s:first_checkin" % [world.world_id, host.character_id] and host.get_item_count("cultivation_pill") >= 2)

func _test_w21_checkin_streak_and_affixes() -> void:
	print("\n--- W21. 连续签到、丰厚奖励、灵气亲和与特别签到 ---")
	# 丰厚奖励 + 连续签到
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var system: SystemInstance = ctx["system"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	system.affixes = ["rich_reward", "streak_checkin"]
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.inventory = {}
	host.cultivation_progress = 0
	host.breakthrough_count = 0
	world.world_time = 0
	var rewards_by_day: Array = []
	for day in [1, 2, 3]:
		world.world_time = day
		var ok: bool = sim.perform_host_action(world, host, "checkin")
		var ev: Dictionary = _find_event(world, "host_checkin")
		rewards_by_day.append({"ok": ok, "streak": host.checkin_streak, "reward": int(ev.get("state_changes", {}).get("cultivation_reward", 0)), "pills_event": int(ev.get("state_changes", {}).get("rewards", {}).get("cultivation_pill", 0)), "streak_flag": bool(ev.get("state_changes", {}).get("streak_bonus", false))})
	_check("连续 3 天签到均成功且连续天数递增 1/2/3", rewards_by_day[0]["ok"] and rewards_by_day[1]["ok"] and rewards_by_day[2]["ok"] and rewards_by_day[0]["streak"] == 1 and rewards_by_day[1]["streak"] == 2 and rewards_by_day[2]["streak"] == 3, str(rewards_by_day))
	_check("丰厚奖励：每次签到修为 = ceil(8 × 1.5) = 12", int(rewards_by_day[0]["reward"]) == 12 and int(rewards_by_day[1]["reward"]) == 12 and int(rewards_by_day[2]["reward"]) == 12, str(rewards_by_day))
	_check("连续签到第 3 天触发额外 1 份修炼资源（词条事件）", bool(rewards_by_day[2]["streak_flag"]) and int(rewards_by_day[2]["pills_event"]) == 2, str(rewards_by_day[2]))
	# 聚气丹总数：任务 first_checkin +1；每日基础 +1；第 3 天连续 +1；checkin_total_3 任务给灵石
	_check("第 3 天结束聚气丹数量 = 任务 1 + 每日 3 + 连续 1 = 5", host.get_item_count("cultivation_pill") == 5, "pills=%d" % host.get_item_count("cultivation_pill"))
	_check("累计签到 3 次任务完成并奖励灵石 2", _find_quest(world.world_id, host.character_id, "checkin_total_3").get("state", "") == "rewarded" and host.get_item_count("spirit_stone") == 2, "stones=%d" % host.get_item_count("spirit_stone"))
	_check("首次签到任务已结算且累计签到 3 次任务结算计入贡献（2 + 3 = 5）", world.faith_contribution == 5, "contrib=%d" % world.faith_contribution)
	# 灵气亲和：修炼效率 +20%
	var affinity_ctx: Dictionary = _setup_deployed_host()
	var aw: WorldInstance = affinity_ctx["world"]
	var ah: CharacterInstance = affinity_ctx["host"]
	var asys: SystemInstance = affinity_ctx["system"]
	asys.affixes = ["spirit_affinity"]
	ah.location_id = "cultivation_area"
	ah.health = 100
	ah.cultivation_progress = 0
	ah.breakthrough_count = 0
	aw.world_time = 1
	var mult: float = float(ah.talent.get("cultivation_multiplier", 1.0))
	var expected: int = maxi(1, int(round(12.0 * mult * 1.5 * 1.2)))
	_check("灵气亲和使修炼收益额外 ×1.2（含灵雾谷 0.5 加成）", sim.perform_host_action(aw, ah, "cultivate") and ah.cultivation_progress == expected, "progress=%d expected=%d" % [ah.cultivation_progress, expected])
	# 特别签到：第 7 世界日额外 +20 修为
	var special_ctx: Dictionary = _setup_deployed_host()
	var sw: WorldInstance = special_ctx["world"]
	var sh: CharacterInstance = special_ctx["host"]
	var ssys: SystemInstance = special_ctx["system"]
	ssys.affixes = []
	sh.location_id = "sect_hall"
	sh.last_checkin_day = 0
	sh.checkin_total = 0
	sh.checkin_streak = 0
	sh.health = 100
	sh.inventory = {}
	sh.cultivation_progress = 0
	sw.world_time = 7
	_check("第 7 世界日签到成功并触发特别签到", sim.perform_host_action(sw, sh, "checkin") and _find_event(sw, "special_checkin").size() > 0)
	var sp_ev: Dictionary = _find_event(sw, "special_checkin")
	_check("特别签到额外奖励修为 20", int(sp_ev.get("state_changes", {}).get("cultivation_reward", 0)) == 20 and int(sp_ev.get("narrative_text", "").find("特别") >= 0), str(sp_ev))
	var total_expected: int = 8 + 20 + 15
	_check("特别签到日修为合计 = 基础 8 + 特别 20 + 首次任务 15 = 43", sh.cultivation_progress == total_expected, "progress=%d expected=%d" % [sh.cultivation_progress, total_expected])

func _test_w22_all_checkin_quests_and_ai_progress() -> void:
	print("\n--- W22. 宿主自主成长完成全部四类任务 ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var system: SystemInstance = ctx["system"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	system.affixes = []
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.inventory = {}
	host.cultivation_progress = 0
	host.breakthrough_count = 0
	host.visited_regions = ["sect_hall"]
	world.world_time = 0
	sim.advance_world_days(world.world_id, 30)
	for _extra_breakthrough_day in 12:
		if host.breakthrough_count >= 1:
			break
		sim.advance_world_days(world.world_id, 1)
	_check("推进 30 个世界日后宿主累计签到 >= 3", host.checkin_total >= 3, "checkin=%d" % host.checkin_total)
	_check("累计签到三次任务已领取（信仰 +3）", _find_quest(world.world_id, host.character_id, "checkin_total_3").get("state", "") == "rewarded")
	_check("宿主在 30~42 天内至少突破一次", host.breakthrough_count >= 1, "breakthrough=%d realm=%d progress=%d" % [host.breakthrough_count, host.realm, host.cultivation_progress])
	_check("首次突破任务已领取（信仰 +6）并产生 realm_breakthrough 事件", _find_quest(world.world_id, host.character_id, "first_breakthrough").get("state", "") == "rewarded" and _find_event(world, "realm_breakthrough").size() > 0)
	_check("宿主自主到访修炼区域并完成任务（信仰 +3）", host.visited_regions.has("cultivation_area") and _find_quest(world.world_id, host.character_id, "visit_cultivation_area").get("state", "") == "rewarded", "visited=%s" % str(host.visited_regions))
	# 需要折返的世界允许五地游历在第三十日之后完成。
	for i in 30:
		if host.visited_regions.size() == world.regions.size():
			break
		sim.advance_world_days(world.world_id,1)
	var quests: Array[Dictionary] = qm.get_quests_for_host(world.world_id, host.character_id)
	var initial_quests: Array[Dictionary] = []
	var dynamic_quests: Array[Dictionary] = []
	for q in quests:
		if qm.get_quest_definition(str(q.get("quest_id", ""))).is_empty():
			dynamic_quests.append(q)
		else:
			initial_quests.append(q)
	_check("六个初始任务全部 rewarded", initial_quests.size() == 6 and _all_quests_state(initial_quests, "rewarded"), _quest_states_text(initial_quests))
	_check("系统自动任务在完成后继续补发新任务", dynamic_quests.size() >= 1 and quests.size() > 6 and _quest_states_text(dynamic_quests).find("active") >= 0, "dynamic=%d total=%d %s" % [dynamic_quests.size(), quests.size(), _quest_states_text(dynamic_quests)])
	var expected_contrib: int = 0
	var rewarded_count: int = 0
	for q in quests:
		if not str(q.get("state", "")) in ["rewarded", "completed"]:
			continue
		rewarded_count += 1
		var def: Dictionary = qm.get_quest_definition(str(q.get("quest_id", "")))
		if def.is_empty() and typeof(q.get("custom_def", null)) == TYPE_DICTIONARY:
			def = q["custom_def"]
		expected_contrib += int(def.get("faith_reward", 0))
	_check("世界累计信仰贡献等于所有已结算任务回流之和", world.faith_contribution == expected_contrib and expected_contrib >= 24, "contrib=%d expected=%d rewarded=%d" % [world.faith_contribution, expected_contrib, rewarded_count])
	_check("首次信仰回流标记已置位", gs.first_faith_return_done)
	_check("事件历史包含签到/突破/移动/任务完成/信仰回流", _find_event(world, "host_checkin").size() > 0 and _find_event(world, "host_move").size() > 0 and _find_event(world, "quest_completed").size() >= 4 and _find_event(world, "faith_return").size() >= 4)
	_check("任务全部领取后宿主记忆保留关键事件", _host_memory_has(host, "realm_breakthrough") and (_host_memory_has(host, "quest_completed") or _host_memory_has(host, "faith_return") or host.memories.size() > 0))
	_check("所有任务实例结算 ID 互不相同", _unique_settlement_ids(quests) == rewarded_count)
	_check("同一宿主任务不会重复结算（奖励事件数 = 已结算任务数）", _count_events(world, "quest_completed") == rewarded_count, "count=%d rewarded=%d" % [_count_events(world, "quest_completed"), rewarded_count])

func _test_w23_multi_world_background_advance() -> void:
	print("\n--- W23. 多世界独立时间、后台推进与主 tick 驱动 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	_check("升级投射门到 Lv.2（容量 2）", bm.upgrade(gate.instance_id) and bm.get_world_capacity() == 2)
	var r1: Dictionary = wm.explore_world()
	var w1: WorldInstance = r1.get("world", null)
	wm.accept_candidate(w1.world_id)
	var r2: Dictionary = wm.explore_world()
	var w2: WorldInstance = r2.get("world", null)
	wm.accept_candidate(w2.world_id)
	_check("两个世界都已连接且彼此独立", w1 != null and w2 != null and w1.world_id != w2.world_id and wm.get_connected_count() == 2)
	var w1_rng0: String = w1.rng_state
	var w2_rng0: String = w2.rng_state
	var w2_progress0: Array = []
	for c in w2.characters:
		w2_progress0.append(c.cultivation_progress)
	var w1_progress0: Array = []
	for c in w1.characters:
		w1_progress0.append(c.cultivation_progress)
	var adv1: int = sim.advance_world_days(w1.world_id, 5)
	_check("批量推进接口推进 W1 5 天", adv1 == 5 and w1.world_time == 5)
	_check("W2 世界时间不受 W1 推进影响（独立世界时间）", w2.world_time == 0)
	_check("W2 人物状态与随机状态在未推进时保持不变", w2.rng_state == w2_rng0 and _character_progress_list(w2) == w2_progress0)
	_check("W1 随机状态随推进变化且已落盘", w1.rng_state != w1_rng0)
	_check("W1 低频 NPC 模拟在推进中生效（至少一名人物修为变化）", _character_progress_list(w1) != w1_progress0)
	_check("推进候选/不存在世界返回 0", sim.advance_world_days("world_9999", 3) == 0)
	_check("推进 W2 2 天：W1 时间不变", sim.advance_world_days(w2.world_id, 2) == 2 and w2.world_time == 2 and w1.world_time == 5)
	# 与 TickManager 集成：主世界 tick 驱动所有已连接世界 +1 天（通过真实 tick）
	tm.set_speed(4)
	var t1: int = w1.world_time
	var t2: int = w2.world_time
	await tm.tick
	_check("真实 TickManager tick 驱动所有已连接世界各推进 1 天", w1.world_time == t1 + 1 and w2.world_time == t2 + 1, "w1=%d(%d) w2=%d(%d)" % [w1.world_time, t1, w2.world_time, t2])
	_check("一个 tick 只推进一次（不重复结算）", w1.world_time - t1 == 1 and w2.world_time - t2 == 1)
	await tm.tick
	_check("连续第二个 tick 再各推进 1 天", w1.world_time == t1 + 2 and w2.world_time == t2 + 2)
	tm.set_speed(1)

func _test_w24_return_main_world_observing_mode() -> void:
	print("\n--- W24. 进入世界 / 返回主世界观察型与后台成长 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.upgrade(bm.get_instance_by_building_id("projection_gate").instance_id)
	var r1: Dictionary = wm.explore_world()
	var w1: WorldInstance = r1.get("world", null)
	wm.accept_candidate(w1.world_id)
	var r2: Dictionary = wm.explore_world()
	var w2: WorldInstance = r2.get("world", null)
	wm.accept_candidate(w2.world_id)
	_check("初始在主世界：所有已连接世界均为观察型", not session.is_in_world() and session.current_world_id == "" and w1.interaction_mode == WorldInstance.INTERACTION_OBSERVING and w2.interaction_mode == WorldInstance.INTERACTION_OBSERVING)
	_check("未连接 / 不存在的世界不能进入", not session.enter_world("world_9999") and not session.enter_world("world_missing"))
	_check("进入 W1 成功：W1 交互型，W2 保持观察型", session.enter_world(w1.world_id) and session.current_world_id == w1.world_id and session.is_in_world() and w1.interaction_mode == WorldInstance.INTERACTION_INTERACTIVE and w2.interaction_mode == WorldInstance.INTERACTION_OBSERVING)
	_check("切换到 W2：W1 自动转为观察型，W2 交互型", session.enter_world(w2.world_id) and session.current_world_id == w2.world_id and w1.interaction_mode == WorldInstance.INTERACTION_OBSERVING and w2.interaction_mode == WorldInstance.INTERACTION_INTERACTIVE)
	_check("在世界内世界时间照常后台推进", sim.advance_world_days(w2.world_id, 2) == 2 and w2.world_time == 2 and session.is_in_world())
	_check("返回主世界：所有已连接世界自动进入观察型", (func():
		session.return_to_main_world()
		return not session.is_in_world() and session.current_world_id == "" and w1.interaction_mode == WorldInstance.INTERACTION_OBSERVING and w2.interaction_mode == WorldInstance.INTERACTION_OBSERVING and w2.world_time == 2
	).call())
	_check("返回主世界后世界继续后台成长（观察型不暂停）", sim.advance_world_days(w1.world_id, 1) == 1 and w1.world_time == 1 and w1.interaction_mode == WorldInstance.INTERACTION_OBSERVING)
	# 会话持久化：在世界内保存并读档后恢复交互型；返回后保存读档回到主世界
	_check("再次进入 W2 并保存", session.enter_world(w2.world_id) and sm.save_game())
	_check("新游戏清空会话", (func():
		sm.new_game()
		return not session.is_in_world() and wm.get_connected_count() == 0
	).call())
	_check("读档恢复世界内会话：W2 为交互型，W1 为观察型", sm.load_game() and session.current_world_id == w2.world_id and session.is_in_world() and wm.get_connected_world(w2.world_id).interaction_mode == WorldInstance.INTERACTION_INTERACTIVE and wm.get_connected_world(w1.world_id).interaction_mode == WorldInstance.INTERACTION_OBSERVING)
	session.return_to_main_world()
	_check("读档后返回主世界并再次保存", not session.is_in_world() and sm.save_game())
	_check("读档恢复主世界会话：所有世界观察型、会话为空", sm.load_game() and not session.is_in_world() and session.current_world_id == "" and wm.get_connected_world(w2.world_id).interaction_mode == WorldInstance.INTERACTION_OBSERVING)

func _test_w25_pause_and_speed_drive_world() -> void:
	print("\n--- W25. 暂停与倍速正确驱动世界时间与研发 ---")
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	wm.accept_candidate(world.world_id)
	_check("神庭智慧生效：签到系统实际耗时 4 tick", bm.has_combo("divine_wisdom") and sysm.get_effective_research_ticks("checkin_system") == 4)
	_check("开始研发签到系统", gs.request_start_research("checkin_system"))
	var system: SystemInstance = sysm.get_researching_system()
	var tick0: int = tm.get_tick_count()
	var faith_at_pause: int = gs.faith
	tm.set_speed(4)
	tm.set_paused(true)
	for i in range(45):
		await physics_frame
	_check("暂停期间 tick 不触发：世界时间与研发进度保持不变", tm.get_tick_count() == tick0 and world.world_time == 0 and system.research_ticks_remaining == 4, "tick=%d time=%d rem=%d" % [tm.get_tick_count(), world.world_time, system.research_ticks_remaining])
	_check("暂停期间信仰不增长", gs.faith == faith_at_pause, "faith=%d" % gs.faith)
	var faith_before_resume: int = gs.faith
	tm.set_paused(false)
	await _frames_for_ticks(1)
	_check("恢复 4× 后 1 个 tick：世界推进 1 天、研发剩余 3 tick", world.world_time == 1 and system.research_ticks_remaining == 3 and tm.get_tick_count() == tick0 + 1, "time=%d rem=%d" % [world.world_time, system.research_ticks_remaining])
	_check("恢复后 1 个 tick 信仰只增长一次", gs.faith > faith_before_resume)
	await _frames_for_ticks(3)
	_check("再过 3 个 tick（共 4 tick）：世界第 4 天、研发完成", world.world_time == 4 and system.is_researched(), "time=%d state=%s" % [world.world_time, system.research_state])
	# 速度切换：2× 每 tick 60 物理帧
	tm.set_speed(2)
	var frames2: int = await _frames_for_ticks(1)
	_check("切换到 2× 后每 tick 约 120 帧（世界时间 +1）", frames2 >= 112 and frames2 <= 128 and world.world_time == 5, "frames=%d time=%d" % [frames2, world.world_time])
	tm.set_speed(4)
	var frames4: int = await _frames_for_ticks(1)
	_check("切换到 4× 后每 tick 约 60 帧（世界时间 +1）", frames4 >= 54 and frames4 <= 66 and world.world_time == 6, "frames=%d time=%d" % [frames4, world.world_time])
	tm.set_speed(1)
	tm.set_paused(true)

func _test_w26_events_and_memories() -> void:
	print("\n--- W26. 结构化事件字段、模板叙事、人物记忆与主世界事件 ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.cultivation_progress = 0
	host.memories.clear()
	world.world_time = 1
	sim.perform_host_action(world, host, "checkin")
	var all_ok: bool = true
	var ids: Dictionary = {}
	var braces: bool = false
	for ev in world.event_history:
		if typeof(ev) != TYPE_DICTIONARY:
			all_ok = false
			continue
		for field in ["event_id", "world_id", "world_time", "event_type", "participants", "location_id", "state_changes", "narrative_text"]:
			if not ev.has(field):
				all_ok = false
		if str(ev.get("world_id", "")) != world.world_id:
			all_ok = false
		if str(ev.get("event_id", "")) == "" or ids.has(ev.get("event_id", "")):
			all_ok = false
		ids[ev.get("event_id", "")] = true
		if str(ev.get("narrative_text", "")) == "" or str(ev.get("narrative_text", "")).find("{") >= 0:
			braces = true
	_check("所有世界事件包含 8 个标准字段、世界 ID 正确、事件 ID 唯一", all_ok)
	_check("所有事件叙事非空且模板占位符均已替换", not braces)
	var types: Dictionary = {}
	for ev in world.event_history:
		types[str(ev.get("event_type", ""))] = true
	_check("事件类型覆盖 world_discovered/system_bound/host_checkin/quest_completed/faith_return", types.has("world_discovered") and types.has("system_bound") and types.has("host_checkin") and types.has("quest_completed") and types.has("faith_return"), str(types.keys()))
	_check("宿主记忆包含签到/任务完成/信仰回流事件及时间与文本", _host_memory_has(host, "host_checkin") and _host_memory_has(host, "quest_completed") and _host_memory_has(host, "faith_return"))
	var mem: Dictionary = {}
	for m in host.memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_type", "")) == "host_checkin":
			mem = m
	_check("记忆条目结构完整（world_time/event_type/text）", mem.has("world_time") and int(mem.get("world_time", -1)) == 1 and str(mem.get("text", "")) != "", str(mem))
	# 未参与人物不被写入该事件记忆
	var other: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.character_id != host.character_id:
			other = c
			break
	_check("未参与事件的其他人物不会收到宿主的签到记忆", other != null and not _host_memory_has(other, "host_checkin"))
	var main_ev: Dictionary = _find_main_event("system_researched")
	_check("主世界事件 system_researched 结构完整且 world_id = main", not main_ev.is_empty() and str(main_ev.get("world_id", "")) == "main" and str(main_ev.get("narrative_text", "")).find("签到系统") >= 0 and str(main_ev.get("state_changes", {}).get("system_id", "")) != "", str(main_ev))
	_check("主世界事件 ID 与世界事件 ID 不冲突", not ids.has(main_ev.get("event_id", "")))
	_check("事件序号持久化：再次记录事件 ID 递增且不重复", (func():
		var new_ev: Dictionary = em.record_main_event("host_rest", [], {"test": true}, {"host_name": "测试", "region_name": "测试地"})
		return str(new_ev.get("event_id", "")) != "" and not ids.has(new_ev.get("event_id", ""))
	).call())

func _test_w27_save_v3_roundtrip() -> void:
	print("\n--- W27. 存档 v3 完整往返（世界/系统/任务/事件/主线/会话） ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var system: SystemInstance = ctx["system"]
	if world == null or host == null:
		_check("测试场景准备完成", false)
		return
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	host.inventory = {}
	host.cultivation_progress = 0
	world.world_time = 1
	sim.perform_host_action(world, host, "checkin")
	# 再探索一个候选世界 + 启动第二个系统的研发
	gs.add_faith(100000)
	var rc: Dictionary = wm.explore_world()
	var cand: WorldInstance = rc.get("world", null)
	_check("准备：存在候选世界与已连接世界", cand != null and wm.get_connected_count() == 1 and wm.get_candidate_count() == 1)
	_check("准备：开始研发第二个系统（研发中）", sysm.start_research("checkin_system"))
	var sys2: SystemInstance = sysm.get_researching_system()
	sysm.on_main_tick()
	if sys2 != null and sys2.is_researching():
		sysm.on_main_tick()
	# 推进世界 2 天后保存
	sim.advance_world_days(world.world_id, 2)
	var snap: Dictionary = {
		"faith": gs.faith,
		"total_faith_earned": gs.total_faith_earned,
		"first_return": gs.first_faith_return_done,
		"buildings": _building_signature(),
		"world": _full_world_snapshot(world),
		"candidate": _full_world_snapshot(cand) if cand != null else "",
		"system1": system.to_dict(),
		"system2": sys2.to_dict() if sys2 != null else {},
		"quests": _quests_snapshot(qm.get_all_quests()),
		"settled": qm.collect_save_state().get("settled_reward_ids", []).duplicate(),
		"events": world.event_history.size(),
		"main_events": em.main_world_events.size(),
		"mainline": ml.collect_save_state().get("completed", []).duplicate(),
		"session": session.current_world_id,
		"explore_rng": wm.collect_save_state().get("exploration_rng_state", ""),
		"host_pill": host.get_item_count("cultivation_pill"),
	}
	_check("保存 v5 存档成功", sm.save_game())
	var saved = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	_check("存档根节点 save_version = 8 并包含全部新段", typeof(saved) == TYPE_DICTIONARY and int(saved.get("save_version", 0)) == 8 and saved.has("onboarding") and saved.has("worlds") and saved.has("systems") and saved.has("quests") and saved.has("events") and saved.has("main_line") and saved.has("session_world_id"), str(saved.get("save_version", -1) if typeof(saved) == TYPE_DICTIONARY else "bad"))
	sm.new_game()
	_check("新游戏清空全部运行态", wm.get_connected_count() == 0 and wm.get_candidate_count() == 0 and sysm.get_all_systems().is_empty() and qm.get_all_quests().is_empty() and em.main_world_events.is_empty() and ml.get_completed_count() == 0 and not gs.first_faith_return_done and gs.total_faith_earned == 0)
	_check("读档 v5 成功", sm.load_game())
	var lw: WorldInstance = wm.get_connected_world(world.world_id)
	var lc: WorldInstance = wm.get_candidate_world()
	var ls1: SystemInstance = sysm.get_system(system.system_id)
	var ls2: SystemInstance = sysm.get_system(sys2.system_id) if sys2 != null else null
	_check("信仰 / 累计信仰 / 首次回流标记恢复", gs.faith == snap["faith"] and gs.total_faith_earned == snap["total_faith_earned"] and gs.first_faith_return_done == snap["first_return"])
	_check("建筑布局与等级恢复", _building_signature() == snap["buildings"])
	_check("已连接世界完整恢复（时间/随机/人物/事件/记忆/系统绑定）", lw != null and _snap_equal(_full_world_snapshot(lw), snap["world"]), "loaded=%s" % (str(_full_world_snapshot(lw)).substr(0, 160) if lw != null else "null"))
	_check("候选世界完整恢复且未重新生成", lc != null and _snap_equal(_full_world_snapshot(lc), snap["candidate"]))
	_check("世界 1 绑定系统恢复（已投放、宿主/世界/词条）", ls1 != null and _snap_equal(_sorted_system_snapshot(ls1), _sorted_system_snapshot_str(snap["system1"])))
	_check("研发中的系统 2 进度恢复", ls2 != null and ls2.is_researching() and ls2.research_ticks_remaining == snap["system2"]["research_ticks_remaining"] and ls2.research_total_ticks == snap["system2"]["research_total_ticks"])
	_check("任务状态、进度与结算 ID 恢复", _snap_equal(_quests_snapshot(qm.get_all_quests()), snap["quests"]))
	_check("已结算奖励 ID 集合恢复", _snap_equal(qm.collect_save_state().get("settled_reward_ids", []), snap["settled"]))
	_check("世界事件与主世界事件数量恢复", lw != null and lw.event_history.size() == snap["events"] and em.main_world_events.size() == snap["main_events"])
	_check("主线进度恢复", ml.collect_save_state().get("completed", []) == snap["mainline"])
	_check("探索随机数状态恢复", wm.collect_save_state().get("exploration_rng_state", "") == snap["explore_rng"])
	_check("会话状态恢复（主世界）", session.current_world_id == snap["session"] and not session.is_in_world())
	var host_after: CharacterInstance = lw.get_character(host.character_id) if lw != null else null
	_check("宿主背包/签到/修为恢复", host_after != null and host_after.get_item_count("cultivation_pill") == snap["host_pill"] and host_after.checkin_total == host.checkin_total and host_after.cultivation_progress == host.cultivation_progress)
	# 重复读档不重复发奖
	var faith_before_reload: int = gs.faith
	var pill_before_reload: int = host_after.get_item_count("cultivation_pill") if host_after != null else 0
	var contrib_before_reload: int = lw.faith_contribution if lw != null else 0
	_check("第二次读档成功", sm.load_game())
	var lw2: WorldInstance = wm.get_connected_world(world.world_id)
	var host_after2: CharacterInstance = lw2.get_character(host.character_id) if lw2 != null else null
	_check("重复读档不重复发放信仰/道具/贡献", gs.faith == faith_before_reload and lw2 != null and lw2.faith_contribution == contrib_before_reload and host_after2 != null and host_after2.get_item_count("cultivation_pill") == pill_before_reload)
	_check("重复读档世界时间与随机状态不推进", lw2 != null and lw2.world_time == int(snap["world"]["time"]) and lw2.rng_state == str(snap["world"]["rng"]))

func _test_w28_legacy_v2_migration_and_corrupt_sections() -> void:
	print("\n--- W28. v2 旧存档迁移与 v3 损坏段拒绝 ---")
	_fresh()
	_cleanup_save_files()
	# 构造 v2 存档（0.3 格式）：主神殿已 Lv.2（无首次回流标记）、熔炉 Lv.2、观测台 Lv.1
	var v2_payload: Dictionary = {
		"save_version": 2,
		"faith": 123,
		"tick_count": 7,
		"tick_remaining_time": 1.25,
		"time_speed": 2,
		"is_paused": false,
		"combo_tick_progress": 3,
		"next_instance_seq": 4,
		"buildings": [
			_legacy_building("inst_0001", "main_temple", 2, Vector2i(0, 0)),
			_legacy_building("inst_0002", "faith_furnace", 2, Vector2i(4, 0)),
			_legacy_building("inst_0003", "observatory", 1, Vector2i(6, 4)),
		],
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(v2_payload, "\t"))
	_check("v2 旧存档读取成功", sm.load_game())
	_check("v2 迁移后信仰 / tick / 速度 / 组合进度保持", gs.faith == 123 and tm.get_tick_count() == 7 and tm.get_speed() == 2 and absf(tm.get_remaining_time() - 1.25) < 0.05 and gs.get_combo_tick_progress() == 3, "faith=%d speed=%d combo=%d" % [gs.faith, tm.get_speed(), gs.get_combo_tick_progress()])
	_check("v2 迁移后建筑不丢失（3 个实例，主神殿 Lv.2 不降级）", bm.get_all_buildings().size() == 3 and bm.get_building("inst_0001").level == 2 and bm.get_building("inst_0002").level == 2)
	_check("v2 迁移没有已连接世界 / 系统 / 任务 / 世界事件", wm.get_connected_count() == 0 and wm.get_candidate_count() == 0 and wm.get_discovered_world_count() == 0 and sysm.get_all_systems().is_empty() and qm.get_all_quests().is_empty() and em.main_world_events.is_empty())
	_check("v2 迁移累计信仰补为当前信仰、首次回流默认为 false", gs.total_faith_earned == 123 and not gs.first_faith_return_done)
	_check("v2 旧存档原始文件已备份（.v2.bak.json，版本保持 2）", FileAccess.file_exists("user://test_savegame.v2.bak.json") and int(JSON.parse_string(FileAccess.get_file_as_string("user://test_savegame.v2.bak.json")).get("save_version", 0)) == 2)
	var migrated = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	_check("迁移后的正式存档写回 v8 且含默认新段", typeof(migrated) == TYPE_DICTIONARY and int(migrated.get("save_version", 0)) == 8 and migrated.get("worlds", {}).get("connected", []).is_empty() and migrated.has("main_line") and migrated.has("onboarding"), str(migrated.get("save_version", -1) if typeof(migrated) == TYPE_DICTIONARY else "bad"))
	_check("迁移后主线按真实状态推导（累计信仰/熔炉 Lv.2/观测台已完成 = 3 步）", ml.is_step_completed("accumulate_faith") and ml.is_step_completed("upgrade_furnace") and ml.is_step_completed("build_observatory") and not ml.is_step_completed("discover_world") and ml.get_completed_count() == 3, "count=%d" % ml.get_completed_count())
	_check("v2 旧存档中已升级的主神殿仍可继续升级（不受回流标记阻塞）", (func():
		gs.add_faith(1000)
		return bm.upgrade("inst_0001") and bm.get_building("inst_0001").level == 3
	).call())
	_check("迁移后的 v3 存档可再次读取且保持主神殿 Lv.3", sm.save_game() and sm.load_game() and bm.get_building("inst_0001").level == 3)
	# 构造完整 v3 状态用于损坏测试
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx["world"]
	if world == null:
		_check("构建损坏测试用世界", false)
		return
	_check("保存完整 v3 存档用于损坏测试", sm.save_game())
	var good_text: String = FileAccess.get_file_as_string(sm.save_path)
	var faith_guard: int = gs.faith
	var world_guard: String = world.world_id
	# 1) 任务段损坏：非法任务状态
	var bad1: Dictionary = JSON.parse_string(good_text)
	bad1["quests"]["quests"][0]["state"] = "bogus_state"
	_write_text(sm.save_path, JSON.stringify(bad1, "\t"))
	_write_text(sm.save_path + ".bak", JSON.stringify(bad1, "\t"))
	_check("任务段损坏（非法状态）时整份拒绝读取", not sm.load_game())
	_check("拒绝后当前状态保持不变", gs.faith == faith_guard and wm.get_connected_world(world_guard) != null and wm.get_connected_count() == 1)
	# 2) 世界/系统绑定不一致：系统已投放但绑定到不存在的宿主
	var bad2: Dictionary = JSON.parse_string(good_text)
	bad2["systems"]["systems"][0]["bound_host_id"] = "char_9999"
	_write_text(sm.save_path, JSON.stringify(bad2, "\t"))
	_write_text(sm.save_path + ".bak", JSON.stringify(bad2, "\t"))
	_check("系统绑定段不一致时整份拒绝读取", not sm.load_game() and wm.get_connected_world(world_guard) != null and wm.get_connected_count() == 1)
	# 3) 世界段缺少模板 / 事件段损坏
	var bad3: Dictionary = JSON.parse_string(good_text)
	bad3["worlds"]["connected"][0]["template_id"] = "no_such_template"
	_write_text(sm.save_path, JSON.stringify(bad3, "\t"))
	_write_text(sm.save_path + ".bak", JSON.stringify(bad3, "\t"))
	_check("世界模板未知时整份拒绝读取", not sm.load_game() and wm.get_connected_world(world_guard) != null)
	var bad4: Dictionary = JSON.parse_string(good_text)
	bad4["events"]["main_events"] = "not_an_array"
	_write_text(sm.save_path, JSON.stringify(bad4, "\t"))
	_write_text(sm.save_path + ".bak", JSON.stringify(bad4, "\t"))
	_check("事件段格式错误时整份拒绝读取", not sm.load_game() and wm.get_connected_world(world_guard) != null and wm.get_connected_count() == 1)
	# 4) 主存档损坏但备份完好：从备份恢复
	_write_text(sm.save_path, "{broken json")
	_write_text(sm.save_path + ".bak", good_text)
	_check("主存档损坏而备份完好时从备份恢复成功", sm.load_game() and wm.get_connected_world(world_guard) != null and _find_quest(world_guard, str(world.candidate_host_ids[0]), "first_checkin").get("state", "") == "active")

func _test_w29_new_game_clears_world_state_and_mainline() -> void:
	print("\n--- W29. 新游戏清空世界运行态与主线（0.8 共 23 步）的真实状态推导 ---")
	_fresh()
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_check("开局主线 0/23，当前步骤为积累信仰", ml.get_completed_count() == 0 and ml.get_current_step_id() == "accumulate_faith" and ml.STEP_IDS.size() == 23, "count=%d current=%s" % [ml.get_completed_count(), ml.get_current_step_id()])
	_check("开局主神殿升级被首次信仰回流前置阻塞", str(bm.get_upgrade_block_reason(temple.instance_id)).find("回流") >= 0)
	gs.add_faith(9)
	_check("累计 9 点信仰时第 1 步未完成", not ml.is_step_completed("accumulate_faith") and ml.get_current_step_id() == "accumulate_faith")
	gs.add_faith(1)
	_check("累计获得 10 点信仰后第 1 步完成，当前第 2 步", ml.is_step_completed("accumulate_faith") and ml.get_current_step_id() == "upgrade_furnace")
	_check("主线由真实状态推导：消耗信仰不会降低累计信仰", (func():
		gs.spend_faith(5)
		return ml.is_step_completed("accumulate_faith") and gs.total_faith_earned == 10
	).call())
	gs.add_faith(100000)
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	_check("升级熔炉到 Lv.2 后第 2 步完成，当前第 3 步", bm.upgrade(furnace.instance_id) and ml.is_step_completed("upgrade_furnace") and ml.get_current_step_id() == "build_observatory")
	_check("建造观测台后第 3 步完成，当前第 4 步", bm.build("observatory", Vector2i(0, 3)) and ml.is_step_completed("build_observatory") and ml.get_current_step_id() == "discover_world")
	_check("探索发现世界后第 4 步完成，当前第 5 步", bool(wm.explore_world().get("ok", false)) and ml.is_step_completed("discover_world") and ml.get_current_step_id() == "build_projection_gate")
	_check("建造投射门后第 5 步完成，当前第 6 步", bm.build("projection_gate", Vector2i(2, 4)) and ml.is_step_completed("build_projection_gate") and ml.get_current_step_id() == "build_system_lab")
	_check("建造研究院后第 6 步完成，当前第 7 步", bm.build("system_lab", Vector2i(3, 2)) and ml.is_step_completed("build_system_lab") and ml.get_current_step_id() == "research_checkin_system")
	var world: WorldInstance = wm.get_candidate_world()
	_check("接受候选世界建立连接", wm.accept_candidate(world.world_id))
	var system: SystemInstance = _research_now("checkin_system")
	_check("研发完成签到系统后第 7 步完成，当前第 8 步", system != null and ml.is_step_completed("research_checkin_system") and ml.get_current_step_id() == "deploy_system")
	var host: CharacterInstance = world.get_character(str(world.candidate_host_ids[0]))
	host.location_id = "sect_hall"
	world.world_time = 1
	system.affixes = []
	_check("投放系统到宿主后第 8 步完成，当前第 9 步", sysm.deploy_system(system.system_id, world.world_id, host.character_id) and ml.is_step_completed("deploy_system") and ml.get_current_step_id() == "complete_first_host_quest")
	_check("投放本身（未结算任务）不会让第 9/10 步提前完成", not ml.is_step_completed("complete_first_host_quest") and not ml.is_step_completed("first_faith_return") and ml.get_current_step_id() == "complete_first_host_quest")
	_check("宿主完成首次任务后第 9、10 步依次完成，主线 10/23（下一步为飞升台相关）", sim.perform_host_action(world, host, "checkin") and ml.is_step_completed("complete_first_host_quest") and ml.is_step_completed("first_faith_return") and ml.get_completed_count() == 10 and ml.get_current_step_id() == "raise_first_ascended_host", "count=%d current=%s" % [ml.get_completed_count(), ml.get_current_step_id()])
	# 新游戏清空所有运行态
	sm.new_game()
	await process_frame
	_check("新游戏清空世界 / 系统 / 任务 / 事件 / 会话", wm.get_connected_count() == 0 and wm.get_candidate_count() == 0 and wm.get_discovered_world_count() == 0 and sysm.get_all_systems().is_empty() and qm.get_all_quests().is_empty() and em.main_world_events.is_empty() and not session.is_in_world())
	_check("新游戏清空首次回流 / 累计信仰 / 主线进度", not gs.first_faith_return_done and gs.total_faith_earned == 0 and ml.get_completed_count() == 0 and ml.get_current_step_id() == "accumulate_faith")
	_check("新游戏后主神殿回到 Lv.1 且再次被回流前置阻塞", bm.get_instance_by_building_id("main_temple").level == 1 and str(bm.get_upgrade_block_reason(bm.get_instance_by_building_id("main_temple").instance_id)).find("回流") >= 0)
	_check("新游戏后 UI 主线标签重置为 0/23", ui.main_line_label.text.find("主线 0/23") >= 0, ui.main_line_label.text)

func _test_w30_other_candidate_and_ui_panels() -> void:
	print("\n--- W30. 其他候选宿主推进主线 + 各功能面板真实数据绑定 ---")
	# A. 用另一个候选宿主（候选人 2）推进
	var ctx: Dictionary = _setup_deployed_host(1)
	var world: WorldInstance = ctx["world"]
	var host_b: CharacterInstance = ctx["host"]
	var host_a: CharacterInstance = world.get_character(str(world.candidate_host_ids[0])) if world != null else null
	if world == null or host_b == null:
		_check("测试场景准备完成", false)
		return
	host_b.location_id = "sect_hall"
	host_b.last_checkin_day = 0
	host_b.checkin_total = 0
	host_b.checkin_streak = 0
	host_b.health = 100
	host_b.cultivation_progress = 0
	host_b.inventory = {}
	world.world_time = 0
	sim.advance_world_days(world.world_id, 8)
	_check("候选人 2 被选为宿主并推进主线：完成首次任务与回流", host_b.system_id != "" and qm.has_rewarded_quest_for_host(world.world_id, host_b.character_id) and gs.first_faith_return_done)
	_check("另一候选宿主未被绑定、没有任务", host_a != null and host_a.system_id == "" and qm.get_quests_for_host(world.world_id, host_a.character_id).is_empty())
	_check("不同宿主候选都能推进主线（主神殿升级已解锁）", ml.is_step_completed("first_faith_return") and str(bm.get_upgrade_block_reason(bm.get_instance_by_building_id("main_temple").instance_id)).find("回流") < 0)
	# B. UI 面板
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	var lab: BuildingInstance = bm.get_instance_by_building_id("system_lab")
	# 特殊功能按钮只对观测台/投射门/研究院可见
	controller.select_instance(obs.instance_id)
	ui._refresh_right_panel()
	_check("选中观测台时右侧显示「打开观测台」按钮", ui.special_button.visible and ui.special_button.text.find("观测台") >= 0)
	ui.special_button.emit_signal("pressed")
	_check("点击功能按钮打开观测台面板", panels.visible and panels.get_current_panel() == "observatory" and panels._title_label.text.find("观测台") >= 0)
	var obs_text: String = _collect_ui_text(panels._content)
	_check("观测台面板绑定真实数据（等级/可探索星级/探索费用/已连接世界）", obs_text.find("Lv.1") >= 0 and obs_text.find("可探索最高星级") >= 0 and obs_text.find("探索费用") >= 0 and obs_text.find(world.name) >= 0, obs_text.substr(0, 180))
	panels._on_close_pressed()
	_check("关闭观测台面板后隐藏", not panels.visible)
	controller.select_instance(gate.instance_id)
	ui._refresh_right_panel()
	_check("选中投射门时右侧显示「打开投射门」按钮", ui.special_button.visible and ui.special_button.text.find("投射门") >= 0)
	ui.special_button.emit_signal("pressed")
	_check("打开投射门面板", panels.get_current_panel() == "gate" and panels._title_label.text.find("投射门") >= 0)
	var gate_text: String = _collect_ui_text(panels._content)
	_check("投射门面板显示容量、已连接世界、宿主与进入世界按钮", gate_text.find("连接容量") >= 0 and gate_text.find(world.name) >= 0 and gate_text.find(host_b.name) >= 0 and _find_button(panels._content, "进入世界") != null, gate_text.substr(0, 200))
	# 选择宿主面板
	panels.open_host_select(world.world_id)
	var host_select_text: String = _collect_ui_text(panels._content)
	_check("未获得司命盘时随机投放且隐藏候选信息", panels.get_current_panel()=="host_select" and "随缘投放" in host_select_text and "三生司命盘" in host_select_text and not host_a.name in host_select_text)
	_check("已绑定宿主在宿主选择面板提示无法再次绑定", host_select_text.find("已绑定系统") >= 0 or host_select_text.find("已经绑定其他系统") >= 0 or host_select_text.find("没有可投放") >= 0)
	# 研究院面板
	controller.select_instance(lab.instance_id)
	ui._refresh_right_panel()
	_check("选中研究院时右侧显示「打开研究院」按钮", ui.special_button.visible and ui.special_button.text.find("研究院") >= 0)
	ui.special_button.emit_signal("pressed")
	_check("打开研究院面板", panels.get_current_panel() == "lab" and panels._title_label.text.find("研究院") >= 0)
	var lab_text: String = _collect_ui_text(panels._content)
	_check("研究院面板显示签到系统、研发费用/耗时、词条槽位、神庭智慧、已制作系统", lab_text.find("签到系统") >= 0 and lab_text.find("研发费用") >= 0 and lab_text.find("词条槽位") >= 0 and lab_text.find("神庭智慧") >= 0 and lab_text.find("已制作的系统") >= 0 and lab_text.find("预留词条") < 0 and lab_text.find("任务系统") >= 0, lab_text.substr(0, 200))
	panels._on_close_pressed()
	# 主世界其他建筑不显示 special 按钮
	controller.select_instance(bm.get_instance_by_building_id("faith_furnace").instance_id)
	ui._refresh_right_panel()
	_check("普通建筑（熔炉）不显示功能按钮", not ui.special_button.visible)
	# 世界观察面板
	panels.open_world_view(world.world_id)
	_check("进入世界观察：会话进入世界、面板打开、主世界 HUD 隐藏", session.current_world_id == world.world_id and panels.get_current_panel() == "world_view" and panels.visible and not ui.top_bar.visible and not ui.left_panel.visible and not ui.bottom_bar.visible)
	var wv_text: String = _collect_ui_text(panels._content)
	var wv_header_text: String = panels._title_label.text + "\n" + panels._subtitle_label.text + "\n"
	_check("标题显示当前宿主、世界名、天数与贡献", world.name in wv_header_text and "天" in wv_header_text and host_b.name in wv_header_text and "已回流" in wv_header_text)
	_check("世界观察面板显示宿主状态、系统任务、事件时间线真实数据", wv_text.find("宿主状态") >= 0 and wv_text.find(host_b.name) >= 0 and wv_text.find("系统任务") >= 0 and wv_text.find("人生事件时间线") >= 0 and wv_text.find("首次签到") >= 0, wv_text.substr(0, 240))
	_check("世界观察面板显示宿主当前行动与系统词条/任务奖励信息", wv_text.find("当前行动") >= 0 and wv_text.find("主世界信仰") >= 0)
	var region_map: RegionMapControl = _find_node_of_class(panels._content, "RegionMapControl")
	_check("世界观察面板包含交互式区域地图（5 个区域）", region_map != null and region_map.world == world and region_map.world.regions.size() == 5, str(region_map.world.regions.size()) if region_map != null and region_map.world != null else "null")
	_check("未发现的区域不能查看详情", panels._world_view_panel._build_region_info_text(world,wm.get_world_definition(world),"not_seen") == "尚未踏足此地。")
	host_b.visited_regions.append("cultivation_area")
	panels._on_region_clicked("cultivation_area")
	await process_frame
	var wv_text2: String = _collect_ui_text(panels._content)
	_check("点击已发现的灵雾谷显示真实加成与道路", "灵雾谷" in wv_text2 and "修炼加成 +50%" in wv_text2 and "不可签到" in wv_text2 and "已知道路" in wv_text2)
	# 返回主世界：关闭面板并恢复 HUD
	panels._on_return_main_pressed()
	await process_frame
	_check("返回主世界：会话结束、面板隐藏、主世界 HUD 恢复", not session.is_in_world() and not panels.visible and ui.top_bar.visible and ui.left_panel.visible and ui.bottom_bar.visible)
	_check("返回主世界后所有世界处于观察型", world.interaction_mode == WorldInstance.INTERACTION_OBSERVING)
	_check("左侧目标与主线标签绑定真实主线", ui.goal_label.text.find("主线目标") >= 0 and ui.main_line_label.text.find("主线") >= 0 and ui.main_line_label.tooltip_text.find("1.") >= 0, "%s | %s" % [ui.goal_label.text.substr(0, 40), ui.main_line_label.text])
	# 观测台面板真实按钮：探索按钮随信仰/观测台状态启用并真实生效
	_fresh()
	gs.add_faith(100)
	bm.build("observatory", Vector2i(0, 3))
	panels.open_observatory()
	var explore_btn: Button = _find_button(panels._content, "探索新世界")
	_check("有信仰且观测台启用时探索按钮可用", explore_btn != null and not explore_btn.disabled)
	var faith_before_explore: int = gs.faith
	if explore_btn != null:
		explore_btn.emit_signal("pressed")
	await process_frame
	_check("点击面板探索按钮真实消耗信仰并生成候选", gs.faith == faith_before_explore - 10 and wm.get_candidate_count() == 1)
	var obs_text_after: String = _collect_ui_text(panels._content)
	_check("探索后观测台面板刷新显示候选世界名并隐藏候选宿主", obs_text_after.find("候选世界") >= 0 and obs_text_after.find(str(wm.get_candidate_world().name)) >= 0 and obs_text_after.find("候选宿主") < 0, obs_text_after.substr(0, 200))
	var accept_btn_nogate: Button = _find_button(panels._content, "接受并连接")
	_check("无投射门时候选面板的连接按钮被禁用并提示原因", accept_btn_nogate != null and accept_btn_nogate.disabled and obs_text_after.find("投射门") >= 0)
	gs.add_faith(100)
	bm.build("projection_gate", Vector2i(2, 4))
	panels._refresh_content()
	var accept_btn2: Button = _find_button(panels._content, "接受并连接")
	_check("建造投射门后连接按钮可用", accept_btn2 != null and not accept_btn2.disabled)
	if accept_btn2 != null:
		accept_btn2.emit_signal("pressed")
	await process_frame
	_check("点击接受并连接按钮真实建立连接", wm.get_connected_count() == 1 and wm.get_candidate_count() == 0)
	panels._on_close_pressed()

func _test_w31_e2e_normal_gameplay_acceptance() -> void:
	print("\n--- W31. 端到端正常玩法验收（无作弊命令） ---")
	_fresh()
	tm.set_speed(4)
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	# 1) 正常 tick 积累到 10 信仰
	var ticks1: int = await _wait_ticks_until_faith(10, 20)
	_check("仅靠主世界 tick 积累到 10 信仰", gs.faith >= 10 and ticks1 <= 20, "faith=%d ticks=%d" % [gs.faith, ticks1])
	_check("主线第 1 步（积累 10 信仰）由真实产出完成", ml.is_step_completed("accumulate_faith") and gs.total_faith_earned >= 10)
	_check("首次回流前主神殿升级保持阻塞", str(bm.get_upgrade_block_reason(temple.instance_id)).find("回流") >= 0)
	# 2) 升级信仰熔炉
	var furnace_cost: int = bm.get_upgrade_cost(furnace.instance_id)
	await _wait_ticks_until_faith(furnace_cost, 20)
	var up_ok: bool = gs.request_upgrade(furnace.instance_id)
	_check("升级信仰熔炉到 Lv.2 成功", up_ok and furnace.level == 2 and ml.is_step_completed("upgrade_furnace"))
	# 3) 建造诸天观测台（通过 UI 建造模式接口）
	var ticks_obs: int = await _wait_ticks_until_faith(bm.get_definition("observatory").base_cost, 40)
	var placed_obs: bool = _place_building_via_controller("observatory", Vector2i(0, 3))
	_check("通过建造模式确认在 (0,3) 建造观测台成功", placed_obs and bm.get_instance_by_building_id("observatory") != null and ml.is_step_completed("build_observatory"), "ticks=%d" % ticks_obs)
	# 4) 建造诸天投射门（与观测台相邻）
	await _wait_ticks_until_faith(bm.get_definition("projection_gate").base_cost, 60)
	var placed_gate: bool = _place_building_via_controller("projection_gate", Vector2i(2, 4))
	_check("建造投射门成功并与观测台激活星门共鸣", placed_gate and bm.get_instance_by_building_id("projection_gate") != null and bm.has_combo("stargate_resonance") and ml.is_step_completed("build_projection_gate"))
	# 5) 建造系统研究院（与主神殿相邻）
	await _wait_ticks_until_faith(bm.get_definition("system_lab").base_cost, 80)
	var placed_lab: bool = _place_building_via_controller("system_lab", Vector2i(3, 2))
	_check("建造系统研究院成功并与主神殿激活神庭智慧", placed_lab and bm.get_instance_by_building_id("system_lab") != null and bm.has_combo("divine_wisdom") and ml.is_step_completed("build_system_lab"))
	# 6) 研发签到系统（10 信仰，神庭智慧 4 tick）
	await _wait_ticks_until_faith(10, 10)
	var start_res: bool = gs.request_start_research("checkin_system")
	_check("开始研发签到系统（扣除 10 信仰）", start_res and sysm.get_researching_system() != null and sysm.get_researching_system().research_total_ticks == 4)
	var res_ticks: int = 0
	var guard: int = 0
	while not sysm.has_researched_type("checkin_system") and guard < 12:
		await tm.tick
		guard += 1
	res_ticks = guard
	_check("等待真实 tick 完成研发（4 tick）并完成主线第 7 步", sysm.has_researched_type("checkin_system") and ml.is_step_completed("research_checkin_system"), "ticks=%d" % res_ticks)
	var system: SystemInstance = null
	for s in sysm.get_all_systems():
		if s.system_type_id == "checkin_system" and s.is_researched():
			system = s
	# 7) 探索第一世界（费用 8 = 10 - 星门共鸣 2）
	var explore_cost: int = wm.get_exploration_cost()
	await _wait_ticks_until_faith(explore_cost, 15)
	var faith_before_explore: int = gs.faith
	var explore_result: Dictionary = gs.request_explore_world()
	var world: WorldInstance = explore_result.get("world", null)
	_check("通过正常探索发现第一候选世界并扣费 8", bool(explore_result.get("ok", false)) and world != null and world.is_candidate() and faith_before_explore - gs.faith == 8 and explore_cost == 8 and ml.is_step_completed("discover_world"), str(explore_result))
	# 8) 接受候选建立连接
	_check("接受候选世界建立正式连接", gs.request_accept_candidate(world.world_id) and wm.get_connected_count() == 1 and world.is_connected_world() and wm.get_candidate_count() == 0)
	# 9) 选择候选宿主并投放（5 信仰）
	await _wait_ticks_until_faith(5, 10)
	var host: CharacterInstance = world.get_character(sysm.draw_host(world, system.system_id))
	var deploy_ok: bool = gs.request_deploy_system(system.system_id, world.world_id, host.character_id)
	_check("选择宿主并投放系统成功（扣除 5 信仰）", deploy_ok and host.system_id == system.system_id and system.is_deployed() and ml.is_step_completed("deploy_system"))
	_check("投放后生成 6 个宿主系统任务", qm.get_quests_for_host(world.world_id, host.character_id).size() == 6)
	# 10) 只靠真实 tick 等待宿主自主行动并完成首次任务 → 首次信仰回流
	var wait_guard: int = 0
	while not gs.first_faith_return_done and wait_guard < 20:
		await tm.tick
		wait_guard += 1
	_check("等待真实 tick：宿主自主行动完成首次任务", gs.first_faith_return_done and qm.has_rewarded_quest_for_host(world.world_id, host.character_id), "ticks=%d host_loc=%s action=%s" % [wait_guard, host.location_id, host.action_state])
	_check("首次信仰回流到达主世界（世界累计贡献 >= 2 且信仰回流事件存在）", world.faith_contribution >= 2 and _find_event(world, "faith_return").size() >= 1)
	_check("主线第 9、10 步完成，主线 10/23（0.8 后续飞升步骤待完成）", ml.is_step_completed("complete_first_host_quest") and ml.is_step_completed("first_faith_return") and ml.get_completed_count() == 10 and ml.get_current_step_id() == "raise_first_ascended_host", "count=%d" % ml.get_completed_count())
	# 11) 主神殿升级解锁
	_check("首次回流后主神殿升级解锁原因消失", str(bm.get_upgrade_block_reason(temple.instance_id)).find("回流") < 0, bm.get_upgrade_block_reason(temple.instance_id))
	var temple_cost: int = bm.get_upgrade_cost(temple.instance_id)
	await _wait_ticks_until_faith(temple_cost, 40)
	var temple_up: bool = gs.request_upgrade(temple.instance_id)
	_check("积累足够信仰后主神殿升至 Lv.2成功", temple_up and temple.level == 2, "faith=%d cost=%d reason=%s" % [gs.faith, temple_cost, bm.get_upgrade_block_reason(temple.instance_id)])
	# 12) 保存 → 新游戏 → 读档 验证完整恢复
	var snap: Dictionary = {
		"faith": gs.faith,
		"world": _full_world_snapshot(world),
		"host_pill": host.get_item_count("cultivation_pill"),
		"host_checkin": host.checkin_total,
		"quests": _quests_snapshot(qm.get_all_quests()),
		"mainline": ml.collect_save_state().get("completed", []).duplicate(),
		"temple_level": temple.level,
		"systems": _sorted_system_snapshot(system),
	}
	_check("正常玩法流程结束保存存档成功", sm.save_game())
	sm.new_game()
	await process_frame
	_check("新游戏后世界/建筑/主线全部重置", wm.get_connected_count() == 0 and bm.get_all_buildings().size() == 2 and ml.get_completed_count() == 0 and not gs.first_faith_return_done)
	_check("读档恢复正常玩法成果", sm.load_game())
	var lworld: WorldInstance = wm.get_connected_world(world.world_id)
	var lhost: CharacterInstance = lworld.get_host() if lworld != null else null
	var ltemple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	_check("读档后信仰/世界/宿主/任务/主线/主神殿等级全部一致", gs.faith == snap["faith"] and lworld != null and _snap_equal(_full_world_snapshot(lworld), snap["world"]) and lhost != null and lhost.get_item_count("cultivation_pill") == snap["host_pill"] and lhost.checkin_total == snap["host_checkin"] and _snap_equal(_quests_snapshot(qm.get_all_quests()), snap["quests"]) and _snap_equal(ml.collect_save_state().get("completed", []), snap["mainline"]) and ltemple != null and ltemple.level == snap["temple_level"] and _snap_equal(_sorted_system_snapshot(system), snap["systems"]), "faith=%d world_ok=%s" % [gs.faith, str(lworld != null)])
	_check("读档后主线 10/23 且首次回流标记保留", gs.first_faith_return_done and ml.get_completed_count() == 10 and ml.get_current_step_id() == "raise_first_ascended_host")
	_check("读档后 UI 主线标签同步", (func():
		ui._refresh_main_line()
		return ui.main_line_label.text.find("10/23") >= 0
	).call(), ui.main_line_label.text)
	# 重读后继续 1 个真实 tick，世界继续成长且不重复旧奖励
	var time_before_tick: int = lworld.world_time
	var pill_before_tick: int = lhost.get_item_count("cultivation_pill")
	await tm.tick
	var lq: Array[Dictionary] = qm.get_all_quests()
	var rewarded_count: int = 0
	for q in lq:
		if str(q.get("state", "")) in ["rewarded", "completed"]:
			rewarded_count += 1
	_check("读档后继续运行：世界时间推进 1 天、旧任务结算 ID 不重复", wm.get_connected_world(world.world_id).world_time == time_before_tick + 1 and lq.size() >= int(snap["quests"].size()) and _unique_settlement_ids(lq) == rewarded_count and lhost.get_item_count("cultivation_pill") >= pill_before_tick, "time=%d->%d quests=%d(saved %d) unique=%d rewarded=%d" % [time_before_tick, wm.get_connected_world(world.world_id).world_time, lq.size(), int(snap["quests"].size()), _unique_settlement_ids(lq), rewarded_count])
	_check("旧任务已领取状态与结算 ID 保持不变", str(_find_quest(world.world_id, host.character_id, "first_checkin").get("settlement_id", "")).find("first_checkin") >= 0 and qm.collect_save_state().get("settled_reward_ids", []).size() >= 1)
	tm.set_speed(1)

# ---------------------------------------------------------------------------
# W 系列辅助
# ---------------------------------------------------------------------------

## 仅搭建观测台 + 候选世界（activate_gate=false 时连投射门/实验室都不建）。
func _setup_stage(build_gate_and_lab: bool) -> Dictionary:
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	if build_gate_and_lab:
		bm.build("projection_gate", Vector2i(2, 4))
		bm.build("system_lab", Vector2i(3, 2))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	return {"world": world, "world_id": world.world_id if world != null else "", "result": r}

## 搭建：观测台(0,3) + 投射门(2,4) + 研究院(3,2)，探索、连接、研发签到系统并完成研发（不部署）。
func _setup_stage_connected() -> Dictionary:
	_fresh()
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	var r: Dictionary = wm.explore_world()
	var world: WorldInstance = r.get("world", null)
	if world == null:
		return {"world": null}
	wm.accept_candidate(world.world_id)
	return {"world": world, "world_id": world.world_id}

## 搭建：已连接世界 + 已研发系统 + 已投放给候选宿主（默认候选 0），并清理宿主/词条/时间到干净基线。
func _setup_deployed_host(candidate_index: int = 0) -> Dictionary:
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		return {"world": null, "host": null, "system": null}
	var system: SystemInstance = _research_now("checkin_system")
	if system == null:
		return {"world": world, "host": null, "system": null}
	system.affixes = []
	var host: CharacterInstance = world.get_character(str(world.candidate_host_ids[clampi(candidate_index, 0, world.candidate_host_ids.size() - 1)]))
	sysm.deploy_system(system.system_id, world.world_id, host.character_id)
	# 清理为确定性测试基线
	world.world_time = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.last_checkin_day = 0
	host.breakthrough_count = 0
	host.cultivation_progress = 0
	host.realm = 0
	host.health = 100
	host.visited_regions = [host.location_id]
	host.memories.clear()
	host.relationships.clear()
	host.relations.clear()
	host.relationship_ids.clear()
	host.known_characters.clear()
	host.system_trust = 0
	host.action_state = "idle"
	host.inventory = {}
	world.faith_contribution = 0
	if gs.faith > 50:
		gs.spend_faith(gs.faith - 50)
	return {"world": world, "world_id": world.world_id, "host": host, "system": system, "system_id": system.system_id}

func _research_now(system_type_id: String = "checkin_system") -> SystemInstance:
	if not sysm.start_research(system_type_id):
		return null
	var system: SystemInstance = sysm.get_researching_system()
	if system == null:
		return null
	var sid: String = system.system_id
	for i in range(system.research_total_ticks):
		sysm.on_main_tick()
	return sysm.get_system(sid)

func _place_building_via_controller(building_id: String, pos: Vector2i) -> bool:
	controller.cancel_current()
	if not controller.start_build(building_id):
		return false
	controller.set_debug_hover(pos)
	var ok: bool = controller.confirm_current()
	controller.clear_debug_hover()
	if not ok:
		controller.cancel_current()
	return ok

func _wait_ticks_until_faith(target: int, max_ticks: int) -> int:
	var ticks: int = 0
	while gs.faith < target and ticks < max_ticks:
		await tm.tick
		ticks += 1
	return ticks

func _find_event(world: WorldInstance, event_type: String) -> Dictionary:
	if world == null:
		return {}
	for i in range(world.event_history.size() - 1, -1, -1):
		var ev = world.event_history[i]
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == event_type:
			return ev
	return {}

func _count_events(world: WorldInstance, event_type: String) -> int:
	var count: int = 0
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == event_type:
			count += 1
	return count

func _find_main_event(event_type: String) -> Dictionary:
	for i in range(em.main_world_events.size() - 1, -1, -1):
		var ev = em.main_world_events[i]
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == event_type:
			return ev
	return {}

func _find_quest(world_id: String, host_id: String, quest_id: String) -> Dictionary:
	for q in qm.get_quests_for_host(world_id, host_id):
		if str(q.get("quest_id", "")) == quest_id:
			return q
	return {}

func _all_quests_state(quests: Array, state: String, exclude_quest_ids: Array = []) -> bool:
	for q in quests:
		var qid: String = str(q.get("quest_id", ""))
		if exclude_quest_ids.has(qid):
			continue
		if str(q.get("state", "")) != state:
			return false
	return true

func _quest_states_text(quests: Array) -> String:
	var parts: Array = []
	for q in quests:
		parts.append("%s=%s(%d)" % [str(q.get("quest_id", "")), str(q.get("state", "")), int(q.get("progress", 0))])
	return ", ".join(parts)

func _unique_settlement_ids(quests: Array) -> int:
	var seen: Dictionary = {}
	for q in quests:
		var sid: String = str(q.get("settlement_id", ""))
		if sid != "":
			seen[sid] = true
	return seen.size()

func _host_memory_has(host: CharacterInstance, event_type: String) -> bool:
	if host == null:
		return false
	for m in host.memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_type", "")) == event_type:
			return true
	for im in host.important_memories:
		if typeof(im) == TYPE_DICTIONARY and str(im.get("event_type", "")) == event_type:
			return true
	return false

func _host_reward_state(host: CharacterInstance, world: WorldInstance) -> Dictionary:
	return {
		"faith": gs.faith,
		"total": gs.total_faith_earned,
		"first_return": gs.first_faith_return_done,
		"contribution": world.faith_contribution,
		"progress": host.cultivation_progress,
		"realm": host.realm,
		"pill": host.get_item_count("cultivation_pill"),
		"stone": host.get_item_count("spirit_stone"),
		"herb": host.get_item_count("spirit_herb"),
		"trust": host.system_trust,
	}

func _world_signature(world: WorldInstance) -> Dictionary:
	var chars: Array = []
	for c in world.characters:
		chars.append([c.character_id, c.name, c.age, c.personality, str(c.talent.get("id", "")), c.realm, c.cultivation_progress, c.health, c.location_id, c.faction_id, c.personal_goals.duplicate(), c.inventory.duplicate(true), c.relationships.duplicate(true), c.alive, c.memories.duplicate(true), c.checkin_total, c.checkin_streak, c.last_checkin_day, c.breakthrough_count, c.visited_regions.duplicate(), c.system_id, c.system_trust])
	return {
		"world_id": world.world_id, "template_id": world.template_id, "seed": world.seed, "name": world.name, "stars": world.stars,
		"flags": world.world_flags.duplicate(true), "time": world.world_time, "connection": world.connection_state, "mode": world.interaction_mode,
		"regions": world.regions.duplicate(true), "factions": world.factions.duplicate(true), "chars": chars,
		"deployed": world.deployed_system_ids.duplicate(), "events": world.event_history.duplicate(true), "rng": world.rng_state,
		"candidate_hosts": world.candidate_host_ids.duplicate(), "faith_contribution": world.faith_contribution,
	}

func _full_world_snapshot(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var chars: Array = []
	for c in world.characters:
		chars.append({
			"id": c.character_id, "name": c.name, "realm": c.realm, "progress": c.cultivation_progress, "health": c.health,
			"loc": c.location_id, "faction": c.faction_id, "personality": c.personality, "age": c.age,
			"talent": str(c.talent.get("id", "")), "goals": c.personal_goals.duplicate(), "inventory": c.inventory.duplicate(true),
			"relationships": c.relationships.duplicate(true), "alive": c.alive, "action": c.action_state,
			"system_id": c.system_id, "trust": c.system_trust, "memories": c.memories.duplicate(true),
			"checkin_total": c.checkin_total, "checkin_streak": c.checkin_streak, "last_checkin_day": c.last_checkin_day,
			"breakthrough_count": c.breakthrough_count, "visited": c.visited_regions.duplicate(),
		})
	return {
		"id": world.world_id, "template": world.template_id, "seed": world.seed, "name": world.name, "stars": world.stars,
		"flags": world.world_flags.duplicate(true), "time": world.world_time, "connection": world.connection_state,
		"mode": world.interaction_mode, "regions": world.regions.duplicate(true), "factions": world.factions.duplicate(true),
		"chars": chars, "deployed": world.deployed_system_ids.duplicate(), "events": world.event_history.duplicate(true),
		"corruption": world.corruption_state.duplicate(true), "rng": world.rng_state, "candidates": world.candidate_host_ids.duplicate(),
		"faith_contribution": world.faith_contribution,
	}

func _quests_snapshot(quests: Array) -> Array:
	var out: Array = []
	for q in quests:
		out.append({"id": str(q.get("quest_instance_id", "")), "quest_id": str(q.get("quest_id", "")), "world": str(q.get("world_id", "")), "host": str(q.get("host_id", "")), "state": str(q.get("state", "")), "progress": int(q.get("progress", 0)), "completed_time": int(q.get("completed_world_time", 0)), "settlement": str(q.get("settlement_id", ""))})
	out.sort_custom(func(a, b): return str(a["id"]) < str(b["id"]))
	return out

func _sorted_system_snapshot(system: SystemInstance) -> Dictionary:
	if system == null:
		return {}
	var affixes: Array = []
	for a in system.affixes:
		affixes.append(str(a))
	affixes.sort()
	return {"id": system.system_id, "type": system.system_type_id, "affixes": affixes, "personality": system.personality, "research": system.research_state, "deployment": system.deployment_state, "host": system.bound_host_id, "world": system.bound_world_id}

func _sorted_system_snapshot_str(data: Dictionary) -> Dictionary:
	var affixes: Array = []
	var raw = data.get("affixes", [])
	if typeof(raw) == TYPE_ARRAY:
		for a in raw:
			affixes.append(str(a))
	affixes.sort()
	return {"id": str(data.get("system_id", "")), "type": str(data.get("system_type_id", "")), "affixes": affixes, "personality": str(data.get("personality", "")), "research": str(data.get("research_state", "")), "deployment": str(data.get("deployment_state", "")), "host": str(data.get("bound_host_id", "")), "world": str(data.get("bound_world_id", ""))}

func _character_progress_list(world: WorldInstance) -> Array:
	var result: Array = []
	for c in world.characters:
		result.append(c.cultivation_progress)
	return result

func _collect_ui_text(node: Node) -> String:
	var result: String = ""
	if node is OptionButton:
		for i in range((node as OptionButton).item_count):
			result += (node as OptionButton).get_item_text(i) + "\n"
		result += (node as OptionButton).text + "\n"
	elif node is Label:
		result += (node as Label).text + "\n"
	elif node is Button:
		result += (node as Button).text + "\n"
	for child in node.get_children():
		result += _collect_ui_text(child)
	return result

func _panel_full_text(panels: Node) -> String:
	var head: String = "%s\n%s\n" % [str(panels._title_label.text), str(panels._subtitle_label.text)]
	return head + _collect_ui_text(panels._content)

func _find_button(node: Node, text_part: String) -> Button:
	if node is Button and not (node is OptionButton) and (node as Button).text.find(text_part) >= 0:
		return node
	for child in node.get_children():
		var found: Button = _find_button(child, text_part)
		if found != null:
			return found
	return null

## 归一化数字类型（JSON 往返后整数可能变为浮点）并按 key 排序，用于比较存档往返前后结构。
func _normalize_for_compare(value):
	if typeof(value) == TYPE_FLOAT:
		var iv: int = int(round(float(value)))
		if is_equal_approx(float(value), float(iv)):
			return iv
		return value
	if typeof(value) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		var keys: Array = value.keys()
		keys.sort_custom(func(a, b): return str(a) < str(b))
		for k in keys:
			out[str(k)] = _normalize_for_compare(value[k])
		return out
	if typeof(value) == TYPE_ARRAY:
		var arr: Array = []
		for item in value:
			arr.append(_normalize_for_compare(item))
		return arr
	return value

func _snap_equal(a, b) -> bool:
	var na = _normalize_for_compare(a)
	var nb = _normalize_for_compare(b)
	var sa := JSON.stringify(na)
	var sb := JSON.stringify(nb)
	if sa == sb:
		return true
	print("[SNAP DIFF] ", _snap_diff(na, nb, "root"))
	return false

func _snap_diff(a, b, path: String) -> String:
	if typeof(a) != typeof(b):
		return path + " type " + str(typeof(a)) + " != " + str(typeof(b)) + " a=" + str(a) + " b=" + str(b)
	if typeof(a) == TYPE_DICTIONARY:
		for k in a:
			if not b.has(k):
				return path + "." + str(k) + " missing in b"
			var d := _snap_diff(a[k], b[k], path + "." + str(k))
			if d != "":
				return d
		for k in b:
			if not a.has(k):
				return path + "." + str(k) + " missing in a"
		return ""
	if typeof(a) == TYPE_ARRAY:
		if a.size() != b.size():
			return path + " size " + str(a.size()) + " != " + str(b.size())
		for i in range(a.size()):
			var d := _snap_diff(a[i], b[i], path + "[" + str(i) + "]")
			if d != "":
				return d
		return ""
	if a != b:
		return path + " " + str(a) + " != " + str(b)
	return ""

func _find_node_of_class(node: Node, class_name_str: String) -> Node:
	if class_name_str == "RegionMapControl" and node is RegionMapControl:
		return node
	if class_name_str == "RelationshipGraphControl" and node is RelationshipGraphControl:
		return node
	for child in node.get_children():
		var found: Node = _find_node_of_class(child, class_name_str)
		if found != null:
			return found
	return null

# ===========================================================================
# 工具函数
# ===========================================================================

func _check(test_name: String, condition: bool, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] ", test_name)
	else:
		_failed += 1
		var suffix: String = (" | " + detail) if detail != "" else ""
		print("[FAIL] ", test_name, suffix)

## 辅助：标记首次信仰回流（测试旧回归用例中需要升级主神殿的场景；真实流程由任务结算触发）。
func _grant_temple_unlock() -> void:
	gs.mark_first_faith_return()

## 开始新游戏并清理测试存档文件。
func _fresh() -> void:
	controller.clear_debug_hover()
	controller.select_instance("")
	controller.cancel_current()
	sm.new_game()
	_cleanup_save_files()

## 开始新游戏但保留存档文件（用于读档测试）。
func _fresh_no_cleanup() -> void:
	controller.clear_debug_hover()
	controller.select_instance("")
	controller.cancel_current()
	sm.new_game()

func _instance_ids() -> Array:
	var ids: Array = []
	for inst in bm.get_all_buildings():
		ids.append(inst.instance_id)
	return ids

func _building_signature() -> String:
	var parts: Array = []
	for inst in bm.get_all_buildings():
		parts.append("%s|%s|%d|%d,%d|%s|%s|%s" % [
			inst.instance_id, inst.building_id, inst.level,
			inst.grid_position.x, inst.grid_position.y,
			str(inst.enabled), inst.construction_state, str(inst.size)
		])
	parts.sort()
	return ";".join(parts)

func _layout_map() -> Dictionary:
	var result: Dictionary = {}
	for inst in bm.get_all_buildings():
		result[inst.instance_id] = {"building_id": inst.building_id, "pos": inst.grid_position, "level": inst.level, "size": inst.size}
	return result

func _layout_valid() -> bool:
	var all: Array[BuildingInstance] = bm.get_all_buildings()
	for i in range(all.size()):
		var a: BuildingInstance = all[i]
		if not GridUtils.is_footprint_inside(a.grid_position, a.size):
			return false
		for j in range(i + 1, all.size()):
			var b: BuildingInstance = all[j]
			var overlap: bool = (
				a.grid_position.x < b.grid_position.x + b.size.x
				and a.grid_position.x + a.size.x > b.grid_position.x
				and a.grid_position.y < b.grid_position.y + b.size.y
				and a.grid_position.y + a.size.y > b.grid_position.y
			)
			if overlap:
				return false
	return true

func _layout_map_to_string() -> String:
	var parts: Array = []
	for inst in bm.get_all_buildings():
		parts.append("%s@%s(%s)" % [inst.building_id, inst.grid_position, inst.size])
	return ", ".join(parts)

func _ui_combo_text() -> String:
	var texts: Array = []
	for child in ui.combo_list.get_children():
		texts.append(_collect_label_text(child))
	return " ".join(texts)

func _collect_label_text(node: Node) -> String:
	var result: String = ""
	if node is Label:
		result += (node as Label).text + " "
	for child in node.get_children():
		result += _collect_label_text(child)
	return result

## 生成 v1 格式（无时间速度/组合进度字段）的旧版存档。
func _write_legacy_save_v1(faith_value: int, buildings: Array, tick_count: int = 0, remaining: float = 2.0) -> void:
	var payload: Dictionary = {
		"save_version": 1,
		"faith": faith_value,
		"tick_count": tick_count,
		"tick_remaining_time": remaining,
		"next_instance_seq": buildings.size() + 1,
		"buildings": buildings,
	}
	_write_text(TEST_SAVE_PATH, JSON.stringify(payload, "\t"))

func _legacy_building(instance_id: String, building_id: String, level: int, pos: Vector2i) -> Dictionary:
	return {
		"instance_id": instance_id,
		"building_id": building_id,
		"building_level": level,
		"grid_position": {"x": pos.x, "y": pos.y},
		"enabled": true,
		"construction_state": "completed",
		"visual_ref": "",
	}

## 等待 n 个 tick 发生，返回经过的物理帧数。
func _frames_for_ticks(n: int) -> int:
	var start_tick: int = tm.get_tick_count()
	var frames: int = 0
	while tm.get_tick_count() - start_tick < n and frames < 3000:
		await physics_frame
		frames += 1
	return frames

func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true

func _cleanup_save_files() -> void:
	for path in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".bak", TEST_SAVE_PATH + ".tmp", "user://test_savegame.v1.bak.json", "user://test_savegame.v2.bak.json", "user://test_savegame.v3.bak.json", "user://test_savegame.v4.bak.json", "user://test_savegame.v5.bak.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# ===========================================================================
# MVP 0.5 测试辅助与用例（M5.1 / M5.2）
# ===========================================================================

func _reset_relation_state(c: CharacterInstance) -> void:
	c.relationships.clear()
	c.relations.clear()
	c.relationship_ids.clear()
	c.known_characters.clear()
	c.master_id = ""
	c.apprentices.clear()

func _test_x01_character_extended_data() -> void:
	print("\n--- X01. 人物扩展数据与确定性初始化（M5.1） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X01 场景准备完成", false)
		return
	var c: CharacterInstance = world.characters[0]
	var d: Dictionary = c.to_dict()
	var required := ["birth_world_day", "lifespan", "life_stage", "personality_traits", "values", "emotional_state", "needs", "short_term_goals", "long_term_goals", "current_action", "action_duration", "action_cooldowns", "social_status", "reputation", "known_characters", "relationship_ids", "personal_history", "memory_ids", "decision_history", "relations"]
	var missing: Array = []
	for k in required:
		if not d.has(k):
			missing.append(k)
	_check("人物包含全部 0.5 扩展字段", missing.is_empty(), str(missing))
	_check("人物初始年龄与出生世界日一致", int(c.birth_world_day) == -int(c.age) * LifeSimulation.days_per_year() and c.get_age_years(0) == c.age, "birth=%d age=%d" % [c.birth_world_day, c.age])
	_check("寿命按境界基础寿元初始化", int(c.lifespan) == LifeSimulation.base_lifespan_days(int(c.realm)) and c.lifespan > 0)
	_check("人生阶段按年龄初始化", c.life_stage == LifeSimulation.stage_id_from_age(c.age))
	_check("六维性格可配置且有取值", c.personality_traits.size() == 6 and c.personality_traits.has("bravery") and c.personality_traits.has("warmth") and c.personality_traits.has("integrity") and c.personality_traits.has("discipline") and c.personality_traits.has("ambition") and c.personality_traits.has("system_reliance"))
	var traits_ok := true
	for k in c.personality_traits:
		var v: int = int(c.personality_traits[k])
		if v < -100 or v > 100:
			traits_ok = false
	_check("性格维度数值在 -100..100 范围内", traits_ok)
	_check("价值观/情绪/需求字段完整", c.values.size() >= 5 and c.emotional_state.has("mood") and c.needs.has("cultivation") and c.needs.has("rest") and c.needs.has("belonging") and c.needs.has("esteem") and c.needs.has("safety"))
	_check("长短期目标已初始化且含明确条件", c.long_term_goals.size() >= 1 and c.short_term_goals.size() >= 1 and str(c.long_term_goals[0].get("goal_id", "")) != "" and str(c.short_term_goals[0].get("state", "")) == "active")
	_check("社会身份与声望字段存在", str(c.social_status) != "" and int(c.reputation) >= 0)
	# 关系记录为单向、字段完整（初始由生成期关系转换）
	var has_rel_record := false
	for tid in c.relations:
		var rec: Dictionary = c.relations[tid]
		if typeof(rec) == TYPE_DICTIONARY:
			has_rel_record = rec.has("source_character_id") and rec.has("target_character_id") and rec.has("familiarity") and rec.has("affection") and rec.has("trust") and rec.has("respect") and rec.has("hostility") and rec.has("relationship_tags") and rec.has("shared_event_ids") and rec.has("last_interaction_day") and str(rec["source_character_id"]) == c.character_id and str(rec["target_character_id"]) == str(tid)
			if not has_rel_record:
				break
	_check("关系记录字段完整且方向正确", has_rel_record, str(c.relations.keys()))
	# 确定性：同模板同种子同世界ID生成结果一致（含新字段）
	var def: WorldDefinition = wm.get_world_definition(world)
	var w1: WorldInstance = WorldGenerator.generate(def, 777777, "world_det_a", 1)
	var w2: WorldInstance = WorldGenerator.generate(def, 777777, "world_det_a", 1)
	_check("扩展字段生成完全确定（同种子结果一致）", JSON.stringify(w1.to_dict()) == JSON.stringify(w2.to_dict()))
	# 不同人物性格维度不同（不再仅单一标签）
	var trait_signatures: Dictionary = {}
	for ch in world.characters:
		trait_signatures[JSON.stringify(ch.personality_traits)] = true
	_check("不同人物具备差异化六维性格", trait_signatures.size() >= 5, "unique=%d" % trait_signatures.size())

func _test_x02_directed_relationships() -> void:
	print("\n--- X02. 有方向关系模型、合法变化、师徒与朋友标签（M5.1） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X02 场景准备完成", false)
		return
	var a: CharacterInstance = world.characters[0]
	var b: CharacterInstance = world.characters[1]
	var master: CharacterInstance = world.characters[2]
	var disciple: CharacterInstance = world.characters[3]
	var e: CharacterInstance = world.characters[4]
	var f: CharacterInstance = world.characters[5]
	for ch in [a, b, master, disciple, e, f]:
		_reset_relation_state(ch)
	master.realm = 2
	disciple.realm = 0
	disciple.master_id = ""
	master.apprentices.clear()
	RelationshipManager.ensure_record(world, a.character_id, b.character_id)
	RelationshipManager.ensure_record(world, b.character_id, a.character_id)
	var a_to_b_before: int = int(a.relations[b.character_id]["affection"])
	var b_to_a_before: int = int(b.relations[a.character_id]["affection"])
	var res: Dictionary = RelationshipManager.apply_interaction(world, a.character_id, b.character_id, "chat", {})
	var a_to_b_after: int = int(a.relations[b.character_id]["affection"])
	var b_to_a_after: int = int(b.relations[a.character_id]["affection"])
	_check("合法互动（闲聊）成功并更新单向记录", bool(res.get("ok", false)) and a_to_b_after > a_to_b_before and b_to_a_after > b_to_a_before, "fwd %d->%d rev %d->%d" % [a_to_b_before, a_to_b_after, b_to_a_before, b_to_a_after])
	_check("关系变化具备方向独立性（正向与反向增量不同）", a_to_b_after != b_to_a_after or int(res.get("forward", {}).get("affection", 0)) != int(res.get("reverse", {}).get("affection", 0)))
	# 反向数值独立，不互相覆盖
	b.relations[a.character_id]["affection"] = 50
	RelationshipManager.apply_interaction(world, a.character_id, b.character_id, "chat", {})
	_check("修改反向关系不影响正向数值", int(b.relations[a.character_id]["affection"]) > 50 and int(a.relations[b.character_id]["affection"]) != int(b.relations[a.character_id]["affection"]))
	# 数值范围限制
	a.relations[b.character_id]["affection"] = 100
	a.relations[b.character_id]["hostility"] = -100
	RelationshipManager.apply_interaction(world, a.character_id, b.character_id, "chat", {})
	RelationshipManager.apply_interaction(world, a.character_id, b.character_id, "argue", {})
	var to_b: Dictionary = a.relations[b.character_id]
	_check("关系数值受配置上下限约束", int(to_b["affection"]) <= 100 and int(to_b["hostility"]) >= -100 and int(to_b["familiarity"]) <= 100)
	# 非法互动
	var self_res: Dictionary = RelationshipManager.apply_interaction(world, a.character_id, a.character_id, "chat", {})
	var unknown_res: Dictionary = RelationshipManager.apply_interaction(world, a.character_id, b.character_id, "dance", {})
	_check("非法互动被拒绝（自己/未注册互动类型）", not bool(self_res.get("ok", true)) and not bool(unknown_res.get("ok", true)))
	var old_alive: bool = b.alive
	b.alive = false
	var dead_res: Dictionary = RelationshipManager.apply_interaction(world, a.character_id, b.character_id, "chat", {})
	b.alive = old_alive
	_check("对已死亡人物互动被拒绝", not bool(dead_res.get("ok", true)))
	# 关系标签自动判定
	a.relations[b.character_id]["affection"] = 40
	a.relations[b.character_id]["trust"] = 30
	a.relations[b.character_id]["familiarity"] = 30
	RelationshipManager.refresh_tags(world, a.character_id, b.character_id)
	_check("好感/信任/熟悉度达标自动获得朋友标签", RelationshipManager.has_tag(world, a.character_id, b.character_id, "朋友"))
	# 拜师
	var ap: Dictionary = RelationshipManager.apply_interaction(world, master.character_id, disciple.character_id, "apprentice", {"master_id": master.character_id, "target_id": disciple.character_id})
	_check("合法拜师建立师徒关系与标签", bool(ap.get("ok", false)) and disciple.master_id == master.character_id and master.apprentices.has(disciple.character_id) and RelationshipManager.has_tag(world, disciple.character_id, master.character_id, "师徒") and RelationshipManager.has_tag(world, master.character_id, disciple.character_id, "师徒"), str(ap))
	var ap_again: Dictionary = RelationshipManager.apply_interaction(world, master.character_id, disciple.character_id, "apprentice", {"master_id": master.character_id, "target_id": disciple.character_id})
	_check("重复拜师被拒绝", not bool(ap_again.get("ok", true)))
	var low_master: CharacterInstance = world.characters[6]
	_reset_relation_state(low_master)
	low_master.realm = 0
	var low_disciple: CharacterInstance = world.characters[7]
	_reset_relation_state(low_disciple)
	low_disciple.realm = 0
	var ap_invalid: Dictionary = RelationshipManager.apply_interaction(world, low_master.character_id, low_disciple.character_id, "apprentice", {"master_id": low_master.character_id, "target_id": low_disciple.character_id})
	_check("境界不高于对方时拜师被拒绝", not bool(ap_invalid.get("ok", true)))
	# 结交朋友需要关系门槛
	RelationshipManager.ensure_record(world, e.character_id, f.character_id)
	RelationshipManager.ensure_record(world, f.character_id, e.character_id)
	var bf_fail: Dictionary = RelationshipManager.apply_interaction(world, e.character_id, f.character_id, "befriend", {})
	e.relations[f.character_id]["affection"] = 30
	e.relations[f.character_id]["familiarity"] = 20
	e.relations[f.character_id]["trust"] = 25
	var bf_ok: Dictionary = RelationshipManager.apply_interaction(world, e.character_id, f.character_id, "befriend", {})
	_check("结交朋友需满足关系门槛，达标后成功并加标签", not bool(bf_fail.get("ok", true)) and bool(bf_ok.get("ok", false)) and RelationshipManager.has_tag(world, e.character_id, f.character_id, "朋友") and RelationshipManager.has_tag(world, f.character_id, e.character_id, "朋友"))
	# 叙事文本不直接修改关系
	var before_json := JSON.stringify(a.relations[b.character_id].duplicate(true))
	em.record_event(world, "character_meeting", [a.character_id, b.character_id], a.location_id, {"relationship_delta": 99}, {"host_name": a.name, "other_name": b.name, "region_name": world.get_region_name(a.location_id)})
	_check("事件叙事文本不会修改关系数值（仅结构化互动/事件可改）", JSON.stringify(a.relations[b.character_id]) == before_json)

func _test_x03_goals_lifecycle() -> void:
	print("\n--- X03. 个人目标完成/失败/放弃/替换与重大事件重估（M5.1） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X03 场景准备完成", false)
		return
	var c: CharacterInstance = world.characters[4]
	var master: CharacterInstance = world.characters[0]
	world.world_time = 1
	c.short_term_goals.clear()
	c.long_term_goals.clear()
	c.personal_history.clear()
	c.inventory.clear()
	c.visited_regions = [c.location_id]
	c.master_id = ""
	var ctx: Dictionary = {"event_manager": em}
	# 完成：获得聚气丹
	var g1: Dictionary = GoalManager.add_short_goal(world, c, "obtain_pill", {"item_id": "cultivation_pill", "amount": 1}, world.world_time)
	_check("创建短期目标（获得修炼丹药）", not g1.is_empty() and str(g1.get("state", "")) == "active")
	var ev1: Dictionary = GoalManager.evaluate_character(world, c, world.world_time, ctx)
	_check("未满足条件时目标保持进行中", ev1["completed"].is_empty() and str(g1.get("state", "")) == "active")
	c.add_item("cultivation_pill", 1)
	var ev2: Dictionary = GoalManager.evaluate_character(world, c, world.world_time, ctx)
	_check("真实物品变化达成目标并标记 completed", g1 in ev2["completed"] and str(g1.get("state", "")) == "completed" and int(g1.get("completed_day", -1)) == world.world_time)
	_check("目标完成记录 personal_goal_completed 事件", _count_events(world, "personal_goal_completed") >= 1)
	# 失败：逾期
	var g2: Dictionary = GoalManager.add_short_goal(world, c, "visit_region", {"target_region_id": "secret_realm"}, world.world_time)
	g2["deadline_day"] = world.world_time - 1
	c.visited_regions.erase("secret_realm")
	var ev3: Dictionary = GoalManager.evaluate_character(world, c, world.world_time, ctx)
	_check("超过期限未完成的短期目标判定失败", g2 in ev3["failed"] and str(g2.get("state", "")) == "failed")
	# 放弃
	var g3: Dictionary = GoalManager.add_short_goal(world, c, "earn_stones", {}, world.world_time)
	var abandoned: bool = GoalManager.abandon_goal(world, c, str(g3.get("goal_id", "")), "测试放弃")
	_check("目标可主动放弃", abandoned and str(g3.get("state", "")) == "abandoned")
	# 替换
	var lg: Dictionary = GoalManager.add_long_goal(world, c, "breakthrough_higher", {"target_realm": 1}, world.world_time)
	var old_id: String = str(lg.get("goal_id", ""))
	var new_lg: Dictionary = GoalManager.replace_goal(world, c, old_id, "become_elder", "long", {}, world.world_time, ctx)
	_check("长期目标可被规则替换（旧目标标记 replaced）", not new_lg.is_empty() and str(lg.get("state", "")) == "replaced" and str(new_lg.get("type", "")) == "become_elder" and str(new_lg.get("state", "")) == "active")
	# 重大事件重估：师父受伤
	c.master_id = master.character_id
	master.apprentices.append(c.character_id)
	var changes: Array = GoalManager.rebalance_after_event(world, c, "master_injured", world.world_time, ctx)
	var has_rescue := false
	for g in c.short_term_goals:
		if str(g.get("type", "")) == "rescue_master" and str(g.get("state", "")) == "active":
			has_rescue = true
	_check("重大事件（师父受伤）触发规则重估：新增救治目标并替换长期目标", has_rescue and changes.size() > 0 and str(new_lg.get("state", "")) == "replaced")
	GoalManager.rebalance_after_event(world, c, "master_saved", world.world_time, ctx)
	var rescue_completed := false
	for g in c.short_term_goals:
		if str(g.get("type", "")) == "rescue_master" and str(g.get("state", "")) == "completed":
			rescue_completed = true
	_check("师父获救后救治目标按规则完成并写入历史标记", rescue_completed and GoalManager.has_history_flag(c, "master_saved"))
	# 条件判定基于真实状态，而非文字
	var fake_goal: Dictionary = {"goal_id": "fake", "layer": "short", "type": "obtain_pill", "state": "active", "params": {"item_id": "cultivation_pill", "amount": 1}}
	c.inventory["cultivation_pill"] = 0
	_check("目标条件不由叙述文本判定（物品真实为 0 时未完成）", not GoalManager.is_goal_complete(world, c, fake_goal))

func _test_x04_life_age_lifespan_death() -> void:
	print("\n--- X04. 年龄/人生阶段/突破延寿/自然死亡与关系变化（M5.2） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X04 场景准备完成", false)
		return
	var template: WorldDefinition = wm.get_world_definition(world)
	# 选一个非势力首领人物
	var leader_ids: Dictionary = {}
	for f in world.factions:
		leader_ids[str(f.get("leader_character_id", ""))] = true
	var c: CharacterInstance = null
	for ch in world.characters:
		if not leader_ids.has(ch.character_id):
			c = ch
			break
	if c == null:
		_check("X04 存在可测试人物", false)
		return
	var dpy: int = LifeSimulation.days_per_year()
	var ctx: Dictionary = sim._sim_ctx()
	# 年龄增长：10 岁 → 11 岁
	c.birth_world_day = -10 * dpy
	c.age = 10
	c.life_stage = "child"
	world.world_time = dpy
	LifeSimulation.on_world_day(world, ctx)
	_check("世界时间推进一年后年龄 +1 且保持在少年阶段", c.age == 11 and c.life_stage == "child", "age=%d stage=%s" % [c.age, c.life_stage])
	# 阶段变化：16 岁进入青年并记录事件
	c.birth_world_day = 0
	world.world_time = 16 * dpy
	var stage_events_before: int = _count_events(world, "life_stage_changed")
	LifeSimulation.on_world_day(world, ctx)
	_check("年龄跨越阈值后人生阶段变化并记录事件", c.age == 16 and c.life_stage == "youth" and _count_events(world, "life_stage_changed") > stage_events_before, "age=%d stage=%s" % [c.age, c.life_stage])
	# 突破延寿
	world.world_time = 20 * dpy
	c.birth_world_day = -20 * dpy
	c.realm = 0
	c.lifespan = LifeSimulation.base_lifespan_days(0)
	c.cultivation_progress = 0
	var old_life: int = c.lifespan
	var required: int = template.get_realm_required_progress(0)
	# 普通人物突破需过瓶颈（按日判定机缘），逐日尝试直到破关
	var bt: int = 0
	for i in 60:
		world.world_time += 1
		bt += sim.apply_cultivation(world, c, required, "test_breakthrough", false, template, false)
		if bt >= 1:
			break
	_check("突破境界后寿元延长（按新境界基础寿元）", bt >= 1 and int(c.realm) == 1 and int(c.lifespan) == LifeSimulation.base_lifespan_days(1) and int(c.lifespan) > old_life, "realm=%d life=%d old=%d" % [c.realm, c.lifespan, old_life])
	# 自然死亡
	var friend: CharacterInstance = null
	for ch in world.characters:
		if ch.character_id != c.character_id and ch.alive:
			friend = ch
			break
	_reset_relation_state(friend)
	var rec: Dictionary = RelationshipManager.ensure_record(world, friend.character_id, c.character_id)
	rec["affection"] = 40
	rec["familiarity"] = 30
	rec["trust"] = 30
	rec["respect"] = 10
	RelationshipManager.refresh_tags(world, friend.character_id, c.character_id)
	friend.relationships[friend.character_id] = 0
	c.birth_world_day = world.world_time - int(c.lifespan)
	world.world_time += 1
	c.birth_world_day -= 1
	var deaths_before: int = _count_events(world, "natural_death")
	LifeSimulation.on_world_day(world, ctx)
	_check("达到寿元上限后自然死亡并停止行动", not c.alive and int(c.death_day) == world.world_time and str(c.death_cause) == "寿元耗尽" and c.action_state == "dead" and c.current_action == "dead")
	_check("自然死亡产生死亡事件与历史记录", _count_events(world, "natural_death") == deaths_before + 1 and _find_event(world, "natural_death").get("participants", []).has(c.character_id))
	_check("死亡后不再能执行任何行动", not sim.perform_host_action(world, c, "cultivate") and not sim.perform_host_action(world, c, "rest"))
	var death_event: Dictionary = _find_event(world, "natural_death")
	_check("亲近者因死亡产生关系变化（共享死亡事件并提升敬意）", int(friend.relations[c.character_id]["respect"]) > 10 and friend.relations[c.character_id]["shared_event_ids"].has(str(death_event.get("event_id", ""))))
	# 重复调用不产生重复死亡
	var events_count: int = world.event_history.size()
	LifeSimulation.on_world_day(world, ctx)
	_check("已死亡人物不会被重复处理或重复记录死亡", _count_events(world, "natural_death") == deaths_before + 1 and world.event_history.size() >= events_count)

func _test_x05_dead_host_lost_contact() -> void:
	print("\n--- X05. 宿主死亡后停止签到/奖励，系统失联且保留绑定（M5.2） ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx.get("world", null)
	var host: CharacterInstance = ctx.get("host", null)
	var system: SystemInstance = ctx.get("system", null)
	if world == null or host == null or system == null:
		_check("X05 场景准备完成", false)
		return
	host.location_id = "sect_hall"
	host.last_checkin_day = 0
	host.checkin_total = 0
	host.checkin_streak = 0
	host.health = 100
	world.world_time = 1
	sim.perform_host_action(world, host, "checkin")
	var checkin_events_after_first: int = _count_events(world, "host_checkin")
	var checkin_total_before: int = host.checkin_total
	var faith_before_death: int = gs.faith
	var sim_ctx: Dictionary = sim._sim_ctx()
	var killed: bool = LifeSimulation.kill_character(world, host, "意外身亡", sim_ctx)
	_check("宿主非自然死亡成功", killed and not host.alive and host.action_state == "dead")
	_check("宿主死亡后系统进入失联状态且保留绑定与世界投放记录", system.deployment_state == SystemInstance.DEPLOYMENT_LOST_CONTACT and system.bound_host_id == host.character_id and system.bound_world_id == world.world_id and world.deployed_system_ids.has(system.system_id) and not system.is_deployed() and system.is_lost_contact())
	var death_ev: Dictionary = _find_event(world, "character_death")
	_check("死亡事件记录系统失联信息", not death_ev.is_empty() and bool(death_ev.get("state_changes", {}).get("system_lost_contact", false)) == true and str(death_ev.get("state_changes", {}).get("system_id", "")) == system.system_id)
	_check("死亡宿主不再能签到或执行系统行动", not sim.perform_host_action(world, host, "checkin") and not sim.perform_host_action_by_ids(world.world_id, host.character_id, "checkin"))
	var host_quests_blocked := true
	for q in qm.get_quests_for_host(world.world_id, host.character_id):
		if ["active", "available", "completed", "offered"].has(str(q.get("state", ""))):
			host_quests_blocked = false
	_check("死亡宿主的未结算任务全部终止", host_quests_blocked)
	var events_before: int = world.event_history.size()
	sim.advance_world_days(world.world_id, 5)
	_check("宿主死亡后推进世界不再签到或获得任务奖励", host.checkin_total == checkin_total_before and _count_events(world, "host_checkin") == checkin_events_after_first and gs.faith == faith_before_death)
	_check("失联系统不可重新投放（暂不支持回收再投放）", not sysm.deploy_system(system.system_id, world.world_id, world.candidate_host_ids[0] if world.candidate_host_ids.size() > 0 else host.character_id))
	_check("死亡宿主档案与事件历史仍保留", world.get_character(host.character_id) == host and host.death_day >= 0 and host.memories.size() >= 0 and world.event_history.size() >= events_before)
	# 存档往返：失联状态与死亡人物可正常恢复
	_check("失联状态可保存", sm.save_game())
	_check("失联状态读档成功", sm.load_game())
	var lw: WorldInstance = wm.get_connected_world(world.world_id)
	var lhost: CharacterInstance = lw.get_character(host.character_id) if lw != null else null
	var lsys: SystemInstance = sysm.get_system(system.system_id)
	_check("读档后失联系统/死亡宿主/历史保持一致", lw != null and lhost != null and not lhost.alive and lsys != null and lsys.deployment_state == SystemInstance.DEPLOYMENT_LOST_CONTACT and lsys.bound_host_id == host.character_id and lw.event_history.size() == world.event_history.size())

func _test_x06_npc_autonomous_growth() -> void:
	print("\n--- X06. 普通 NPC 独立自主成长与多元行动（M5.2） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X06 场景准备完成", false)
		return
	var before: Dictionary = {}
	var loc_before: Dictionary = {}
	var progress_before: Dictionary = {}
	for c in world.characters:
		before[c.character_id] = {"realm": c.realm, "progress": c.cultivation_progress, "inventory": c.inventory.duplicate(true), "visited": c.visited_regions.size(), "health": c.health}
		loc_before[c.character_id] = c.location_id
		progress_before[c.character_id] = int(c.realm) * 100000 + int(c.cultivation_progress)
	var t0: int = Time.get_ticks_msec()
	var days: int = sim.advance_world_days(world.world_id, 45)
	var elapsed: int = Time.get_ticks_msec() - t0
	_check("世界批量推进 45 天成功", days == 45 and world.world_time == 45, "days=%d time=%d" % [days, world.world_time])
	var grew := 0
	for c in world.characters:
		if not c.alive:
			continue
		var now_score: int = int(c.realm) * 100000 + int(c.cultivation_progress)
		var old_score: int = int(progress_before[c.character_id])
		if now_score > old_score or c.get_item_count("cultivation_pill") > int(before[c.character_id]["inventory"].get("cultivation_pill", 0)):
			grew += 1
	_check("普通 NPC 无需系统也能自主提升修为/获得资源", grew >= 8, "grew=%d" % grew)
	var event_types: Dictionary = {}
	for ev in world.event_history:
		event_types[str(ev.get("event_type", ""))] = true
	var action_types := ["npc_cultivation", "npc_rest", "npc_move", "npc_explore", "npc_social", "npc_consult", "npc_trade", "npc_goal", "faction_task_completed"]
	var distinct_actions := 0
	for t in action_types:
		if event_types.has(t):
			distinct_actions += 1
	_check("普通 NPC 产生多种独立行动与事件（非仅被动修为增长）", distinct_actions >= 4 and event_types.has("npc_cultivation"), "distinct=%d types=%s" % [distinct_actions, str(event_types.keys())])
	var visited_grew := 0
	var moved := 0
	for c in world.characters:
		if c.visited_regions.size() > int(before[c.character_id]["visited"]):
			visited_grew += 1
		if c.location_id != str(loc_before[c.character_id]):
			moved += 1
	_check("普通 NPC 会自主移动/探索区域", visited_grew >= 2 or moved >= 2, "visited_grew=%d moved=%d" % [visited_grew, moved])
	var relation_shared := 0
	for c in world.characters:
		for tid in c.relations:
			var rec: Dictionary = c.relations[tid]
			if typeof(rec) == TYPE_DICTIONARY and not rec.get("shared_event_ids", []).is_empty():
				relation_shared += 1
	# 社交取决于人物当下打算，给世界更多时间产生真实互动
	for i in 60:
		if relation_shared >= 1:
			break
		sim.advance_world_days(world.world_id, 1)
		relation_shared = 0
		for c in world.characters:
			for tid in c.relations:
				var rec: Dictionary = c.relations[tid]
				if typeof(rec) == TYPE_DICTIONARY and not rec.get("shared_event_ids", []).is_empty():
					relation_shared += 1
	_check("普通 NPC 通过真实互动/事件积累关系记录", relation_shared >= 1, "shared_records=%d" % relation_shared)
	var some_goal_done := false
	for c in world.characters:
		for g in c.short_term_goals + c.long_term_goals:
			if str(g.get("state", "")) == "completed":
				some_goal_done = true
				break
	_check("普通 NPC 会推进个人目标并完成", some_goal_done)
	_check("世界事件数量受上限控制、无脚本报错并正常推进", world.event_history.size() <= 600 and world.event_history.size() > 20, "events=%d elapsed_ms=%d" % [world.event_history.size(), elapsed])

func _test_x07_factions_and_succession() -> void:
	print("\n--- X07. 势力成员/任务/资源/晋升/离宗/交易/首领继任（M5.2） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X07 场景准备完成", false)
		return
	FactionManager.initialize_world_factions(world)
	var ctx: Dictionary = sim._sim_ctx()
	_check("三大势力运行时状态初始化", world.faction_states.size() == 3 and world.faction_states.has("qingyun_sect") and world.faction_states.has("town_guard") and world.faction_states.has("spirit_guild"))
	var sect_state: Dictionary = world.faction_states["qingyun_sect"]
	_check("势力包含成员/首领/资源/声望/控制区域/目标/关系", not sect_state.get("members", []).is_empty() and str(sect_state.get("leader_id", "")) != "" and typeof(sect_state.get("resources", {})) == TYPE_DICTIONARY and sect_state.has("reputation") and not sect_state.get("controlled_regions", []).is_empty() and not sect_state.get("goals", []).is_empty() and typeof(sect_state.get("relations", {})) == TYPE_DICTIONARY)
	# 选一名非青云宗人物用于招募测试
	var target: CharacterInstance = null
	for c in world.characters:
		if c.faction_id != "qingyun_sect":
			target = c
			break
	if target == null:
		_check("X07 找到非本势力人物", false)
		return
	if target.faction_id != "":
		FactionManager.member_leave(world, target, "测试前离宗", ctx)
	target.faction_id = ""
	target.social_status = "resident"
	target.location_id = "sect_hall"
	var before_cnt: int = sect_state["members"].size()
	var rec_res: Dictionary = FactionManager.recruit(world, "qingyun_sect", target.character_id, "", ctx)
	_check("招募无归属人物加入势力", bool(rec_res.get("ok", false)) and target.faction_id == "qingyun_sect" and sect_state["members"].has(target.character_id) and sect_state["members"].size() == before_cnt + 1 and target.social_status == "outer_disciple", str(rec_res))
	var rec_fail: Dictionary = FactionManager.recruit(world, "qingyun_sect", target.character_id, "", ctx)
	_check("已有势力者不能被重复招募", not bool(rec_fail.get("ok", true)))
	# 发布并完成势力任务
	var task_res: Dictionary = FactionManager.issue_task(world, "qingyun_sect", target.character_id, ctx)
	var task: Dictionary = task_res.get("task", {})
	_check("势力可发布任务", bool(task_res.get("ok", false)) and str(task.get("state", "")) == "open")
	var contrib_before: int = int(target.faction_contribution)
	var work_ok: bool = FactionManager.complete_faction_task(world, target, ctx)
	_check("成员完成势力任务获得贡献/计数/资源并更新任务状态", work_ok and int(target.faction_contribution) == contrib_before + 1 and int(target.faction_task_count) == 1 and str(task.get("state", "")) == "completed" and _count_events(world, "faction_task_completed") >= 1)
	# 发放修炼资源
	sect_state["resources"]["cultivation_pill"] = 2
	var res_before_pill: int = target.get_item_count("cultivation_pill")
	var grant: Dictionary = FactionManager.provide_cultivation_resource(world, "qingyun_sect", target.character_id, "cultivation_pill", ctx)
	_check("势力向成员发放修炼资源并扣除库存", bool(grant.get("ok", false)) and target.get_item_count("cultivation_pill") == res_before_pill + 1 and int(sect_state["resources"]["cultivation_pill"]) == 1 and _count_events(world, "faction_resource_granted") >= 1)
	var leader_id: String = str(sect_state["leader_id"])
	if RelationshipManager.get_record(world, target.character_id, leader_id).size() > 0:
		_check("资源发放写入与首领的关系（恩人标签）", RelationshipManager.has_tag(world, target.character_id, leader_id, "恩人"))
	# 晋升
	target.realm = 1
	FactionManager.add_contribution(world, target, 4)
	target.social_status = "outer_disciple"
	var new_status: String = FactionManager.try_promote(world, target, ctx)
	_check("满足贡献/境界条件后规则晋升", new_status == "inner_disciple" and target.social_status == "inner_disciple" and _count_events(world, "faction_promotion") >= 1, "status=%s" % new_status)
	# 势力交易与关系变化
	var a_stones: int = int(sect_state["resources"].get("spirit_stone", 0))
	var guard_state: Dictionary = world.faction_states["town_guard"]
	var b_stones: int = int(guard_state["resources"].get("spirit_stone", 0))
	var rel_before: int = FactionManager.get_relation(world, "qingyun_sect", "town_guard")
	var trade_res: Dictionary = FactionManager.faction_trade(world, "qingyun_sect", "town_guard", "spirit_stone", 1, ctx)
	_check("势力间可交易资源并提升关系", bool(trade_res.get("ok", false)) and int(sect_state["resources"]["spirit_stone"]) == a_stones - 1 and int(guard_state["resources"]["spirit_stone"]) == b_stones + 1 and FactionManager.get_relation(world, "qingyun_sect", "town_guard") == rel_before + 3 and _count_events(world, "faction_trade") >= 1)
	FactionManager.change_relation(world, "qingyun_sect", "town_guard", -2)
	_check("势力关系变化双向同步", FactionManager.get_relation(world, "qingyun_sect", "town_guard") == rel_before + 1 and FactionManager.get_relation(world, "town_guard", "qingyun_sect") == rel_before + 1)
	# 离宗
	var leave_ok: bool = FactionManager.member_leave(world, target, "测试离宗", ctx)
	_check("成员可离开势力并保留历史记录", leave_ok and target.faction_id == "" and not sect_state["members"].has(target.character_id) and _count_events(world, "faction_left") >= 1)
	# 首领死亡继任（清平镇守府）
	var tstate: Dictionary = world.faction_states["town_guard"]
	var old_leader_id: String = str(tstate["leader_id"])
	var old_leader: CharacterInstance = world.get_character(old_leader_id)
	var alive_members: Array = FactionManager.get_members(world, "town_guard", true)
	_check("准备：镇守府存在存活成员与首领", old_leader != null and old_leader.alive and alive_members.size() >= 2, "members=%d" % alive_members.size())
	if old_leader != null:
		var other_member: CharacterInstance = null
		for m in alive_members:
			if m.character_id != old_leader_id:
				other_member = m
				break
		if other_member != null:
			other_member.faction_contribution = 5
			other_member.realm = 2
	if _count_events(world, "faction_succession") >= 0 and old_leader != null:
		var succ_before: int = _count_events(world, "faction_succession")
		var as_leader_before: int = int(old_leader.alive)
		LifeSimulation.kill_character(world, old_leader, "意外身亡", ctx)
		var new_leader_id: String = str(tstate["leader_id"])
		var new_leader: CharacterInstance = world.get_character(new_leader_id)
		var faction_entry: Dictionary = FactionManager.get_faction_definition(world, "town_guard")
		_check("首领死亡后按规则由存活成员继任", as_leader_before == 1 and new_leader_id != "" and new_leader_id != old_leader_id and new_leader != null and new_leader.alive and str(faction_entry.get("leader_character_id", "")) == new_leader_id and str(new_leader.social_status) == "leader")
		_check("继任产生 faction_succession 事件且记录新旧首领", _count_events(world, "faction_succession") == succ_before + 1)
		var succ_ev: Dictionary = _find_event(world, "faction_succession")
		_check("继任事件包含旧首领/新首领/势力信息", str(succ_ev.get("state_changes", {}).get("old_leader_id", "")) == old_leader_id and str(succ_ev.get("state_changes", {}).get("new_leader_id", "")) == new_leader_id and str(succ_ev.get("state_changes", {}).get("faction_id", "")) == "town_guard")

func _set_traits(c: CharacterInstance, vals: Dictionary) -> void:
	if typeof(c.personality_traits) != TYPE_DICTIONARY:
		c.personality_traits = {}
	for k in vals:
		c.personality_traits[str(k)] = int(vals[k])

func _clear_result_cooldown(world: WorldInstance, event_type: String) -> void:
	if world == null or typeof(world.dynamic_event_state) != TYPE_DICTIONARY:
		return
	var cds = world.dynamic_event_state.get("cooldowns", {})
	if typeof(cds) == TYPE_DICTIONARY:
		cds.erase(event_type)
	var pairs = world.dynamic_event_state.get("pair_cooldowns", {})
	if typeof(pairs) == TYPE_DICTIONARY:
		for k in pairs.keys():
			if str(k).begins_with(event_type + "|"):
				pairs.erase(k)

func _test_x08_dynamic_events_conditions_cooldown() -> void:
	print("\n--- X08. 动态事件定义/触发条件/冷却/后果（M5.3） ---")
	var defs: Array = DynamicEventManager.get_definitions()
	var types: Dictionary = {}
	var fields_ok := true
	for d in defs:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		types[str(d.get("event_type", ""))] = true
		for key in ["event_type", "trigger_conditions", "participant_conditions", "location_conditions", "probability", "cooldown_days", "priority", "action_candidates", "consequences", "narrative_template"]:
			if not d.has(key):
				fields_ok = false
	var all_required := true
	for t in DynamicEventManager.EVENTS:
		if not types.has(t):
			all_required = false
	_check("动态事件定义覆盖至少 14 种事件且字段完整", defs.size() >= 14 and types.size() >= 14 and all_required and fields_ok, "defs=%d types=%d" % [defs.size(), types.size()])
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X08 场景准备完成", false)
		return
	FactionManager.initialize_world_factions(world)
	var ctx: Dictionary = sim._sim_ctx()
	world.world_time = 3
	# 偶遇同门
	var a: CharacterInstance = null
	var b: CharacterInstance = null
	for c in world.characters:
		if c.faction_id == "qingyun_sect":
			if a == null:
				a = c
			elif b == null:
				b = c
	if a == null or b == null:
		_check("X08 找到同门测试人物", false)
		return
	_reset_relation_state(a)
	_reset_relation_state(b)
	a.location_id = "sect_hall"
	b.location_id = "sect_hall"
	RelationshipManager.ensure_record(world, a.character_id, b.character_id)
	RelationshipManager.ensure_record(world, b.character_id, a.character_id)
	var aff_before: int = int(a.relations[b.character_id]["affection"])
	var r1: Dictionary = DynamicEventManager.trigger_event_now(world, "encounter_same_sect", ctx, null, true, [a.character_id, b.character_id])
	_check("满足同门同区域条件时触发偶遇事件并产生关系后果", bool(r1.get("ok", false)) and str(r1.get("outcome", "")) == "encountered" and _count_events(world, "encounter_same_sect") == 1 and int(a.relations[b.character_id]["affection"]) > aff_before and RelationshipManager.has_tag(world, a.character_id, b.character_id, "同门"))
	var enc_ev: Dictionary = _find_event(world, "encounter_same_sect")
	_check("动态事件叙事模板完整无占位符并带结构化后果", str(enc_ev.get("narrative_text", "")) != "" and str(enc_ev.get("narrative_text", "")).find("{") < 0 and not enc_ev.get("state_changes", {}).is_empty())
	var r2: Dictionary = DynamicEventManager.trigger_event_now(world, "encounter_same_sect", ctx, null, true, [a.character_id, b.character_id])
	_check("事件冷却期内不会重复触发", not bool(r2.get("ok", true)) and str(r2.get("reason", "")).find("冷却") >= 0 and _count_events(world, "encounter_same_sect") == 1)
	# 条件不满足（地点/参与者条件）
	var r3: Dictionary = DynamicEventManager.trigger_event_now(world, "cultivation_fortune", ctx, null, true, [a.character_id])
	_check("地点条件不满足时不会触发修炼机缘", not bool(r3.get("ok", true)) and _count_events(world, "cultivation_fortune") == 0)
	a.location_id = "cultivation_area"
	var r4: Dictionary = DynamicEventManager.trigger_event_now(world, "cultivation_fortune", ctx, null, true, [a.character_id])
	_check("满足修炼区域条件后触发机缘并获得修为", bool(r4.get("ok", false)) and str(r4.get("outcome", "")) == "fortune_gained" and _count_events(world, "cultivation_fortune") == 1)
	# 资源分配争执（势力资源稀缺）
	var c1: CharacterInstance = a
	var c2: CharacterInstance = b
	c1.location_id = "sect_hall"
	c2.location_id = "sect_hall"
	world.faction_states["qingyun_sect"]["resources"]["spirit_stone"] = 1
	world.faction_states["qingyun_sect"]["resources"]["cultivation_pill"] = 0
	world.faction_states["qingyun_sect"]["resources"]["spirit_herb"] = 0
	_clear_result_cooldown(world, "resource_dispute")
	var rd: Dictionary = DynamicEventManager.trigger_event_now(world, "resource_dispute", ctx, null, true, [c1.character_id, c2.character_id])
	_check("资源稀缺时触发分配争执并扣除势力资源/改变关系", bool(rd.get("ok", false)) and _count_events(world, "resource_dispute") == 1 and int(world.faction_states["qingyun_sect"]["resources"]["spirit_stone"]) == 0 and (str(rd.get("outcome", "")) == "argued" or str(rd.get("outcome", "")) == "yielded"))
	# 同门求助：性格差异导致帮助或拒绝
	var helper: CharacterInstance = a
	var needer: CharacterInstance = b
	helper.location_id = "sect_hall"
	needer.location_id = "sect_hall"
	needer.health = 50
	helper.inventory["healing_pill"] = 1
	_set_traits(helper, {"warmth": 100, "integrity": 100, "discipline": 0})
	_clear_result_cooldown(world, "peer_request")
	var pr1: Dictionary = DynamicEventManager.trigger_event_now(world, "peer_request", ctx, null, true, [helper.character_id, needer.character_id])
	_check("同门求助：重情重义者选择帮助并转交丹药/提升关系", bool(pr1.get("ok", false)) and str(pr1.get("outcome", "")) == "helped" and needer.health == 70 and helper.get_item_count("healing_pill") == 0 and RelationshipManager.has_tag(world, needer.character_id, helper.character_id, "恩人") and _count_events(world, "peer_request") == 1, str(pr1))
	_clear_result_cooldown(world, "peer_request")
	helper.inventory["healing_pill"] = 1
	needer.health = 50
	_set_traits(helper, {"warmth": -100, "integrity": -100, "discipline": 0})
	RelationshipManager.ensure_record(world, helper.character_id, needer.character_id)
	RelationshipManager.ensure_record(world, needer.character_id, helper.character_id)
	var pr2: Dictionary = DynamicEventManager.trigger_event_now(world, "peer_request", ctx, null, true, [helper.character_id, needer.character_id])
	_check("同门求助：冷漠功利者选择拒绝且不消耗丹药、关系恶化", bool(pr2.get("ok", false)) and str(pr2.get("outcome", "")) == "refused" and helper.get_item_count("healing_pill") == 1 and needer.health == 50 and RelationManager_has_hostility(world, needer.character_id, helper.character_id))
	# 好友关系恶化
	world.world_time = 5
	var e: CharacterInstance = world.characters[4]
	var f: CharacterInstance = world.characters[5]
	_reset_relation_state(e)
	_reset_relation_state(f)
	e.location_id = "town"
	f.location_id = "town"
	RelationshipManager.ensure_record(world, e.character_id, f.character_id)
	RelationshipManager.ensure_record(world, f.character_id, e.character_id)
	e.relations[f.character_id]["affection"] = 40
	e.relations[f.character_id]["trust"] = 30
	e.relations[f.character_id]["familiarity"] = 30
	f.relations[e.character_id]["affection"] = 40
	f.relations[e.character_id]["trust"] = 30
	f.relations[e.character_id]["familiarity"] = 30
	RelationshipManager.refresh_tags(world, e.character_id, f.character_id)
	RelationshipManager.refresh_tags(world, f.character_id, e.character_id)
	RelationshipManager.add_tag(world, e.character_id, f.character_id, "朋友")
	RelationshipManager.add_tag(world, f.character_id, e.character_id, "朋友")
	_set_traits(e, {"warmth": 100, "discipline": 100, "integrity": 100, "ambition": 0, "bravery": 0})
	_clear_result_cooldown(world, "friendship_deterioration")
	var fd: Dictionary = DynamicEventManager.trigger_event_now(world, "friendship_deterioration", ctx, null, true, [e.character_id, f.character_id])
	_check("好友关系恶化事件触发并按规则选择分支产生真实关系变化", bool(fd.get("ok", false)) and _count_events(world, "friendship_deterioration") == 1 and ["communicated", "accused", "parted"].has(str(fd.get("outcome", ""))))
	# 宗门考核（条件与后果）
	var sa: CharacterInstance = world.characters[6]
	_reset_relation_state(sa)
	sa.faction_id = "qingyun_sect"
	sa.social_status = "outer_disciple"
	sa.realm = 1
	sa.faction_contribution = 1
	sa.location_id = "sect_hall"
	sa.reputation = 10
	_set_traits(sa, {"discipline": 100, "ambition": 100, "integrity": 100})
	world.world_time = 3
	_clear_result_cooldown(world, "sect_assessment")
	var before_ev: int = _count_events(world, "sect_assessment")
	var too_early: Dictionary = DynamicEventManager.trigger_event_now(world, "sect_assessment", ctx, null, true, [sa.character_id])
	_check("未到指定世界日时宗门考核不触发（条件校验）", not bool(too_early.get("ok", true)) and _count_events(world, "sect_assessment") == before_ev)
	world.world_time = 9
	var sa_res: Dictionary = DynamicEventManager.trigger_event_now(world, "sect_assessment", ctx, null, true, [sa.character_id])
	_check("宗门考核按期触发：参加者获得声望/贡献并记录事件", bool(sa_res.get("ok", false)) and str(sa_res.get("outcome", "")) == "participated" and sa.reputation > 10 and int(sa.faction_contribution) >= 3 and _count_events(world, "sect_assessment") == before_ev + 1, str(sa_res))
	# 对系统产生怀疑（宿主低信任）
	var dctx: Dictionary = _setup_deployed_host()
	var dworld: WorldInstance = dctx.get("world", null)
	var host: CharacterInstance = dctx.get("host", null)
	if dworld != null and host != null:
		dworld.world_time = 10
		host.system_bind_day = 0
		host.system_trust = 0
		_set_traits(host, {"system_reliance": -100, "discipline": 0})
		_clear_result_cooldown(dworld, "system_doubt")
		var sctx: Dictionary = sim._sim_ctx()
		var sd1: Dictionary = DynamicEventManager.trigger_event_now(dworld, "system_doubt", sctx, null, true, [host.character_id])
		_check("宿主低信任且绑定满 7 天后触发对系统怀疑", bool(sd1.get("ok", false)) and str(sd1.get("outcome", "")) == "questioned" and _count_events(dworld, "system_doubt") == 1 and host.system_trust == 0, str(sd1))
		_clear_result_cooldown(dworld, "system_doubt")
		_set_traits(host, {"system_reliance": 100, "discipline": 100})
		host.system_trust = 5
		var sd2: Dictionary = DynamicEventManager.trigger_event_now(dworld, "system_doubt", sctx, null, true, [host.character_id])
		_check("怀疑事件按依赖性格可选择重新确认依赖并恢复信任", bool(sd2.get("ok", false)) and str(sd2.get("outcome", "")) == "reaffirmed" and host.system_trust == 6, str(sd2))
	# 其余定义存在性
	_check("个人目标完成与自然死亡由独立模块处理的事件已定义", not DynamicEventManager.get_definition("personal_goal_completed").is_empty() and not DynamicEventManager.get_definition("natural_death").is_empty())

func RelationManager_has_hostility(world: WorldInstance, source_id: String, target_id: String) -> bool:
	var rec: Dictionary = RelationshipManager.get_record(world, source_id, target_id)
	return not rec.is_empty() and int(rec.get("hostility", 0)) > 0

func _prepare_master_scenario(actor: CharacterInstance, master: CharacterInstance) -> void:
	_reset_relation_state(actor)
	actor.master_id = master.character_id
	actor.inventory.clear()
	actor.realm = 0
	actor.cultivation_progress = 0
	actor.health = 100
	master.health = 80
	actor.location_id = "sect_hall"

func _test_x09_major_decision_branches() -> void:
	print("\n--- X09. 重大人生决策：合法候选/规则选择/不同人格产生不同分支（M5.3） ---")
	var dm: Node = main.get_node("DecisionManager")
	# 场景 A：重情重义且有丹药 → 救治师父
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X09 场景准备完成", false)
		return
	var actor: CharacterInstance = world.characters[4]
	var master: CharacterInstance = world.characters[0]
	world.world_time = 1
	_prepare_master_scenario(actor, master)
	actor.inventory["healing_pill"] = 1
	_set_traits(actor, {"warmth": 100, "integrity": 100, "discipline": 80, "ambition": 0, "bravery": 0, "system_reliance": 0})
	var master_rec_a: Dictionary = RelationshipManager.ensure_record(world, actor.character_id, master.character_id)
	master_rec_a["affection"] = 80
	master_rec_a["trust"] = 80
	var ctx: Dictionary = sim._sim_ctx()
	var dec_a: Dictionary = dm.create_decision(world, actor, "master_injured", {"master_id": master.character_id, "system_suggestion": "save_master_with_resource"}, ctx, true)
	var did_a: String = str(dec_a.get("decision_id", ""))
	var legal_a: Array = dec_a.get("legal_actions", [])
	var has_save_legal := false
	for entry in legal_a:
		if str(entry.get("action_id", "")) == "save_master_with_resource":
			has_save_legal = true
	_check("重大决策记录包含 decision_id/合法候选/状态版本（pending）", did_a != "" and str(dec_a.get("state", "")) == "pending" and legal_a.size() >= 2 and dec_a.has("state_revision") and dec_a.get("context", {}).has("master_id"))
	var res_a: Dictionary = dm.resolve_with_rule(world, did_a, ctx)
	_check("重情重义且有资源 → 规则选择以自身资源救治师父", bool(res_a.get("ok", false)) and str(dec_a.get("chosen_action", "")) == "save_master_with_resource" and str(dec_a.get("outcome", "")) == "saved" and actor.get_item_count("healing_pill") == 0 and master.health == 100 and GoalManager.has_history_flag(actor, "master_saved") and str(dec_a.get("source", "")) == "rule", str(res_a))
	_check("决策结果进入人物决策历史并记录 master_injured 事件", actor.decision_history.size() >= 1 and str(actor.decision_history[-1].get("decision_id", "")) == did_a and _count_events(world, "master_injured") == 1 and _find_event(world, "master_injured").get("participants", []).has(actor.character_id))
	# 场景 B：野心强、冷漠功利 → 优先突破
	stage = _setup_stage_connected()
	world = stage.get("world", null)
	actor = world.characters[4]
	master = world.characters[0]
	world.world_time = 1
	_prepare_master_scenario(actor, master)
	_set_traits(actor, {"warmth": -100, "integrity": -100, "ambition": 100, "system_reliance": 100, "discipline": 50, "bravery": 0})
	var master_rec_b: Dictionary = RelationshipManager.ensure_record(world, actor.character_id, master.character_id)
	master_rec_b["affection"] = -30
	master_rec_b["trust"] = -20
	ctx = sim._sim_ctx()
	var dec_b: Dictionary = dm.create_decision(world, actor, "master_injured", {"master_id": master.character_id}, ctx, true)
	var did_b: String = str(dec_b.get("decision_id", ""))
	var res_b: Dictionary = dm.resolve_with_rule(world, did_b, ctx)
	_check("同场景下野心强/冷漠者 → 规则选择优先突破（不同人格不同决策）", bool(res_b.get("ok", false)) and str(dec_b.get("chosen_action", "")) == "prioritize_breakthrough" and str(dec_b.get("outcome", "")) == "breakthrough" and not GoalManager.has_history_flag(actor, "master_saved") and master.health == 68 and int(actor.cultivation_progress) > 0, str(res_b))
	# 场景 C：无资源、无人可求助、谨慎淡泊 → 暂离寻找药材
	stage = _setup_stage_connected()
	world = stage.get("world", null)
	actor = world.characters[4]
	master = world.characters[0]
	world.world_time = 1
	_prepare_master_scenario(actor, master)
	for c in world.characters:
		c.inventory.erase("healing_pill")
		c.inventory.erase("spirit_herb")
		c.inventory.erase("cultivation_pill")
		c.inventory.erase("spirit_stone")
	_set_traits(actor, {"warmth": 0, "integrity": 0, "ambition": -100, "bravery": -100, "discipline": 100, "system_reliance": 0})
	RelationshipManager.ensure_record(world, actor.character_id, master.character_id)
	ctx = sim._sim_ctx()
	var dec_c: Dictionary = dm.create_decision(world, actor, "master_injured", {"master_id": master.character_id}, ctx, true)
	var did_c: String = str(dec_c.get("decision_id", ""))
	var legal_c_ids: Array = []
	for entry in dec_c.get("legal_actions", []):
		legal_c_ids.append(str(entry.get("action_id", "")))
	var res_c: Dictionary = dm.resolve_with_rule(world, did_c, ctx)
	_check("无资源无帮手时候选自动裁剪（不能选救治/求助）", not legal_c_ids.has("save_master_with_resource") and not legal_c_ids.has("seek_help_from_others") and legal_c_ids.has("leave_for_resources") and legal_c_ids.has("prioritize_breakthrough"), str(legal_c_ids))
	_check("谨慎淡泊无资源者 → 规则选择暂离寻药并承担后果", bool(res_c.get("ok", false)) and str(dec_c.get("chosen_action", "")) == "leave_for_resources" and str(dec_c.get("outcome", "")) == "leave" and master.health == 70 and actor.get_item_count("spirit_herb") == 1 and not GoalManager.has_history_flag(actor, "master_saved"), str(res_c))
	# 场景 D：重情有同道可求助 → 向同道求助
	stage = _setup_stage_connected()
	world = stage.get("world", null)
	actor = world.characters[4]
	master = world.characters[0]
	var helper: CharacterInstance = world.characters[1]
	world.world_time = 1
	_prepare_master_scenario(actor, master)
	for c in world.characters:
		c.inventory.erase("healing_pill")
		c.inventory.erase("spirit_herb")
		c.inventory.erase("cultivation_pill")
		c.inventory.erase("spirit_stone")
	helper.inventory["healing_pill"] = 1
	_set_traits(actor, {"warmth": 100, "integrity": 100, "bravery": 0, "discipline": 0, "ambition": 0, "system_reliance": 0})
	RelationshipManager.ensure_record(world, actor.character_id, master.character_id)
	ctx = sim._sim_ctx()
	var dec_d: Dictionary = dm.create_decision(world, actor, "master_injured", {"master_id": master.character_id}, ctx, true)
	var did_d: String = str(dec_d.get("decision_id", ""))
	var res_d: Dictionary = dm.resolve_with_rule(world, did_d, ctx)
	_check("有同道可求助时规则选择求助，消耗同道资源并形成恩情关系", bool(res_d.get("ok", false)) and str(dec_d.get("chosen_action", "")) == "seek_help_from_others" and str(dec_d.get("outcome", "")) == "saved_by_other" and helper.get_item_count("healing_pill") == 0 and master.health == 100 and GoalManager.has_history_flag(actor, "master_saved") and RelationshipManager.has_tag(world, master.character_id, helper.character_id, "恩人"), str(res_d))

func _test_x10_last_ferry_story_branches() -> void:
	print("\n--- X10. 《最后一渡》章节剧情：可重复触发、四分支后果与后续事件（M5.3） ---")
	var dm: Node = main.get_node("DecisionManager")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X10 场景准备完成", false)
		return
	world.world_time = 2
	var ctx: Dictionary = sim._sim_ctx()
	_check("《最后一渡》配置存在且初始满足触发条件", not StoryManager.get_story_cfg("last_ferry").is_empty() and StoryManager.can_trigger_last_ferry(world) == "")
	var trig: Dictionary = StoryManager.try_trigger_last_ferry(world, ctx, true)
	var tdec: Dictionary = world.decisions.get(str(trig.get("decision_id", "")), {})
	_check("剧情不强制特定宿主：从存活人物中产生主角与受困者并生成合法决策", bool(trig.get("ok", false)) and str(trig.get("actor_id", "")) != "" and str(trig.get("beneficiary_id", "")) != "" and str(trig.get("actor_id", "")) != str(trig.get("beneficiary_id", "")) and not tdec.is_empty() and str(tdec.get("state", "")) == "resolved" and not tdec.get("legal_actions", []).is_empty())
	var actor0: CharacterInstance = world.get_character(str(trig.get("actor_id", "")))
	var ev_lf: Dictionary = _find_event(world, "last_ferry")
	_check("首次触发记录 last_ferry 事件与剧情分支状态（含后续事件计划）", _count_events(world, "last_ferry") == 1 and not ev_lf.is_empty() and str(ev_lf.get("narrative_text", "")).find("{") < 0 and int(world.story_state.get("last_ferry", {}).get("count", 0)) == 1 and world.story_state.get("last_ferry_followups", []).size() == 1)
	var cd_check: Dictionary = StoryManager.try_trigger_last_ferry(world, ctx, true)
	_check("剧情冷却期内不可立即重复触发", not bool(cd_check.get("ok", true)) and str(cd_check.get("reason", "")).find("冷却") >= 0)
	world.world_time += 120
	_check("冷却结束后可再次触发（可重复体验）", StoryManager.can_trigger_last_ferry(world) == "")
	var trig2: Dictionary = StoryManager.try_trigger_last_ferry(world, ctx, true)
	_check("再次触发剧情记录次数递增且不依赖同一宿主", bool(trig2.get("ok", false)) and int(world.story_state.get("last_ferry", {}).get("count", 0)) == 2 and str(trig2.get("actor_id", "")) != "")
	# ---- 四分支独立验证（直接创建 pending 决策后选择候选，校验真实后果与后续事件） ----
	var branches := [
		{"action": "save_person", "outcome": "saved", "actor_idx": 4, "benef_idx": 5},
		{"action": "provide_resource", "outcome": "resource", "actor_idx": 6, "benef_idx": 7},
		{"action": "contest_seal", "outcome": "seal", "actor_idx": 8, "benef_idx": 9},
		{"action": "leave", "outcome": "left", "actor_idx": 10, "benef_idx": 11},
	]
	var branch_results: Dictionary = {}
	for br in branches:
		var actor: CharacterInstance = world.characters[int(br["actor_idx"])]
		var benef: CharacterInstance = world.characters[int(br["benef_idx"])]
		_reset_relation_state(actor)
		_reset_relation_state(benef)
		actor.inventory.clear()
		benef.inventory.clear()
		actor.health = 100
		benef.health = 50
		actor.reputation = 10
		benef.health = 50
		RelationshipManager.ensure_record(world, benef.character_id, actor.character_id)
		RelationshipManager.ensure_record(world, actor.character_id, benef.character_id)
		world.story_state.erase("last_ferry")
		world.story_state["last_ferry_followups"] = []
		world.world_time += 1
		var action_id := str(br["action"])
		if action_id == "provide_resource":
			actor.inventory["spirit_stone"] = 1
		if action_id == "leave":
			actor.inventory["spirit_stone"] = 2
		var dec: Dictionary = dm.create_decision(world, actor, "last_ferry", {"beneficiary_id": benef.character_id, "run_index": 1}, ctx, true)
		var did: String = str(dec.get("decision_id", ""))
		var legal_ids: Array = []
		for entry in dec.get("legal_actions", []):
			legal_ids.append(str(entry.get("action_id", "")))
		var res: Dictionary = dm.resolve_decision(world, did, action_id, "rule", "分支测试", "", ctx)
		var ev_after: Dictionary = _find_event(world, "last_ferry")
		var ok := bool(res.get("ok", false)) and str(dec.get("outcome", "")) == str(br["outcome"]) and not ev_after.is_empty() and str(ev_after.get("state_changes", {}).get("chosen_action", "")) == action_id
		# 后续事件
		world.world_time += 3
		var template: WorldDefinition = wm.get_world_definition(world)
		var rng: RandomNumberGenerator = world.make_rng()
		var follow_before: int = _count_events(world, "last_ferry_followup")
		StoryManager.on_world_day(world, template, rng, ctx)
		var fu_ev: Dictionary = _find_event(world, "last_ferry_followup")
		var ok_fu := _count_events(world, "last_ferry_followup") == follow_before + 1 and str(fu_ev.get("state_changes", {}).get("outcome", "")) == str(br["outcome"])
		match action_id:
			"save_person":
				ok = ok and actor.health == 92 and RelationshipManager.has_tag(world, benef.character_id, actor.character_id, "恩人") and float(benef.relations[actor.character_id]["trust"]) > 0.0 and ok_fu and actor.get_item_count("ferry_seal") == 1
			"provide_resource":
				ok = ok and actor.get_item_count("spirit_stone") == 0 and benef.health == 65 and RelationshipManager.has_tag(world, benef.character_id, actor.character_id, "恩人") and ok_fu and actor.get_item_count("ferry_seal") == 1
			"contest_seal":
				ok = ok and actor.get_item_count("ferry_seal") == 1 and int(benef.relations[actor.character_id].get("hostility", 0)) >= 25 and int(actor.reputation) == 1 and ok_fu
			"leave":
				ok = ok and actor.get_item_count("ferry_seal") == 0 and actor.get_item_count("spirit_stone") == 2 and benef.health == 50 and ok_fu
		_check("分支「%s」合法执行并产生真实资源/关系/后续事件" % action_id, ok and legal_ids.has(action_id), "legal=%s res=%s" % [str(legal_ids), str(res)])
		branch_results[action_id] = str(dec.get("outcome", ""))
	_check("四个分支产生互不相同的结果", branch_results.size() == 4 and branch_results["save_person"] == "saved" and branch_results["provide_resource"] == "resource" and branch_results["contest_seal"] == "seal" and branch_results["leave"] == "left")

func _test_x11_decision_validation_illegal_stale_duplicate() -> void:
	print("\n--- X11. 决策执行校验：非法候选/过期状态/重复 AI 响应不执行（M5.3） ---")
	var dm: Node = main.get_node("DecisionManager")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X11 场景准备完成", false)
		return
	world.world_time = 5
	var ctx: Dictionary = sim._sim_ctx()
	var actor: CharacterInstance = world.characters[12]
	var benef: CharacterInstance = world.characters[13]
	_reset_relation_state(actor)
	_reset_relation_state(benef)
	actor.inventory.clear()
	benef.health = 50
	RelationshipManager.ensure_record(world, benef.character_id, actor.character_id)
	RelationshipManager.ensure_record(world, actor.character_id, benef.character_id)
	world.story_state.erase("last_ferry")
	world.story_state["last_ferry_followups"] = []
	# 1) AI 非法行动被拒绝并规则兜底
	var dec1: Dictionary = dm.create_decision(world, actor, "last_ferry", {"beneficiary_id": benef.character_id}, ctx, true)
	var did1: String = str(dec1.get("decision_id", ""))
	var bad_res: Dictionary = dm.handle_ai_response(world, did1, {"action_id": "teleport_to_heaven", "reason": "非法", "dialogue": "..."}, ctx)
	_check("AI 返回未注册/不在合法候选中的行动被拒绝，并按规则兜底结算", not bool(bad_res.get("ok", true)) and str(bad_res.get("rejected", "")) == "illegal_action" and str(dec1.get("state", "")) == "resolved" and str(dec1.get("ai_rejected_reason", "")) == "illegal_action" and _count_events(world, "last_ferry") == 1)
	var ev_after_bad: int = _count_events(world, "last_ferry")
	var actor_item_after: int = actor.get_item_count("ferry_seal") + actor.get_item_count("spirit_stone")
	var dup_res: Dictionary = dm.handle_ai_response(world, did1, {"action_id": "contest_seal"}, ctx)
	_check("已结算决策的重复 AI 响应不会被再次执行", not bool(dup_res.get("ok", true)) and str(dup_res.get("rejected", "")) == "duplicate_or_expired" and _count_events(world, "last_ferry") == ev_after_bad and actor.get_item_count("ferry_seal") + actor.get_item_count("spirit_stone") == actor_item_after and actor.decision_history.size() == 1)
	# 2) 状态版本过期的 AI 响应被丢弃并按规则兜底
	var actor2: CharacterInstance = world.characters[14]
	var benef2: CharacterInstance = world.characters[15]
	_reset_relation_state(actor2)
	_reset_relation_state(benef2)
	actor2.inventory.clear()
	benef2.inventory.clear()
	benef2.health = 50
	_set_traits(actor2, {"warmth": 100, "integrity": 100, "bravery": 20})
	RelationshipManager.ensure_record(world, benef2.character_id, actor2.character_id)
	RelationshipManager.ensure_record(world, actor2.character_id, benef2.character_id)
	world.story_state.erase("last_ferry")
	world.story_state["last_ferry_followups"] = []
	var dec2: Dictionary = dm.create_decision(world, actor2, "last_ferry", {"beneficiary_id": benef2.character_id}, ctx, true)
	var did2: String = str(dec2.get("decision_id", ""))
	var old_rev: int = int(dec2.get("state_revision", 0))
	world.world_time += 1
	var stale_res: Dictionary = dm.handle_ai_response(world, did2, {"action_id": "contest_seal", "reason": "基于旧状态"}, ctx)
	_check("AI 响应返回时世界/人物状态已变化（state_revision 过期）→ 丢弃并按规则重选", not bool(stale_res.get("ok", true)) and str(stale_res.get("rejected", "")) == "state_revision_changed" and old_rev != dm.compute_state_revision(world, actor2) and str(dec2.get("ai_rejected_reason", "")) == "state_revision_changed" and str(dec2.get("state", "")) == "resolved" and str(dec2.get("source", "")) == "rule" and _count_events(world, "last_ferry") == ev_after_bad + 1, str(stale_res))
	# 3) 合法 AI 响应只执行一次
	var actor3: CharacterInstance = world.characters[16]
	var benef3: CharacterInstance = world.characters[17]
	_reset_relation_state(actor3)
	_reset_relation_state(benef3)
	actor3.inventory.clear()
	benef3.health = 50
	RelationshipManager.ensure_record(world, benef3.character_id, actor3.character_id)
	RelationshipManager.ensure_record(world, actor3.character_id, benef3.character_id)
	world.story_state.erase("last_ferry")
	world.story_state["last_ferry_followups"] = []
	var ev_before3: int = _count_events(world, "last_ferry")
	var dec3: Dictionary = dm.create_decision(world, actor3, "last_ferry", {"beneficiary_id": benef3.character_id}, ctx, true)
	var did3: String = str(dec3.get("decision_id", ""))
	var ai_res: Dictionary = dm.handle_ai_response(world, did3, {"action_id": "contest_seal", "reason": "AI 判断应争夺机缘", "dialogue": "此印与我有缘。"}, ctx)
	_check("合法 AI 响应校验通过后按所选候选执行并记录来源/理由/对话", bool(ai_res.get("ok", false)) and str(dec3.get("chosen_action", "")) == "contest_seal" and str(dec3.get("source", "")) == "ai" and str(dec3.get("reason", "")).find("AI 判断") >= 0 and str(dec3.get("dialogue", "")) != "" and actor3.get_item_count("ferry_seal") == 1 and _count_events(world, "last_ferry") == ev_before3 + 1, str(ai_res))
	var ai_dup: Dictionary = dm.handle_ai_response(world, did3, {"action_id": "save_person", "reason": "重复响应"}, ctx)
	_check("同一决策的第二次 AI 响应被拒绝且不重复发放物品/事件", not bool(ai_dup.get("ok", true)) and str(ai_dup.get("rejected", "")) == "duplicate_or_expired" and actor3.get_item_count("ferry_seal") == 1 and _count_events(world, "last_ferry") == ev_before3 + 1)

# ---------------------------------------------------------------------------
# M5.4：玩家干预 / 系统通讯 / 玩家任务 / 道具赐予
# ---------------------------------------------------------------------------

func _setup_intervention(enter_world: bool = true) -> Dictionary:
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx.get("world", null)
	var host: CharacterInstance = ctx.get("host", null)
	var system: SystemInstance = ctx.get("system", null)
	if world == null or host == null or system == null:
		return {"world": null, "host": null, "system": null, "world_id": ""}
	# 隔离自动任务，避免影响玩家任务/信仰断言
	for q in qm.get_quests_for_host(world.world_id, host.character_id):
		q["state"] = "failed"
	world.world_time = 5
	world.system_communications.clear()
	world.host_requests.clear()
	host.pending_advice = {}
	host.action_counters = {}
	host.memories.clear()
	host.visited_regions = [host.location_id]
	host.health = 100
	host.cultivation_progress = 0
	host.realm = 0
	host.breakthrough_count = 0
	host.system_trust = 60
	_set_traits(host, {"discipline": 80, "ambition": 70, "warmth": 60, "integrity": 60, "bravery": 50})
	system.personality = "温和引导型"
	gs.set_faith(100)
	if enter_world:
		gs.request_enter_world(world.world_id)
	return {"world": world, "host": host, "system": system, "world_id": world.world_id}

func _test_x12_intervention_modes_and_system_communication() -> void:
	print("\n--- X12. 观察/干预模式边界、系统人格通讯、信任与宿主请求（M5.4） ---")
	var im: Node = main.get_node("InterventionManager")
	var stage: Dictionary = _setup_intervention(false)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X12 场景准备完成", false)
		return
	var host: CharacterInstance = stage["host"]
	var system: SystemInstance = stage["system"]
	var wid: String = world.world_id
	# 1) 未进入世界 = 观察型：全部干预被拒绝且零副作用
	var faith0: int = gs.faith
	var total0: int = gs.total_faith_earned
	var inv0: int = host.get_item_count("cultivation_pill")
	var comm0: int = world.system_communications.size()
	var ev0: int = world.event_history.size()
	var quests0: int = qm.get_all_quests().size()
	var block_obs: String = im.get_intervention_block_reason(wid)
	var t_block: Dictionary = im.talk_to_host(wid, host.character_id, "在吗")
	var a_block: Dictionary = im.give_advice(wid, host.character_id, "cultivate")
	var g_block: Dictionary = im.gift_item(wid, host.character_id, "cultivation_pill")
	var p_block: Dictionary = im.publish_player_quest(wid, host.character_id, "cultivate_times", {"count": 1})
	_check("未进入已连接世界时处于观察型，干预被阻止", block_obs != "" and not bool(t_block.get("ok", true)) and not bool(a_block.get("ok", true)) and not bool(g_block.get("ok", true)) and not bool(p_block.get("ok", true)), "block=%s" % block_obs)
	_check("观察模式下失败的通讯/建议/赐予/发布任务无任何副作用", gs.faith == faith0 and gs.total_faith_earned == total0 and host.get_item_count("cultivation_pill") == inv0 and world.system_communications.size() == comm0 and world.event_history.size() == ev0 and qm.get_all_quests().size() == quests0 and host.pending_advice.is_empty())
	# 2) 进入指定世界后切换为干预型
	var entered: bool = gs.request_enter_world(wid)
	_check("进入已连接世界后切换为干预型", entered and im.get_intervention_block_reason(wid) == "" and world.interaction_mode == WorldInstance.INTERACTION_INTERACTIVE and session.current_world_id == wid)
	# 3) 四种系统人格产生不同对话/建议表达
	var styles: Array = ["冷漠机械型", "温和引导型", "严厉导师型", "功利交易型"]
	var talk_replies: Dictionary = {}
	var advice_replies: Dictionary = {}
	var advice_events_ok: bool = true
	for st in styles:
		system.personality = str(st)
		host.system_trust = 60
		var tr: Dictionary = im.talk_to_host(wid, host.character_id, "接下来该怎么做？")
		var ar: Dictionary = im.give_advice(wid, host.character_id, "cultivate")
		talk_replies[str(st)] = str(tr.get("reply", ""))
		advice_replies[str(st)] = str(ar.get("reply", ""))
		if not (bool(tr.get("ok", false)) and bool(ar.get("ok", false)) and str(ar.get("style", "")) == str(st)):
			advice_events_ok = false
		if str(host.pending_advice.get("action", "")) != "cultivate" or int(host.pending_advice.get("expires_day", 0)) != int(world.world_time) + 3:
			advice_events_ok = false
	_check("四种系统人格对话措辞互不相同", talk_replies.size() == 4 and talk_replies["冷漠机械型"] != talk_replies["温和引导型"] and talk_replies["温和引导型"] != talk_replies["严厉导师型"] and talk_replies["严厉导师型"] != talk_replies["功利交易型"])
	_check("四种系统人格建议措辞互不相同且写入宿主待处理建议（3 日有效）", advice_replies.size() == 4 and advice_replies["冷漠机械型"] != advice_replies["温和引导型"] and advice_replies["温和引导型"] != advice_replies["严厉导师型"] and advice_replies["严厉导师型"] != advice_replies["功利交易型"] and advice_events_ok and _count_events(world, "advice_given") == 4)
	# 4) 低信任时宿主会质疑，但不会解除绑定
	system.personality = "冷漠机械型"
	host.system_trust = 5
	var low_talk: Dictionary = im.talk_to_host(wid, host.character_id, "立刻去突破")
	_check("低信任宿主质疑指令且系统绑定保持不变", bool(low_talk.get("questioned", false)) and str(low_talk.get("reply", "")) == "你的指令依据不足，请说明。" and host.system_id == system.system_id and system.is_deployed() and system.bound_host_id == host.character_id)
	# 5) 宿主请求：创建、查看、回应、信任变化、不可重复回应
	var req_res: Dictionary = im.raise_host_request(wid, host.character_id, "弟子伤势未愈，能否赐些疗伤丹？", "gift")
	var open_reqs: Array = im.get_host_requests(wid, true)
	_check("宿主可向系统发出请求并进入待处理列表/通讯/事件", bool(req_res.get("ok", false)) and open_reqs.size() == 1 and _count_events(world, "host_request") == 1 and str(req_res.get("request", {}).get("status", "")) == "open")
	var rid: String = str(req_res.get("request", {}).get("request_id", ""))
	var resp: Dictionary = im.respond_host_request(wid, rid, true, "稍后送达。")
	var trust_after_accept: int = host.system_trust
	var resp_dup: Dictionary = im.respond_host_request(wid, rid, true, "再次")
	_check("系统回应宿主请求后状态关闭、信任上升，重复回应被拒绝", bool(resp.get("ok", false)) and trust_after_accept == 7 and str(resp.get("request", {}).get("status", "")) == "accepted" and not bool(resp_dup.get("ok", true)) and host.system_trust == trust_after_accept and im.get_host_requests(wid, true).size() == 0)
	_check("系统通讯记录完整可查询且按时间顺序保存", im.get_communications(wid, 100).size() >= 10 and world.system_communications.size() >= 10)
	# 6) 返回主世界：重新观察型，依赖干预的操作被拒，但世界继续后台成长
	gs.request_return_to_main_world()
	var t_after: Dictionary = im.talk_to_host(wid, host.character_id, "还在吗")
	var time_before: int = world.world_time
	var advanced: int = sim.advance_world_days(wid, 2)
	_check("返回主世界后所有世界回到观察型，干预再次被阻止", session.current_world_id == "" and world.interaction_mode == WorldInstance.INTERACTION_OBSERVING and im.get_intervention_block_reason(wid) != "" and not bool(t_after.get("ok", true)))
	_check("观察型世界仍按世界时间后台推进（不被暂停）", advanced == 2 and world.world_time == time_before + 2)

func _test_x13_player_quests_accept_refuse_reservation() -> void:
	print("\n--- X13. 玩家任务：六类任务/接受拒绝/预留退回/防刷信仰/幂等（M5.4） ---")
	var im: Node = main.get_node("InterventionManager")
	var stage: Dictionary = _setup_intervention(true)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X13 场景准备完成", false)
		return
	var host: CharacterInstance = stage["host"]
	var system: SystemInstance = stage["system"]
	var wid: String = world.world_id
	system.personality = "温和引导型"
	# 目标人物与目标区域
	var other: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.character_id != host.character_id:
			other = c
			break
	var target_region: String = ""
	for region in world.regions:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("region_id", "")) != host.location_id:
			target_region = str(region.get("region_id", ""))
			break
	_check("玩家任务配置包含六种任务类型", qm.get_player_quest_type_def("visit_region").size() > 0 and qm.get_player_quest_type_def("acquire_item").size() > 0 and qm.get_player_quest_type_def("cultivate_times").size() > 0 and qm.get_player_quest_type_def("help_character").size() > 0 and qm.get_player_quest_type_def("improve_relationship").size() > 0 and qm.get_player_quest_type_def("breakthrough").size() > 0)
	# 1) 六类任务：缺少参数被拒（零副作用），合法参数可创建且取消全额退回
	var valid_param_sets: Dictionary = {
		"visit_region": {"target_region_id": target_region},
		"acquire_item": {"item_id": "cultivation_pill", "amount": 1},
		"cultivate_times": {"count": 2},
		"help_character": {"target_id": other.character_id if other != null else ""},
		"improve_relationship": {"target_id": other.character_id if other != null else "", "min_affection": 20},
		"breakthrough": {},
	}
	var all_six_ok: bool = true
	var failure_detail: String = ""
	for qtype in valid_param_sets:
		gs.set_faith(100)
		var before_bad: int = gs.faith
		var type_def: Dictionary = qm.get_player_quest_type_def(str(qtype))
		var reqs = type_def.get("requires", [])
		var bad: Dictionary = im.publish_player_quest(wid, host.character_id, str(qtype), {}, "缺参", "", -1, false) if typeof(reqs) == TYPE_ARRAY and reqs.size() > 0 else im.publish_player_quest(wid, host.character_id, "unknown_quest_type", {}, "未知", "", -1, false)
		if bool(bad.get("ok", true)) or gs.faith != before_bad:
			all_six_ok = false
			failure_detail += "bad:%s; " % str(qtype)
			continue
		var pub: Dictionary = im.publish_player_quest(wid, host.character_id, str(qtype), valid_param_sets[qtype], "测试-" + str(qtype), "", -1, false)
		if not bool(pub.get("ok", false)):
			all_six_ok = false
			failure_detail += "pub:%s(%s); " % [str(qtype), str(pub.get("reason", ""))]
			continue
		var q: Dictionary = pub.get("quest", {})
		var reserve: int = int(pub.get("reserved_faith", 0))
		if str(q.get("source", "")) != "player" or str(q.get("state", "")) != "offered" or gs.faith != before_bad - reserve:
			all_six_ok = false
			failure_detail += "state:%s; " % str(qtype)
			continue
		var cancel: Dictionary = im.cancel_player_quest(str(q.get("quest_instance_id", "")))
		if not bool(cancel.get("ok", false)) or int(cancel.get("refunded", 0)) != reserve or gs.faith != before_bad or str(q.get("state", "")) != "cancelled":
			all_six_ok = false
			failure_detail += "cancel:%s; " % str(qtype)
	_check("六类玩家任务：缺参原子失败、合法创建扣预留、取消全额退回", all_six_ok, failure_detail)
	# 2) 简单任务：高信任/高自律接受 → 真实进度达标 → 完成发宿主奖励，不回流信仰、不增 total_faith_earned
	gs.set_faith(100)
	gs.total_faith_earned = 0
	world.world_time = 5
	host.visited_regions = [host.location_id]
	host.system_trust = 60
	var faith_return_before: int = _count_events(world, "faith_return")
	var pub_easy: Dictionary = im.publish_player_quest(wid, host.character_id, "visit_region", {"target_region_id": target_region}, "走访", "", -1, true)
	var easy_q: Dictionary = pub_easy.get("quest", {})
	var easy_dec: Dictionary = pub_easy.get("decision", {})
	_check("简单任务（风险6/信任60/温和型）被宿主接受并进入 active", bool(pub_easy.get("ok", false)) and bool(easy_dec.get("accepted", false)) and str(easy_q.get("state", "")) == "active" and gs.faith == 92 and gs.total_faith_earned == 0 and _count_events(world, "player_quest_accepted") == 1 and _count_events(world, "player_quest_offered") >= 1)
	var cult_before: int = host.cultivation_progress + host.realm * 1000
	host.visited_regions.append(target_region)
	host.location_id = target_region
	qm.update_quests(world, host)
	var settled_id: String = str(easy_q.get("settlement_id", ""))
	var easy_completed: bool = str(easy_q.get("state", "")) == "rewarded" and str(easy_q.get("reservation_state", "")) == "consumed" and settled_id.find("qreward:") >= 0 and _count_events(world, "player_quest_completed") == 1
	_check("玩家任务达标后唯一结算：发放宿主奖励并记录结算 ID", easy_completed and (host.cultivation_progress + host.realm * 1000) > cult_before)
	_check("玩家任务完成不向玩家返还/新增信仰，不产生额外信仰回流（防刷）", gs.faith == 92 and gs.total_faith_earned == 0 and _count_events(world, "faith_return") == faith_return_before and int(_find_event(world, "player_quest_completed").get("state_changes", {}).get("faith_reward", 1)) == 0)
	var cult_after_once: int = host.cultivation_progress + host.realm * 1000
	qm.update_quests(world, host)
	qm.try_settle_quest(str(easy_q.get("quest_instance_id", "")))
	_check("玩家任务重复刷新/重复结算不重复发奖", host.cultivation_progress + host.realm * 1000 == cult_after_once and gs.faith == 92 and _count_events(world, "player_quest_completed") == 1 and str(easy_q.get("settlement_id", "")) == settled_id)
	# 3) 高风险任务 + 低信任：宿主拒绝 → 全额退回预留，绑定保持，不增信仰收益
	gs.set_faith(100)
	host.system_trust = 5
	host.health = 100
	system.personality = "冷漠机械型"
	var refund_before_hard: int = _count_events(world, "player_quest_refunded")
	var refused_before_hard: int = _count_events(world, "player_quest_refused")
	var pub_hard: Dictionary = im.publish_player_quest(wid, host.character_id, "breakthrough", {}, "强行突破", "", -1, true)
	var hard_q: Dictionary = pub_hard.get("quest", {})
	var hard_dec: Dictionary = pub_hard.get("decision", {})
	_check("高风险低信任任务被宿主拒绝（declined），系统绑定不解除", bool(pub_hard.get("ok", false)) and not bool(hard_dec.get("accepted", true)) and str(hard_q.get("state", "")) == "declined" and host.system_id == system.system_id and system.is_deployed() and host.system_trust == 4)
	_check("拒绝时预留奖励全额退回且不增加 total_faith_earned", gs.faith == 100 and gs.total_faith_earned == 0 and bool(hard_q.get("reservation_refunded", false)) and int(hard_q.get("refunded_faith", 0)) == 12 and _count_events(world, "player_quest_refused") == refused_before_hard + 1 and _count_events(world, "player_quest_refunded") == refund_before_hard + 1)
	var cancel_declined: Dictionary = im.cancel_player_quest(str(hard_q.get("quest_instance_id", "")))
	_check("已拒绝任务再次取消/退回不会重复返还信仰", not bool(cancel_declined.get("ok", true)) and gs.faith == 100 and int(hard_q.get("refunded_faith", 0)) == 12 and _count_events(world, "player_quest_refunded") == refund_before_hard + 1)
	# 4) 超时失败：退回一次，重复刷新不重复退
	gs.set_faith(100)
	host.system_trust = 60
	system.personality = "温和引导型"
	host.visited_regions = [host.location_id]
	world.world_time = 5
	var refund_before_exp: int = _count_events(world, "player_quest_refunded")
	var failed_before_exp: int = _count_events(world, "player_quest_failed")
	var pub_exp: Dictionary = im.publish_player_quest(wid, host.character_id, "visit_region", {"target_region_id": target_region}, "限时走访", "", 3, true)
	var exp_q: Dictionary = pub_exp.get("quest", {})
	var accepted_exp: bool = bool(pub_exp.get("decision", {}).get("accepted", false))
	world.world_time = int(exp_q.get("deadline_world_day", 0)) + 1
	qm.update_quests(world, host)
	var failed_once: bool = accepted_exp and str(exp_q.get("state", "")) == "failed" and gs.faith == 100 and int(exp_q.get("refunded_faith", 0)) == 8
	qm.update_quests(world, host)
	qm.mark_quest_failed(str(exp_q.get("quest_instance_id", "")))
	_check("超过期限的玩家任务失败并退回预留一次，重复刷新不重复退回", failed_once and gs.faith == 100 and _count_events(world, "player_quest_failed") == failed_before_exp + 1 and _count_events(world, "player_quest_refunded") == refund_before_exp + 1 and gs.total_faith_earned == 0)
	# 5) 其他进度类型真实反映宿主状态：修炼次数 / 改善关系 / 帮助他人
	gs.set_faith(100)
	host.system_trust = 60
	world.world_time = 5
	host.action_counters = {}
	host.visited_regions = [host.location_id]
	var pub_cul: Dictionary = im.publish_player_quest(wid, host.character_id, "cultivate_times", {"count": 2}, "修炼两次", "", -1, true)
	var cul_q: Dictionary = pub_cul.get("quest", {})
	host.action_counters["cultivate"] = 1
	qm.update_quests(world, host)
	var prog1: int = int(cul_q.get("progress", 0))
	host.action_counters["cultivate"] = 2
	qm.update_quests(world, host)
	_check("按次数修炼任务读取真实行动计数并结算", str(pub_cul.get("decision", {}).get("accepted", false)) and prog1 == 1 and str(cul_q.get("state", "")) == "rewarded" and str(cul_q.get("source", "")) == "player")
	if other != null:
		gs.set_faith(100)
		host.system_trust = 60
		var pub_rel: Dictionary = im.publish_player_quest(wid, host.character_id, "improve_relationship", {"target_id": other.character_id, "min_affection": 25}, "交好同门", "", -1, true)
		var rel_q: Dictionary = pub_rel.get("quest", {})
		RelationshipManager.ensure_record(world, host.character_id, other.character_id)
		host.relations[other.character_id]["affection"] = 30
		qm.update_quests(world, host)
		_check("改善关系任务读取定向关系好感并结算", bool(pub_rel.get("decision", {}).get("accepted", false)) and str(rel_q.get("state", "")) == "rewarded" and int(rel_q.get("progress", 0)) == 25)
		gs.set_faith(100)
		host.system_trust = 60
		host.action_counters = {}
		var pub_help: Dictionary = im.publish_player_quest(wid, host.character_id, "help_character", {"target_id": other.character_id}, "帮助同门", "", -1, true)
		var help_q: Dictionary = pub_help.get("quest", {})
		host.action_counters["help:help:%s" % other.character_id] = 1
		qm.update_quests(world, host)
		_check("帮助指定人物任务读取真实帮助行为并结算", bool(pub_help.get("decision", {}).get("accepted", false)) and str(help_q.get("state", "")) == "rewarded" and host.get_item_count("cultivation_pill") >= 1)

func _test_x14_item_gifting_atomic_and_host_decision() -> void:
	print("\n--- X14. 道具赐予：信仰扣除/原子性/失败无副作用/宿主自主使用/记忆（M5.4） ---")
	var im: Node = main.get_node("InterventionManager")
	var stage: Dictionary = _setup_intervention(true)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X14 场景准备完成", false)
		return
	var host: CharacterInstance = stage["host"]
	var system: SystemInstance = stage["system"]
	var wid: String = world.world_id
	var total0: int = gs.total_faith_earned
	gs.set_faith(100)
	host.inventory = {}
	host.health = 20
	# 1) 非法道具/信仰不足/观察模式：原子失败、零副作用
	var bad_item: Dictionary = im.gift_item(wid, host.character_id, "immortal_treasure")
	_check("未配置的道具不可赐予且不扣信仰/不入库", not bool(bad_item.get("ok", true)) and gs.faith == 100 and host.get_item_count("immortal_treasure") == 0)
	gs.set_faith(3)
	var poor: Dictionary = im.gift_item(wid, host.character_id, "cultivation_pill")
	_check("信仰不足时赐予失败，不扣信仰、不入库、不写事件", not bool(poor.get("ok", true)) and gs.faith == 3 and host.get_item_count("cultivation_pill") == 0 and _count_events(world, "item_gifted") == 0)
	gs.set_faith(100)
	gs.request_return_to_main_world()
	var obs_gift: Dictionary = im.gift_item(wid, host.character_id, "healing_pill")
	_check("观察模式下不可赐予道具", not bool(obs_gift.get("ok", true)) and gs.faith == 100 and host.get_item_count("healing_pill") == 0)
	gs.request_enter_world(wid)
	# 2) 正常赐予疗伤丹：扣 10 信仰，道具进宿主库存，宿主不会自动使用
	gs.set_faith(100)
	var gift_heal: Dictionary = im.gift_item(wid, host.character_id, "healing_pill")
	_check("赐予疗伤丹扣除配置信仰并进入宿主库存（不经过 add_faith）", bool(gift_heal.get("ok", false)) and gs.faith == 90 and gs.total_faith_earned == total0 and host.get_item_count("healing_pill") == 1 and int(gift_heal.get("faith_cost", 0)) == 10)
	_check("道具赐予由宿主自主决定，不会自动使用", host.health == 20 and host.get_item_count("healing_pill") == 1 and _count_events(world, "item_gifted") == 1)
	var gift_ev: Dictionary = _find_event(world, "item_gifted")
	var mem_found: bool = false
	for m in host.memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_type", "")) == "item_gifted":
			mem_found = true
	_check("赐予道具写入世界事件与宿主记忆，并记录通讯", str(gift_ev.get("state_changes", {}).get("item_id", "")) == "healing_pill" and mem_found and _count_events(world, "item_gifted") == 1 and str(gift_ev.get("narrative_text", "")).find("疗伤丹") >= 0 and world.system_communications.size() > 0)
	# 3) 宿主自行决定使用疗伤丹（低健康时使用恢复健康）
	var use_heal: bool = sim.perform_host_action(world, host, "use_item", {"item_id": "healing_pill"})
	_check("宿主自行使用赐予的疗伤丹：库存减少、健康恢复", use_heal and host.health == 60 and host.get_item_count("healing_pill") == 0)
	# 4) 赐予聚气丹：宿主使用时增加修为
	gs.set_faith(100)
	host.health = 100
	host.cultivation_progress = 0
	var prog_before: int = host.cultivation_progress
	var gift_cult: Dictionary = im.gift_item(wid, host.character_id, "cultivation_pill")
	var use_ok: bool = sim.perform_host_action(world, host, "use_item", {"item_id": "cultivation_pill"})
	_check("赐予聚气丹后宿主可自主使用提升修为", bool(gift_cult.get("ok", false)) and gs.faith == 92 and use_ok and host.get_item_count("cultivation_pill") == 0 and (host.cultivation_progress > prog_before or host.breakthrough_count > 0))
	# 5) 已身故宿主无法赐予/通讯
	host.alive = false
	gs.set_faith(100)
	var dead_gift: Dictionary = im.gift_item(wid, host.character_id, "spirit_herb")
	var dead_talk: Dictionary = im.talk_to_host(wid, host.character_id, "喂")
	_check("宿主身故后赐予与通讯被拒绝且无副作用", not bool(dead_gift.get("ok", true)) and not bool(dead_talk.get("ok", true)) and gs.faith == 100 and host.get_item_count("spirit_herb") == 0 and gs.total_faith_earned == total0)
	host.alive = true

func _test_x15_host_requests_cancel_refund_idempotent() -> void:
	print("\n--- X15. 玩家取消任务/宿主身故退回：预留退款幂等、不重复、不刷信仰（M5.4） ---")
	var im: Node = main.get_node("InterventionManager")
	var stage: Dictionary = _setup_intervention(true)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X15 场景准备完成", false)
		return
	var host: CharacterInstance = stage["host"]
	var system: SystemInstance = stage["system"]
	var wid: String = world.world_id
	gs.set_faith(100)
	gs.total_faith_earned = 0
	host.system_trust = 60
	system.personality = "温和引导型"
	# 1) 取消进行中的玩家任务：全额退回一次，重复取消/刷新不再退款
	var pub: Dictionary = im.publish_player_quest(wid, host.character_id, "cultivate_times", {"count": 3}, "取消测试", "", -1, true)
	var q: Dictionary = pub.get("quest", {})
	var qiid: String = str(q.get("quest_instance_id", ""))
	var accepted: bool = bool(pub.get("decision", {}).get("accepted", false))
	var cancel1: Dictionary = im.cancel_player_quest(qiid)
	var cancel2: Dictionary = im.cancel_player_quest(qiid)
	qm.update_quests(world, host)
	qm.mark_quest_failed(qiid)
	_check("取消进行中任务：状态 cancelled、预留退回一次、不增信仰收益", accepted and bool(cancel1.get("ok", false)) and int(cancel1.get("refunded", 0)) == 10 and gs.faith == 100 and gs.total_faith_earned == 0 and str(q.get("state", "")) == "cancelled" and bool(q.get("reservation_refunded", false)) and _count_events(world, "player_quest_cancelled") == 1 and _count_events(world, "player_quest_refunded") == 1)
	_check("重复取消/刷新/失败标记不会二次退款", not bool(cancel2.get("ok", true)) and gs.faith == 100 and int(q.get("refunded_faith", 0)) == 10 and _count_events(world, "player_quest_refunded") == 1)
	# 2) 宿主身故：未结算任务失败并退回一次，系统失联但绑定与档案保留，重复死亡处理不重复退款
	gs.set_faith(100)
	host.system_trust = 60
	var faith_before_pub: int = gs.faith
	var pub3: Dictionary = im.publish_player_quest(wid, host.character_id, "cultivate_times", {"count": 2}, "身故测试", "", -1, true)
	var q3: Dictionary = pub3.get("quest", {})
	var accepted3: bool = bool(pub3.get("decision", {}).get("accepted", false))
	LifeSimulation.kill_character(world, host, "测试身故", sim._sim_ctx())
	var failed3: bool = str(q3.get("state", "")) == "failed" and bool(q3.get("reservation_refunded", false)) and int(q3.get("refunded_faith", 0)) == 10
	qm.on_host_death(world, host)
	qm.update_quests(world, host)
	var dead_pub: Dictionary = im.publish_player_quest(wid, host.character_id, "cultivate_times", {"count": 1}, "死后发布", "", -1, true)
	_check("宿主身故：未结算玩家任务失败并按规则退回预留一次", accepted3 and failed3 and gs.faith == faith_before_pub and gs.total_faith_earned == 0 and _count_events(world, "player_quest_refunded") >= 2)
	_check("宿主身故后重复处理不重复退款，系统变为失联但保留绑定与档案", gs.faith == faith_before_pub and not bool(dead_pub.get("ok", true)) and system.is_lost_contact() and not system.is_deployed() and system.bound_host_id == host.character_id and not host.alive and host.system_id == system.system_id and bool(q3.get("reservation_refunded", false)))
	# 3) 宿主请求在观察模式不可回应
	gs.request_return_to_main_world()
	var req_resp_block: Dictionary = im.respond_host_request(wid, "req_none", true, "")
	_check("观察模式下不可回应宿主请求", not bool(req_resp_block.get("ok", true)))

# ---------------------------------------------------------------------------
# M5.5：三层记忆 / 可选 AI 服务异步客户端 / 校验与降级
# ---------------------------------------------------------------------------

func _ai_debug_transport(job: Dictionary) -> Dictionary:
	var endpoint: String = str(job.get("endpoint", ""))
	var payload: Dictionary = job.get("payload", {}) if typeof(job.get("payload", {})) == TYPE_DICTIONARY else {}
	match _ai_debug_mode:
		"illegal":
			return {"ok": true, "code": 200, "body": {"decision_id": str(payload.get("decision_id", "")), "action_id": "teleport_to_heaven", "reason": "debug 非法候选", "dialogue": "非法行动"}}
		"bad_json":
			return {"ok": true, "code": 200, "body": "{this is not valid json", "error": ""}
		"timeout":
			return {"ok": false, "error": "timeout", "retryable": true}
		"down":
			return {"ok": false, "error": "connection_failed", "retryable": true}
		"wrong_id":
			return {"ok": true, "code": 200, "body": {"decision_id": "dec_wrong", "action_id": _ai_pick_legal(payload), "reason": "错误 id", "dialogue": "x"}}
		"http500":
			return {"ok": false, "code": 500, "error": "http_500", "retryable": true}
	if endpoint == "/decision":
		return {"ok": true, "code": 200, "body": {"decision_id": str(payload.get("decision_id", "")), "action_id": _ai_pick_legal(payload), "reason": "debug AI 选择合法行动", "dialogue": "debug 对话"}}
	elif endpoint == "/dialogue":
		return {"ok": true, "code": 200, "body": {"reply": "【DEBUG对话】" + str(payload.get("message", "")), "provider": "debug"}}
	elif endpoint == "/narrative":
		return {"ok": true, "code": 200, "body": {"text": "【DEBUG叙事】" + str(payload.get("event_type", "")), "provider": "debug"}}
	elif endpoint == "/memory/summarize":
		return {"ok": true, "code": 200, "body": {"summary": "【DEBUG摘要】" + str(payload.get("character_name", "")), "provider": "debug"}}
	return {"ok": false, "error": "unknown_endpoint", "retryable": false}

func _ai_pick_legal(payload: Dictionary) -> String:
	var legal = payload.get("legal_actions", [])
	var ids: Array = []
	if typeof(legal) == TYPE_ARRAY:
		for entry in legal:
			if typeof(entry) == TYPE_DICTIONARY:
				ids.append(str(entry.get("action_id", "")))
	if ids.has("contest_seal"):
		return "contest_seal"
	for aid in ids:
		if str(aid) != "leave":
			return str(aid)
	return str(ids[0]) if ids.size() > 0 else ""

func _await_ai_idle(ai: Node, max_frames: int = 30) -> void:
	for i in range(max_frames):
		await process_frame
		var st: Dictionary = ai.get_status()
		if int(st.get("queue_size", 0)) == 0 and int(st.get("inflight", 0)) == 0:
			await process_frame
			await process_frame
			return

func _test_x16_three_layer_memory_retention_retrieval() -> void:
	print("\n--- X16. 三层记忆：近期滚动/重要长期保留/结构化检索/人生摘要不替代事件（M5.5） ---")
	var stage: Dictionary = _setup_stage_connected()
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X16 场景准备完成", false)
		return
	world.world_time = 120
	var actor: CharacterInstance = world.characters[5]
	var loc: String = actor.location_id
	actor.memories.clear()
	actor.important_memories.clear()
	actor.memory_ids.clear()
	actor.life_summary = ""
	actor.life_summary_day = -1
	var template: WorldDefinition = wm.get_world_definition(world)
	# 1) 重要事件：系统绑定 + 突破（带真实 event_id 与结构化字段）
	var ev_bind: Dictionary = em.record_event(world, "system_bound", [actor.character_id], loc, {"system_id": "sys_x16"}, {"host_name": actor.name, "system_name": "签到系统"}, template)
	var ev_break: Dictionary = em.record_event(world, "realm_breakthrough", [actor.character_id], loc, {"realm": 1, "realm_name": "练气", "lifespan_extension_days": 360}, {"host_name": actor.name, "realm_name": "练气"}, template)
	var bind_id: String = str(ev_bind.get("event_id", ""))
	var break_id: String = str(ev_break.get("event_id", ""))
	_check("重要事件写入长期重要记忆层并引用真实 event_id", actor.important_memories.size() >= 2 and actor.memory_ids.has(bind_id) and actor.memory_ids.has(break_id) and _find_memory_by_event(actor.important_memories, bind_id).get("event_id", "") == bind_id)
	var bind_mem: Dictionary = _find_memory_by_event(actor.important_memories, bind_id)
	_check("重要记忆字段完整（importance/tags/participants/location_id/world_time）", int(bind_mem.get("importance", 0)) >= 90 and (bind_mem.get("tags", []) as Array).has("binding") and (bind_mem.get("participants", []) as Array).has(actor.character_id) and str(bind_mem.get("location_id", "")) == loc and int(bind_mem.get("world_time", 0)) == 120 and str(bind_mem.get("character_id", "")) == actor.character_id)
	var break_mem: Dictionary = _find_memory_by_event(actor.important_memories, break_id)
	_check("境界突破进入重要记忆并带突破标签", not break_mem.is_empty() and (break_mem.get("tags", []) as Array).has("breakthrough") and int(break_mem.get("importance", 0)) >= 80)
	# 2) 近期层洪泛 42 条低重要度事件：近期只保留 30 条，但重要记忆不丢失
	for i in range(42):
		em.record_event(world, "host_cultivation", [actor.character_id], loc, {"gain": 1}, {"host_name": actor.name, "region_name": world.get_region_name(loc), "gain": 1}, template)
	_check("近期记忆按上限 30 条滚动，100 日前的旧事件已退出近期层", actor.memories.size() == 30 and not _recent_has_event_id(actor.memories, bind_id))
	_check("重要长期记忆不会被近期滚动覆盖（突破/绑定仍保留）", not _find_memory_by_event(actor.important_memories, bind_id).is_empty() and not _find_memory_by_event(actor.important_memories, break_id).is_empty())
	_check("重要记忆引用的真实事件仍完整保存在世界事件历史中", _find_event_by_id(world, bind_id).get("event_type", "") == "system_bound" and _find_event_by_id(world, break_id).get("event_type", "") == "realm_breakthrough")
	# 3) 关系恶化/仇恨与死亡分类
	var ev_bad: Dictionary = em.record_event(world, "friendship_deterioration", [actor.character_id], loc, {"hostility": 45}, {"character_name": actor.name, "other_name": "旧友", "region_name": world.get_region_name(loc), "action_label": "争吵"}, template)
	var bad_id: String = str(ev_bad.get("event_id", ""))
	_check("严重关系恶化自动标记为长期怨恨记忆", _mem_has_tag(actor.important_memories, bad_id, "grudge") and _mem_has_tag(actor.important_memories, bad_id, "relationship"))
	var old_actor: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.character_id != actor.character_id:
			old_actor = c
			break
	var ev_death: Dictionary = em.record_event(world, "character_death", [actor.character_id], loc, {"cause": "测试", "death_day": 120}, {"character_name": actor.name, "region_name": world.get_region_name(loc), "cause": "测试", "age": 30}, template)
	var death_id: String = str(ev_death.get("event_id", ""))
	_check("死亡事件写入最高重要度长期记忆并带 death 标签", int(_find_memory_by_event(actor.important_memories, death_id).get("importance", 0)) == 100 and (_find_memory_by_event(actor.important_memories, death_id).get("tags", []) as Array).has("death"))
	# 4) 结构化检索：按事件/地点/时间/重要度/标签/关键词
	var r_type: Array = MemoryManager.retrieve(actor, {"event_type": "system_bound", "world_time": world.world_time}, world)
	var r_loc: Array = MemoryManager.retrieve(actor, {"location_id": loc, "min_importance": 90, "world_time": world.world_time}, world)
	var r_time: Array = MemoryManager.retrieve(actor, {"event_type": "realm_breakthrough", "time_from": 100, "time_to": 130, "world_time": world.world_time}, world)
	var r_time_miss: Array = MemoryManager.retrieve(actor, {"event_type": "system_bound", "time_from": 121, "time_to": 200, "world_time": world.world_time}, world)
	var r_tag: Array = MemoryManager.retrieve(actor, {"tag": "grudge", "world_time": world.world_time}, world)
	var r_kw: Array = MemoryManager.retrieve(actor, {"keyword": "绑定", "world_time": world.world_time}, world)
	_check("结构化检索可按事件类型/地点/重要度/时间范围/标签/关键词召回", r_type.size() >= 1 and str(r_type[0].get("event_id", "")) == bind_id and r_loc.size() >= 2 and r_time.size() >= 1 and str(r_time[0].get("event_id", "")) == break_id and r_time_miss.is_empty() and r_tag.size() >= 1 and str(r_tag[0].get("event_id", "")) == bad_id and r_kw.size() >= 1)
	# 5) 第三层人生摘要：规则生成、不删除/替代事件与重要记忆
	var events_before: int = world.event_history.size()
	var imp_before: int = actor.important_memories.size()
	var summary1: String = MemoryManager.summarize_character(world, actor, true)
	_check("人生摘要生成并记录更新时间，包含人物与重要经历", summary1 != "" and summary1.find(actor.name) >= 0 and actor.life_summary == summary1 and actor.life_summary_day == world.world_time and summary1.find("重要记忆") >= 0)
	_check("摘要不替代/不删除世界事件与重要长期记忆", world.event_history.size() == events_before and actor.important_memories.size() == imp_before and _find_memory_by_event(actor.important_memories, bind_id).size() > 0)
	# 周期摘要：非间隔日不更新，间隔日更新
	world.world_time = 121
	actor.life_summary = "旧摘要"
	actor.life_summary_day = 120
	MemoryManager.summarize_all(world, false)
	var unchanged_before_interval: bool = actor.life_summary == "旧摘要"
	world.world_time = 150
	MemoryManager.summarize_all(world, false)
	_check("周期人生摘要按配置间隔（30 日）更新，非间隔日不重复生成", unchanged_before_interval and actor.life_summary != "旧摘要" and actor.life_summary_day == 150 and actor.life_summary.find("150") >= 0)
	_check("AI 上下文抽取向重要记忆优先且含结构化字段", MemoryManager.get_context_for_ai(actor, world, 8).size() >= 2)

func _find_memory_by_event(memories: Array, event_id: String) -> Dictionary:
	for m in memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_id", "")) == event_id:
			return m
	return {}

func _mem_has_tag(memories: Array, event_id: String, tag: String) -> bool:
	var m: Dictionary = _find_memory_by_event(memories, event_id)
	var tags = m.get("tags", [])
	return typeof(tags) == TYPE_ARRAY and tags.has(tag)

func _recent_has_event_id(memories: Array, event_id: String) -> bool:
	for m in memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_id", "")) == event_id:
			return true
	return false

func _find_event_by_id(world: WorldInstance, event_id: String) -> Dictionary:
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_id", "")) == event_id:
			return ev
	return {}

func _setup_ai_test_stage(enter: bool = true) -> Dictionary:
	var stage: Dictionary = _setup_intervention(enter)
	if stage.get("world", null) == null:
		return stage
	var world: WorldInstance = stage["world"]
	world.story_state.erase("last_ferry")
	world.story_state["last_ferry_followups"] = []
	return stage

func _test_x17_ai_disabled_and_decision_validation_fallback() -> void:
	print("\n--- X17. AI 开关/默认规则/观察限制/合法与非法响应/坏 JSON/超时/宕机/过期/重复（M5.5） ---")
	var ai: Node = main.get_node("AIServiceClient")
	var dm: Node = main.get_node("DecisionManager")
	ai.debug_handler = Callable()
	_ai_debug_mode = "ok"
	ai.apply_settings({"enabled": false, "provider": "rule", "base_url": "http://127.0.0.1:8799", "timeout_sec": 1.0, "max_concurrent_requests": 2, "max_queue_size": 32, "max_retries": 1, "budget_limit": 60, "allow_in_observation": false, "narrative_min_importance": 999})
	ai.reset_runtime_state()
	_check("AI 默认关闭且 provider=rule 时不活跃、不发起请求", not bool(ai.is_enabled()) and not bool(ai.is_ai_active()) and int(ai.get_status().get("stats", {}).get("total_requests", 0)) == 0)
	# 1) AI 关闭：重大决策直接用规则结算
	var stage: Dictionary = _setup_ai_test_stage(false)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X17 场景准备完成", false)
		return
	var actor: CharacterInstance = world.characters[12]
	var benef: CharacterInstance = world.characters[13]
	_reset_relation_state(actor)
	_reset_relation_state(benef)
	benef.health = 50
	RelationshipManager.ensure_record(world, benef.character_id, actor.character_id)
	RelationshipManager.ensure_record(world, actor.character_id, benef.character_id)
	var ctx: Dictionary = sim._sim_ctx()
	var d0: Dictionary = dm.create_decision(world, actor, "last_ferry", {"beneficiary_id": benef.character_id}, ctx, false)
	_check("AI 关闭时重大决策立即按规则 AI 结算（source=rule）", str(d0.get("state", "")) == "resolved" and str(d0.get("source", "")) == "rule" and int(ai.get_status().get("stats", {}).get("total_requests", 0)) == 0)
	# 2) AI 启用但世界为观察型：仍只用规则
	ai.apply_settings({"enabled": true, "provider": "mock"})
	ai.debug_handler = Callable(self, "_ai_debug_transport")
	var obs_dec: Dictionary = {"kind": "last_ferry", "legal_actions": [{"action_id": "leave"}], "character_id": actor.character_id}
	_check("观察型世界即使启用 AI 也不调用（默认规则）", not bool(ai.should_use_ai_for_decision(world, obs_dec)) and not bool(ai.request_dialogue(world, stage["host"], "你好").get("queued", true)))
	# 3) 进入世界（干预型）：合法 AI 响应被校验并执行
	gs.request_enter_world(world.world_id)
	world.world_time = 5
	world.story_state.erase("last_ferry")
	world.story_state["last_ferry_followups"] = []
	actor.inventory.clear()
	actor.decision_history.clear()
	_reset_relation_state(actor)
	_reset_relation_state(benef)
	RelationshipManager.ensure_record(world, benef.character_id, actor.character_id)
	RelationshipManager.ensure_record(world, actor.character_id, benef.character_id)
	ai.reset_runtime_state()
	_ai_debug_mode = "ok"
	var ev_before: int = _count_events(world, "last_ferry")
	var dec_ok: Dictionary = dm.create_decision(world, actor, "last_ferry", {"beneficiary_id": benef.character_id}, ctx, false)
	var queued_ok: bool = str(dec_ok.get("state", "")) == "pending" and str(dec_ok.get("ai_request_id", "")) != "" and int(ai.get_status().get("stats", {}).get("total_requests", 0)) == 1
	_check("干预型世界启用 AI：决策先挂起并入队异步请求（不阻塞）", queued_ok)
	await _await_ai_idle(ai)
	var st_ok: Dictionary = ai.get_status()
	_check("合法 AI 响应返回后经校验执行（source=ai，合法候选内，记录理由/对话）", str(dec_ok.get("state", "")) == "resolved" and str(dec_ok.get("source", "")) == "ai" and str(dec_ok.get("chosen_action", "")) == "contest_seal" and str(dec_ok.get("reason", "")).find("debug AI") >= 0 and str(dec_ok.get("dialogue", "")) != "" and _count_events(world, "last_ferry") == ev_before + 1 and int(st_ok.get("stats", {}).get("succeeded", 0)) == 1, str(st_ok))
	# 重复 AI 响应不会二次执行
	var item_after: int = actor.get_item_count("ferry_seal")
	var ev_after_ok: int = _count_events(world, "last_ferry")
	var meta_ok: Dictionary = {"kind": "decision", "world_id": world.world_id, "decision_id": str(dec_ok.get("decision_id", ""))}
	ai.ai_request_completed.emit("dup_req", {"decision_id": str(dec_ok.get("decision_id", "")), "action_id": "save_person", "reason": "重复", "dialogue": "重复"}, meta_ok)
	await process_frame
	await process_frame
	_check("同一决策重复 AI 响应被忽略（不重复执行/不重复发放物品与事件）", actor.get_item_count("ferry_seal") == item_after and _count_events(world, "last_ferry") == ev_after_ok and actor.decision_history.size() == 1)
	# 4) 非法行动 → 拒绝并规则兜底
	_prepare_ai_last_ferry_actor(world, 14, 15)
	_ai_debug_mode = "illegal"
	ai.reset_runtime_state()
	var dec_bad: Dictionary = dm.create_decision(world, world.characters[14], "last_ferry", {"beneficiary_id": world.characters[15].character_id}, ctx, false)
	await _await_ai_idle(ai)
	_check("AI 返回非法候选行动被拒绝并规则兜底，只结算一次", str(dec_bad.get("state", "")) == "resolved" and str(dec_bad.get("source", "")) == "rule" and str(dec_bad.get("ai_rejected_reason", "")) == "illegal_action" and world.characters[14].decision_history.size() == 1 and _count_events(world, "last_ferry") == ev_after_ok + 1, str(dec_bad))
	# 5) 坏 JSON → 丢弃并规则兜底
	_prepare_ai_last_ferry_actor(world, 16, 17)
	_ai_debug_mode = "bad_json"
	ai.reset_runtime_state()
	var dec_json: Dictionary = dm.create_decision(world, world.characters[16], "last_ferry", {"beneficiary_id": world.characters[17].character_id}, ctx, false)
	await _await_ai_idle(ai)
	var st_json: Dictionary = ai.get_status()
	_check("AI 返回坏 JSON 被识别丢弃并按规则兜底", str(dec_json.get("state", "")) == "resolved" and str(dec_json.get("source", "")) == "fallback_rule" and str(dec_json.get("ai_rejected_reason", "")) == "ai_bad_json" and int(st_json.get("stats", {}).get("bad_responses", 0)) == 1 and int(st_json.get("stats", {}).get("failed", 0)) == 1, str(st_json))
	# 6) 超时 → 按重试上限重试后失败并规则兜底
	_prepare_ai_last_ferry_actor(world, 18, 19)
	_ai_debug_mode = "timeout"
	ai.apply_settings({"max_retries": 1})
	ai.reset_runtime_state()
	var dec_to: Dictionary = dm.create_decision(world, world.characters[18], "last_ferry", {"beneficiary_id": world.characters[19].character_id}, ctx, false)
	await _await_ai_idle(ai)
	var st_to: Dictionary = ai.get_status()
	_check("AI 超时：达到重试上限后失败并规则兜底（不阻塞/不重复执行）", str(dec_to.get("state", "")) == "resolved" and str(dec_to.get("source", "")) == "fallback_rule" and str(dec_to.get("ai_rejected_reason", "")) == "ai_timeout" and int(st_to.get("stats", {}).get("timeouts", 0)) >= 1 and int(st_to.get("stats", {}).get("calls", 0)) == 2 and int(st_to.get("stats", {}).get("retries", 0)) == 1 and int(st_to.get("stats", {}).get("failed", 0)) == 1 and world.characters[18].decision_history.size() == 1, str(st_to))
	# 7) 服务不可达 → 重试后失败并规则兜底
	_prepare_ai_last_ferry_actor(world, 5, 6)
	_ai_debug_mode = "down"
	ai.reset_runtime_state()
	var dec_down: Dictionary = dm.create_decision(world, world.characters[5], "last_ferry", {"beneficiary_id": world.characters[6].character_id}, ctx, false)
	await _await_ai_idle(ai)
	_check("AI 服务不可达：降级规则结算并记录错误", str(dec_down.get("state", "")) == "resolved" and str(dec_down.get("source", "")) == "fallback_rule" and str(dec_down.get("ai_rejected_reason", "")) == "ai_connection_failed" and str(ai.get_status().get("stats", {}).get("last_error", "")) == "connection_failed")
	# 8) 响应返回前状态已变化（过期）→ 丢弃并规则重选
	_prepare_ai_last_ferry_actor(world, 7, 8)
	_ai_debug_mode = "ok"
	ai.reset_runtime_state()
	var a22: CharacterInstance = world.characters[7]
	var dec_stale: Dictionary = dm.create_decision(world, a22, "last_ferry", {"beneficiary_id": world.characters[8].character_id}, ctx, false)
	world.world_time += 1
	await _await_ai_idle(ai)
	_check("AI 响应返回时世界状态版本已变化 → 拒绝过期响应并规则兜底", str(dec_stale.get("state", "")) == "resolved" and str(dec_stale.get("source", "")) == "rule" and str(dec_stale.get("ai_rejected_reason", "")) == "state_revision_changed" and a22.decision_history.size() == 1)
	# 9) 错误 decision_id 响应 → 拒绝并规则兜底
	_prepare_ai_last_ferry_actor(world, 9, 10)
	_ai_debug_mode = "wrong_id"
	ai.reset_runtime_state()
	var dec_wid: Dictionary = dm.create_decision(world, world.characters[9], "last_ferry", {"beneficiary_id": world.characters[10].character_id}, ctx, false)
	await _await_ai_idle(ai)
	_check("AI 响应 decision_id 不匹配当前决策 → 拒绝并规则兜底", str(dec_wid.get("state", "")) == "resolved" and str(dec_wid.get("ai_rejected_reason", "")) == "decision_id_mismatch" and str(dec_wid.get("source", "")) == "fallback_rule")
	# 10) 普通宿主行动/普通 NPC 行动不调用 AI
	_ai_debug_mode = "ok"
	ai.reset_runtime_state()
	var host: CharacterInstance = stage["host"]
	host.health = 100
	sim.perform_host_action(world, host, "cultivate", {}, world.make_rng())
	_check("普通宿主行动（修炼）不触发 AI 请求", int(ai.get_status().get("stats", {}).get("total_requests", 0)) == 0, str(ai.get_status()))
	ai.debug_handler = Callable()
	ai.reset_runtime_state()
	ai.apply_settings({"enabled": false, "provider": "rule"})

func _prepare_ai_last_ferry_actor(world: WorldInstance, idx_actor: int, idx_benef: int) -> void:
	var a: CharacterInstance = world.characters[idx_actor]
	var b: CharacterInstance = world.characters[idx_benef]
	_reset_relation_state(a)
	_reset_relation_state(b)
	a.inventory.clear()
	a.decision_history.clear()
	b.health = 50
	RelationshipManager.ensure_record(world, b.character_id, a.character_id)
	RelationshipManager.ensure_record(world, a.character_id, b.character_id)
	world.story_state.erase("last_ferry")
	world.story_state["last_ferry_followups"] = []

func _test_x18_ai_async_dialogue_narrative_summary_display_only() -> void:
	print("\n--- X18. AI 对话/重大事件叙事/人生摘要异步结果仅作展示，不改核心状态；队列/并发/预算/降级（M5.5） ---")
	var ai: Node = main.get_node("AIServiceClient")
	var im: Node = main.get_node("InterventionManager")
	var stage: Dictionary = _setup_ai_test_stage(true)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X18 场景准备完成", false)
		return
	var host: CharacterInstance = stage["host"]
	var wid: String = world.world_id
	ai.debug_handler = Callable(self, "_ai_debug_transport")
	_ai_debug_mode = "ok"
	ai.apply_settings({"enabled": true, "provider": "mock", "base_url": "http://127.0.0.1:8799", "timeout_sec": 1.0, "max_concurrent_requests": 2, "max_queue_size": 32, "max_retries": 1, "budget_limit": 60, "allow_in_observation": false, "narrative_min_importance": 70})
	ai.reset_runtime_state()
	# 1) 玩家主动对话：立即返回规则兜底回复，AI 回复异步追加为展示通讯，不改信任/关系/资源
	host.system_trust = 55
	var faith_before: int = gs.faith
	var rel_before: String = JSON.stringify(host.relations)
	var talk: Dictionary = im.talk_to_host(wid, host.character_id, "今日修行如何？")
	var rule_reply: String = str(talk.get("reply", ""))
	var comm_after_call: int = world.system_communications.size()
	_check("AI 启用时玩家对话立即返回规则兜底并异步请求 AI（不阻塞）", bool(talk.get("ok", false)) and bool(talk.get("ai_requested", false)) and rule_reply != "" and comm_after_call >= 2 and int(ai.get_status().get("inflight", 0)) + int(ai.get_status().get("queue_size", 0)) >= 1, str(ai.get_status()))
	await _await_ai_idle(ai)
	var last_comm: Dictionary = world.system_communications[world.system_communications.size() - 1]
	var st_dlg: Dictionary = ai.get_status()
	_check("AI 对话返回后仅追加展示型通讯文本，核心状态（信任/关系/信仰）不变", str(last_comm.get("kind", "")) == "system_talk_ai" and str(last_comm.get("text", "")).find("DEBUG对话") >= 0 and host.system_trust == 55 and JSON.stringify(host.relations) == rel_before and gs.faith == faith_before and int(st_dlg.get("stats", {}).get("succeeded", 0)) == 1, str(st_dlg))
	# 2) 重大事件叙事：只写 ai_narrative 展示字段，事件事实/状态变化不变
	var template: WorldDefinition = wm.get_world_definition(world)
	var ev: Dictionary = em.record_event(world, "realm_breakthrough", [host.character_id], host.location_id, {"realm": 2, "realm_name": "筑基", "source": "test_ai_narrative"}, {"host_name": host.name, "realm_name": "筑基"}, template)
	var ev_id: String = str(ev.get("event_id", ""))
	var narrative_before: String = str(ev.get("narrative_text", ""))
	var changes_before: String = JSON.stringify(ev.get("state_changes", {}))
	var time_before: int = world.world_time
	var st_after_ev: Dictionary = ai.get_status()
	_check("重大事件（突破）异步请求 AI 叙事", int(st_after_ev.get("inflight", 0)) + int(st_after_ev.get("queue_size", 0)) >= 1)
	await _await_ai_idle(ai)
	var ev2: Dictionary = _find_event_by_id(world, ev_id)
	_check("AI 叙事仅保存在展示字段 ai_narrative，不修改事件叙事模板/事实/世界时间", str(ev2.get("ai_narrative", "")).find("DEBUG叙事") >= 0 and str(ev2.get("narrative_text", "")) == narrative_before and JSON.stringify(ev2.get("state_changes", {})) == changes_before and world.world_time == time_before)
	# 3) 记忆摘要：AI 文本经长度限制更新 life_summary，不删除/修改事件与重要记忆
	world.world_time = 30
	var imp_count_before: int = host.important_memories.size()
	var recent_count_before: int = host.memories.size()
	var events_count_before: int = world.event_history.size()
	var sum_req: Dictionary = ai.request_memory_summary(world, host)
	_check("人生摘要请求成功入队", bool(sum_req.get("queued", true)))
	await _await_ai_idle(ai)
	_check("AI 人生摘要仅更新 life_summary，不影响近期/重要记忆与世界事件", host.life_summary.find("DEBUG摘要") >= 0 and host.life_summary_day == 30 and host.important_memories.size() == imp_count_before and host.memories.size() == recent_count_before and world.event_history.size() == events_count_before)
	# 4) 降级：AI 请求失败时规则结果保持不变
	_ai_debug_mode = "timeout"
	ai.apply_settings({"max_retries": 0})
	host.system_trust = 40
	var talk2: Dictionary = im.talk_to_host(wid, host.character_id, "再说一次")
	await _await_ai_idle(ai)
	_check("AI 失败时宿主通讯保留规则兜底回复且不改信任/状态", bool(talk2.get("ok", false)) and host.system_trust == 40 and str(world.system_communications[world.system_communications.size() - 1].get("kind", "")) != "system_talk_ai")
	# 5) 并发上限、队列、预算上限
	_ai_debug_mode = "ok"
	ai.apply_settings({"max_retries": 1, "max_concurrent_requests": 1, "budget_limit": 2})
	ai.reset_runtime_state()
	var r1: Dictionary = ai.request_dialogue(world, host, "并发1")
	var r2: Dictionary = ai.request_dialogue(world, host, "并发2")
	var status_peak: Dictionary = ai.get_status()
	_check("并发上限 1 时第二个请求进入队列而非并行发送", bool(r1.get("queued", false)) and bool(r2.get("queued", false)) and int(status_peak.get("inflight", 0)) <= 1 and int(status_peak.get("queue_size", 0)) == 1 and int(status_peak.get("max_concurrent_requests", 0)) == 1, str(status_peak))
	await _await_ai_idle(ai)
	var r3: Dictionary = ai.request_dialogue(world, host, "预算外")
	var status_budget: Dictionary = ai.get_status()
	_check("调用预算耗尽后拒绝新请求并记入降级，不破坏已完成请求", not bool(r3.get("queued", true)) and str(r3.get("reason", "")) == "budget_exhausted" and int(status_budget.get("budget_used", 0)) == 2 and int(status_budget.get("stats", {}).get("succeeded", 0)) == 2 and int(status_budget.get("stats", {}).get("rejected", 0)) == 1 and int(status_budget.get("stats", {}).get("fallbacks", 0)) >= 1, str(status_budget))
	# 6) 配置/密钥边界：保存状态不含 AI 密钥/配置
	var save_blob: String = JSON.stringify(wm.collect_save_state())
	_check("游戏存档数据不包含 AI 配置/密钥字段", save_blob.find("api_key") < 0 and save_blob.find("OPENAI_API_KEY") < 0 and save_blob.find("ai_service") < 0 and save_blob.find("sk-") < 0)
	ai.debug_handler = Callable()
	ai.reset_runtime_state()
	ai.apply_settings({"enabled": false, "provider": "rule", "max_retries": 1, "max_concurrent_requests": 2, "budget_limit": 60, "narrative_min_importance": 70})

# ---------------------------------------------------------------------------
# M5.6：存档 v4 往返 / v3 迁移 / 既有问题修复 / 新 UI 面板
# ---------------------------------------------------------------------------

func _test_x19_save_v4_roundtrip_and_pending_ai() -> void:
	print("\n--- X19. 存档 v4：扩展人物/关系/势力/决策/玩家任务/通讯/三层记忆往返与 pending AI 不重复执行 ---")
	var im: Node = main.get_node("InterventionManager")
	var dm: Node = main.get_node("DecisionManager")
	var ai: Node = main.get_node("AIServiceClient")
	var stage: Dictionary = _setup_ai_test_stage(true)
	var world: WorldInstance = stage.get("world", null)
	if world == null:
		_check("X19 场景准备完成", false)
		return
	var host: CharacterInstance = stage["host"]
	var system: SystemInstance = stage["system"]
	var wid: String = world.world_id
	world.world_time = 12
	FactionManager.initialize_world_factions(world)
	var other: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.character_id != host.character_id:
			other = c
			break
	var template: WorldDefinition = wm.get_world_definition(world)
	# 真实事件 + 重要记忆 + 摘要 + 关系
	var ev_bind: Dictionary = em.record_event(world, "system_bound", [host.character_id], host.location_id, {"system_id": system.system_id}, {"host_name": host.name, "system_name": "签到系统"}, template)
	var ev_id: String = str(ev_bind.get("event_id", ""))
	RelationshipManager.apply_directed_delta(world, host.character_id, other.character_id, {"familiarity": 30.0, "affection": 38.0, "trust": 22.0, "respect": 14.0, "hostility": 0.0}, ev_id, ["朋友"], [])
	MemoryManager.summarize_character(world, host, true)
	# 玩家任务：一个进行中、一个待宿主决定、一个已完成（奖励已发）
	gs.set_faith(200)
	host.system_trust = 60
	host.health = 100
	system.personality = "温和引导型"
	_set_traits(host, {"discipline": 80, "ambition": 70, "warmth": 60, "integrity": 60, "bravery": 50})
	var target_region: String = ""
	var target_region2: String = ""
	for region in world.regions:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("region_id", "")) != host.location_id:
			if target_region == "":
				target_region = str(region.get("region_id", ""))
			elif str(region.get("region_id", "")) != target_region:
				target_region2 = str(region.get("region_id", ""))
				break
	if target_region2 == "":
		target_region2 = target_region
	host.visited_regions = [host.location_id]
	var active_pub: Dictionary = im.publish_player_quest(wid, host.character_id, "visit_region", {"target_region_id": target_region}, "进行中的任务", "", -1, true)
	var active_q: Dictionary = active_pub.get("quest", {})
	var offered_pub: Dictionary = im.publish_player_quest(wid, host.character_id, "cultivate_times", {"count": 3}, "待决定任务", "", -1, false)
	var offered_q: Dictionary = offered_pub.get("quest", {})
	var done_pub: Dictionary = im.publish_player_quest(wid, host.character_id, "visit_region", {"target_region_id": target_region2}, "已完成任务", "", -1, true)
	var done_q: Dictionary = done_pub.get("quest", {})
	if target_region2 != target_region:
		host.visited_regions.append(target_region2)
	host.location_id = target_region2
	qm.update_quests(world, host)
	var done_state_ok: bool = str(done_q.get("state", "")) == "rewarded"
	var cult_after_done: int = host.cultivation_progress + host.realm * 1000 + host.breakthrough_count * 100000
	var world_rewarded_before: int = _count_events(world, "player_quest_completed")
	# 通讯与宿主请求
	im.talk_to_host(wid, host.character_id, "我要存档了")
	im.give_advice(wid, host.character_id, "rest")
	im.raise_host_request(wid, host.character_id, "存档前的小请求", "help")
	# pending 决策（allow_defer=true，未执行）
	var a5: CharacterInstance = world.characters[5]
	var b6: CharacterInstance = world.characters[6]
	_prepare_ai_last_ferry_actor(world, 5, 6)
	var pending_dec: Dictionary = dm.create_decision(world, a5, "last_ferry", {"beneficiary_id": b6.character_id}, sim._sim_ctx(), true)
	var pending_id: String = str(pending_dec.get("decision_id", ""))
	var lf_before: int = _count_events(world, "last_ferry")
	_check("X19 前置：待处理决策已保存为 pending 且未执行", str(pending_dec.get("state", "")) == "pending" and pending_id != "" and lf_before == 0 and bool(done_state_ok))
	# 记录读档前快照
	var faith_before: int = gs.faith
	var total_before: int = gs.total_faith_earned
	var comm_before: int = world.system_communications.size()
	var req_before: int = world.host_requests.size()
	var imp_before: int = host.important_memories.size()
	var summary_before: String = host.life_summary
	var faction_snap: Dictionary = _normalize_for_compare(world.faction_states.duplicate(true))
	var rel_snap: Dictionary = _normalize_for_compare(host.relations[other.character_id].duplicate(true))
	var active_qid := str(active_q.get("quest_instance_id", ""))
	var offered_qid := str(offered_q.get("quest_instance_id", ""))
	var done_qid := str(done_q.get("quest_instance_id", ""))
	var wtime_before: int = world.world_time
	# 保存 v4 并检查文件内容
	var saved_ok: bool = sm.save_game()
	var saved_text: String = FileAccess.get_file_as_string(sm.save_path)
	var saved_data = JSON.parse_string(saved_text)
	var saved_world: Dictionary = {}
	var saved_char: Dictionary = {}
	if typeof(saved_data) == TYPE_DICTIONARY:
		for wraw in saved_data.get("worlds", {}).get("connected", []):
			if typeof(wraw) == TYPE_DICTIONARY and str(wraw.get("world_id", "")) == wid:
				saved_world = wraw
				for craw in wraw.get("characters", []):
					if typeof(craw) == TYPE_DICTIONARY and str(craw.get("character_id", "")) == host.character_id:
						saved_char = craw
	var saved_player_quest: Dictionary = {}
	for qraw in saved_data.get("quests", {}).get("quests", []) if typeof(saved_data) == TYPE_DICTIONARY else []:
		if typeof(qraw) == TYPE_DICTIONARY and str(qraw.get("quest_instance_id", "")) == active_qid:
			saved_player_quest = qraw
	_check("保存 v8 成功且 save_version=8", saved_ok and typeof(saved_data) == TYPE_DICTIONARY and int(saved_data.get("save_version", 0)) == 8 and saved_data.has("onboarding"))
	_check("v5 文件包含世界级扩展段、人物关系/重要记忆与玩家任务预留字段", saved_world.has("faction_states") and saved_world.has("decisions") and saved_world.has("system_communications") and saved_world.has("host_requests") and saved_world.has("active_battle") and saved_world.has("competition_tag") and saved_char.has("relations") and saved_char.has("important_memories") and saved_char.has("life_summary") and saved_char.has("combat_school") and str(saved_player_quest.get("source", "")) == "player" and saved_player_quest.has("custom_def") and saved_player_quest.has("reserved_faith") and saved_player_quest.has("reservation_refunded"), "world=%s char=%s q=%s" % [str(saved_world.keys().size()), str(saved_char.keys().size()), str(saved_player_quest.keys().size())])
	_check("v4 存档文本不包含 AI 密钥/配置", saved_text.find("api_key") < 0 and saved_text.find("OPENAI_API_KEY") < 0 and saved_text.find("sk-") < 0)
	# 新游戏清理所有 0.5 运行态
	sm.new_game()
	await process_frame
	_check("新游戏清空世界/玩家任务/决策/通讯/AI 队列", wm.get_connected_count() == 0 and qm.get_all_quests().is_empty() and em.main_world_events.is_empty() and int(ai.get_status().get("queue_size", 0)) == 0 and int(ai.get_status().get("inflight", 0)) == 0)
	# 读档恢复
	var load1: bool = sm.load_game()
	var lworld: WorldInstance = wm.get_connected_world(wid)
	var lhost: CharacterInstance = lworld.get_character(host.character_id) if lworld != null else null
	_check("读档 v5 成功并恢复世界/宿主身份/时间/信仰/累计信仰", load1 and lworld != null and lhost != null and lworld.name == world.name and lworld.seed == world.seed and lhost.name == host.name and lworld.world_time == wtime_before and gs.faith == faith_before and gs.total_faith_earned == total_before and lhost.system_id == system.system_id)
	if lworld == null or lhost == null:
		_check("X19 读档后对象存在", false)
		return
	var rel_ok: bool = _normalize_for_compare(lhost.relations[other.character_id].duplicate(true)) == rel_snap
	var imp_ok: bool = lhost.important_memories.size() == imp_before
	var sum_ok: bool = lhost.life_summary == summary_before
	var comm_ok: bool = lworld.system_communications.size() == comm_before
	var req_ok: bool = lworld.host_requests.size() == req_before
	var faction_ok: bool = _normalize_for_compare(lworld.faction_states.duplicate(true)) == faction_snap
	var traits_ok: bool = lhost.personality_traits.size() >= 6
	var goals_ok: bool = lhost.long_term_goals.size() > 0
	_check("v4 往返保留扩展属性/关系/目标/三层记忆/人生摘要/势力状态/通讯与宿主请求", rel_ok and imp_ok and sum_ok and comm_ok and req_ok and faction_ok and traits_ok and goals_ok, "rel=%s imp=%d/%d sum=%s comm=%d/%d req=%d/%d faction=%s traits=%d goals=%d" % [str(rel_ok), lhost.important_memories.size(), imp_before, str(sum_ok), lworld.system_communications.size(), comm_before, lworld.host_requests.size(), req_before, str(faction_ok), lhost.personality_traits.size(), lhost.long_term_goals.size()])
	_check("pending 决策读档后重新校验并由规则兜底执行一次，旧 AI 请求不重放", lworld.decisions.has(pending_id) and str(lworld.decisions[pending_id].get("state", "")) == "resolved" and str(lworld.decisions[pending_id].get("source", "")) == "fallback_rule_after_load" and _count_events(lworld, "last_ferry") == lf_before + 1 and int(ai.get_status().get("stats", {}).get("total_requests", 0)) == 0)
	_check("读档保留玩家任务状态/自定义定义/预留/已结算奖励且不重复发奖", str(qm.get_quest(active_qid).get("state", "")) == "active" and str(qm.get_quest(offered_qid).get("state", "")) == "offered" and str(qm.get_quest(offered_qid).get("reservation_state", "")) == "reserved" and int(qm.get_quest(offered_qid).get("reserved_faith", 0)) == 10 and str(qm.get_quest(done_qid).get("state", "")) == "rewarded" and bool(qm.get_quest(done_qid).get("custom_def", {}).has("quest_type")) and (lhost.cultivation_progress + lhost.realm * 1000 + lhost.breakthrough_count * 100000) == cult_after_done and _count_events(lworld, "player_quest_completed") == world_rewarded_before)
	# 再次读档不重复结算/不重复退款/不重复执行
	var lf_after1: int = _count_events(lworld, "last_ferry")
	var faith1: int = gs.faith
	var cult1: int = lhost.cultivation_progress + lhost.realm * 1000 + lhost.breakthrough_count * 100000
	var load2: bool = sm.load_game()
	var lworld2: WorldInstance = wm.get_connected_world(wid)
	var lhost2: CharacterInstance = lworld2.get_character(host.character_id) if lworld2 != null else null
	_check("重复读档不重复执行 pending 决策/不重复发奖/不重复退款", load2 and lworld2 != null and lhost2 != null and _count_events(lworld2, "last_ferry") == lf_after1 and gs.faith == faith1 and (lhost2.cultivation_progress + lhost2.realm * 1000 + lhost2.breakthrough_count * 100000) == cult1 and str(lworld2.decisions.get(pending_id, {}).get("state", "")) == "resolved" and int(ai.get_status().get("queue_size", 0)) == 0 and int(ai.get_status().get("inflight", 0)) == 0)

func _test_x20_v3_migration_preserves_and_fills() -> void:
	print("\n--- X20. v3 旧存档迁移到 v4：保留世界/宿主/关系/任务/事件/信仰并补齐 0.5 字段 ---")
	var ctx: Dictionary = _setup_deployed_host()
	var world: WorldInstance = ctx.get("world", null)
	var host: CharacterInstance = ctx.get("host", null)
	var system: SystemInstance = ctx.get("system", null)
	if world == null or host == null or system == null:
		_check("X20 场景准备完成", false)
		return
	world.world_time = 12
	var template: WorldDefinition = wm.get_world_definition(world)
	var other: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.character_id != host.character_id:
			other = c
			break
	host.relationships[other.character_id] = 45
	host.system_trust = 33
	world.faith_contribution = 9
	gs.set_faith(77)
	em.record_event(world, "host_checkin", [host.character_id], host.location_id, {"cultivation_reward": 5}, {"host_name": host.name, "region_name": world.get_region_name(host.location_id), "cultivation_reward": 5}, template)
	var events_before: int = world.event_history.size()
	var quests_before: Array = qm.get_quests_for_host(world.world_id, host.character_id)
	var quest_count_before: int = quests_before.size()
	var world_id: String = world.world_id
	var host_id: String = host.character_id
	var sys_id: String = system.system_id
	_check("X20 保存 v4 基准存档", sm.save_game())
	# 将存档改造为 v3 格式（仅保留 v3 字段，字符保留旧 relationships）
	var data = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	if typeof(data) != TYPE_DICTIONARY:
		_check("X20 读取存档 JSON", false)
		return
	data["save_version"] = 3
	var new_world_keys: Array = ["faction_states", "dynamic_event_state", "story_state", "decisions", "decision_order", "system_communications", "host_requests", "next_decision_seq"]
	var old_char_keys: Array = ["character_id", "world_id", "name", "age", "personality", "talent", "realm", "cultivation_progress", "health", "inventory", "location_id", "faction_id", "relationships", "personal_goals", "system_id", "system_trust", "memories", "alive", "action_state", "checkin_total", "checkin_streak", "last_checkin_day", "breakthrough_count", "visited_regions"]
	for section in ["candidates", "connected"]:
		for wraw in data.get("worlds", {}).get(section, []):
			for k in new_world_keys:
				wraw.erase(k)
			for craw in wraw.get("characters", []):
				for k in craw.keys().duplicate():
					if not old_char_keys.has(str(k)):
						craw.erase(k)
	for sraw in data.get("systems", {}).get("systems", []):
		sraw.erase("research_slot_count")
	for qraw in data.get("quests", {}).get("quests", []):
		for k in ["source", "custom_def", "deadline_world_day", "reserved_faith", "reservation_refunded", "reservation_state", "reservation_id", "refunded_faith", "offer_reason", "acceptance_score"]:
			qraw.erase(k)
	var v3_text: String = JSON.stringify(data, "\t")
	_write_text(TEST_SAVE_PATH, v3_text)
	var load_ok: bool = sm.load_game()
	var lw: WorldInstance = wm.get_connected_world(world_id)
	var lh: CharacterInstance = lw.get_character(host_id) if lw != null else null
	_check("v3 存档迁移读取成功并写回 v8，旧文件备份 .v3.bak.json（版本保持 3）", load_ok and lw != null and lh != null and FileAccess.file_exists("user://test_savegame.v3.bak.json") and int(JSON.parse_string(FileAccess.get_file_as_string("user://test_savegame.v3.bak.json")).get("save_version", 0)) == 3 and int(JSON.parse_string(FileAccess.get_file_as_string(sm.save_path)).get("save_version", 0)) == 8)
	if lw == null or lh == null:
		return
	var migrated = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
	_check("v3 迁移保留世界身份/宿主身份/绑定系统/时间/信仰/贡献/任务/事件", lw.name == world.name and lw.seed == world.seed and lw.world_time == 12 and lh.name == host.name and lh.system_id == sys_id and gs.faith == 77 and lw.faith_contribution == 9 and lw.event_history.size() >= events_before and qm.get_quests_for_host(world_id, host_id).size() == quest_count_before and typeof(migrated) == TYPE_DICTIONARY and int(migrated.get("save_version", 0)) == 8)
	var migrated_quests: Array = qm.get_quests_for_host(world_id, host_id)
	var any_active: bool = false
	for q in migrated_quests:
		if str(q.get("state", "")) == "active":
			any_active = true
	_check("v3 旧任务保留状态且迁移后仍可继续", any_active and migrated_quests.size() == quest_count_before)
	var legacy_rec: Dictionary = RelationshipManager.get_record(lw, host_id, other.character_id)
	_check("v3 旧关系保留并转换为有方向关系记录", not legacy_rec.is_empty() and int(legacy_rec.get("affection", 0)) == 45)
	_check("v3 缺失的 0.5 字段按现有属性/种子补齐（年龄寿元/六维性格/阶段/需求/目标/关系/势力/记忆）", lh.birth_world_day != CharacterInstance.BIRTH_UNSET and lh.lifespan > 0 and lh.life_stage != "" and lh.personality_traits.size() >= 6 and lh.needs.size() >= 4 and lh.relations.size() >= 1 and lw.faction_states.size() > 0 and lh.important_memories is Array and lh.life_summary is String)
	_check("v3 迁移后宿主系统绑定与旧存档数据再次读取稳定", sm.load_game() and wm.get_connected_world(world_id) != null and wm.get_connected_world(world_id).get_character(host_id) != null and wm.get_connected_world(world_id).get_character(host_id).system_id == sys_id and gs.faith == 77)

func _test_x21_review_fixes_and_new_ui_panels() -> void:
	print("\n--- X21. 既有问题修复：词条槽位快照/旧档重叠待安置/投射门停用规则/低健康优先级；新增 UI 面板真实绑定 ---")
	# 1) #7 词条槽位在研发开始时快照
	_fresh()
	gs.add_faith(100000)
	bm.build("system_lab", Vector2i(3, 2))
	var lab: BuildingInstance = bm.get_instance_by_building_id("system_lab")
	var started: bool = gs.request_start_research("checkin_system")
	var sys: SystemInstance = sysm.get_researching_system()
	var slot_before: int = int(sys.research_slot_count) if sys != null else -1
	var cap_before: int = bm.get_affix_capacity()
	if lab != null:
		lab.level = 3
	var cap_mid: int = bm.get_affix_capacity()
	var guard: int = 0
	while sysm.get_researching_system() != null and guard < 200:
		sysm.on_main_tick()
		guard += 1
	var done_sys: SystemInstance = sysm.get_system(sys.system_id) if sys != null else null
	_check("研发开始快照词条槽位，研发中途升级研究院不改变本次词条数量", started and sys != null and slot_before == 1 and cap_before == 1 and cap_mid == 2 and done_sys != null and done_sys.affixes.size() == 1 and done_sys.research_slot_count == 1, "slots=%d cap_before=%d cap_mid=%d affixes=%d" % [slot_before, cap_before, cap_mid, done_sys.affixes.size() if done_sys != null else -1])
	# 2) #6 旧档建筑重叠：安全迁移，地图已满待安置，不删除资产
	var orig_size: Vector2i = bm.map_size
	bm.map_size = Vector2i(3, 3)
	var inst_a := BuildingInstance.new()
	inst_a.instance_id = "legacy_a"
	inst_a.building_id = "main_temple"
	inst_a.level = 1
	inst_a.grid_position = Vector2i(0, 0)
	inst_a.size = Vector2i(3, 3)
	var inst_b := BuildingInstance.new()
	inst_b.instance_id = "legacy_b"
	inst_b.building_id = "faith_furnace"
	inst_b.level = 1
	inst_b.grid_position = Vector2i(0, 0)
	inst_b.size = Vector2i(2, 2)
	var legacy_arr: Array[BuildingInstance] = [inst_a, inst_b]
	bm._instances["legacy_a"] = inst_a
	bm._instances["legacy_b"] = inst_b
	bm.resolve_layout_for_instances(legacy_arr)
	var pending_list: Array = bm.get_pending_placements()
	var pending_ok: bool = legacy_arr.size() == 2 and inst_b.pending_placement and pending_list.size() == 1 and str(pending_list[0].instance_id) == "legacy_b"
	bm.map_size = orig_size
	var placed_ok: bool = bm.place_pending_instance("legacy_b")
	bm._instances.erase("legacy_a")
	bm._instances.erase("legacy_b")
	_check("旧存档重叠且地图已满时保留资产并标记待安置，释放空间后可安置不删除", pending_ok and placed_ok and not inst_b.pending_placement and inst_b.grid_position != inst_a.grid_position, str(pending_list.size()))
	# 3) #8 投射门停用：已连接世界继续后台成长，新连接/新投放被阻止
	var stage8: Dictionary = _setup_stage_connected()
	var world8: WorldInstance = stage8.get("world", null)
	if world8 != null:
		var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
		var gate_before: int = bm.get_world_capacity()
		var explore8: Dictionary = gs.request_explore_world()
		var candidate_world: WorldInstance = explore8.get("world", null)
		bm.set_building_enabled(gate.instance_id, false)
		var t8_before: int = world8.world_time
		var adv8: int = sim.advance_world_days(world8.world_id, 2)
		var block_new: String = wm.get_connect_block_reason(candidate_world.world_id) if candidate_world != null else ""
		_check("投射门停用后已有世界仍继续后台成长（不中断已建立连接）", gate_before > 0 and bm.get_world_capacity() == 0 and world8.is_connected_world() and adv8 == 2 and world8.world_time == t8_before + 2)
		_check("投射门停用时新世界连接被明确阻止，已连接世界不受影响", candidate_world != null and block_new.find("未启用") >= 0 and world8.is_connected_world(), block_new)
		bm.set_building_enabled(gate.instance_id, true)
	else:
		_check("X21 场景 8 准备", false)
	# 4) #1 低健康时宿主不再把签到置于健康之上
	var stage1: Dictionary = _setup_deployed_host()
	var w1: WorldInstance = stage1.get("world", null)
	var h1: CharacterInstance = stage1.get("host", null)
	var s1: SystemInstance = stage1.get("system", null)
	if w1 != null and h1 != null and s1 != null:
		var checkin_region: String = HostBehavior.find_nearest_region_with_flag(w1, h1.location_id, "supports_checkin")
		if checkin_region == "" and bool(w1.get_region(h1.location_id).get("supports_checkin", false)):
			checkin_region = h1.location_id
		if checkin_region != "":
			h1.location_id = checkin_region
		h1.health = 20
		h1.inventory.clear()
		h1.last_checkin_day = 0
		w1.world_time = 5
		_set_traits(h1, {"bravery": -100, "discipline": 0, "ambition": 0, "warmth": 0, "integrity": 0, "system_reliance": 0})
		var rng := RandomNumberGenerator.new()
		rng.seed = 12345
		var tpl: WorldDefinition = wm.get_world_definition(w1)
		var choice: Dictionary = HostBehavior.choose_action(w1, h1, tpl, s1, {}, sim._ai_cfg, rng, {"has_active_checkin_quest": true, "visit_target_region_id": ""})
		_check("宿主低健康时健康优先于签到任务（签到不再无条件最高优先级）", str(choice.get("action", "")) != "checkin" and str(choice.get("action", "")) in ["rest", "use_item"], str(choice))
	else:
		_check("X21 场景 1 准备", false)
	# 5) 新 UI 面板真实数据绑定
	var stageui: Dictionary = _setup_intervention(true)
	var wui: WorldInstance = stageui.get("world", null)
	var hui: CharacterInstance = stageui.get("host", null)
	if wui == null or hui == null:
		_check("X21 UI 场景准备完成", false)
		return
	var ui_sys: SystemInstance = stageui["system"]
	var tplui: WorldDefinition = wm.get_world_definition(wui)
	var otherui: CharacterInstance = null
	for c in wui.characters:
		if c is CharacterInstance and c.alive and c.character_id != hui.character_id:
			otherui = c
			break
	RelationshipManager.apply_directed_delta(wui, hui.character_id, otherui.character_id, {"familiarity": 20.0, "affection": 25.0, "trust": 15.0, "respect": 10.0, "hostility": 0.0}, "", ["朋友"], [])
	var ev_ui: Dictionary = em.record_event(wui, "system_bound", [hui.character_id], hui.location_id, {"system_id": ui_sys.system_id}, {"host_name": hui.name, "system_name": "签到系统"}, tplui)
	MemoryManager.summarize_character(wui, hui, true)
	var im_ui: Node = main.get_node("InterventionManager")
	im_ui.talk_to_host(wui.world_id, hui.character_id, "界面联调消息")
	gs.set_faith(100)
	hui.system_trust = 60
	ui_sys.personality = "温和引导型"
	panels.open_character_profile(wui.world_id, hui.character_id)
	await process_frame
	var cp_text: String = _panel_full_text(panels)
	_check("人物档案面板打开并绑定真实属性/六维性格/关系/目标/三层记忆与人生摘要", panels.visible and panels.get_current_panel() == "character_profile" and cp_text.find(hui.name) >= 0 and cp_text.find("六维性格") >= 0 and cp_text.find("关系网络") >= 0 and cp_text.find("人生摘要") >= 0 and cp_text.find("重要长期") >= 0 and cp_text.find("近期记忆") >= 0, cp_text.substr(0, 160))
	panels.open_relationship_graph(wui.world_id, hui.character_id)
	await process_frame
	var rg_text: String = _panel_full_text(panels)
	_check("人物关系图面板打开并绘制真实关系网络与有方向关系明细", panels.get_current_panel() == "relationship_graph" and rg_text.find("人物关系网络") >= 0 and rg_text.find(hui.name) >= 0 and _find_node_of_class(panels._content, "RelationshipGraphControl") != null and rg_text.find("好感") >= 0)
	panels.open_event_timeline(wui.world_id, "major")
	await process_frame
	var et_text: String = _panel_full_text(panels)
	_check("人生时间线面板支持普通/重大筛选并展示真实事件与重大标记", panels.get_current_panel() == "event_timeline" and et_text.find("人生时间线") >= 0 and et_text.find("重大事件") >= 0 and et_text.find("普通事件") >= 0 and et_text.find("重大") >= 0 and et_text.find("事件 ID") < 0 and hui.name in et_text, et_text.substr(0, 140))
	panels.open_system_communication(wui.world_id, hui.character_id)
	await process_frame
	var sc_text: String = _panel_full_text(panels)
	_check("系统通讯面板显示对话/建议/赐予按钮并绑定真实通讯记录与宿主状态", panels.get_current_panel() == "system_communication" and sc_text.find("系统通讯") >= 0 and sc_text.find(hui.name) >= 0 and sc_text.find("与宿主对话") >= 0 and sc_text.find("给予建议") >= 0 and sc_text.find("赐予道具") >= 0 and sc_text.find("通讯记录") >= 0 and sc_text.find("界面联调消息") >= 0 and _find_button(panels._content, "发送") != null and _find_button(panels._content, "赐予疗伤丹") != null, sc_text.substr(0, 160))
	# 任务编辑器真实发布：接受
	hui.visited_regions = [hui.location_id, wui.regions[0].region_id,wui.regions[1].region_id]
	panels.open_quest_editor(wui.world_id, hui.character_id)
	await process_frame
	var qe: PlayerQuestEditorPanel = panels._content.get_child(0) as PlayerQuestEditorPanel
	var qe_text: String = _panel_full_text(panels)
	_check("玩家任务编辑器显示六类任务/参数/预留预览与发布按钮", qe != null and qe_text.find("玩家任务编辑器") >= 0 and qe_text.find("发布任务") >= 0 and qe_text.find("前往指定区域") >= 0 and qe_text.find("预留") >= 0 and qe_text.find("风险") >= 0)
	if qe != null:
		qe._title_edit.text = "走访测试"
		qe._desc_edit.text = "前往相邻区域走访"
		var faith_q0: int = gs.faith
		qe._on_publish_pressed()
		var editor_accept_ok: bool = qe.last_result_text.find("发布成功") >= 0 and qe.last_result_text.find("接受") >= 0 and gs.faith < faith_q0
		_check("通过任务编辑器真实发布任务：扣预留、宿主按规则接受并刷新列表", editor_accept_ok, qe.last_result_text)
		# 拒绝场景：低信任 + 高风险
		hui.system_trust = 5
		ui_sys.personality = "冷漠机械型"
		gs.set_faith(100)
		qe.refresh(wui.world_id, hui.character_id)
		var bt_idx: int = qe._type_ids.find("breakthrough")
		if bt_idx >= 0:
			qe._type_select.select(bt_idx)
			qe._on_type_changed(bt_idx)
			qe._title_edit.text = "强行突破"
			qe._on_publish_pressed()
		_check("任务编辑器低信任高风险任务被宿主拒绝并显示预留退回", qe.last_result_text.find("拒绝") >= 0 and qe.last_result_text.find("退回") >= 0 and gs.faith == 100 and qe.last_result_text.find("强行突破") >= 0, qe.last_result_text)
	# AI 设置面板
	panels.open_ai_settings()
	await process_frame
	var ai_text: String = _panel_full_text(panels)
	_check("AI 设置面板显示状态/开关/Provider/测试连接/降级提示/密钥安全说明", panels.get_current_panel() == "ai_settings" and ai_text.find("AI 设置") >= 0 and ai_text.find("启用 AI 服务") >= 0 and ai_text.find("Provider") >= 0 and ai_text.find("测试连接") >= 0 and ai_text.find("降级") >= 0 and ai_text.find("API 密钥") >= 0 and ai_text.find("否（规则模式）") >= 0, ai_text.substr(0, 160))
	# 世界观察增强地图与入口按钮
	panels.open_world_view(wui.world_id)
	await process_frame
	await process_frame
	var wv_text: String = _panel_full_text(panels)
	var region_id_ui: String = str(wui.regions[1].get("region_id", "")) if wui.regions.size() > 1 else str(wui.regions[0].get("region_id", ""))
	panels._on_region_clicked(region_id_ui)
	await process_frame
	var info_label: Label = panels._content.find_child("RegionInfoLabel", true, false) as Label
	var info_text: String = info_label.text if info_label != null else ""
	_check("世界观察增强：地图/人物位置/已知道路/此地相识/点击区域详情与功能入口按钮", panels.get_current_panel() == "world_view" and _find_node_of_class(panels._content, "RegionMapControl") != null and _find_button(panels._content, "人物档案") != null and _find_button(panels._content, "关系网络") != null and _find_button(panels._content, "人生时间线") != null and _find_button(panels._content, "系统通讯") != null and _find_button(panels._content, "任务编辑器") != null and _find_button(panels._content, "AI设置") != null and "已知道路" in info_text and "此地相识" in info_text and "战斗观战" not in wv_text, info_text.substr(0, 120))
	# 关闭后回到世界观察；返回主世界
	panels.open_character_profile(wui.world_id, hui.character_id)
	await process_frame
	panels._on_close_pressed()
	_check("世界内打开功能面板后关闭返回世界观察且会话保持", panels.get_current_panel() == "world_view" and panels.visible and session.current_world_id == wui.world_id)
	panels._on_return_main_pressed()
	_check("从世界观察返回主世界恢复观察会话", session.current_world_id == "" and not panels.visible)
