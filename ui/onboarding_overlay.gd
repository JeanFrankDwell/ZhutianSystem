class_name OnboardingOverlay
extends Control
## 新手引导卡：只呈现当前一步，阶段推进由真实建造、投放与首次回流状态驱动。
## 打开期间暂停时钟；关闭时恢复打开前的暂停状态。跳过只影响呈现，不锁玩法。

signal primary_action_requested(stage: String)
signal reveal_all_requested

const STAGE_CONTENT := {
	"welcome": {
		"progress": "序章",
		"title": "神域初醒",
		"body": "你刚接手一座沉寂的神域。\n\n现在不必认识所有建筑与系统，只需先让第一簇神火燃起。后续功能会随进度逐步展开。",
		"objective": "目标：唤醒神域，查看第一步",
		"action": "唤醒神域",
	},
	"build_furnace": {
		"progress": "第 1 / 4 步",
		"title": "点燃信仰熔炉",
		"body": "左侧建造列表现在只亮起「信仰熔炉」。\n\n建造需要 30 信仰，正好是神域给你的全部启动资源。熔炉会每时辰产出信仰。",
		"objective": "目标：花费 30 信仰，建造信仰熔炉",
		"action": "去建造熔炉",
	},
	"upgrade_furnace": {
		"progress": "第 2 / 4 步",
		"title": "让神火稳定燃烧",
		"body": "熔炉建成后，信仰会随时间自行增长。\n\n选中熔炉，积累 15 信仰并升至 Lv.2。升级后每时辰产出会提高，左侧目标也会同步更新。",
		"objective": "目标：积累 15 信仰，将熔炉升至 Lv.2",
		"action": "查看熔炉",
	},
	"deploy_system": {
		"progress": "第 3 / 4 步",
		"title": "第一次投下系统",
		"body": "神域已赠送一个初始世界与一个待投放的签到系统。\n\n打开投射门，把系统交给一位宿主。你们会从此结缘，他的行动也会开始影响神域。",
		"objective": "目标：把签到系统投放给宿主",
		"action": "前往投射门",
	},
	"watch_host": {
		"progress": "第 4 / 4 步",
		"title": "观察命运流转",
		"body": "进入宿主所在的世界，看看他如何生活、行动与完成任务。\n\n当首次信仰回流抵达神域，你会解锁正常的长期经营节奏。阅读故事时游戏会自动暂停。",
		"objective": "目标：等待首次宿主信仰回流",
		"action": "观察宿主",
	},
	"complete": {
		"progress": "引导完成",
		"title": "诸天已经展开",
		"body": "首次信仰回流已抵达。神域、宿主、系统与诸天世界之间的循环开始运转。\n\n之后可自由经营。想回看完整建筑图鉴，可随时打开「设置 → 新手教程 / 建筑图鉴」。",
		"objective": "从下一步开始，选择属于你的经营节奏",
		"action": "进入诸天",
	},
}

var game_state: Node
var building_manager: Node
var system_manager: Node
var tick_manager: Node

var _dim: ColorRect
var _panel: PanelContainer
var _progress_label: Label
var _title_label: Label
var _body_label: RichTextLabel
var _objective_label: Label
var _primary_button: Button
var _later_button: Button
var _skip_button: Button
var _reveal_button: Button

var _visible_stage: String = ""
var _shown_stage: String = ""
var _dismissed_stage: String = ""
var _sync_queued: bool = false
var _guide_paused_tick: bool = false
var _tick_was_paused: bool = false

func configure(state_node: Node, buildings_node: Node, systems_node: Node, ticks_node: Node) -> void:
	game_state = state_node
	building_manager = buildings_node
	system_manager = systems_node
	tick_manager = ticks_node

func _ready() -> void:
	name = "OnboardingOverlay"
	z_index = 120
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build_ui()
	_connect_signals()
	_queue_sync()

func _connect_signals() -> void:
	if game_state != null:
		game_state.onboarding_changed.connect(_queue_sync)
		game_state.main_progress_changed.connect(_queue_sync)
		game_state.game_loaded.connect(_on_game_loaded)
	if building_manager != null:
		building_manager.building_changed.connect(_queue_sync)
		building_manager.combos_changed.connect(func(_ids: Array): _queue_sync())
	if system_manager != null:
		system_manager.systems_changed.connect(_queue_sync)

func _on_game_loaded() -> void:
	# 新游戏/读档会整体替换时钟状态，旧卡片的暂停标记不能继续沿用。
	_guide_paused_tick = false
	_tick_was_paused = false
	_shown_stage = ""
	_dismissed_stage = ""
	_queue_sync()

func _queue_sync() -> void:
	if _sync_queued:
		return
	_sync_queued = true
	call_deferred("_sync_state")

func _sync_state() -> void:
	_sync_queued = false
	if game_state == null or building_manager == null or system_manager == null:
		return
	if not bool(game_state.is_onboarding_active()):
		if visible:
			_hide_guide(false)
		return
	var derived: String = _derive_stage()
	if _stage_index(derived) > _stage_index(str(game_state.onboarding_stage)):
		game_state.set_onboarding_stage(derived)
	var stage: String = str(game_state.onboarding_stage)
	if stage == _dismissed_stage:
		return
	if stage != _shown_stage or not visible:
		show_stage(stage)

func _derive_stage() -> String:
	var current: String = str(game_state.onboarding_stage)
	if bool(game_state.first_faith_return_done):
		return "complete"
	if bool(system_manager.has_deployed_system()):
		return "watch_host"
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	if furnace != null and furnace.level >= 2:
		return "deploy_system"
	if furnace != null:
		return "upgrade_furnace"
	if current == "welcome" or current == "build_furnace":
		return current
	return "build_furnace"

func _stage_index(stage: String) -> int:
	if game_state == null:
		return -1
	return game_state.ONBOARDING_STAGES.find(stage)

func show_stage(stage: String) -> void:
	if not STAGE_CONTENT.has(stage):
		return
	_visible_stage = stage
	_shown_stage = stage
	var content: Dictionary = STAGE_CONTENT[stage]
	_progress_label.text = str(content["progress"])
	_title_label.text = str(content["title"])
	_body_label.text = str(content["body"])
	_objective_label.text = str(content["objective"])
	_primary_button.text = str(content["action"])
	_later_button.visible = stage != "complete"
	_skip_button.visible = stage != "complete"
	_reveal_button.visible = stage != "complete"
	visible = true
	_pause_tick()
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(_dim, 0.0, 0.12)
		UIMotion.pop_in(_panel, 0.0, 0.965, 0.16)
		_primary_button.grab_focus()

func close_guide() -> void:
	_hide_guide(true)

func _hide_guide(mark_dismissed: bool) -> void:
	if not visible:
		_resume_tick()
		return
	if mark_dismissed:
		_dismissed_stage = _visible_stage
	visible = false
	_resume_tick()

func is_open() -> bool:
	return visible

func get_current_stage() -> String:
	return _visible_stage

func press_primary() -> void:
	var stage: String = _visible_stage
	if stage == "":
		return
	if stage == "welcome":
		_dismissed_stage = ""
		game_state.set_onboarding_stage("build_furnace")
		_hide_guide(false)
		return
	if stage == "complete":
		game_state.complete_onboarding()
		_hide_guide(false)
		return
	_hide_guide(true)
	primary_action_requested.emit(stage)

func _on_skip_pressed() -> void:
	game_state.skip_onboarding()
	_hide_guide(false)

func _on_reveal_pressed() -> void:
	_hide_guide(true)
	reveal_all_requested.emit()

func _pause_tick() -> void:
	if tick_manager == null or _guide_paused_tick:
		return
	_tick_was_paused = bool(tick_manager.is_paused())
	if not _tick_was_paused:
		tick_manager.set_paused(true)
		_guide_paused_tick = true

func _resume_tick() -> void:
	if tick_manager == null or not _guide_paused_tick:
		return
	tick_manager.set_paused(_tick_was_paused)
	_guide_paused_tick = false

func _build_ui() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.01, 0.015, 0.03, 0.78)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(660, 0)
	_panel.add_theme_stylebox_override("panel", PixelTheme.panel_box())
	center.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 20)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	_progress_label = Label.new()
	_progress_label.add_theme_font_size_override("font_size", 13)
	_progress_label.add_theme_color_override("font_color", PixelTheme.JADE)
	column.add_child(_progress_label)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 28)
	_title_label.add_theme_color_override("font_color", PixelTheme.GOLD)
	column.add_child(_title_label)

	_body_label = RichTextLabel.new()
	_body_label.bbcode_enabled = true
	_body_label.fit_content = true
	_body_label.scroll_active = false
	_body_label.custom_minimum_size = Vector2(0, 126)
	_body_label.add_theme_font_size_override("normal_font_size", 16)
	_body_label.add_theme_color_override("default_color", Color(0.90, 0.92, 0.94))
	column.add_child(_body_label)

	var objective_box := PanelContainer.new()
	objective_box.add_theme_stylebox_override("panel", PixelTheme.card_box(10, true))
	column.add_child(objective_box)
	_objective_label = Label.new()
	_objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective_label.add_theme_font_size_override("font_size", 15)
	_objective_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.60))
	objective_box.add_child(_objective_label)

	var utility_row := HBoxContainer.new()
	utility_row.add_theme_constant_override("separation", 10)
	column.add_child(utility_row)
	_reveal_button = Button.new()
	_reveal_button.text = "先查看全部功能"
	_reveal_button.custom_minimum_size = Vector2(156, 34)
	_reveal_button.pressed.connect(_on_reveal_pressed)
	utility_row.add_child(_reveal_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	utility_row.add_child(spacer)
	_later_button = Button.new()
	_later_button.text = "稍后再看"
	_later_button.custom_minimum_size = Vector2(104, 34)
	_later_button.pressed.connect(close_guide)
	utility_row.add_child(_later_button)

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	column.add_child(action_row)
	_skip_button = Button.new()
	_skip_button.text = "跳过新手引导"
	_skip_button.custom_minimum_size = Vector2(132, 42)
	_skip_button.pressed.connect(_on_skip_pressed)
	action_row.add_child(_skip_button)
	var action_spacer := Control.new()
	action_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(action_spacer)
	_primary_button = Button.new()
	_primary_button.custom_minimum_size = Vector2(168, 42)
	_primary_button.add_theme_font_size_override("font_size", 16)
	_primary_button.pressed.connect(press_primary)
	action_row.add_child(_primary_button)

	UIMotion.bind_buttons(self)
