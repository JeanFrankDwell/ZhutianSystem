extends "res://tests/helpers/test_case.gd"
## 标题页音乐与确认弹窗语义音效。

const TEST_SAVE_PATH := "user://test_title_audio_save.json"

var title_screen: Control
var _played_sfx: Array[String] = []

func _record_sfx(sound: String) -> void:
	_played_sfx.append(sound)

func before_each() -> void:
	_cleanup_save()
	_played_sfx.clear()
	AudioManager.sfx_played.connect(_record_sfx)
	title_screen = load("res://scenes/title.tscn").instantiate()
	title_screen.save_path = TEST_SAVE_PATH
	tree.root.add_child(title_screen)
	await tree.process_frame

func after_each() -> void:
	if AudioManager.sfx_played.is_connected(_record_sfx):
		AudioManager.sfx_played.disconnect(_record_sfx)
	if is_instance_valid(title_screen):
		title_screen.queue_free()
		await tree.process_frame
	AudioManager.stop_bgm(0.0)
	AudioManager.stop_all_sfx()
	_cleanup_save()

func _cleanup_save() -> void:
	for suffix in ["", ".bak"]:
		var path: String = TEST_SAVE_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_title_screen_selects_title_bgm() -> void:
	assert_eq(AudioManager.get_current_bgm(), "title", "标题页就绪后应播放标题曲")

func test_new_game_with_save_plays_open_and_cancel_plays_back() -> void:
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
	assert_true(_played_sfx.has("ui_open"), "打开新游戏确认弹窗应播放打开音")
	_played_sfx.clear()
	confirm.canceled.emit()
	assert_true(_played_sfx.has("ui_back"), "取消新游戏确认应播放返回音")
