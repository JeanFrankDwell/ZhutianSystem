class_name TopBarPresenter
extends RefCounted
## 顶部栏显示数据：时间换算与资源文案集中在这里，场景只负责绑定。

const SPEED_OPTIONS: Array[int] = [1, 2]
const COMPACT_THRESHOLD: int = 10000
const COMPACT_SUFFIXES: Array[String] = ["", "K", "M", "B", "T", "P", "E"]

var _game_state: Node = null
var _building_manager: Node = null
var _tick_manager: Node = null
var _hours_per_tick: int = 1
var _hours_per_day: int = 24

func setup(game_state: Node, building_manager: Node, tick_manager: Node,
		hours_per_tick: int = 1, hours_per_day: int = 24) -> void:
	_game_state = game_state
	_building_manager = building_manager
	_tick_manager = tick_manager
	_hours_per_tick = maxi(1, hours_per_tick)
	_hours_per_day = maxi(1, hours_per_day)

func get_view_data() -> Dictionary:
	if _game_state == null or _building_manager == null or _tick_manager == null:
		return {}
	var speed: int = _display_speed()
	return {
		"faith_text": "信仰 %s" % compact_number(int(_game_state.faith)),
		"production_text": "（+%s/时辰）" % compact_number(int(_building_manager.get_total_production())),
		"time_text": get_time_text(),
		"paused": bool(_tick_manager.is_paused()),
		"speed": speed,
		"speed_hint": _speed_hint(),
	}

static func compact_number(value: int) -> String:
	var magnitude: int = absi(value)
	if magnitude < COMPACT_THRESHOLD:
		return str(value)
	var unit_index: int = 0
	var divisor: int = 1
	while unit_index < COMPACT_SUFFIXES.size() - 1 and magnitude >= divisor * 1000:
		divisor *= 1000
		unit_index += 1
	var scaled: float = floor(float(magnitude) / float(divisor) * 10.0) / 10.0
	var number_text: String = "%.1f" % scaled
	if number_text.ends_with(".0"):
		number_text = number_text.trim_suffix(".0")
	var sign_text: String = "-" if value < 0 else ""
	return "%s%s%s" % [sign_text, number_text, COMPACT_SUFFIXES[unit_index]]

func get_time_text() -> String:
	if _tick_manager == null:
		return ""
	var total_hours: int = int(_tick_manager.get_tick_count()) * _hours_per_tick
	var day_index: int = int(floor(float(total_hours) / float(_hours_per_day)))
	var hour: int = total_hours % _hours_per_day
	return "神历 %d 日 %02d:00" % [day_index + 1, hour]

func _speed_hint() -> String:
	var labels: PackedStringArray = []
	for option in SPEED_OPTIONS:
		labels.append("%d×" % option)
	return "点击切换倍速（%s）" % " / ".join(labels)

func _display_speed() -> int:
	if _tick_manager == null:
		return SPEED_OPTIONS[0]
	var speed: int = int(_tick_manager.get_speed())
	if SPEED_OPTIONS.has(speed):
		return speed
	return SPEED_OPTIONS[0]

func toggle_pause() -> void:
	if _tick_manager != null:
		_tick_manager.toggle_paused()

func set_speed(speed: int) -> void:
	if _tick_manager != null:
		_tick_manager.set_speed(speed)

func next_speed() -> int:
	if _tick_manager == null:
		return SPEED_OPTIONS[0]
	var index: int = SPEED_OPTIONS.find(_display_speed())
	if index < 0:
		return SPEED_OPTIONS[0]
	return SPEED_OPTIONS[(index + 1) % SPEED_OPTIONS.size()]

func cycle_speed() -> void:
	if _tick_manager != null:
		set_speed(next_speed())
