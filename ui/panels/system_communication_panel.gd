class_name SystemCommunicationPanel
extends VBoxContainer
## 系统通讯面板：固定宿主与操作表单，后台刷新只更新状态和记录，不清空输入草稿。

const CommunicationPresenter := preload("res://ui/presenters/communication_presenter.gd")
const AIPresence := preload("res://scripts/world/ai_presence.gd")

var sp: Control
var world_id: String = ""
var host_id: String = ""
var last_result_text: String = ""

var _presenter: RefCounted
var _conversation_select: OptionButton
var _chat_input: LineEdit
var _updates: VBoxContainer
var _system_info: Label
var _location_info: Label
var _warning_label: Label
var _no_host_label: Label
var _last_result_label: Label
var _send_button: Button
var _advice_buttons: Array[Button] = []
var _gift_buttons: Array[Button] = []

@onready var _form: VBoxContainer = %Form

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_conversation_select = %ConversationSelect
	_chat_input = %ChatInput
	_send_button = %SendButton
	_updates = %Updates
	_system_info = %SystemInfo
	_location_info = %LocationInfo
	_warning_label = %WarningLabel
	_no_host_label = %NoHostLabel
	_last_result_label = %LastResultLabel
	(%HostCard as PanelContainer).add_theme_stylebox_override("panel", PixelTheme.card_box(8))
	_conversation_select.item_selected.connect(_on_host_selected)
	_send_button.pressed.connect(_send_chat)
	_chat_input.text_submitted.connect(func(_text: String) -> void: _send_chat())
	%TrainHost.pressed.connect(func(): sp.get_parent().get_node("DivineHelp").open_training(sp.world_manager.get_connected_world(world_id)))
	(%QuestEditorButton as Button).pressed.connect(func() -> void: sp.open_quest_editor(world_id, host_id))
	(%ProfileButton as Button).pressed.connect(func() -> void: sp.open_character_profile(world_id, host_id))
	(%AISettingsButton as Button).pressed.connect(func() -> void: sp.open_ai_settings())

func setup(panel_host: Control) -> void:
	sp = panel_host
	var interventions: Node = sp.get_node_or_null("../../../InterventionManager")
	_presenter = CommunicationPresenter.new(
		sp.world_manager, sp.quest_manager, sp.system_manager, interventions, sp.game_state
	)

func refresh(wid: String = "", hid: String = "") -> void:
	var previous_host_id: String = host_id
	if wid != "":
		world_id = wid
	if hid != "":
		host_id = hid
	if _presenter == null:
		return
	var fallback: WorldInstance = sp.session.get_current_world() if sp.session != null else null
	var world: WorldInstance = _presenter.resolve_world(world_id, fallback)
	if world == null:
		sp._title_label.text = "系统通讯"
		sp._subtitle_label.text = "与宿主沟通、给出建议或了解近况。"
		_show_unavailable("没有可通讯的已连接世界。", Color(0.96, 0.60, 0.52))
		return
	world_id = world.world_id
	sp._title_label.text = "系统通讯 · %s" % world.name
	var hosts: Array[CharacterInstance] = _presenter.eligible_hosts(world)
	var host: CharacterInstance = _presenter.resolve_host(world, hosts, host_id)
	if host == null:
		_show_unavailable("该世界尚未绑定任何宿主，请先投放系统。", Color(0.92, 0.80, 0.62))
		return
	if previous_host_id != "" and previous_host_id != host.character_id:
		_chat_input.text = ""
		last_result_text = ""
	host_id = host.character_id
	_no_host_label.visible = false
	_form.visible = true
	_bind_host_select(hosts, host_id)
	_bind_portrait(world, host)
	_build_actions_once()
	refresh_live_data()

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if world == null or host == null or host.system_id == "":
		refresh(world_id, host_id)
		return
	var block: String = _presenter.block_reason(world_id)
	sp._subtitle_label.text = _presenter.subtitle(block)
	_warning_label.visible = block != ""
	_warning_label.text = block
	_system_info.text = _presenter.system_text(host)
	_location_info.text = _presenter.location_text(world, host)
	_last_result_label.visible = last_result_text != ""
	_last_result_label.text = "最近操作：%s" % last_result_text if last_result_text != "" else ""
	for button in _advice_buttons:
		button.disabled = block != ""
	for button in _gift_buttons:
		button.disabled = block != ""
	_render_updates(world, host)

func _show_unavailable(message: String, color: Color) -> void:
	_form.visible = false
	_warning_label.visible = false
	_no_host_label.visible = true
	_no_host_label.text = message
	_no_host_label.add_theme_color_override("font_color", color)

func _bind_host_select(hosts: Array[CharacterInstance], selected_id: String) -> void:
	_conversation_select.clear()
	var selected: int = 0
	for index in range(hosts.size()):
		var candidate: CharacterInstance = hosts[index]
		_conversation_select.add_item(
			"%s（信任 %d%s）" % [candidate.name, candidate.system_trust, "，已故" if not candidate.alive else ""], index
		)
		_conversation_select.set_item_metadata(index, candidate.character_id)
		if candidate.character_id == selected_id:
			selected = index
	if _conversation_select.item_count > 0:
		_conversation_select.select(selected)

func _bind_portrait(world: WorldInstance, host: CharacterInstance) -> void:
	var slot: Control = %PortraitSlot
	if slot.has_meta("portrait") and str(slot.get_meta("portrait_host")) == host.character_id:
		var current = slot.get_meta("portrait")
		if is_instance_valid(current) and current.get_parent() == slot:
			return
	for child in slot.get_children():
		slot.remove_child(child)
		child.queue_free()
	var portrait: Control = PortraitView.create_for_character(host, world, Vector2(84, 98))
	slot.add_child(portrait)
	slot.set_meta("portrait", portrait)
	slot.set_meta("portrait_host", host.character_id)

func _build_actions_once() -> void:
	if not _advice_buttons.is_empty() or not _gift_buttons.is_empty():
		return
	var advice_row: HBoxContainer = %AdviceRow
	for advice in _presenter.advice_types():
		var button := Button.new()
		button.text = str(advice["label"])
		button.custom_minimum_size = Vector2(110, 30)
		button.pressed.connect(_on_advice_pressed.bind(str(advice["id"])))
		advice_row.add_child(button)
		_advice_buttons.append(button)
	var gift_row: HBoxContainer = %GiftRow
	for gift in _presenter.gift_items():
		var button := Button.new()
		var item_id: String = str(gift.get("item_id", ""))
		button.text = "赐予%s（%d信仰）" % [str(gift.get("name", item_id)), int(gift.get("faith_cost", 0))]
		button.custom_minimum_size = Vector2(150, 30)
		button.pressed.connect(_on_gift_pressed.bind(item_id, str(gift.get("name", item_id))))
		gift_row.add_child(button)
		_gift_buttons.append(button)

func _on_host_selected(index: int) -> void:
	if index < 0 or index >= _conversation_select.item_count:
		return
	refresh(world_id, str(_conversation_select.get_item_metadata(index)))

func _send_chat() -> void:
	if _presenter == null or _chat_input.text.strip_edges() == "":
		return
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if world == null or host == null:
		return
	var draft: String = _chat_input.text
	var result: Dictionary = _presenter.intervention.talk_to_host(world.world_id, host.character_id, draft)
	if bool(result.get("ok", false)):
		last_result_text = "对话：%s" % str(result.get("reply", ""))
		_chat_input.text = ""
	else:
		last_result_text = "对话：%s" % str(result.get("reason", "失败"))
	refresh_live_data()

func _on_advice_pressed(advice_id: String) -> void:
	var result: Dictionary = _presenter.intervention.give_advice(world_id, host_id, advice_id)
	last_result_text = "建议：%s" % (
		str(result.get("reply", "")) if bool(result.get("ok", false)) else str(result.get("reason", "失败"))
	)
	refresh_live_data()

func _on_gift_pressed(item_id: String, display_name: String) -> void:
	var result: Dictionary = _presenter.intervention.gift_item(world_id, host_id, item_id)
	last_result_text = "赐予%s：%s" % [
		display_name,
		("成功，宿主库存 %d，由宿主自主使用" % int(result.get("host_item_count", 0))) if bool(result.get("ok", false)) else str(result.get("reason", "失败")),
	]
	refresh_live_data()

func _render_updates(world: WorldInstance, host: CharacterInstance) -> void:
	for child in _updates.get_children():
		_updates.remove_child(child)
		child.queue_free()
	var block: String = _presenter.block_reason(world_id)
	var pending_order: Dictionary = AIPresence.get_pending_order(world, host.character_id)
	if not pending_order.is_empty():
		var order_id := str(pending_order.get("order", ""))
		var order_label: String = _presenter.order_label(order_id)
		_updates.add_child(_section("宿主的请求"))
		_updates.add_child(_label("[第 %d 天] 宿主想听你的：「%s」—— 准许后他会真的照做。" % [int(pending_order.get("day", 0)), order_label], 12, Color(0.94, 0.88, 0.72)))
		var order_row := HBoxContainer.new()
		order_row.add_theme_constant_override("separation", 8)
		var allow := _action_button("准许", 84, 28)
		allow.disabled = block != ""
		allow.pressed.connect(_confirm_order.bind(true))
		order_row.add_child(allow)
		var deny := _action_button("不必", 84, 28)
		deny.disabled = block != ""
		deny.pressed.connect(_confirm_order.bind(false))
		order_row.add_child(deny)
		_updates.add_child(order_row)
	_updates.add_child(_section("宿主请求"))
	var requests: Array[Dictionary] = _presenter.open_requests(world, host.character_id)
	if requests.is_empty():
		_updates.add_child(_label("暂无待处理宿主请求。", 12, Color(0.76, 0.80, 0.84)))
	else:
		for request in requests:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var request_id: String = str(request.get("request_id", ""))
			var text: Label = _label(
				"[第 %d 天] %s" % [int(request.get("day", 0)), str(request.get("text", ""))],
				12, Color(0.94, 0.88, 0.72)
			)
			text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(text)
			var accept := _action_button("回应并同意", 110, 28)
			if request.has("item_id"):
				var gift: Dictionary = _presenter.intervention.get_gift_item_def(request.item_id)
				accept.text = "赐予 · %d 信仰" % int(gift.get("faith_cost", 0))
				var suggestion := "劝和" if request.request_type == "rival" else ("劝休养" if request.request_type in ["breakthrough", "injury"] else "劝修炼")
				var advice := _action_button(suggestion, 76, 28)
				advice.disabled = block != ""
				advice.pressed.connect(_advise_request.bind(request_id))
				row.add_child(advice)
			accept.disabled = block != ""
			accept.pressed.connect(_respond_request.bind(request_id, true))
			row.add_child(accept)
			var decline := _action_button("婉拒", 70, 28)
			decline.disabled = block != ""
			decline.pressed.connect(_respond_request.bind(request_id, false))
			row.add_child(decline)
			_updates.add_child(row)
	_updates.add_child(_section("通讯记录（最新在前）"))
	var records: Array[Dictionary] = _presenter.recent_records(world, host.character_id)
	if records.is_empty():
		_updates.add_child(_label("暂无通讯记录。", 12, Color(0.76, 0.80, 0.84)))
		return
	for record in records:
		var speaker: String = str(record.get("speaker", ""))
		var who: String = "玩家" if speaker == "player" else ("系统" if speaker == "system" else ("宿主" if speaker == "host" else "来信"))
		var kind: String = "宿主心声" if bool(record.get("ai_generated", false)) else "传讯"
		var color: Color = Color(0.74, 0.88, 0.95) if speaker == "system" else (
			Color(1.0, 0.88, 0.62) if speaker == "host" else Color(0.82, 0.94, 0.82)
		)
		var content: String = world.display_text(str(record.get("text", ""))) if speaker != "player" else str(record.get("text", ""))
		_updates.add_child(_label(
			"[第 %d 天][%s·%s] %s" % [maxi(1, int(record.get("day", 0))), who, kind, content],
			12, color
		))

func _confirm_order(accept: bool) -> void:
	var result: Dictionary = _presenter.intervention.confirm_order(world_id, host_id, accept)
	if bool(result.get("ok", false)):
		last_result_text = "意旨：" + (("已准许「%s」" % str(result.get("label", ""))) if accept else ("已婉拒「%s」" % str(result.get("label", ""))))
	else:
		last_result_text = "意旨：%s" % str(result.get("reason", "失败"))
	refresh_live_data()

func _advise_request(request_id: String) -> void:
	var result: Dictionary = _presenter.intervention.advise_request(world_id, request_id)
	last_result_text = str(result.get("reply", result.get("reason", "")))
	refresh_live_data()

func _respond_request(request_id: String, accept: bool) -> void:
	var result: Dictionary = _presenter.intervention.respond_host_request(
		world_id, request_id, accept, "已同意。" if accept else "眼下不便回应。"
	)
	last_result_text = "回应请求：%s" % (
		str(result.request.response) if bool(result.get("ok", false)) else str(result.get("reason", "失败"))
	)
	refresh_live_data()

func _section(text: String) -> Label:
	var label: Label = _label(text, 16, Color(0.96, 0.82, 0.46))
	label.custom_minimum_size = Vector2(0, 26)
	return label

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _action_button(text: String, width: float, height: float) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(width, height)
	return button
