extends "res://tests/fixtures/bound_host.gd"
## 飞升击杀名单 UI：入口显隐、对手列表、目标情报与发布击杀令。

func _collect_text(root: Node) -> String:
	var parts: PackedStringArray = []
	for node in root.find_children("*", "Control", true, false):
		if node is Label or node is Button or node is RichTextLabel or node is OptionButton:
			parts.append(str(node.get("text")))
	return "\n".join(parts)

func _card_by_name(list: Node, target_name: String) -> Control:
	for child in list.get_children():
		if child is Control and _collect_text(child).contains(target_name):
			return child
	return null

func _button_in_card(card: Node, prefix: String) -> Button:
	for button in card.find_children("*", "Button", true, false):
		if str(button.text).contains(prefix):
			return button
	return null

func test_kill_list_hidden_before_host_reaches_peak() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	host.realm = 0
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var world_page: Control = panels.get_current_page()
	var button: Button = world_page.get_node("%KillListButton")
	assert_false(button.visible, "宿主未到最高境界时不显示飞升击杀名单按钮")

func test_peak_host_can_view_rival_info_and_publish_kill_order() -> void:
	var limit: int = world.get_realm_limit()
	host.realm = limit
	host.health = 100
	host.in_battle = false
	var peaks: Array[CharacterInstance] = []
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive and not c.ascended:
			c.realm = mini(int(c.realm), limit - 1)
			c.in_battle = false
			c.ascended = false
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive and peaks.size() < 2:
			c.realm = limit
			peaks.append(c)
	assert_true(peaks.size() >= 2, "需要至少两名最高境界对手")
	if peaks.size() < 2:
		return
	var target: CharacterInstance = peaks[0]
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var world_page: Control = panels.get_current_page()
	var kill_button: Button = world_page.get_node("%KillListButton")
	assert_true(kill_button.visible, "宿主达到最高境界后显示飞升击杀名单入口")
	assert_true(kill_button.text.contains("飞升击杀名单") and kill_button.text.contains("2"), "入口显示当前巅峰对手数量")
	kill_button.pressed.emit()
	await tree.process_frame
	var page: Control = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/peak_kill_list_panel.tscn")
	for control_name in ["SummaryLabel", "OrderStatus", "MethodSelect", "RivalList", "EmptyCard", "DetailCard", "DetailBody"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "击杀名单应由固定场景提供 %" + control_name)
	var list: VBoxContainer = page.get_node("%RivalList")
	var card: Control = _card_by_name(list, target.name)
	assert_true(card != null, "击杀名单列出真实最高境界对手")
	if card == null:
		return
	assert_true(_collect_text(page).contains("指定击杀并发布"), "对手卡片提供指定击杀并发布入口")
	var view_button: Button = _button_in_card(card, "查看信息")
	assert_true(view_button != null, "对手卡片提供查看信息按钮")
	if view_button == null:
		return
	view_button.pressed.emit()
	await tree.process_frame
	assert_true((page.get_node("%DetailCard") as Control).visible, "点击查看信息后显示目标情报卡")
	var detail: String = (page.get_node("%DetailBody") as Label).text
	assert_true(detail.contains(target.name) and detail.contains("战力") and detail.contains("交好者"), "情报卡展示目标姓名、战力与交好者风险")
	var picker: OptionButton = page.get_node("%MethodSelect")
	var poison_index := -1
	for index in range(picker.item_count):
		if str(picker.get_item_metadata(index)) == "poison":
			poison_index = index
			break
	assert_true(poison_index >= 0, "手法下拉包含下毒")
	if poison_index >= 0:
		picker.select(poison_index)
	card = _card_by_name(page.get_node("%RivalList"), target.name)
	var publish_button: Button = _button_in_card(card, "指定击杀并发布")
	assert_true(publish_button != null)
	if publish_button != null:
		publish_button.pressed.emit()
		await tree.process_frame
	var order: Dictionary = world.world_flags.get("peak_hunt_order_" + host.character_id, {})
	assert_eq(str(order.get("target_id", "")), target.character_id, "界面发布后写入指定目标")
	assert_eq(str(order.get("method", "")), "poison", "界面发布后记录选定手法")
	assert_true((page.get_node("%OrderStatus") as Label).text.contains(target.name) and (page.get_node("%OrderStatus") as Label).text.contains("下毒"), "页面刷新显示当前击杀令与手法")
	var comm_found := false
	for entry in world.system_communications:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("kind", "")) == "peak_hunt_order" and str(entry.get("target_id", "")) == target.character_id:
			comm_found = true
	assert_true(comm_found, "发布击杀令后系统通讯留有记录")

func test_peak_host_without_rivals_sees_empty_kill_list() -> void:
	var limit: int = world.get_realm_limit()
	host.realm = limit
	host.health = 100
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive:
			c.realm = mini(int(c.realm), limit - 1)
			c.ascended = false
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var world_page: Control = panels.get_current_page()
	var button: Button = world_page.get_node("%KillListButton")
	assert_true(button.visible, "宿主达到最高境界后，即使没有对手也显示击杀名单入口")
	assert_true(button.text.contains("飞升击杀名单") and button.text.contains("0"), "空名单入口显示 0 人")
	button.pressed.emit()
	await tree.process_frame
	var page: Control = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/peak_kill_list_panel.tscn")
	assert_true((page.get_node("%EmptyCard") as Control).visible, "空名单打开后显示固定空态说明")
	assert_true(_collect_text(page).contains("没有需要清除的最高境界修行者"), "空态说明当前无需击杀巅峰对手")
