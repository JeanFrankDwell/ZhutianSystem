extends PanelContainer
## 消息内容来自世界里的请求记录。稍后只收起当前卡片，不替玩家作决定。
@onready var ui := get_parent()
@onready var aid := get_node("../../../InterventionManager")
var title := Label.new()
var body := Label.new()
var actions := HBoxContainer.new()
var choices := HBoxContainer.new()
var _key := ""
var _snoozed := {}
var _owns_pause := false
var _alerted := {}

func _ready() -> void:
	visible = false
	minimum_size_changed.connect(_fit.call_deferred)
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = -224
	offset_right = 224
	offset_bottom = -90
	offset_top = -90
	var column := VBoxContainer.new()
	column.name = "Column"
	add_child(column)
	title.name = "Title"
	title.add_theme_color_override("font_color", Color("ffda81"))
	column.add_child(title)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 14)
	column.add_child(body)
	actions.name = "Actions"
	column.add_child(actions)
	choices.name = "Choices"
	column.add_child(choices)
	get_node("../../../WorldSimulation").world_advanced.connect(func(_id, _days): refresh.call_deferred())
	ui.world_panels.visibility_changed.connect(refresh.call_deferred)
	ui.game_state.game_loaded.connect(_reset)
	ui.game_state.onboarding_changed.connect(refresh.call_deferred)
	ui.system_manager.systems_changed.connect(_refresh_loss)
	ui.world_manager.worlds_changed.connect(_refresh_loss)
	ui.building_manager.building_changed.connect(_refresh_loss)

func _refresh_loss() -> void:
	if "/lost/" in _key:
		_key = ""
		refresh.call_deferred()

func _reset() -> void:
	_owns_pause = false
	_alerted.clear()
	_snoozed.clear()
	_key = ""
	refresh.call_deferred()

func _button(id: String, caption: String, action: Callable) -> void:
	var b := Button.new()
	b.name = id
	b.text = caption
	b.custom_minimum_size.y = 34
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	var row := choices if id in ["Open", "Later", "Life", "Read"] else actions
	row.add_child(b)

func _begin(key: String, heading: String, message: String) -> bool:
	visible = true
	if key == _key:
		return false
	_release_pause()
	_key = key
	title.text = heading
	body.text = message
	for row in [actions, choices]:
		for child in row.get_children():
			row.remove_child(child)
			child.queue_free()
	custom_minimum_size = Vector2(448, 0)
	_fit.call_deferred()
	return true

func _fit() -> void:
	size = Vector2(448, get_combined_minimum_size().y)
	position = Vector2((ui.size.x - size.x) / 2, ui.size.y - size.y - 88)

func _release_pause() -> void:
	if _owns_pause:
		_owns_pause = false
		ui.tick_manager.set_paused(false)

func _later(world: WorldInstance, days: int) -> void:
	_release_pause()
	_snoozed[_key] = world.world_time + days
	_key = ""
	refresh()

func refresh() -> void:
	if not is_node_ready():
		return
	if ui.world_panels.visible and ui.world_panels.get_current_panel() != "world_view":
		_release_pause()
		visible = false
		return
	for world: WorldInstance in ui.world_manager.get_connected_worlds():
		if aid.world_session_controller.is_in_world() and aid.world_session_controller.current_world_id != world.world_id:
			continue
		var host := world.focus_host()
		if host == null:
			continue
		if not host.alive:
			var key := world.world_id + "/lost/" + host.character_id
			if int(_snoozed.get(key, -1)) > world.world_time:
				continue
			var vacant := ""
			for other: WorldInstance in ui.world_manager.get_connected_worlds():
				if ui.system_manager.world_deploy_notice(other, "已绑定") == "" and not ui.system_manager.host_pool(other).is_empty():
					vacant = other.world_id
					break
			var full: bool = ui.world_manager.get_connected_count() >= ui.building_manager.get_world_capacity()
			var message := "%s · %s，享年 %d 岁。系统失联，生平已保留。请在其他世界重新结缘。" % [world.name, host.death_cause, host.age]
			if full and vacant.is_empty():
				message += "连接已满，先升级投射门。"
			var relief: bool = ui.game_state.can_receive_furnace_relief(world)
			if relief:
				message += "首次失联，可补足建炉所缺信仰。"
			if _begin(key, "命灯已灭 · " + host.name, message):
				if relief:
					_button("Rebuild", "补足建炉", _rebuild.bind(world.world_id))
				_button("Life", "回顾一生", ui.world_panels.open_character_profile.bind(world.world_id, host.character_id))
				if ui.system_manager.get_idle_researched_systems().is_empty():
					_button("Research", "研发系统", ui.world_panels.open_lab)
				if vacant != "":
					_button("Deploy", "重新投放", ui.world_panels.open_host_select.bind(vacant))
				elif full:
					_button("Gate", "投射门", _select_gate)
				else:
					_button("Explore", "寻找新界", ui.world_panels.open_observatory)
				_button("Read", "收起", _later.bind(world, 999999))
			return
		for i in range(world.host_requests.size() - 1, -1, -1):
			var req = world.host_requests[i]
			if not req is Dictionary or req.get("host_id") != host.character_id or not req.has("request_id"):
				continue
			var key := "%s/%s/%s" % [world.world_id, req.request_id, req.get("status", "")]
			if int(_snoozed.get(key, -1)) > world.world_time:
				continue
			if req.get("status") == "open":
				var gift: Dictionary = aid.get_gift_item_def(str(req.get("item_id", "")))
				var cost := " · 赠物需 %d 信仰" % int(gift.faith_cost) if not gift.is_empty() else ""
				if _begin(key, "%s来信 · %s%s" % [host.name, world.name, cost], req.text):
					if req.get("urgent", false) and not _alerted.has(key) and not ui.tick_manager.is_paused():
						_alerted[key] = true
						_owns_pause = true
						ui.tick_manager.set_paused(true)
						title.text = "急报 · " + title.text
					if not gift.is_empty():
						var suggestion := "劝和" if req.request_type == "rival" else ("劝休养" if req.request_type in ["breakthrough", "injury"] else "劝修炼")
						if req.request_type == "journey":
							_button("ExploreNow", "鼓励探索", _respond.bind(world.world_id, req.request_id, "explore"))
						_button("Fund", "%s · %d" % [str(gift.name).get_slice("（", 0), gift.faith_cost], _respond.bind(world.world_id, req.request_id, "gift"))
						_button("Advice", suggestion, _respond.bind(world.world_id, req.request_id, "advice"))
						_button("Leave", "自行解决", _respond.bind(world.world_id, req.request_id, "leave"))
					_button("Open", "展开通讯", _open.bind(world.world_id, host.character_id))
					_button("Later", "稍后", _later.bind(world, 5))
				return
			if req.has("outcome_day") and world.world_time - int(req.outcome_day) < 6:
				if _begin(key, "宿主近况 · " + world.name, req.outcome):
					_button("Read", "知道了", _later.bind(world, 6))
				return
	_release_pause()
	visible = false
	_key = ""

func _respond(world_id: String, request_id: String, choice: String) -> void:
	var temporary: bool = not aid.world_session_controller.is_in_world()
	if temporary and not ui.game_state.request_enter_world(world_id):
		return
	var result: Dictionary
	if choice == "explore":
		result = aid.encourage_exploration(world_id, request_id)
	elif choice == "advice":
		result = aid.advise_request(world_id, request_id)
	else:
		result = aid.respond_host_request(world_id, request_id, choice == "gift")
	if result.ok:
		_release_pause()
	if temporary:
		ui.game_state.request_return_to_main_world()
	if result.ok:
		var feedback := str(result.get("reply", result.get("request", {}).get("response", "")))
		ui._toast(feedback)
	else:
		ui._toast(str(result.reason), true)
	refresh.call_deferred()

func _rebuild(world_id: String) -> void:
	if ui.game_state.request_furnace_relief(world_id):
		_snoozed[_key] = ui.world_manager.get_connected_world(world_id).world_time + 5
		_key = ""
		refresh()
		ui._on_onboarding_primary_action("return_build")

func _select_gate() -> void:
	ui.world_panels._close_all()
	var gate: BuildingInstance = ui.building_manager.get_instance_by_building_id("projection_gate")
	if gate != null:
		ui.controller.select_instance(gate.instance_id)
		ui.camera.focus_on(GridUtils.get_footprint_center(gate.grid_position, gate.size))

func _open(world_id: String, host_id: String) -> void:
	_release_pause()
	if ui.game_state.request_enter_world(world_id):
		ui.world_panels.open_system_communication(world_id, host_id)
		visible = false
