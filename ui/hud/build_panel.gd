class_name BuildPanelView
extends PanelContainer
## 左侧建造 HUD：目标、引导披露、分类、卡片与组合均在此场景内更新。

signal category_requested(category_id: String)
signal build_requested(building_id: String)
signal help_requested(building_id: String)
signal reveal_requested

const CATEGORY_BUTTON_SCENE := preload("res://ui/components/category_button.tscn")
const BUILDING_CARD_SCENE := preload("res://ui/components/building_card.tscn")
const COMBO_ROW_SCENE := preload("res://ui/components/combo_row.tscn")

@onready var goal_label: Label = %GoalLabel
@onready var main_line_label: Label = %MainLineLabel
@onready var reveal_button: Button = %OnboardingRevealButton
@onready var category_bar: HBoxContainer = %CategoryBar
@onready var build_list: VBoxContainer = %BuildList
@onready var combo_list: VBoxContainer = %ComboList
@onready var empty_combo_label: Label = %EmptyComboLabel

var _category_buttons: Dictionary = {}
var _cards: Dictionary = {}
var _rows: Array[Dictionary] = []
var _combo_rows: Dictionary = {}
var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	reveal_button.pressed.connect(func() -> void: reveal_requested.emit())
	UIMotion.bind_buttons(self)
	if _has_pending:
		bind(_pending)
		_pending = {}
		_has_pending = false

func bind(data: Dictionary) -> void:
	if not is_node_ready():
		_pending = data.duplicate(true)
		_has_pending = true
		return
	if data.has("goal"):
		bind_goal(data.get("goal", {}))
	if data.has("main_line"):
		bind_main_line(data.get("main_line", {}))
	if data.has("disclosure"):
		bind_disclosure(data.get("disclosure", {}))
	if data.has("categories"):
		bind_categories(data.get("categories", []), str(data.get("selected_category", "all")))
	if data.has("cards"):
		bind_cards(data.get("cards", []))
	if data.has("combos"):
		bind_combos(data.get("combos", []))

func bind_goal(data: Dictionary) -> void:
	goal_label.text = str(data.get("goal_text", ""))
	goal_label.tooltip_text = str(data.get("goal_tooltip", ""))

func bind_main_line(data: Dictionary) -> void:
	main_line_label.visible = bool(data.get("main_line_visible", false))
	main_line_label.text = str(data.get("main_line_text", ""))
	main_line_label.tooltip_text = str(data.get("main_line_tooltip", ""))

func bind_disclosure(data: Dictionary) -> void:
	reveal_button.visible = bool(data.get("reveal_visible", false))
	reveal_button.text = str(data.get("reveal_text", "查看全部建筑与功能"))
	category_bar.visible = bool(data.get("categories_visible", true))

func bind_categories(categories: Array, selected_category: String) -> void:
	var wanted: Dictionary = {}
	for category in categories:
		if typeof(category) != TYPE_DICTIONARY:
			continue
		var category_id: String = str(category.get("id", "all"))
		wanted[category_id] = true
		var button: CategoryButton = _category_buttons.get(category_id, null)
		if button == null or not is_instance_valid(button):
			button = CATEGORY_BUTTON_SCENE.instantiate()
			_category_buttons[category_id] = button
			category_bar.add_child(button)
			button.category_requested.connect(_on_category_requested)
		button.bind(category_id, str(category.get("name", category_id)), category_id == selected_category)
	for category_id in _category_buttons.keys():
		if not wanted.has(category_id):
			var stale: Node = _category_buttons[category_id]
			_category_buttons.erase(category_id)
			if is_instance_valid(stale):
				category_bar.remove_child(stale)
				stale.queue_free()

func bind_cards(entries: Array) -> void:
	var wanted: Dictionary = {}
	for entry in entries:
		if typeof(entry) == TYPE_DICTIONARY:
			wanted[str(entry.get("building_id", ""))] = true
	for building_id in _cards.keys():
		if wanted.has(building_id):
			continue
		var stale: Node = _cards[building_id]
		_cards.erase(building_id)
		if is_instance_valid(stale):
			if stale.get_parent() == build_list:
				build_list.remove_child(stale)
			stale.queue_free()
	_rows.clear()
	var display_index: int = 0
	for entry_value in entries:
		if typeof(entry_value) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_value
		var building_id: String = str(entry.get("building_id", ""))
		if building_id == "":
			continue
		var card: BuildingCard = _cards.get(building_id, null)
		if card == null or not is_instance_valid(card):
			card = BUILDING_CARD_SCENE.instantiate()
			_cards[building_id] = card
			build_list.add_child(card)
			card.build_requested.connect(_on_build_requested)
			card.help_requested.connect(_on_help_requested)
		if card.get_index() != display_index:
			build_list.move_child(card, display_index)
		card.bind(entry)
		_rows.append({
			"building_id": building_id,
			"card": card,
			"button": card.build_button,
			"info_label": card.info_label,
			"reason_label": card.reason_label,
		})
		display_index += 1

func get_build_rows() -> Array[Dictionary]:
	return _rows

func bind_combos(combos: Array) -> void:
	var wanted: Dictionary = {}
	var display_index: int = 0
	for combo_value in combos:
		if typeof(combo_value) != TYPE_DICTIONARY:
			continue
		var combo: Dictionary = combo_value
		var combo_id: String = str(combo.get("combo_id", ""))
		if combo_id == "":
			combo_id = "combo_%d" % display_index
		wanted[combo_id] = true
		var row: ComboRowView = _combo_rows.get(combo_id, null)
		if row == null or not is_instance_valid(row):
			row = COMBO_ROW_SCENE.instantiate()
			_combo_rows[combo_id] = row
			combo_list.add_child(row)
		if row.get_index() != display_index + 1:
			combo_list.move_child(row, display_index + 1)
		row.bind(combo)
		display_index += 1
	for combo_id in _combo_rows.keys():
		if wanted.has(combo_id):
			continue
		var stale: Node = _combo_rows[combo_id]
		_combo_rows.erase(combo_id)
		if is_instance_valid(stale):
			combo_list.remove_child(stale)
			stale.queue_free()
	empty_combo_label.visible = display_index == 0

func _on_category_requested(category_id: String) -> void:
	category_requested.emit(category_id)

func _on_build_requested(building_id: String) -> void:
	build_requested.emit(building_id)

func _on_help_requested(building_id: String) -> void:
	help_requested.emit(building_id)
