extends SceneTree
## 实际图形模式运行截图脚本（非 headless）：
##   Godot_v4.8-stable_win64_console.exe --path <game目录> --script res://tests/screenshot_runner.gd --fixed-fps 60
## 通过真实运行的主场景（真实渲染、真实 UI、真实控制器）截取验收截图，输出到 res://artifacts/screenshots/legacy/。

const OUT_DIR := "res://artifacts/screenshots/legacy"
const SHOT_SAVE_PATH := "user://screenshot_savegame.json"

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
var session: Node
var ml: Node
var world: Node2D
var controller: Node
var camera: Camera2D
var ui: Control
var panels: Control
var _file_prefix: String = ""
var _target_res: Vector2i = Vector2i.ZERO

func _initialize() -> void:
	await _run()

func _wait_frames(count: int) -> void:
	for i in range(count):
		await process_frame

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var dir_path: String = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path: String = dir_path.path_join(_file_prefix + file_name)
	var err: int = image.save_png(path)
	print("[screenshot] %s  err=%d  size=%s" % [path, err, image.get_size()])

func _run() -> void:
	# 可选：通过环境变量 SHOT_RES=1920x1080 以其它分辨率运行并给截图加前缀（验证 UI 自适应）
	var res_env: String = OS.get_environment("SHOT_RES")
	if res_env.find("x") > 0:
		var parts: PackedStringArray = res_env.split("x")
		var w: int = int(parts[0])
		var h: int = int(parts[1])
		if w > 0 and h > 0:
			_target_res = Vector2i(w, h)
			_file_prefix = "%dp_" % h
	if _target_res == Vector2i.ZERO:
		_target_res = Vector2i(1280, 720)
	root.size = _target_res
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	# 窗口创建后再次应用目标分辨率（避免被初始窗口设置覆盖）
	DisplayServer.window_set_size(_target_res)
	root.size = _target_res
	await process_frame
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
	session = main.get_node("WorldSessionController")
	ml = main.get_node("MainLineManager")
	world = main.get_node("World")
	controller = world.get_node("BuildModeController")
	camera = world.get_node("Camera2D")
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")
	sm.save_path = SHOT_SAVE_PATH
	camera.reset_camera()
	await _wait_frames(30)

	# ---- 1. 初始浮空岛全景 ----
	sm.new_game()
	camera.reset_camera()
	await _wait_frames(40)
	await _capture("01_initial_island.png")

	# ---- 2. 建筑放置预览（合法，绿色占地） ----
	gs.add_faith(200)
	controller.start_build("observatory")
	controller.set_debug_hover(Vector2i(6, 4))
	await _wait_frames(16)
	await _capture("02_build_preview_valid.png")

	# ---- 3. 非法建筑放置（红色提示）：与现有建筑重叠 ----
	controller.set_debug_hover(Vector2i(3, 1))
	await _wait_frames(16)
	await _capture("03_build_preview_invalid.png")
	controller.cancel_current()
	controller.clear_debug_hover()
	ui.toast_label.visible = false

	# ---- 4. 建筑选中与详情界面 ----
	sm.new_game()
	camera.reset_camera()
	gs.add_faith(300)
	controller.select_instance(bm.get_instance_by_building_id("main_temple").instance_id)
	await _wait_frames(20)
	ui.toast_label.visible = false
	await _capture("04_building_selected_detail.png")
	controller.select_instance("")

	# ---- 5. 五座建筑全部建成的地图（三种邻接组合全部激活） ----
	sm.new_game()
	camera.reset_camera()
	gs.add_faith(5000)
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	bm.move_building(furnace.instance_id, Vector2i(3, 0))          # 紧邻主神殿 -> 神火供奉
	bm.build("system_lab", Vector2i(0, 3))                         # 紧邻主神殿下方 -> 神庭智慧
	bm.build("observatory", Vector2i(6, 6))
	bm.build("projection_gate", Vector2i(8, 6))                    # 紧邻观测台 -> 星门共鸣
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	gs.mark_first_faith_return()                                   # 截图演示：展示已解锁后的满建筑布局
	bm.upgrade(temple.instance_id)                                 # 主神殿 Lv.2
	bm.upgrade(furnace.instance_id)                                # 熔炉 Lv.2
	bm.upgrade(furnace.instance_id)                                # 熔炉 Lv.3
	bm.upgrade(bm.get_instance_by_building_id("observatory").instance_id)  # 观测台 Lv.2
	bm.upgrade(bm.get_instance_by_building_id("system_lab").instance_id)   # 研究院 Lv.2
	tm.set_tick_state(37, 1.0)
	gs.set_faith(128)
	ui._refresh_top_bar()
	ui._refresh_goal()
	ui.toast_label.visible = false
	await _wait_frames(28)
	ui.toast_label.visible = false
	await _capture("05_all_buildings_map.png")

	# ---- 6. 建筑组合效果界面：选中系统研究院，右侧详情 + 左侧已激活组合 ----
	controller.select_instance(bm.get_instance_by_building_id("system_lab").instance_id)
	await _wait_frames(20)
	ui.toast_label.visible = false
	await _capture("06_combo_effect_ui.png")

	# =====================================================================
	# MVP 0.4 新截图：观测台 / 世界发现 / 研究院 / 宿主选择 / 世界观察 / 首次信仰回流
	# 使用真实模块接口与真实 tick 推进（仅通过 add_faith 缩短演示等待）
	# =====================================================================
	sm.new_game()
	camera.reset_camera()
	controller.select_instance("")
	gs.add_faith(500)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))    # 与观测台相邻 -> 星门共鸣
	bm.build("system_lab", Vector2i(3, 2))         # 与主神殿相邻 -> 神庭智慧
	ui._refresh_all()
	ui.toast_label.visible = false
	await _wait_frames(16)
	ui.toast_label.visible = false

	# ---- 7. 诸天观测台面板（可探索状态） ----
	panels.open_observatory()
	await _wait_frames(16)
	await _capture("07_observatory.png")

	# ---- 8. 探索后发现候选世界（观测台面板展示候选世界与候选宿主） ----
	var explore_result: Dictionary = gs.request_explore_world()
	var shot_world: WorldInstance = explore_result.get("world", null)
	panels._refresh_content()
	await _wait_frames(16)
	await _capture("08_world_discovered.png")
	panels._on_close_pressed()
	await _wait_frames(4)

	# 接受候选并建立连接（占用投射门名额）
	gs.request_accept_candidate(shot_world.world_id)

	# ---- 9. 系统研究院：研发中的进度与词条槽位 ----
	gs.request_start_research("checkin_system")
	tm.set_speed(4)
	await tm.tick
	await tm.tick
	tm.set_paused(true)
	panels.open_lab()
	await _wait_frames(16)
	await _capture("09_research_lab.png")
	# 完成剩余研发（继续真实 tick）
	tm.set_paused(false)
	var research_guard: int = 0
	while not sysm.has_researched_type("checkin_system") and research_guard < 8:
		await tm.tick
		research_guard += 1
	tm.set_paused(true)
	panels._on_close_pressed()
	ui.toast_label.visible = false

	# ---- 10. 宿主选择面板（投射门 -> 选择宿主并投放系统） ----
	var researched_system: SystemInstance = null
	for s in sysm.get_all_systems():
		if s.system_type_id == "checkin_system" and s.is_researched():
			researched_system = s
	panels.open_host_select(shot_world.world_id)
	await _wait_frames(16)
	await _capture("10_host_selection.png")
	panels._on_close_pressed()
	await _wait_frames(4)

	# 投放系统到第一名候选宿主
	var chosen_host: CharacterInstance = shot_world.get_character(str(shot_world.candidate_host_ids[0]))
	gs.request_deploy_system(researched_system.system_id, shot_world.world_id, chosen_host.character_id)
	ui.toast_label.visible = false

	# 进入世界观察面板（真实会话切换，主世界 HUD 隐藏）
	gs.request_enter_world(shot_world.world_id)
	await _wait_frames(16)
	tm.set_paused(false)
	# 等待真实 tick 推进直到首次信仰回流发生（事件会触发面板状态提示）
	var wait_ticks: int = 0
	while not gs.first_faith_return_done and wait_ticks < 12:
		await tm.tick
		wait_ticks += 1
	tm.set_paused(true)
	panels._request_refresh()
	await _wait_frames(20)
	# ---- 12. 首次信仰回流世界观察截图（先截取首次回流时刻） ----
	await _capture("12_first_faith_return.png")

	# 继续推进数日，获得更丰富的宿主状态、任务与时间线
	tm.set_paused(false)
	var more_ticks: int = 0
	while shot_world.world_time < 9 and more_ticks < 24:
		await tm.tick
		more_ticks += 1
	tm.set_paused(true)
	panels._selected_region_id = "cultivation_area"
	panels._request_refresh()
	await _wait_frames(24)
	# ---- 11. 世界观察面板（区域地图 / 宿主状态 / 系统任务 / 事件时间线 / 贡献） ----
	await _capture("11_world_observation.png")

	# =====================================================================
	# MVP 0.5 新截图：人物档案 / 关系网络 / 增强世界观察 / 重大人生事件 /
	# 事件时间线 / 系统通讯 / 玩家任务编辑器（接受+拒绝）/ AI 设置与降级提示
	# 通过真实模块接口写入关系、事件、决策、记忆、通讯与任务，再由真实 UI 渲染。
	# =====================================================================
	var im: Node = main.get_node("InterventionManager")
	var dm: Node = main.get_node("DecisionManager")
	var ai: Node = main.get_node("AIServiceClient")
	var tpl_shot: WorldDefinition = wm.get_world_definition(shot_world)
	sim.advance_world_days(shot_world.world_id, 12)
	shot_world.world_time = maxi(shot_world.world_time, 21)
	gs.add_faith(200)
	var alive_others: Array[CharacterInstance] = []
	for c in shot_world.characters:
		if c is CharacterInstance and c.alive and c.character_id != chosen_host.character_id:
			alive_others.append(c)
	if alive_others.size() >= 4:
		RelationshipManager.apply_directed_delta(shot_world, chosen_host.character_id, alive_others[0].character_id, {"familiarity": 42.0, "affection": 48.0, "trust": 40.0, "respect": 28.0, "hostility": 0.0}, "", ["朋友"], [])
		RelationshipManager.apply_directed_delta(shot_world, alive_others[0].character_id, chosen_host.character_id, {"familiarity": 38.0, "affection": 40.0, "trust": 32.0, "respect": 24.0, "hostility": 0.0}, "", ["朋友"], [])
		RelationshipManager.apply_directed_delta(shot_world, chosen_host.character_id, alive_others[1].character_id, {"familiarity": 20.0, "affection": -12.0, "trust": -5.0, "respect": 5.0, "hostility": 32.0}, "", ["竞争者"], [])
		RelationshipManager.apply_directed_delta(shot_world, alive_others[1].character_id, chosen_host.character_id, {"familiarity": 18.0, "affection": -6.0, "trust": 0.0, "respect": 2.0, "hostility": 25.0}, "", ["竞争者"], [])
		RelationshipManager.apply_directed_delta(shot_world, chosen_host.character_id, alive_others[2].character_id, {"familiarity": 28.0, "affection": 30.0, "trust": 26.0, "respect": 34.0, "hostility": 0.0}, "", ["师徒"], [])
		RelationshipManager.apply_directed_delta(shot_world, chosen_host.character_id, alive_others[3].character_id, {"familiarity": 22.0, "affection": 20.0, "trust": 15.0, "respect": 12.0, "hostility": 0.0}, "", ["同门"], [])
	if tpl_shot != null:
		em.record_event(shot_world, "realm_breakthrough", [chosen_host.character_id], chosen_host.location_id, {"realm": 2, "realm_name": "筑基", "source": "screenshot_demo"}, {"host_name": chosen_host.name, "realm_name": "筑基"}, tpl_shot)
	# 真实重大决策（规则兜底，不依赖 AI）：《最后一渡》
	if shot_world.characters.size() > 6:
		var actor5: CharacterInstance = shot_world.characters[5]
		var benef6: CharacterInstance = shot_world.characters[6]
		if actor5 != null and benef6 != null and actor5.alive and benef6.alive and actor5.character_id != chosen_host.character_id and benef6.character_id != chosen_host.character_id:
			benef6.health = 50
			actor5.inventory.clear()
			actor5.decision_history.clear()
			RelationshipManager.ensure_record(shot_world, benef6.character_id, actor5.character_id)
			RelationshipManager.ensure_record(shot_world, actor5.character_id, benef6.character_id)
			shot_world.story_state.erase("last_ferry")
			shot_world.story_state["last_ferry_followups"] = []
			dm.create_decision(shot_world, actor5, "last_ferry", {"beneficiary_id": benef6.character_id}, sim._sim_ctx(), false)
	MemoryManager.summarize_character(shot_world, chosen_host, true)
	chosen_host.system_trust = maxi(chosen_host.system_trust, 60)
	im.talk_to_host(shot_world.world_id, chosen_host.character_id, "这次突破准备得如何？")
	im.give_advice(shot_world.world_id, chosen_host.character_id, "cultivate")
	im.gift_item(shot_world.world_id, chosen_host.character_id, "cultivation_pill")
	im.raise_host_request(shot_world.world_id, chosen_host.character_id, "恳请赐予疗伤丹以备不时之需", "item")
	ui.toast_label.visible = false
	await _wait_frames(4)

	# ---- 13. 增强世界观察：区域掌控 / 在场人物 / 重大事件标记 ----
	panels.open_world_view(shot_world.world_id)
	await _wait_frames(8)
	panels._on_region_clicked(chosen_host.location_id)
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("13_world_map_enhanced.png")

	# ---- 14. 人物档案：属性 / 六维性格 / 关系 / 目标 / 三层记忆 / 人生摘要 ----
	panels.open_character_profile(shot_world.world_id, chosen_host.character_id)
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("14_character_profile.png")

	# ---- 15. 人物关系网络：有方向关系图 + 标签统计 + 关系明细 ----
	panels.open_relationship_graph(shot_world.world_id, chosen_host.character_id)
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("15_relationship_network.png")

	# ---- 16. 重大人生事件（事件时间线 · 重大筛选） ----
	panels.open_event_timeline(shot_world.world_id, "major")
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("16_major_life_events.png")

	# ---- 17. 剧情事件时间线（全部事件，含普通/重大区分） ----
	panels.open_event_timeline(shot_world.world_id, "all")
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("17_event_timeline.png")

	# ---- 18. 宿主系统通讯：对话 / 建议 / 赐予道具 / 宿主请求 / 通讯记录 ----
	panels.open_system_communication(shot_world.world_id, chosen_host.character_id)
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("18_system_communication.png")

	# ---- 19-21. 玩家任务编辑器：表单 / 宿主接受 / 宿主拒绝并退回预留 ----
	var shot_sys: SystemInstance = sysm.get_system(chosen_host.system_id)
	if shot_sys != null:
		shot_sys.personality = "温和引导型"
	chosen_host.system_trust = 70
	gs.set_faith(maxi(gs.faith, 100))
	panels.open_quest_editor(shot_world.world_id, chosen_host.character_id)
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("19_player_quest_editor.png")
	var shot_qe: PlayerQuestEditorPanel = panels._content.get_child(0) as PlayerQuestEditorPanel
	if shot_qe != null:
		shot_qe._title_edit.text = "走访灵田"
		shot_qe._desc_edit.text = "前往城外灵田走访一圈，熟悉周边地形与风土。"
		shot_qe._on_publish_pressed()
		await _wait_frames(14)
		ui.toast_label.visible = false
		await _capture("20_player_quest_published.png")
		# 发布后面板被刷新重建，重新获取当前编辑器实例
		shot_qe = panels._content.get_child(0) as PlayerQuestEditorPanel
		chosen_host.system_trust = 5
		if shot_sys != null:
			shot_sys.personality = "冷漠机械型"
		gs.set_faith(maxi(gs.faith, 100))
		if shot_qe != null:
			shot_qe.refresh(shot_world.world_id, chosen_host.character_id)
			var bt_idx: int = shot_qe._type_ids.find("breakthrough")
			if bt_idx >= 0:
				shot_qe._type_select.select(bt_idx)
				shot_qe._on_type_changed(bt_idx)
				shot_qe._title_edit.text = "强行突破"
				shot_qe._desc_edit.text = "立即冲击下一境界。"
				shot_qe._on_publish_pressed()
		await _wait_frames(14)
		ui.toast_label.visible = false
		await _capture("21_host_refuses_quest.png")

	# ---- 22. AI 设置与降级提示（启用不可达本地 mock 服务，超时/失败自动规则兜底） ----
	ai.debug_handler = Callable()
	ai.apply_settings({
		"enabled": true, "provider": "mock", "base_url": "http://127.0.0.1:8799", "model": "mock-demo",
		"timeout_sec": 0.5, "max_concurrent_requests": 2, "max_queue_size": 32, "max_retries": 0,
		"budget_limit": 60, "allow_in_observation": false, "narrative_min_importance": 70,
	})
	ai.reset_runtime_state()
	chosen_host.system_trust = 60
	if shot_sys != null:
		shot_sys.personality = "温和引导型"
	im.talk_to_host(shot_world.world_id, chosen_host.character_id, "AI 服务联调测试：请给出修行建议。")
	await _wait_frames(150)
	panels.open_ai_settings()
	await _wait_frames(14)
	ui.toast_label.visible = false
	await _capture("22_ai_settings_fallback.png")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()

	# 退出世界，恢复主世界 HUD
	panels._on_return_main_pressed()
	await _wait_frames(8)

	# =====================================================================
	# MVP 0.6 新截图：竞争世界发现 / 其他系统宿主档案 / 两宿主争夺机缘 /
	# 战前信息 / 剑修·体修·法修·毒修战斗 / 护命词条触发 / 战斗结果 / 只读回放 / 战后剧情与记忆
	# 全部由真实世界状态、真实 UI 与真实固定步长模拟驱动。
	# =====================================================================
	sm.new_game()
	camera.reset_camera()
	controller.select_instance("")
	ui.toast_label.visible = false
	gs.add_faith(100000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	wm.debug_force_competition = 1
	var comp_explore: Dictionary = gs.request_explore_world()
	var comp_world: WorldInstance = comp_explore.get("world", null)
	ui.toast_label.visible = false
	# ---- 23. 竞争世界发现（观测台）----
	panels.open_observatory()
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("23_competition_world_discovery.png")
	gs.request_accept_candidate(comp_world.world_id)
	panels._on_close_pressed()
	ui.toast_label.visible = false
	await _wait_frames(4)
	# 研发战斗辅助系统并投放给玩家宿主，用于后续观战与护命演示
	gs.add_faith(100000)
	gs.request_start_research("combat_aux_system")
	var cr_guard: int = 0
	while not sysm.has_researched_type("combat_aux_system") and cr_guard < 30:
		sysm.on_main_tick()
		cr_guard += 1
	var comp_player_sys: SystemInstance = null
	for s in sysm.get_all_systems():
		if s.system_type_id == "combat_aux_system" and s.is_researched():
			comp_player_sys = s
	if comp_player_sys != null:
		comp_player_sys.affixes = ["life_guard"]
	var comp_hosts: Array = comp_world.get_competitor_hosts()
	var comp_host: CharacterInstance = comp_hosts[0] if comp_hosts.size() > 0 else null
	var comp_player_host: CharacterInstance = null
	if comp_world.candidate_host_ids.size() > 0:
		var cand_cid: String = str(comp_world.candidate_host_ids[0])
		if comp_player_sys != null:
			gs.request_deploy_system(comp_player_sys.system_id, comp_world.world_id, cand_cid)
		comp_player_host = comp_world.get_character(cand_cid)
	if comp_player_host != null:
		comp_player_host.add_item("healing_pill", 3)
		comp_player_host.health = 100
	ui.toast_label.visible = false
	var comp_panel = main.get_node("BattleLayer/BattlePanel")
	var cm6 = main.get_node("CombatManager")
	# ---- 24. 其他系统宿主档案（真实人物 + 独立系统）----
	if comp_host != null:
		panels.open_character_profile(comp_world.world_id, comp_host.character_id)
		await _wait_frames(16)
		ui.toast_label.visible = false
		await _capture("24_other_system_host_profile.png")
		panels._on_close_pressed()
		await _wait_frames(2)
	# ---- 25. 两名宿主争夺同一机缘（真实竞争决策与事件记录）----
	var comp_ctx: Dictionary = sim._sim_ctx()
	comp_ctx["combat_manager"] = cm6
	if comp_player_host != null and comp_host != null:
		_stage_competition_contest(comp_world, comp_player_host, comp_host, comp_ctx)
	panels.open_event_timeline(comp_world.world_id, "all")
	await _wait_frames(16)
	ui.toast_label.visible = false
	await _capture("25_two_hosts_contesting_opportunity.png")
	panels._on_close_pressed()
	await _wait_frames(2)
	# ---- 26. 战前信息（延迟战斗打开观战界面，未开始推进）----
	if comp_player_host != null and comp_host != null and comp_player_host.alive and comp_host.alive:
		comp_player_host.in_battle = false
		comp_player_host.in_battle_id = ""
		comp_host.in_battle = false
		comp_host.in_battle_id = ""
		var pre_info: Dictionary = cm6.start_battle(comp_world, [comp_player_host.character_id], [comp_host.character_id], {"seed": 7001, "defer_resolution": true, "source": {"type": "screenshot_prebattle"}})
		var pre_bid: String = str(pre_info.get("battle_id", ""))
		if pre_bid != "":
			comp_panel.open_live_battle(comp_world.world_id, pre_bid)
			comp_panel._paused = true
			comp_panel._on_fighter_selected(comp_player_host.character_id)
			comp_panel._refresh_view(comp_panel.get("_sim").get_snapshot_for_view(), 0.0, true)
			comp_panel._top_time.text = "0.00s · 已暂停"
			await _wait_frames(6)
			ui.toast_label.visible = false
			await _capture("26_battle_prebattle_info.png")
			comp_panel.close_panel()
			await _wait_frames(2)
			cm6.run_active_battle_to_end(comp_world, pre_bid)
	# ---- 27-30. 四流派战斗截图（真实固定步长模拟到指定技能生效时刻）----
	var used_ids: Array = []
	if comp_player_host != null:
		used_ids.append(comp_player_host.character_id)
	if comp_host != null:
		used_ids.append(comp_host.character_id)
	await _battle_shot(comp_world, comp_panel, "sword", "body", "sword", "27_battle_sword.png", used_ids, 1101)
	await _battle_shot(comp_world, comp_panel, "body", "sword", "body", "28_battle_body_melee.png", used_ids, 2201)
	await _battle_shot(comp_world, comp_panel, "mage", "body", "mage", "29_battle_mage_aoe.png", used_ids, 3301)
	await _battle_shot(comp_world, comp_panel, "poison", "sword", "poison", "30_battle_poison_dot.png", used_ids, 4401)
	# ---- 31. 护命词条触发（战前预留疗伤丹与次数 → 致命伤害保留 1 点生命并脱离）----
	var prot_pair: Array = []
	if comp_player_host != null and comp_host != null and comp_player_host.alive and comp_host.alive:
		prot_pair = [comp_player_host, comp_host]
	else:
		prot_pair = _pick_fresh_pair(comp_world, used_ids)
	if prot_pair.size() >= 2:
		var pa: CharacterInstance = prot_pair[0]
		var pb: CharacterInstance = prot_pair[1]
		if comp_player_host != null and pa.character_id == comp_player_host.character_id:
			pa.health = 35
			pa.combat_affix_charges["life_guard"] = 1
			pa.inventory["healing_pill"] = maxi(2, pa.get_item_count("healing_pill"))
		else:
			var psys: SystemInstance = comp_world.get_system_for_host(pa)
			if psys == null:
				psys = SystemInstance.new()
				psys.system_id = "sys_shot_lg"
				psys.is_competitor = true
				psys.owner_supplier_id = pa.supplier_id
				psys.bound_host_id = pa.character_id
				psys.bound_world_id = comp_world.world_id
				psys.system_type_id = "combat_aux_system"
				psys.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
				comp_world.competitor_systems[psys.system_id] = psys
				pa.system_id = psys.system_id
			psys.affixes = ["life_guard"]
			pa.combat_affix_charges["life_guard"] = 1
			pa.inventory["healing_pill"] = 2
			pa.health = 35
		pb.realm = maxi(pb.realm, 3)
		pb.health = 100
		pa.in_battle = false
		pb.in_battle = false
		pa.in_battle_id = ""
		pb.in_battle_id = ""
		var find_lg: Dictionary = _probe_battle(comp_world, pa, pb, "life_guard", 5501, true)
		if not find_lg.is_empty():
			var lg_seed: int = int(find_lg.get("seed", 5501))
			var lg_steps: int = int(find_lg.get("steps", 0))
			var lg_info: Dictionary = cm6.start_battle(comp_world, [pa.character_id], [pb.character_id], {"seed": lg_seed, "defer_resolution": true, "source": {"type": "screenshot_life_guard"}})
			var lg_bid: String = str(lg_info.get("battle_id", ""))
			if lg_bid != "":
				comp_panel.open_live_battle(comp_world.world_id, lg_bid)
				comp_panel._paused = true
				var lg_sim: CombatSimulation = comp_panel.get("_sim")
				for i in range(lg_steps):
					if lg_sim.state != "running":
						break
					lg_sim.step()
				comp_world.active_battle = lg_sim.serialize_state()
				comp_panel._on_fighter_selected(pa.character_id)
				comp_panel._refresh_view(lg_sim.get_snapshot_for_view(), 0.05, true)
				comp_panel._camera.set_follow(pa.character_id, "actor")
				# 护命触发后 1v1 立即分出脱离结果；先冻结在触发瞬间展示战斗画面，截图 31 后再正式结算
				comp_panel._result_shown = true
				comp_panel._paused = true
				comp_panel._refresh_view(lg_sim.get_snapshot_for_view(), 0.0, true)
				await _wait_frames(4)
				ui.toast_label.visible = false
				await _capture("31_protection_affix_trigger.png")
				# ---- 32. 战斗结果（正式结算后）----
				comp_panel._result_shown = false
				comp_panel._skip_battle()
				await _wait_frames(4)
				comp_panel._refresh_view(comp_panel.get("_sim").get_snapshot_for_view() if comp_panel.get("_sim") != null else comp_panel.get("_last_snapshot"), 0.0, true)
				ui.toast_label.visible = false
				await _capture("32_battle_result.png")
				# ---- 33. 只读回放 ----
				comp_panel.open_replay(comp_world.world_id, lg_bid)
				await _wait_frames(24)
				comp_panel._toggle_pause()
				comp_panel._refresh_view(comp_panel.get("_replay_sim").get_snapshot_for_view() if comp_panel.get("_replay_sim") != null else comp_panel.get("_last_snapshot"), 0.0, true)
				ui.toast_label.visible = false
				await _capture("33_battle_replay.png")
				comp_panel.close_panel()
				await _wait_frames(2)
				# ---- 34. 战后剧情与记忆（真实人物档案中的重要记忆/人生经历）----
				panels.open_character_profile(comp_world.world_id, pa.character_id)
				await _wait_frames(10)
				var prof_scroll = panels.get("_scroll")
				if prof_scroll != null and prof_scroll.has_method("get_v_scroll_bar"):
					prof_scroll.scroll_vertical = int(prof_scroll.get_v_scroll_bar().max_value)
					await _wait_frames(4)
				ui.toast_label.visible = false
				await _capture("34_postbattle_story_memory.png")
	wm.debug_force_competition = -1

	# 清理截图用存档
	for path in [SHOT_SAVE_PATH, SHOT_SAVE_PATH + ".bak", SHOT_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("[screenshot] all done")
	quit(0)

# ===========================================================================
# MVP 0.6 截图辅助
# ===========================================================================

func _stage_competition_contest(world: WorldInstance, player_host: CharacterInstance, comp_host: CharacterInstance, ctx: Dictionary) -> void:
	var tpl: WorldDefinition = wm.get_world_definition(world)
	var opp: Dictionary = {}
	var open_list: Array = CompetitionManager.get_open_opportunities(world)
	if not open_list.is_empty():
		opp = open_list[0]
	else:
		CompetitionManager.generate_opportunities(world, world.make_rng(), 2)
		open_list = CompetitionManager.get_open_opportunities(world)
		if not open_list.is_empty():
			opp = open_list[0]
	player_host.in_battle = false
	comp_host.in_battle = false
	player_host.in_battle_id = ""
	comp_host.in_battle_id = ""
	var context: Dictionary = {
		"competition_event": "unique_treasure_contest", "event_name": "唯一宝物争夺",
		"opportunity_id": str(opp.get("opportunity_id", "")), "other_host_id": comp_host.character_id,
		"other_id": comp_host.character_id, "other_name": comp_host.name,
		"actor_id": player_host.character_id, "actor_name": player_host.name,
		"region_id": str(opp.get("region_id", player_host.location_id)),
		"unique_item_id": str(opp.get("unique_item_id", "")), "unique_item_name": str(opp.get("unique_item_name", "机缘之物")),
		"event_day": int(world.world_time),
	}
	# 真实决策/选择：谈判分配机缘（双方均在场争夺，写入事件、关系与唯一物品归属）
	CompetitionManager.trigger_competition_event(world, "unique_treasure_contest", ctx, {"opportunity_id": str(opp.get("opportunity_id", ""))})
	CompetitionManager.resolve_encounter_choice(world, player_host, comp_host, "unique_treasure_contest", context, "negotiate", ctx, tpl)
	world.world_time = maxi(1, int(world.world_time))

func _pick_fresh_pair(world: WorldInstance, used_ids: Array) -> Array:
	var picked: Array = []
	for c in world.characters:
		if not (c is CharacterInstance):
			continue
		var ch: CharacterInstance = c
		if not ch.alive or ch.in_battle or used_ids.has(ch.character_id):
			continue
		picked.append(ch)
		used_ids.append(ch.character_id)
		if picked.size() >= 2:
			break
	return picked

func _battle_cond(sim: CombatSimulation, cond_type: String, left_id: String) -> bool:
	var left_c: CombatantState = null
	var right_c: CombatantState = null
	for c in sim.combatants:
		if c.character_id == left_id:
			left_c = c
		else:
			right_c = c
	if left_c == null or right_c == null:
		return false
	match cond_type:
		"sword":
			for p in sim.projectiles.projectiles:
				if typeof(p) == TYPE_DICTIONARY and str(p.get("owner_id", "")) == left_id and str(p.get("skill_id", "")) in ["qingfeng_qi", "liuguang_3"]:
					return true
			return false
		"body":
			if left_c.position.distance_to(right_c.position) > 135.0:
				return false
			for ev in sim.damage_events:
				if typeof(ev) == TYPE_DICTIONARY and str(ev.get("attacker_id", "")) == left_id and str(ev.get("skill_id", "")) in ["suiyan_fist", "handi_strike", "benlei_dash"] and not bool(ev.get("dodged", false)):
					return true
			return false
		"mage":
			for z in sim.zones:
				if typeof(z) == TYPE_DICTIONARY and str(z.get("owner_id", "")) == left_id and str(z.get("skill_id", "")) in ["bingfeng_array", "jiuxiao_lei_yu"]:
					return true
			return false
		"poison":
			var pst: Dictionary = right_c.get_status("poison")
			if pst.is_empty():
				return false
			if int(pst.get("stacks", 0)) < 2:
				return false
			for ev2 in sim.damage_events:
				if typeof(ev2) == TYPE_DICTIONARY and bool(ev2.get("dot", false)) and str(ev2.get("defender_id", "")) == right_c.character_id:
					return true
			return false
		"life_guard":
			for ev3 in sim.damage_events:
				if typeof(ev3) == TYPE_DICTIONARY and bool(ev3.get("life_guard_triggered", false)) and str(ev3.get("defender_id", "")) == left_id:
					return true
			return false
	return false

func _probe_battle(world: WorldInstance, a: CharacterInstance, b: CharacterInstance, cond_type: String, seed_start: int, lg_flag: bool) -> Dictionary:
	var participants: Array = [{"character_id": a.character_id, "team_id": 0}, {"character_id": b.character_id, "team_id": 1}]
	for si in range(240):
		var seed_v: int = seed_start + si * 101
		var sim := CombatSimulation.new()
		var opts: Dictionary = {"battle_id": "probe", "seed": seed_v, "world_id": world.world_id}
		if lg_flag:
			opts["life_guard_active"] = {a.character_id: true}
		sim.setup(world, participants, opts)
		if cond_type == "life_guard":
			# 探针需要护命词条激活（真实战斗由战前预留指令设置 life_guard_active）
			for cc in sim.combatants:
				if cc.character_id == a.character_id:
					if cc.life_guard_config.is_empty():
						cc.life_guard_config = CompetitionManager.get_system_affix_def("life_guard").get("effect", {})
					if lg_flag and not cc.life_guard_config.is_empty():
						cc.life_guard_active = true
		if sim.combatants.size() < 2:
			continue
		sim.combatants[0].current_hp = int(round(float(sim.combatants[0].max_hp) * (0.35 if lg_flag else 1.0)))
		if _battle_cond(sim, cond_type, a.character_id):
			return {"seed": seed_v, "steps": 0}
		var step_n: int = 0
		while sim.state == "running" and step_n < 820:
			sim.step()
			step_n += 1
			if _battle_cond(sim, cond_type, a.character_id):
				return {"seed": seed_v, "steps": step_n}
	return {}

func _battle_shot(world: WorldInstance, panel: Node, school_left: String, school_right: String, cond_type: String, file_name: String, used_ids: Array, seed_start: int) -> void:
	var pair: Array = _pick_fresh_pair(world, used_ids)
	if pair.size() < 2:
		print("[screenshot] no fresh pair for ", file_name)
		return
	var a: CharacterInstance = pair[0]
	var b: CharacterInstance = pair[1]
	a.combat_school = school_left
	a.combat_skills = (CharacterInstance.SCHOOL_SKILLS.get(school_left, CharacterInstance.SCHOOL_SKILLS["sword"]) as Array).duplicate()
	a.health = 100
	a.alive = true
	a.ensure_extended_defaults(0)
	b.combat_school = school_right
	b.combat_skills = (CharacterInstance.SCHOOL_SKILLS.get(school_right, CharacterInstance.SCHOOL_SKILLS["sword"]) as Array).duplicate()
	b.health = 100
	b.alive = true
	b.ensure_extended_defaults(0)
	var found: Dictionary = _probe_battle(world, a, b, cond_type, seed_start, false)
	if found.is_empty():
		print("[screenshot] battle condition not found: ", cond_type)
		return
	var cm6 = main.get_node("CombatManager")
	var info: Dictionary = cm6.start_battle(world, [a.character_id], [b.character_id], {"seed": int(found.get("seed", seed_start)), "defer_resolution": true, "source": {"type": "screenshot_" + cond_type}})
	var bid: String = str(info.get("battle_id", ""))
	if bid == "":
		return
	panel.open_live_battle(world.world_id, bid)
	panel._paused = true
	var sim_obj: CombatSimulation = panel.get("_sim")
	var steps: int = int(found.get("steps", 0))
	for i in range(steps):
		if sim_obj.state != "running":
			break
		sim_obj.step()
	world.active_battle = sim_obj.serialize_state()
	panel._camera.set_follow(a.character_id, "actor")
	panel._camera.update_follow(sim_obj.get_snapshot_for_view(), 1.0, a.character_id)
	panel._on_fighter_selected(a.character_id)
	panel._refresh_view(sim_obj.get_snapshot_for_view(), 0.05, true)
	await _wait_frames(4)
	ui.toast_label.visible = false
	await _capture(file_name)
	panel._skip_battle()
	await _wait_frames(2)
	panel.close_panel()
	await _wait_frames(2)
