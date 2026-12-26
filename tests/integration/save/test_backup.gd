extends "res://tests/fixtures/bound_host.gd"

func test_resave_after_recovery_preserves_last_good_backup() -> void:
	assert_true(saves.save_game())
	assert_true(saves.save_game())
	var backup := FileAccess.get_file_as_string(_save_path + ".bak")
	var broken := FileAccess.open(_save_path, FileAccess.WRITE)
	broken.store_string("{}")
	broken.close()
	assert_true(saves.load_game())
	assert_true(saves.save_game())
	assert_true(FileAccess.get_file_as_string(_save_path + ".bak") == backup, "损坏的主档不能进入备份")
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(_save_path)), OK)
	assert_true(saves.load_game(), "再次丢失主档时仍能恢复")
