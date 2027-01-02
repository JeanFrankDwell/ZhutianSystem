extends SceneTree
## 新手引导视觉验收：标题页、引导卡四步、软披露 HUD 与完成后完整 HUD。
## SHOT_RES=1280x720 / 1920x1080，输出到 artifacts/screenshots/0.9/。

const OUT_DIR := "res://artifacts/screenshots/0.9"
const TEST_SAVE_PATH := "user://onboarding_screenshot_save.json"

var _target_res := Vector2i(1280, 720)
var _prefix := ""
var _shots: int = 0
var _failures: int = 0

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
	var path: String = dir_path.path_join(_prefix + file_name)
	var err: int = image.save_png(path)
	_shots += 1
	print("[onboarding-shot] %02d %s err=%d size=%s" % [_shots, path, err, image.get_size()])

func _check(ok: bool, label: String) -> void:
	print("[PASS] " if ok else "[FAIL] ", label)
	if not ok:
		_failures += 1

func _cleanup_save() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _run() -> void:
	var res_env: String = OS.get_environment("SHOT_RES")
	if res_env.find("x") > 0:
		var parts: PackedStringArray = res_env.split("x")
		_target_res = Vector2i(maxi(1, int(parts[0])), maxi(1, int(parts[1])))
		_prefix = "%dp_" % _target_res.y
	root.size = _target_res
	DisplayServer.window_set_size(_target_res)
	await _wait_frames(3)

	_cleanup_save()
	var title = load("res://scenes/title.tscn").instantiate()
	title.save_path = TEST_SAVE_PATH
	root.add_child(title)
	await _wait_frames(8)
	await _capture("onboarding_00_title.png")
	title.queue_free()
	await _wait_frames(3)

	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = TEST_SAVE_PATH
	root.add_child(main)
	await _wait_frames(3)
	var game_state: Node = main.get_node("GameState")
	var building_manager: Node = main.get_node("BuildingManager")
	var system_manager: Node = main.get_node("SystemManager")
	var world_manager: Node = main.get_node("WorldManager")
	var tick_manager: Node = main.get_node("TickManager")
	var ui: Control = main.get_node("UI/MainUI")
	var overlay: Control = ui.get_node("OnboardingOverlay")
	var save_manager: Node = main.get_node("SaveManager")
	tick_manager.set_physics_process(false)
	save_manager.new_game(true)
	tick_manager.set_physics_process(false)
	await _wait_frames(8)
	_check(overlay.is_open() and overlay.get_current_stage() == "welcome", "标题后进入序章引导")
	await _capture("onboarding_01_welcome.png")

	overlay.press_primary()
	await _wait_frames(24)
	_check(ui.world_panels.get_current_panel() == "host_select", "直接进入选人")
	await _capture("onboarding_02_select.png")
	var world: WorldInstance = world_manager.get_connected_worlds()[0]
	var system: SystemInstance = system_manager.get_idle_researched_systems()[0]
	var cards: Node = ui.world_panels.find_child("FirstCandidates", true, false)
	_check(cards != null and cards.get_child_count() == 3, "三位宿主")
	if cards == null:
		quit(1)
		return
	var choose: Button = cards.get_child(0).find_children("*", "Button", true, false)[0]
	choose.pressed.emit()
	await _wait_frames(24)
	_check(system.is_bound() and game_state.faith == 30, "首次免费结缘")
	_check(overlay.get_current_stage() == "watch_host", "真实投放推进到观察阶段")
	await _capture("onboarding_03_watch.png")
	overlay.close_guide()
	ui.world_panels._close_all()
	await _wait_frames(24)
	for i in range(8):
		tick_manager.tick.emit()
		await _wait_frames(2)
		if game_state.first_faith_return_done:
			break
	await _wait_frames(24)
	_check(overlay.get_current_stage() == "return_build", "首次回流后建炉")
	await _capture("onboarding_04_return.png")
	overlay.close_guide()
	_check(building_manager.build("faith_furnace"), "建造熔炉")
	await _wait_frames(24)
	_check(overlay.get_current_stage() == "return_upgrade", "真实建造推进到升级阶段")
	await _capture("onboarding_05_upgrade.png")
	overlay.close_guide()
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	for i in range(18):
		if game_state.faith >= building_manager.get_upgrade_cost(furnace.instance_id):
			break
		tick_manager.tick.emit()
		await _wait_frames(2)
	_check(building_manager.upgrade(furnace.instance_id), "升级熔炉")
	await _wait_frames(24)
	_check(overlay.get_current_stage() == "complete", "升级后显示完成卡")
	await _capture("onboarding_07_complete.png")
	overlay.press_primary()
	await _wait_frames(24)
	_check(not game_state.is_onboarding_active(), "完成卡确认后结束引导")
	await _capture("onboarding_08_full_hud.png")
	for i in range(15):
		tick_manager.tick.emit()
		await _wait_frames(2)
		if ui.get_node("HostNotice").visible:
			break
	await _wait_frames(15)
	await _capture("onboarding_09_request.png")
	var notice := ui.get_node("HostNotice")
	var suggest := notice.get_node_or_null("Column/Actions/Advice")
	if suggest != null:
		suggest.pressed.emit()
		await _wait_frames(20)
		for i in range(4):
			tick_manager.tick.emit()
			await _wait_frames(2)
		await _wait_frames(18)
		await _capture("onboarding_10_outcome.png")
	var hero := world.focus_host()
	if hero != null and hero.alive:
		var help := ui.get_node("DivineHelp")
		world.world_time = hero.system_bind_day + 90
		help.open_training(world)
		await _wait_frames(8)
		await _capture("onboarding_12_training.png")
		help._close()
		for id in world.candidate_host_ids:
			if id != hero.character_id and world.get_character(id).alive:
				var combat := main.get_node("CombatManager")
				game_state.set_faith(100)
				var danger: Dictionary = combat.start_battle(world, [hero.character_id], [id], {"source": {"type": "death_encounter"}})
				help.refresh()
				await _wait_frames(8)
				await _capture("onboarding_13_danger.png")
				help._resolve(world, danger.battle_id, "leave")
				break
		LifeSimulation.kill_character(world, hero, "历练遇险", {"system_manager": system_manager})
		tick_manager.tick.emit()
		await _wait_frames(24)
		await _capture("onboarding_11_loss.png")
	main.queue_free()
	await _wait_frames(3)
	_cleanup_save()
	print("ONBOARDING_SHOTS failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)
