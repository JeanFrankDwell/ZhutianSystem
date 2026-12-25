extends "res://tests/helpers/test_case.gd"

const Motion := preload("res://ui/ui_motion.gd")

var _nodes: Array[Node] = []

func after_each() -> void:
	for node in _nodes:
		if is_instance_valid(node):
			node.free()
	_nodes.clear()

func _add_button(button_size: Vector2 = Vector2(120, 44)) -> Button:
	var button := Button.new()
	button.text = "测试"
	button.size = button_size
	tree.root.add_child(button)
	_nodes.append(button)
	return button

func test_button_binding_centers_pivot_for_scale_feedback() -> void:
	var button := _add_button()

	Motion.bind_button(button)

	assert_eq(button.pivot_offset, Vector2(60, 22), "按钮缩放中心应跟随控件中心")

func test_button_hover_eases_toward_a_subtle_scale() -> void:
	var button := _add_button()
	Motion.bind_button(button)
	button.mouse_entered.emit()

	await tree.create_timer(0.18).timeout

	assert_true(button.scale.x > 1.0, "悬停后按钮应轻微放大")
	assert_true(button.scale.x < 1.06, "悬停放大应保持克制")

func test_pop_in_reveals_panel_and_settles_at_rest_state() -> void:
	var panel := Control.new()
	panel.size = Vector2(320, 180)
	panel.visible = false
	tree.root.add_child(panel)
	_nodes.append(panel)

	Motion.pop_in(panel, 0.0, 0.96, 0.12)

	assert_true(panel.visible, "动效开始时面板应立即可见")
	assert_true(panel.scale.x < 1.0, "面板应从略小的尺寸展开")
	await tree.create_timer(0.2).timeout
	assert_eq(panel.scale, Vector2.ONE, "面板应恢复原始尺寸")
	assert_true(is_equal_approx(panel.modulate.a, 1.0), "面板应完成淡入")

func test_pop_out_hides_after_the_exit_tween_finishes() -> void:
	var panel := Control.new()
	panel.size = Vector2(320, 180)
	tree.root.add_child(panel)
	_nodes.append(panel)

	Motion.pop_out(panel, 0.0, 0.98, 0.08)

	assert_true(panel.visible, "退场过程中不应立即隐藏")
	await tree.create_timer(0.16).timeout
	assert_false(panel.visible, "退场结束后应隐藏")
	assert_eq(panel.scale, Vector2.ONE, "隐藏时应恢复原始尺寸")
	assert_true(is_equal_approx(panel.modulate.a, 1.0), "隐藏时应恢复透明度的静止值")
