extends "res://tests/helpers/test_case.gd"

const TEST_SAVE_PATH := "user://test_onboarding_disclosure.json"

var main: Node
var ui: Control
var game_state: Node
var building_manager: Node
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
	tick_manager = main.get_node("TickManager")
	tick_manager.set_physics_process(false)
	main.get_node("SaveManager").new_game(true)
	await tree.process_frame
	await tree.process_frame

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _visible_building_ids() -> Array[String]:
	var result: Array[String] = []
	for row in ui._build_rows:
		result.append(str(row.get("building_id", "")))
	return result

func test_starter_game_only_exposes_furnace_in_build_list() -> void:
	var ids: Array[String] = _visible_building_ids()
	assert_true(ids.has("faith_furnace"))
	assert_false(ids.has("divine_barrier"))
	assert_eq(ids.size(), 1)

func test_completing_onboarding_restores_all_buildings() -> void:
	game_state.complete_onboarding()
	await tree.process_frame
	assert_eq(_visible_building_ids().size(), building_manager.get_all_definitions().size())

func test_reveal_all_bypass_keeps_onboarding_active() -> void:
	assert_true(ui.onboarding_reveal_button != null, "应提供查看全部入口")
	ui.onboarding_reveal_button.pressed.emit()
	await tree.process_frame
	assert_eq(_visible_building_ids().size(), building_manager.get_all_definitions().size())
	assert_true(game_state.is_onboarding_active())

func test_onboarding_hides_full_main_line_summary() -> void:
	assert_false(ui.main_line_label.visible)
	assert_false(ui.goal_label.text.begins_with("主线目标"))
