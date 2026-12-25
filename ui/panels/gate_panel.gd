extends WorldPageView
class_name GatePageView
## 诸天投射门：固定容量摘要、候选提示与已连接世界容器。

var _presenter: RefCounted

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/world_access_presenter.gd").new(
			panel_host.world_manager, panel_host.building_manager,
			panel_host.system_manager, panel_host.game_state
		)
		%GoObservatoryButton.pressed.connect(panel_host.open_observatory)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.gate_view()
	%GateSummary.text = str(data.get("summary", ""))
	%GateRules.text = str(data.get("rules", ""))
	var warning: String = str(data.get("capacity_warning", ""))
	%CapacityWarning.text = warning
	%CapacityWarning.visible = warning != ""
	var connected: Array = data.get("connected", [])
	%ConnectedEmptyBox.visible = connected.is_empty()
	%ConnectedList.visible = not connected.is_empty()
	_rebuild_connected(connected)
	var candidate: Dictionary = data.get("candidate", {})
	%CandidateNotice.visible = not candidate.is_empty()
	%CandidateTitle.text = str(candidate.get("title", ""))
	%CandidateBody.text = str(candidate.get("body", ""))
	_rebuild_idle(data.get("idle", []))

func _rebuild_connected(rows: Array) -> void:
	var list: VBoxContainer = %ConnectedList
	_clear_children(list)
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var children: Array = [
			ui_label(str(data.get("title", "")), 15, Color(0.98, 0.88, 0.60)),
			ui_label(str(data.get("host_line", "")), 13),
		]
		var cultivation: String = str(data.get("cultivation_line", ""))
		if cultivation != "":
			children.append(ui_label(cultivation, 12, Color(0.80, 0.90, 0.86)))
		children.append(ui_label(str(data.get("compass_line", "")), 12, Color(0.72, 0.80, 0.86)))
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 10)
		var world_id: String = str(data.get("world_id", ""))
		var deploy_block: String = str(data.get("deploy_block", ""))
		if deploy_block != "":
			children.append(ui_label(deploy_block, 12, Color(0.74, 0.88, 0.80)))
		else:
			buttons.add_child(ui_button("投放系统", _on_select_host.bind(world_id), 210, 34))
		buttons.add_child(ui_button("进入世界", _on_enter_world.bind(world_id), 120, 34))
		children.append(buttons)
		list.add_child(ui_card(children))

func _rebuild_idle(lines: Array) -> void:
	var list: VBoxContainer = %IdleList
	_clear_children(list)
	%IdleEmptyLabel.visible = lines.is_empty()
	for line in lines:
		list.add_child(ui_label(str(line), 13, Color(0.86, 0.90, 0.86)))

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _on_select_host(world_id: String) -> void:
	panel_host.open_host_select(world_id)

func _on_enter_world(world_id: String) -> void:
	panel_host.open_world_view(world_id)
