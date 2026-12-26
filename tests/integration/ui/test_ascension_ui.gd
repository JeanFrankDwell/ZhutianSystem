extends "res://tests/fixtures/bound_host.gd"

func _create_ascended() -> AscendedCharacter:
	var game_state: Node = main.get_node("GameState")
	var buildings: Node = main.get_node("BuildingManager")
	var ascensions: Node = main.get_node("AscensionManager")
	game_state.add_faith(1000000)
	game_state.mark_first_faith_return()
	var temple: BuildingInstance = buildings.get_instance_by_building_id("main_temple")
	if temple == null:
		buildings.build("main_temple")
		temple = buildings.get_instance_by_building_id("main_temple")
	if temple != null and temple.level < 2:
		buildings.upgrade(temple.instance_id)
	for building_id in ["ascension_platform", "celestial_treasury", "training_arena", "divine_barrier"]:
		if buildings.get_instance_by_building_id(building_id) == null:
			buildings.build(building_id)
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
	# 新飞升规则：宿主必须是此界唯一的最高境界修行者——夹具把其他最高境界者降回次一境
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive and int(c.realm) >= world.get_realm_limit():
			c.realm = world.get_realm_limit() - 1
	if host.personality_traits.is_empty():
		host.personality_traits = {"ambition": 60, "discipline": 50, "warmth": 50, "bravery": 50, "integrity": 50, "system_reliance": 70}
	var invitation: Dictionary = ascensions.invite_host(WORLD_ID, host.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	assert_true(bool(invitation.get("ok", false)), "夹具应能发出接引邀请：%s" % str(invitation))
	var result: Dictionary = ascensions.confirm_ascension(WORLD_ID, host.character_id)
	assert_true(bool(result.get("ok", false)), "夹具应能完成接引")
	return result.get("ascended", null)

func test_ascension_platform_uses_fixed_shell_and_navigates_to_roster() -> void:
	var ascended: AscendedCharacter = _create_ascended()
	assert_true(ascended != null)
	if ascended == null:
		return
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ascension_platform()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/ascension_platform_panel.tscn")
	for control_name in ["PlatformSummary", "CandidateList", "CandidateEmptyLabel",
		"AllAscendedButton", "StoryButton", "TreasuryButton", "ArenaButton", "InvitationList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null,
			"飞升台应由固定场景提供 %" + control_name)
	var candidate_list: VBoxContainer = page.get_node_or_null("%CandidateList")
	if candidate_list == null:
		return
	assert_true(candidate_list.get_child_count() > 0, "已有飞升记录时应生成可操作条目")
	assert_true(_collect_text(page).contains(ascended.name), "条目显示真实飞升者姓名")
	var roster: Button = page.get_node("%AllAscendedButton")
	roster.pressed.emit()
	await tree.process_frame
	assert_eq(panels.get_current_panel(), "ascended_list")
	panels.open_ascension_platform()
	await tree.process_frame
	var page2: Node = panels.get_current_page()
	var candidate_list2: VBoxContainer = page2.get_node("%CandidateList")
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page2, "后台刷新保留飞升台页面")
	assert_true(is_same(page2.get_node("%CandidateList"), candidate_list2), "后台刷新保留固定候选容器")

func test_ascension_platform_uses_world_cultivation_realm_and_required_progress() -> void:
	world.cultivation_path_id = "soul_lantern"
	host.realm = 0
	host.cultivation_progress = 0
	host.alive = true
	host.demon_fallen = false
	var game_state: Node = main.get_node("GameState")
	var buildings: Node = main.get_node("BuildingManager")
	game_state.add_faith(1000000)
	if buildings.get_instance_by_building_id("main_temple") == null:
		buildings.build("main_temple")
	var temple: BuildingInstance = buildings.get_instance_by_building_id("main_temple")
	if temple != null and temple.level < 2:
		buildings.upgrade(temple.instance_id)
	if buildings.get_instance_by_building_id("ascension_platform") == null:
		buildings.build("ascension_platform")
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ascension_platform()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/ascension_platform_panel.tscn")
	var text: String = _collect_text(page)
	assert_true(text.contains("灵动"), "飞升台候选应使用世界自己的境界名")
	assert_true(text.contains("0/320"), "飞升台圆满进度应使用该世界境界的阈值")

func test_ascension_story_uses_fixed_filter_header_and_story_list() -> void:
	var ascended: AscendedCharacter = _create_ascended()
	assert_true(ascended != null)
	if ascended == null:
		return
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ascension_story(ascended.ascended_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/ascension_story_panel.tscn")
	for control_name in ["FilterSummary", "ShowAllButton", "ReturnButton", "StoryList", "EmptyLabel"]:
		assert_true(page.get_node_or_null("%" + control_name) != null,
			"飞升纪事应由固定场景提供 %" + control_name)
	var story_list: VBoxContainer = page.get_node_or_null("%StoryList")
	if story_list == null:
		return
	assert_true(story_list.get_child_count() > 0, "真实飞升应生成可读纪事条目")
	var text: String = _collect_text(page)
	assert_false("sys_" in text or "checkin_system" in text, "纪事不应显示内部系统编号")
	assert_false("未知人物" in text, "已接引人物可从飞升名录识别")
	assert_true(text.contains(ascended.name), "筛选摘要或条目应显示当前飞升者")
	assert_true(text.contains("登神长阶") or text.contains("系统起源"), "条目应显示真实纪事阶段")
	page.get_node("%ShowAllButton").pressed.emit()
	await tree.process_frame
	assert_eq(panels.get_current_panel(), "ascension_story")
	assert_true(panels._story_filter_ascended_id == "", "查看全部只清除筛选，不重新结算纪事")

func test_ascended_profile_nonempty_shows_real_data_and_unequips_once() -> void:
	var ascended: AscendedCharacter = _create_ascended()
	assert_true(ascended != null)
	if ascended == null:
		return
	var granted: Dictionary = EquipmentManager.grant_instance("star_slayer_sword", {
		"acquisition_source": "顶级秘境探索", "acquisition_event_id": "tdd_profile_sword",
		"origin_world_id": WORLD_ID, "origin_character_id": host.character_id, "tick": 2,
	})
	var instance_id: String = str(granted.get("instance_id", ""))
	assert_true(EquipmentManager.equip(instance_id, ascended.ascended_id).get("ok", false))
	ascended.relationship_snapshot[host.character_id] = 3
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ascended_profile(ascended.ascended_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	var content: Control = page.get_node("%ProfileContent")
	assert_true(content.visible and not (page.get_node("%EmptyCard") as Control).visible,
		"有飞升者时显示固定档案内容")
	var equipment_list: VBoxContainer = page.get_node("%EquipmentList")
	assert_eq(equipment_list.get_child_count(), 1, "已装备道具只出现一行")
	var text: String = _collect_text(page)
	assert_true(text.contains("战斗属性与继承") and text.contains("原世界人生") and text.contains("污染与净化历史"))
	assert_true(text.contains("%s(+3)" % host.name), "关系快照应显示原世界人物姓名")
	assert_false(text.contains(host.character_id), "玩家档案不应泄漏内部人物编号")
	var unequip: Button = null
	for button in equipment_list.find_children("*", "Button", true, false):
		if button.text == "卸下":
			unequip = button
			break
	assert_true(unequip != null)
	if unequip == null:
		return
	unequip.pressed.emit()
	unequip.pressed.emit()
	assert_eq(EquipmentManager.get_owner_location(instance_id).get("location", ""), "treasury",
		"重复卸下后道具只回到宝库")
	var history_count: int = 0
	for entry in EquipmentManager.get_instance(instance_id).get("history", []):
		if str(entry.get("action", "")) == "unequipped":
			history_count += 1
	assert_eq(history_count, 1, "重复点击不重复记录卸下")

func test_celestial_treasury_fixed_actions_keep_single_item_ownership() -> void:
	var ascended: AscendedCharacter = _create_ascended()
	assert_true(ascended != null)
	if ascended == null:
		return
	var sword: Dictionary = EquipmentManager.grant_instance("star_slayer_sword", {
		"acquisition_source": "顶级秘境探索", "acquisition_event_id": "tdd_treasury_sword",
		"origin_world_id": WORLD_ID, "origin_character_id": host.character_id, "tick": 3,
	})
	var panel_item: Dictionary = EquipmentManager.grant_instance("changming_deng", {
		"acquisition_source": "世界净化奖励", "acquisition_event_id": "tdd_treasury_lamp",
		"origin_world_id": WORLD_ID, "origin_character_id": "", "tick": 3,
	})
	var sword_id: String = str(sword.get("instance_id", ""))
	var panel_id: String = str(panel_item.get("instance_id", ""))
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_celestial_treasury()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/celestial_treasury_panel.tscn")
	for control_name in ["TreasurySummary", "ItemList", "EmptyLabel",
		"BarrierButton", "AscendedListButton", "PlatformButton"]:
		assert_true(page.get_node_or_null("%" + control_name) != null,
			"神庭宝库应由固定场景提供 %" + control_name)
	var items: VBoxContainer = page.get_node_or_null("%ItemList")
	if items == null:
		return
	var equip_button: Button = _button_in_card(items, "斩星剑", "装备给 " + ascended.name)
	assert_true(equip_button != null, "宝库道具卡应提供装备给当前飞升者的按钮")
	if equip_button == null:
		return
	equip_button.pressed.emit()
	equip_button.pressed.emit()
	assert_eq(EquipmentManager.get_owner_location(sword_id), {"location": "equipped", "owner": ascended.ascended_id})
	assert_eq(_history_action_count(sword_id, "equipped"), 1, "重复装备只记录一次")
	var unequip_button: Button = _button_in_card(items, "斩星剑", "卸下回宝库")
	assert_true(unequip_button != null)
	if unequip_button == null:
		return
	unequip_button.pressed.emit()
	unequip_button.pressed.emit()
	assert_eq(EquipmentManager.get_owner_location(sword_id).get("location", ""), "treasury")
	assert_eq(_history_action_count(sword_id, "equipped"), 1, "卸下不复制道具归属")
	var install_button: Button = _button_in_card(items, "长明灯", "嵌入神域结界")
	assert_true(install_button != null)
	if install_button == null:
		return
	install_button.pressed.emit()
	install_button.pressed.emit()
	assert_eq(EquipmentManager.get_owner_location(panel_id).get("location", ""), "barrier")
	assert_eq(_history_action_count(panel_id, "installed_barrier"), 1, "重复嵌入只记录一次")
	var remove_button: Button = _button_in_card(items, "长明灯", "移出结界")
	assert_true(remove_button != null)
	if remove_button == null:
		return
	remove_button.pressed.emit()
	assert_eq(EquipmentManager.get_owner_location(panel_id).get("location", ""), "treasury")

func test_training_arena_fixed_formation_controls_update_real_formation_and_report() -> void:
	var ascended: AscendedCharacter = _create_ascended()
	assert_true(ascended != null)
	if ascended == null:
		return
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	var ascensions: Node = main.get_node("AscensionManager")
	panels.open_training_arena()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/training_arena_panel.tscn")
	for control_name in ["FormationSummary", "FormationEffects", "PresetBalanced", "PresetAssault",
		"PresetGuard", "PresetCustom", "FrontSelect", "MidSelect", "RearSelect", "FrontInfo",
		"MidInfo", "RearInfo", "InjuryCard", "SimulateButton", "BarrierButton",
		"AscendedListButton", "PlatformButton", "ReportCard", "ReportLabel"]:
		assert_true(page.get_node_or_null("%" + control_name) != null,
			"演武场应由固定场景提供 %" + control_name)
	var assault: Button = page.get_node_or_null("%PresetAssault")
	var front: OptionButton = page.get_node_or_null("%FrontSelect")
	var simulate: Button = page.get_node_or_null("%SimulateButton")
	if assault == null or front == null or simulate == null:
		return
	assault.pressed.emit()
	assert_eq(str(ascensions.get_formation().get("preset", "")), "assault", "阵型按钮调用真实编队管理器")
	assert_true(assault.text.begins_with("✓"), "当前阵型标记落在固定按钮上")
	var ascended_index: int = -1
	for index in range(front.item_count):
		if str(front.get_item_metadata(index)) == ascended.ascended_id:
			ascended_index = index
			break
	assert_true(ascended_index > 0)
	if ascended_index <= 0:
		return
	front.select(ascended_index)
	front.item_selected.emit(ascended_index)
	assert_eq(str((ascensions.get_formation().get("slots", {}) as Dictionary).get("front", "")),
		ascended.ascended_id, "固定下拉写入真实前卫席位")
	var reports_before: int = ascensions.get_arena_reports().size()
	simulate.pressed.emit()
	assert_eq(ascensions.get_arena_reports().size(), reports_before + 1,
		"一次模拟战只新增一份报告")
	var report_card: Control = page.get_node("%ReportCard")
	assert_true(report_card.visible and not (page.get_node("%ReportLabel") as Label).text.is_empty(),
		"报告写入固定卡片")
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留演武场页")
	assert_true(is_same(page.get_node("%PresetAssault"), assault), "后台刷新保留固定阵型按钮")
	assert_true(is_same(page.get_node("%FrontSelect"), front), "后台刷新保留固定席下拉")
	assert_eq(front.selected, ascended_index, "后台刷新保留当前席位选择")

func test_divine_barrier_uses_fixed_summary_controls_and_campaign_list() -> void:
	var ascended: AscendedCharacter = _create_ascended()
	assert_true(ascended != null)
	if ascended == null:
		return
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_divine_barrier()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/divine_barrier_panel.tscn")
	for control_name in ["BarrierSummary", "BarrierInstalled", "RepairButton", "TreasuryButton",
		"ArenaButton", "CampaignList", "FallenRecords", "FallenTitle"]:
		assert_true(page.get_node_or_null("%" + control_name) != null,
			"神域结界应由固定场景提供 %" + control_name)
	var summary: Label = page.get_node_or_null("%BarrierSummary")
	var campaigns: VBoxContainer = page.get_node_or_null("%CampaignList")
	var repair: Button = page.get_node_or_null("%RepairButton")
	if summary == null or campaigns == null or repair == null:
		return
	assert_true(summary.text.contains("耐久") and summary.text.contains("/"), "摘要来自真实结界状态")
	var campaign_text: String = _collect_text(campaigns)
	assert_true(campaign_text.contains("虚空斥候") and campaign_text.contains("黑潮来袭")
		and campaign_text.contains("天魔统领"), "固定列表包含三场真实入侵战役")
	repair.pressed.emit()
	assert_eq(main.get_node("InvasionManager").get_barrier_state().get("broken", false), false,
		"修复按钮调用真实结界管理器")
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留结界页")
	assert_true(is_same(page.get_node("%RepairButton"), repair), "后台刷新保留固定修复按钮")
	assert_true(is_same(page.get_node("%CampaignList"), campaigns), "后台刷新保留固定战役容器")

func _button_in_card(list: Node, card_text: String, button_prefix: String) -> Button:
	for card in list.get_children():
		if not _collect_text(card).contains(card_text):
			continue
		for button in card.find_children("*", "Button", true, false):
			if str(button.text).begins_with(button_prefix):
				return button
	return null

func _history_action_count(instance_id: String, action: String) -> int:
	var count: int = 0
	for entry in EquipmentManager.get_instance(instance_id).get("history", []):
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("action", "")) == action:
			count += 1
	return count

func test_ascended_list_uses_fixed_filters_and_preserves_mode_across_refresh() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ascended_list()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/ascended_list_panel.tscn")
	for control_name in ["FilterButton", "SortButton", "ReturnButton", "ArenaButton", "AscendedList", "EmptyLabel"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "飞升者名录应由固定场景提供 %" + control_name)
	var filter_button: Button = page.get_node("%FilterButton")
	var sort_button: Button = page.get_node("%SortButton")
	assert_eq(page.filter_mode, "all")
	assert_eq(page.sort_mode, "rank")
	filter_button.pressed.emit()
	await tree.process_frame
	assert_eq(page.filter_mode, "healthy", "一次点击切到下一个筛选模式")
	sort_button.pressed.emit()
	await tree.process_frame
	assert_eq(page.sort_mode, "world", "一次点击切到下一个排序模式")
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留名录页")
	assert_true(is_same(page.get_node("%FilterButton"), filter_button), "后台刷新保留固定筛选按钮")
	assert_eq(page.filter_mode, "healthy")
	assert_eq(page.sort_mode, "world")

func test_ascended_profile_empty_and_report_controls_are_fixed_scene_nodes() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ascended_profile("")
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/ascended_profile_panel.tscn")
	for control_name in ["EmptyCard", "ProfileContent", "NameLabel", "EquipmentList", "ReturnButton", "OriginHostButton"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "飞升者档案应由固定场景提供 %" + control_name)
	assert_true((page.get_node("%EmptyCard") as Control).visible, "尚无飞升者时显示固定空态")
	assert_false((page.get_node("%ProfileContent") as Control).visible, "无档案时隐藏详情容器")
	assert_false((page.get_node("%OriginHostButton") as Control).visible, "无原宿主时不显示跳转入口")

func _collect_text(root: Node) -> String:
	var parts: PackedStringArray = []
	for node in root.find_children("*", "Control", true, false):
		if node is Label or node is Button or node is RichTextLabel or node is OptionButton:
			parts.append(str(node.get("text")))
	return "\n".join(parts)
