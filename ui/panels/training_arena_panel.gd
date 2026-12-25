extends WorldPageView
class_name TrainingArenaPageView
## 神庭演武场：阵型、三席下拉、演武入口和报告均为固定场景节点。

var _presenter: RefCounted
var _bound: bool = false
var _preset_buttons: Dictionary = {}

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/defense_presenter.gd").new(
			panel_host.ascension_manager, panel_host.invasion_manager, panel_host.world_manager
		)
	if not _bound:
		_bound = true
		_preset_buttons = {
			"balanced": %PresetBalanced, "assault": %PresetAssault,
			"guard": %PresetGuard, "custom": %PresetCustom,
		}
		for preset_id in _preset_buttons:
			(_preset_buttons[preset_id] as Button).pressed.connect(_on_preset_selected.bind(preset_id))
		%FrontSelect.item_selected.connect(_on_slot_selected.bind("front", %FrontSelect))
		%MidSelect.item_selected.connect(_on_slot_selected.bind("mid", %MidSelect))
		%RearSelect.item_selected.connect(_on_slot_selected.bind("rear", %RearSelect))
		%SimulateButton.pressed.connect(_on_simulate)
		%BarrierButton.pressed.connect(panel_host.open_divine_barrier)
		%AscendedListButton.pressed.connect(panel_host.open_ascended_list)
		%PlatformButton.pressed.connect(panel_host.open_ascension_platform)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.training_view()
	%FormationSummary.text = str(data.get("summary", ""))
	%FormationEffects.text = str(data.get("effects", ""))
	for raw in data.get("presets", []):
		if typeof(raw) == TYPE_DICTIONARY and _preset_buttons.has(str(raw.get("id", ""))):
			(_preset_buttons[str(raw.get("id", ""))] as Button).text = str(raw.get("label", ""))
	var options: Array = data.get("options", [])
	var slots: Array = data.get("slots", [])
	_refresh_slot(%FrontSelect, %FrontInfo, slots, 0, options)
	_refresh_slot(%MidSelect, %MidInfo, slots, 1, options)
	_refresh_slot(%RearSelect, %RearInfo, slots, 2, options)
	var injury: String = str(data.get("injury_text", ""))
	%InjuryCard.visible = injury != ""
	%InjuryLabel.text = injury
	var report: Dictionary = data.get("report", {})
	%ReportCard.visible = bool(report.get("visible", false))
	%ReportLabel.text = str(report.get("text", ""))

func _refresh_slot(select: OptionButton, info: Label, slots: Array, index: int, options: Array) -> void:
	if index >= slots.size():
		return
	var slot: Dictionary = slots[index]
	select.clear()
	select.add_item("（空）")
	select.set_item_metadata(0, "")
	var selected: int = 0
	for raw in options:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var option: Dictionary = raw
		select.add_item(str(option.get("label", "")))
		select.set_item_metadata(select.item_count - 1, str(option.get("id", "")))
		if str(option.get("id", "")) == str(slot.get("current_id", "")):
			selected = select.item_count - 1
	select.select(selected)
	info.text = str(slot.get("info", ""))

func _on_preset_selected(preset_id: String) -> void:
	var result: Dictionary = _presenter.set_preset(preset_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_slot_selected(index: int, slot_id: String, select: OptionButton) -> void:
	var ascended_id: String = str(select.get_item_metadata(index))
	var result: Dictionary = _presenter.set_slot(slot_id, ascended_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()

func _on_simulate() -> void:
	var result: Dictionary = _presenter.simulate_arena()
	if bool(result.get("ok", false)):
		var record: Dictionary = result.get("record", {})
		if not record.is_empty():
			panel_host._get_battle_panel()._play_record(null, record)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()
