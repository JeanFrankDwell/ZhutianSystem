extends Control
## 主界面（模拟经营 HUD）：只负责显示数据与提交操作请求，不直接修改游戏数据。
## 地图（World）占据中央主画面；本 UI 使用全屏锚点 + 容器自适应 1280x720 / 1920x1080。
## UI 面板的鼠标事件由 Control 拦截，不会穿透到地图（地图交互走 _unhandled_input）。
## 所有刷新均由信号驱动（resource_changed / building_changed / combos_changed /
## game_loaded / tick / selection_changed / mode_changed），不在 _process 中刷新数据。

const CONFIG_PATH := "res://data/game_config.json"
const TutorialOverlayScene := preload("res://ui/tutorial_overlay.tscn")
const OnboardingOverlayScene := preload("res://ui/onboarding_overlay.tscn")
const BuildPanelPresenterScript := preload("res://ui/presenters/build_panel_presenter.gd")
const TopBarPresenterScript := preload("res://ui/presenters/top_bar_presenter.gd")
const BuildingHudPresenterScript := preload("res://ui/presenters/building_hud_presenter.gd")
const QuickAccessPresenterScript := preload("res://ui/presenters/quick_access_presenter.gd")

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
@onready var quick_access: QuickAccessView = $QuickAccess

# 顶部资源栏
@onready var top_bar: TopBarView = $TopBar

# 左侧面板
@onready var left_panel: BuildPanelView = $LeftPanel

# 右侧建筑详情
@onready var right_panel: BuildingDetailView = $RightPanel

# 顶部 / 底部
@onready var bottom_bar: BottomBarView = $BottomBar

# 建筑管理面板
@onready var manage_panel: ManagePanelView = $ManagePanel

# 设置面板
@onready var settings_panel: SettingsPanelView = $SettingsPanel
@onready var settings_overlay: ColorRect = $SettingsOverlay

# 提示条
@onready var toast_label: Label = $ToastLabel

# 旧测试和流程脚本使用的公开节点别名；真实控件归各 HUD 场景所有。
@onready var faith_label: Label = top_bar.faith_label
@onready var goal_label: Label = left_panel.goal_label
@onready var main_line_label: Label = left_panel.main_line_label
@onready var onboarding_reveal_button: Button = left_panel.reveal_button
@onready var category_bar: HBoxContainer = left_panel.category_bar
@onready var combo_list: VBoxContainer = left_panel.combo_list
@onready var detail_name: Label = right_panel.detail_name
@onready var detail_level: Label = right_panel.detail_level
@onready var special_button: Button = right_panel.special_button
@onready var move_button: Button = right_panel.move_button
@onready var _detail_preview_box: PanelContainer = right_panel.preview_box
@onready var _detail_preview_tex: TextureButton = right_panel.preview_button
@onready var _shortcuts: VBoxContainer = quick_access

var _categories: Array = []
var _selected_category: String = "all"
var _hours_per_tick: int = 1
var _hours_per_day: int = 24
var _build_rows: Array[Dictionary] = []
var _build_presenter: RefCounted = null
var _top_bar_presenter: TopBarPresenter = null
var _building_hud_presenter: BuildingHudPresenter = null
var _quick_presenter: QuickAccessPresenter = null
var _last_combo_ids: Array = []
var _toast_token: int = 0
var _rebuild_manage_pending: bool = false
var _tutorial: Control = null
var _onboarding: Control = null
var _onboarding_reveal_all: bool = false
var _build_rate_timer: float = 0.0

func _ready() -> void:
	theme = _build_theme()
	_load_config()
	_connect_signals()
	_setup_buttons()
	AudioManager.set_base_bgm("world")
	_top_bar_presenter = TopBarPresenterScript.new()
	_top_bar_presenter.setup(game_state, building_manager, tick_manager, _hours_per_tick, _hours_per_day)
	_build_presenter = BuildPanelPresenterScript.new()
	_build_presenter.setup(building_manager)
	_building_hud_presenter = BuildingHudPresenterScript.new()
	_building_hud_presenter.setup(building_manager)
	_quick_presenter = QuickAccessPresenterScript.new()
	_quick_presenter.setup(building_manager, Callable(self, "_is_quick_entry_disclosed"))
	_build_category_buttons()
	_setup_goal_panel()
	_setup_tutorial()
	var notice := preload("res://ui/hud/host_notice.gd").new()
	notice.name = "HostNotice"
	add_child(notice)
	var divine := preload("res://ui/hud/divine_help.gd").new()
	divine.name = "DivineHelp"
	add_child(divine)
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

var _goal_panel: PanelContainer
var _catalog_open := false
var _next_action := Button.new()
var _investment := Button.new()
var _investment_id := ""

func _setup_goal_panel() -> void:
	_goal_panel = PanelContainer.new()
	_goal_panel.name = "CurrentGoal"
	_goal_panel.add_theme_stylebox_override("panel", PixelTheme.panel_box())
	add_child(_goal_panel)
	move_child(_goal_panel, left_panel.get_index())
	_goal_panel.position = Vector2(12, 82)
	_goal_panel.size = Vector2(332, 0)
	var column := VBoxContainer.new()
	column.name = "VBox"
	_goal_panel.add_child(column)
	var source := goal_label.get_parent()
	for entry in [source.get_node("GoalTitle"), goal_label, main_line_label, onboarding_reveal_button]:
		entry.reparent(column, false)
	_next_action.name = "NextAction"
	_next_action.custom_minimum_size.y = 32
	_next_action.pressed.connect(_follow_goal)
	column.add_child(_next_action)
	_investment.name = "Investment"
	_investment.custom_minimum_size.y = 32
	_investment.pressed.connect(_open_investment)
	column.add_child(_investment)
	game_state.main_progress_changed.connect(_refresh_investment)
	_goal_panel.minimum_size_changed.connect(_layout_goal)
	_layout_goal()
	left_panel.hide()

func _layout_goal() -> void:
	_goal_panel.size.y = _goal_panel.get_combined_minimum_size().y
	left_panel.offset_top = _goal_panel.position.y + _goal_panel.size.y + 6

func _show_catalog(open: bool) -> void:
	_catalog_open = open
	if open:
		UIMotion.pop_in(left_panel, 0.0, 0.975, 0.16)
	else:
		UIMotion.hide_now(left_panel)

func _build_shortcuts() -> void:
	quick_access.quick_requested.connect(_on_quick)
	right_panel.visibility_changed.connect(_refresh_shortcuts)
	world_panels.visibility_changed.connect(_refresh_shortcuts)
	building_manager.building_changed.connect(_refresh_shortcuts)
	_refresh_shortcuts()

func _play_intro_motion() -> void:
	if DisplayServer.get_name() == "headless":
		return
	UIMotion.pop_in(top_bar, 0.0, 0.985, 0.18)
	UIMotion.pop_in(_goal_panel, 0.02, 0.975, 0.2)
	UIMotion.pop_in(bottom_bar, 0.04, 0.975, 0.2)
	if quick_access.visible:
		UIMotion.pop_in(quick_access, 0.06, 0.98, 0.18)

func _refresh_shortcuts() -> void:
	if quick_access == null or _quick_presenter == null:
		return
	var panel_available: bool = top_bar.visible and not right_panel.visible and not world_panels.visible
	quick_access.bind(_quick_presenter.get_view_data(panel_available))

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
		_show_catalog(true)
		_on_build_entry_pressed(key)

func _style_toast() -> void:
	# 提示条：像素风卷轴牌匾
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 15)
	toast_label.add_theme_stylebox_override("normal", PixelTheme.toast_box(false))

func _setup_pixel_layout() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# 像素边框更厚：左右面板和提示条下移，避免被顶栏遮挡
	_layout_goal()
	right_panel.offset_top = 86.0
	toast_label.offset_top = 94.0
	toast_label.offset_bottom = 134.0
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
	quest_manager.quest_rewarded.connect(_on_quest_rewarded)
	top_bar.pause_requested.connect(_on_pause_pressed)
	top_bar.speed_cycle_requested.connect(_on_speed_cycle_requested)

func _setup_buttons() -> void:
	bottom_bar.action_requested.connect(_on_bottom_action_requested)
	right_panel.close_requested.connect(_on_detail_close_pressed)
	right_panel.upgrade_requested.connect(_on_upgrade_pressed)
	right_panel.move_requested.connect(_on_move_pressed)
	right_panel.special_requested.connect(_on_special_pressed)
	left_panel.category_requested.connect(_on_category_pressed)
	left_panel.build_requested.connect(_on_build_entry_pressed)
	left_panel.help_requested.connect(_open_tutorial_for_building)
	left_panel.reveal_requested.connect(_on_onboarding_reveal_pressed)
	manage_panel.close_requested.connect(_close_manage_panel)
	manage_panel.select_requested.connect(_on_manage_select_pressed)
	settings_panel.close_requested.connect(_on_settings_close_requested)
	settings_panel.tutorial_requested.connect(_on_tutorial_button_pressed)
	settings_panel.ai_settings_requested.connect(_on_ai_settings_pressed)
	settings_panel.grid_toggled.connect(_on_grid_toggled)
	settings_panel.new_game_requested.connect(_on_new_game_pressed)
	settings_panel.save_requested.connect(_on_save_pressed)
	settings_panel.load_requested.connect(_on_load_pressed)
	settings_panel.music_volume_changed.connect(_on_music_volume_changed)
	settings_panel.sfx_volume_changed.connect(_on_sfx_volume_changed)
	settings_overlay.gui_input.connect(_on_settings_overlay_gui_input)
	settings_panel.bind({
		"show_grid": world.grid_overlay.show_grid,
		"music_volume": AudioManager.get_music_volume(),
		"sfx_volume": AudioManager.get_sfx_volume(),
	})
	right_panel.visible = false
	manage_panel.visible = false
	settings_panel.visible = false
	settings_overlay.visible = false

func _on_bottom_action_requested(action: String) -> void:
	match action:
		"build":
			_on_build_button_pressed()
		"manage":
			_on_manage_button_pressed()
		"save":
			_on_save_pressed()
		"load":
			_on_load_pressed()
		"settings":
			_on_settings_button_pressed()
		"camera_reset":
			_on_camera_reset_pressed()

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
	_refresh_goal()

func _on_world_view_opened(opened: bool) -> void:
	_set_hud_visible(not opened)

func _set_hud_visible(shown: bool) -> void:
	_goal_panel.visible = shown
	if shown:
		top_bar.visible = true
		left_panel.visible = _catalog_open
		bottom_bar.visible = true
	_refresh_shortcuts()
	if not shown:
		UIMotion.dismiss(top_bar, Callable(), 0.0, 0.985, 0.12)
		UIMotion.dismiss(left_panel, Callable(), 0.0, 0.98, 0.12)
		UIMotion.dismiss(bottom_bar, Callable(), 0.0, 0.98, 0.12)
		UIMotion.dismiss(right_panel, Callable(), 0.0, 0.98, 0.12)
		UIMotion.dismiss(manage_panel, Callable(), 0.0, 0.97, 0.12)
		_close_settings_panel()
		UIMotion.dismiss(toast_label, Callable(), 0.0, 0.96, 0.12)
	else:
		UIMotion.pop_in(top_bar, 0.0, 0.99, 0.16)
		_show_catalog(_catalog_open)
		UIMotion.pop_in(bottom_bar, 0.04, 0.98, 0.18)
		_refresh_right_panel()

func _category_exists(category_id: String) -> bool:
	for category in _categories:
		if typeof(category) == TYPE_DICTIONARY and str(category.get("id", "")) == category_id:
			return true
	return false

func _ensure_valid_category() -> void:
	if _selected_category == "" or not _category_exists(_selected_category):
		_selected_category = "all" if _category_exists("all") else (str(_categories[0].get("id", "all")) if not _categories.is_empty() else "all")

func _reset_transient_ui_state() -> void:
	if controller.is_in_build_mode() or controller.is_in_move_mode():
		controller.cancel_current()
	controller.select_instance("")
	_ensure_valid_category()
	_onboarding_reveal_all = false
	UIMotion.hide_now(right_panel)
	UIMotion.hide_now(manage_panel)
	UIMotion.hide_now(settings_panel)
	UIMotion.hide_now(settings_overlay)

func _on_game_loaded() -> void:
	_reset_transient_ui_state()
	_show_catalog(false)
	_build_category_buttons()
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
	if right_panel.visible and not UIMotion.is_dismissing(right_panel):
		UIMotion.pop_in(right_panel, 0.0, 0.985, 0.14)

func _on_mode_changed(mode: int, info: Dictionary) -> void:
	if mode == controller.Mode.BUILD:
		_toast("建造模式：左键确认建造，右键或 Esc 取消")
	elif mode == controller.Mode.MOVE:
		_toast("移动模式：左键确认移动，右键或 Esc 取消")

func _on_action_succeeded(action: String, message: String) -> void:
	# 用事件类型而非中文提示选择音效，避免文案调整影响反馈。
	match action:
		"build":
			_show_catalog(false)
			AudioManager.play_sfx("build")
		"move":
			AudioManager.play_sfx("ui_confirm")
		"cancel":
			AudioManager.play_sfx("ui_back")
	_toast(message)

func _on_action_failed(message: String) -> void:
	_toast(message, true)

func _on_quest_rewarded(_quest_instance: Dictionary, _settlement_id: String) -> void:
	AudioManager.play_sfx("reward")

# ---------------------------------------------------------------------------
# 顶部：资源 / 时间 / 速度
# ---------------------------------------------------------------------------

func _on_pause_pressed() -> void:
	_top_bar_presenter.toggle_pause()
	_refresh_top_bar()

func _on_speed_cycle_requested() -> void:
	_top_bar_presenter.cycle_speed()
	_refresh_top_bar()

func _refresh_top_bar() -> void:
	top_bar.bind(_top_bar_presenter.get_view_data())

func _refresh_time_label() -> void:
	_refresh_top_bar()

func _refresh_speed_buttons() -> void:
	_refresh_top_bar()

# ---------------------------------------------------------------------------
# 左侧：目标 / 分类 / 建造列表 / 组合
# ---------------------------------------------------------------------------

const GOAL_CAPTIONS := {
	"choose": "挑选宿主",
	"build": "建造熔炉",
	"upgrade": "查看熔炉",
	"host": "观察宿主",
	"catalog": "打开建造",
	"ascend": "前往飞升台",
	"explore": "探索世界",
	"gate": "前往投射门",
	"expand": "查看投射门升级",
	"lab": "前往研究院",
	"treasury": "查看宝库",
	"arena": "前往演武场",
	"barrier": "查看神域结界",
}

func _recovery_action() -> String:
	if system_manager.has_deployed_system():
		return ""
	for world_state: WorldInstance in world_manager.get_connected_worlds():
		var prior := world_state.focus_host()
		if prior == null or prior.alive:
			continue
		if building_manager.get_instance_by_building_id("faith_furnace") == null:
			return "build"
		if system_manager.get_idle_researched_systems().is_empty() and system_manager.get_researching_system() == null:
			return "lab"
		for candidate: WorldInstance in world_manager.get_connected_worlds():
			if candidate.focus_host() == null:
				return "gate"
		if world_manager.get_connected_count() >= building_manager.get_world_capacity():
			return "expand"
		return "explore"
	return ""

func _goal_action() -> String:
	var recovery := _recovery_action()
	if recovery != "":
		return recovery
	if game_state.is_onboarding_active():
		match game_state.onboarding_stage:
			"welcome", "choose_host", "deploy_system":
				return "choose"
			"watch_host":
				return "host"
			"build_furnace", "return_build":
				return "build"
			"upgrade_furnace", "return_upgrade":
				return "upgrade"
	if building_manager.get_instance_by_building_id("faith_furnace") == null:
		return "build"
	match main_line_manager.get_current_step_id():
		"upgrade_furnace", "accumulate_faith":
			return "upgrade"
		"build_ascension_platform", "build_celestial_treasury", "build_training_arena", "build_divine_barrier", "build_observatory", "build_projection_gate", "build_system_lab":
			return "catalog"
		"raise_first_ascended_host", "first_faith_return", "complete_first_host_quest":
			return "host"
		"first_ascension_invite", "first_ascension_complete", "meet_first_ascended":
			return "ascend"
		"discover_world":
			return "explore"
		"deploy_system":
			return "gate"
		"research_checkin_system":
			return "lab"
		"first_equipment_obtained":
			return "treasury"
		"first_defense_formation":
			return "arena"
		"repel_void_scout", "complete_second_defense", "defeat_demon_overlord":
			return "barrier"
	return ""

func _follow_goal() -> void:
	match _goal_action():
		"choose": _on_onboarding_primary_action("deploy_system")
		"build": _on_onboarding_primary_action("build_furnace")
		"upgrade": _on_onboarding_primary_action("upgrade_furnace")
		"host": _on_quick("host")
		"catalog": _show_catalog(true)
		"ascend": world_panels.open_ascension_platform()
		"explore": world_panels.open_observatory()
		"gate": world_panels.open_gate()
		"expand":
			var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
			if gate != null:
				controller.select_instance(gate.instance_id)
				camera.focus_on(GridUtils.get_footprint_center(gate.grid_position, gate.size))
		"lab": world_panels.open_lab()
		"treasury": world_panels.open_celestial_treasury()
		"arena": world_panels.open_training_arena()
		"barrier": world_panels.open_divine_barrier()

func _refresh_investment() -> void:
	_investment_id = ""
	_investment.hide()
	if game_state.is_onboarding_active() or not game_state.first_faith_return_done:
		return
	var temple: BuildingInstance = building_manager.get_instance_by_building_id("main_temple")
	var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
	var target: BuildingInstance
	if temple != null and temple.level < 2:
		target = temple
	elif building_manager.get_instance_by_building_id("ascension_platform") == null:
		if building_manager.can_build("ascension_platform"):
			_investment_id = "ascension_platform"
			_investment.text = "建造飞升台 · %d 信仰" % building_manager.get_definition(_investment_id).base_cost
			_investment.show()
		return
	elif gate != null and world_manager.get_connected_count() >= building_manager.get_world_capacity():
		target = gate
	elif system_manager.can_start_research("checkin_system") and system_manager.get_idle_researched_systems().is_empty():
		_investment_id = "system_lab"
		_investment.text = "研发下一套系统"
		_investment.show()
	if target != null and building_manager.can_upgrade(target.instance_id):
		_investment_id = target.building_id
		_investment.text = "升级%s · %d 信仰" % [building_manager.get_definition(target.building_id).display_name, building_manager.get_upgrade_cost(target.instance_id)]
		_investment.show()

func _open_investment() -> void:
	if _investment_id == "system_lab":
		world_panels.open_lab()
	elif _investment_id == "ascension_platform":
		_on_build_entry_pressed(_investment_id)
	else:
		var target: BuildingInstance = building_manager.get_instance_by_building_id(_investment_id)
		if target != null:
			controller.select_instance(target.instance_id)
			camera.focus_on(GridUtils.get_footprint_center(target.grid_position, target.size))

func _refresh_goal() -> void:
	_refresh_investment()
	_next_action.text = GOAL_CAPTIONS.get(_goal_action(), "")
	_next_action.visible = not _next_action.text.is_empty()
	var goal_text: String = _compute_goal()
	var changed: bool = left_panel.goal_label.text != goal_text
	var tooltip_text: String = ""
	if not _is_onboarding_disclosure_active():
		var current: Dictionary = main_line_manager.get_current_step()
		if not current.is_empty():
			tooltip_text = str(current.get("description", ""))
	left_panel.bind_goal({"goal_text": goal_text, "goal_tooltip": tooltip_text})
	if changed:
		if is_inside_tree():
			UIMotion.pop_in(left_panel.goal_label, 0.0, 0.99, 0.14)

func _compute_goal() -> String:
	var recovery := _recovery_action()
	if recovery != "":
		return "宿主已故，重新结缘 · " + str(GOAL_CAPTIONS[recovery])
	if _is_onboarding_disclosure_active():
		return _compute_onboarding_goal()
	var current: Dictionary = main_line_manager.get_current_step()
	if not current.is_empty():
		return "主线目标：%s" % str(current.get("title", ""))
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
	left_panel.bind_categories(_categories, _selected_category)

func _on_category_pressed(category_id: String) -> void:
	if not _category_exists(category_id):
		_selected_category = "all" if _category_exists("all") else (str(_categories[0].get("id", "all")) if not _categories.is_empty() else "all")
	else:
		_selected_category = category_id
	_build_category_buttons()
	_rebuild_build_list()

func _rebuild_build_list() -> void:
	var ids: Array[String] = _build_presenter.get_visible_building_ids(_selected_category, Callable(self, "_is_building_disclosed"))
	var entries: Array[Dictionary] = []
	for building_id in ids:
		entries.append(_build_presenter.get_card_data(building_id))
	left_panel.bind_cards(entries)
	_build_rows = left_panel.get_build_rows()

func _refresh_build_rows() -> void:
	var entries: Array[Dictionary] = []
	for entry in _build_rows:
		var building_id: String = str(entry.get("building_id", ""))
		entries.append(_build_presenter.get_card_data(building_id))
	left_panel.bind_cards(entries)
	_build_rows = left_panel.get_build_rows()


func _on_build_entry_pressed(building_id: String) -> void:
	# 进入建造模式：只切换交互状态，真正的建造在左键确认时统一校验
	controller.start_build(building_id)

func _refresh_combo_list() -> void:
	left_panel.bind_combos(_building_hud_presenter.get_combo_data())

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
		AudioManager.play_sfx("upgrade")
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
	if left_panel == null or left_panel.main_line_label == null:
		return
	var shown: bool = not _is_onboarding_disclosure_active()
	if not shown:
		left_panel.bind_main_line({"main_line_visible": false, "main_line_text": "", "main_line_tooltip": ""})
		return
	var total: int = main_line_manager.STEP_IDS.size()
	var count: int = main_line_manager.get_completed_count()
	var current: Dictionary = main_line_manager.get_current_step()
	var lines: Array[String] = []
	for step in main_line_manager.get_steps():
		var mark: String = "✔" if bool(step.get("completed", false)) else ("▶" if bool(step.get("is_current", false)) else "·")
		lines.append("%s %d. %s" % [mark, int(step.get("step_index", 0)), str(step.get("title", ""))])
	var text: String = ""
	if current.is_empty():
		text = "主线 %d/%d · 全部主线已完成！" % [count, total]
	else:
		text = "主线 %d/%d · 下一步：%s" % [count, total, str(current.get("title", ""))]
	left_panel.bind_main_line({
		"main_line_visible": true,
		"main_line_text": text,
		"main_line_tooltip": "\n".join(lines),
	})

func _setup_tutorial() -> void:
	_tutorial = TutorialOverlayScene.instantiate()
	_tutorial.name = "TutorialOverlay"
	add_child(_tutorial)

func _setup_onboarding() -> void:
	_onboarding = OnboardingOverlayScene.instantiate()
	_onboarding.configure(game_state, building_manager, system_manager, tick_manager)
	_onboarding.primary_action_requested.connect(_on_onboarding_primary_action)
	_onboarding.reveal_all_requested.connect(_on_onboarding_reveal_requested)
	add_child(_onboarding)

func _on_onboarding_changed() -> void:
	_refresh_onboarding_disclosure()

func _on_onboarding_reveal_pressed() -> void:
	_onboarding_reveal_all = not _onboarding_reveal_all
	_show_catalog(_onboarding_reveal_all)
	_refresh_onboarding_disclosure()
	if _onboarding_reveal_all:
		_toast("已展开全部建筑与功能；当前引导目标仍保留")

func _on_onboarding_reveal_requested() -> void:
	_onboarding_reveal_all = true
	_show_catalog(true)
	_refresh_onboarding_disclosure()
	_toast("已展开全部建筑与功能；可从设置回看完整图鉴")

func _refresh_onboarding_disclosure() -> void:
	var active: bool = bool(game_state.is_onboarding_active())
	if not active:
		_onboarding_reveal_all = false
	if _is_onboarding_disclosure_active():
		_selected_category = "all" if _category_exists("all") else _selected_category
	else:
		_ensure_valid_category()
	_build_category_buttons()
	left_panel.bind_disclosure({
		"reveal_visible": active,
		"reveal_text": "收起未到阶段的内容" if _onboarding_reveal_all else "查看全部建筑与功能",
		"categories_visible": not _is_onboarding_disclosure_active(),
	})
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
		"welcome", "choose_host", "build_furnace", "upgrade_furnace", "return_build", "return_upgrade":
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
		"choose_host", "deploy_system":
			return key == "projection_gate"
		"watch_host":
			return ["host", "projection_gate", "system_lab"].has(key)
		_:
			return true

func _compute_onboarding_goal() -> String:
	match game_state.onboarding_stage:
		"welcome", "choose_host":
			return "打开投射门，挑选首位宿主（免费）"
		"return_build":
			return "用 30 信仰建造信仰熔炉"
		"return_upgrade":
			return "积累 15 信仰，升级熔炉"
	if bool(game_state.first_faith_return_done):
		return "引导目标：完成引导，进入诸天经营"
	if bool(system_manager.has_deployed_system()):
		return "引导目标：观察宿主，等待首次信仰回流"
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	if furnace != null and furnace.level >= 2:
		return "引导目标：打开投射门，把签到系统投放给宿主"
	if furnace != null:
		return "引导目标：积累 15 信仰，将熔炉升至 Lv.2"
	return "引导目标：花费 30 信仰，建造信仰熔炉"

func _on_onboarding_primary_action(stage: String) -> void:
	if stage in ["return_build", "return_upgrade"]:
		world_panels._close_all()
	match stage:
		"build_furnace", "return_build":
			_show_catalog(true)
			_on_build_entry_pressed("faith_furnace")
		"upgrade_furnace", "return_upgrade":
			var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
			if furnace != null:
				_show_catalog(true)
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
		UIMotion.dismiss(right_panel, Callable(), 0.0, 0.98, 0.13)
		return
	if world_panels.visible and world_panels.get_current_panel() == "world_view":
		UIMotion.dismiss(right_panel, Callable(), 0.0, 0.98, 0.13)
		return
	if not right_panel.visible or UIMotion.is_dismissing(right_panel):
		UIMotion.pop_in(right_panel, 0.0, 0.975, 0.16)
	else:
		right_panel.visible = true
	right_panel.bind(_building_hud_presenter.get_detail_data(instance_id))

func _on_special_pressed() -> void:
	var inst: BuildingInstance = building_manager.get_building(controller.selected_instance_id) if controller.selected_instance_id != "" else null
	if inst == null:
		return
	if str(_building_hud_presenter.get_detail_data(inst.instance_id).get("special_text", "")) == "":
		return
	world_panels.open_for_building(inst.building_id)

# ---------------------------------------------------------------------------
# 底部操作栏 / 面板
# ---------------------------------------------------------------------------

func _on_build_button_pressed() -> void:
	_show_catalog(not _catalog_open)

func _on_manage_button_pressed() -> void:
	if manage_panel.visible and not UIMotion.is_dismissing(manage_panel):
		AudioManager.play_sfx("ui_back")
		_close_manage_panel()
	else:
		_close_settings_panel()
		_rebuild_manage_list()
		AudioManager.play_sfx("ui_open")
		UIMotion.pop_in(manage_panel, 0.0, 0.97, 0.18)

func _on_settings_button_pressed() -> void:
	if settings_panel.visible and not UIMotion.is_dismissing(settings_panel):
		AudioManager.play_sfx("ui_back")
		_close_settings_panel()
	else:
		UIMotion.dismiss(manage_panel, Callable(), 0.0, 0.97, 0.12)
		settings_panel.bind({
			"show_grid": world.grid_overlay.show_grid,
			"music_volume": AudioManager.get_music_volume(),
			"sfx_volume": AudioManager.get_sfx_volume(),
		})
		AudioManager.play_sfx("ui_open")
		UIMotion.fade_in(settings_overlay, 0.0, 0.16)
		UIMotion.pop_in(settings_panel, 0.0, 0.97, 0.18)

func _close_manage_panel() -> void:
	UIMotion.dismiss(manage_panel, Callable(), 0.0, 0.97, 0.13)

func _close_settings_panel() -> void:
	UIMotion.dismiss(settings_panel, Callable(), 0.0, 0.97, 0.13)
	UIMotion.dismiss(settings_overlay, Callable(), 0.0, 1.0, 0.13)

func _on_settings_close_requested() -> void:
	AudioManager.play_sfx("ui_back")
	_close_settings_panel()

func _on_settings_overlay_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		settings_overlay.accept_event()
		AudioManager.play_sfx("ui_back")
		_close_settings_panel()

func _on_music_volume_changed(value: float) -> void:
	AudioManager.set_music_volume(value, false)
	AudioManager.save_settings_debounced()

func _on_sfx_volume_changed(value: float) -> void:
	AudioManager.set_sfx_volume(value, false)
	AudioManager.save_settings_debounced()

func _on_ai_settings_pressed() -> void:
	_close_settings_panel()
	world_panels.open_ai_settings()

func _on_save_pressed() -> void:
	_close_settings_panel()
	if save_manager.save_game():
		AudioManager.play_sfx("save")
		_toast("存档成功")
	else:
		_toast("保存失败", true)

func _on_load_pressed() -> void:
	_close_settings_panel()
	if not save_manager.has_save():
		_toast("没有可读取的存档", true)
		return
	if save_manager.load_game():
		AudioManager.play_sfx("notify")
		_toast("读取成功")
	else:
		_toast("读取失败：存档不存在或已损坏", true)

func _on_camera_reset_pressed() -> void:
	camera.reset_camera()
	_toast("镜头已复位")

func _on_grid_toggled(pressed: bool) -> void:
	AudioManager.play_sfx("ui_toggle")
	world.grid_overlay.show_grid = pressed
	world.grid_overlay.queue_redraw()
	settings_panel.bind({"show_grid": pressed})

func _on_new_game_pressed() -> void:
	save_manager.new_game(true)
	_onboarding_reveal_all = false
	_refresh_onboarding_disclosure()
	AudioManager.play_sfx("notify")
	_toast("已开始新游戏")

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		var next_enabled: bool = not world.grid_overlay.show_grid
		_on_grid_toggled(next_enabled)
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
	manage_panel.bind({"items": _building_hud_presenter.get_manage_items()})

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
	if is_error:
		AudioManager.play_sfx("ui_error")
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
