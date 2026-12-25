extends SceneTree
## 实机图形截图脚本：验证 v8 像素级 1:1 模块化立绘在 Godot 4.8 全部 5 大角色 UI 面板中的真实渲染效果！

const OUT_DIR := "res://artifacts/screenshots/legacy/portraits_v8"
const SHOT_SAVE_PATH := "user://portrait_shot_save.json"

func _initialize() -> void:
	await _run()

func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var dir_path: String = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path: String = dir_path.path_join(file_name)
	var err: int = image.save_png(path)
	print("[portrait_shot] %s err=%d size=%s" % [path, err, image.get_size()])

func _run() -> void:
	var target_res := Vector2i(1280, 720)
	root.size = target_res
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait_frames(3)
	DisplayServer.window_set_size(target_res)
	root.size = target_res
	await _wait_frames(4)

	var gs: Node = main.get_node("GameState")
	var bm: Node = main.get_node("BuildingManager")
	var tm: Node = main.get_node("TickManager")
	var sm: Node = main.get_node("SaveManager")
	var wm: Node = main.get_node("WorldManager")
	var sysm: Node = main.get_node("SystemManager")
	var ui: Control = main.get_node("UI/MainUI")
	var panels: Control = ui.get_node("WorldPanels")
	var bp: Control = main.get_node("BattleLayer/BattlePanel")
	var cm: Node = main.get_node("CombatManager")

	sm.save_path = SHOT_SAVE_PATH
	sm.new_game()
	tm.set_paused(true)
	gs.add_faith(50000)
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))

	# 探索一个竞争世界（同时有玩家候选宿主 + 竞争对手宿主 + 大量普通 NPC！）
	wm.debug_force_competition = 1
	var exp_res: Dictionary = gs.request_explore_world()
	var world: WorldInstance = exp_res.get("world", null)
	gs.request_accept_candidate(world.world_id)
	wm.debug_force_competition = -1

	# 研发一个系统以便展示宿主选择
	gs.request_start_research("combat_aux_system")
	for _i in range(30):
		if sysm.has_researched_type("combat_aux_system"):
			break
		sysm.on_main_tick()
	var idle_sys: SystemInstance = null
	for s in sysm.get_all_systems():
		if s.system_type_id == "combat_aux_system" and s.is_researched():
			idle_sys = s
			break

	# 1) 宿主选择面板（3 名候选宿主立绘同屏）
	panels.open_host_select(world.world_id)
	await _wait_frames(12)
	ui.toast_label.visible = false
	await _capture("01_host_select_portraits.png")

	# 投放系统给第 1 位候选宿主
	var host: CharacterInstance = world.get_character(str(world.candidate_host_ids[0]))
	if idle_sys != null and host != null:
		gs.request_deploy_system(idle_sys.system_id, world.world_id, host.character_id)
	await _wait_frames(4)

	# 2) 世界观察面板（玩家宿主金框立绘 + 竞争宿主红框立绘）
	panels.open_world_view(world.world_id)
	await _wait_frames(12)
	ui.toast_label.visible = false
	await _capture("02_world_view_hosts.png")

	# 3) 人物档案：玩家宿主（金框大立绘）
	panels.open_character_profile(world.world_id, host.character_id)
	await _wait_frames(10)
	ui.toast_label.visible = false
	await _capture("03_profile_player_host.png")

	# 4) 人物档案：找一名普通老者 NPC（人为设定年龄 62 验证长老池严格隔离与蓝框）
	var npc: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.system_id == "" and not c.is_competitor and not world.candidate_host_ids.has(c.character_id) and c.social_status != "leader":
			npc = c
			break
	if npc != null:
		npc.age = 62
		npc.life_stage = "elder"
		panels.open_character_profile(world.world_id, npc.character_id)
		await _wait_frames(10)
		ui.toast_label.visible = false
		await _capture("04_profile_common_elder_npc.png")

	# 5) 系统通讯面板（宿主立绘 + 对话/建议/赐予）
	panels.open_system_communication(world.world_id, host.character_id)
	await _wait_frames(10)
	ui.toast_label.visible = false
	await _capture("05_system_communication.png")

	# 6) 战斗观战面板（左右参战者立绘 + 右侧详情立绘）
	var comp_hosts: Array = world.get_competitor_hosts()
	var rival: CharacterInstance = comp_hosts[0] if comp_hosts.size() > 0 else npc
	if host != null and rival != null:
		panels.visible = false
		var binfo: Dictionary = cm.start_battle(world, [host.character_id], [rival.character_id], {"seed": 2026, "defer_resolution": true, "source": {"type": "portrait_ui_test"}})
		var bid: String = str(binfo.get("battle_id", ""))
		if bid != "":
			bp.open_live_battle(world.world_id, bid)
			bp._paused = true
			bp._on_fighter_selected(host.character_id)
			bp._refresh_view(bp.get("_sim").get_snapshot_for_view(), 0.0, true)
			await _wait_frames(10)
			ui.toast_label.visible = false
			await _capture("06_battle_spectator_portraits.png")
			bp.close_panel()

	# 校验全世界所有角色立绘解析零缺失、零违规
	var missing: int = 0
	var hero_elders: int = 0
	for c in world.characters:
		if c is CharacterInstance:
			var spec: Dictionary = PortraitComposer.resolve_character(c, world)
			if spec.is_empty() or str(spec.get("base_id", "")) == "" or str(spec.get("wig_id", "")) == "":
				missing += 1
			if str(spec.get("tier", "")) == "hero" and str(spec.get("eff_age", "")) == "elder":
				hero_elders += 1
	print("[portrait_verify] total=%d missing=%d hero_elders=%d" % [world.characters.size(), missing, hero_elders])

	for p in [SHOT_SAVE_PATH, SHOT_SAVE_PATH + ".bak", SHOT_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	quit(0)
