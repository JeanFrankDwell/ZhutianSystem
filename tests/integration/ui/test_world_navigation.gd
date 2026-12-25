extends "res://tests/fixtures/bound_host.gd"

func test_close_world_emits_once() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	assert_eq(panels.get_current_panel(), "world_view")
	var events: Array[bool] = []
	panels.world_view_opened.connect(func(opened: bool): events.append(opened))
	var buttons := panels.find_children("*", "Button", true, false).filter(
		func(b: Button) -> bool: return b.is_visible_in_tree() and b.text == "关闭"
	)
	assert_eq(buttons.size(), 1, "世界观察应有一个可见的关闭按钮")
	if buttons.size() != 1:
		return
	buttons[0].pressed.emit()
	await tree.process_frame
	assert_false(session.is_in_world())
	assert_false(panels.is_open())
	assert_eq(events, [false], "关闭一次只通知一次")

func test_leaving_world_clears_saved_world_and_selection_state() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	assert_eq(panels._view_world_id, WORLD_ID, "进入世界观察时应记录当前世界")
	panels._selected_region_id = "region_for_cleanup"
	panels._selected_host_id = host.character_id
	panels._selected_character_id = host.character_id
	panels._journey_key = "stale_journey"
	panels._latest_id = "stale_event"
	panels.rewards_expanded = true
	session.return_to_main_world()
	await tree.process_frame
	assert_eq(panels._view_world_id, "", "退出投射世界后应清理旧世界编号")
	assert_eq(panels._selected_region_id, "", "退出后应清理旧区域选择")
	assert_eq(panels._selected_host_id, "", "退出后应清理旧宿主选择")
	assert_eq(panels._selected_character_id, "", "退出后应清理旧人物选择")
	assert_eq(panels._journey_key, "", "退出后应清理旧旅程提示状态")
	assert_eq(panels._latest_id, "")
	assert_false(panels.rewards_expanded)

func test_world_panel_refreshes_only_for_events_of_the_active_session_world() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	panels.set_process(false)
	panels._on_event_recorded({"world_id": "other_world", "event_type": "ordinary_event"})
	assert_false(panels.is_processing(), "投射世界内不响应其他世界事件")
	panels._on_event_recorded({"world_id": "main", "event_type": "faith_return", "state_changes": {"faith_amount": 9}})
	assert_false(panels.is_processing(), "投射世界内不响应主世界事件")
	assert_false((panels.get_node("%StatusLabel") as Label).text.begins_with("信仰 +9"),
		"投射世界内不显示主世界信仰回流提示")
	panels._on_event_recorded({"world_id": WORLD_ID, "event_type": "ordinary_event"})
	assert_true(panels.is_processing(), "当前投射世界的事件应触发界面刷新")
	session.return_to_main_world()
	await tree.process_frame
	await tree.process_frame
	panels.open_observatory()
	await tree.process_frame
	panels.set_process(false)
	panels._on_event_recorded({"world_id": WORLD_ID, "event_type": "ordinary_event"})
	assert_false(panels.is_processing(), "回到主世界后不响应旧投射世界事件")
	panels._on_event_recorded({"world_id": "main", "event_type": "ordinary_event"})
	assert_true(panels.is_processing(), "主世界只响应主世界事件")

func test_enter_subpage_back_atlas_and_close_send_exact_notifications() -> void:
	if session.is_in_world():
		session.return_to_main_world()
	await tree.process_frame
	await tree.process_frame
	var panels := main.get_node("UI/MainUI/WorldPanels")
	var world_manager := main.get_node("WorldManager")
	var target: WorldInstance = world_manager.get_connected_world(WORLD_ID)
	assert_true(target != null)
	var focus: CharacterInstance = target.focus_host()
	assert_true(focus != null, "固定夹具已绑定宿主")
	var events: Array[bool] = []
	panels.world_view_opened.connect(func(opened: bool) -> void: events.append(opened))
	panels.open_world_view(target.world_id)
	await tree.process_frame
	assert_eq(events, [true])
	assert_eq(session.current_world_id, target.world_id)
	assert_eq(panels.get_current_panel(), "world_view")
	if focus != null:
		panels.open_character_profile(target.world_id, focus.character_id)
		await tree.process_frame
		assert_eq(panels.get_current_panel(), "character_profile")
		assert_eq(session.current_world_id, target.world_id, "子页不改变世界会话")
		assert_eq(events, [true], "子页切换不重复通知世界观察打开")
		panels._on_close_pressed()
		await tree.process_frame
		assert_eq(panels.get_current_panel(), "world_view")
	panels.open_atlas()
	await tree.process_frame
	assert_eq(panels.get_current_panel(), "atlas")
	assert_eq(session.current_world_id, target.world_id)
	panels._on_close_pressed()
	await tree.process_frame
	assert_eq(panels.get_current_panel(), "world_view", "全图关闭回到观察")
	panels._close_all()
	await tree.process_frame
	assert_eq(events, [true, false], "一次进入与退出各通知一次")
	assert_false(session.is_in_world())
	panels.open_world_view("missing_world_for_test")
	await tree.process_frame
	assert_eq(events, [true, false], "无效世界不改变会话或通知")
	assert_false(panels.visible)

func test_repeated_page_churn_and_delayed_refresh_do_not_override_new_page() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	for i in range(20):
		panels.open_world_intel(WORLD_ID)
		await tree.process_frame
		assert_eq(panels.get_current_panel(), "world_intel")
		panels._on_close_pressed()
		await tree.process_frame
		assert_eq(panels.get_current_panel(), "world_view")
	panels.open_observatory()
	await tree.process_frame
	panels._request_refresh()
	panels.open_lab()
	await tree.process_frame
	await tree.process_frame
	assert_eq(panels.get_current_panel(), "lab", "旧页待刷新不能覆盖主动切换的新页")
	var close_events: Array[bool] = []
	panels.world_view_opened.connect(func(opened: bool) -> void: close_events.append(opened))
	panels._close_all()
	await tree.process_frame
	assert_eq(close_events, [false], "重复切页后退出仍只通知一次")

func test_world_session_save_and_load_restores_page_focus_and_deterministic_state() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	var world_manager := main.get_node("WorldManager")
	assert_eq(session.current_world_id, WORLD_ID)
	assert_eq(panels.get_current_panel(), "world_view")
	var world_time_before: int = world.world_time
	var rng_before: String = world.rng_state
	var focus_before: String = world.focus_host().character_id
	assert_true(saves.save_game(), "应能保存世界内会话")
	session.return_to_main_world()
	await tree.process_frame
	assert_false(session.is_in_world())
	assert_false(panels.visible)
	assert_true(saves.load_game(), "应能读回世界内会话")
	await tree.process_frame
	await tree.process_frame
	var restored: WorldInstance = world_manager.get_connected_world(WORLD_ID)
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(session.current_world_id, WORLD_ID)
	assert_true(panels.visible)
	assert_eq(panels.get_current_panel(), "world_view")
	assert_true(main.get_node("UI/MainUI").get_node("TopBar").visible == false, "恢复观察时隐藏主 HUD")
	assert_eq(restored.world_time, world_time_before)
	assert_eq(restored.rng_state, rng_before, "读档不推进或重掷已连接世界")
	assert_eq(restored.focus_host().character_id, focus_before)
	var simulation: Node = main.get_node("WorldSimulation")
	var tick_manager: Node = main.get_node("TickManager")
	assert_true(tick_manager.tick.is_connected(Callable(simulation, "on_main_tick")), "读档不重复连接世界推进")

func test_all_24_world_page_ids_mount_scene_backed_views() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	var ids: Array[String] = [
		"world_view", "atlas", "chapters", "character_profile", "relationship_graph",
		"event_timeline", "system_communication", "quest_editor", "ai_settings",
		"observatory", "gate", "lab", "host_select", "artifact_collection",
		"world_intel", "world_pollution", "world_ending", "ascension_platform",
		"ascended_list", "ascended_profile", "ascension_story", "celestial_treasury",
		"training_arena", "divine_barrier",
	]
	assert_eq(ids.size(), 24)
	for page_id in ids:
		panels._open_panel(page_id)
		await tree.process_frame
		var page: Node = panels.get_current_page()
		assert_true(page != null, "%s 应有页面根节点" % page_id)
		if page == null:
			continue
		assert_true(page.scene_file_path.begins_with("res://ui/panels/"), "%s 应来自页面场景" % page_id)
		assert_true(page is WorldPageView or page is WorldViewPanel or page is CharacterProfilePanel
			or page is RelationshipGraphPanel or page is EventTimelinePanel
			or page is SystemCommunicationPanel or page is PlayerQuestEditorPanel
			or page is AISettingsPanel, "%s 应保留原有页面接口" % page_id)
