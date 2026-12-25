extends WorldPageView
class_name DivineBarrierPageView
## 神域结界：固定状态摘要、战役容器与故人记录；修复和防守由 InvasionManager 执行。

var _presenter: RefCounted
var _bound: bool = false

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/defense_presenter.gd").new(
			panel_host.ascension_manager, panel_host.invasion_manager, panel_host.world_manager
		)
	if not _bound:
		_bound = true
		%RepairButton.pressed.connect(_on_action.bind("repair", ""))
		%TreasuryButton.pressed.connect(panel_host.open_celestial_treasury)
		%ArenaButton.pressed.connect(panel_host.open_training_arena)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.barrier_view()
	%BarrierSummary.text = str(data.get("summary", ""))
	var installed: String = str(data.get("installed", ""))
	%BarrierInstalled.text = installed
	%BarrierInstalled.visible = installed != ""
	%RepairButton.disabled = not bool(data.get("available", false))
	_rebuild_campaigns(data.get("campaigns", []))
	_rebuild_fallen(data.get("fallen", []))

func _rebuild_campaigns(rows: Array) -> void:
	var list: VBoxContainer = %CampaignList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 5)
		var label := Label.new()
		label.text = str(row.get("text", ""))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", Color(0.88, 0.90, 0.88))
		box.add_child(label)
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 6)
		for raw_action in row.get("actions", []):
			if typeof(raw_action) != TYPE_DICTIONARY:
				continue
			var action: Dictionary = raw_action
			var button: Button = ui_button(str(action.get("label", "")),
				_on_action.bind(str(action.get("kind", "")), str(row.get("id", ""))), 124, 28)
			button.disabled = not bool(action.get("enabled", true))
			actions.add_child(button)
		box.add_child(actions)
		list.add_child(ui_card([box], 8))

func _rebuild_fallen(lines: Array) -> void:
	var list: VBoxContainer = %FallenRecords
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	%FallenTitle.visible = not lines.is_empty()
	if lines.is_empty():
		return
	var label := Label.new()
	label.text = "\n".join(lines)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.90, 0.84, 0.94))
	list.add_child(ui_card([label], 8))

func _on_action(kind: String, campaign_id: String) -> void:
	if kind == "formation":
		panel_host.open_training_arena()
		return
	var result: Dictionary = _presenter.barrier_action(kind, campaign_id)
	if str(result.get("message", "")) != "":
		panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	if bool(result.get("open_battle", false)) and DisplayServer.get_name() != "headless":
		var battle_id: String = str(result.get("battle_id", ""))
		var battle = panel_host._get_battle_panel()
		if battle_id != "" and battle != null and battle.has_method("open_invasion_battle"):
			battle.open_invasion_battle(battle_id)
	refresh_live_data()
