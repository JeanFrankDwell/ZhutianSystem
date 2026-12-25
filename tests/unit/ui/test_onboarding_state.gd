extends "res://tests/helpers/test_case.gd"

const TEST_SAVE_PATH := "user://test_onboarding_state.json"

var main: Node
var game_state: Node
var save_manager: Node
var tick_manager: Node

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	game_state = main.get_node("GameState")
	save_manager = main.get_node("SaveManager")
	tick_manager = main.get_node("TickManager")
	save_manager.save_path = TEST_SAVE_PATH
	tick_manager.set_physics_process(false)

func after_each() -> void:
	if main != null:
		main.queue_free()
		await tree.process_frame
	for path in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".bak", TEST_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_new_starter_game_starts_onboarding_at_welcome() -> void:
	save_manager.new_game(true)
	await tree.process_frame
	assert_true(game_state.is_onboarding_active())
	assert_eq(game_state.onboarding_stage, "welcome")
	assert_false(game_state.onboarding_completed)

func test_onboarding_stage_never_moves_backwards() -> void:
	save_manager.new_game(true)
	game_state.set_onboarding_stage("build_furnace")
	game_state.set_onboarding_stage("welcome")
	assert_eq(game_state.onboarding_stage, "build_furnace")

func test_complete_onboarding_closes_guide_at_complete_stage() -> void:
	save_manager.new_game(true)
	game_state.complete_onboarding()
	assert_false(game_state.is_onboarding_active())
	assert_eq(game_state.onboarding_stage, "complete")
	assert_true(game_state.onboarding_completed)

func test_skip_onboarding_keeps_completion_false() -> void:
	save_manager.new_game(true)
	game_state.skip_onboarding()
	assert_false(game_state.is_onboarding_active())
	assert_eq(game_state.onboarding_stage, "complete")
	assert_false(game_state.onboarding_completed)
	assert_true(game_state.onboarding_skipped)

func test_onboarding_state_round_trips_through_dictionary() -> void:
	save_manager.new_game(true)
	game_state.set_onboarding_stage("deploy_system")
	var saved: Dictionary = game_state.collect_onboarding_state()
	save_manager.new_game(true)
	game_state.restore_onboarding_state(saved)
	assert_true(game_state.is_onboarding_active())
	assert_eq(game_state.onboarding_stage, "deploy_system")
	assert_false(game_state.onboarding_completed)
	assert_false(game_state.onboarding_skipped)
