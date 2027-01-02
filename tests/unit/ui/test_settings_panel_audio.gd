extends "res://tests/helpers/test_case.gd"
## 设置面板：音乐/音效音量滑块绑定与信号。

var _panel: SettingsPanelView = null

func before_each() -> void:
	_panel = load("res://ui/hud/settings_panel.tscn").instantiate()
	tree.root.add_child(_panel)
	await tree.process_frame

func after_each() -> void:
	if is_instance_valid(_panel):
		_panel.free()
	_panel = null

func test_bind_sets_slider_positions_and_labels() -> void:
	_panel.bind({"music_volume": 0.4, "sfx_volume": 0.75})
	assert_true(absf(_panel.get_music_volume() - 0.4) < 0.001, "音乐滑块应显示 40")
	assert_eq(_panel.get_music_volume_text(), "40%", "音乐数值标签应显示百分比")
	assert_true(absf(_panel.get_sfx_volume() - 0.75) < 0.001, "音效滑块应显示 75")
	assert_eq(_panel.get_sfx_volume_text(), "75%", "音效数值标签应显示百分比")

func test_slider_changes_emit_normalized_volume() -> void:
	var music_values: Array[float] = []
	var sfx_values: Array[float] = []
	_panel.music_volume_changed.connect(func(value: float) -> void: music_values.append(value))
	_panel.sfx_volume_changed.connect(func(value: float) -> void: sfx_values.append(value))
	_panel.bind({"music_volume": 0.4, "sfx_volume": 0.75})
	assert_true(music_values.is_empty(), "仅绑定时不应发出音量变更信号")
	_panel.set_music_volume(0.55)
	_panel.set_sfx_volume(0.20)
	assert_eq(music_values.size(), 1, "拖动音乐滑块应发出一次信号")
	if music_values.size() == 1:
		assert_true(absf(music_values[0] - 0.55) < 0.001, "音乐信号应为 0~1 音量")
	assert_eq(_panel.get_music_volume_text(), "55%", "音乐标签应随滑块更新")
	assert_eq(sfx_values.size(), 1, "拖动音效滑块应发出一次信号")
	if sfx_values.size() == 1:
		assert_true(absf(sfx_values[0] - 0.20) < 0.001, "音效信号应为 0~1 音量")
	assert_eq(_panel.get_sfx_volume_text(), "20%", "音效标签应随滑块更新")
