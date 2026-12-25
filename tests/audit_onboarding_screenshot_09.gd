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
	await _wait_frames(6)
	_check(overlay.get_current_stage() == "build_furnace", "唤醒神域后显示熔炉目标")
	await _capture("onboarding_02_build_furnace.png")
	overlay.close_guide()
	await _wait_frames(4)
	await _capture("onboarding_03_soft_disclosure_hud.png")

	_check(building_manager.build("faith_furnace"), "建造熔炉")
	await _wait_frames(6)
	_check(overlay.get_current_stage() == "upgrade_furnace", "真实建造推进到升级阶段")
	await _capture("onboarding_04_upgrade_furnace.png")

	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	game_state.add_faith(building_manager.get_upgrade_cost(furnace.instance_id))
	_check(building_manager.upgrade(furnace.instance_id), "升级熔炉")
	await _wait_frames(6)
	_check(overlay.get_current_stage() == "deploy_system", "真实升级推进到投放阶段")
	await _capture("onboarding_05_deploy_system.png")

	var world: WorldInstance = world_manager.get_connected_worlds()[0]
	var system: SystemInstance = system_manager.get_idle_researched_systems()[0]
	game_state.add_faith(system_manager.get_deploy_cost())
	_check(game_state.request_deploy_system(system.system_id, world.world_id, ""), "投放签到系统")
	await _wait_frames(6)
	_check(overlay.get_current_stage() == "watch_host", "真实投放推进到观察阶段")
	await _capture("onboarding_06_watch_host.png")

	game_state.mark_first_faith_return()
	await _wait_frames(6)
	_check(overlay.get_current_stage() == "complete", "真实回流显示完成卡")
	await _capture("onboarding_07_complete.png")
	overlay.press_primary()
	await _wait_frames(6)
	_check(not game_state.is_onboarding_active(), "完成卡确认后结束引导")
	await _capture("onboarding_08_full_hud.png")

	main.queue_free()
	await _wait_frames(3)
	_cleanup_save()
	print("ONBOARDING_SHOTS failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)
