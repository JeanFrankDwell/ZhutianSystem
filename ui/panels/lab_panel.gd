extends WorldPageView
class_name LabPageView
## 系统研究院：固定研发选择与操作入口，列表按系统 ID 刷新。

var _presenter: RefCounted
var _type_ids: Array[String] = []
var _selected_type_id: String = ""
var _recycle_pending: String = ""

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/system_presenter.gd").new(
			panel_host.building_manager, panel_host.system_manager,
			panel_host.world_manager, panel_host.game_state
		)
		%ResearchTypeSelect.item_selected.connect(_on_type_selected)
		%ResearchButton.pressed.connect(_on_start_research)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.lab_view()
	%LabSummary.text = str(data.get("summary", ""))
	%LabDetail.text = str(data.get("detail", ""))
	%LabCombo.text = str(data.get("combo", ""))
	%LabCombo.visible = str(data.get("combo", "")) != ""
	%LabTitle.visible = bool(data.get("has_building", false))
	%ResearchRow.visible = bool(data.get("has_building", false))
	%AffixHeader.visible = bool(data.get("has_building", false))
	%AffixList.visible = bool(data.get("has_building", false))
	_bind_types(data.get("definitions", []))
	_update_research_controls(data.get("definitions", []))
	_rebuild_research_list(data.get("definitions", []))
	_rebuild_affixes(data.get("affixes", []))
	_rebuild_owned(data.get("owned", []))

func _bind_types(definitions: Array) -> void:
	var picker: OptionButton = %ResearchTypeSelect
	var selected_id: String = _selected_type_id
	picker.clear()
	_type_ids.clear()
	for raw in definitions:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		_type_ids.append(str(data.get("id", "")))
		picker.add_item("%s · 消耗 %d 信仰 · %d 枚词条" % [
			str(data.get("name", "")), int(data.get("cost", 0)), int(data.get("affix_count", 0)),
		])
	if _type_ids.is_empty():
		_selected_type_id = ""
		return
	var selected_index: int = _type_ids.find(selected_id)
	if selected_index < 0:
		selected_index = 0
	_selected_type_id = _type_ids[selected_index]
	picker.select(selected_index)

func _update_research_controls(definitions: Array) -> void:
	var button: Button = %ResearchButton
	var selected: Dictionary = {}
	for raw in definitions:
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("id", "")) == _selected_type_id:
			selected = raw
			break
	if selected.is_empty():
		button.text = "请选择系统"
		button.disabled = true
		%ResearchBlock.text = ""
		return
	var progress: Dictionary = selected.get("progress", {})
	if not progress.is_empty():
		button.text = "研发中…"
		button.disabled = true
		%ResearchBlock.text = "研发中：%s ｜ 剩余 %d / %d 时辰（%d%%）" % [
			str(selected.get("name", "")), int(progress.get("remaining", 0)), int(progress.get("total", 0)),
			int(round(float(progress.get("percent", 0.0)) * 100.0)),
		]
		return
	button.text = "开始研发（%d 信仰）" % int(selected.get("cost", 0))
	var reason: String = str(selected.get("block_reason", ""))
	button.disabled = reason != ""
	%ResearchBlock.text = "" if reason == "" else "暂时无法研发：%s" % reason

func _rebuild_research_list(definitions: Array) -> void:
	var list: VBoxContainer = %ResearchList
	_clear_children(list)
	for raw in definitions:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var children: Array = [
			ui_label(str(data.get("name", "")), 16, Color(0.98, 0.88, 0.60), false),
			ui_label(str(data.get("description", "")), 13, Color(0.86, 0.88, 0.86)),
			ui_label(str(data.get("time_line", "")), 13, Color(0.78, 0.88, 0.94)),
			ui_label(str(data.get("affix_line", "")), 13, Color(0.82, 0.88, 0.86)),
		]
		var progress: Dictionary = data.get("progress", {})
		if not progress.is_empty():
			var bar := ProgressBar.new()
			bar.custom_minimum_size = Vector2(0, 18)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.max_value = 1.0
			bar.value = float(progress.get("percent", 0.0))
			bar.show_percentage = false
			children.append(bar)
		list.add_child(ui_card(children))

func _rebuild_affixes(affixes: Array) -> void:
	var list: VBoxContainer = %AffixList
	_clear_children(list)
	for raw in affixes:
		if typeof(raw) == TYPE_DICTIONARY:
			list.add_child(ui_label("◆ %s：%s" % [str(raw.get("name", "")), str(raw.get("description", ""))], 13, Color(0.86, 0.88, 0.84)))

func _rebuild_owned(owned: Array) -> void:
	var list: VBoxContainer = %OwnedList
	_clear_children(list)
	if owned.is_empty():
		list.add_child(ui_label("尚未研发任何系统。", 13, Color(0.74, 0.78, 0.82)))
		return
	for raw in owned:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var system_id: String = str(data.get("id", ""))
		var card: PanelContainer = ui_card([
			ui_label(str(data.get("title", "")), 14, Color(0.96, 0.88, 0.68)),
			ui_label(str(data.get("status", "")), 13),
		], 8)
		list.add_child(card)
		var refund: int = int(data.get("refund", 0))
		if refund <= 0:
			continue
		var caption: String = "确认拆解并回收" if _recycle_pending == system_id else "回收 · 返还 %d 信仰" % refund
		list.add_child(ui_button(caption, _on_recycle_pressed.bind(system_id), 200, 32))
		if _recycle_pending == system_id:
			list.add_child(ui_button("取消回收", _on_cancel_recycle_pressed, 140, 32))

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _on_type_selected(index: int) -> void:
	if index >= 0 and index < _type_ids.size():
		_selected_type_id = _type_ids[index]
		_update_research_controls(_presenter.lab_view().get("definitions", []))

func _on_start_research() -> void:
	var result: Dictionary = _presenter.start_research(_selected_type_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_recycle_pressed(system_id: String) -> void:
	if _recycle_pending == system_id:
		var result: Dictionary = _presenter.recycle(system_id)
		_recycle_pending = ""
		panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	else:
		_recycle_pending = system_id
	refresh_live_data()

func _on_cancel_recycle_pressed() -> void:
	_recycle_pending = ""
	refresh_live_data()
