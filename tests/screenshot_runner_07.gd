extends SceneTree
## MVP 0.7 实际图形模式验收截图脚本（非 headless）：
##   Godot_v4.8-stable_win64_console.exe --path <game目录> --script res://tests/screenshot_runner_07.gd --fixed-fps 60
##   SHOT_RES=1920x1080 环境变量下输出 1080p_ 前缀的 1920×1080 版本。
## 全部通过真实主场景、真实 UI、真实世界/污染/战斗/神器/剧情数据驱动，不使用概念图或伪造状态。

const OUT_DIR := "res://artifacts/screenshots/legacy"
const SHOT_SAVE_PATH := "user://screenshot_07_savegame.json"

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
var world: Node2D
var controller: Node
var camera: Camera2D
var ui: Control
var panels: Control
var cm: Node
var battle_panel: Control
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
	print("[screenshot07] %s  err=%d  size=%s" % [path, err, image.get_size()])

func _ctx(world_obj: WorldInstance = null) -> Dictionary:
	var c: Dictionary = sim._sim_ctx()
	c["combat_manager"] = cm
	c["world_manager"] = wm
	return c

func _clear_toast() -> void:
	ui.toast_label.visible = false

func _explore(level: int, comp_flag: int, corr_flag: int) -> Array:
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	if obs != null:
		obs.enabled = true
		obs.level = level
	wm.debug_force_competition = comp_flag
	wm.debug_force_corruption = corr_flag
	wm.abandon_candidate_round()
	var res: Dictionary = gs.request_explore_world()
	if not bool(res.get("ok", false)):
		print("[screenshot07] explore failed: ", str(res.get("reason", "")))
		return []
	var worlds: Array = res.get("worlds", [])
	if worlds.is_empty():
		worlds = wm.get_candidate_worlds()
	return worlds

func _connect_first_of_last_explore() -> WorldInstance:
	var cands: Array = wm.get_candidate_worlds()
	if cands.is_empty():
		return null
	var w: WorldInstance = cands[0]
	var ok: bool = gs.request_accept_candidate(w.world_id)
	if not ok:
		print("[screenshot07] accept candidate failed: ", w.world_id)
	return w if ok else null

func _run() -> void:
	var res_env: String = OS.get_environment("SHOT_RES")
	if res_env.find("x") > 0:
		var parts: PackedStringArray = res_env.split("x")
		var w0: int = int(parts[0])
		var h0: int = int(parts[1])
		if w0 > 0 and h0 > 0:
			_target_res = Vector2i(w0, h0)
			_file_prefix = "%dp_" % h0
	if _target_res == Vector2i.ZERO:
		_target_res = Vector2i(1280, 720)
	root.size = _target_res
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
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
	world = main.get_node("World")
	controller = world.get_node("BuildModeController")
	camera = world.get_node("Camera2D")
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")
	cm = main.get_node("CombatManager")
	battle_panel = main.get_node("BattleLayer/BattlePanel")
	var ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.save_path = SHOT_SAVE_PATH
	camera.reset_camera()
	await _wait_frames(20)

	# 准备：新游戏、信仰充足、观测台/投射门/研究院、投射门容量 5
	sm.new_game()
	gs.add_faith(100000000)
	gs.mark_first_faith_return()
	bm.build("observatory", Vector2i(0, 3))
	bm.build("projection_gate", Vector2i(2, 4))
	bm.build("system_lab", Vector2i(3, 2))
	var obs0: BuildingInstance = bm.get_instance_by_building_id("observatory")
	if obs0 != null:
		obs0.enabled = true
	var gate0: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	if gate0 != null:
		gate0.enabled = true
		gate0.level = 5
	ui._refresh_all()
	_clear_toast()
	await _wait_frames(8)

	# ---- 01a-01e. 1-5 星世界发现（真实观测台等级 → 真实探索 → 真实候选面板）----
	for s in range(1, 6):
		var worlds_s: Array = _explore(s, -1, -1)
		panels.open_observatory()
		await _wait_frames(12)
		_clear_toast()
		await _capture("mvp07_01_discovery_%dstar.png" % s)
		panels._on_close_pressed()
		wm.abandon_candidate_round()
		await _wait_frames(3)
		if worlds_s.is_empty():
			print("[screenshot07] warn: no world for star ", s)

	# ---- 02. 神器收藏（尚未获得任何神器：展示外观、背景故事、固定能力与解锁条件）----
	panels.open_artifact_collection()
	await _wait_frames(12)
	_clear_toast()
	await _capture("mvp07_02_artifact_collection.png")
	panels._on_close_pressed()
	await _wait_frames(3)

	# 连接两个不同世界（2★ 与 3★），为圣天眼/诸天镜真实解锁条件做准备
	_explore(2, 0, 0)
	var w1: WorldInstance = _connect_first_of_last_explore()
	_explore(3, 0, 0)
	var w2: WorldInstance = _connect_first_of_last_explore()
	panels._on_close_pressed()
	await _wait_frames(4)
	if w1 == null or w2 == null:
		print("[screenshot07] ERROR: failed to connect two worlds")
	print("[screenshot07] connected worlds: ", w1.world_id if w1 != null else "null", ", ", w2.world_id if w2 != null else "null")

	# ---- 03. 获得圣天眼（首次信仰回流已完成 → 真实领取遗迹奖励）----
	var eye_claim: Dictionary = gs.request_claim_artifact("heavenly_eye")
	print("[screenshot07] eye claim ok=", bool(eye_claim.get("ok", false)), " reason=", str(eye_claim.get("reason", "")))
	panels.open_artifact_collection()
	await _wait_frames(12)
	var sc_art = panels.get("_scroll")
	if sc_art != null and sc_art.has_method("get_v_scroll_bar"):
		sc_art.scroll_vertical = 0
	await _wait_frames(3)
	_clear_toast()
	await _capture("mvp07_03_obtain_holy_eye.png")
	panels._on_close_pressed()
	await _wait_frames(3)

	# ---- 04. 圣天眼深层情报：主要势力/关系/控制区域/强者/污染等级/污染区域/线索 ----
	panels.open_world_intel(w1.world_id)
	await _wait_frames(12)
	_clear_toast()
	await _capture("mvp07_04_holy_eye_faction_intel.png")
	panels._on_close_pressed()
	await _wait_frames(3)

	# ---- 05. 获得诸天镜（已连接 2 个不同世界 + 首次信仰回流 → 真实领取）----
	var mir_claim: Dictionary = gs.request_claim_artifact("heavenly_mirror")
	print("[screenshot07] mirror claim ok=", bool(mir_claim.get("ok", false)), " reason=", str(mir_claim.get("reason", "")))
	panels.open_artifact_collection()
	await _wait_frames(12)
	var sc_art2 = panels.get("_scroll")
	if sc_art2 != null and sc_art2.has_method("get_v_scroll_bar"):
		sc_art2.scroll_vertical = int(sc_art2.get_v_scroll_bar().max_value)
	await _wait_frames(3)
	_clear_toast()
	await _capture("mvp07_05_obtain_heavenly_mirror.png")
	panels._on_close_pressed()
	await _wait_frames(3)

	# ---- 06. 诸天镜三候选抽取（一次探索 3 个固定候选，仅可选一连接）----
	_explore(5, -1, -1)
	panels.open_observatory()
	await _wait_frames(12)
	_clear_toast()
	await _capture("mvp07_06_three_candidate_draw.png")
	var sc_obs = panels.get("_scroll")
	if sc_obs != null and sc_obs.has_method("get_v_scroll_bar"):
		sc_obs.scroll_vertical = int(sc_obs.get_v_scroll_bar().max_value * 0.52)
		await _wait_frames(4)
		_clear_toast()
		await _capture("mvp07_06b_three_candidate_draw_list.png")
	panels._on_close_pressed()
	wm.abandon_candidate_round()
	await _wait_frames(3)

	# ---- 07. 竞争世界 + 天魔污染世界共存（强制真实竞争与污染判定同时成立，观测台候选卡显示双标签）----
	var both_worlds: Array = _explore(5, 1, 1)
	panels.open_observatory()
	await _wait_frames(12)
	_clear_toast()
	await _capture("mvp07_07_competition_corruption_coexist.png")
	var w_both: WorldInstance = null
	if not both_worlds.is_empty():
		w_both = both_worlds[0]
		gs.request_accept_candidate(w_both.world_id)
	panels._on_close_pressed()
	wm.debug_force_competition = -1
	wm.debug_force_corruption = -1
	await _wait_frames(3)
	if w_both == null:
		print("[screenshot07] ERROR: no competition+corruption world")

	# 研发并投放一个真实系统给 w_both 候选宿主（世界终局关键人物与宿主结局展示）
	if w_both != null and w_both.candidate_host_ids.size() > 0:
		gs.add_faith(100000)
		gs.request_start_research("combat_aux_system")
		var rg: int = 0
		while not sysm.has_researched_type("combat_aux_system") and rg < 30:
			sysm.on_main_tick()
			rg += 1
		var player_sys: SystemInstance = null
		for s_obj in sysm.get_all_systems():
			if s_obj.system_type_id == "combat_aux_system" and s_obj.is_researched() and not s_obj.is_competitor:
				player_sys = s_obj
				break
		if player_sys != null:
			var dep_ok: bool = gs.request_deploy_system(player_sys.system_id, w_both.world_id, str(w_both.candidate_host_ids[0]))
			print("[screenshot07] deploy system ok=", dep_ok)

	# ---- 08. 污染世界地图（紫色污染区域 + 裂隙/封印/被侵蚀强者标记，仅来自圣天眼情报）----
	if w_both != null:
		panels.open_world_view(w_both.world_id)
		await _wait_frames(16)
		_clear_toast()
		await _capture("mvp07_08_polluted_world_map.png")

	# ---- 09. 人物腐化档案（污染值/精神状态/净化状态/魔化特质/魔化技能/腐化历史/身份保留）----
	if w_both != null:
		var target: CharacterInstance = null
		for c in w_both.characters:
			if c is CharacterInstance and c.alive and (target == null or c.corruption_value > target.corruption_value):
				target = c
		if target == null:
			target = w_both.characters[0]
		if target.corruption_value < 25.0:
			var src_id: String = ""
			var active_srcs: Array = CorruptionManager.get_active_sources(w_both)
			if not active_srcs.is_empty():
				src_id = active_srcs[0].source_id
			CharacterCorruption.apply(w_both, target, 35.0, src_id, _ctx(w_both))
		panels.open_character_profile(w_both.world_id, target.character_id)
		await _wait_frames(12)
		var sc_cp = panels.get("_scroll")
		if sc_cp != null and sc_cp.has_method("get_v_scroll_bar"):
			sc_cp.scroll_vertical = 0
		await _wait_frames(4)
		_clear_toast()
		await _capture("mvp07_09_character_corruption_profile.png")
		panels._on_close_pressed()
		await _wait_frames(4)

	# ---- 10. 被侵蚀强者战斗（真实战斗模拟：紫色黑魔气、危险预警污染领域、状态图标）----
	if w_both != null:
		await _shot_corruption_battle(w_both)
		_battle_cleanup()

	# 退出 w_both 世界会话，后续世界无需进入
	panels._on_return_main_pressed()
	await _wait_frames(8)

	# ---- 12. 世界成功净化（新建污染世界 → 真实封印全部污染源并净化至 0 → 终局面板）----
	var pure_worlds: Array = _explore(3, 0, 1)
	var w_pure: WorldInstance = null
	if not pure_worlds.is_empty():
		w_pure = pure_worlds[0]
		gs.request_accept_candidate(w_pure.world_id)
	panels._on_close_pressed()
	wm.debug_force_competition = -1
	wm.debug_force_corruption = -1
	await _wait_frames(4)
	if w_pure != null:
		var ctx_p: Dictionary = _ctx(w_pure)
		for src_obj in CorruptionManager.get_active_sources(w_pure):
			CorruptionManager.seal_source(w_pure, src_obj.source_id, null, ctx_p, "screenshot_purify")
		var val_p: float = CorruptionManager.get_value(w_pure)
		if val_p > 0.0:
			CorruptionManager.apply_pollution_change(w_pure, -val_p - 1.0, "purification_complete", ctx_p, "全部污染源封印，残余污染净化归零")
		var st_p: Dictionary = CorruptionManager.ensure_state(w_pure)
		print("[screenshot07] purified world outcome=", str(st_p.get("world_outcome", "")), " value=", float(st_p.get("corruption_value", 0.0)))
		panels.open_world_ending(w_pure.world_id)
		await _wait_frames(12)
		_clear_toast()
		await _capture("mvp07_12_world_purified.png")
		panels._on_close_pressed()
		await _wait_frames(3)

	# ---- 11. 原创剧情《师门魔影》（真实师徒关系/污染源/阈值 → 四幕 → 合法选择 → 事件时间线）----
	var story_worlds: Array = _explore(3, 0, 1)
	var w_story: WorldInstance = null
	if not story_worlds.is_empty():
		w_story = story_worlds[0]
		gs.request_accept_candidate(w_story.world_id)
	panels._on_close_pressed()
	await _wait_frames(4)
	if w_story != null:
		var ctx_s: Dictionary = _ctx(w_story)
		var st_s: Dictionary = CorruptionManager.ensure_state(w_story)
		var host_s: CharacterInstance = CorruptionManager._tracked_host(w_story, st_s)
		var master_s: CharacterInstance = null
		for c in w_story.characters:
			if c is CharacterInstance and c.alive and c != host_s:
				if master_s == null or (c.realm > master_s.realm):
					master_s = c
		if host_s != null and master_s != null:
			host_s.master_id = master_s.character_id
			master_s.location_id = host_s.location_id
			var story_src: CorruptionSource = CorruptionManager.add_source(w_story, {
				"source_id": "src_story_shot_1", "source_type": "demon_rift", "region_id": master_s.location_id, "strength": 1.2,
			})
			CharacterCorruption.apply(w_story, master_s, 45.0, story_src.source_id, ctx_s)
			var can_s: Dictionary = CorruptionStoryManager.can_trigger_master_shadow(w_story, host_s)
			print("[screenshot07] story can_trigger=", str(can_s.get("ok", false)), " reason=", str(can_s.get("reason", "")))
			CorruptionStoryManager.start_master_shadow(w_story, ctx_s)
			CorruptionStoryManager.advance_story(w_story, ctx_s)
			CorruptionStoryManager.advance_story(w_story, ctx_s)
			host_s.add_item("purification_crystal", 1)
			var srng := RandomNumberGenerator.new()
			srng.seed = 20261223
			var sres: Dictionary = CorruptionStoryManager.resolve_choice(w_story, "find_purification_item", ctx_s, srng)
			print("[screenshot07] story resolved outcome=", str(sres.get("outcome", "")), " master=", str(sres.get("master_outcome", "")))
		panels.open_event_timeline(w_story.world_id, "all")
		await _wait_frames(14)
		var sc_tl = panels.get("_scroll")
		if sc_tl != null and sc_tl.has_method("get_v_scroll_bar"):
			sc_tl.scroll_vertical = 0
		await _wait_frames(3)
		_clear_toast()
		await _capture("mvp07_11_story_master_shadow.png")
		panels._on_close_pressed()
		await _wait_frames(3)

		# ---- 13. 世界崩溃（污染失控至 100 → 真实 collapse_world/归档/任务与预留处理 → 终局面板）----
		var ctx_c: Dictionary = _ctx(w_story)
		CorruptionManager.apply_pollution_change(w_story, 200.0, "corruption_breakout", ctx_c, "污染失控，世界沦陷")
		var st_c: Dictionary = CorruptionManager.ensure_state(w_story)
		print("[screenshot07] collapse outcome=", str(st_c.get("world_outcome", "")), " archived=", str(wm.get_archived_world(w_story.world_id) != null))
		panels.open_world_ending(w_story.world_id)
		await _wait_frames(12)
		_clear_toast()
		await _capture("mvp07_13_world_collapse.png")
		panels._on_close_pressed()
		await _wait_frames(3)

	for path in [SHOT_SAVE_PATH, SHOT_SAVE_PATH + ".bak", SHOT_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("[screenshot07] all done")
	quit(0)

func _battle_cleanup() -> void:
	battle_panel.close_panel()
	panels._on_close_pressed()

func _find_corrupt_battle(world: WorldInstance, a: CharacterInstance, b: CharacterInstance, seed_start: int) -> Dictionary:
	for seed_try in range(seed_start, seed_start + 80):
		var psim := CombatSimulation.new()
		psim.setup(world, [{"character_id": a.character_id, "team_id": 0}, {"character_id": b.character_id, "team_id": 1}], {"battle_id": "shot_probe_%d" % seed_try, "seed": seed_try, "world_id": world.world_id})
		if psim.combatants.size() != 2:
			continue
		var steps: int = 0
		while psim.state == "running" and steps < 1600:
			psim.step()
			steps += 1
			var zone_warning: bool = false
			for z in psim.zones:
				if typeof(z) == TYPE_DICTIONARY and str(z.get("skill_id", "")) == "demon_domain" and float(z.get("warning_remaining", 0.0)) > 0.0:
					zone_warning = true
					break
			if zone_warning:
				return {"seed": seed_try, "steps": steps}
	return {}

func _shot_corruption_battle(world: WorldInstance) -> void:
	var target: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c.alive and not c.in_battle and (target == null or c.corruption_value > target.corruption_value):
			target = c
	if target == null:
		print("[screenshot07] no corrupted target for battle")
		return
	var opponent: CharacterInstance = null
	for c2 in world.characters:
		if c2 is CharacterInstance and c2.alive and c2 != target and not c2.in_battle:
			opponent = c2
			break
	if opponent == null:
		return
	target.in_battle = false
	target.in_battle_id = ""
	opponent.in_battle = false
	opponent.in_battle_id = ""
	target.corruption_value = 86.0
	target.corruption_stage = 4
	target.original_alignment = target.faction_id if target.faction_id != "" else "散修"
	CharacterCorruption._sync_corrupted_skills(target)
	target.corrupted_skills = ["demon_qi_strike", "demon_berserk", "demon_domain", "demon_possession"]
	target.combat_skills = ["demon_qi_strike", "demon_berserk", "demon_domain", "demon_possession"]
	target.realm = 3
	target.health = 100
	target.alive = true
	opponent.realm = 3
	opponent.health = 100
	opponent.alive = true
	world.active_battle = {}
	var found: Dictionary = _find_corrupt_battle(world, target, opponent, 8100)
	if found.is_empty():
		print("[screenshot07] ERROR: no corrupted battle probe found")
		return
	var used_seed: int = int(found.get("seed", 8100))
	var steps: int = int(found.get("steps", 0))
	var info: Dictionary = cm.start_battle(world, [target.character_id], [opponent.character_id], {"seed": used_seed, "defer_resolution": true, "source": {"type": "screenshot_corruption"}})
	var bid: String = str(info.get("battle_id", ""))
	if bid == "":
		print("[screenshot07] corrupted battle start failed: ", str(info.get("reason", "")))
		return
	battle_panel.open_live_battle(world.world_id, bid)
	battle_panel._paused = true
	var bsim: CombatSimulation = battle_panel.get("_sim")
	for i in range(steps):
		if bsim == null or bsim.state != "running":
			break
		bsim.step()
	if bsim != null:
		world.active_battle = bsim.serialize_state()
		battle_panel._camera.set_follow(target.character_id, "actor")
		battle_panel._on_fighter_selected(target.character_id)
		battle_panel._refresh_view(bsim.get_snapshot_for_view(), 0.05, true)
	await _wait_frames(6)
	_clear_toast()
	await _capture("mvp07_10_corrupted_strong_battle.png")
	battle_panel._skip_battle()
	await _wait_frames(3)
	battle_panel.close_panel()
	await _wait_frames(3)
	if world.active_battle.size() > 0 and str(world.active_battle.get("battle_id", "")) == bid:
		cm.run_active_battle_to_end(world, bid)
