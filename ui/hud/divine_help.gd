extends ColorRect

@onready var ui := get_parent()
@onready var aid := get_node("../../../InterventionManager")
@onready var combat := get_node("../../../CombatManager")
@onready var clock := get_node("../../../TickManager")
var column := VBoxContainer.new()
var training := Button.new()
var advance := Button.new()
var pending := ""
var resume := false

func _ready() -> void:
	hide()
	color = Color("081018bb")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", PixelTheme.panel_box())
	center.add_child(card)
	column.custom_minimum_size.x = 490
	column.add_theme_constant_override("separation", 10)
	card.add_child(column)
	var row := ui.top_bar.pause_button.get_parent() as HBoxContainer
	for btn in [training, advance]:
		row.add_child(btn)
		row.move_child(btn, ui.top_bar.pause_button.get_index())
		btn.custom_minimum_size.y = 32
	training.text = "培养宿主"
	training.pressed.connect(open_training)
	advance.text = "下一事件"
	advance.pressed.connect(_advance)
	clock.advance_stopped.connect(func(reason):
		advance.text = "下一事件"
		ui._toast(reason))
	clock.tick.connect(refresh.call_deferred)
	ui.game_state.game_loaded.connect(_reset)
	ui.system_manager.systems_changed.connect(refresh.call_deferred)
	combat.ask_before_danger = DisplayServer.get_name() != "headless"
	get_node("../../../WorldSimulation").world_advanced.connect(func(_id, _days): refresh.call_deferred())
	refresh.call_deferred()

func _reset() -> void:
	hide()
	resume = false
	pending = ""
	refresh.call_deferred()

func _advance(goal: int = 0) -> void:
	if visible:
		_close()
	if clock.advancing:
		clock.stop_advance()
	elif clock.start_advance(goal):
		advance.text = "停止推进"

func refresh() -> void:
	var count := 0
	var available := 0
	var urgent: WorldInstance
	for w: WorldInstance in ui.world_manager.get_connected_worlds():
		var p: Dictionary = w.world_flags.get("danger", {})
		if not p.is_empty() and (urgent == null or p.has("finished")):
			urgent = w
		var h := w.focus_host()
		if h != null and h.alive:
			count += 1
			if not aid.training_options(w, h).is_empty():
				available += 1
	training.visible = count > 0
	training.text = "培养宿主" if available == 0 else "可培养 · %d" % available
	advance.visible = not ui.game_state.is_onboarding_active()
	if urgent != null:
		var p: Dictionary = urgent.world_flags.danger
		var key := str(p.id) + str(p.has("finished"))
		if key != pending:
			pending = key
			_show_danger(urgent, p)
	elif pending != "":
		_close()

func _begin(heading: String, detail: String) -> void:
	if not visible and pending == "":
		resume = not clock.is_paused()
		clock.set_paused(true)
	if pending != "":
		clock.stop_advance("宿主遇险")
	show()
	move_to_front()
	for node in column.get_children():
		column.remove_child(node)
		node.queue_free()
	_line(heading, true)
	_line(detail)
	_line("可用信仰  %d" % ui.game_state.faith, true)

func _line(value: String, highlight := false) -> void:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 18 if highlight else 15)
	label.add_theme_color_override("font_color", Color("ffda81") if highlight else Color("cee0e1"))
	column.add_child(label)

func _grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 7)
	column.add_child(grid)
	return grid

func _button(parent: Control, key: String, label: String, action: Callable, cost := 0) -> void:
	var b := Button.new()
	b.name = key
	b.text = label + ("  ·  %d 信仰" % cost if cost > 0 else "")
	b.disabled = cost > ui.game_state.faith
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 36
	b.pressed.connect(action)
	parent.add_child(b)

func _close() -> void:
	hide()
	pending = ""
	if resume:
		clock.set_paused(false)
	resume = false

func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed:
		if get_viewport().gui_get_focus_owner() is LineEdit and not event.is_action_pressed("ui_cancel"):
			return
		if event.is_action_pressed("ui_cancel") and pending == "":
			_close()
		if not event.keycode in [KEY_TAB, KEY_ENTER, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			get_viewport().set_input_as_handled()

func _show_danger(w: WorldInstance, p: Dictionary) -> void:
	var h := w.get_character(p.hero)
	if h == null:
		return
	if p.has("finished"):
		_begin("生死一线  ·  " + w.name, "%s 力竭倒地，对手已起杀心。出手可保住性命，仍将重伤落败。" % h.name)
		_button(column, "rescue", "救下宿主", _resolve.bind(w, p.id, "rescue"), combat.rescue_price(h))
		_button(column, "accept", "不出手，宿主将身亡", _resolve.bind(w, p.id, "accept"))
		return
	_begin("死战将至  ·  " + w.name, "%s 即将陷入死战，当前健康 %d。只能出手一次，增益仅限本场。" % [h.name, h.health])
	var grid := _grid()
	for key in CombatManager.AIDS:
		if key == "heal" and h.health >= 100:
			continue
		var option: Array = CombatManager.AIDS[key]
		_button(grid, key, option[0], _resolve.bind(w, p.id, key), option[1])

func _resolve(w: WorldInstance, id: String, key: String) -> void:
	var result: Dictionary = combat.resolve_danger(w, id, key)
	if not result.ok:
		ui._toast(result.reason, true)
	elif result.has("text"):
		ui._toast(result.text)
	refresh()

func open_training(world: WorldInstance = null) -> void:
	if pending != "":
		return
	var worlds: Array = []
	for w: WorldInstance in ui.world_manager.get_connected_worlds():
		if aid.world_session_controller.is_in_world() and aid.world_session_controller.current_world_id != w.world_id:
			continue
		var h := w.focus_host()
		if h != null and h.alive:
			worlds.append(w)
	if worlds.is_empty():
		return
	if world == null:
		world = worlds[0]
	var host := world.focus_host()
	if host == null or not host.alive:
		return
	var days := int(world.world_time - host.system_bind_day)
	var options: Dictionary = aid.training_options(world, host)
	var title := "年度" if days % 360 < 30 and days >= 360 else ("季度" if days % 90 < 30 and days >= 90 else "月度")
	_begin("%s培养  ·  %s  /  %s" % [title, world.name, host.name], "绑定 %d 天   健康 %d   修为 %d   战力 %d\n每 30 天任选一项，季度和年度效果增强。未用次数不累积。" % [days, host.health, host.cultivation_progress, CombatPowerCalculator.get_total(host)])
	if host.realm >= world.get_realm_limit():
		var required: int = ui.world_manager.get_world_definition(world).get_realm_required_progress(host.realm)
		_line("境界已圆满，可前往飞升台接引。" if host.ascension_eligible else "本界最高境界，距圆满还差 %d 修为。" % maxi(0, required - host.cultivation_progress))
	if worlds.size() > 1:
		_button(column, "next", "切换宿主", open_training.bind(worlds[(worlds.find(world) + 1) % worlds.size()]))
	if not options.is_empty():
		var grid := _grid()
		for key in options:
			var opt: Dictionary = options[key]
			_button(grid, key, opt.label, _train.bind(world, host, key), opt.cost)
	else:
		_line("距下次培养还有 %d 天。" % (30 - days % 30))
	_line("委托宿主  ·  预留信仰，宿主可自行决定是否接受")
	var quests := _grid()
	_quest(quests, world, host, "cultivate_times", "闭关修炼 3 次", {"count": 3})
	_quest(quests, world, host, "acquire_item", "寻访灵草", {"item_id": "spirit_herb", "amount": host.get_item_count("spirit_herb") + 1})
	for id in host.relations:
		var friend := world.get_character(id)
		if friend != null and friend.alive and int(host.relations[id].get("affection", 0)) > 10:
			_quest(quests, world, host, "help_character", "援助" + friend.name, {"target_id": id})
			break
	var target: int = 20 if ui.game_state.faith < 20 else (80 if ui.game_state.faith < 80 else ui.game_state.faith + 50)
	for option in options.values():
		if option.cost > ui.game_state.faith:
			target = mini(target, option.cost)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	var amount := SpinBox.new()
	amount.name = "FaithTarget"
	amount.max_value = maxi(9999999, target)
	amount.min_value = ui.game_state.faith + 1
	amount.value = target
	amount.prefix = "信仰"
	amount.custom_minimum_size.x = 172
	actions.add_child(amount)
	_button(actions, "wait", "等到目标", func(): _advance(int(amount.value)))
	_button(actions, "close", "返回", _close)

func _quest(grid: Control, w: WorldInstance, h: CharacterInstance, key: String, label: String, params: Dictionary) -> void:
	var config: Dictionary = ui.quest_manager.get_player_quest_type_def(key)
	_button(grid, key, label, _train.bind(w, h, key, params), config.reserve_faith)

func _train(world: WorldInstance, host: CharacterInstance, key: String, params: Dictionary = {}) -> void:
	var temporary: bool = not aid.world_session_controller.is_in_world()
	if temporary and not ui.game_state.request_enter_world(world.world_id):
		return
	_close()
	var result: Dictionary
	if params.is_empty():
		result = aid.bless_host(world.world_id, host.character_id, key)
	else:
		result = aid.publish_player_quest(world.world_id, host.character_id, key, params)
		if result.ok:
			result.text = result.decision.get("reply", "任务已发布。")
	if temporary:
		ui.game_state.request_return_to_main_world()
	ui._toast(result.text if result.ok else result.reason, not result.ok)
	refresh()
