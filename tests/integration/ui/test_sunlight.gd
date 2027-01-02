extends "res://tests/helpers/test_case.gd"

func test_cast_shadows_follow_sun_in_both_views() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://sunlight_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var clock := main.get_node("TickManager")
	clock.set_paused(true)
	var world := main.get_node("World")
	var slopes: Array[Vector2] = []
	for hour in [7, 12, 17]:
		clock.set_tick_state(hour, clock.tick_interval)
		await tree.process_frame
		await tree.process_frame
		var source: Vector3 = tree.root.get_camera_3d().get_parent().sunlight.basis.z
		slopes.append(Vector2(source.z - source.x, -source.x - source.z) / source.y)
	assert_true(slopes[0].x > 0 and slopes[2].x < 0)
	assert_true(slopes[1].length() < slopes[0].length())
	world.get_node("Camera2D").set_pitch(25)
	await tree.process_frame
	var lights := world.find_children("*", "DirectionalLight3D", true, false)
	assert_eq(lights.size(), 1)
	for light: DirectionalLight3D in lights:
		assert_true(light.shadow_enabled)
		assert_true(light.basis.z.is_equal_approx(light.get_parent().background.get_shader_parameter("source")))
		for model: MeshInstance3D in light.get_parent().buildings.values():
			assert_true(model.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	main.queue_free()
	await tree.process_frame

func test_shafts_peak_at_twilight_below_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://shafts_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var clock := main.get_node("TickManager")
	clock.set_paused(true)
	var layer := main.get_node_or_null("World/Sunbeams") as CanvasLayer
	assert_true(layer != null, "缺少穿云光束")
	if layer != null:
		assert_true(layer.layer < main.get_node("UI").layer)
		var energy: Array[float] = []
		for hour in [0, 7, 12, 17]:
			clock.set_tick_state(hour, clock.tick_interval)
			await tree.process_frame
			await tree.process_frame
			energy.append(layer.get_child(0).material.get_shader_parameter("strength"))
		assert_true(energy[1] > energy[2] and energy[3] > energy[2])
		assert_true(energy[2] > energy[0])
	main.queue_free()
	await tree.process_frame

func test_beams_use_island_coordinates_during_pan_and_zoom() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://beam_pan_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D") as Camera2D
	var rays := world.get_node("Sunbeams").get_child(0) as Control
	for zoom in [0.6, 1.4]:
		camera.zoom = Vector2.ONE * zoom
		camera.position += Vector2(110, 70)
		await tree.process_frame
		await tree.process_frame
		var island: Vector2 = world.get_global_transform_with_canvas() * GridUtils.get_map_center_local()
		var anchor := rays.get_global_transform_with_canvas() * (rays.size * 0.5)
		assert_true(anchor.distance_to(island) < 0.1, "光束中心必须与岛心同步平移和缩放")
		assert_true(is_equal_approx(rays.get_global_transform_with_canvas().x.length(), zoom))
	main.queue_free()
	await tree.process_frame

func test_larger_cloud_banks() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://larger_cloud_banks_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var clouds: Array = tree.root.get_camera_3d().get_parent().clouds
	assert_eq(clouds.size(), 3)
	var scale: float = clouds[0].get_shader_parameter("bank_scale")
	assert_true(scale >= 1.5)
	world.get_node("Camera2D")._set_angles(30, 40)
	await tree.process_frame
	var total := 0
	for batch: MultiMeshInstance3D in world.find_children("*", "MultiMeshInstance3D", true, false):
		total += batch.multimesh.instance_count
		assert_eq(batch.material_override.get_shader_parameter("bank_scale"), scale)
	assert_true(total >= 50 and total < 110)
	main.queue_free()
	await tree.process_frame

func test_passing_clouds_cast_moving_shadows() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://passing_clouds_cast_moving_shadows_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var clouds := world.get_node_or_null("Sunbeams/PassingClouds")
	assert_true(clouds != null, "岛上应有独立的飘云和云影")
	if clouds != null:
		var clock := main.get_node("TickManager")
		clock.set_paused(true)
		var cloud := clouds.get_node("Cloud0") as Control
		var shade := clouds.get_node("Shadow0") as Control
		assert_true(cloud.visible and shade.visible)
		var start := cloud.position
		for hour in [7, 17]:
			clock.set_tick_state(hour, clock.tick_interval)
			await tree.process_frame
			await tree.process_frame
			var offset := shade.get_rect().get_center() - cloud.get_rect().get_center()
			assert_true(offset.y > 0)
			assert_true(offset.x > 0 if hour == 7 else offset.x < 0)
		assert_true(cloud.position != start)
		world.get_node("Camera2D")._set_angles(30, 55)
		await tree.process_frame
		assert_true(cloud.is_visible_in_tree() and shade.is_visible_in_tree())
	main.queue_free()
	await tree.process_frame

func test_lobby_keeps_depth_and_light_after_moving_and_turning() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://lobby_keeps_depth_and_light_after_moving_and_turning_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var clock := main.get_node("TickManager")
	clock.set_paused(true)
	var camera := world.get_node("Camera2D")
	var controller := world.get_node("BuildModeController")
	var manager := main.get_node("BuildingManager")
	assert_true(manager.build("faith_furnace", GridUtils.map_size - manager.get_definition("faith_furnace").size))
	var furnace: BuildingInstance = main.get_node("BuildingManager").get_instance_by_building_id("faith_furnace")
	var lens := tree.root.get_camera_3d()
	assert_true(lens != null, "开局熔炉和围栏必须共享深度缓冲")
	assert_false(world.get_node("Buildings").is_visible_in_tree(), "贴图不能覆盖围栏")
	if lens != null:
		var model: MeshInstance3D = lens.get_parent().buildings[furnace.instance_id]
		var start := model.position
		var tint: Variant = model.material_override.get_shader_parameter("tint")
		camera._set_angles(30, 0.3)
		await tree.process_frame
		assert_eq(tree.root.get_camera_3d(), lens)
		assert_true(controller.start_move(furnace.instance_id))
		assert_true(world.get_node("GridOverlay").is_visible_in_tree())
		controller.set_debug_hover(Vector2i(8, 8))
		assert_true(controller.confirm_current())
		await tree.process_frame
		assert_true(model.position != start)
		var moved := model.position
		for yaw in [-0.3, 0.0]:
			camera._set_angles(30, yaw)
			await tree.process_frame
			assert_eq(tree.root.get_camera_3d(), lens)
			assert_eq(lens.get_parent().buildings[furnace.instance_id], model)
			assert_eq(model.position, moved)
			assert_eq(model.material_override.get_shader_parameter("tint"), tint)
			assert_false(world.get_node("Buildings").is_visible_in_tree())
	main.queue_free()
	await tree.process_frame

func test_reused_instance_updates_mesh_and_effect() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://reused_instance_updates_mesh_and_effect_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var manager := main.get_node("BuildingManager")
	var id: String = manager.get_instance_by_building_id("observatory").instance_id
	var orbit: Node = tree.root.get_camera_3d().get_parent()
	var old_effect: Node = orbit.effects[id]
	manager.reset_to_initial_legacy()
	assert_eq(manager.get_instance_by_building_id("faith_furnace").instance_id, id)
	assert_true(orbit.buildings[id].mesh == orbit.meshes["faith_furnace"], "复用编号时应替换为熔炉模型")
	assert_true(orbit.effects[id] != old_effect)
	assert_eq(orbit.effects[id].get_parent(), orbit.buildings[id])
	main.queue_free()
	await tree.process_frame

func test_lobby_allocates_only_the_3d_scene() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://lobby_allocates_only_the_3d_scene_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	assert_true(tree.root.get_camera_3d() != null)
	assert_true(main.get_node_or_null("Backdrop") == null)
	assert_true(world.material == null)
	assert_true(world.find_children("*", "PointLight2D", true, false).is_empty())
	for obsolete in ["BuildingShadows", "IslandEffects"]:
		assert_true(world.get_node_or_null(obsolete) == null, obsolete)
	assert_true(world.get_node("PreviewLayer").is_visible_in_tree())
	assert_true(world.get_node("GridOverlay").is_visible_in_tree())
	main.queue_free()
	await tree.process_frame

func test_only_preview_needs_building_sprites() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://only_preview_needs_building_sprites_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	for id in world.get_view_ids():
		var anchor: BuildingView = world.get_view(id)
		assert_false(anchor.is_processing(), "已放置建筑无需逐帧绘制贴图")
		assert_false(anchor.is_preview)
	var control := world.get_node("BuildModeController")
	assert_true(control.start_build("faith_furnace"))
	control.set_debug_hover(Vector2i(10, 10))
	var ghost: BuildingView = control.get_ghost()
	assert_true(ghost.is_preview and ghost.is_visible_in_tree())
	var icon := BuildingView.get_building_texture(ghost.building_id)
	assert_true(icon != null and not icon is CanvasTexture, "图标和预览不应创建旧光照材质")
	main.queue_free()
	await tree.process_frame