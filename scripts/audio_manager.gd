extends Node
## 全局音频：基础/叠加 BGM、SFX 播放池，以及音乐/音效音量设置的持久化。

signal music_changed(track: String)
signal volumes_changed(music_volume: float, sfx_volume: float)
signal sfx_played(sound: String)

const SETTINGS_PATH := "user://audio_settings.cfg"
const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"
const FADE_TIME := 0.8
const DEFAULT_MUSIC_VOLUME := 0.65
const DEFAULT_SFX_VOLUME := 0.8
const SFX_POOL_SIZE := 8
const SILENCE_DB := -40.0
## 停止播放器后给混音线程留出的收割时间；只在本次进程实际启动过音频时等待。
const EXIT_MIXER_DRAIN_MS := 150
const SETTINGS_SAVE_DEBOUNCE := 0.4

## 轨道键 → 文件与单曲响度微调（分贝）。
const BGM_TRACKS: Dictionary = {
	"title": {"path": "res://assets/audio/bgm/title.ogg", "trim_db": -2.0},
	"world": {"path": "res://assets/audio/bgm/world.ogg", "trim_db": -4.0},
	"battle": {"path": "res://assets/audio/bgm/battle.mp3", "trim_db": -5.0},
	"ascension": {"path": "res://assets/audio/bgm/ascension.ogg", "trim_db": 0.0},
}

## 音效键 → 文件与单曲响度微调（分贝）。
const SFX_SOUNDS: Dictionary = {
	"ui_hover": {"path": "res://assets/audio/sfx/ui_hover.ogg", "trim_db": -16.0},
	"ui_click": {"path": "res://assets/audio/sfx/ui_click.ogg", "trim_db": -9.0},
	"ui_confirm": {"path": "res://assets/audio/sfx/ui_confirm.ogg", "trim_db": -7.0},
	"ui_back": {"path": "res://assets/audio/sfx/ui_back.ogg", "trim_db": -9.0},
	"ui_error": {"path": "res://assets/audio/sfx/ui_error.ogg", "trim_db": -6.0},
	"ui_open": {"path": "res://assets/audio/sfx/ui_open.ogg", "trim_db": -9.0},
	"ui_toggle": {"path": "res://assets/audio/sfx/ui_toggle.ogg", "trim_db": -10.0},
	"build": {"path": "res://assets/audio/sfx/build.ogg", "trim_db": -4.0},
	"upgrade": {"path": "res://assets/audio/sfx/upgrade.ogg", "trim_db": -4.0},
	"reward": {"path": "res://assets/audio/sfx/reward.ogg", "trim_db": -4.0},
	"save": {"path": "res://assets/audio/sfx/save.ogg", "trim_db": -5.0},
	"notify": {"path": "res://assets/audio/sfx/notify.ogg", "trim_db": -7.0},
	"battle_start": {"path": "res://assets/audio/sfx/battle_start.ogg", "trim_db": -4.0},
	"attack": {"path": "res://assets/audio/sfx/attack.ogg", "trim_db": -5.0},
	"hit": {"path": "res://assets/audio/sfx/hit.ogg", "trim_db": -4.0},
	"cast": {"path": "res://assets/audio/sfx/cast.ogg", "trim_db": -4.0},
	"victory": {"path": "res://assets/audio/sfx/victory.ogg", "trim_db": -3.0},
	"ascend": {"path": "res://assets/audio/sfx/ascend.ogg", "trim_db": -3.0},
}

var settings_path: String = SETTINGS_PATH
var _music_volume: float = DEFAULT_MUSIC_VOLUME
var _sfx_volume: float = DEFAULT_SFX_VOLUME
var _bgm_stack: BgmStack = BgmStack.new()
var _players: Array[AudioStreamPlayer] = []
var _active_index: int = 0
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _stream_cache: Dictionary = {}
var _music_tween: Tween = null
var _buses_ready: bool = false
var _players_built: bool = false
var _save_timer: Timer = null
var _save_pending: bool = false
var _audio_started: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()

func _exit_tree() -> void:
	if _save_pending:
		var save_error: int = save_settings()
		if save_error != OK:
			push_warning("[AudioManager] 退出时保存音量设置失败：%s" % error_string(save_error))
	_stop_music_tween()
	for player in _players:
		player.stop()
		player.stream = null
	for player in _sfx_players:
		player.stop()
		player.stream = null
	_stream_cache.clear()
	_bgm_stack.stop_all()
	if _audio_started:
		# 先让混音线程收割已停止的播放器，再释放音频资源，避免退出时 Ogg 残留告警。
		OS.delay_msec(EXIT_MIXER_DRAIN_MS)

func _ensure_ready() -> void:
	# 测试中可能在 _ready 之前直接调用，这里保证总线与播放器已创建。
	if not _buses_ready:
		_ensure_buses()
	if not _players_built:
		_build_players()

func _ensure_buses() -> void:
	for bus_name in [MUSIC_BUS, SFX_BUS]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var index: int = AudioServer.bus_count
			AudioServer.add_bus(index)
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, "Master")
	_buses_ready = true

func _build_players() -> void:
	if _players_built:
		return
	for index in range(2):
		var music_player := AudioStreamPlayer.new()
		music_player.name = "MusicPlayer%d" % index
		music_player.bus = MUSIC_BUS
		music_player.volume_db = SILENCE_DB
		add_child(music_player)
		_players.append(music_player)
	for index in range(SFX_POOL_SIZE):
		var sfx_player := AudioStreamPlayer.new()
		sfx_player.name = "SfxPlayer%d" % index
		sfx_player.bus = SFX_BUS
		add_child(sfx_player)
		_sfx_players.append(sfx_player)
	_save_timer = Timer.new()
	_save_timer.name = "SaveTimer"
	_save_timer.one_shot = true
	_save_timer.wait_time = SETTINGS_SAVE_DEBOUNCE
	_save_timer.timeout.connect(_on_save_timer_timeout)
	add_child(_save_timer)
	_players_built = true

# ---------------------------------------------------------------------------
# 音量设置
# ---------------------------------------------------------------------------

func get_music_volume() -> float:
	return _music_volume

func get_sfx_volume() -> float:
	return _sfx_volume

func set_music_volume(value: float, persist: bool = true) -> void:
	_set_bus_volume(MUSIC_BUS, value, persist)

func set_sfx_volume(value: float, persist: bool = true) -> void:
	_set_bus_volume(SFX_BUS, value, persist)

func _set_bus_volume(bus_name: String, value: float, persist: bool) -> void:
	_ensure_ready()
	var clamped: float = clampf(value, 0.0, 1.0)
	if bus_name == MUSIC_BUS:
		_music_volume = clamped
	else:
		_sfx_volume = clamped
	_apply_bus_volume(bus_name, clamped)
	volumes_changed.emit(_music_volume, _sfx_volume)
	if persist:
		save_settings()

func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index == -1:
		return
	AudioServer.set_bus_mute(index, linear <= 0.0001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.0001)))

func load_settings() -> void:
	_ensure_ready()
	var config := ConfigFile.new()
	var loaded: bool = config.load(settings_path) == OK
	_music_volume = clampf(float(config.get_value("audio", "music_volume", DEFAULT_MUSIC_VOLUME)) if loaded else DEFAULT_MUSIC_VOLUME, 0.0, 1.0)
	_sfx_volume = clampf(float(config.get_value("audio", "sfx_volume", DEFAULT_SFX_VOLUME)) if loaded else DEFAULT_SFX_VOLUME, 0.0, 1.0)
	_apply_bus_volume(MUSIC_BUS, _music_volume)
	_apply_bus_volume(SFX_BUS, _sfx_volume)
	volumes_changed.emit(_music_volume, _sfx_volume)

func save_settings() -> int:
	_save_pending = false
	if _save_timer != null:
		_save_timer.stop()
	var config := ConfigFile.new()
	config.set_value("audio", "music_volume", _music_volume)
	config.set_value("audio", "sfx_volume", _sfx_volume)
	return config.save(settings_path)

## 拖动滑块时合并写盘，停止拖动约 0.4 秒后保存；退出时由 _exit_tree 兜底。
func save_settings_debounced() -> void:
	_ensure_ready()
	_save_pending = true
	_save_timer.start()

func _on_save_timer_timeout() -> void:
	if _save_pending:
		save_settings()

# ---------------------------------------------------------------------------
# 背景音乐
# ---------------------------------------------------------------------------

func get_current_bgm() -> String:
	return _bgm_stack.get_active_track()

func get_current_bgm_stream() -> AudioStream:
	if _players.is_empty():
		return null
	return _players[_active_index].stream

func is_bgm_playing() -> bool:
	if _players.is_empty():
		return false
	return _players[_active_index].playing

func get_bgm_path(track: String) -> String:
	var entry: Dictionary = _track_def(track)
	return str(entry.get("path", ""))

func has_bgm(track: String) -> bool:
	return BGM_TRACKS.has(track)

func has_sfx(sound: String) -> bool:
	return SFX_SOUNDS.has(sound)

func get_sfx_path(sound: String) -> String:
	return str(SFX_SOUNDS[sound].get("path", "")) if SFX_SOUNDS.has(sound) else ""

func _track_def(track: String) -> Dictionary:
	if BGM_TRACKS.has(track):
		return BGM_TRACKS[track]
	return {}

func set_base_bgm(track: String, fade_time: float = FADE_TIME) -> bool:
	_ensure_ready()
	if not BGM_TRACKS.has(track):
		push_warning("[AudioManager] 未知背景音乐：%s" % track)
		return false
	var stream: AudioStream = _load_stream(get_bgm_path(track))
	if stream == null:
		return false
	var before: String = _bgm_stack.get_active_track()
	_bgm_stack.set_base(track)
	var after: String = _bgm_stack.get_active_track()
	if after == before and is_bgm_playing():
		return true
	return _play_active_track(after, fade_time)

func push_bgm(track: String, owner: StringName, fade_time: float = FADE_TIME) -> bool:
	_ensure_ready()
	if not BGM_TRACKS.has(track):
		push_warning("[AudioManager] 未知背景音乐：%s" % track)
		return false
	if owner == &"":
		push_warning("[AudioManager] 叠加背景音乐必须提供 owner")
		return false
	var stream: AudioStream = _load_stream(get_bgm_path(track))
	if stream == null:
		return false
	var before: String = _bgm_stack.get_active_track()
	if not _bgm_stack.push(track, owner):
		return false
	var after: String = _bgm_stack.get_active_track()
	if after == before and is_bgm_playing():
		return true
	return _play_active_track(after, fade_time)

func pop_bgm(owner: StringName, fade_time: float = FADE_TIME) -> bool:
	_ensure_ready()
	if owner == &"":
		return false
	var before: String = _bgm_stack.get_active_track()
	if not _bgm_stack.pop(owner):
		return false
	var after: String = _bgm_stack.get_active_track()
	if after == before:
		return true
	if after == "":
		_fade_out_current(fade_time)
		music_changed.emit("")
		return true
	return _play_active_track(after, fade_time)

func stop_bgm(fade_time: float = FADE_TIME) -> void:
	_ensure_ready()
	_bgm_stack.stop_all()
	_fade_out_current(fade_time)
	music_changed.emit("")

func _play_active_track(track: String, fade_time: float) -> bool:
	var entry: Dictionary = _track_def(track)
	var stream: AudioStream = _load_stream(str(entry.get("path", "")))
	if stream == null:
		return false
	# BGM 一律循环播放，不受资源导入默认值影响。
	stream.set("loop", true)
	_stop_music_tween()
	var old_player: AudioStreamPlayer = _players[_active_index]
	var next_index: int = 1 - _active_index
	_active_index = next_index
	var new_player: AudioStreamPlayer = _players[next_index]
	var target_db: float = float(entry.get("trim_db", 0.0))
	new_player.stream = stream
	new_player.volume_db = SILENCE_DB if fade_time > 0.0 else target_db
	new_player.play()
	_audio_started = true
	if fade_time <= 0.0:
		old_player.stop()
		old_player.volume_db = SILENCE_DB
		old_player.stream = null
	else:
		var tween: Tween = create_tween()
		tween.set_parallel(true)
		tween.tween_property(new_player, "volume_db", target_db, fade_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		if old_player.playing:
			tween.tween_property(old_player, "volume_db", SILENCE_DB, fade_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tween.chain().tween_callback(func() -> void:
			old_player.stop()
			old_player.volume_db = SILENCE_DB
			old_player.stream = null)
		_music_tween = tween
	music_changed.emit(track)
	return true

func _fade_out_current(fade_time: float) -> void:
	_stop_music_tween()
	var other_player: AudioStreamPlayer = _players[1 - _active_index]
	other_player.stop()
	other_player.volume_db = SILENCE_DB
	other_player.stream = null
	var player: AudioStreamPlayer = _players[_active_index]
	if fade_time <= 0.0 or not player.playing:
		player.stop()
		player.volume_db = SILENCE_DB
		player.stream = null
		return
	var tween: Tween = create_tween()
	tween.tween_property(player, "volume_db", SILENCE_DB, fade_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(func() -> void:
		player.stop()
		player.volume_db = SILENCE_DB
		player.stream = null)
	_music_tween = tween

func _stop_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null

# ---------------------------------------------------------------------------
# 音效
# ---------------------------------------------------------------------------

func play_sfx(sound: String, pitch_variation: float = 0.0) -> bool:
	_ensure_ready()
	if not SFX_SOUNDS.has(sound):
		push_warning("[AudioManager] 未知音效：%s" % sound)
		return false
	var entry: Dictionary = SFX_SOUNDS[sound]
	var stream: AudioStream = _load_stream(str(entry.get("path", "")))
	if stream == null:
		return false
	var player: AudioStreamPlayer = _next_sfx_player()
	player.stream = stream
	player.volume_db = float(entry.get("trim_db", 0.0))
	player.pitch_scale = 1.0 + (randf_range(-pitch_variation, pitch_variation) if pitch_variation > 0.0 else 0.0)
	player.play()
	_audio_started = true
	sfx_played.emit(sound)
	return true

func get_playing_sfx_count() -> int:
	var count: int = 0
	for player in _sfx_players:
		if player.playing:
			count += 1
	return count

func stop_all_sfx() -> void:
	for player in _sfx_players:
		player.stop()

func _next_sfx_player() -> AudioStreamPlayer:
	for index in range(_sfx_players.size()):
		var candidate_index: int = (_sfx_cursor + index) % _sfx_players.size()
		if not _sfx_players[candidate_index].playing:
			_sfx_cursor = (candidate_index + 1) % _sfx_players.size()
			return _sfx_players[candidate_index]
	var fallback: AudioStreamPlayer = _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	return fallback

# ---------------------------------------------------------------------------
# 资源加载
# ---------------------------------------------------------------------------

func _load_stream(path: String) -> AudioStream:
	if path == "":
		return null
	if _stream_cache.has(path):
		return _stream_cache[path] as AudioStream
	var resource: Resource = load(path)
	if resource == null or not (resource is AudioStream):
		push_warning("[AudioManager] 无法加载音频：%s" % path)
		_stream_cache[path] = null
		return null
	_stream_cache[path] = resource
	return resource as AudioStream

func get_bgm_tracks() -> Array:
	return BGM_TRACKS.keys()

func get_sfx_names() -> Array:
	return SFX_SOUNDS.keys()
