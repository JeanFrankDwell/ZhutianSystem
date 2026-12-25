extends Control
## 主界面（模拟经营 HUD）：只负责显示数据与提交操作请求，不直接修改游戏数据。
## 地图（World）占据中央主画面；本 UI 使用全屏锚点 + 容器自适应 1280x720 / 1920x1080。
## UI 面板的鼠标事件由 Control 拦截，不会穿透到地图（地图交互走 _unhandled_input）。
## 所有刷新均由信号驱动（resource_changed / building_changed / combos_changed /
## game_loaded / tick / selection_changed / mode_changed），不在 _process 中刷新数据。

const CONFIG_PATH := "res://data/game_config.json"
const TutorialOverlayScript := preload("res://ui/tutorial_overlay.gd")
const OnboardingOverlayScript := preload("res://ui/onboarding_overlay.gd")

@onready var game_state: Node = get_node("../../GameState")
@onready var building_manager: Node = get_node("../../BuildingManager")
@onready var save_manager: Node = get_node("../../SaveManager")
@onready var tick_manager: Node = get_node("../../TickManager")
@onready var world: Node2D = get_node("../../World")
@onready var controller: Node = get_node("../../World/BuildModeController")
@onready var camera: Camera2D = get_node("../../World/Camera2D")
@onready var world_manager: Node = get_node("../../WorldManager")
@onready var system_manager: Node = get_node("../../SystemManager")
@onready var quest_manager: Node = get_node("../../QuestManager")
@onready var main_line_manager: Node = get_node("../../MainLineManager")
@onready var world_panels: Control = $WorldPanels

# 顶部资源栏
@onready var faith_label: Label = $TopBar/TopMargin/TopRow/FaithLabel
@onready var production_label: Label = $TopBar/TopMargin/TopRow/ProductionLabel
@onready var domain_label: Label = $TopBar/TopMargin/TopRow/DomainLabel
@onready var time_label: Label = $TopBar/TopMargin/TopRow/TimeLabel
@onready var pause_button: Button = $TopBar/TopMargin/TopRow/PauseButton
@onready var speed1_button: Button = $TopBar/TopMargin/TopRow/Speed1Button
@onready var speed2_button: Button = $TopBar/TopMargin/TopRow/Speed2Button
@onready var speed4_button: Button = $TopBar/TopMargin/TopRow/Speed4Button

# 左侧面板
@onready var left_panel: PanelContainer = $LeftPanel
@onready var goal_label: Label = $LeftPanel/LeftMargin/LeftColumn/GoalLabel
@onready var main_line_label: Label = $LeftPanel/LeftMargin/LeftColumn/MainLineLabel
@onready var category_bar: HBoxContainer = $LeftPanel/LeftMargin/LeftColumn/CategoryBar
@onready var build_list: VBoxContainer = $LeftPanel/LeftMargin/LeftColumn/BuildScroll/BuildList
@onready var combo_list: VBoxContainer = $LeftPanel/LeftMargin/LeftColumn/ComboList

# 右侧建筑详情
@onready var right_panel: PanelContainer = $RightPanel
@onready var detail_name: Label = $RightPanel/RightMargin/RightColumn/RightHeader/DetailName
@onready var close_button: Button = $RightPanel/RightMargin/RightColumn/RightHeader/CloseButton
@onready var detail_level: Label = $RightPanel/RightMargin/RightColumn/DetailLevel
@onready var detail_current: Label = $RightPanel/RightMargin/RightColumn/DetailCurrent
@onready var detail_next: Label = $RightPanel/RightMargin/RightColumn/DetailNext
@onready var detail_cost: Label = $RightPanel/RightMargin/RightColumn/DetailCost
@onready var detail_reason: Label = $RightPanel/RightMargin/RightColumn/DetailReason
@onready var upgrade_button: Button = $RightPanel/RightMargin/RightColumn/DetailActions/UpgradeButton
@onready var move_button: Button = $RightPanel/RightMargin/RightColumn/DetailActions/MoveButton
@onready var special_button: Button = $RightPanel/RightMargin/RightColumn/SpecialButton

# 顶部 / 底部
@onready var top_bar: PanelContainer = $TopBar
@onready var bottom_bar: PanelContainer = $BottomBar

# 底部操作栏
@onready var build_button: Button = $BottomBar/BottomMargin/BottomRow/BuildButton
@onready var manage_button: Button = $BottomBar/BottomMargin/BottomRow/ManageButton
@onready var save_button: Button = $BottomBar/BottomMargin/BottomRow/SaveButton
@onready var load_button: Button = $BottomBar/BottomMargin/BottomRow/LoadButton
@onready var settings_button: Button = $BottomBar/BottomMargin/BottomRow/SettingsButton
@onready var camera_reset_button: Button = $BottomBar/BottomMargin/BottomRow/CameraResetButton

# 建筑管理面板
@onready var manage_panel: PanelContainer = $ManagePanel
@onready var manage_close_button: Button = $ManagePanel/ManageMargin/ManageColumn/ManageHeader/ManageCloseButton
@onready var manage_list: VBoxContainer = $ManagePanel/ManageMargin/ManageColumn/ManageScroll/ManageList

# 设置面板
@onready var settings_panel: PanelContainer = $SettingsPanel
@onready var settings_close_button: Button = $SettingsPanel/SettingsMargin/SettingsColumn/SettingsHeader/SettingsCloseButton
@onready var grid_check: CheckBox = $SettingsPanel/SettingsMargin/SettingsColumn/GridCheck
@onready var ai_settings_button: Button = $SettingsPanel/SettingsMargin/SettingsColumn/AIButton
@onready var new_game_button: Button = $SettingsPanel/SettingsMargin/SettingsColumn/NewGameButton

# 提示条
@onready var toast_label: Label = $ToastLabel

var _categories: Array = []
var _selected_category: String = "all"
var _hours_per_tick: int = 1
var _hours_per_day: int = 24
var _build_rows: Array[Dictionary] = []
var _last_combo_ids: Array = []
var _toast_token: int = 0
var _rebuild_manage_pending: bool = false
@onready var _detail_preview_box: PanelContainer = $RightPanel/RightMargin/RightColumn/BuildingPreview
@onready var _detail_preview_tex: TextureButton = $RightPanel/RightMargin/RightColumn/BuildingPreview/PreviewButton
var _detail_desc_label: Label = null
var _tutorial: Control = null
var _onboarding: Control = null
var onboarding_reveal_button: Button = null
var _onboarding_reveal_all: bool = false
var _build_rate_timer: float = 0.0

func _ready() -> void:
	theme = _build_theme()
	_load_config()
	_connect_signals()
	_setup_buttons()
	_build_category_buttons()
	_detail_preview_box.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.09, 0.18, 0.92), Color(0.80, 0.64, 0.33, 0.55), 1, 8, 6))
	_setup_detail_description()
	_setup_tutorial()
	_setup_onboarding()
	_rebuild_build_list()
	_rebuild_manage_list()
	_refresh_all()
	_last_combo_ids = building_manager.get_active_combo_ids()
	toast_label.text = ""
	_style_toast()
	_setup_pixel_layout()
	_build_shortcuts()
	_refresh_onboarding_disclosure()
	UIMotion.bind_buttons(self)
	_play_intro_motion()

var _shortcuts: VBoxContainer
const QUICK_BUILDINGS := ["observatory", "projection_gate", "system_lab", "ascension_platform", "celestial_treasury", "training_arena", "divine_barrier"]

func _build_shortcuts() -> void:
	_shortcuts = VBoxContainer.new()
	_shortcuts.name = "QuickAccess"
	add_child(_shortcuts)
	_shortcuts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_shortcuts.offset_left = -157
	_shortcuts.offset_right = -16
	_shortcuts.offset_top = 98
	_shortcuts.offset_bottom = 98
	_shortcuts.add_theme_constant_override("separation", 7)
	move_child(_shortcuts, world_panels.get_index())
	for key in ["host"] + QUICK_BUILDINGS + ["artifacts"]:
		var btn := Button.new()
		btn.name = key
		btn.custom_minimum_size = Vector2(138, 43)
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(_on_quick.bind(key))
		if key in QUICK_BUILDINGS:
			btn.icon = BuildingView.get_building_texture(key)
			btn.expand_icon = true
			btn.add_theme_constant_override("icon_max_width", 27)
			btn.add_theme_constant_override("h_separation", 6)
		else:
			btn.add_theme_color_override("font_color", PixelTheme.GOLD)
			btn.add_theme_stylebox_override("normal", PixelTheme.card_box(8, true))
		_shortcuts.add_child(btn)
	UIMotion.bind_buttons(_shortcuts)
	right_panel.visibility_changed.connect(_refresh_shortcuts)
	world_panels.visibility_changed.connect(_refresh_shortcuts)
	building_manager.building_changed.connect(_refresh_shortcuts)
	_refresh_shortcuts()

func _play_intro_motion() -> void:
	if DisplayServer.get_name() == "headless":
		return
	UIMotion.pop_in(top_bar, 0.0, 0.985, 0.18)
	UIMotion.pop_in(left_panel, 0.02, 0.975, 0.2)
	UIMotion.pop_in(bottom_bar, 0.04, 0.975, 0.2)
	if _shortcuts.visible:
		UIMotion.pop_in(_shortcuts, 0.06, 0.98, 0.18)

func _refresh_shortcuts() -> void:
	if _shortcuts == null:
		return
	var any_visible: bool = false
	for btn in _shortcuts.get_children():
		var key := str(btn.name)
		btn.visible = _is_quick_entry_disclosed(key)
		any_visible = any_visible or btn.visible
		if key == "host":
			btn.text = "宿主世界"
			btn.tooltip_text = "查看宿主旅程，多界时前往投射门选择"
		elif key == "artifacts":
			btn.text = "神器收藏"
		else:
			var title: String = building_manager.get_definition(key).display_name
			var built: bool = building_manager.get_instance_by_building_id(key) != null
			btn.text = title if built else "＋ " + title
			btn.tooltip_text = ("打开" if built else "前往建造") + title
	_shortcuts.visible = any_visible and top_bar.visible and not right_panel.visible and not world_panels.visible

func _on_quick(key: String) -> void:
	if controller.is_in_build_mode() or controller.is_in_move_mode():
		controller.cancel_current()
	if key == "host":
		var worlds: Array = world_manager.get_connected_worlds()
		if worlds.size() == 1:
			world_panels.open_world_view(worlds[0].world_id)
		else:
			_on_quick("projection_gate")
	elif key == "artifacts":
		world_panels.open_artifact_collection()
	elif building_manager.get_instance_by_building_id(key) != null:
		world_panels.open_for_building(key)
	else:
		left_panel.show()
		_on_build_entry_pressed(key)

func _style_toast() -> void:
	# 提示条：像素风卷轴牌匾
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 15)
	toast_label.add_theme_stylebox_override("normal", PixelTheme.toast_box(false))

func _setup_pixel_layout() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# 像素边框更厚：底栏向上生长，左右面板和提示条下移，避免被顶栏遮挡
	bottom_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	left_panel.offset_top = 86.0
	right_panel.offset_top = 86.0
	toast_label.offset_top = 94.0
	toast_label.offset_bottom = 134.0
	# 顶栏资源前加像素图标
	var row: HBoxContainer = $TopBar/TopMargin/TopRow
	var pairs := [[faith_label, "icon_faith.png"], [production_label, "icon_output.png"], [domain_label, "icon_domain.png"], [time_label, "icon_time.png"]]
	for pair in pairs:
		var tex: Texture2D = PixelTheme.texture(pair[1])
		if tex == null:
			continue
		var icon := TextureRect.new()
		icon.texture = tex
		icon.custom_minimum_size = Vector2(28, 28)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		row.move_child(icon, (pair[0] as Label).get_index())
		(pair[0] as Label).add_theme_font_size_override("font_size", 16)
	var battle_panel: Control = get_node_or_null("../../BattleLayer/BattlePanel")
	if battle_panel != null:
		battle_panel.theme = theme
# ---------------------------------------------------------------------------
# # ---------------------------------------------------------------------------
# 初始化
# ---------------------------------------------------------------------------

func _load_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var time_cfg = parsed.get("time", {})
	if typeof(time_cfg) == TYPE_DICTIONARY:
		_hours_per_tick = maxi(1, int(time_cfg.get("hours_per_tick", 1)))
		_hours_per_day = maxi(1, int(time_cfg.get("hours_per_day", 24)))
	var cat_cfg = parsed.get("categories", [])
	if typeof(cat_cfg) == TYPE_ARRAY and cat_cfg.size() > 0:
		_categories = cat_cfg
	if _categories.is_empty():
		_categories = [{"id": "all", "name": "全部"}]
	_selected_category = str(_categories[0].get("id", "all"))

func _connect_signals() -> void:
	# 所有这些信号只在这里连接一次；读档 / 新游戏不会重复连接
	game_state.resource_changed.connect(_on_resource_changed)
	game_state.game_loaded.connect(_on_game_loaded)
	game_state.onboarding_changed.connect(_on_onboarding_changed)
	building_manager.building_changed.connect(_on_building_changed)
	building_manager.combos_changed.connect(_on_combos_changed)
	tick_manager.tick.connect(_on_tick)
	tick_manager.time_speed_changed.connect(_on_time_speed_changed)
	controller.selection_changed.connect(_on_selection_changed)
	controller.building_activated.connect(_on_special_pressed)
	controller.mode_changed.connect(_on_mode_changed)
	controller.action_succeeded.connect(_on_action_succeeded)
	controller.action_failed.connect(_on_action_failed)
	main_line_manager.main_line_updated.connect(_on_main_line_updated)
	world_panels.world_view_opened.connect(_on_world_view_opened)

func _setup_buttons() -> void:
	pause_button.toggle_mode = true
	speed1_button.toggle_mode = true
	speed2_button.toggle_mode = true
	speed4_button.toggle_mode = true
	pause_button.pressed.connect(_on_pause_pressed)
	speed1_button.pressed.connect(_on_speed_pressed.bind(1))
	speed2_button.pressed.connect(_on_speed_pressed.bind(2))
	speed4_button.pressed.connect(_on_speed_pressed.bind(4))
	build_button.pressed.connect(_on_build_button_pressed)
	manage_button.pressed.connect(_on_manage_button_pressed)
	save_button.pressed.connect(_on_save_pressed)
	load_button.pressed.connect(_on_load_pressed)
	settings_button.pressed.connect(_on_settings_button_pressed)
	camera_reset_button.pressed.connect(_on_camera_reset_pressed)
	close_button.pressed.connect(_on_detail_close_pressed)
	upgrade_button.pressed.connect(_on_upgrade_pressed)
	move_button.pressed.connect(_on_move_pressed)
	special_button.pressed.connect(_on_special_pressed)
	_detail_preview_tex.pressed.connect(_on_special_pressed)
	manage_close_button.pressed.connect(_close_manage_panel)
	settings_close_button.pressed.connect(_close_settings_panel)
	grid_check.button_pressed = world.grid_overlay.show_grid
	grid_check.toggled.connect(_on_grid_toggled)
	ai_settings_button.pressed.connect(_on_ai_settings_pressed)
	new_game_button.pressed.connect(_on_new_game_pressed)
	# 设置面板新增「新手教程 / 建筑图鉴」入口
	var settings_col: Node = $SettingsPanel/SettingsMargin/SettingsColumn
	if settings_col != null and settings_col.get_node_or_null("TutorialButton") == null:
		var tutorial_btn := Button.new()
		tutorial_btn.name = "TutorialButton"
		tutorial_btn.text = "新手教程 / 建筑图鉴"
		tutorial_btn.pressed.connect(_on_tutorial_button_pressed)
		settings_col.add_child(tutorial_btn)
		settings_col.move_child(tutorial_btn, ai_settings_button.get_index())
	right_panel.visible = false
	manage_panel.visible = false
	settings_panel.visible = false

# ---------------------------------------------------------------------------
# 主题（原创东方幻想风格：深靛蓝底 + 鎏金描边 + 青玉点缀）
# ---------------------------------------------------------------------------

func _style_box(bg: Color, border: Color, border_width: int, radius: int, margin: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(float(margin))
	return box

func _shadow_box(bg: Color, border: Color, border_width: int, radius: int, margin_h: int, margin_v: int, shadow_size: int = 0) -> StyleBoxFlat:
	var box := _style_box(bg, border, border_width, radius, 0)
	box.content_margin_left = float(margin_h)
	box.content_margin_right = float(margin_h)
	box.content_margin_top = float(margin_v)
	box.content_margin_bottom = float(margin_v)
	if shadow_size > 0:
		box.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		box.shadow_size = shadow_size
		box.shadow_offset = Vector2(0, 2)
	return box

func _build_theme() -> Theme:
	return PixelTheme.build()

# ---------------------------------------------------------------------------
# 信号回调
# ---------------------------------------------------------------------------

func _on_resource_changed() -> void:
	_refresh_top_bar()
	_refresh_build_rows()
	_refresh_right_panel()
	_refresh_goal()
	_refresh_main_line()

func _on_building_changed() -> void:
	_refresh_top_bar()
	_refresh_goal()
	_refresh_main_line()
	_refresh_build_rows()
	_refresh_right_panel()
	_schedule_manage_rebuild()

func _on_main_line_updated() -> void:
	_refresh_main_line()

func _on_world_view_opened(opened: bool) -> void:
	_set_hud_visible(not opened)

func _set_hud_visible(shown: bool) -> void:
	top_bar.visible = shown
	left_panel.visible = shown
	bottom_bar.visible = shown
	_refresh_shortcuts()
	if not shown:
		UIMotion.hide_now(right_panel)
		UIMotion.hide_now(manage_panel)
		UIMotion.hide_now(settings_panel)
		UIMotion.hide_now(toast_label)
	else:
		UIMotion.pop_in(top_bar, 0.0, 0.99, 0.16)
		UIMotion.pop_in(left_panel, 0.02, 0.98, 0.18)
		UIMotion.pop_in(bottom_bar, 0.04, 0.98, 0.18)
		_refresh_right_panel()

func _on_game_loaded() -> void:
	_refresh_shortcuts()
	_refresh_all()
	_rebuild_manage_list()
	_refresh_onboarding_disclosure()

func _on_tutorial_button_pressed() -> void:
	_close_settings_panel()
	if _tutorial != null:
		_tutorial.open_tutorial(0)

func _open_tutorial_for_building(building_id: String) -> void:
	if _tutorial != null:
		_tutorial.open_tutorial(0, building_id)

func _on_tick() -> void:
	_refresh_time_label()
	_refresh_goal()

func _on_time_speed_changed(_speed: int, _paused: bool) -> void:
	_refresh_speed_buttons()
	_refresh_time_label()

func _on_combos_changed(active_ids: Array) -> void:
	_refresh_combo_list()
	# 新增的组合给出提示
	var newly_active: Array = []
	for combo_id in active_ids:
		if not _last_combo_ids.has(combo_id):
			newly_active.append(combo_id)
	_last_combo_ids = active_ids.duplicate()
	if not newly_active.is_empty():
		var names: Array = []
		for combo_id in newly_active:
			var def: Dictionary = building_manager.get_combo_definition(combo_id)
			names.append(str(def.get("name", combo_id)))
		_toast("组合生效：%s" % "、".join(names))

func _on_selection_changed(_instance_id: String) -> void:
	_refresh_right_panel()
	if right_panel.visible:
		UIMotion.pop_in(right_panel, 0.0, 0.985, 0.14)

func _on_mode_changed(mode: int, info: Dictionary) -> void:
	if mode == controller.Mode.BUILD:
		_toast("建造模式：左键确认建造，右键或 Esc 取消")
	elif mode == controller.Mode.MOVE:
		_toast("移动模式：左键确认移动，右键或 Esc 取消")

func _on_action_succeeded(message: String) -> void:
	_toast(message)

func _on_action_failed(message: String) -> void:
	_toast(message, true)

# ---------------------------------------------------------------------------
# 顶部：资源 / 时间 / 速度
# ---------------------------------------------------------------------------

func _on_pause_pressed() -> void:
	tick_manager.toggle_paused()
	_refresh_speed_buttons()
	_refresh_time_label()

func _on_speed_pressed(speed: int) -> void:
	tick_manager.set_speed(speed)
	_refresh_speed_buttons()
	_refresh_time_label()

func _refresh_top_bar() -> void:
	faith_label.text = "信仰 %d" % game_state.faith
	production_label.text = "每时辰 +%d" % building_manager.get_total_production()
	domain_label.text = "神域 Lv.%d" % building_manager.get_domain_level()
	_refresh_time_label()
	_refresh_speed_buttons()

func _refresh_time_label() -> void:
	var total_hours: int = tick_manager.get_tick_count() * _hours_per_tick
	var day_index: int = int(floor(float(total_hours) / float(_hours_per_day)))
	var hour: int = total_hours % _hours_per_day
	var speed_text: String = "暂停" if tick_manager.is_paused() else "%d×速" % tick_manager.get_speed()
	time_label.text = "神历 %d 日 %02d:00 · %s" % [day_index + 1, hour, speed_text]

func _refresh_speed_buttons() -> void:
	var paused: bool = tick_manager.is_paused()
	var speed: int = tick_manager.get_speed()
	pause_button.button_pressed = paused
	pause_button.text = "继续" if paused else "暂停"
	speed1_button.button_pressed = (not paused) and speed == 1
	speed2_button.button_pressed = (not paused) and speed == 2
	speed4_button.button_pressed = (not paused) and speed == 4

# ---------------------------------------------------------------------------
# 左侧：目标 / 分类 / 建造列表 / 组合
# ---------------------------------------------------------------------------

func _refresh_goal() -> void:
	var goal_text: String = _compute_goal()
	if goal_label.text != goal_text:
		goal_label.text = goal_text
		if is_inside_tree():
			UIMotion.pop_in(goal_label, 0.0, 0.99, 0.14)
	if _is_onboarding_disclosure_active():
		goal_label.tooltip_text = ""
		return
	var current: Dictionary = main_line_manager.get_current_step()
	if not current.is_empty():
		goal_label.tooltip_text = str(current.get("description", ""))
	else:
		goal_label.tooltip_text = ""

func _compute_goal() -> String:
	if _is_onboarding_disclosure_active():
		return _compute_onboarding_goal()
	var current: Dictionary = main_line_manager.get_current_step()
	if not current.is_empty():
		return "主线目标：%s" % str(current.get("title", ""))
	goal_label.tooltip_text = ""
	var temple: BuildingInstance = building_manager.get_instance_by_building_id("main_temple")
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	if furnace != null and furnace.level < 2:
		return "将信仰熔炉升至 Lv.2，提高信仰产出（需 %d 信仰）" % building_manager.get_upgrade_cost(furnace.instance_id)
	for building_id in ["observatory", "projection_gate", "system_lab"]:
		if building_manager.get_instance_by_building_id(building_id) == null:
			var def: BuildingDefinition = building_manager.get_definition(building_id)
			if def != null:
				return "建造「%s」，扩展神域功能（需 %d 信仰）" % [def.display_name, def.base_cost]
	if temple != null and temple.level < temple_level_cap(temple):
		return "将主神殿升至 Lv.%d，开启更高等级上限（需 %d 信仰）" % [temple.level + 1, building_manager.get_upgrade_cost(temple.instance_id)]
	return "神域根基已固，继续积累信仰，静待诸天开启"

func temple_level_cap(temple: BuildingInstance) -> int:
	var def: BuildingDefinition = building_manager.get_definition(temple.building_id)
	return def.max_level if def != null else temple.level

func _build_category_buttons() -> void:
	for child in category_bar.get_children():
		category_bar.remove_child(child)
		child.queue_free()
	for cat in _categories:
		var cat_id: String = str(cat.get("id", "all"))
		var button := Button.new()
		button.text = str(cat.get("name", cat_id))
		button.toggle_mode = true
		button.button_pressed = (cat_id == _selected_category)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 30)
		button.add_theme_font_size_override("font_size", 13)
		button.pressed.connect(_on_category_pressed.bind(cat_id))
		category_bar.add_child(button)
	UIMotion.bind_buttons(category_bar)

func _on_category_pressed(category_id: String) -> void:
	_selected_category = category_id
	_build_category_buttons()
	_rebuild_build_list()

func _rebuild_build_list() -> void:
	for child in build_list.get_children():
		build_list.remove_child(child)
		child.queue_free()
	_build_rows.clear()
	for def in building_manager.get_all_definitions():
		if not _is_building_disclosed(def.id):
			continue
		if _selected_category != "all" and def.category != _selected_category:
			continue
		var row := VBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 2)

		var top_row := HBoxContainer.new()
		top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_theme_constant_override("separation", 6)
		var b_tex: Texture2D = BuildingView.get_building_texture(def.id)
		if b_tex != null:
			var icon := TextureRect.new()
			icon.texture = b_tex
			icon.custom_minimum_size = Vector2(36, 36)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			top_row.add_child(icon)
		var name_label := Label.new()
		name_label.text = def.display_name
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.60))
		name_label.add_theme_font_size_override("font_size", 15)
		var build_btn := Button.new()
		build_btn.text = "建造"
		build_btn.custom_minimum_size = Vector2(56, 30)
		build_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		build_btn.pressed.connect(_on_build_entry_pressed.bind(def.id))
		var info_btn := Button.new()
		info_btn.text = "?"
		info_btn.tooltip_text = "查看「%s」的用途与建造提示" % def.display_name
		info_btn.custom_minimum_size = Vector2(28, 30)
		info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info_btn.focus_mode = Control.FOCUS_NONE
		info_btn.pressed.connect(_open_tutorial_for_building.bind(def.id))
		top_row.add_child(name_label)
		top_row.add_child(info_btn)
		top_row.add_child(build_btn)

		var info_label := Label.new()
		info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info_label.add_theme_font_size_override("font_size", 12)
		info_label.add_theme_color_override("font_color", Color(0.72, 0.80, 0.82))
		var reason_label := Label.new()
		reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reason_label.add_theme_font_size_override("font_size", 12)
		reason_label.add_theme_color_override("font_color", Color(0.95, 0.62, 0.52))
		reason_label.visible = false

		row.add_child(top_row)
		row.add_child(info_label)
		row.add_child(reason_label)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", PixelTheme.card_box(7))
		card.add_child(row)
		build_list.add_child(card)
		_build_rows.append({
			"building_id": def.id,
			"button": build_btn,
			"info_label": info_label,
			"reason_label": reason_label,
		})
	_refresh_build_rows()
	UIMotion.bind_buttons(build_list)

func _refresh_build_rows() -> void:
	for entry in _build_rows:
		var building_id: String = entry["building_id"]
		var def: BuildingDefinition = building_manager.get_definition(building_id)
		if def == null:
			continue
		var info: Label = entry["info_label"]
		info.text = "成本 %d 信仰 · %s" % [def.base_cost, building_manager.get_preview_effect_text(building_id)]
		var reason: String = building_manager.get_build_block_reason(building_id)
		var reason_label: Label = entry["reason_label"]
		var built := building_manager.get_instance_by_building_id(building_id) != null and reason == "唯一建筑，已经建造过了"
		reason_label.add_theme_color_override("font_color", PixelTheme.JADE if built else Color("f39d86"))
		reason_label.text = "已建成" if built else reason
		reason_label.visible = reason != ""
		var button: Button = entry["button"]
		button.disabled = reason != ""

func _on_build_entry_pressed(building_id: String) -> void:
	# 进入建造模式：只切换交互状态，真正的建造在左键确认时统一校验
	controller.start_build(building_id)

func _refresh_combo_list() -> void:
	for child in combo_list.get_children():
		combo_list.remove_child(child)
		child.queue_free()
	var active: Array = building_manager.get_active_combos()
	if active.is_empty():
		var empty_label := Label.new()
		empty_label.text = "暂无（相邻放置可触发组合）"
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color(0.60, 0.66, 0.72))
		combo_list.add_child(empty_label)
		return
	for combo in active:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		var name_label := Label.new()
		name_label.text = "◆ %s" % str(combo.get("name", combo.get("id", "")))
		var color_str: String = str(combo.get("color", "#ffd166"))
		name_label.add_theme_color_override("font_color", Color(color_str) if Color.html_is_valid(color_str) else Color(1.0, 0.82, 0.4))
		name_label.add_theme_font_size_override("font_size", 14)
		var desc_label := Label.new()
		desc_label.text = str(combo.get("description", ""))
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_label.add_theme_font_size_override("font_size", 12)
		desc_label.add_theme_color_override("font_color", Color(0.80, 0.82, 0.78))
		row.add_child(name_label)
		row.add_child(desc_label)
		combo_list.add_child(row)

# ---------------------------------------------------------------------------
# 右侧：选中建筑详情
# ---------------------------------------------------------------------------

func _on_detail_close_pressed() -> void:
	controller.select_instance("")

func _on_upgrade_pressed() -> void:
	var instance_id: String = controller.selected_instance_id
	if instance_id == "":
		return
	if game_state.request_upgrade(instance_id):
		_toast("升级成功")
	else:
		var reason: String = building_manager.get_upgrade_block_reason(instance_id)
		_toast("无法升级：%s" % reason if reason != "" else "升级失败", true)

func _on_move_pressed() -> void:
	var instance_id: String = controller.selected_instance_id
	if instance_id == "":
		return
	controller.start_move(instance_id)

func _refresh_main_line() -> void:
	if main_line_label == null:
		return
	main_line_label.visible = not _is_onboarding_disclosure_active()
	if not main_line_label.visible:
		main_line_label.tooltip_text = ""
		main_line_label.text = ""
		return
	var total: int = main_line_manager.STEP_IDS.size()
	var count: int = main_line_manager.get_completed_count()
	var current: Dictionary = main_line_manager.get_current_step()
	var lines: Array[String] = []
	for step in main_line_manager.get_steps():
		var mark: String = "✔" if bool(step.get("completed", false)) else ("▶" if bool(step.get("is_current", false)) else "·")
		lines.append("%s %d. %s" % [mark, int(step.get("step_index", 0)), str(step.get("title", ""))])
	main_line_label.tooltip_text = "\n".join(lines)
	if current.is_empty():
		main_line_label.text = "主线 %d/%d · 全部主线已完成！" % [count, total]
	else:
		main_line_label.text = "主线 %d/%d · 下一步：%s" % [count, total, str(current.get("title", ""))]
	main_line_label.mouse_filter = Control.MOUSE_FILTER_PASS

func _setup_detail_description() -> void:
	if detail_level == null:
		return
	var right_col: Node = detail_level.get_parent()
	if right_col == null:
		return
	_detail_desc_label = Label.new()
	_detail_desc_label.name = "DetailDescription"
	_detail_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_desc_label.add_theme_font_size_override("font_size", 12)
	_detail_desc_label.add_theme_color_override("font_color", Color(0.78, 0.85, 0.88))
	_detail_desc_label.custom_minimum_size = Vector2(200, 0)
	right_col.add_child(_detail_desc_label)
	right_col.move_child(_detail_desc_label, detail_level.get_index() + 1)

func _setup_tutorial() -> void:
	_tutorial = TutorialOverlayScript.new()
	_tutorial.name = "TutorialOverlay"
	add_child(_tutorial)

func _setup_onboarding() -> void:
	var left_column: Node = main_line_label.get_parent()
	onboarding_reveal_button = Button.new()
	onboarding_reveal_button.name = "OnboardingRevealButton"
	onboarding_reveal_button.text = "查看全部建筑与功能"
	onboarding_reveal_button.custom_minimum_size = Vector2(0, 34)
	onboarding_reveal_button.add_theme_font_size_override("font_size", 13)
	onboarding_reveal_button.pressed.connect(_on_onboarding_reveal_pressed)
	left_column.add_child(onboarding_reveal_button)
	left_column.move_child(onboarding_reveal_button, main_line_label.get_index() + 1)
	_onboarding = OnboardingOverlayScript.new()
	_onboarding.configure(game_state, building_manager, system_manager, tick_manager)
	_onboarding.primary_action_requested.connect(_on_onboarding_primary_action)
	_onboarding.reveal_all_requested.connect(_on_onboarding_reveal_requested)
	add_child(_onboarding)

func _on_onboarding_changed() -> void:
	_refresh_onboarding_disclosure()

func _on_onboarding_reveal_pressed() -> void:
	_onboarding_reveal_all = not _onboarding_reveal_all
	_refresh_onboarding_disclosure()
	if _onboarding_reveal_all:
		_toast("已展开全部建筑与功能；当前引导目标仍保留")

func _on_onboarding_reveal_requested() -> void:
	_onboarding_reveal_all = true
	_refresh_onboarding_disclosure()
	_toast("已展开全部建筑与功能；可从设置回看完整图鉴")

func _refresh_onboarding_disclosure() -> void:
	var active: bool = bool(game_state.is_onboarding_active())
	if not active:
		_onboarding_reveal_all = false
	if onboarding_reveal_button != null:
		onboarding_reveal_button.visible = active
		onboarding_reveal_button.text = "收起未到阶段的内容" if _onboarding_reveal_all else "查看全部建筑与功能"
	if category_bar != null:
		category_bar.visible = not _is_onboarding_disclosure_active()
	_rebuild_build_list()
	_refresh_goal()
	_refresh_main_line()
	_refresh_shortcuts()

func _is_onboarding_disclosure_active() -> bool:
	return bool(game_state.is_onboarding_active()) and not _onboarding_reveal_all

func _is_building_disclosed(building_id: String) -> bool:
	if not _is_onboarding_disclosure_active():
		return true
	match str(game_state.onboarding_stage):
		"welcome", "build_furnace", "upgrade_furnace":
			return building_id == "faith_furnace"
		"deploy_system":
			return ["faith_furnace", "projection_gate", "system_lab"].has(building_id)
		"watch_host":
			return ["faith_furnace", "projection_gate", "system_lab", "observatory"].has(building_id)
		_:
			return true

func _is_quick_entry_disclosed(key: String) -> bool:
	if not _is_onboarding_disclosure_active():
		return true
	match str(game_state.onboarding_stage):
		"welcome", "build_furnace", "upgrade_furnace":
			return false
		"deploy_system":
			return key == "projection_gate"
		"watch_host":
			return ["host", "projection_gate", "system_lab"].has(key)
		_:
			return true

func _compute_onboarding_goal() -> String:
	if bool(game_state.first_faith_return_done):
		return "引导目标：完成引导，进入诸天经营"
	if bool(system_manager.has_deployed_system()):
		return "引导目标：观察宿主，等待首次信仰回流"
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	if furnace != null and furnace.level >= 2:
		return "引导目标：打开投射门，把签到系统投放给宿主"
	if furnace != null:
		return "引导目标：积累 15 信仰，将熔炉升至 Lv.2"
	if str(game_state.onboarding_stage) == "welcome":
		return "引导目标：唤醒神域，查看第一步"
	return "引导目标：花费 30 信仰，建造信仰熔炉"

func _on_onboarding_primary_action(stage: String) -> void:
	match stage:
		"build_furnace":
			UIMotion.pop_in(left_panel, 0.0, 0.975, 0.16)
			_on_build_entry_pressed("faith_furnace")
		"upgrade_furnace":
			var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
			if furnace != null:
				UIMotion.pop_in(left_panel, 0.0, 0.975, 0.16)
				controller.select_instance(furnace.instance_id)
				camera.focus_on(GridUtils.get_footprint_center(furnace.grid_position, furnace.size))
		"deploy_system":
			var worlds: Array = world_manager.get_connected_worlds()
			if worlds.is_empty():
				world_panels.open_gate()
			else:
				world_panels.open_host_select(worlds[0].world_id)
		"watch_host":
			_on_quick("host")

func _refresh_right_panel() -> void:
	var instance_id: String = controller.selected_instance_id
	var inst: BuildingInstance = building_manager.get_building(instance_id) if instance_id != "" else null
	if inst == null:
		UIMotion.hide_now(right_panel)
		return
	if world_panels.visible and world_panels.get_current_panel() == "world_view":
		UIMotion.hide_now(right_panel)
		return
	if not right_panel.visible:
		UIMotion.pop_in(right_panel, 0.0, 0.975, 0.16)
	else:
		right_panel.visible = true
	var def: BuildingDefinition = building_manager.get_definition(inst.building_id)
	detail_name.text = def.display_name if def != null else inst.building_id
	if _detail_desc_label != null:
		_detail_desc_label.text = def.description if def != null else ""
	_detail_preview_tex.texture_normal = BuildingView.get_building_texture(inst.building_id)
	_detail_preview_box.visible = _detail_preview_tex.texture_normal != null
	detail_level.text = "等级：Lv.%d / %d" % [inst.level, def.max_level if def != null else inst.level]
	detail_current.text = "当前效果：%s" % building_manager.get_effect_text(instance_id)
	var next_text: String = building_manager.get_next_level_effect_text(instance_id)
	if next_text != "":
		detail_next.text = "下一级效果：%s" % next_text
	else:
		detail_next.text = "下一级效果：已达最高等级"
	detail_cost.text = "升级所需：%d 信仰" % building_manager.get_upgrade_cost(instance_id)
	var reason: String = building_manager.get_upgrade_block_reason(instance_id)
	detail_reason.text = reason
	detail_reason.visible = reason != ""
	upgrade_button.disabled = reason != ""
	move_button.disabled = false
	var special_names: Dictionary = {
		"observatory": "打开观测台",
		"projection_gate": "打开投射门",
		"system_lab": "打开研究院",
		"ascension_platform": "打开飞升台",
		"celestial_treasury": "打开神庭宝库",
		"training_arena": "打开神庭演武场",
		"divine_barrier": "打开神域结界",
	}
	var special_text: String = str(special_names.get(inst.building_id, ""))
	special_button.visible = special_text != ""
	_detail_preview_tex.disabled = special_text.is_empty()
	_detail_preview_tex.tooltip_text = special_text
	_detail_preview_tex.mouse_default_cursor_shape = Control.CURSOR_ARROW if special_text.is_empty() else Control.CURSOR_POINTING_HAND
	if special_text != "":
		special_button.text = special_text
		special_button.disabled = false

func _on_special_pressed() -> void:
	if not special_button.is_visible_in_tree():
		return
	var inst: BuildingInstance = building_manager.get_building(controller.selected_instance_id) if controller.selected_instance_id != "" else null
	if inst == null:
		return
	world_panels.open_for_building(inst.building_id)

# ---------------------------------------------------------------------------
# 底部操作栏 / 面板
# ---------------------------------------------------------------------------

func _on_build_button_pressed() -> void:
	if left_panel.visible:
		UIMotion.hide_now(left_panel)
	else:
		UIMotion.pop_in(left_panel, 0.0, 0.975, 0.18)

func _on_manage_button_pressed() -> void:
	if manage_panel.visible:
		_close_manage_panel()
	else:
		UIMotion.hide_now(settings_panel)
		_rebuild_manage_list()
		UIMotion.pop_in(manage_panel, 0.0, 0.97, 0.18)

func _on_settings_button_pressed() -> void:
	if settings_panel.visible:
		_close_settings_panel()
	else:
		UIMotion.hide_now(manage_panel)
		UIMotion.pop_in(settings_panel, 0.0, 0.97, 0.18)

func _close_manage_panel() -> void:
	UIMotion.hide_now(manage_panel)

func _close_settings_panel() -> void:
	UIMotion.hide_now(settings_panel)

func _on_ai_settings_pressed() -> void:
	_close_settings_panel()
	world_panels.open_ai_settings()

func _on_save_pressed() -> void:
	if save_manager.save_game():
		_toast("存档成功")
	else:
		_toast("保存失败", true)

func _on_load_pressed() -> void:
	if not save_manager.has_save():
		_toast("没有可读取的存档", true)
		return
	if save_manager.load_game():
		_toast("读取成功")
	else:
		_toast("读取失败：存档不存在或已损坏", true)

func _on_camera_reset_pressed() -> void:
	camera.reset_camera()
	_toast("镜头已复位")

func _on_grid_toggled(pressed: bool) -> void:
	world.grid_overlay.show_grid = pressed
	world.grid_overlay.queue_redraw()

func _on_new_game_pressed() -> void:
	save_manager.new_game(true)
	_onboarding_reveal_all = false
	_refresh_onboarding_disclosure()
	_toast("已开始新游戏")

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		grid_check.button_pressed = not grid_check.button_pressed
		get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# 建筑管理面板
# ---------------------------------------------------------------------------

func _schedule_manage_rebuild() -> void:
	if _rebuild_manage_pending:
		return
	_rebuild_manage_pending = true
	call_deferred("_do_deferred_manage_rebuild")

func _do_deferred_manage_rebuild() -> void:
	_rebuild_manage_pending = false
	if manage_panel.visible:
		_rebuild_manage_list()

func _rebuild_manage_list() -> void:
	for child in manage_list.get_children():
		manage_list.remove_child(child)
		child.queue_free()
	var all: Array[BuildingInstance] = building_manager.get_all_buildings()
	if all.is_empty():
		var empty_label := Label.new()
		empty_label.text = "暂无建筑"
		manage_list.add_child(empty_label)
		return
	for inst in all:
		var def: BuildingDefinition = building_manager.get_definition(inst.building_id)
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var label := Label.new()
		label.text = "%s  Lv.%d" % [def.display_name if def != null else inst.building_id, inst.level]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var select_btn := Button.new()
		select_btn.text = "选中"
		select_btn.custom_minimum_size = Vector2(56, 28)
		select_btn.pressed.connect(_on_manage_select_pressed.bind(inst.instance_id))
		row.add_child(label)
		row.add_child(select_btn)
		manage_list.add_child(row)
	UIMotion.bind_buttons(manage_list)

func _on_manage_select_pressed(instance_id: String) -> void:
	var inst: BuildingInstance = building_manager.get_building(instance_id)
	if inst == null:
		return
	controller.select_instance(instance_id)
	camera.focus_on(GridUtils.get_footprint_center(inst.grid_position, inst.size))
	_close_manage_panel()

# ---------------------------------------------------------------------------
# 提示条
# ---------------------------------------------------------------------------

func _toast(message: String, is_error: bool = false) -> void:
	_toast_token += 1
	var token: int = _toast_token
	toast_label.text = message
	toast_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.48) if is_error else Color(1.0, 0.90, 0.60))
	toast_label.add_theme_stylebox_override("normal", PixelTheme.toast_box(is_error))
	UIMotion.pop_in(toast_label, 0.0, 0.92, 0.14)
	# 定时淡出；使用 token 防止旧计时器提前隐藏新提示
	get_tree().create_timer(2.8).timeout.connect(func():
		if token == _toast_token:
			UIMotion.pop_out(toast_label, 0.0, 0.96, 0.12)
	)

# ---------------------------------------------------------------------------
# 统一刷新
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_top_bar()
	_refresh_build_rows()
	_refresh_right_panel()
	_refresh_combo_list()
	_refresh_goal()
	_refresh_main_line()
	_refresh_time_label()
	_refresh_speed_buttons()
