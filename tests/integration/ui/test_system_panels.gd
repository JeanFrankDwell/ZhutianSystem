extends "res://tests/fixtures/bound_host.gd"

var panels: Control

func before_each() -> void:
	await super.before_each()
	panels = main.get_node("UI/MainUI/WorldPanels")

func test_observatory_uses_fixed_controls_and_explores_once() -> void:
	var buildings: Node = main.get_node("BuildingManager")
	assert_true(buildings.build("observatory"), "夹具应能在主世界建造观测台")
	panels.open_observatory()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/observatory_panel.tscn")
	var explore: Button = page.get_node_or_null("%ExploreButton")
	var candidate_list: VBoxContainer = page.get_node_or_null("%CandidateList")
	var summary: Label = page.get_node_or_null("%ObservatorySummary")
	assert_true(explore != null and candidate_list != null and summary != null, "观测台应由固定场景提供摘要、探索按钮与候选容器")
	if explore == null or candidate_list == null or summary == null:
		return
	var worlds: Node = main.get_node("WorldManager")
	var candidates_before: int = worlds.get_candidate_count()
	assert_eq(candidates_before, 0)
	explore.pressed.emit()
	await tree.process_frame
	assert_eq(worlds.get_candidate_count(), worlds.get_exploration_candidate_count(), "一次探索只生成一轮候选世界")
	assert_true(is_same(explore, page.get_node("%ExploreButton")), "探索刷新不应替换固定按钮")
	assert_true(candidate_list.get_child_count() > 0, "候选世界应放入固定候选容器")
	assert_true(summary.text.contains("观测台等级"), summary.text)
	var before_explore: int = worlds.get_discovered_world_count()
	page.refresh_live_data()
	page.refresh_live_data()
	assert_eq(worlds.get_discovered_world_count(), before_explore, "重复刷新不再次探索或推进世界")

func test_lab_uses_fixed_controls_and_recycles_after_one_confirmation() -> void:
	var systems: Node = main.get_node("SystemManager")
	assert_true(systems.start_research("treasure_system"), "夹具应能研发第二套系统")
	var researching: SystemInstance = systems.get_researching_system()
	for index in range(researching.research_total_ticks):
		systems.on_main_tick()
	panels.open_lab()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/lab_panel.tscn")
	for control_name in ["LabSummary", "ResearchTypeSelect", "ResearchButton", "ResearchList", "OwnedList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "研究院应由固定场景提供 %" + control_name)
	var picker: OptionButton = page.get_node("%ResearchTypeSelect")
	var start: Button = page.get_node("%ResearchButton")
	var type_index: int = picker.get_item_index(picker.get_item_count() - 1)
	picker.select(type_index)
	picker.item_selected.emit(type_index)
	page.refresh_live_data()
	assert_eq(picker.selected, type_index, "后台刷新保留研发类型选择")
	assert_true(is_same(start, page.get_node("%ResearchButton")), "刷新不替换研发按钮")
	var recycle: Button = null
	for button in page.get_node("%OwnedList").find_children("*", "Button", true, false):
		if button.text.begins_with("回收 ·"):
			recycle = button
			break
	assert_true(recycle != null, "已研发待投放系统应显示回收入口")
	if recycle == null:
		return
	var before_count: int = systems.get_all_systems().size()
	var before_faith: int = int(main.get_node("GameState").faith)
	recycle.pressed.emit()
	assert_eq(systems.get_all_systems().size(), before_count, "第一次点击只请求确认")
	var confirm: Button = null
	for button in page.get_node("%OwnedList").find_children("*", "Button", true, false):
		if button.text.begins_with("确认拆解并回收"):
			confirm = button
			break
	assert_true(confirm != null, "确认文案应出现在固定列表内")
	if confirm == null:
		return
	confirm.pressed.emit()
	confirm.pressed.emit()
	assert_eq(systems.get_all_systems().size(), before_count - 1, "确认后只回收一套系统")
	assert_true(int(main.get_node("GameState").faith) >= before_faith, "回收只返还一次信仰")

func test_host_select_hides_candidate_names_without_compass_and_deploys_random_host_once() -> void:
	var systems: Node = main.get_node("SystemManager")
	var buildings: Node = main.get_node("BuildingManager")
	assert_false(ArtifactManager.owns("fate_compass"), "新档夹具尚未取得三生司命盘")
	assert_true(systems.start_research("treasure_system"), "夹具应能准备待投放系统")
	var researching: SystemInstance = systems.get_researching_system()
	for index in range(researching.research_total_ticks):
		systems.on_main_tick()
	var idle: Array[SystemInstance] = systems.get_idle_researched_systems()
	assert_eq(idle.size(), 1)
	if idle.is_empty():
		return
	# 已投放系统的世界不可重复投放；随机投放应在尚未绑定宿主的新连接世界中验证。
	var worlds: Node = main.get_node("WorldManager")
	var fresh: WorldInstance = WorldGenerator.generate(
		worlds.get_definition("qingyun_world"), 930203, "tdd_random_world", 1,
		{"competition": false, "corruption": false, "corruption_roll": false}
	)
	worlds.restore_state([], [world, fresh], 21, "", 2)
	panels.open_host_select(fresh.world_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/host_select_panel.tscn")
	for control_name in ["TargetSummary", "HostSystemSelect", "RandomDeployRow", "HostList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "投放页应由固定场景提供 %" + control_name)
	var picker: OptionButton = page.get_node("%HostSystemSelect")
	var random_button: Button = page.get_node("%RandomDeployButton")
	assert_eq(picker.selected, 0)
	assert_false(random_button.disabled, "有可用系统时随缘投放按钮应可操作")
	var all_text: String = _collect_text(page)
	for candidate_id in fresh.candidate_host_ids:
		var candidate: CharacterInstance = fresh.get_character(str(candidate_id))
		if candidate != null:
			assert_false(all_text.contains(candidate.name), "未持有三生司命盘时不显示候选姓名")
	var faith_before: int = int(main.get_node("GameState").faith)
	var deployed_before: int = systems.get_deployed_systems().size()
	random_button.pressed.emit()
	await tree.process_frame
	assert_eq(systems.get_deployed_systems().size(), deployed_before + 1, "随缘投放只新增一套已投放系统")
	assert_eq(int(main.get_node("GameState").faith), faith_before - systems.get_deploy_cost(), "只扣除一次投放费用")
	var deployed: SystemInstance = systems.get_system(idle[0].system_id)
	assert_true(deployed.is_deployed() and deployed.bound_host_id != "", "系统绑定到管理器选出的真实宿主")
	assert_true(panels.get_current_panel() == "world_view" and session.current_world_id == fresh.world_id, "投放后进入目标世界观察")

func test_host_select_explains_active_system_and_shows_candidate_details() -> void:
	var systems: Node = main.get_node("SystemManager")
	assert_true(systems.start_research("treasure_system"), "夹具应能准备第二套待投放系统")
	var researching: SystemInstance = systems.get_researching_system()
	for index in range(researching.research_total_ticks):
		systems.on_main_tick()
	ArtifactManager.grant_artifact_scoped("fate_compass", "TDD 宿主选择展示", "tdd_host_select_compass", 0)
	var pool: Array[String] = systems.host_pool(world)
	assert_eq(pool.size(), 3, "持有三生司命盘时应展示三名候选宿主")
	if pool.is_empty():
		return
	var candidate: CharacterInstance = world.get_character(pool[0])
	assert_true(candidate != null)
	if candidate == null:
		return
	candidate.add_item("green_edge_flying_sword", 1)
	panels.open_host_select(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/host_select_panel.tscn")
	var text: String = _collect_text(page)
	assert_true(text.contains("此界宿主已绑定系统，当前宿主飞升前不可重复投放；下方候选仅作观察展示。"),
		"已有系统的世界应说明重复投放限制")
	var random_button: Button = page.get_node("%RandomDeployButton")
	assert_true(random_button.disabled, "已有系统的世界应禁用随缘投放")
	assert_true(text.contains(candidate.identity_name()), "候选宿主应展示人生身份")
	assert_true(text.contains(CombatPowerCalculator.get_detail_text(candidate)), "候选宿主应展示战力构成")
	var expected_skills: String = "所习招式（%d 式）：%s" % [
		candidate.combat_skills.size(), SkillDefinition.format_skill_list_bbcode(candidate.combat_skills, true, "  "),
	]
	assert_true(text.contains(expected_skills), "候选宿主应以品阶颜色展示所习招式")
	var template: WorldDefinition = main.get_node("WorldManager").get_world_definition(world)
	var expected_bag: String = "背包（道具法宝战力 +%d）：%s" % [
		ItemCatalog.get_inventory_power_bonus(candidate.inventory),
		ItemCatalog.format_inventory_summary(candidate.inventory, template, 8),
	]
	assert_true(text.contains(expected_bag), "候选宿主应展示背包摘要与道具战力加成")
	var expected_badges: Dictionary = {}
	for host_id in pool:
		var person: CharacterInstance = world.get_character(host_id)
		expected_badges["战力 %d" % CombatPowerCalculator.get_total(person)] = true
	var portraits: Array = page.get_node("%HostList").find_children("*", "", true, false).filter(
		func(node: Node) -> bool: return node is PortraitView
	)
	assert_eq(portraits.size(), 3, "三名候选宿主都应显示立绘")
	for portrait in portraits:
		var view := portrait as PortraitView
		assert_true(view._badge_panel.visible and expected_badges.has(view._badge_label.text),
			"候选宿主立绘应显示对应战力徽标")

func test_gate_with_active_system_hides_redeploy_and_explains_lock() -> void:
	panels.open_gate()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/gate_panel.tscn")
	var text: String = _collect_text(page)
	assert_true(text.contains("此界已投放系统，当前宿主飞升前不可再次投放。"), "投射门应说明世界不可重复投放")
	var redeploy_buttons: Array = page.get_node("%ConnectedList").find_children("*", "Button", true, false).filter(
		func(button: Button) -> bool: return button.text == "投放系统"
	)
	assert_eq(redeploy_buttons.size(), 0, "已投放系统的世界不应提供可用的重复投放按钮")
	var enter_buttons: Array = page.get_node("%ConnectedList").find_children("*", "Button", true, false).filter(
		func(button: Button) -> bool: return str(button.text).begins_with("进入世界")
	)
	assert_true(enter_buttons.size() >= 1, "禁止重复投放后仍应能进入世界观察")

func test_gate_uses_fixed_summary_and_connected_world_entry() -> void:
	panels.open_gate()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/gate_panel.tscn")
	for control_name in ["GateSummary", "ConnectedList", "CandidateNotice", "IdleList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "投射门应由固定场景提供 %" + control_name)
	var summary: Label = page.get_node("%GateSummary")
	assert_true(summary.text.contains("连接容量"), summary.text)
	var entries: Array = page.get_node("%ConnectedList").find_children("*", "Button", true, false)
	var enter: Button = null
	for button in entries:
		if str(button.text).begins_with("进入世界"):
			enter = button
			break
	assert_true(enter != null, "已连接世界应提供固定列表中的进入入口")
	if enter == null:
		return
	enter.pressed.emit()
	await tree.process_frame
	assert_eq(panels.get_current_panel(), "world_view")
	assert_eq(session.current_world_id, WORLD_ID)

func test_locked_world_intel_uses_fixed_report_and_hides_deep_sentinels() -> void:
	assert_false(IntelManager.is_deep_unlocked(world))
	world.intel_state["major_factions"] = {
		"hidden": {"name": "绝密势力哨兵", "leader_name": "绝密领袖哨兵"},
	}
	world.intel_state["world_corruption"] = {
		"known": true, "value": 91.0, "stage_name": "绝密阶段哨兵", "confidence": "confirmed",
	}
	panels.open_world_intel(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/world_intel_panel.tscn")
	for control_name in ["IntelTitle", "PublicLine", "AnomalyBody", "LockedCard", "DeepList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "世界情报应由固定场景提供 %" + control_name)
	assert_true((page.get_node("%IntelTitle") as Label).text.contains(world.name), "标题显示当前世界名")
	assert_true((page.get_node("%LockedCard") as Control).visible, "未解锁时显示固定深层情报锁态")
	var text: String = _collect_text(page)
	assert_false(text.contains("绝密势力哨兵") or text.contains("绝密领袖哨兵"), "未解锁时不渲染势力深层数据")
	assert_false(text.contains("绝密阶段哨兵"), "未解锁时不渲染污染数值与阶段")
	assert_false((page.get_node("%DeepList") as Control).visible, "锁态下隐藏深层容器")

func test_world_intel_and_ending_use_world_cultivation_realm_names() -> void:
	world.cultivation_path_id = "soul_lantern"
	host.realm = 0
	ArtifactManager.grant_artifact_scoped("heavenly_eye", "TDD 世界境界展示", "tdd_intel_eye", 0)
	IntelManager.refresh_world_intel(world, main.get_node("GameState"), "TDD 世界境界展示")
	assert_eq(world.get_realm_name(0), "灵动", "夹具世界应使用魂灯灵修境界名")
	panels.open_world_intel(WORLD_ID)
	await tree.process_frame
	var intel_page: Node = panels.get_current_page()
	assert_eq(intel_page.scene_file_path, "res://ui/panels/world_intel_panel.tscn")
	assert_true((intel_page.get_node("%PublicLine") as Label).text.contains("灵动"),
		"公开修炼概况应使用该世界的境界名")
	panels.open_world_ending(WORLD_ID)
	await tree.process_frame
	var ending_page: Node = panels.get_current_page()
	assert_eq(ending_page.scene_file_path, "res://ui/panels/world_ending_panel.tscn")
	assert_true((ending_page.get_node("%KeyPeopleBody") as Label).text.contains("灵动"),
		"世界终局的关键人物应使用该世界的境界名")

func test_locked_world_pollution_uses_fixed_report_without_hidden_values() -> void:
	assert_false(IntelManager.is_deep_unlocked(world))
	panels.open_world_pollution(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/world_pollution_panel.tscn")
	for control_name in ["PollutionTitle", "LockedCard", "Report", "StatsLine", "SourcesBody", "RegionsBody", "ChangeBody"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "污染面板应由固定场景提供 %" + control_name)
	assert_true((page.get_node("%LockedCard") as Control).visible, "未解锁时显示未知情报锁态")
	assert_false((page.get_node("%Report") as Control).visible, "未知情报时不渲染污染数值报告")
	var text: String = _collect_text(page)
	assert_false(text.contains("污染值："), "未解锁时不能显示伪造或隐藏的污染数字")

func test_locked_world_ending_uses_fixed_report_without_hidden_details() -> void:
	assert_false(IntelManager.is_deep_unlocked(world))
	panels.open_world_ending(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/world_ending_panel.tscn")
	for control_name in ["EndingTitle", "WorldOutcome", "HostOutcome", "LockedNote", "DeepReport", "KeyPeopleBody"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "世界终局应由固定场景提供 %" + control_name)
	assert_true((page.get_node("%LockedNote") as Control).visible, "未解锁时显示深层隐藏说明")
	assert_false((page.get_node("%DeepReport") as Control).visible, "未解锁时隐藏关键人物、势力与奖励详情")
	assert_true((page.get_node("%WorldOutcome") as Label).text.contains("尚未终局"))

func test_artifact_collection_uses_fixed_shell_and_refresh_does_not_claim() -> void:
	panels.open_artifact_collection()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/artifact_collection_panel.tscn")
	for control_name in ["CollectionSummary", "AvailableCard", "CollectionList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "神器收藏应由固定场景提供 %" + control_name)
	var list: VBoxContainer = page.get_node("%CollectionList")
	assert_true(list.get_child_count() >= ArtifactManager.get_collection().size(), "每个神器条目都进入固定收藏容器")
	var owned_before: int = 0
	for entry in ArtifactManager.get_collection():
		if bool(entry.get("owned", false)):
			owned_before += 1
	page.refresh_live_data()
	page.refresh_live_data()
	assert_true(is_same(list, page.get_node("%CollectionList")), "刷新不替换固定列表容器")
	var owned_after: int = 0
	for entry in ArtifactManager.get_collection():
		if bool(entry.get("owned", false)):
			owned_after += 1
	assert_eq(owned_after, owned_before, "只刷新收藏页不会领取或重复结算神器")

func _collect_text(root: Node) -> String:
	var parts: PackedStringArray = []
	for node in root.find_children("*", "Control", true, false):
		if node is Label or node is Button or node is RichTextLabel:
			parts.append(str(node.get("text")))
	return "\n".join(parts)

func test_lost_system_explains_how_to_continue_in_another_world() -> void:
	assert_true(LifeSimulation.kill_character(world, host, "意外身亡", simulation._sim_ctx()))
	var wm := main.get_node("WorldManager")
	var bm := main.get_node("BuildingManager")
	var sm := main.get_node("SystemManager")
	var gs := main.get_node("GameState")
	var gate = preload("res://ui/presenters/world_access_presenter.gd").new(wm, bm, sm, gs)
	var lab = preload("res://ui/presenters/system_presenter.gd").new(bm, sm, wm, gs)
	for message in [gate.gate_view().connected[0].deploy_block, lab.host_select_view(WORLD_ID).deploy_notice,
			sm.get_deploy_block_reason(host.system_id, WORLD_ID, host.character_id)]:
		assert_true("失联" in message and "其他世界" in message and "飞升前" not in message, message)
