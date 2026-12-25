extends "res://tests/helpers/test_case.gd"

const TEST_SAVE_PATH := "user://test_title_screen_save.json"

var title_screen: Control

func before_each() -> void:
	_cleanup_save()
	title_screen = load("res://scenes/title.tscn").instantiate()
	title_screen.save_path = TEST_SAVE_PATH
	tree.root.add_child(title_screen)
	await tree.process_frame

func after_each() -> void:
	if is_instance_valid(title_screen):
		title_screen.queue_free()
		await tree.process_frame
	_cleanup_save()

func _cleanup_save() -> void:
	for suffix in ["", ".bak"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_continue_is_disabled_without_save() -> void:
	var continue_button: Button = title_screen.get_node("TitleLayout/Center/TitleCard/Margin/Column/ContinueButton")
	var new_game_button: Button = title_screen.get_node("TitleLayout/Center/TitleCard/Margin/Column/NewGameButton")
	assert_true(continue_button.disabled)
	assert_false(new_game_button.disabled)

func test_continue_is_enabled_when_save_exists() -> void:
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	assert_true(file != null)
	if file == null:
		return
	file.store_string("{\"save_version\":8}")
	file.close()
	title_screen.refresh_save_state()
	var continue_button: Button = title_screen.get_node("TitleLayout/Center/TitleCard/Margin/Column/ContinueButton")
	assert_false(continue_button.disabled)

func test_new_game_with_save_asks_for_confirmation() -> void:
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	assert_true(file != null)
	if file == null:
		return
	file.store_string("{\"save_version\":8}")
	file.close()
	title_screen.refresh_save_state()
	title_screen.request_new_game()
	var confirm: ConfirmationDialog = title_screen.get_node("NewGameConfirm")
	assert_true(confirm.visible)
