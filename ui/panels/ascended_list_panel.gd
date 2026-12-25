extends WorldPageView
class_name AscendedListPageView
## 飞升者名录：固定筛选、排序和导航，按飞升者 ID 重建名册条目。

const FILTERS := ["all", "healthy", "injured", "idle", "formation"]
const SORTS := ["rank", "world", "name"]
const FILTER_NAMES := {"all": "全部", "healthy": "健康", "injured": "受伤/恢复中", "idle": "待命", "formation": "已编队"}
const SORT_NAMES := {"rank": "评级", "world": "来源世界", "name": "姓名"}

var filter_mode: String = "all"
var sort_mode: String = "rank"
var _presenter: RefCounted

func build_page() -> void:
	if panel_host == null:
		return
	filter_mode = panel_host._ascended_filter
	sort_mode = panel_host._ascended_sort
	if _presenter == null:
		_presenter = load("res://ui/presenters/ascension_presenter.gd").new(panel_host.ascension_manager)
		%FilterButton.pressed.connect(_on_cycle_filter)
		%SortButton.pressed.connect(_on_cycle_sort)
		%ReturnButton.pressed.connect(panel_host.open_ascension_platform)
		%ArenaButton.pressed.connect(panel_host.open_training_arena)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	panel_host._ascended_filter = filter_mode
	panel_host._ascended_sort = sort_mode
	%FilterButton.text = "筛选：%s" % FILTER_NAMES.get(filter_mode, filter_mode)
	%SortButton.text = "排序：%s" % SORT_NAMES.get(sort_mode, sort_mode)
	var data: Dictionary = _presenter.ascended_list_view(filter_mode, sort_mode)
	var items: Array = data.get("items", [])
	%EmptyLabel.visible = bool(data.get("empty", true))
	var list: VBoxContainer = %AscendedList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var portrait := PortraitView.new()
		portrait.custom_minimum_size = Vector2(66, 77)
		portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		portrait.apply_spec(item.get("portrait_spec", {}))
		row.add_child(portrait)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		name_row.add_child(ui_label(str(item.get("name", "")), 15, Color(0.96, 0.88, 0.62), false))
		var rank_label: Label = ui_label(str(item.get("rank", "")), 13,
			Color.from_string(str(item.get("rank_color", "#ffd76a")), Color(0.96, 0.82, 0.46)), false)
		name_row.add_child(rank_label)
		info.add_child(name_row)
		info.add_child(ui_label(str(item.get("origin", "")), 12, Color(0.86, 0.90, 0.92)))
		info.add_child(ui_label(str(item.get("status", "")), 12, Color(0.76, 0.84, 0.92)))
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override("separation", 6)
		var ascended_id: String = str(item.get("id", ""))
		buttons.add_child(ui_button("查看档案", _open_profile.bind(ascended_id), 100, 28))
		buttons.add_child(ui_button("查看剧情", _open_story.bind(ascended_id), 100, 28))
		buttons.add_child(ui_button("编队/演武场", panel_host.open_training_arena, 120, 28))
		info.add_child(buttons)
		row.add_child(info)
		list.add_child(ui_card([row], 8))

func _on_cycle_filter() -> void:
	var index: int = FILTERS.find(filter_mode)
	filter_mode = str(FILTERS[(index + 1) % FILTERS.size()])
	refresh_live_data()

func _on_cycle_sort() -> void:
	var index: int = SORTS.find(sort_mode)
	sort_mode = str(SORTS[(index + 1) % SORTS.size()])
	refresh_live_data()

func _open_profile(ascended_id: String) -> void:
	panel_host.open_ascended_profile(ascended_id)

func _open_story(ascended_id: String) -> void:
	panel_host.open_ascension_story(ascended_id)
