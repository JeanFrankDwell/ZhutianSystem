extends "res://tests/fixtures/bound_host.gd"

func test_character_profile_fixed_selector_only_lists_known_people_and_survives_refresh() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_character_profile(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/character_profile_panel.tscn")
	var picker: OptionButton = page.get_node_or_null("%CharacterSelect")
	var body: VBoxContainer = page.get_node_or_null("%Body")
	assert_true(picker != null and body != null, "人物档案应由固定场景提供人物选择器与正文容器")
	if picker == null or body == null:
		return
	assert_eq(picker.item_count, world.known_people().size(), "人物选择器只列出已经结识的人物")
	assert_true(picker.item_count < world.characters.size(), "夹具应包含未结识人物，不能泄漏全部世界角色")
	assert_true(picker.item_count > 0)
	var selected_before: int = picker.selected
	var body_instance: VBoxContainer = body
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留人物档案页实例")
	assert_true(is_same(page.get_node("%CharacterSelect"), picker), "后台刷新保留固定人物选择器")
	assert_eq(picker.selected, selected_before, "刷新不丢失当前人物选择")
	assert_true(is_same(page.get_node("%Body"), body_instance), "刷新保留固定正文容器")

func test_character_profile_non_host_does_not_show_private_corruption_or_goals() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	var people: Array = world.known_people()
	if people.size() < 2:
		assert_true(true)
		return
	var other: CharacterInstance = people[1]
	panels.open_character_profile(WORLD_ID, other.character_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	var body: VBoxContainer = page.get_node("%Body")
	var text_parts: Array[String] = []
	for node in body.find_children("*", "Label", true, false):
		text_parts.append((node as Label).text)
	var text: String = "\n".join(text_parts)
	assert_true(text.contains("此人的私事尚未向宿主倾诉"), "非宿主只显示公开档案并说明私事未倾诉")
	assert_false(text.contains("天魔腐化状态"), "非宿主不显示腐化详情")
	assert_false(text.contains("心愿与抱负"), "非宿主不显示私人目标")

func test_relationship_graph_fixed_selector_and_graph_slot_survive_refresh() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_relationship_graph(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/relationship_graph_panel.tscn")
	var picker: OptionButton = page.get_node_or_null("%CenterSelect")
	var slot: Control = page.get_node_or_null("%GraphSlot")
	assert_true(picker != null and slot != null, "关系图应由固定场景提供中心人物选择器与图槽")
	if picker == null or slot == null:
		return
	assert_eq(picker.item_count, world.known_people().size(), "关系图选择器只包含已知人物")
	assert_true(slot.get_child_count() == 1, "图槽中应有一张真实关系图")
	var selected_before: int = picker.selected
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留关系图页面")
	assert_true(is_same(page.get_node("%CenterSelect"), picker), "后台刷新保留固定中心人物选择器")
	assert_eq(picker.selected, selected_before, "后台刷新保留当前中心人物")
	assert_true(slot.get_child_count() == 1, "刷新只存在一张关系图，不叠加旧实例")

func test_event_timeline_fixed_filters_preserve_mode_across_refresh() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_event_timeline(WORLD_ID, "major")
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/event_timeline_panel.tscn")
	for control_name in ["FilterAllButton", "FilterNormalButton", "FilterMajorButton", "FilterAIButton", "EventList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "时间线应由固定场景提供 %" + control_name)
	var major: Button = page.get_node("%FilterMajorButton")
	var normal: Button = page.get_node("%FilterNormalButton")
	assert_true(major.disabled and major.text.begins_with("●"), "重大事件筛选显示为当前项")
	normal.pressed.emit()
	await tree.process_frame
	assert_eq(page.filter_mode, "normal")
	assert_true(normal.disabled and normal.text.begins_with("●"), "主动筛选立即更新固定按钮状态")
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留时间线页实例")
	assert_true(is_same(page.get_node("%FilterNormalButton"), normal), "后台刷新保留固定筛选按钮")
	assert_eq(page.filter_mode, "normal", "后台刷新保留当前筛选模式")

func test_world_view_uses_fixed_scene_controls_and_refreshes_in_place() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/world_view_panel.tscn")
	for control_name in ["ReturnMainButton", "CharacterProfileButton", "RelationshipButton",
		"TimelineButton", "CommunicationButton", "QuestEditorButton", "AISettingsButton",
		"ChaptersButton", "IntelButton", "PollutionButton", "EndingButton", "ArtifactButton",
		"MapSlot", "RegionInfoLabel", "FriendGrid", "EventList", "HostCardSlot",
		"QuestList", "MoreEventsButton"]:
		assert_true(page.get_node_or_null("%" + control_name) != null,
			"世界观察应由固定场景提供 %" + control_name)
	var map_slot: Control = page.get_node_or_null("%MapSlot")
	var profile: Button = page.get_node_or_null("%CharacterProfileButton")
	assert_true(map_slot != null and map_slot.get_child_count() == 1, "地图应放入固定地图槽")
	if map_slot == null or profile == null:
		return
	var map_before: Node = map_slot.get_child(0)
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "后台刷新保留世界观察页实例")
	assert_true(is_same(page.get_node("%CharacterProfileButton"), profile), "后台刷新保留固定操作按钮")
	assert_true(is_same(map_slot.get_child(0), map_before), "同世界刷新复用地图控件，不重建整页")

func test_chapters_uses_fixed_list_and_opens_story_from_row_action() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	var guest: CharacterInstance = null
	for candidate in world.characters:
		if candidate != host and candidate.alive:
			guest = candidate
			break
	assert_true(guest != null)
	if guest == null:
		return
	var scene_data := {
		"cast": [host.character_id, guest.character_id],
		"names": [host.name, guest.name],
		"place": world.get_region_name(host.location_id),
		"day": 3,
		"title": "固定场景中的旧事",
		"lines": [[-1, "风过山门。"], [1, "今日再试一次。"]],
	}
	world.world_flags["days_" + host.character_id] = [scene_data]
	panels.open_chapters()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/chapters_panel.tscn")
	var list: VBoxContainer = page.get_node_or_null("%EntryList")
	assert_true(list != null, "浮生录应由固定场景提供条目容器")
	if list == null:
		return
	assert_true(page.get_node_or_null("%EmptyLabel") is Label, "浮生录空态应为固定控件")
	assert_eq(list.get_child_count(), 1, "一条旧事只生成一张条目")
	var read_button: Button = null
	for button in list.find_children("*", "Button", true, false):
		if button.text == "阅读":
			read_button = button
			break
	assert_true(read_button != null)
	if read_button == null:
		return
	read_button.pressed.emit()
	await tree.process_frame
	var battle: Control = main.get_node("BattleLayer/BattlePanel")
	assert_true(battle.visible and is_instance_valid(battle._stage), "条目操作应打开对应剧情")
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	assert_true(panels.get_current_page() == page, "世界刷新保留浮生录页实例")
	assert_true(is_same(page.get_node("%EntryList"), list), "刷新保留固定条目容器")
