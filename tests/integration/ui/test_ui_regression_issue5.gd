extends "res://tests/fixtures/bound_host.gd"

class SlowAIClient:
	extends Node
	signal status_changed
	var calls: int = 0
	var in_flight: int = 0
	var max_in_flight: int = 0
	var base_url: String = "http://slow.test/v1"
	var key_load_failed: bool = false

	func get_config() -> Dictionary:
		return {"provider": "openai_direct", "base_url": base_url, "model": ""}

	func get_status() -> Dictionary:
		return {
			"enabled": false, "provider": "openai_direct", "base_url": base_url, "model": "",
			"timeout_sec": 45.0, "max_concurrent_requests": 1, "budget_limit": 0,
			"has_api_key": true, "key_load_failed": false, "active": false,
			"stats": {"calls": 0, "succeeded": 0, "fallbacks": 0},
		}

	func has_api_key() -> bool:
		return true

	func fetch_models(_url: String, _api_key: String) -> Dictionary:
		calls += 1
		in_flight += 1
		max_in_flight = maxi(max_in_flight, in_flight)
		await get_tree().create_timer(0.22).timeout
		in_flight -= 1
		return {"models": ["fake-model"]}

	func check_health(_url: String) -> Dictionary:
		await get_tree().create_timer(0.22).timeout
		return {"ok": true, "info": {"provider": "openai_direct"}}

	func save_profile(_cfg: Dictionary, _key: String, _clear: bool) -> String:
		return ""

func _panels() -> Control:
	return main.get_node("UI/MainUI/WorldPanels")

func _make_eligible() -> void:
	host.alive = true
	host.demon_fallen = false
	host.corruption_stage = 0
	host.purification_state = "normal"
	host.system_suspended = false
	host.in_battle = false
	host.health = 100
	host.realm = world.get_realm_limit()
	host.cultivation_progress = world.get_realm_required_progress(host.realm)
	host.breakthrough_count = maxi(1, host.breakthrough_count)
	host.system_trust = 75
	if host.personality_traits.is_empty():
		host.personality_traits = {"ambition": 60, "discipline": 50, "warmth": 50, "bravery": 50, "integrity": 50, "system_reliance": 70}

func test_ascension_platform_read_is_side_effect_free() -> void:
	_make_eligible()
	var asc: Node = main.get_node("AscensionManager")
	var events: Node = main.get_node("EventManager")
	var signal_count: Array[int] = [0]
	asc.ascension_state_changed.connect(func() -> void: signal_count[0] += 1)
	var rec_before: Dictionary = asc.get_candidate_record(WORLD_ID, host.character_id).duplicate(true)
	var history_before: int = host.personal_history.size()
	var memory_before: int = host.memories.size()
	var asc_state_before: String = JSON.stringify(world.ascension_state)
	var main_events_before: int = events.main_world_events.size()
	var candidates_before: int = asc._candidates.size()
	var presenter: RefCounted = load("res://ui/presenters/ascension_presenter.gd").new(asc, main.get_node("SystemManager"))
	for i in 3:
		var view: Dictionary = presenter.platform_view()
		assert_true((view.get("candidates", []) as Array).size() >= 1, "只读预览仍应展示宿主")
	assert_eq(JSON.stringify(asc.get_candidate_record(WORLD_ID, host.character_id)), JSON.stringify(rec_before), "打开飞升台不应写入候选记录")
	assert_eq(host.personal_history.size(), history_before, "打开飞升台不应写个人历史")
	assert_eq(host.memories.size(), memory_before, "打开飞升台不应写记忆")
	assert_eq(JSON.stringify(world.ascension_state), asc_state_before, "打开飞升台不应改 ascension_state")
	assert_eq(events.main_world_events.size(), main_events_before, "打开飞升台不应写主事件")
	assert_eq(asc._candidates.size(), candidates_before, "打开飞升台不应新增候选")
	assert_eq(signal_count[0], 0, "只读展示不应发送资格通知")

func test_battle_panel_does_not_clear_world_active_battle_directly() -> void:
	var source: String = FileAccess.get_file_as_string("res://scripts/ui/battle_panel.gd")
	assert_false(source.contains("_world.active_battle = {}"), "BattlePanel 不得直接清空活动战斗字段")
	var combat: Node = main.get_node("CombatManager")
	var invasion: Node = main.get_node("InvasionManager")
	assert_true(combat.has_method("settle_battle") and combat.has_method("skip_active_battle"), "普通战由 CombatManager 提供正式结束接口")
	assert_true(invasion.has_method("settle_active_battle") and invasion.has_method("run_active_battle_to_end"), "防守战由 InvasionManager 提供正式结束接口")

func test_unknown_corrupted_character_stays_hidden_across_ui_presenters() -> void:
	var unseen: CharacterInstance = null
	for cid in world.candidate_host_ids:
		var c: CharacterInstance = world.get_character(str(cid))
		if c != null and c.character_id != host.character_id:
			unseen = c
			break
	assert_true(unseen != null)
	if unseen == null:
		return
	unseen.name = "绝密污染者哨兵"
	unseen.system_id = "隐藏宿主内部ID哨兵"
	unseen.corruption_stage = 4
	unseen.corruption_value = 88.0
	var worlds: Node = main.get_node("WorldManager")
	var systems: Node = main.get_node("SystemManager")
	var quests: Node = main.get_node("QuestManager")
	var asc: Node = main.get_node("AscensionManager")
	var view_presenter: RefCounted = load("res://ui/presenters/world_view_presenter.gd").new(worlds, systems, quests, session, asc)
	var overview: Dictionary = view_presenter.overview(WORLD_ID, "", 0, false)
	assert_false(JSON.stringify(overview).contains(unseen.name), "世界观察不得出现未结识人物姓名")
	assert_false((overview.get("follow", []) as Array).any(func(row): return str(row.get("id", "")) == unseen.character_id), "不得提供未结识人物跟随入口")
	var comm_presenter: RefCounted = load("res://ui/presenters/communication_presenter.gd").new(worlds, quests, systems, intervention, main.get_node("GameState"))
	var hosts: Array[CharacterInstance] = comm_presenter.eligible_hosts(world)
	assert_false(hosts.has(unseen), "系统通讯不得列出未结识宿主")
	assert_true(comm_presenter.resolve_host(world, hosts, unseen.character_id) != unseen, "伪造旧宿主 ID 不得绕过可见性过滤")
	var intel_presenter: RefCounted = load("res://ui/presenters/world_intel_presenter.gd").new(worlds)
	var ending: Dictionary = intel_presenter.ending_view(WORLD_ID)
	var intel: Dictionary = intel_presenter.intel_view(WORLD_ID)
	var pollution: Dictionary = intel_presenter.pollution_view(WORLD_ID)
	for payload in [ending, intel, pollution]:
		var text: String = JSON.stringify(payload)
		assert_false(text.contains(unseen.name), "情报/终局/污染页面不得泄露未结识人物")
		assert_false(text.contains("隐藏宿主内部ID哨兵"), "页面不得泄露隐藏宿主内部 ID")

func test_ascension_and_defense_messages_never_show_internal_ids() -> void:
	var sentinel_system: String = "orig_system_sentinel_9831"
	var sentinel_type: String = "system_type_sentinel_9831"
	var sentinel_school: String = "school_sentinel_9831"
	var sentinel_campaign: String = "campaign_sentinel_9831"
	var asc_struct: AscendedCharacter = AscendedCharacter.new()
	asc_struct.ascended_id = "asc_sentinel_9831"
	asc_struct.name = "测试飞升者"
	asc_struct.origin_world_id = WORLD_ID
	asc_struct.origin_character_id = host.character_id
	asc_struct.origin_world_name = world.name
	asc_struct.origin_world_stars = 1
	asc_struct.original_realm_name = "测试境界"
	asc_struct.ascension_rank = "A"
	asc_struct.ascension_title = "A级飞升者"
	asc_struct.rank_coefficient = 1.0
	asc_struct.normalized_realm = 2
	asc_struct.original_system_id = sentinel_system
	asc_struct.system_type_id = sentinel_type
	asc_struct.combat_school = sentinel_school
	asc_struct.attitude_label = "平静"
	asc_struct.current_role = "待命"
	var asc_mgr: Node = main.get_node("AscensionManager")
	asc_mgr._ascended[asc_struct.ascended_id] = asc_struct
	asc_mgr._ascended_order.append(asc_struct.ascended_id)
	var presenter: RefCounted = load("res://ui/presenters/ascension_presenter.gd").new(asc_mgr, main.get_node("SystemManager"))
	var profile: Dictionary = presenter.ascended_profile_view(asc_struct.ascended_id)
	var profile_text: String = JSON.stringify(profile)
	assert_false(profile_text.contains(sentinel_system) or profile_text.contains(sentinel_type) or profile_text.contains(sentinel_school), "飞升档案不得显示内部系统/流派 ID")
	assert_true(profile_text.contains("未知系统") and profile_text.contains("未定流派"), "缺失配置时应显示稳定中文回退")
	var ritual: Control = main.get_node("UI/AscensionRitual")
	ritual.play(asc_struct)
	var ritual_text: String = (ritual.get_node("%BodyLabel") as Label).text
	assert_false(ritual_text.contains(sentinel_system) or ritual_text.contains(sentinel_type) or ritual_text.contains(sentinel_school), "飞升接引不得显示内部 ID")
	assert_true(ritual_text.contains("未知系统") and ritual_text.contains("未定流派"), "接引缺失配置应有中文回退")
	ritual.close()
	var defense: RefCounted = load("res://ui/presenters/defense_presenter.gd").new(asc_mgr, main.get_node("InvasionManager"), main.get_node("WorldManager"))
	assert_eq(defense._campaign_name(sentinel_campaign), "入侵战役", "缺失战役配置时不得回显 campaign_id")
	assert_false(defense._campaign_name(sentinel_campaign).contains(sentinel_campaign))

func test_invalid_building_category_falls_back_to_all() -> void:
	var ui: Control = main.get_node("UI/MainUI")
	ui._selected_category = "stale_category_sentinel"
	ui._on_game_loaded()
	assert_eq(ui._selected_category, "all", "失效分类必须回退全部")
	ui._onboarding_reveal_all = false
	main.get_node("GameState").onboarding_completed = false
	main.get_node("GameState").onboarding_stage = "build_furnace"
	ui._selected_category = "production"
	ui._refresh_onboarding_disclosure()
	assert_eq(ui._selected_category, "all", "收起披露/切引导阶段时必须回到全部")
	var ids: Array = []
	for row in ui._build_rows:
		ids.append(str(row.get("building_id", "")))
	assert_true(ids.has("faith_furnace"), "当前引导目标建筑必须保持可见")

func test_ai_test_request_is_single_flight_and_stale_revision_ignored() -> void:
	var panels: Control = _panels()
	panels.open_ai_settings()
	await tree.process_frame
	var page: AISettingsPanel = panels.get_current_page() as AISettingsPanel
	var fake := SlowAIClient.new()
	main.add_child(fake)
	page.ai = fake
	page.refresh()
	page._base_url_edit.text = "http://slow.test/v1"
	page._test_connection()
	await tree.process_frame
	assert_true(page._busy, "首次测试应处于进行中")
	page._base_url_edit.text = "http://changed.test/v1"
	page._invalidate("http://changed.test/v1")
	assert_true(page._busy, "修改地址只让结果失效，不得把进行中请求标记为空闲")
	assert_true(page._test.disabled, "请求进行中测试按钮必须禁用")
	page._test_connection()
	await tree.process_frame
	assert_eq(fake.calls, 1, "进行中的测试必须阻止并发的第二次网络请求")
	await tree.create_timer(0.32).timeout
	assert_eq(fake.max_in_flight, 1, "任何时刻最多一个 AI 测试请求")
	assert_false(page._busy, "请求结束后应释放进行状态")
	assert_true(page._model_ids.is_empty(), "旧 revision 的连接结果不得覆盖新表单状态")
	assert_false(page._result.text.contains("连接成功"), "旧 revision 结果不得显示为当前成功")

func test_load_world_session_opens_world_view_once_and_resets_stale_panel_state() -> void:
	var panels: Control = _panels()
	assert_true(saves.save_game(), "保存世界内会话")
	var opened_events: Array = []
	panels.world_view_opened.connect(func(opened: bool) -> void: opened_events.append(opened))
	main.get_node("GameState").request_return_to_main_world()
	opened_events.clear()
	var build_count: Array[int] = [0]
	panels._content.child_entered_tree.connect(func(node: Node) -> void:
		if node is WorldViewPanel:
			build_count[0] += 1
	)
	assert_true(saves.load_game(), "读取世界内会话")
	await tree.process_frame
	assert_eq(opened_events.count(true), 1, "读档恢复世界观察只通知一次")
	assert_eq(build_count[0], 1, "读档恢复世界观察只构建页面一次")
	assert_true(panels.visible and panels.get_current_panel() == "world_view")
	assert_false((main.get_node("UI/MainUI") as Control).top_bar.visible, "HUD 在恢复世界观察后应隐藏")

func test_new_game_clears_old_world_selection_filters_and_build_preview() -> void:
	var panels: Control = _panels()
	var ui: Control = main.get_node("UI/MainUI")
	panels._selected_character_id = "sentinel_char"
	panels._selected_host_id = "sentinel_host"
	panels._selected_region_id = "sentinel_region"
	panels._selected_ascended_id = "sentinel_asc"
	panels._story_filter_ascended_id = "sentinel_story"
	panels._timeline_filter = "ai"
	panels._ascended_filter = "injured"
	panels._ascended_sort = "name"
	panels._equipment_target_id = "sentinel_equip"
	panels._formation_option_slots["front"] = "sentinel_slot"
	panels.friend_pages["sentinel"] = 3
	panels.rewards_expanded = true
	ui._selected_category = "sentinel_category"
	var controller: Node = ui.controller
	var temple: BuildingInstance = main.get_node("BuildingManager").get_instance_by_building_id("main_temple")
	if temple != null:
		controller.select_instance(temple.instance_id)
	saves.new_game(true)
	await tree.process_frame
	assert_eq(panels._selected_character_id, "")
	assert_eq(panels._selected_host_id, "")
	assert_eq(panels._selected_region_id, "")
	assert_eq(panels._selected_ascended_id, "")
	assert_eq(panels._story_filter_ascended_id, "")
	assert_eq(panels._timeline_filter, "all")
	assert_eq(panels._ascended_filter, "all")
	assert_eq(panels._ascended_sort, "rank")
	assert_eq(panels._equipment_target_id, "")
	assert_true(panels._formation_option_slots.is_empty())
	assert_true(panels.friend_pages.is_empty())
	assert_false(panels.rewards_expanded)
	assert_eq(ui._selected_category, "all", "新游戏后旧建筑分类哨兵必须清除")
	assert_eq(controller.selected_instance_id, "", "旧建筑选择必须失效")
	assert_false(controller.is_in_build_mode() or controller.is_in_move_mode())
	assert_eq(panels._content.get_child_count(), 0, "旧页面草稿与控件应被清理")
