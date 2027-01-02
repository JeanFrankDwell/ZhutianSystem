extends Node
## 回合时钟：用物理帧累加时间，按速度倍率推进，每个 tick 发出一次 tick 信号，
## 并记录 tick 计数与剩余时间。支持暂停 / 1x / 2x / 4x 倍速。
## 挂在主场景 Main 下，节点名 TickManager。

signal tick
# 时间速度状态变化时发出（暂停 / 恢复 / 改变倍率）
signal time_speed_changed(speed_multiplier: int, paused: bool)

const SPEED_OPTIONS: Array[int] = [1, 2, 4]
const DEFAULT_TICK_INTERVAL: float = 2.0
const DEFAULT_CONFIG_PATH := "res://data/game_config.json"

@export var game_config_path: String = DEFAULT_CONFIG_PATH

# 每个 tick 的间隔（游戏内秒；由 game_config.json 的 time.seconds_per_tick 配置）
var tick_interval: float = DEFAULT_TICK_INTERVAL
# 已完成的 tick 总数（存档用）
var tick_count: int = 0
var _hours_per_tick: int = 1
var _hours_per_day: int = 24
# 已经累加的“游戏时间”秒数（暂停时不增长；加速时按倍率折算）
var _elapsed: float = 0.0
# 当前倍速（1/2/4），暂停时仍保留倍率记忆
var _speed: int = 1
# 是否暂停
var _paused: bool = false

func _ready() -> void:
	_load_config()

func _load_config() -> void:
	if not FileAccess.file_exists(game_config_path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(game_config_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var time_cfg = parsed.get("time", {})
	if typeof(time_cfg) == TYPE_DICTIONARY:
		tick_interval = maxf(0.1, float(time_cfg.get("seconds_per_tick", DEFAULT_TICK_INTERVAL)))
		_hours_per_tick = maxi(1, int(time_cfg.get("hours_per_tick", 1)))
		_hours_per_day = maxi(1, int(time_cfg.get("hours_per_day", 24)))

func get_day_fraction() -> float:
	var hour := (tick_count * _hours_per_tick) % _hours_per_day
	return fposmod(hour + _elapsed / tick_interval * _hours_per_tick, _hours_per_day) / _hours_per_day

func _physics_process(delta: float) -> void:
	if _paused:
		return
	# 倍速通过放大“游戏时间”流速实现：2x 时一个 tick 只需 1 秒真实时间，4x 时 0.5 秒
	_elapsed += delta * float(_speed)
	# 用 while 而不是 if，避免掉帧时累计误差导致 tick 变慢；每个 tick 只发出一次、只结算一次
	while _elapsed >= tick_interval:
		_elapsed -= tick_interval
		tick_count += 1
		tick.emit()

# ---------------------------------------------------------------------------
# 时间控制
# ---------------------------------------------------------------------------

## 设置倍速（1 / 2 / 4）；speed <= 0 或传 SPEED_PAUSE 时进入暂停。
func set_speed(speed: int) -> void:
	if speed <= 0:
		_paused = true
		time_speed_changed.emit(get_time_speed(), _paused)
		return
	if not SPEED_OPTIONS.has(speed):
		speed = 1
	_paused = false
	_speed = speed
	time_speed_changed.emit(get_time_speed(), _paused)

func set_paused(paused: bool) -> void:
	if _paused == paused:
		return
	_paused = paused
	time_speed_changed.emit(get_time_speed(), _paused)

func toggle_paused() -> void:
	set_paused(not _paused)

func is_paused() -> bool:
	return _paused

## 记忆的倍率（1/2/4，不受暂停影响；存档用）。
func get_speed() -> int:
	return _speed

## 当前有效时间速度：暂停时为 0，否则为倍率。
func get_time_speed() -> int:
	return 0 if _paused else _speed

## 读档用：恢复倍率与暂停状态。
func set_time_state(speed: int, paused: bool) -> void:
	_speed = speed if SPEED_OPTIONS.has(speed) else 1
	_paused = paused
	time_speed_changed.emit(get_time_speed(), _paused)

## 距离下一个 tick 还剩多少“游戏内秒”（存档用）。
func get_remaining_time() -> float:
	return clampf(tick_interval - _elapsed, 0.0, tick_interval)

func get_tick_count() -> int:
	return tick_count

## 读档用：恢复 tick 计数和剩余时间。
func set_tick_state(count: int, remaining: float) -> void:
	tick_count = max(0, count)
	var clamped_remaining: float = clampf(remaining, 0.0, tick_interval)
	_elapsed = clampf(tick_interval - clamped_remaining, 0.0, tick_interval)

## 新游戏：tick 计数、计时与速度状态全部归零。
func reset() -> void:
	tick_count = 0
	_elapsed = 0.0
	_speed = 1
	_paused = false
	time_speed_changed.emit(get_time_speed(), _paused)
