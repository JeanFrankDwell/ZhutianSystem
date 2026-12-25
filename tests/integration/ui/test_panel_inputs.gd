extends "res://tests/fixtures/bound_host.gd"

var panels: Control
var ui: Control

func _option_index(option: OptionButton, metadata: String) -> int:
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == metadata:
			return index
	return -1

func before_each() -> void:
	await super.before_each()
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")

func test_quest_editor_form_is_scene_authored() -> void:
	panels.open_quest_editor(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/player_quest_editor_panel.tscn")
	for control_name in ["TitleEdit", "TypeSelect", "DeadlineEdit", "DescriptionEdit", "PublishButton", "QuestList"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "任务编辑器应由场景提供 %" + control_name)

func test_quest_draft_caret_type_and_params_survive_live_refresh() -> void:
	panels.open_quest_editor(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: PlayerQuestEditorPanel = panels.get_current_page()
	var title: LineEdit = page.get_node("%TitleEdit")
	var type_select: OptionButton = page.get_node("%TypeSelect")
	var count_edit: LineEdit = page.get_node("%CountEdit")
	var count_row: Control = page.get_node("%ParamCount")
	var type_index: int = _option_index(type_select, "cultivate_times")
	assert_true(type_index >= 0, "夹具应包含修炼次数任务类型")
	type_select.select(type_index)
	type_select.item_selected.emit(type_index)
	title.text = "测试任务"
	title.grab_focus()
	title.caret_column = 2
	count_edit.text = "5"
	var host_info: Label = page.get_node("%HostInfo")
	var old_info: String = host_info.text
	var state: Node = main.get_node("GameState")
	var old_faith: int = int(state.faith)

	state.add_faith(3)
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame

	assert_true(is_instance_valid(page) and panels.get_current_page() == page, "后台刷新不替换页面")
	assert_true(is_same(title, page.get_node("%TitleEdit")), "标题输入节点保持同一实例")
	assert_eq(title.text, "测试任务", "刷新后保留草稿")
	assert_true(title.has_focus(), "刷新后保留焦点")
	assert_eq(title.caret_column, 2, "刷新后保留光标")
	assert_eq(type_select.selected, type_index, "刷新后保留任务类型")
	assert_eq(count_edit.text, "5", "刷新后保留参数草稿")
	assert_true(count_row.visible, "修炼次数参数行按当前类型显示")
	assert_true(host_info.text != old_info, "宿主实时信息继续更新")
	assert_true(host_info.text.contains("主世界信仰：%d" % (old_faith + 3)), "刷新显示最新信仰")

func test_quest_publish_creates_one_task_and_cancel_refunds_once() -> void:
	panels.open_quest_editor(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: PlayerQuestEditorPanel = panels.get_current_page()
	var title: LineEdit = page.get_node("%TitleEdit")
	var type_select: OptionButton = page.get_node("%TypeSelect")
	var publish: Button = page.get_node("%PublishButton")
	host.system_trust = 100
	var type_index: int = _option_index(type_select, "cultivate_times")
	assert_true(type_index >= 0, "夹具应包含无需额外目标的修炼任务")
	type_select.select(type_index)
	type_select.item_selected.emit(type_index)
	title.text = "只发布一次"
	var quests: Node = main.get_node("QuestManager")
	var state: Node = main.get_node("GameState")
	var before_count: int = quests.get_all_quests().size()
	var before_faith: int = int(state.faith)
	page.refresh_live_data()
	page.refresh_live_data()
	publish.pressed.emit()
	await tree.process_frame

	var player_quests: Array = []
	for quest in quests.get_all_quests():
		if str(quest.get("title", "")) == "只发布一次":
			player_quests.append(quest)
	assert_eq(player_quests.size(), 1, "单次确认只生成一条任务")
	assert_eq(quests.get_all_quests().size(), before_count + 1, "刷新不重复连接发布按钮")
	assert_true(page.last_result_text.find("发布成功") >= 0, page.last_result_text)
	if player_quests.size() != 1:
		return
	var quest: Dictionary = player_quests[0]
	var reserve: int = int(quest.get("reserved_faith", 0))
	var refunded_already: bool = bool(quest.get("reservation_refunded", false))
	assert_eq(int(state.faith), before_faith - (0 if refunded_already else reserve), "只扣一次预留")
	var cancel_button: Button = null
	for button in page.get_node("%QuestList").find_children("*", "Button", true, false):
		if button.text == "取消并退回":
			cancel_button = button
			break
	assert_true(cancel_button != null, "可取消任务显示取消按钮")
	if cancel_button == null:
		return
	var faith_before_cancel: int = int(state.faith)
	cancel_button.pressed.emit()
	cancel_button.pressed.emit()
	await tree.process_frame
	assert_eq(int(state.faith), faith_before_cancel + reserve, "同一取消操作重复触发也只退回一次预留")

func test_communication_form_is_scene_authored() -> void:
	panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_eq(page.scene_file_path, "res://ui/panels/system_communication_panel.tscn")
	for control_name in ["ConversationSelect", "ChatInput", "SendButton", "AdviceRow", "GiftRow", "Updates"]:
		assert_true(page.get_node_or_null("%" + control_name) != null, "系统通讯应由场景提供 %" + control_name)

func test_unsent_communication_draft_survives_live_refresh() -> void:
	panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: SystemCommunicationPanel = panels.get_current_page()
	var input: LineEdit = page.get_node("%ChatInput")
	var location: Label = page.get_node("%LocationInfo")
	input.text = "还没发送的话"
	input.grab_focus()
	input.caret_column = 3
	var old_location: String = location.text

	host.health = 73
	panels._request_refresh()
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame

	assert_true(is_same(input, page.get_node("%ChatInput")), "刷新不替换输入控件")
	assert_eq(input.text, "还没发送的话", "未发送草稿跨刷新保留")
	assert_true(input.has_focus(), "刷新后保留焦点")
	assert_eq(input.caret_column, 3, "刷新后保留光标")
	assert_true(location.text != old_location and location.text.contains("健康 73/100"), "实时位置信息继续更新")

func test_communication_actions_target_current_host_and_apply_once() -> void:
	var state: Node = main.get_node("GameState")
	var before_faith: int = int(state.faith)
	panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: SystemCommunicationPanel = panels.get_current_page()
	var input: LineEdit = page.get_node("%ChatInput")
	var send: Button = page.get_node("%SendButton")
	var updates: VBoxContainer = page.get_node("%Updates")

	input.text = "请保重"
	var comm_count: int = world.system_communications.size()
	send.pressed.emit()
	send.pressed.emit()
	assert_eq(world.system_communications.size(), comm_count + 2, "一次对话只追加玩家与系统两条记录")
	assert_eq(input.text, "", "发送成功后清空已提交草稿")
	assert_true(page.last_result_text.begins_with("对话："), page.last_result_text)

	comm_count = world.system_communications.size()
	var advice_row: HBoxContainer = page.get_node("%AdviceRow")
	assert_true(advice_row.get_child_count() > 0, "建议按钮由配置生成")
	(advice_row.get_child(0) as Button).pressed.emit()
	assert_true(world.system_communications.size() > comm_count, "建议提交到当前宿主并留下记录")
	assert_true(page.last_result_text.begins_with("建议："), page.last_result_text)

	var gift_button: Button = page.get_node("%GiftRow").get_child(0)
	assert_true(gift_button.text.contains("聚气丹"), "首个赐物按钮来自真实赐物配置")
	var gift_cost: int = int(intervention.get_gift_item_def("cultivation_pill").get("faith_cost", 0))
	var faith_before_gift: int = int(state.faith)
	gift_button.pressed.emit()
	assert_eq(int(state.faith), faith_before_gift - gift_cost, "一次赐物只扣除一份信仰")
	assert_true(host.get_item_count("cultivation_pill") >= 1, "道具进入当前宿主库存")

	var request_result: Dictionary = intervention.raise_host_request(WORLD_ID, host.character_id, "请协助测试")
	assert_true(bool(request_result.get("ok", false)), "夹具应能产生宿主请求")
	assert_eq(int(state.faith), before_faith - gift_cost, "对话与建议不改信仰，仅赐物扣一次")
	page.refresh_live_data()
	await tree.process_frame
	var accept_button: Button = null
	for button in updates.find_children("*", "Button", true, false):
		if button.text == "回应并同意":
			accept_button = button
			break
	assert_true(accept_button != null, "待处理宿主请求应显示回应按钮")
	if accept_button == null:
		return
	var trust_before: int = host.system_trust
	var comm_before_response: int = world.system_communications.size()
	accept_button.pressed.emit()
	accept_button.pressed.emit()
	await tree.process_frame
	assert_eq(host.system_trust, clampi(trust_before + 2, 0, 100), "同一请求只增加一次信任")
	assert_eq(world.system_communications.size(), comm_before_response + 1, "同一请求只追加一条回应")
	assert_true(page.last_result_text.contains("请求已处理"), "重复回应显示已处理而非再次生效")

func test_communication_without_bound_host_does_not_apply_hidden_actions() -> void:
	panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: SystemCommunicationPanel = panels.get_current_page()
	var input: LineEdit = page.get_node("%ChatInput")
	input.text = "不应送出"
	host.system_id = ""
	page.refresh(WORLD_ID, host.character_id)
	assert_false(page.get_node("%Form").visible, "无可用宿主时隐藏操作表单")
	assert_true(page.get_node("%NoHostLabel").visible, "无可用宿主时显示空态")
	var state: Node = main.get_node("GameState")
	var faith_before: int = int(state.faith)
	var comm_before: int = world.system_communications.size()
	(page.get_node("%SendButton") as Button).pressed.emit()
	((page.get_node("%AdviceRow") as HBoxContainer).get_child(0) as Button).pressed.emit()
	((page.get_node("%GiftRow") as HBoxContainer).get_child(0) as Button).pressed.emit()
	assert_eq(int(state.faith), faith_before, "隐藏按钮重复触发不扣信仰")
	assert_eq(world.system_communications.size(), comm_before, "无宿主时不写入通讯")
	assert_eq(input.text, "不应送出", "提交失败时保留草稿")

func _second_eligible_host() -> CharacterInstance:
	for character: CharacterInstance in world.characters:
		if character != host and not character.is_competitor:
			character.system_id = "test_second_host_system"
			# 新可见性规则只允许通讯已结识宿主；将第二位宿主加入真实旅程已知集合。
			var met_key: String = "met_" + host.character_id
			if typeof(world.world_flags.get(met_key, null)) != TYPE_ARRAY:
				world.world_flags[met_key] = []
			if not (world.world_flags[met_key] as Array).has(character.character_id):
				(world.world_flags[met_key] as Array).append(character.character_id)
			return character
	return null

func test_communication_target_change_discards_previous_host_draft() -> void:
	var second := _second_eligible_host()
	assert_true(second != null, "夹具应提供第二位宿主")
	if second == null:
		return
	panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: SystemCommunicationPanel = panels.get_current_page()
	var input: LineEdit = page.get_node("%ChatInput")
	input.text = "只对第一位宿主说的话"
	page.refresh(WORLD_ID, second.character_id)
	assert_eq(page.host_id, second.character_id)
	assert_eq(input.text, "", "切换沟通目标后不能沿用可提交给新宿主的旧草稿")

func test_quest_target_change_discards_previous_host_draft() -> void:
	var second := _second_eligible_host()
	assert_true(second != null, "夹具应提供第二位宿主")
	if second == null:
		return
	panels.open_quest_editor(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: PlayerQuestEditorPanel = panels.get_current_page()
	var title: LineEdit = page.get_node("%TitleEdit")
	var description: LineEdit = page.get_node("%DescriptionEdit")
	title.text = "只给第一位宿主的任务"
	description.text = "旧宿主任务描述"
	page.refresh(WORLD_ID, second.character_id)
	assert_eq(page.host_id, second.character_id)
	assert_eq(title.text, "", "切换任务目标后不能保留旧标题")
	assert_eq(description.text, "", "切换任务目标后不能保留旧描述")
