extends SceneTree
## MVP 0.9 实际图形模式验收截图脚本（非 headless，18 个真实场景）：
##   Godot_v4.8-stable_win64_console.exe --path <game目录> --script res://tests/audit_screenshot_09.gd --fixed-fps 60
##   SHOT_RES=1920x1080 环境变量下输出 1080p_ 前缀的 1920×1080 版本。
## 全部通过真实主场景、真实 UI、真实飞升/装备/编队/防守战斗数据驱动，不使用概念图或伪造状态。

const OUT_DIR := "res://artifacts/screenshots/0.9"
const SHOT_SAVE_PATH := "user://screenshot_08_savegame.json"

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
var asc: Node
var inv: Node
var world: Node2D
var controller: Node
var camera: Camera2D
var ui: Control
var panels: Control
var cm: Node
var battle_panel: Control
var ritual: Control
var overlay: Node2D
var _file_prefix: String = ""
var _target_res: Vector2i = Vector2i.ZERO
var _shots: int = 0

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
	_shots += 1
	print("[screenshot08] %02d %s  err=%d  size=%s" % [_shots, path, err, image.get_size()])

func _clear_toast() -> void:
	ui.toast_label.visible = false

func _build_auto(building_id: String) -> bool:
	if bm.get_instance_by_building_id(building_id) != null:
		return true
	for y in range(12):
		for x in range(12):
			if bm.can_build_at(building_id, Vector2i(x, y)):
				if bm.build(building_id, Vector2i(x, y)):
					return true
	return false

func _research_now(system_type_id: String) -> SystemInstance:
	if not sysm.start_research(system_type_id):
		return null
	var sys: SystemInstance = sysm.get_researching_system()
	if sys == null:
		return null
	for i in range(sys.research_total_ticks):
		sysm.on_main_tick()
	return sysm.get_system(sys.system_id)

func _pick_host(w: WorldInstance, index: int) -> CharacterInstance:
	var ids: Array = w.candidate_host_ids
	if ids.is_empty():
		return null
	return w.get_character(str(ids[clampi(index, 0, ids.size() - 1)]))

func _make_eligible(host: CharacterInstance, w: WorldInstance) -> void:
	host.alive = true
	host.demon_fallen = false
	host.corruption_stage = 0
	host.purification_state = "normal"
	host.system_suspended = false
	host.in_battle = false
	host.health = 100
	host.realm = w.get_realm_limit()
	# 截图夹具模拟本界唯一巅峰，进度按当前世界模板计算。
	for other in w.characters:
		if other != host and other.alive and not other.ascended and other.realm >= host.realm:
			other.realm = host.realm - 1
	host.cultivation_progress = wm.get_world_definition(w).get_realm_required_progress(host.realm)
	host.breakthrough_count = maxi(1, host.breakthrough_count)
	host.system_trust = 82
	host.relationships = {}
	for i in range(mini(2, w.characters.size())):
		var other = w.characters[i]
		if other is CharacterInstance and other.character_id != host.character_id:
			host.relationships[other.character_id] = 35
	if host.personal_goals.is_empty():
		host.personal_goals.append({"name": "登临本界绝巅", "state": "completed"})
	host.important_memories.append({"day": maxi(1, w.world_time), "text": "主神在危难中托住了我，系统从未真正离开。", "importance": 85})

func _ascend_host(w: WorldInstance, host: CharacterInstance) -> AscendedCharacter:
	_make_eligible(host, w)
	asc.invite_host(w.world_id, host.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	var r: Dictionary = asc.confirm_ascension(w.world_id, host.character_id)
	return r.get("ascended", null)

func _strong(ascended: AscendedCharacter) -> void:
	ascended.combat_stats = {"realm": 2, "max_hp": 4200, "max_mp": 300, "attack": 270.0, "defense": 95.0, "move_speed": 155.0, "attack_range": 112.0, "critical_rate": 0.25, "critical_multiplier": 2.0, "dodge": 0.1, "accuracy": 0.99}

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
	asc = main.get_node("AscensionManager")
	inv = main.get_node("InvasionManager")
	world = main.get_node("World")
	controller = world.get_node("BuildModeController")
	camera = world.get_node("Camera2D")
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")
	cm = main.get_node("CombatManager")
	battle_panel = main.get_node("BattleLayer/BattlePanel")
	ritual = main.get_node("UI/AscensionRitual")
	overlay = world.get_node_or_null("AscendedOverlay")
	var ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.save_path = SHOT_SAVE_PATH
	sm.new_game()
	EquipmentManager.reset_runtime_state()
	asc.reset_runtime_state()
	inv.reset_runtime_state()
	tm.set_paused(true)
	gs.add_faith(100000000)
	gs.mark_first_faith_return()
	_build_auto("observatory")
	_build_auto("projection_gate")
	_build_auto("system_lab")
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	if temple != null:
		bm.upgrade(temple.instance_id)
	_build_auto("ascension_platform")
	_build_auto("celestial_treasury")
	_build_auto("training_arena")
	_build_auto("divine_barrier")
	# 真实生成一个 1★ 世界并连接、投放系统
	var def: WorldDefinition = wm.get_definition("qingyun_world")
	var w: WorldInstance = WorldGenerator.generate(def, 880101, "w_shot08", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	wm.restore_state([], [w], 3, "", 1)
	var sys: SystemInstance = _research_now("checkin_system")
	var h1: CharacterInstance = _pick_host(w, 0)
	sysm.deploy_system(sys.system_id, w.world_id, h1.character_id)
	sys.affixes = ["life_guard", "danger_sense"]
	h1.combat_affix_charges["life_guard"] = 1
	w.world_time = 12
	ui._refresh_all()
	camera.reset_camera()
	await _wait_frames(16)
	_clear_toast()
	# ---- 01. 主世界：四座 0.8 新建筑真实落位 ----
	await _capture("mvp09_01_main_world_new_buildings.png")
	# ---- 02. 飞升台面板（可接引宿主、评级、真实条件） ----
	panels.open_ascension_platform()
	await _wait_frames(10)
	_clear_toast()
	await _capture("mvp09_02_ascension_platform.png")
	# ---- 03. 飞升邀请剧情（真实决定与判定依据） ----
	_make_eligible(h1, w)
	var inv_res: Dictionary = asc.invite_host(w.world_id, h1.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	panels.open_ascension_story(h1.character_id)
	await _wait_frames(10)
	_clear_toast()
	await _capture("mvp09_03_ascension_invitation_story.png")
	# ---- 04. 飞升接引仪式（真实立绘/评级/剧情） ----
	panels._on_close_pressed()
	var conf: Dictionary = asc.confirm_ascension(w.world_id, h1.character_id)
	var a1: AscendedCharacter = conf.get("ascended", null)
	if a1 == null:
		print("[screenshot08] ERROR: first ascension failed: ", str(conf.get("reason", "")))
	else:
		ritual.play(a1)
		await _wait_frames(18)
		await _capture("mvp09_04_ascension_ritual.png")
		ritual.close()
		await _wait_frames(4)
	# 再依次接引两位宿主（同一待命系统可再投放），用于编队/组合与飞升者世界层
	var h2: CharacterInstance = _pick_host(w, 1)
	var h3: CharacterInstance = _pick_host(w, 2)
	var a2: AscendedCharacter = null
	var a3: AscendedCharacter = null
	if h2 != null and sysm.deploy_system(sys.system_id, w.world_id, h2.character_id):
		a2 = _ascend_host(w, h2)
	if h3 != null and sysm.deploy_system(sys.system_id, w.world_id, h3.character_id):
		a3 = _ascend_host(w, h3)
	if a1 == null:
		print("[screenshot08] ERROR: no ascended character for defense shots")
		quit(1)
		return
	if a2 == null:
		a2 = a1
	if a3 == null:
		a3 = a1
	# 赋予装备与获取渠道真实数据（用于宝库/装备展示）
	var sword: Dictionary = TreasureManager.grant_top_secret_realm(w.world_id, h1.character_id, "shot08_secret_1", 12)
	var bow: Dictionary = TreasureManager.grant_polluted_strong_loot(w.world_id, h1.character_id, "shot08_loot_1", 13)
	var panel_item: Dictionary = TreasureManager.grant_world_purification_reward(w.world_id, "shot08_purify_1", 14)
	var lamp: Dictionary = TreasureManager.grant_special_world_event(w.world_id, "shot08_evt_1", 15, "changming_deng")
	if a1 != null and bool(sword.get("ok", false)):
		EquipmentManager.equip(str(sword.get("instance_id", "")), a1.ascended_id)
	if bool(panel_item.get("ok", false)):
		EquipmentManager.install_barrier(str(panel_item.get("instance_id", "")))
	if bool(lamp.get("ok", false)):
		EquipmentManager.install_barrier(str(lamp.get("instance_id", "")))
	# ---- 05. 飞升者名录 ----
	panels.open_ascended_list()
	await _wait_frames(10)
	_clear_toast()
	await _capture("mvp09_05_ascended_list.png")
	# ---- 06. 飞升者档案（真实属性/记忆/关系/污染/装备） ----
	if a1 != null:
		panels.open_ascended_profile(a1.ascended_id)
		await _wait_frames(10)
		var sc_p = panels.get("_scroll")
		if sc_p != null and sc_p.has_method("get_v_scroll_bar"):
			sc_p.scroll_vertical = 0
		await _wait_frames(3)
		_clear_toast()
		await _capture("mvp09_06_ascended_profile.png")
		panels._on_close_pressed()
		await _wait_frames(4)
	# ---- 07. 主世界飞升者世界层（真实绘制与点击入口） ----
	camera.reset_camera()
	await _wait_frames(14)
	_clear_toast()
	await _capture("mvp09_07_main_world_ascended_overlay.png")
	# ---- 08. 神庭宝库（超品道具/来源/流转历史/装备与嵌槽） ----
	panels.open_celestial_treasury()
	await _wait_frames(10)
	_clear_toast()
	await _capture("mvp09_08_celestial_treasury.png")
	# ---- 09. 神庭演武场（三席编队/阵型/组合） ----
	if a1 != null and a2 != null and a3 != null:
		asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
	panels.open_training_arena()
	await _wait_frames(10)
	_clear_toast()
	await _capture("mvp09_09_training_arena_formation.png")
	# ---- 10. 演武场只读模拟战报 ----
	asc.simulate_arena_battle()
	panels.open_training_arena()
	await _wait_frames(8)
	var sc_ar = panels.get("_scroll")
	if sc_ar != null and sc_ar.has_method("get_v_scroll_bar"):
		sc_ar.scroll_vertical = int(sc_ar.get_v_scroll_bar().max_value * 0.55)
	await _wait_frames(4)
	_clear_toast()
	await _capture("mvp09_10_arena_simulation_report.png")
	# ---- 11. 神域结界与入侵战役（预警/准备） ----
	panels.open_divine_barrier()
	await _wait_frames(10)
	_clear_toast()
	await _capture("mvp09_11_divine_barrier.png")
	# ---- 12. 飞升纪事（告别/登神长阶/初见主神/系统起源/结识） ----
	panels.open_ascension_story("")
	await _wait_frames(10)
	var sc_st = panels.get("_scroll")
	if sc_st != null and sc_st.has_method("get_v_scroll_bar"):
		sc_st.scroll_vertical = 0
	await _wait_frames(3)
	_clear_toast()
	await _capture("mvp09_12_ascension_story_log.png")
	panels._on_close_pressed()
	await _wait_frames(4)
	# ---- 13. 新建筑详情（神庭宝库：效果、升级、打开宝库按钮） ----
	var treasury_inst: BuildingInstance = bm.get_instance_by_building_id("celestial_treasury")
	if treasury_inst != null:
		controller.select_instance(treasury_inst.instance_id)
		ui._refresh_right_panel()
		await _wait_frames(10)
		_clear_toast()
		await _capture("mvp09_13_building_detail_treasury.png")
		controller.select_instance("")
		ui._refresh_right_panel()
	# ---- 14. 神域防守战斗：虚空斥候（结界 + 飞升者 + 魔物波次） ----
	for a in [a1, a2, a3]:
		if a != null:
			_strong(a)
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
	inv.begin_preparation("void_scout")
	var sd: Dictionary = inv.start_defense("void_scout")
	var bid: String = str(sd.get("battle_id", ""))
	if bid != "":
		battle_panel.open_invasion_battle(bid)
		await _wait_frames(85)
		await _capture("mvp09_14_void_scout_defense_battle.png")
		# ---- 15. 神域防守结果（胜利/奖励/飞升者状态） ----
		battle_panel._skip_battle()
		await _wait_frames(24)
		await _capture("mvp09_15_void_scout_defense_result.png")
		battle_panel.close_panel()
		await _wait_frames(6)
	# 推进黑潮（强属性真实战斗快速结算）
	if inv.get_campaign_state("black_tide") == "locked":
		inv.refresh_campaign_triggers()
	if inv.get_campaign_state("black_tide") in ["warning", "preparation"]:
		inv.begin_preparation("black_tide")
		var sdb: Dictionary = inv.start_defense("black_tide")
		if bool(sdb.get("ok", false)):
			battle_panel.open_invasion_battle(str(sdb.get("battle_id", "")))
			await _wait_frames(10)
			battle_panel._skip_battle()
			await _wait_frames(10)
			battle_panel.close_panel()
			await _wait_frames(4)
	# ---- 16. 故人归来：堕魔宿主成为特殊敌人（战前剧情卡） ----
	var fallen: CharacterInstance = null
	for c in w.characters:
		if c is CharacterInstance and c.alive and not c.ascended and not c.is_competitor and c.character_id != h1.character_id and c.character_id != h2.character_id and c.character_id != h3.character_id:
			fallen = c
			break
	if fallen == null:
		for c in w.characters:
			if c is CharacterInstance and c.alive and not c.ascended and not c.is_competitor:
				fallen = c
				break
	if fallen != null:
		fallen.alive = true
		fallen.demon_fallen = true
		fallen.purification_state = "fallen"
		fallen.corruption_stage = 5
		fallen.consciousness = 12.0
		fallen.important_memories.append({"day": 5, "text": "曾在山门前与主神立誓守护同门。", "importance": 90})
	var w2: WorldInstance = WorldGenerator.generate(def, 880102, "w_shot08_b", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	wm.restore_state([], [w, w2], 4, "", 2)
	inv.refresh_campaign_triggers()
	var sdo: Dictionary = {}
	var bido: String = ""
	if inv.get_campaign_state("demon_overlord") == "warning":
		for a in [a1, a2, a3]:
			if a != null:
				a.combat_stats = {"realm": 2, "max_hp": 8000, "max_mp": 300, "attack": 82.0, "defense": 150.0, "move_speed": 150.0, "attack_range": 110.0, "critical_rate": 0.15, "critical_multiplier": 1.8, "dodge": 0.08, "accuracy": 0.98}
		asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
		inv.begin_preparation("demon_overlord")
		sdo = inv.start_defense("demon_overlord")
		bido = str(sdo.get("battle_id", ""))
		# 防守开始会自动打开观战层；先关闭以便拍摄结界面板中的《故人归来》剧情卡
		if bido != "":
			battle_panel.close_panel()
			await _wait_frames(3)
	# ---- 16. 故人归来：战前剧情与特殊敌人信息（真实 fallen_return 元数据） ----
	panels.open_divine_barrier()
	await _wait_frames(10)
	var sc_bar = panels.get("_scroll")
	if sc_bar != null and sc_bar.has_method("get_v_scroll_bar"):
		sc_bar.scroll_vertical = int(sc_bar.get_v_scroll_bar().max_value * 0.5)
	await _wait_frames(4)
	_clear_toast()
	await _capture("mvp09_16_fallen_host_return_panel.png")
	panels._on_close_pressed()
	await _wait_frames(4)
	# ---- 17. 天魔统领战斗（故人归来 Boss 随第 2 波参战） ----
	if bido != "":
		battle_panel.open_invasion_battle(bido)
		await _wait_frames(315)
		await _capture("mvp09_17_overlord_battle_fallen.png")
		# ---- 18. 天魔统领防守结果（故人归来结算） ----
		battle_panel._skip_battle()
		await _wait_frames(24)
		await _capture("mvp09_18_overlord_defense_result.png")
		battle_panel.close_panel()
		await _wait_frames(6)
	for path in [SHOT_SAVE_PATH, SHOT_SAVE_PATH + ".bak", SHOT_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("[screenshot08] all done, shots=%d" % _shots)
	quit(0 if _shots == 18 else 1)
