extends "res://tests/helpers/test_case.gd"
## 音频管理：素材可加载、BGM 基础/叠加层、SFX 播放池、音量设置持久化与防抖保存。

const TEST_SETTINGS_PATH := "user://test_audio_settings.cfg"

var _original_path: String = ""
var _original_bgm: String = ""
var _original_music: float = 0.0
var _original_sfx: float = 0.0

func before_each() -> void:
	_original_path = AudioManager.settings_path
	_original_bgm = AudioManager.get_current_bgm()
	_original_music = AudioManager.get_music_volume()
	_original_sfx = AudioManager.get_sfx_volume()
	_remove_settings_file()
	AudioManager.settings_path = TEST_SETTINGS_PATH
	AudioManager.stop_bgm(0.0)
	AudioManager.stop_all_sfx()

func after_each() -> void:
	AudioManager.stop_bgm(0.0)
	AudioManager.stop_all_sfx()
	await tree.process_frame
	await tree.process_frame
	AudioManager.settings_path = _original_path
	AudioManager.set_music_volume(_original_music, false)
	AudioManager.set_sfx_volume(_original_sfx, false)
	if _original_bgm != "":
		AudioManager.set_base_bgm(_original_bgm, 0.0)
	_remove_settings_file()

func _remove_settings_file() -> void:
	var absolute: String = ProjectSettings.globalize_path(TEST_SETTINGS_PATH)
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(absolute)

func test_all_bgm_and_sfx_assets_load() -> void:
	assert_true(AudioManager.has_bgm("title"), "应定义标题曲")
	assert_true(AudioManager.has_bgm("world"), "应定义世界曲")
	assert_true(AudioManager.has_bgm("battle"), "应定义战斗曲")
	assert_true(AudioManager.has_bgm("ascension"), "应定义飞升曲")
	for track in AudioManager.get_bgm_tracks():
		var path: String = AudioManager.get_bgm_path(str(track))
		assert_true(path.begins_with("res://assets/audio/bgm/"), "BGM 应位于音频目录：%s" % path)
		assert_true(ResourceLoader.exists(path), "BGM 资源应存在：%s" % path)
		var stream = load(path)
		assert_true(stream is AudioStream, "BGM 应可加载为 AudioStream：%s" % path)
		if stream is AudioStream:
			assert_true(stream.get_length() > 5.0, "BGM 时长应大于 5 秒：%s" % path)
	for sound in AudioManager.get_sfx_names():
		var sfx_path: String = AudioManager.get_sfx_path(str(sound))
		assert_true(sfx_path.begins_with("res://assets/audio/sfx/"), "SFX 应位于音频目录：%s" % sfx_path)
		assert_true(ResourceLoader.exists(sfx_path), "SFX 资源应存在：%s" % sfx_path)
		var sfx_stream = load(sfx_path)
		assert_true(sfx_stream is AudioStream, "SFX 应可加载为 AudioStream：%s" % sfx_path)
		if sfx_stream is AudioStream:
			assert_true(sfx_stream.get_length() > 0.0, "SFX 时长应大于 0：%s" % sfx_path)

func test_set_base_bgm_switches_tracks_and_loops() -> void:
	var events: Array[String] = []
	var listener := func(track: String) -> void: events.append(track)
	AudioManager.music_changed.connect(listener)
	var first_ok: bool = AudioManager.set_base_bgm("world", 0.0)
	var first_track: String = AudioManager.get_current_bgm()
	var first_playing: bool = AudioManager.is_bgm_playing()
	var second_ok: bool = AudioManager.set_base_bgm("battle", 0.0)
	var second_track: String = AudioManager.get_current_bgm()
	var invalid_ok: bool = AudioManager.set_base_bgm("no_such_track", 0.0)
	var after_invalid: String = AudioManager.get_current_bgm()
	AudioManager.music_changed.disconnect(listener)

	assert_true(first_ok, "切换世界曲应成功")
	assert_eq(first_track, "world", "当前曲目应为世界曲")
	assert_true(first_playing, "世界曲应处于播放状态")
	assert_true(second_ok, "切换战斗曲应成功")
	assert_eq(second_track, "battle", "当前曲目应更新为战斗曲")
	assert_false(invalid_ok, "未知曲目应被拒绝")
	assert_eq(after_invalid, "battle", "未知曲目不应改变当前曲目")
	assert_eq(events, ["world", "battle"] as Array[String], "仅成功切换时发出 music_changed")
	var active_stream: AudioStream = AudioManager.get_current_bgm_stream()
	assert_true(active_stream != null, "当前曲目应有音频流")
	if active_stream != null:
		assert_true(bool(active_stream.get("loop")), "BGM 播放时应开启循环")

func test_same_base_bgm_does_not_reemit_music_changed() -> void:
	var events: Array[String] = []
	var listener := func(track: String) -> void: events.append(track)
	AudioManager.music_changed.connect(listener)
	assert_true(AudioManager.set_base_bgm("world", 0.0), "首次设置应成功")
	assert_true(AudioManager.set_base_bgm("world", 0.0), "重复设置应成功")
	AudioManager.music_changed.disconnect(listener)
	assert_eq(events, ["world"] as Array[String], "同一基础曲不应重复通知")

func test_stop_bgm_clears_current_track() -> void:
	AudioManager.set_base_bgm("title", 0.0)
	assert_true(AudioManager.is_bgm_playing(), "标题曲应正在播放")
	AudioManager.stop_bgm(0.0)
	assert_eq(AudioManager.get_current_bgm(), "", "停止后当前曲目应为空")
	assert_false(AudioManager.is_bgm_playing(), "停止后不应仍在播放")

func test_push_bgm_layers_and_pop_restores_base() -> void:
	var events: Array[String] = []
	var listener := func(track: String) -> void: events.append(track)
	AudioManager.music_changed.connect(listener)
	AudioManager.set_base_bgm("world", 0.0)
	assert_true(AudioManager.push_bgm("ascension", &"ascension", 0.0), "压入飞升曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "ascension", "叠加曲应覆盖基础曲")
	assert_true(AudioManager.push_bgm("battle", &"battle", 0.0), "再压入战斗曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "battle", "后压入的叠加曲应在最上层")
	assert_true(AudioManager.pop_bgm(&"battle", 0.0), "弹出战斗曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "ascension", "应回落到下一叠加层")
	assert_true(AudioManager.pop_bgm(&"ascension", 0.0), "弹出飞升曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "world", "全部弹出后应恢复基础曲")
	assert_true(AudioManager.is_bgm_playing(), "恢复基础曲后应继续播放")
	AudioManager.music_changed.disconnect(listener)
	assert_eq(events, ["world", "ascension", "battle", "ascension", "world"] as Array[String], "每次实际曲目变化都应通知")

func test_push_bgm_same_owner_replaces_and_moves_to_top() -> void:
	AudioManager.set_base_bgm("world", 0.0)
	AudioManager.push_bgm("ascension", &"ascension", 0.0)
	AudioManager.push_bgm("battle", &"battle", 0.0)
	assert_true(AudioManager.push_bgm("ascension", &"ascension", 0.0), "同 owner 重复压入应成功")
	assert_eq(AudioManager.get_current_bgm(), "ascension", "同 owner 替换后应再次置顶")
	assert_true(AudioManager.pop_bgm(&"ascension", 0.0), "弹出置顶飞升曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "battle", "应露出原来的下层战斗曲")
	assert_true(AudioManager.pop_bgm(&"battle", 0.0), "弹出战斗曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "world", "应回到基础曲")

func test_pop_bgm_is_idempotent_and_rejects_empty_owner() -> void:
	var events: Array[String] = []
	var listener := func(track: String) -> void: events.append(track)
	AudioManager.music_changed.connect(listener)
	AudioManager.set_base_bgm("world", 0.0)
	assert_false(AudioManager.pop_bgm(&"missing", 0.0), "弹出不存在的 owner 应返回 false")
	assert_false(AudioManager.push_bgm("battle", &"", 0.0), "空 owner 不应允许压入")
	assert_false(AudioManager.pop_bgm(&"", 0.0), "空 owner 弹出应返回 false")
	assert_eq(AudioManager.get_current_bgm(), "world", "失败调用不应改变当前曲目")
	AudioManager.music_changed.disconnect(listener)
	assert_eq(events, ["world"] as Array[String], "失败调用不应发出曲目变化通知")

func test_push_invalid_track_keeps_current_bgm() -> void:
	AudioManager.set_base_bgm("world", 0.0)
	assert_false(AudioManager.push_bgm("no_such_track", &"battle", 0.0), "未知叠加曲应被拒绝")
	assert_eq(AudioManager.get_current_bgm(), "world", "未知曲目不应改变当前曲目")

func test_switching_base_clears_overlays() -> void:
	AudioManager.set_base_bgm("world", 0.0)
	AudioManager.push_bgm("battle", &"battle", 0.0)
	assert_true(AudioManager.set_base_bgm("title", 0.0), "切换基础曲应成功")
	assert_eq(AudioManager.get_current_bgm(), "title", "新基础曲应生效")
	assert_false(AudioManager.pop_bgm(&"battle", 0.0), "切换基础曲后旧叠加层应被清空")

func test_pop_last_layer_without_base_stops_bgm() -> void:
	AudioManager.push_bgm("battle", &"battle", 0.0)
	assert_true(AudioManager.pop_bgm(&"battle", 0.0), "弹出最后一个叠加层应成功")
	assert_eq(AudioManager.get_current_bgm(), "", "无基础曲时应回到空")
	assert_false(AudioManager.is_bgm_playing(), "无曲可播时播放器应停止")

func test_volume_setters_clamp_apply_to_buses_and_persist() -> void:
	AudioManager.set_music_volume(0.5)
	assert_true(absf(AudioManager.get_music_volume() - 0.5) < 0.001, "音乐音量应保存为 0.5")
	assert_true(FileAccess.file_exists(TEST_SETTINGS_PATH), "修改音量应写入设置文件")
	var saved := ConfigFile.new()
	assert_eq(saved.load(TEST_SETTINGS_PATH), OK, "设置文件应可读取")
	assert_true(absf(float(saved.get_value("audio", "music_volume", -1.0)) - 0.5) < 0.001, "设置文件应记录音乐音量")
	AudioManager.set_sfx_volume(0.25)
	assert_true(absf(AudioManager.get_sfx_volume() - 0.25) < 0.001, "音效音量应保存为 0.25")
	var sfx_bus: int = AudioServer.get_bus_index("SFX")
	assert_true(sfx_bus != -1, "应存在 SFX 总线")
	if sfx_bus != -1:
		assert_false(AudioServer.is_bus_mute(sfx_bus), "非零音量不应静音")
		assert_true(absf(AudioServer.get_bus_volume_db(sfx_bus) - linear_to_db(0.25)) < 0.01, "SFX 总线音量应匹配线性音量")
	AudioManager.set_music_volume(-1.0, false)
	assert_true(AudioManager.get_music_volume() == 0.0, "低于 0 的音量应夹到 0")
	var music_bus: int = AudioServer.get_bus_index("Music")
	assert_true(music_bus != -1, "应存在 Music 总线")
	if music_bus != -1:
		assert_true(AudioServer.is_bus_mute(music_bus), "0 音量应对音乐总线静音")
	AudioManager.set_music_volume(0.5, false)
	AudioManager.set_sfx_volume(3.0, false)
	assert_true(AudioManager.get_sfx_volume() == 1.0, "高于 1 的音效应夹到 1")
	AudioManager.set_sfx_volume(0.25, false)
	# 模拟重启：改动内存值后再从文件加载，应恢复上次保存的 0.5 / 0.25。
	AudioManager.set_music_volume(0.9, false)
	AudioManager.set_sfx_volume(0.9, false)
	AudioManager.load_settings()
	assert_true(absf(AudioManager.get_music_volume() - 0.5) < 0.001, "重新加载后应恢复保存的音乐音量")
	assert_true(absf(AudioManager.get_sfx_volume() - 0.25) < 0.001, "重新加载后应恢复保存的音效音量")

func test_debounced_settings_save_waits_then_writes_once() -> void:
	AudioManager.set_music_volume(0.42, false)
	AudioManager.save_settings_debounced()
	assert_false(FileAccess.file_exists(TEST_SETTINGS_PATH), "刚拖动滑块时不应立即写盘")
	await tree.create_timer(0.6).timeout
	assert_true(FileAccess.file_exists(TEST_SETTINGS_PATH), "防抖计时结束后应写入设置文件")
	var saved := ConfigFile.new()
	assert_eq(saved.load(TEST_SETTINGS_PATH), OK, "设置文件应可读取")
	assert_true(absf(float(saved.get_value("audio", "music_volume", -1.0)) - 0.42) < 0.001, "防抖保存应写入最新音量")

func test_load_settings_falls_back_to_defaults_without_file() -> void:
	AudioManager.set_music_volume(0.1, false)
	AudioManager.set_sfx_volume(0.1, false)
	AudioManager.load_settings()
	assert_true(absf(AudioManager.get_music_volume() - AudioManager.DEFAULT_MUSIC_VOLUME) < 0.001, "无设置文件时音乐音量应回退默认值")
	assert_true(absf(AudioManager.get_sfx_volume() - AudioManager.DEFAULT_SFX_VOLUME) < 0.001, "无设置文件时音效音量应回退默认值")

func test_play_sfx_accepts_known_sounds_and_rejects_unknown() -> void:
	assert_true(AudioManager.play_sfx("ui_click"), "已知界面音效应播放成功")
	assert_true(AudioManager.play_sfx("hit", 0.08), "已知战斗音效应支持随机音高并播放成功")
	assert_true(AudioManager.get_playing_sfx_count() >= 1, "播放后应有音效播放器在工作")
	assert_false(AudioManager.play_sfx("no_such_sound"), "未知音效应返回 false")
	AudioManager.stop_all_sfx()
	assert_eq(AudioManager.get_playing_sfx_count(), 0, "停止全部音效后不应仍有播放器在工作")
