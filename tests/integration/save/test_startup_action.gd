extends "res://tests/helpers/test_case.gd"

const TEST_SAVE_PATH := "user://test_startup_action.json"

func after_each() -> void:
	if tree.has_meta("launch_action"):
		tree.remove_meta("launch_action")
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_continue_launch_action_loads_saved_onboarding_progress() -> void:
	var first_main: Node = load("res://scenes/main.tscn").instantiate()
	first_main.get_node("SaveManager").save_path = TEST_SAVE_PATH
	tree.root.add_child(first_main)
	await tree.process_frame
	await tree.process_frame
	var first_state: Node = first_main.get_node("GameState")
	first_state.set_onboarding_stage("build_furnace")
	first_state.set_faith(123)
	assert_true(first_main.get_node("SaveManager").save_game(), "准备待继续的存档")
	first_main.queue_free()
	await tree.process_frame

	tree.set_meta("launch_action", "continue")
	var second_main: Node = load("res://scenes/main.tscn").instantiate()
	second_main.get_node("SaveManager").save_path = TEST_SAVE_PATH
	tree.root.add_child(second_main)
	await tree.process_frame
	await tree.process_frame
	var second_state: Node = second_main.get_node("GameState")
	assert_eq(second_state.faith, 123, "继续游戏应读取旧档而不是新开局")
	assert_eq(second_state.onboarding_stage, "build_furnace")
	second_main.queue_free()
	await tree.process_frame
