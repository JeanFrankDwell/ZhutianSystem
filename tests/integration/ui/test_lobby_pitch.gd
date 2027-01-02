extends "res://tests/helpers/test_case.gd"

func test_camera_help_panel_draws_above_quick_access() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://camera_help_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var hud := main.get_node("UI/MainUI")
	assert_true(hud.get_node("SettingsPanel").is_greater_than(hud.get_node("QuickAccess")), "快捷入口不应盖住设置面板")
	main.queue_free()
	await tree.process_frame

func _right_button(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	event.position = tree.root.get_visible_rect().size * 0.5
	tree.root.push_input(event, true)

func _drag(delta: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = tree.root.get_visible_rect().size * 0.5 + delta
	move.relative = delta
	move.button_mask = MOUSE_BUTTON_MASK_RIGHT
	tree.root.push_input(move, true)

func test_right_drag_orbits_without_clearing_selection() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://orbit_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D")
	var controller := world.get_node("BuildModeController")
	main.get_node("UI/MainUI")._onboarding.close_guide()
	main.get_node("UI/MainUI")._tutorial.close_tutorial()
	await tree.process_frame
	var temple: BuildingInstance = main.get_node("BuildingManager").get_instance_by_building_id("main_temple")
	controller.select_instance(temple.instance_id)
	_right_button(true)
	_drag(Vector2(120, 0))
	_right_button(false)
	await tree.process_frame
	var lens := tree.root.get_camera_3d()
	assert_true(lens != null, "默认俯角下横拖也应环绕岛屿")
	assert_eq(controller.selected_instance_id, temple.instance_id)
	if lens != null:
		assert_eq(camera.pitch, 30.0)
		assert_true(absf(lens.basis.z.x - lens.basis.z.z) > 0.1)
		var direction := lens.basis.z
		_drag(Vector2(75, 50))
		assert_eq(lens.basis.z, direction)
		var point := lens.unproject_position(lens.get_parent().buildings[temple.instance_id].position)
		assert_eq(world.get_building_at_local(world.make_canvas_position_local(point)), temple.instance_id)
		_right_button(true)
		_drag(Vector2(-60, -80))
		_right_button(false)
		assert_true(camera.pitch > 30.0, "竖拖应改变俯仰角")
		assert_true(absf(lens.basis.z.y - 0.5) > 0.01, "俯仰变化应反映到镜头")
		_right_button(true)
		_right_button(false)
		assert_eq(controller.selected_instance_id, "")
		camera.reset_camera()
		await tree.process_frame
		assert_eq(camera.yaw, 0.0)
		assert_eq(tree.root.get_camera_3d(), lens)
		_right_button(true)
		for step in 4:
			_drag(Vector2(300, 0))
		_right_button(false)
		await tree.process_frame
		assert_eq(camera.yaw, 0.0, "绕行一周应回到初始方向")
		_right_button(true)
		_drag(Vector2(80, 0))
		_right_button(false)
		assert_true(controller.start_build("faith_furnace"))
		await tree.process_frame
		assert_eq(camera.yaw, 0.0)
		assert_eq(tree.root.get_camera_3d(), lens)
		_right_button(true)
		_right_button(false)
		assert_eq(controller.mode, controller.Mode.NONE)
	main.queue_free()
	await tree.process_frame

func test_right_drag_orbits_pitch_and_clamps_elevation() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://orbit_pitch_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D")
	var controller := world.get_node("BuildModeController")
	main.get_node("UI/MainUI")._onboarding.close_guide()
	main.get_node("UI/MainUI")._tutorial.close_tutorial()
	await tree.process_frame
	var lens := tree.root.get_camera_3d()
	assert_true(lens != null)
	if lens == null:
		main.queue_free()
		await tree.process_frame
		return
	var initial_basis := lens.global_basis
	_right_button(true)
	_drag(Vector2(0, 60))
	_right_button(false)
	await tree.process_frame
	assert_true(camera.pitch < 30.0, "向下拖应降低俯仰角")
	assert_true(is_zero_approx(camera.yaw), "纯竖拖不应改变偏航")
	assert_false(lens.global_basis.is_equal_approx(initial_basis), "俯仰变化应反映到镜头")
	assert_true(controller.selected_instance_id == "", "旋转后松键不应误选建筑")
	_right_button(true)
	_drag(Vector2(0, 2000))
	_right_button(false)
	assert_eq(camera.pitch, 0.0, "向下拖俯仰应停在 0 度")
	_right_button(true)
	_drag(Vector2(0, -4000))
	_right_button(false)
	assert_eq(camera.pitch, 75.0, "向上拖俯仰应停在 75 度")
	_right_button(true)
	_drag(Vector2(-60, 0))
	_right_button(false)
	assert_eq(camera.pitch, 75.0, "到顶后横拖不应改变俯仰")
	assert_true(camera.yaw > 0.0, "横拖仍应改变偏航")
	main.queue_free()
	await tree.process_frame

func test_pitch_keeps_island_screen_scale() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://orbit_pitch_scale_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D")
	var orbit: Variant = world._orbit
	var lens: Camera3D = orbit.lens
	var left: Vector3 = orbit.to_global(Vector3(-4.0, 0.0, 0.0))
	var right: Vector3 = orbit.to_global(Vector3(4.0, 0.0, 0.0))
	camera._set_angles(30.0, 0.0)
	await tree.process_frame
	var baseline: float = lens.size
	var baseline_span: float = absf(lens.unproject_position(left).x - lens.unproject_position(right).x)
	assert_true(baseline_span > 0.0, "基准画面应能测出岛屿横向跨度")
	camera._set_angles(75.0, 0.0)
	await tree.process_frame
	assert_true(is_equal_approx(lens.size, baseline), "抬高俯仰不应放大正交取景范围")
	assert_true(is_equal_approx(
		absf(lens.unproject_position(left).x - lens.unproject_position(right).x),
		baseline_span), "抬高俯仰后岛屿横向屏幕尺寸应保持不变")
	camera._set_angles(0.0, 0.0)
	await tree.process_frame
	assert_true(is_equal_approx(lens.size, baseline), "压低俯仰不应改变正交取景范围")
	main.queue_free()
	await tree.process_frame

func test_pitch_controls_disabled_and_orbit_restores_grid() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://pitch_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D")
	var lower := InputEventKey.new()
	lower.keycode = KEY_PAGEDOWN
	lower.pressed = true
	for step in 9:
		camera._unhandled_input(lower)
	await tree.process_frame
	assert_eq(camera.pitch, 30.0)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.shift_pressed = true
	wheel.pressed = true
	var zoom: Vector2 = camera.zoom
	camera._unhandled_input(wheel)
	assert_eq(camera.pitch, 30.0)
	assert_eq(camera.zoom, zoom)
	var bar := main.get_node("UI/MainUI/BottomBar")
	assert_true(bar.find_child("PitchSlider") == null)
	assert_true(bar.find_child("PitchLabel") == null)
	camera.reset_camera()
	camera._set_angles(30, -36)
	await tree.process_frame
	var orbit := tree.root.get_camera_3d()
	assert_true(orbit != null)
	if orbit != null:
		assert_true(is_equal_approx(orbit.global_basis.z.y, 0.5))
		assert_true(orbit.global_position.y >= -0.001)
		assert_true(orbit.is_current())
		var instance: BuildingInstance = main.get_node("BuildingManager").get_instance_by_building_id("main_temple")
		assert_true(instance != null)
		if instance != null:
			var point: Vector2 = orbit.unproject_position(orbit.get_parent().buildings[instance.instance_id].position)
			assert_eq(world.get_building_at_local(world.make_canvas_position_local(point)),instance.instance_id)
		camera.reset_camera()
		await tree.process_frame
		assert_eq(camera.yaw, 0.0)
		assert_eq(tree.root.get_camera_3d(), orbit)
		assert_true(world.visible)
		camera._unhandled_input(lower)
		assert_true(world.get_node("BuildModeController").start_build("faith_furnace"))
		await tree.process_frame
		assert_eq(camera.yaw, 0.0)
		assert_eq(tree.root.get_camera_3d(), orbit)
		assert_true(world.visible)
	main.queue_free()
	await tree.process_frame

func test_orbit_retains_true_depth_without_screen_drift() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://orbit_depth_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D")
	var temple: BuildingInstance = main.get_node("BuildingManager").get_instance_by_building_id("main_temple")
	for angles in [Vector2(30, 20), Vector2(65, -40), Vector2(0, 130)]:
		camera._set_angles(angles.x, angles.y)
		await tree.process_frame
		var orbit: Variant = world._orbit
		var lens: Camera3D = orbit.lens
		var model: MeshInstance3D = orbit.buildings[temple.instance_id]
		var anchor: Vector3 = orbit.anchors[temple.instance_id]
		assert_true(model.position.is_equal_approx(anchor), "建筑应保持真实三维位置，由围栏和草木按深度正常遮挡")
		assert_true(lens.unproject_position(model.position).distance_to(lens.unproject_position(anchor)) < 0.01)
	main.queue_free()
	await tree.process_frame

func test_pick_through_lab_eaves_to_observatory() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://eaves_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World") as Node2D
	var camera := world.get_node("Camera2D") as Camera2D
	var manager := main.get_node("BuildingManager")
	var rear: BuildingInstance = manager.get_instance_by_building_id("observatory")
	var front: BuildingInstance = manager.get_instance_by_building_id("system_lab")
	var center := GridUtils.get_footprint_center(rear.grid_position, rear.size)
	camera.position = center
	for scale in [0.75, 1.6]:
		camera.zoom = Vector2.ONE * scale
		await tree.process_frame
		await tree.process_frame
		assert_eq(world.get_building_at_local(center + Vector2(-16, 0)), rear.instance_id, "研究院屋檐外可点到观测台底座")
		assert_eq(world.get_building_at_local(center + Vector2(-40, 32)), front.instance_id, "屋檐本身仍选中研究院")
		assert_eq(world.get_building_at_local(center + Vector2(-16, 32)), "", "两座建筑间的地面不选中建筑")
	main.queue_free()
	await tree.process_frame
