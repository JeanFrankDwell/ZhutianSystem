extends "res://tests/helpers/test_case.gd"

var main: Node
var saves: Node
var game_state: Node
var building_manager: Node
var tick_manager: Node
var ui: Control
var controller: Node
var presenter: BuildPanelPresenter
var _save_path: String

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	saves = main.get_node("SaveManager")
	_save_path = "user://tdd_build_panel_%d_%d.json" % [OS.get_process_id(), get_instance_id()]
	saves.save_path = _save_path
	tree.root.add_child(main)
	await tree.process_frame
	main.get_node("AIServiceClient").apply_settings({"enabled": false, "provider": "rule"})
	game_state = main.get_node("GameState")
	building_manager = main.get_node("BuildingManager")
	tick_manager = main.get_node("TickManager")
	ui = main.get_node("UI/MainUI")
	controller = main.get_node("World/BuildModeController")
	saves.new_game(true)
	tick_manager.set_paused(true)
	await tree.process_frame
	await tree.process_frame
	presenter = BuildPanelPresenter.new()
	presenter.setup(building_manager)

func _build_rows() -> Array[Dictionary]:
	return (ui.get_node("LeftPanel") as BuildPanelView).get_build_rows()

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	if not _save_path.is_empty():
		for suffix in ["", ".tmp", ".bak"]:
			var path: String = _save_path + suffix
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_presenter_maps_live_building_state_without_copying_rules() -> void:
	var furnace: Dictionary = presenter.get_card_data("faith_furnace")
	assert_eq(str(furnace.get("building_id", "")), "faith_furnace")
	assert_eq(str(furnace.get("display_name", "")), "信仰熔炉")
	assert_eq(int(furnace.get("cost", -1)), 30, "成本取自当前建筑定义")
	assert_eq(str(furnace.get("effect_text", "")), building_manager.get_preview_effect_text("faith_furnace"))
	assert_false(bool(furnace.get("built", true)), "未建造的熔炉不是已建成")
	assert_true(bool(furnace.get("can_build", false)), "30 信仰且有空地时可开始建造")
	assert_eq(str(furnace.get("reason", "x")), "")
	assert_eq(furnace.get("icon"), BuildingView.get_building_texture("faith_furnace"))

	var temple: Dictionary = presenter.get_card_data("main_temple")
	assert_true(bool(temple.get("built", false)), "唯一建筑已有实例应标记 built")
	assert_false(bool(temple.get("can_build", true)), "已建成的唯一建筑不可再次建造")
	assert_eq(str(temple.get("reason", "")), building_manager.get_build_block_reason("main_temple"), "原因直接沿用管理器结果")

	assert_true(game_state.spend_faith(game_state.faith), "清空可用信仰")
	var blocked: Dictionary = presenter.get_card_data("faith_furnace")
	assert_false(bool(blocked.get("can_build", true)), "信仰不足时不能建造")
	assert_true(str(blocked.get("reason", "")).contains("信仰不足"), "刷新后展示管理器给出的阻塞原因")


func test_presenter_filters_category_and_disclosure_in_definition_order() -> void:
	var definitions: Array = building_manager.get_all_definitions()
	var allowed := {"faith_furnace": true, "system_lab": true, "training_arena": true}
	var expected_all: Array[String] = []
	var expected_production: Array[String] = []
	for def in definitions:
		if not allowed.has(def.id):
			continue
		expected_all.append(def.id)
		if def.category == "production":
			expected_production.append(def.id)
	var disclosed := func(id: String) -> bool: return allowed.has(id)
	assert_eq(presenter.get_visible_building_ids("all", disclosed), expected_all, "全部保留定义顺序")
	assert_eq(presenter.get_visible_building_ids("production", disclosed), expected_production, "分类与披露同时生效")
	assert_eq(presenter.get_visible_building_ids("no_such_category", disclosed), [], "无匹配分类返回空")


func _close_welcome_guide() -> void:
	var onboarding: Node = ui.get_node_or_null("OnboardingOverlay")
	if onboarding != null and onboarding.has_method("is_open") and onboarding.is_open():
		onboarding.close_guide()
		await tree.process_frame

func test_start_button_previews_furnace_without_spending_and_cancel_keeps_resources() -> void:
	await _close_welcome_guide()
	assert_eq(game_state.faith, 30, "正式开局初始信仰")
	assert_eq(building_manager.get_instance_by_building_id("faith_furnace"), null, "开局尚未建造熔炉")
	var rows: Array[Dictionary] = _build_rows()
	assert_eq(rows.size(), 1, "引导披露期只显示信仰熔炉")
	var button: Button = rows[0].get("button", null)
	if button == null and rows[0].get("card", null) != null:
		button = rows[0].card.build_button
	assert_true(button != null, "卡片应提供建造按钮")
	button.pressed.emit()
	await tree.process_frame
	assert_true(controller.is_in_build_mode(), "点击卡片只进入建造预览")
	assert_true(controller.get_ghost() != null, "应创建跟随鼠标的预览")
	assert_eq(game_state.faith, 30, "预览不扣费")
	assert_eq(building_manager.get_instance_by_building_id("faith_furnace"), null, "预览不创建正式建筑")
	controller.cancel_current()
	await tree.process_frame
	assert_false(controller.is_in_build_mode())
	assert_true(controller.get_ghost() == null)
	assert_eq(game_state.faith, 30, "取消不改变资源")

func test_hud_build_rows_are_scene_cards_and_reuse_them_on_refresh() -> void:
	await _close_welcome_guide()
	assert_eq(_build_rows().size(), 1)
	var row: Dictionary = _build_rows()[0]
	var card = row.get("card", null)
	assert_true(card is BuildingCard, "行应引用 BuildingCard 场景实例")
	if card == null:
		return
	assert_eq(card.scene_file_path, "res://ui/components/building_card.tscn")
	var before_id: int = card.get_instance_id()
	game_state.resource_changed.emit()
	await tree.process_frame
	assert_eq(_build_rows().size(), 1)
	var refreshed = _build_rows()[0].get("card", null)
	assert_eq(refreshed.get_instance_id() if refreshed != null else 0, before_id, "资源变化只重绑数据，不替换卡片")

func _find_free_origin(building_id: String, excluded_instance_id: String = "") -> Vector2i:
	for y in range(GridUtils.map_size.y):
		for x in range(GridUtils.map_size.x):
			var origin := Vector2i(x, y)
			if building_id == "system_lab" and excluded_instance_id != "":
				if building_manager.get_move_block_reason(excluded_instance_id, origin) == "":
					return origin
			elif building_manager.get_build_block_reason_at(building_id, origin) == "":
				return origin
	return Vector2i(-1, -1)

func test_occupied_grid_rejects_once_and_free_grid_builds_once() -> void:
	await _close_welcome_guide()
	var controller: Node = main.get_node("World/BuildModeController")
	var furnace_id := "faith_furnace"
	var first_button: Button = _build_rows()[0].get("button", null)
	if first_button == null:
		first_button = _build_rows()[0].card.build_button
	first_button.pressed.emit()
	await tree.process_frame
	assert_true(controller.is_in_build_mode())
	var initial_faith: int = game_state.faith
	var initial_count: int = building_manager.get_all_buildings().size()
	var temple: BuildingInstance = building_manager.get_instance_by_building_id("main_temple")
	controller.set_debug_hover(temple.grid_position)
	assert_false(controller.confirm_current(), "占用格确认必须失败")
	assert_eq(game_state.faith, initial_faith, "失败不扣费")
	assert_true(building_manager.get_instance_by_building_id(furnace_id) == null, "失败不创建建筑")
	assert_true(controller.is_in_build_mode(), "失败后仍可重新选格")
	var origin: Vector2i = _find_free_origin(furnace_id)
	assert_true(origin != Vector2i(-1, -1), "地图应存在可建造空位")
	controller.set_debug_hover(origin)
	assert_true(controller.confirm_current(), "合法确认应建造成功")
	assert_eq(building_manager.get_all_buildings().size(), initial_count + 1)
	assert_eq(game_state.faith, 0, "只扣一次熔炉成本")
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id(furnace_id)
	assert_true(furnace != null)
	if furnace != null:
		assert_eq(furnace.grid_position, origin)
		assert_eq(controller.selected_instance_id, furnace.instance_id)
	assert_false(controller.confirm_current(), "模式退出后的再次确认不重复建造")
	assert_eq(building_manager.get_all_buildings().size(), initial_count + 1)
	assert_eq(game_state.faith, 0)
	controller.clear_debug_hover()

func test_card_click_after_refreshes_builds_current_target_and_help_opens_that_building() -> void:
	await _close_welcome_guide()
	var controller: Node = main.get_node("World/BuildModeController")
	var modes: Array[int] = []
	controller.mode_changed.connect(func(mode: int, _info: Dictionary) -> void: modes.append(mode))
	for i in range(4):
		game_state.resource_changed.emit()
		await tree.process_frame
	var row: Dictionary = _build_rows()[0]
	var card: BuildingCard = row.card
	card.build_button.pressed.emit()
	await tree.process_frame
	assert_eq(modes.count(controller.Mode.BUILD), 1, "一次点击只进入一次建造模式")
	controller.cancel_current()
	modes.clear()
	var presenter := BuildPanelPresenter.new()
	presenter.setup(building_manager)
	card.bind(presenter.get_card_data("main_temple"))
	assert_eq(card.help_button.tooltip_text, "查看「主神殿」的用途与建造提示")
	card.help_button.pressed.emit()
	await tree.process_frame
	var tutorial: TutorialOverlay = ui.get_node("TutorialOverlay")
	assert_true(tutorial.is_open())
	assert_true(tutorial.get_current_page_title().contains("主神殿"), "帮助应打开重新绑定后的建筑")
	assert_false(modes.has(controller.Mode.BUILD), "帮助不触发建造")
	tutorial.close_tutorial()
	game_state.set_faith(0)
	await tree.process_frame
	var blocked: Dictionary = _build_rows()[0]
	assert_true(str(blocked.reason_label.text).contains("信仰不足"))
	assert_true(blocked.button.disabled)
	game_state.set_faith(30)
	await tree.process_frame
	var restored: Dictionary = _build_rows()[0]
	assert_false(restored.button.disabled, "补足资源后刷新解除禁用")
	assert_eq(restored.reason_label.text, "", "补足资源后旧原因消失")

func test_selection_and_preview_stay_on_same_instance_across_panels_and_move_upgrade() -> void:
	await _close_welcome_guide()
	var controller: Node = main.get_node("World/BuildModeController")
	var lab: BuildingInstance = building_manager.get_instance_by_building_id("system_lab")
	assert_true(lab != null)
	if lab == null:
		return
	controller.select_instance(lab.instance_id)
	await tree.process_frame
	var detail: BuildingDetailView = ui.get_node("RightPanel")
	assert_eq(detail.detail_name.text, "系统研究院")
	assert_eq(detail.preview_button.texture_normal, BuildingView.get_building_texture("system_lab"))
	assert_true(detail.special_button.visible)
	assert_eq(detail.special_button.text, "打开研究院")
	detail.preview_button.pressed.emit()
	await tree.process_frame
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	assert_eq(panels.get_current_panel(), "lab")
	panels._on_close_pressed()
	await tree.process_frame
	assert_eq(controller.selected_instance_id, lab.instance_id, "关闭预览不丢失选中实例")
	var production_button: CategoryButton = ui.get_node("LeftPanel")._category_buttons.get("production")
	assert_true(production_button != null)
	if production_button != null:
		production_button.pressed.emit()
		await tree.process_frame
	assert_eq(controller.selected_instance_id, lab.instance_id, "切分类不清空选中")
	assert_eq(detail.detail_name.text, "系统研究院")
	ui._on_manage_button_pressed()
	await tree.process_frame
	var manage: ManagePanelView = ui.get_node("ManagePanel")
	var lab_row: BuildingManageRow = manage.get_row(lab.instance_id)
	assert_true(lab_row != null)
	if lab_row != null:
		lab_row.select_button.pressed.emit()
		await tree.process_frame
	assert_false(manage.visible)
	assert_eq(controller.selected_instance_id, lab.instance_id, "管理列表与管理面板引用同一实例")
	assert_eq(detail.preview_button.texture_normal, BuildingView.get_building_texture("system_lab"))
	detail.move_button.pressed.emit()
	assert_true(controller.is_in_move_mode())
	var target: Vector2i = _find_free_origin("system_lab", lab.instance_id)
	assert_true(target != Vector2i(-1, -1), "应存在移动空位")
	if target != Vector2i(-1, -1):
		controller.set_debug_hover(target)
		var old_position: Vector2i = lab.grid_position
		var faith_before_move: int = game_state.faith
		assert_true(controller.confirm_current(), "移动应成功")
		assert_eq(lab.grid_position, target)
		assert_true(lab.grid_position != old_position)
		assert_eq(game_state.faith, faith_before_move, "移动不消耗信仰")
		assert_eq(controller.selected_instance_id, lab.instance_id)
	controller.clear_debug_hover()
	game_state.add_faith(100000)
	await tree.process_frame
	var reason: String = building_manager.get_upgrade_block_reason(lab.instance_id)
	assert_eq(reason, "", "夹具应为升级成功准备资源")
	if reason == "":
		var cost: int = building_manager.get_upgrade_cost(lab.instance_id)
		var level_before: int = lab.level
		var faith_before_upgrade: int = game_state.faith
		detail.upgrade_button.pressed.emit()
		await tree.process_frame
		assert_eq(lab.level, level_before + 1)
		assert_eq(game_state.faith, faith_before_upgrade - cost, "只扣管理器返回的升级成本")

func test_pause_speeds_and_hud_redraws_preserve_exact_production() -> void:
	await _close_welcome_guide()
	var controller: Node = main.get_node("World/BuildModeController")
	var origin: Vector2i = _find_free_origin("faith_furnace")
	assert_true(building_manager.build("faith_furnace", origin))
	tick_manager.set_physics_process(false)
	var production: int = building_manager.get_total_production()
	assert_true(production > 0, "熔炉应提供真实产量")
	game_state.set_faith(100)
	tick_manager.set_tick_state(0, tick_manager.tick_interval)
	tick_manager.set_paused(true)
	var before_redraw: int = game_state.faith
	for i in range(5):
		controller.selection_changed.emit(controller.selected_instance_id)
		game_state.resource_changed.emit()
		ui._refresh_all()
		await tree.process_frame
	tick_manager._physics_process(tick_manager.tick_interval * 20.0)
	assert_eq(tick_manager.get_tick_count(), 0, "暂停时推进任意时长都不结算")
	assert_eq(game_state.faith, before_redraw, "HUD 刷新不产出信仰")
	tick_manager.set_speed(1)
	tick_manager.set_tick_state(0, tick_manager.tick_interval)
	tick_manager._physics_process(tick_manager.tick_interval * 0.4)
	assert_eq(tick_manager.get_tick_count(), 0)
	tick_manager._physics_process(tick_manager.tick_interval * 0.7)
	assert_eq(tick_manager.get_tick_count(), 1)
	assert_eq(game_state.faith, before_redraw + production, "1× 每满一个间隔结算一次真实产量")
	tick_manager.set_speed(2)
	tick_manager.set_tick_state(0, tick_manager.tick_interval)
	tick_manager._physics_process(tick_manager.tick_interval * 0.5)
	assert_eq(tick_manager.get_tick_count(), 1, "2× 在半个间隔完成一 tick")
	var after_speed2: int = game_state.faith
	tick_manager.set_speed(4)
	tick_manager.set_tick_state(0, tick_manager.tick_interval)
	tick_manager._physics_process(tick_manager.tick_interval * 0.25)
	assert_eq(tick_manager.get_tick_count(), 1, "4× 在四分之一个间隔完成一 tick")
	assert_eq(game_state.faith, after_speed2 + production)
	var all_button: CategoryButton = null
	for button in (ui.get_node("LeftPanel") as BuildPanelView).find_children("*", "CategoryButton", true, false):
		if button.text == "全部":
			all_button = button
			break
	assert_true(all_button != null and all_button.is_pressed(), "刷新不重置当前分类")
	controller.clear_debug_hover()
