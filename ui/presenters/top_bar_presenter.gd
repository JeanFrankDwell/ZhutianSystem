class_name TopBarPresenter
extends RefCounted
## 顶部栏显示数据：时间换算与资源文案集中在这里，场景只负责绑定。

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
	return {
		"faith_text": "信仰 %d" % int(_game_state.faith),
		"production_text": "每时辰 +%d" % int(_building_manager.get_total_production()),
		"domain_text": "神域 Lv.%d" % int(_building_manager.get_domain_level()),
		"time_text": get_time_text(),
		"paused": bool(_tick_manager.is_paused()),
		"speed": int(_tick_manager.get_speed()),
	}

func get_time_text() -> String:
	if _tick_manager == null:
		return ""
	var total_hours: int = int(_tick_manager.get_tick_count()) * _hours_per_tick
	var day_index: int = int(floor(float(total_hours) / float(_hours_per_day)))
	var hour: int = total_hours % _hours_per_day
	var speed_text: String = "暂停" if bool(_tick_manager.is_paused()) else "%d×速" % int(_tick_manager.get_speed())
	return "神历 %d 日 %02d:00 · %s" % [day_index + 1, hour, speed_text]

func toggle_pause() -> void:
	if _tick_manager != null:
		_tick_manager.toggle_paused()

func set_speed(speed: int) -> void:
	if _tick_manager != null:
		_tick_manager.set_speed(speed)
