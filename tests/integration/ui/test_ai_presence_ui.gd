extends "res://tests/fixtures/bound_host.gd"

const AIPresence := preload("res://scripts/world/ai_presence.gd")

func _labels(root: Node) -> Array[String]:
	var out: Array[String] = []
	for node in root.find_children("*", "Label", true, false):
		out.append((node as Label).text)
	return out

func test_world_view_shows_thought_decision_rumor_and_scribe() -> void:
	AIPresence.set_thought(world, host.character_id, "想为师父寻一味灵草", world.world_time, "为师父寻药")
	host.decision_history.append({"world_day": int(world.world_time), "kind": "last_ferry", "chosen_action": "save", "action_label": "先救人", "source": "ai", "reason": "不忍见死不救", "outcome": "", "result": {}})
	AIPresence.set_region_rumor(world, host.location_id, "雾起时山道尽头传来钟声。", world.world_time)
	AIPresence.set_scribe(world, "山门无事，暗流潜行。", [], world.world_time)
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	var text: String = "\n".join(_labels(page))
	assert_true(text.contains("此刻所想：想为师父寻一味灵草"), "宿主卡显示此刻所想")
	assert_true(text.contains("最近抉择") and text.contains("先救人"), "宿主卡显示最近抉择")
	assert_true(text.contains("不忍见死不救"), "抉择卡带 AI 理由")
	assert_true(text.contains("风闻：雾起时山道尽头传来钟声。"), "区域信息显示风闻")
	assert_true(text.contains("世界书记官") and text.contains("山门无事"), "动态区显示书记官近况")
	assert_false(text.contains("AI 续写"), "不再以 AI 续写标注角色话语")

func test_profile_relationship_graph_and_timeline_surface_ai_texts() -> void:
	AIPresence.set_autobiography(world, host.character_id, "这些年我一路走到今天，仍记得最初想守护的人。", world.world_time)
	var other: CharacterInstance = null
	for p in world.known_people():
		if p != host:
			other = p
			break
	if other != null:
		AIPresence.set_relationship_note(world, host.character_id, other.character_id, "此人嘴上刻薄，心里却总记着我。", world.world_time)
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_character_profile(WORLD_ID, host.character_id)
	await tree.process_frame
	var body: VBoxContainer = panels.get_current_page().get_node("%Body")
	var prof_text: String = "\n".join(_labels(body))
	assert_true(prof_text.contains("自述 · 第"), "档案显示年记自述")
	assert_true(prof_text.contains("仍记得最初想守护的人"))
	if other != null:
		assert_true(prof_text.contains("关系评语") and prof_text.contains("嘴上刻薄"), "档案显示关系评语")
		panels.open_relationship_graph(WORLD_ID, host.character_id)
		await tree.process_frame
		var details: VBoxContainer = panels.get_current_page().get_node("%Details")
		var gr_text: String = "\n".join(_labels(details))
		assert_true(gr_text.contains("嘴上刻薄"), "关系图页展示关系评语")
	var events: Array = world.journey_events(host)
	events.append({"event_id": "evt_ui_ai_test", "event_type": "realm_breakthrough", "world_time": int(world.world_time), "participants": [host.character_id], "narrative_text": "规则原文：他突破到了筑基。", "ai_narrative": "山雾散开，他于石上睁眼，气息已不同往昔。", "state_changes": {}, "location_id": host.location_id})
	world.world_flags["journey_" + host.character_id] = events
	panels.open_event_timeline(WORLD_ID, "all")
	await tree.process_frame
	var tl_page: Node = panels.get_current_page()
	var tl_text: String = "\n".join(_labels(tl_page.get_node("%EventList")))
	assert_true(tl_text.contains("山雾散开，他于石上睁眼"), "时间线展示 AI 叙事文本")
	assert_false(tl_text.contains("AI 续写"), "默认不暴露 AI 续写标签")
	main.get_node("AIServiceClient").apply_settings({"show_ai_source": true})
	tl_page.refresh(WORLD_ID, "all")
	await tree.process_frame
	var tl_debug: String = "\n".join(_labels(tl_page.get_node("%EventList")))
	assert_true(tl_debug.contains("模型生成"), "调试开关打开后标注模型生成")
	assert_true(tl_debug.contains("原记载：规则原文"), "调试模式显示原记载")
	main.get_node("AIServiceClient").apply_settings({"show_ai_source": false})

func test_communication_panel_shows_host_order_and_confirms() -> void:
	AIPresence.set_pending_order(world, host.character_id, "pause_pursuit", "好，我缓一缓。", "先别去冒险")
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	var updates: VBoxContainer = page.get_node("%Updates")
	var text: String = "\n".join(_labels(updates))
	assert_true(text.contains("宿主的请求") and text.contains("暂缓远行与冒险"), "通讯页显示待确认意旨")
	page.call("_confirm_order", true)
	await tree.process_frame
	assert_true(AIPresence.is_pause_pursuit(world, host.character_id), "通讯页确认后真的生效")
	assert_true(AIPresence.get_pending_order(world, host.character_id).is_empty())

func test_ai_settings_exposes_show_source_debug_toggle() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_ai_settings()
	await tree.process_frame
	var page: Node = panels.get_current_page()
	assert_true(page.get_node_or_null("%ShowSourceCheck") != null, "AI 设置提供显示来源调试开关")