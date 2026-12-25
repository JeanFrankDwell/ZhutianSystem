class_name PlayerQuestEditorPanel
extends VBoxContainer
## 玩家任务编辑器：固定表单由场景持有，刷新只更新宿主、参数选项和任务记录。

const QuestEditorPresenter := preload("res://ui/presenters/quest_editor_presenter.gd")

var sp: Control
var world_id: String = ""
var host_id: String = ""
var last_result_text: String = ""

var _presenter: RefCounted
var _host_select: OptionButton
var _host_info: Label
var _quest_list: VBoxContainer
var _type_select: OptionButton
var _title_edit: LineEdit
var _desc_edit: LineEdit
var _deadline_edit: LineEdit
var _region_select: OptionButton
var _item_select: OptionButton
var _amount_edit: LineEdit
var _count_edit: LineEdit
var _char_select: OptionButton
var _affection_edit: LineEdit
var _param_box: VBoxContainer
var _preview_label: Label
var _type_ids: Array[String] = []
var _warning_label: Label
var _no_host_label: Label
var _last_result_label: Label
var _publish_button: Button

@onready var _form: VBoxContainer = %Form

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_host_select = %HostSelect
	_host_info = %HostInfo
	_last_result_label = %LastResultLabel
	_type_select = %TypeSelect
	_title_edit = %TitleEdit
	_desc_edit = %DescriptionEdit
	_deadline_edit = %DeadlineEdit
	_param_box = %ParamBox
	_region_select = %RegionSelect
	_item_select = %ItemSelect
	_amount_edit = %AmountEdit
	_count_edit = %CountEdit
	_char_select = %CharacterSelect
	_affection_edit = %AffectionEdit
	_preview_label = %PreviewLabel
	_publish_button = %PublishButton
	_quest_list = %QuestList
	_warning_label = %WarningLabel
	_no_host_label = %NoHostLabel
	_host_select.item_selected.connect(_on_host_selected)
	_type_select.item_selected.connect(_on_type_changed)
	_publish_button.pressed.connect(_on_publish_pressed)
	(%CommunicationButton as Button).pressed.connect(_open_communication)

func setup(panel_host: Control) -> void:
	sp = panel_host
	var interventions: Node = sp.get_node_or_null("../../../InterventionManager")
	_presenter = QuestEditorPresenter.new(sp.world_manager, sp.quest_manager, interventions, sp.game_state)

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
		sp._title_label.text = "玩家任务编辑器"
		sp._subtitle_label.text = "发布任务会预留信仰奖励，宿主自主决定是否接受。"
		_show_unavailable("没有可用的已连接世界。", Color(0.96, 0.60, 0.52))
		return
	world_id = world.world_id
	sp._title_label.text = "玩家任务编辑器 · %s" % world.name
	sp._subtitle_label.text = "发布任务会预留信仰奖励（不增加信仰收益）；宿主按信任/风险/奖励/性格自主接受或拒绝，拒绝/取消/失败/身故时幂等退回预留。"
	var hosts: Array[CharacterInstance] = _presenter.eligible_hosts(world)
	var host: CharacterInstance = _presenter.resolve_host(world, hosts, host_id)
	if host == null:
		_show_unavailable("该世界尚未绑定宿主，无法发布玩家任务。", Color(0.92, 0.80, 0.62))
		return
	if previous_host_id != "" and previous_host_id != host.character_id:
		_title_edit.text = ""
		_desc_edit.text = ""
		last_result_text = ""
	host_id = host.character_id
	_no_host_label.visible = false
	_form.visible = true
	_bind_host_select(hosts, host_id)
	_bind_types()
	_bind_param_options(world, host)
	_sync_warning()
	_sync_last_result()
	_on_type_changed(_type_select.selected)
	refresh_live_data()

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if world == null or host == null or host.system_id == "":
		refresh(world_id, host_id)
		return
	_host_info.text = _presenter.host_info(host)
	_sync_warning()
	_sync_last_result()
	_render_quests(world, host)

func _show_unavailable(message: String, color: Color) -> void:
	_form.visible = false
	_warning_label.visible = false
	_no_host_label.visible = true
	_no_host_label.text = message
	_no_host_label.add_theme_color_override("font_color", color)

func _sync_warning() -> void:
	var block: String = _presenter.block_reason(world_id)
	_warning_label.visible = block != ""
	_warning_label.text = block
	_publish_button.disabled = block != ""

func _sync_last_result() -> void:
	_last_result_label.visible = last_result_text != ""
	_last_result_label.text = "最近操作：%s" % last_result_text if last_result_text != "" else ""

func _bind_host_select(hosts: Array[CharacterInstance], selected_id: String) -> void:
	var items: Array[Array] = []
	for host in hosts:
		items.append(["%s（信任 %d）" % [host.name, host.system_trust], host.character_id])
	_fill_option(_host_select, items, selected_id)

func _bind_types() -> void:
	if not _type_ids.is_empty():
		return
	var previous: String = _selected_id(_type_select)
	_type_select.clear()
	_type_ids.clear()
	var items: Array[Array] = []
	for option in _presenter.type_options():
		_type_ids.append(str(option["id"]))
		items.append([str(option["label"]), str(option["id"])])
	_fill_option(_type_select, items, previous)

func _bind_param_options(world: WorldInstance, host: CharacterInstance) -> void:
	_fill_option(_region_select, _presenter.region_options(world, host), _selected_id(_region_select))
	_fill_option(_item_select, _presenter.item_options(world), _selected_id(_item_select))
	_fill_option(_char_select, _presenter.character_options(world, host), _selected_id(_char_select))

func _fill_option(option: OptionButton, items: Array[Array], desired_id: String) -> void:
	option.clear()
	var selected: int = 0
	for index in range(items.size()):
		var item: Array = items[index]
		option.add_item(str(item[0]), index)
		option.set_item_metadata(index, str(item[1]))
		if str(item[1]) == desired_id:
			selected = index
	if option.item_count > 0:
		option.select(selected)

func _selected_id(option: OptionButton) -> String:
	if option == null or option.item_count == 0 or option.selected < 0:
		return ""
	return str(option.get_item_metadata(option.selected))

func _on_host_selected(index: int) -> void:
	if index < 0 or index >= _host_select.item_count:
		return
	refresh(world_id, str(_host_select.get_item_metadata(index)))

func _current_type_id() -> String:
	if _type_select == null:
		return ""
	var index: int = _type_select.selected
	if index < 0 or index >= _type_ids.size():
		return ""
	return _type_ids[index]

func _on_type_changed(_index: int) -> void:
	if _presenter == null:
		return
	var type_id: String = _current_type_id()
	var definition: Dictionary = _presenter.type_definition(type_id)
	var completion_type: String = str(definition.get("completion_type", ""))
	for row in _param_box.get_children():
		if row is HBoxContainer and row.has_meta("param_tag"):
			var tag: String = str(row.get_meta("param_tag"))
			var visible_row: bool = false
			match tag:
				"region": visible_row = completion_type == "visited_region"
				"item": visible_row = completion_type == "item_at_least"
				"count": visible_row = completion_type == "action_count"
				"char": visible_row = completion_type in ["helped_character", "affection_at_least"]
				"affection": visible_row = completion_type == "affection_at_least"
			row.visible = visible_row
	_preview_label.text = _presenter.preview_text(type_id)

func _on_publish_pressed() -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if _presenter == null or world == null or host == null:
		return
	var type_id: String = _current_type_id()
	var raw_values: Dictionary = {
		"region_id": _selected_id(_region_select),
		"item_id": _selected_id(_item_select),
		"amount": int(_amount_edit.text) if _amount_edit.text.is_valid_int() else 1,
		"count": int(_count_edit.text) if _count_edit.text.is_valid_int() else 1,
		"target_id": _selected_id(_char_select),
		"min_affection": int(_affection_edit.text) if _affection_edit.text.is_valid_int() else 1,
	}
	var params: Dictionary = _presenter.publish_params(world, host, type_id, raw_values)
	var deadline: int = int(_deadline_edit.text) if _deadline_edit.text.is_valid_int() else -1
	var title: String = _title_edit.text.strip_edges()
	var result: Dictionary = _presenter.intervention.publish_player_quest(
		world.world_id, host_id, type_id, params, title, _desc_edit.text.strip_edges(), deadline, true
	)
	var title_prefix: String = "「%s」" % title if title != "" else ""
	if bool(result.get("ok", false)):
		var decision: Dictionary = result.get("decision", {})
		var accepted: bool = bool(decision.get("accepted", false))
		var quest: Dictionary = result.get("quest", {})
		last_result_text = "%s发布成功（预留 %d 信仰）→ 宿主%s：%s" % [
			title_prefix, int(result.get("reserved_faith", 0)),
			"接受" if accepted else "拒绝", str(decision.get("reason", "")),
		]
		if not accepted:
			last_result_text += "（已退回预留 %d）" % int(quest.get("refunded_faith", 0))
	else:
		last_result_text = "%s发布失败：%s" % [title_prefix, str(result.get("reason", "未知原因"))]
	if sp.get("_quest_editor_result") != null:
		sp._quest_editor_result = last_result_text
	refresh_live_data()

func _open_communication() -> void:
	if sp != null:
		sp.open_system_communication(world_id, host_id)

func _render_quests(world: WorldInstance, host: CharacterInstance) -> void:
	for child in _quest_list.get_children():
		_quest_list.remove_child(child)
		child.queue_free()
	var quests: Array[Dictionary] = _presenter.player_quests(world, host.character_id)
	if quests.is_empty():
		_quest_list.add_child(_label("暂无玩家任务。", 12, Color(0.76, 0.80, 0.84)))
		return
	var block: String = _presenter.block_reason(world_id)
	for index in range(quests.size() - 1, -1, -1):
		var quest: Dictionary = quests[index]
		var quest_id: String = str(quest.get("quest_instance_id", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var info: String = "「%s」[%s] 进度 %d ｜ 预留 %d（%s%s）｜ 宿主：%s" % [
			sp.quest_manager.get_quest_title(quest),
			{"offered": "待接受", "active": "进行中", "completed": "已完成", "rewarded": "已结算", "declined": "已婉拒", "failed": "已失败", "cancelled": "已取消"}.get(quest.get("state"), "已结束"),
			int(quest.get("progress", 0)),
			int(quest.get("reserved_faith", 0)),
			"已退还" if bool(quest.get("reservation_refunded", false)) else "任务奖励",
			("，已退 %d" % int(quest.get("refunded_faith", 0))) if bool(quest.get("reservation_refunded", false)) else "",
			world.get_character(str(quest.get("host_id", ""))).name if world.get_character(str(quest.get("host_id", ""))) != null else "故人",
		]
		var info_label: Label = _label(info, 12, Color(0.88, 0.90, 0.84))
		info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info_label)
		var state: String = str(quest.get("state", ""))
		if state in ["offered", "active", "completed"]:
			var cancel_button := Button.new()
			cancel_button.text = "取消并退回"
			cancel_button.custom_minimum_size = Vector2(110, 28)
			cancel_button.disabled = block != ""
			cancel_button.pressed.connect(_on_cancel_pressed.bind(quest_id))
			row.add_child(cancel_button)
		_quest_list.add_child(row)

func _on_cancel_pressed(quest_id: String) -> void:
	var result: Dictionary = _presenter.intervention.cancel_player_quest(quest_id)
	last_result_text = "取消任务：%s" % (
		("已退回 %d 信仰" % int(result.get("refunded", 0))) if bool(result.get("ok", false)) else str(result.get("reason", "失败"))
	)
	if sp.get("_quest_editor_result") != null:
		sp._quest_editor_result = last_result_text
	refresh_live_data()

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
