extends SceneTree
## v0.9.1 新手体验回归测试：正式开局赠送（1 世界 + 1 系统）、开局无信仰熔炉、初始信仰、
## 建筑图鉴/新手教程面板、主线上游步骤与读档往返。
## 运行：Godot console --headless --fixed-fps 60 --path . --script res://tests/test_v091_starter.gd

const TEST_SAVE_PATH := "user://test_v091_save.json"

var main: Node
var gs: Node
var bm: Node
var sm: Node
var tm: Node
var wm: Node
var sysm: Node
var ml: Node
var ui: Control
var _passed: int = 0
var _failed: int = 0

func _initialize() -> void:
	await _run_all()

func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[PASS] " + name)
	else:
		_failed += 1
		print("[FAIL] " + name + (" | " + detail if detail != "" else ""))

func _run_all() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	gs = main.get_node("GameState")
	bm = main.get_node("BuildingManager")
	sm = main.get_node("SaveManager")
	tm = main.get_node("TickManager")
	wm = main.get_node("WorldManager")
	sysm = main.get_node("SystemManager")
	ml = main.get_node("MainLineManager")
	ui = main.get_node("UI/MainUI")
	sm.save_path = TEST_SAVE_PATH
	_cleanup()

	# 1) 启动后的正式开局
	sm.new_game(true)
	await process_frame
	_check("正式开局赠送主神殿 + 观测台 + 投射门 + 系统研究院（无信仰熔炉）", bm.get_all_buildings().size() == 4 and bm.get_instance_by_building_id("main_temple") != null and bm.get_instance_by_building_id("observatory") != null and bm.get_instance_by_building_id("projection_gate") != null and bm.get_instance_by_building_id("system_lab") != null and bm.get_instance_by_building_id("faith_furnace") == null, "count=%d" % bm.get_all_buildings().size())
	var all_lv1: bool = true
	for inst in bm.get_all_buildings():
		if inst.level != 1:
			all_lv1 = false
	_check("开局赠送的 4 座基础建筑均为 Lv.1", all_lv1)
	_check("开局赠送建筑布局合法且不预激活任何组合", bm.resolve_layout_for_instances(bm.get_all_buildings()) == 0 and bm.get_active_combos().is_empty(), "combos=%s" % str(bm.get_active_combo_ids()))
	_check("正式开局赠送 30 点初始信仰", gs.faith == 30, "faith=%d" % gs.faith)
	_check("初始信仰不计入累计信仰（主线第 1 步仍待完成）", gs.total_faith_earned == 0 and not ml.is_step_completed("accumulate_faith"))
	_check("开局无信仰产出（未建熔炉）", bm.get_total_production() == 0)
	_check("正式开局赠送 1 个已连接的 1 星初始世界", wm.get_connected_count() == 1 and wm.get_candidate_count() == 0 and wm.get_connected_worlds()[0].stars == 1 and wm.get_discovered_world_count() >= 1, "connected=%d" % wm.get_connected_count())
	_check("初始世界不是竞争/污染世界", not wm.get_connected_worlds()[0].is_competition_world() and str(wm.get_connected_worlds()[0].get_world_state()) == "normal")
	_check("正式开局赠送 1 个已研发待投放的签到系统（无词条）", sysm.get_all_systems().size() == 1 and sysm.get_all_systems()[0].system_type_id == "checkin_system" and sysm.get_all_systems()[0].is_researched() and sysm.get_all_systems()[0].affixes.is_empty() and sysm.get_all_systems()[0].is_available_for_deploy())
	_check("赠送建筑/世界/系统已反映到主线（观测台/投射门/研究院/世界/签到系统完成）", ml.is_step_completed("build_observatory") and ml.is_step_completed("build_projection_gate") and ml.is_step_completed("build_system_lab") and ml.is_step_completed("discover_world") and ml.is_step_completed("research_checkin_system"), "count=%d" % ml.get_completed_count())
	_check("主线当前步骤仍是积累 10 点信仰", ml.get_current_step_id() == "accumulate_faith", ml.get_current_step_id())

	# 2) 玩家自己建熔炉
	_check("开局 30 信仰正好可以建造信仰熔炉（成本 30）", bm.can_build("faith_furnace") and bm.build("faith_furnace") and gs.faith == 0 and bm.get_instance_by_building_id("faith_furnace") != null)
	_check("建好熔炉后每 tick 产出 1 点信仰", bm.get_total_production() == 1)
	_check("熔炉唯一，不能重复建造", not bm.can_build("faith_furnace"))

	# 3) 时间节奏：4 秒/tick（1x）
	_check("tick 间隔调整为 4 秒（1 个 tick 更慢，经营感更强）", is_equal_approx(tm.tick_interval, 4.0), "interval=%.2f" % tm.tick_interval)

	# 4) 新手教程 / 建筑图鉴
	var tutorial: Control = ui.get_node_or_null("TutorialOverlay")
	_check("主界面创建了新手教程浮层", tutorial != null)
	if tutorial != null:
		_check("教程包含全部 9 座建筑的图鉴页", int(tutorial.get_page_count()) >= 14, "pages=%d" % int(tutorial.get_page_count()))
		tutorial.open_tutorial(0, "faith_furnace")
		_check("按建筑 ID 可直接跳转到对应建筑图鉴页", tutorial.is_open() and tutorial.get_current_page_title().find("信仰熔炉") >= 0, tutorial.get_current_page_title())
		tutorial.close_tutorial()
		_check("教程可关闭", not tutorial.is_open())
	_check("设置面板包含「新手教程 / 建筑图鉴」入口", ui.find_child("TutorialButton", true, false) != null)

	# 5) 保存 / 读档往返：赠送内容不重复发放、不丢失
	_check("保存正式开局存档成功", sm.save_game())
	var save_text: String = FileAccess.get_file_as_string(TEST_SAVE_PATH)
	_check("存档体积保持在合理范围（< 1.5 MB）", save_text.length() < 1500000, "bytes=%d" % save_text.length())
	sm.new_game(false)
	_check("旧流程兼容新游戏（回归测试用）清空赠送内容", wm.get_connected_count() == 0 and sysm.get_all_systems().is_empty())
	_check("读取正式开局存档成功", sm.load_game())
	_check("读档后仍只有 1 个初始世界 + 1 个初始系统", wm.get_connected_count() == 1 and sysm.get_all_systems().size() == 1)
	_check("读档后信仰与熔炉状态恢复", gs.faith == 0 and bm.get_instance_by_building_id("faith_furnace") != null)
	_check("重复读档不重复发放世界/系统", sm.load_game() and wm.get_connected_count() == 1 and sysm.get_all_systems().size() == 1)
	_cleanup()
	print("\n===== v0.9.1 新手体验测试汇总：通过 %d 项，失败 %d 项 =====" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _cleanup() -> void:
	for p in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".bak", TEST_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
