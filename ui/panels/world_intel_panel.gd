extends WorldPageView
class_name WorldIntelPageView
## 世界情报：基础公开信息固定显示，深层模块仅在解锁后由 Presenter 提供。

var _presenter: RefCounted

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/world_intel_presenter.gd").new(panel_host.world_manager)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.intel_view(panel_host._view_world_id)
	var valid: bool = bool(data.get("valid", false))
	%EmptyLabel.visible = not valid
	%Report.visible = valid
	if not valid:
		return
	%IntelTitle.text = str(data.get("title", ""))
	%CultivationLine.text = str(data.get("cultivation_line", ""))
	%PublicLine.text = str(data.get("public_line", ""))
	var anomaly_lines: Array = data.get("anomaly_lines", [])
	%AnomalySection.visible = not anomaly_lines.is_empty()
	%AnomalyBody.text = "；".join(anomaly_lines)
	var locked: bool = bool(data.get("locked", true))
	%LockedCard.visible = locked
	%DeepHeader.visible = not locked
	%DeepList.visible = not locked
	%DeepFootnote.visible = not locked
	_rebuild_sections(data.get("sections", []))

func _rebuild_sections(sections: Array) -> void:
	var list: VBoxContainer = %DeepList
	_clear_children(list)
	for raw in sections:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		if str(data.get("title", "")).begins_with("圣天眼深层情报"):
			continue
		list.add_child(ui_section(str(data.get("title", ""))))
		list.add_child(ui_card([
			ui_label(str(data.get("body", "")), 13, data.get("color", Color(0.88, 0.90, 0.84))),
		], 8))

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
