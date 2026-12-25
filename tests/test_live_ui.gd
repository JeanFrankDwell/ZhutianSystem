extends SceneTree
## 在隔离的用户数据目录运行，模拟跨回合操作。可选 UI_TEST_URL 仅用于本机联调。
var failures := 0
var main: Node
var panels: Control
var tm: Node

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, title: String) -> void:
	print("PASS " if ok else "FAIL ", title)
	if not ok:
		failures += 1

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _tick() -> void:
	tm._physics_process(tm.tick_interval / tm.get_time_speed())
	await _frames()

func _mouse(pos: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = pos
	event.global_position = pos
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _button(text: String) -> Button:
	for b in panels._content.find_children("*", "Button", true, false):
		if b.text == text:
			return b
	return null

func _run() -> void:
	root.size = Vector2i(1280,720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames()
	var ui = main.get_node("UI/MainUI")
	ui.game_state.complete_onboarding()
	ui._tutorial.hide()
	panels = ui.get_node("WorldPanels")
	await _frames(6)
	_check(not ui.get_node("OnboardingOverlay").is_open(), "Live UI 夹具已关闭引导遮罩")
	tm = main.get_node("TickManager")
	tm.set_physics_process(false)
	tm.set_speed(4)
	var ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule", "api_key": ""})
	var gs = main.get_node("GameState")
	gs.add_faith(1000000)
	var wm = main.get_node("WorldManager")
	var world := WorldGenerator.generate(wm.get_definition("qingyun_world"), 880101, "ui_test", 1, {"competition": false, "corruption": false})
	wm.restore_state([], [world], 3, "", 1)
	var host: CharacterInstance = world.get_character(world.candidate_host_ids[0])
	host.system_id = "ui_host"
	var friend: CharacterInstance = world.characters[1] if world.characters[1] != host else world.characters[0]
	friend.location_id = host.location_id
	main.get_node("EventManager").record_event(world,"character_meeting",[host.character_id,friend.character_id],host.location_id,{},{"_narrative":"两人结识。"})
	panels.open_world_view(world.world_id)
	await _frames(5)
	var before: int = world.world_time
	var profile := _button("人物档案")
	var pos := profile.get_global_rect().get_center()
	_mouse(pos, true)
	await _frames()
	_check(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT), "mouse held")
	await _tick()
	_check(is_instance_valid(profile) and profile.is_inside_tree() and world.world_time > before, "time passes while button held")
	_mouse(pos, false)
	await _frames()
	_check(panels.get_current_panel() == "character_profile", "release after tick opens profile")
	panels.open_character_profile(world.world_id, host.character_id)
	await _frames()
	var picker: OptionButton = panels._content.find_children("*", "OptionButton", true, false)[0]
	picker.show_popup()
	await _tick()
	_check(is_instance_valid(picker) and picker.get_popup().visible, "dropdown stays open")
	if is_instance_valid(picker):
		picker.get_popup().hide()
		picker.item_selected.emit(1)
	await _tick()
	_check(panels._content.get_child(0).character_id == friend.character_id, "profile selection persists")
	panels.open_event_timeline(world.world_id)
	_button("重大事件").pressed.emit()
	await _tick()
	_check(panels._content.get_child(0).filter_mode == "major", "timeline filter persists")
	panels.open_quest_editor(world.world_id, host.character_id)
	await _frames()
	var editor: PlayerQuestEditorPanel = panels._content.get_child(0)
	editor._type_select.select(1)
	editor._type_select.item_selected.emit(1)
	editor._title_edit.text = "测试任务"
	editor._title_edit.grab_focus()
	editor._title_edit.caret_column = 2
	var old_info := editor._host_info.text
	gs.add_faith(3)
	await _tick()
	_check(is_instance_valid(editor) and editor._title_edit.has_focus() and editor._title_edit.text == "测试任务" and editor._title_edit.caret_column == 2 and editor._type_select.selected == 1 and editor._host_info.text != old_info, "quest draft, caret, type and live stats")
	panels.open_system_communication(world.world_id, host.character_id)
	await _frames()
	var chat: LineEdit = panels._content.find_children("*", "LineEdit", true, false)[0]
	chat.text = "尚未发出的消息"
	await _tick()
	_check(is_instance_valid(chat) and chat.text == "尚未发出的消息", "chat draft survives tick")
	panels.open_ai_settings()
	await _frames(5)
	var form: AISettingsPanel = panels._content.get_child(0)
	var key := form._api_key_edit
	_check(key.secret and panels._scroll.get_global_rect().encloses(key.get_global_rect()), "masked key visible without scrolling")
	_check(panels._scroll.get_global_rect().encloses(_button("保存并应用").get_global_rect()), "save action visible")
	var marker := "fake-ui-session-" + str(Time.get_ticks_usec())
	var test_url := OS.get_environment("UI_TEST_URL")
	form._base_url_edit.text = test_url if test_url != "" else "http://127.0.0.1:8765"
	form._provider_select.select(0)
	form._enable_check.button_pressed = true
	key.grab_focus()
	key.text = marker
	for speed in [1,2,4]:
		tm.set_speed(speed)
		await _tick()
		_check(is_instance_valid(key) and key.text == marker and key.has_focus() and tm.get_time_speed() == speed, "AI input at %dx" % speed)
	if test_url != "" and ai.accepts_session_key(test_url):
		await form._test_connection()
		_check(form._model_ids == ["first", "second"] and key.text == marker, "models loaded and deduplicated")
		form._model_select.select(1)
		_button("保存并应用").pressed.emit()
		_check(key.text == "" and ai.has_api_key() and ai.is_ai_active() and ai.get_config().model == "second", "selected model saved")
		_check(marker not in FileAccess.get_file_as_string(ai.USER_SETTINGS_PATH) and marker not in JSON.stringify([ai.get_config(),ai.get_status()]), "no plaintext key")
		var fresh = load("res://scripts/world/ai_service_client.gd").new()
		root.add_child(fresh)
		_check(fresh.has_api_key() and fresh.is_ai_active() and fresh.get_config().model == "second", "settings restored")
		var replies := []
		fresh.ai_request_completed.connect(func(_rid, body, _meta): replies.append(body))
		for ep in ["/dialogue","/narrative","/memory/summarize","/decision"]:
			fresh._enqueue(ep, {"world_id":"local","character_id":"test","message":"local UI test","legal_actions":[{"action_id":"walk"}],"decision_id":"d1"}, {"kind":"ui_test"})
		for i in 400:
			if replies.size() == 4:
				break
			await process_frame
		_check(replies.size() == 4 and replies.any(func(r): return r.get("reply") == "verified") and replies.any(func(r): return r.get("action_id") == "walk" and r.get("decision_id") == "d1"), "four direct chat paths")
		fresh.queue_free()
		key.text = "bad"
		key.text_changed.emit("bad")
		await form._test_connection()
		_check(not form._verified and not form._model_ids.size() and "密钥" in form._result.text, "401 invalidates stale models")
		_button("清除密钥").pressed.emit()
		_button("确认清除").pressed.emit()
		_check(not ai.has_api_key() and not ai.is_enabled() and "protected_key" not in FileAccess.get_file_as_string(ai.USER_SETTINGS_PATH), "clear removes stored credentials")
	else:
		ai.apply_settings({"base_url": "http://127.0.0.1:8788/v1", "api_key": marker})
		_check(ai.has_api_key() and marker not in JSON.stringify([ai.get_config(), ai.get_status()]), "session key only")
	ai.apply_settings({"api_key":marker})
	ai.apply_settings({"base_url":"http://127.0.0.1:9999"})
	_check(not ai.has_api_key() and not ai.accepts_session_key("http://127.0.0.1.example.com"), "key isolated by address")
	ai.set_enabled(false)
	panels._on_close_pressed()
	await _frames()
	main.queue_free()
	await _frames()
	print("UI failures: ", failures)
	quit(1 if failures else 0)
