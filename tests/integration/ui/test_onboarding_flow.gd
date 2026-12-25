extends "res://tests/helpers/test_case.gd"

const TEST_SAVE_PATH := "user://test_onboarding_flow.json"

var main: Node
var ui: Control
var overlay: Control
var game_state: Node
var building_manager: Node
var system_manager: Node
var world_manager: Node
var tick_manager: Node

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = TEST_SAVE_PATH
	tree.root.add_child(main)
	await tree.process_frame
	await tree.process_frame
	ui = main.get_node("UI/MainUI")
	game_state = main.get_node("GameState")
	building_manager = main.get_node("BuildingManager")
	system_manager = main.get_node("SystemManager")
	world_manager = main.get_node("WorldManager")
	tick_manager = main.get_node("TickManager")
	tick_manager.set_physics_process(false)
	main.get_node("SaveManager").new_game(true)
	await tree.process_frame
	await tree.process_frame
	overlay = ui.get_node("OnboardingOverlay")

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_guide_pauses_tick_and_restores_unpaused_state() -> void:
	overlay.close_guide()
	tick_manager.set_paused(false)
	overlay.show_stage("welcome")
	assert_true(overlay.is_open())
	assert_true(tick_manager.is_paused(), "打开引导时暂停时间")
	overlay.close_guide()
	assert_false(tick_manager.is_paused(), "关闭引导后恢复原速度")

func test_new_starter_guide_pauses_after_startup_reset() -> void:
	assert_true(overlay.is_open(), "新开局应显示序章卡")
	assert_true(tick_manager.is_paused(), "新开局重置时钟后，引导卡仍需重新暂停")

func test_guide_keeps_tick_paused_if_it_was_already_paused() -> void:
	overlay.close_guide()
	tick_manager.set_paused(true)
	overlay.show_stage("welcome")
	overlay.close_guide()
	assert_true(tick_manager.is_paused(), "原本暂停时关闭引导仍保持暂停")

func test_real_progress_advances_stages_without_next_buttons() -> void:
	game_state.set_onboarding_stage("build_furnace")
	assert_true(building_manager.build("faith_furnace"), "花费初始信仰建造熔炉")
	await tree.process_frame
	await tree.process_frame
	assert_eq(game_state.onboarding_stage, "upgrade_furnace")

	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	game_state.add_faith(building_manager.get_upgrade_cost(furnace.instance_id))
	assert_true(building_manager.upgrade(furnace.instance_id))
	await tree.process_frame
	await tree.process_frame
	assert_eq(game_state.onboarding_stage, "deploy_system")

	var world: WorldInstance = world_manager.get_connected_worlds()[0]
	var system: SystemInstance = system_manager.get_idle_researched_systems()[0]
	game_state.add_faith(system_manager.get_deploy_cost())
	assert_true(game_state.request_deploy_system(system.system_id, world.world_id, ""))
	await tree.process_frame
	await tree.process_frame
	assert_eq(game_state.onboarding_stage, "watch_host")

	game_state.mark_first_faith_return()
	await tree.process_frame
	await tree.process_frame
	assert_eq(game_state.onboarding_stage, "complete")
	assert_true(game_state.is_onboarding_active(), "完成卡仍需玩家确认")
