extends "res://tests/fixtures/bound_host.gd"

func test_illustrated_dialog_has_separate_picture_and_scrollable_text() -> void:
	var dialog := ConfirmationDialog.new()
	var message := "山间忽起一阵风，远处传来故人的声音。".repeat(80)
	dialog.dialog_text = message
	main.get_node("BattleLayer/BattlePanel")._attach_dialog_image(dialog, "encounter.png")
	main.add_child(dialog)
	dialog.popup_centered(Vector2i(620, 560))
	for i in 5:
		await tree.process_frame
	var picture := dialog.find_child("Illustration", true, false) as TextureRect
	var scroll := dialog.find_child("StoryScroll", true, false) as ScrollContainer
	assert_true(picture != null and scroll != null, "图文需分区")
	if picture != null and scroll != null:
		assert_false(picture.get_global_rect().intersects(scroll.get_global_rect()))
		assert_true(scroll.get_v_scroll_bar().max_value > scroll.size.y)
		assert_eq(scroll.get_child(0).text, message)
		assert_true(scroll.get_global_rect().end.y <= dialog.get_ok_button().get_global_rect().position.y)
	dialog.queue_free()

func test_host_book_tabs_keep_selection_and_only_show_known_contacts() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	var entry: Button = panels.get_current_page().get_node_or_null("%HostStatusButton")
	assert_true(entry != null, "世界页提供宿主状态入口")
	if entry == null:
		return
	entry.pressed.emit()
	var page: Control = panels.get_current_page()
	assert_eq(panels.get_current_panel(), "host_status")
	assert_eq(page.get_node("%HostName").text, host.name)
	assert_eq(page.get_node("%Tabs").get_child_count(), 5)
	host.add_item("healing_pill", 2)
	for index in [1, 2, 3, 4, 0]:
		page.get_node("%Tabs").get_child(index).pressed.emit()
		page.refresh_live_data()
		assert_true(page.get_node("%Tabs").get_child(index).button_pressed)
		var body: Node = page.get_node("%Details")
		assert_true(body.get_child_count() > 0)
		if index == 2:
			assert_true(body.find_children("*","Label",true,false).any(func(l): return "疗伤丹" in l.text))
		if index == 4:
			assert_eq(body.find_children("*","Button",true,false).size(), world.known_people().size() - 1)
	panels._on_close_pressed()
	assert_eq(panels.get_current_panel(), "world_view")
