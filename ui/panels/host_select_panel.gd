extends WorldPageView
class_name HostSelectPageView
## 系统投放页：固定系统选择、随缘入口和候选容器；是否展示候选由神器与规则决定。

var _presenter: RefCounted
var _system_ids: Array[String] = []
var _selected_system_id: String = ""
var _world_id: String = ""

func build_page() -> void:
	if panel_host == null:
		return
	_world_id = panel_host._host_select_world_id
	if _selected_system_id == "":
		_selected_system_id = panel_host._host_select_system_id
	if _presenter == null:
		_presenter = load("res://ui/presenters/system_presenter.gd").new(
			panel_host.building_manager, panel_host.system_manager,
			panel_host.world_manager, panel_host.game_state
		)
		%BackButton.pressed.connect(panel_host.open_gate)
		%HostSystemSelect.item_selected.connect(_on_system_selected)
		%RandomDeployButton.pressed.connect(_on_random_deploy_pressed)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.host_select_view(_world_id, _selected_system_id)
	_selected_system_id = str(data.get("selected_system_id", _selected_system_id))
	panel_host._host_select_system_id = _selected_system_id
	%TargetSummary.text = str(data.get("summary", ""))
	%TargetSummary.visible = bool(data.get("valid_world", false))
	%FormArea.visible = bool(data.get("valid_world", false))
	%InvalidWorldCard.visible = not bool(data.get("valid_world", false))
	var deploy_notice: String = str(data.get("deploy_notice", ""))
	%DeployNotice.text = deploy_notice
	%DeployNotice.visible = deploy_notice != ""
	if not bool(data.get("valid_world", false)):
		return
	_bind_systems(data.get("systems", []))
	%NoSystemsCard.visible = not bool(data.get("has_systems", false))
	%HostSystemRow.visible = bool(data.get("has_systems", false))
	%RandomDeployRow.visible = bool(data.get("random_visible", false))
	%RandomDeployButton.text = str(data.get("random_text", ""))
	%RandomDeployButton.disabled = bool(data.get("random_disabled", true))
	var random_block: String = str(data.get("random_block", ""))
	%RandomDeployBlock.text = random_block
	%RandomDeployBlock.visible = random_block != ""
	%CandidateSection.visible = bool(data.get("has_compass", false)) and bool(data.get("has_systems", false))
	_rebuild_candidates(data.get("candidates", []))

func _bind_systems(systems: Array) -> void:
	var picker: OptionButton = %HostSystemSelect
	picker.clear()
	_system_ids.clear()
	var selected: int = 0
	for raw in systems:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var system_id: String = str(data.get("id", ""))
		if system_id == _selected_system_id:
			selected = _system_ids.size()
		_system_ids.append(system_id)
		picker.add_item(str(data.get("text", "")))
	if not _system_ids.is_empty():
		picker.select(selected)
		_selected_system_id = _system_ids[selected]

func _rebuild_candidates(candidates: Array) -> void:
	var list: VBoxContainer = %HostList
	_clear_children(list)
	for raw in candidates:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var world: WorldInstance = panel_host.world_manager.get_world(_world_id)
		var host: CharacterInstance = world.get_character(str(data.get("id", ""))) if world != null else null
		if host != null:
			var portrait := PortraitView.create_for_character(host, world, Vector2(108, 126))
			portrait.show_power_badge(CombatPowerCalculator.get_total(host))
			row.add_child(portrait)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 4)
		info.add_child(ui_label(str(data.get("title", "")), 15, Color(0.98, 0.88, 0.60)))
		info.add_child(ui_label(str(data.get("power_line", "")), 13, Color(0.96, 0.80, 0.45)))
		info.add_child(ui_label(str(data.get("talent_line", "")), 13))
		info.add_child(panel_host._make_rich_label(str(data.get("skills_line", "")), 12))
		info.add_child(ui_label(str(data.get("bag_line", "")), 12, Color(0.82, 0.86, 0.84)))
		info.add_child(ui_label(str(data.get("realm_line", "")), 13, Color(0.80, 0.88, 0.92)))
		info.add_child(ui_label(str(data.get("goal_line", "")), 13, Color(0.84, 0.86, 0.84)))
		info.add_child(ui_label("当前状态：%s" % str(data.get("bound_text", "")), 13, Color(0.78, 0.84, 0.80)))
		var reason: String = str(data.get("reason", ""))
		if reason != "":
			info.add_child(ui_label("无法投放：%s" % reason, 13, Color(0.96, 0.60, 0.52)))
		var deploy: Button = ui_button(str(data.get("button_text", "")), _on_deploy_pressed.bind(str(data.get("id", ""))), 220, 34)
		deploy.disabled = reason != ""
		info.add_child(deploy)
		row.add_child(info)
		list.add_child(ui_card([row]))

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _on_system_selected(index: int) -> void:
	if index >= 0 and index < _system_ids.size():
		_selected_system_id = _system_ids[index]
		panel_host._host_select_system_id = _selected_system_id
		refresh_live_data()

func _on_random_deploy_pressed() -> void:
	_deploy("")

func _on_deploy_pressed(host_id: String) -> void:
	_deploy(host_id)

func _deploy(host_id: String) -> void:
	var result: Dictionary = _presenter.deploy(_selected_system_id, _world_id, host_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	if not bool(result.get("ok", false)):
		refresh_live_data()
		return
	var world: WorldInstance = result.get("world", null)
	var host: CharacterInstance = result.get("host", null)
	_selected_system_id = ""
	panel_host._host_select_system_id = ""
	panel_host._selected_host_id = str(result.get("host_id", host_id))
	panel_host._selected_character_id = panel_host._selected_host_id
	panel_host.open_world_view(_world_id)
	if world != null and host != null:
		panel_host.event_manager.request_opening(world, host)
