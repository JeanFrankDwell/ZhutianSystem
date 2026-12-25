extends "res://tests/helpers/test_case.gd"

const TEST_SAVE_PATH := "user://test_onboarding_save.json"

var main: Node
var game_state: Node
var save_manager: Node
var tick_manager: Node

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	save_manager = main.get_node("SaveManager")
	save_manager.save_path = TEST_SAVE_PATH
	tree.root.add_child(main)
	await tree.process_frame
	game_state = main.get_node("GameState")
	tick_manager = main.get_node("TickManager")
	tick_manager.set_physics_process(false)
	save_manager.new_game(true)

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var legacy_path := "user://test_onboarding_save.v7.bak.json"
	if FileAccess.file_exists(legacy_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))

func test_v8_save_round_trips_onboarding_progress() -> void:
	game_state.set_onboarding_stage("build_furnace")
	assert_true(save_manager.save_game(), "保存引导进度")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	assert_eq(int(saved.get("save_version", 0)), 8, "存档版本应为 v8")
	assert_eq(str(saved.get("onboarding", {}).get("stage", "")), "build_furnace")

	save_manager.new_game(true)
	assert_true(save_manager.load_game(), "读取引导进度")
	assert_eq(game_state.onboarding_stage, "build_furnace")
	assert_true(game_state.is_onboarding_active())

func test_v7_save_migrates_as_onboarding_complete() -> void:
	assert_true(save_manager.save_game(), "先写入基准存档")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	saved["save_version"] = 7
	saved.erase("onboarding")
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	assert_true(file != null, "写入 v7 测试存档")
	if file == null:
		return
	file.store_string(JSON.stringify(saved))
	file.close()

	save_manager.new_game(true)
	assert_true(save_manager.load_game(), "迁移读取 v7")
	assert_false(game_state.is_onboarding_active())
	assert_eq(game_state.onboarding_stage, "complete")
	assert_true(game_state.onboarding_completed)
	assert_false(game_state.onboarding_skipped)

func test_v8_rejects_invalid_onboarding_without_polluting_runtime() -> void:
	assert_true(save_manager.save_game(), "先写入基准存档")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	saved["onboarding"]["completed"] = "yes"
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	assert_true(file != null, "写入损坏的 v8 测试存档")
	if file == null:
		return
	file.store_string(JSON.stringify(saved))
	file.close()
	if FileAccess.file_exists(TEST_SAVE_PATH + ".bak"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH + ".bak"))

	game_state.set_faith(77)
	game_state.set_onboarding_stage("build_furnace")
	assert_false(save_manager.load_game(), "拒绝损坏的引导段")
	assert_eq(game_state.faith, 77, "拒绝读档后信仰不变")
	assert_eq(game_state.onboarding_stage, "build_furnace", "拒绝读档后引导阶段不变")
