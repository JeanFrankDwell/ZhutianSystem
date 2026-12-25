extends "res://tests/helpers/test_case.gd"

var main: Node
var saves: Node
var game_state: Node
var building_manager: Node
var tick_manager: Node
var ui: Control
var _save_path: String

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	saves = main.get_node("SaveManager")
	_save_path = "user://tdd_hud_%d_%d.json" % [OS.get_process_id(), get_instance_id()]
	saves.save_path = _save_path
	tree.root.add_child(main)
	await tree.process_frame
	main.get_node("AIServiceClient").apply_settings({"enabled": false, "provider": "rule"})
	game_state = main.get_node("GameState")
	building_manager = main.get_node("BuildingManager")
	tick_manager = main.get_node("TickManager")
	ui = main.get_node("UI/MainUI")
	saves.new_game(true)
	tick_manager.set_paused(true)
	await tree.process_frame
	await tree.process_frame

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	if not _save_path.is_empty():
		for suffix in ["", ".tmp", ".bak"]:
			var path: String = _save_path + suffix
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_top_bar_is_scene_authored_and_binds_runtime_state() -> void:
	var top_bar: Control = ui.get_node("TopBar")
	assert_eq(top_bar.scene_file_path, "res://ui/hud/top_bar.tscn", "顶栏应由独立场景保存布局")
	assert_true(top_bar.has_method("bind"), "顶栏场景根应提供数据绑定入口")

func test_top_bar_buttons_change_clock_state_and_refresh_display() -> void:
	var top_bar: TopBarView = ui.get_node("TopBar")
	tick_manager.set_tick_state(3, tick_manager.tick_interval - 0.5)
	game_state.add_faith(12)
	top_bar.speed2_button.pressed.emit()
	await tree.process_frame
	assert_false(tick_manager.is_paused(), "选择 2× 后应恢复运行")
	assert_eq(tick_manager.get_speed(), 2)
	assert_eq(top_bar.faith_label.text, "信仰 42")
	assert_eq(top_bar.production_label.text, "每时辰 +%d" % building_manager.get_total_production())
	assert_eq(top_bar.domain_label.text, "神域 Lv.%d" % building_manager.get_domain_level())
	assert_true(top_bar.time_label.text.contains("神历 1 日 03:00"), "时间按当前时辰显示：" + top_bar.time_label.text)
	assert_true(top_bar.time_label.text.contains("2×速"))
	top_bar.pause_button.pressed.emit()
	await tree.process_frame
	assert_true(tick_manager.is_paused())
	assert_eq(top_bar.pause_button.text, "继续")
	assert_true(top_bar.time_label.text.contains("暂停"))

func test_bottom_bar_is_scene_authored_and_forwards_each_action_once() -> void:
	var bottom_bar: BottomBarView = ui.get_node("BottomBar")
	assert_eq(bottom_bar.scene_file_path, "res://ui/hud/bottom_bar.tscn", "底栏应由独立场景保存布局")
	assert_true(bottom_bar.has_method("bind"), "底栏应通过绑定显示可用状态")
	var events: Array[String] = []
	bottom_bar.action_requested.connect(func(action: String) -> void: events.append(action))
	for button: Button in [
		bottom_bar.build_button, bottom_bar.manage_button, bottom_bar.save_button,
		bottom_bar.load_button, bottom_bar.settings_button, bottom_bar.camera_reset_button,
	]:
		button.pressed.emit()
	assert_eq(events, ["build", "manage", "save", "load", "settings", "camera_reset"], "每个按钮只发一次对应意图")

func test_settings_panel_scene_collects_tutorial_and_grid_intents() -> void:
	var panel: SettingsPanelView = ui.get_node("SettingsPanel")
	assert_eq(panel.scene_file_path, "res://ui/hud/settings_panel.tscn", "设置面板应独立为场景")
	assert_true(panel.has_method("bind"), "设置面板应绑定网格和存档状态")
	var grid_events: Array[bool] = []
	panel.grid_toggled.connect(func(enabled: bool) -> void: grid_events.append(enabled))
	panel.bind({"show_grid": true})
	assert_true(panel.grid_check.button_pressed)
	panel.grid_check.button_pressed = false
	await tree.process_frame
	assert_eq(grid_events, [false], "网格勾选只发出一次当前值")
	assert_false(main.get_node("World").grid_overlay.show_grid)
	panel.visible = true
	panel.settings_close_button.pressed.emit()
	await tree.process_frame
	assert_false(panel.visible)
	panel.tutorial_button.pressed.emit()
	await tree.process_frame
	var tutorial: Node = ui.get_node("TutorialOverlay")
	assert_true(tutorial.is_open(), "教程入口应打开原有图鉴")

func test_manage_panel_scene_reuses_rows_and_forwards_current_instance() -> void:
	var panel: ManagePanelView = ui.get_node("ManagePanel")
	assert_eq(panel.scene_file_path, "res://ui/hud/manage_panel.tscn", "建筑管理应独立为场景")
	assert_true(panel.has_method("bind"), "管理面板应绑定实例列表")
	var presenter := BuildingHudPresenter.new()
	presenter.setup(building_manager)
	var items: Array[Dictionary] = presenter.get_manage_items()
	assert_true(items.size() >= 4, "正式开局已有初始建筑")
	panel.bind({"items": items})
	var first_id: String = str(items[0].get("instance_id", ""))
	var first_row: BuildingManageRow = panel.get_row(first_id)
	assert_true(first_row != null, "列表按实例 ID 建行")
	if first_row == null:
		return
	assert_eq(first_row.scene_file_path, "res://ui/components/building_manage_row.tscn")
	var instance_before: int = first_row.get_instance_id()
	panel.bind({"items": items})
	assert_eq(panel.get_row(first_id).get_instance_id(), instance_before, "同实例刷新复用行")
	var selected: Array[String] = []
	panel.select_requested.connect(func(instance_id: String) -> void: selected.append(instance_id))
	first_row.select_button.pressed.emit()
	assert_eq(selected, [first_id], "按钮提交当前实例 ID，不提交行位置")
	panel.bind({"items": []})
	assert_true(panel.empty_label.visible)
	assert_true(panel.get_row(first_id) == null, "移除的实例不会残留在界面")

func test_building_detail_scene_binds_preview_actions_and_block_reason() -> void:
	var detail: BuildingDetailView = ui.get_node("RightPanel")
	assert_eq(detail.scene_file_path, "res://ui/hud/building_detail.tscn", "选中建筑详情应独立为场景")
	assert_true(detail.has_method("bind"), "详情场景应接受 Presenter 数据")
	var presenter := BuildingHudPresenter.new()
	presenter.setup(building_manager)
	var temple: BuildingInstance = building_manager.get_instance_by_building_id("main_temple")
	assert_true(temple != null, "正式开局应自带主神殿")
	if temple == null:
		return
	assert_true(game_state.spend_faith(game_state.faith), "清空升级资源")
	var data: Dictionary = presenter.get_detail_data(temple.instance_id)
	assert_false(bool(data.get("can_upgrade", true)))
	assert_eq(str(data.get("reason", "")), str(building_manager.get_upgrade_block_reason(temple.instance_id)))
	assert_true(str(data.get("reason", "")) != "", "当前状态应显示管理器返回的阻塞原因")
	detail.bind(data)
	assert_eq(detail.detail_name.text, "主神殿")
	assert_eq(detail.detail_level.text, str(data.get("level_text", "")))
	assert_eq(detail.detail_current.text, str(data.get("current_text", "")))
	assert_eq(detail.detail_next.text, str(data.get("next_text", "")))
	assert_eq(detail.detail_cost.text, str(data.get("cost_text", "")))
	assert_true(detail.detail_reason.visible, "存在阻塞原因时显示原因")
	assert_eq(detail.detail_reason.text, str(data.get("reason", "")))
	assert_true(detail.upgrade_button.disabled, "管理器给出阻塞原因时禁用升级")
	assert_false(detail.special_button.visible, "普通建筑不声明特殊功能入口")
	assert_true(detail.preview_button.disabled, "普通建筑禁用预览入口")
	var events: Array[String] = []
	detail.close_requested.connect(func() -> void: events.append("close"))
	detail.upgrade_requested.connect(func() -> void: events.append("upgrade"))
	detail.move_requested.connect(func() -> void: events.append("move"))
	detail.special_requested.connect(func() -> void: events.append("special"))
	detail.close_button.pressed.emit()
	detail.upgrade_button.pressed.emit()
	detail.move_button.pressed.emit()
	assert_eq(events, ["close", "upgrade", "move"])

	var observatory: BuildingInstance = building_manager.get_instance_by_building_id("observatory")
	detail.bind(presenter.get_detail_data(observatory.instance_id))
	assert_true(detail.special_button.visible, "观测台显示功能入口")
	assert_eq(detail.special_button.text, "打开观测台")
	assert_false(detail.preview_button.disabled, "观测台预览可打开功能页")
	detail.preview_button.pressed.emit()
	assert_eq(events, ["close", "upgrade", "move", "special"], "预览与功能按钮只提交一次特殊操作")

func test_build_hud_panel_is_scene_authored_and_keeps_goal_and_cards_together() -> void:
	var panel: Control = ui.get_node("LeftPanel")
	assert_eq(panel.scene_file_path, "res://ui/hud/build_panel.tscn", "建造面板应由独立场景保存")
	assert_true(panel.has_method("bind_cards"), "建造面板应接收最新卡片数据")

func test_quick_access_scene_is_fixed_and_forwards_current_key() -> void:
	var shortcuts: QuickAccessView = ui.get_node_or_null("QuickAccess")
	assert_true(shortcuts != null, "快捷入口应位于主界面")
	if shortcuts == null:
		return
	assert_eq(shortcuts.scene_file_path, "res://ui/hud/quick_access.tscn", "快捷入口应由场景保存")
	assert_true(shortcuts.has_method("bind"), "快捷入口应绑定披露与建筑状态")
	assert_false(shortcuts.visible, "未完成欢迎卡前不显示快捷入口")
	game_state.complete_onboarding()
	await tree.process_frame
	assert_true(shortcuts.visible, "引导结束后恢复快捷入口")
	var visible_keys: Array[String] = []
	for key in QuickAccessPresenter.QUICK_KEYS:
		var button: Button = shortcuts.get_button(key)
		assert_true(button != null, "场景应预先包含入口 " + key)
		if button != null and button.visible:
			visible_keys.append(key)
	assert_eq(visible_keys, QuickAccessPresenter.QUICK_KEYS, "完整 HUD 按固定顺序显示全部入口")
	assert_eq(shortcuts.get_button("host").text, "宿主世界")
	assert_eq(shortcuts.get_button("artifacts").text, "神器收藏")
	assert_eq(shortcuts.get_button("faith_furnace"), null, "快捷入口不包含未列入场景的熔炉按钮")
	var events: Array[String] = []
	shortcuts.quick_requested.connect(func(key: String) -> void: events.append(key))
	shortcuts.get_button("artifacts").pressed.emit()
	await tree.process_frame
	assert_eq(events, ["artifacts"], "按钮只提交当前键一次")

func test_quick_access_redocks_to_top_right_after_parent_layout_change() -> void:
	var shortcuts: QuickAccessView = ui.get_node("QuickAccess")
	game_state.complete_onboarding()
	await tree.process_frame
	shortcuts.set_anchors_preset(Control.PRESET_TOP_LEFT)
	shortcuts.offset_left = 12.0
	shortcuts.offset_right = 153.0
	shortcuts.offset_top = 98.0
	shortcuts.offset_bottom = 98.0
	ui.resized.emit()
	await tree.process_frame
	assert_eq(shortcuts.anchor_left, 1.0, "宿主世界快捷列应重新停靠右侧")
	assert_eq(shortcuts.anchor_right, 1.0, "快捷列右锚点应固定在父级右侧")
	var expected_right: float = ui.get_global_rect().end.x - 16.0
	var actual_right: float = shortcuts.get_global_rect().end.x
	assert_true(absf(actual_right - expected_right) <= 0.5,
		"快捷列右缘应保持 16px 边距：期望 %.1f，实际 %.1f" % [expected_right, actual_right])

func test_tutorial_overlay_shell_is_scene_authored_and_pages_still_navigate() -> void:
	game_state.complete_onboarding()
	var tutorial: Control = ui.get_node("TutorialOverlay")
	assert_eq(tutorial.scene_file_path, "res://ui/tutorial_overlay.tscn", "图鉴浮层应由场景保存固定外壳")
	tutorial.open_tutorial(0, "faith_furnace")
	await tree.process_frame
	assert_true(tutorial.is_open())
	assert_true(tutorial.get_current_page_title().contains("信仰熔炉"))
	var page_count: int = tutorial.get_page_count()
	assert_true(page_count >= 10)
	var next_button: Button = tutorial.find_child("NextButton", true, false)
	var before_title: String = tutorial.get_current_page_title()
	assert_true(next_button != null)
	if next_button != null:
		next_button.pressed.emit()
		assert_true(tutorial.get_current_page_title() != before_title, "下一步切到后一页")

func test_onboarding_overlay_scene_keeps_primary_and_skip_actions() -> void:
	var onboarding: Control = ui.get_node("OnboardingOverlay")
	assert_eq(onboarding.scene_file_path, "res://ui/onboarding_overlay.tscn", "引导卡应由独立场景保存")
	assert_true(onboarding.is_open())
	assert_eq(onboarding.get_current_stage(), "welcome")
	onboarding.close_guide()
	await tree.process_frame
	assert_false(onboarding.is_open())
	assert_true(tick_manager.is_paused(), "测试夹具原先暂停时关闭卡片仍保持暂停")
	tick_manager.set_paused(false)
	onboarding.show_stage("welcome")
	await tree.process_frame
	assert_true(tick_manager.is_paused(), "打开引导卡会暂停运行中的时钟")
	onboarding.close_guide()
	await tree.process_frame
	assert_false(tick_manager.is_paused(), "原先运行的时钟在关闭卡片后恢复")
