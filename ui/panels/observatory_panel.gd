extends WorldPageView
class_name ObservatoryPageView
## 观测台：固定摘要、探索入口与候选容器；探索和连接仍由管理器校验及结算。

var _presenter: RefCounted

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/world_access_presenter.gd").new(
			panel_host.world_manager, panel_host.building_manager,
			panel_host.system_manager, panel_host.game_state
		)
		%ExploreButton.pressed.connect(_on_explore_pressed)
		%ArtifactButton.pressed.connect(panel_host.open_artifact_collection)
		%AbandonRoundButton.pressed.connect(_on_abandon_round_pressed)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.observatory_view()
	%ObservatorySummary.text = str(data.get("summary", ""))
	%CostLabel.text = str(data.get("cost_line", ""))
	%StatsLabel.text = str(data.get("stats_line", ""))
	%EcologyLabel.text = str(data.get("ecology_line", ""))
	var reason: String = str(data.get("block_reason", ""))
	%BlockLabel.text = "" if reason == "" else "当前无法探索：%s" % reason
	%BlockLabel.visible = reason != ""
	%ExploreButton.text = str(data.get("explore_text", "探索新世界"))
	%ExploreButton.disabled = not bool(data.get("has_building", false)) or reason != ""
	%ExploreHint.text = str(data.get("explore_hint", ""))
	%EcologyLabel.visible = bool(data.get("has_building", false))
	%CostLabel.visible = bool(data.get("has_building", false))
	%StatsLabel.visible = bool(data.get("has_building", false))
	_rebuild_candidates(data.get("candidates", []))
	_rebuild_connected(data.get("connected", []))

func _rebuild_candidates(candidates: Array) -> void:
	var list: VBoxContainer = %CandidateList
	_clear_children(list)
	%CandidateEmptyLabel.visible = candidates.is_empty()
	%AbandonRoundButton.visible = candidates.size() > 1
	for raw in candidates:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var children: Array = []
		var first: bool = true
		for line in data.get("lines", []):
			var text: Label = ui_label(str(line), 15 if first else 12,
				Color(0.98, 0.88, 0.60) if first else Color(0.82, 0.86, 0.88))
			children.append(text)
			first = false
		var reason: String = str(data.get("block_reason", ""))
		if reason != "":
			children.append(ui_label("暂时无法连接：%s" % reason, 13, Color(0.96, 0.60, 0.52)))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var world_id: String = str(data.get("world_id", ""))
		var accept: Button = ui_button("接受并连接（占用 1 个投射门名额）", _on_accept_pressed.bind(world_id), 290, 34)
		accept.disabled = reason != ""
		row.add_child(accept)
		if bool(data.get("can_abandon_once", false)):
			row.add_child(ui_button("放弃候选", _on_abandon_pressed.bind(world_id), 120, 34))
		children.append(row)
		list.add_child(ui_card(children))

func _rebuild_connected(rows: Array) -> void:
	var list: VBoxContainer = %ConnectedList
	_clear_children(list)
	%ConnectedEmptyLabel.visible = rows.is_empty()
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var children: Array = []
		for line in data.get("lines", []):
			children.append(ui_label(str(line), 13))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var world_id: String = str(data.get("world_id", ""))
		row.add_child(ui_button("查看世界", _on_open_world_pressed.bind(world_id), 110, 30))
		children.append(row)
		list.add_child(ui_card(children, 8))

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _on_explore_pressed() -> void:
	var result: Dictionary = _presenter.explore()
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_accept_pressed(world_id: String) -> void:
	var result: Dictionary = _presenter.accept_candidate(world_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_abandon_pressed(world_id: String) -> void:
	var result: Dictionary = _presenter.abandon_candidate(world_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_abandon_round_pressed() -> void:
	var result: Dictionary = _presenter.abandon_round()
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_open_world_pressed(world_id: String) -> void:
	panel_host.open_world_view(world_id)
