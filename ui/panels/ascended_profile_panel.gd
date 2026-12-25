extends WorldPageView
class_name AscendedProfilePageView
## 飞升者档案：固定身份、属性、装备、人生与污染区域；仅装备行按实例增删。

var _presenter: RefCounted
var _origin_world_id: String = ""
var _origin_character_id: String = ""

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/ascension_presenter.gd").new(
			panel_host.ascension_manager, panel_host.system_manager
		)
		%ReturnButton.pressed.connect(panel_host.open_ascended_list)
		%EmptyReturnButton.pressed.connect(panel_host.open_ascension_platform)
		%StoryButton.pressed.connect(_open_story)
		%ArenaButton.pressed.connect(panel_host.open_training_arena)
		%TreasuryButton.pressed.connect(panel_host.open_celestial_treasury)
		%OriginHostButton.pressed.connect(_open_origin_host)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.ascended_profile_view(panel_host._selected_ascended_id)
	%EmptyCard.visible = bool(data.get("empty", false))
	%ProfileContent.visible = not bool(data.get("empty", false))
	if bool(data.get("empty", false)):
		%OriginHostButton.visible = false
		return
	panel_host._selected_ascended_id = str(data.get("id", ""))
	%NameLabel.text = str(data.get("name", ""))
	%RankLabel.text = str(data.get("rank_text", ""))
	%RankLabel.add_theme_color_override("font_color", Color.from_string(str(data.get("rank_color", "#ffd76a")), Color(0.96, 0.82, 0.46)))
	var slot: HBoxContainer = %PortraitSlot
	for child in slot.get_children():
		slot.remove_child(child)
		child.queue_free()
	var portrait := PortraitView.new()
	portrait.custom_minimum_size = Vector2(104, 122)
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	portrait.apply_spec(data.get("portrait_spec", {}))
	slot.add_child(portrait)
	%OriginLine.text = str(data.get("origin_line", ""))
	%MetaLine.text = str(data.get("meta_line", ""))
	%StatusLine.text = str(data.get("status_line", ""))
	var parting: String = str(data.get("parting_line", ""))
	%PartingLabel.text = parting
	%PartingLabel.visible = parting != ""
	%AttributeBody.text = "\n".join(data.get("attributes", []))
	_rebuild_equipment(data.get("equipment", []))
	%LifeBody.text = "\n".join(data.get("life", []))
	%CorruptionBody.text = "\n".join(data.get("corruption", []))
	_origin_world_id = str(data.get("origin_world_id", ""))
	_origin_character_id = str(data.get("origin_character_id", ""))
	%OriginHostButton.visible = _origin_world_id != "" and _origin_character_id != ""

func _rebuild_equipment(items: Array) -> void:
	var list: VBoxContainer = %EquipmentList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	%EquipmentEmptyLabel.visible = items.is_empty()
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label: Label = ui_label(str(item.get("text", "")), 13, Color(0.94, 0.88, 0.70))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		row.add_child(ui_button("卸下", _on_unequip.bind(str(item.get("instance_id", ""))), 76, 28))
		list.add_child(ui_card([row], 6))

func _on_unequip(instance_id: String) -> void:
	var result: Dictionary = EquipmentManager.unequip(instance_id)
	if bool(result.get("ok", false)):
		panel_host._set_status("已卸下并放回神庭宝库。")
	else:
		panel_host._set_status("卸下失败：%s" % str(result.get("reason", "")), true)
	refresh_live_data()

func _open_story() -> void:
	panel_host.open_ascension_story(panel_host._selected_ascended_id)

func _open_origin_host() -> void:
	if _origin_world_id != "" and _origin_character_id != "":
		panel_host.open_character_profile(_origin_world_id, _origin_character_id)
