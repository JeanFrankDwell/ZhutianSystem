extends WorldPageView
class_name CelestialTreasuryPageView
## 神庭宝库：固定摘要、道具容器与页脚入口；装备和嵌槽操作走 EquipmentManager。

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
		%BarrierButton.pressed.connect(panel_host.open_divine_barrier)
		%AscendedListButton.pressed.connect(panel_host.open_ascended_list)
		%PlatformButton.pressed.connect(panel_host.open_ascension_platform)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.treasury_view()
	%TreasurySummary.text = str(data.get("summary", ""))
	%EmptyLabel.visible = bool(data.get("empty", false))
	_rebuild_items(data.get("items", []))

func _rebuild_items(items: Array) -> void:
	var list: VBoxContainer = %ItemList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 5)
		var text := Label.new()
		text.text = str(item.get("text", ""))
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_theme_font_size_override("font_size", 12)
		text.add_theme_color_override("font_color", Color(0.88, 0.90, 0.86))
		box.add_child(text)
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 6)
		for raw_action in item.get("actions", []):
			if typeof(raw_action) != TYPE_DICTIONARY:
				continue
			var action: Dictionary = raw_action
			var button: Button = ui_button(str(action.get("label", "")),
				_on_item_action.bind(str(item.get("id", "")), action), 140, 28)
			button.disabled = not bool(action.get("enabled", true))
			actions.add_child(button)
		if actions.get_child_count() > 0:
			box.add_child(actions)
		list.add_child(ui_card([box], 8))

func _on_item_action(instance_id: String, action: Dictionary) -> void:
	var result: Dictionary
	match str(action.get("kind", "")):
		"equip":
			result = _presenter.equip_item(instance_id, str(action.get("owner_id", "")))
		"unequip":
			result = _presenter.unequip_item(instance_id)
		"install":
			result = _presenter.install_barrier(instance_id)
		"remove":
			result = _presenter.remove_barrier(instance_id)
		_:
			return
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()
