extends "res://tests/helpers/test_case.gd"

func test_building_card_binds_data_and_emits_current_building_id() -> void:
	var card = load("res://ui/components/building_card.tscn").instantiate()
	tree.root.add_child(card)
	await tree.process_frame
	var built: Array[String] = []
	var help: Array[String] = []
	card.build_requested.connect(func(id: String): built.append(id))
	card.help_requested.connect(func(id: String): help.append(id))
	card.bind({
		"building_id": "faith_furnace", "display_name": "信仰熔炉", "icon": null,
		"cost": 30, "effect_text": "每时辰 +1 信仰", "can_build": true, "built": false, "reason": "",
	})
	assert_eq(card.name_label.text, "信仰熔炉")
	assert_eq(card.info_label.text, "成本 30 信仰 · 每时辰 +1 信仰")
	assert_false(card.icon_rect.visible, "空图标应隐藏而不占位显示错误贴图")
	assert_false(card.build_button.disabled)
	assert_false(card.reason_label.visible)
	card.build_button.pressed.emit()
	card.help_button.pressed.emit()
	assert_eq(built, ["faith_furnace"])
	assert_eq(help, ["faith_furnace"])
	card.bind({
		"building_id": "observatory", "display_name": "诸天观测台", "icon": null,
		"cost": 40, "effect_text": "发现更远世界", "can_build": false, "built": false, "reason": "信仰不足",
	})
	assert_true(card.build_button.disabled, "不可建造时按钮禁用")
	assert_true(card.reason_label.visible)
	assert_eq(card.reason_label.text, "信仰不足")
	card.build_button.pressed.emit()
	assert_eq(built, ["faith_furnace", "observatory"], "重绑后回调只读取当前建筑 ID")
	card.bind({
		"building_id": "main_temple", "display_name": "主神殿", "icon": null,
		"cost": 100, "effect_text": "神域核心", "can_build": false, "built": true, "reason": "唯一建筑，已经建造过了",
	})
	assert_eq(card.reason_label.text, "已建成")
	assert_true(card.build_button.disabled)
	card.queue_free()
	await tree.process_frame
