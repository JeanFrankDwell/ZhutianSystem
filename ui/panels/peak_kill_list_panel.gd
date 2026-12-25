extends WorldPageView
class_name PeakKillListPageView
## 飞升击杀名单：列出真实最高境界对手，可查看情报、选择手法并发布击杀令。

const METHOD_OPTIONS := [
	["由宿主自行判断", ""],
	["暗杀（风险中等）", "assassinate"],
	["下毒（风险较低）", "poison"],
	["用计（风险中等）", "scheme"],
	["正面对决（必然暴露）", "duel"],
]

var _presenter: RefCounted
var _selected_target_id: String = ""
var _methods_initialized: bool = false
var _order_message: String = ""
var _order_failed: bool = false

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/peak_kill_list_presenter.gd").new(panel_host.world_manager, panel_host.ascension_manager)
	_ensure_methods()
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null or panel_host == null:
		return
	var data: Dictionary = _presenter.view(str(panel_host.get("_view_world_id")), _selected_target_id)
	%SummaryLabel.text = str(data.get("summary", ""))
	%OrderStatus.text = str(data.get("order_status", ""))
	var rows: Array = data.get("rows", []) if typeof(data.get("rows", [])) == TYPE_ARRAY else []
	%EmptyCard.visible = rows.is_empty()
	%RivalList.visible = not rows.is_empty()
	%MethodRow.visible = not rows.is_empty()
	_rebuild_rows(rows)
	var detail: Dictionary = data.get("selected_detail", {}) if typeof(data.get("selected_detail", {})) == TYPE_DICTIONARY else {}
	%DetailCard.visible = not detail.is_empty()
	%DetailHint.visible = not rows.is_empty() and detail.is_empty()
	if not detail.is_empty():
		%DetailTitle.text = "目标情报 · %s" % str(detail.get("name", ""))
		%DetailBody.text = str(detail.get("detail_text", ""))
	if _order_message != "":
		%FeedbackLabel.visible = true
		%FeedbackLabel.text = _order_message
		%FeedbackLabel.add_theme_color_override("font_color", Color(0.96, 0.56, 0.48) if _order_failed else Color(0.92, 0.84, 0.52))
	else:
		%FeedbackLabel.visible = false

func _ensure_methods() -> void:
	if _methods_initialized:
		return
	_methods_initialized = true
	var picker: OptionButton = %MethodSelect
	picker.clear()
	for entry in METHOD_OPTIONS:
		picker.add_item(str(entry[0]))
		picker.set_item_metadata(picker.item_count - 1, str(entry[1]))
	picker.select(0)

func _rebuild_rows(rows: Array) -> void:
	_clear(%RivalList)
	for raw in rows:
		if typeof(raw) == TYPE_DICTIONARY:
			%RivalList.add_child(_build_rival_card(raw))

func _build_rival_card(row: Dictionary) -> PanelContainer:
	var character_id: String = str(row.get("id", ""))
	var designated: bool = bool(row.get("designated", false))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var title_text: String = "%s%s ｜ %s ｜ 战力 %d ｜ 健康 %d/100" % [
		str(row.get("name", "未知修士")), "【已指定】" if designated else "", str(row.get("realm_name", "")),
		int(row.get("power", 0)), int(row.get("health", 0)),
	]
	box.add_child(ui_label(title_text, 14, Color(0.98, 0.88, 0.60) if designated else Color(0.90, 0.92, 0.86)))
	box.add_child(ui_label("势力：%s ｜ 身份：%s ｜ 所在：%s ｜ 与宿主：%s" % [
		str(row.get("faction_name", "")), str(row.get("identity", "")), str(row.get("region_name", "")), str(row.get("relation", "")),
	], 12, Color(0.80, 0.86, 0.88)))
	if designated:
		box.add_child(ui_label("当前令状手法：%s ｜ 发布于第 %d 天" % [str(row.get("method_label", "由宿主自行判断")), maxi(1, int(row.get("issued_day", 1)))], 12, Color(0.96, 0.80, 0.44)))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.add_child(ui_button("查看信息", _on_view_info.bind(character_id), 96, 30))
	var publish: Button = ui_button("重新发布击杀令" if designated else "指定击杀并发布", _on_publish_order.bind(character_id), 150, 30)
	publish.disabled = not bool(row.get("can_designate", true))
	actions.add_child(publish)
	box.add_child(actions)
	return ui_card([box], 8)

func _on_view_info(character_id: String) -> void:
	_selected_target_id = character_id
	_order_message = ""
	_order_failed = false
	refresh_live_data()

func _on_publish_order(target_id: String) -> void:
	if panel_host == null or not panel_host.has_method("publish_peak_hunt_order"):
		return
	var picker: OptionButton = %MethodSelect
	var method: String = ""
	if picker.selected >= 0:
		method = str(picker.get_item_metadata(picker.selected))
	var result: Dictionary = panel_host.publish_peak_hunt_order(str(panel_host.get("_view_world_id")), target_id, method)
	_order_failed = not bool(result.get("ok", false))
	_order_message = str(result.get("message", result.get("reason", "")))
	if not _order_failed:
		_selected_target_id = target_id
	refresh_live_data()

func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
