extends "res://tests/helpers/test_case.gd"

func test_cloud_edges_share_partial_transparency_across_views() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://cloud_edges_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var sky: ShaderMaterial = tree.root.get_camera_3d().get_parent().clouds[0]
	var edge: Variant = sky.get_shader_parameter("edge_transmission")
	assert_true(edge is float and edge > 0.0 and edge < 0.5, "云缘应轻微透光")
	for cloud in tree.root.get_camera_3d().get_parent().clouds:
		assert_eq(cloud.get_shader_parameter("edge_transmission"), edge)
	main.get_node("World/Camera2D").set_pitch(25)
	await tree.process_frame
	var batches := main.find_children("*", "MultiMeshInstance3D", true, false)
	assert_eq(batches.size(), 5)
	for batch: MultiMeshInstance3D in batches:
		assert_eq(batch.material_override.get_shader_parameter("edge_transmission"), edge)
	main.queue_free()
	await tree.process_frame

func test_cloud_normals_follow_light_at_both_camera_angles() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://cloud_normals_%d.json" % get_instance_id()
	tree.root.add_child(main)
	var clock := main.get_node("TickManager")
	await tree.process_frame
	clock.set_paused(true)
	var sky: ShaderMaterial = tree.root.get_camera_3d().get_parent().clouds[0]
	var detail := sky.get_shader_parameter("cloud_normal") as Texture2D
	assert_true(detail != null, "云海缺少细节法线")
	var camera := main.get_node("World/Camera2D")
	camera.set_pitch(25)
	var directions: Array[Vector3] = []
	for hour in [6,12,18,0]:
		clock.set_tick_state(hour, clock.tick_interval)
		await tree.process_frame
		await tree.process_frame
		var direction = sky.get_shader_parameter("cloud_light")
		assert_true(direction is Vector3)
		if direction is Vector3:
			directions.append(direction)
			assert_true(is_equal_approx(direction.length(),1.0))
		var batches := main.find_children("*","MultiMeshInstance3D",true,false)
		assert_eq(batches.size(),5)
		for batch: MultiMeshInstance3D in batches:
			var paint := batch.material_override as ShaderMaterial
			assert_eq(paint.get_shader_parameter("cloud_normal"),detail)
			assert_eq(paint.get_shader_parameter("cloud_light"),direction)
	if directions.size() == 4:
		assert_true(directions[1].y > directions[2].y)
		assert_true(directions[0].x * directions[2].x < 0.0)
	main.queue_free()
	await tree.process_frame

func test_lobby_uses_three_shared_cloud_layers() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://test_clouds_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var orbit := tree.root.get_camera_3d().get_parent()
	assert_true(orbit.background.get_shader_parameter("mountains") is Texture2D)
	assert_eq(orbit.clouds.size(), 3)
	var layers := []
	for batch: MultiMeshInstance3D in orbit.find_children("*", "MultiMeshInstance3D", true, false):
		assert_true(batch.multimesh.mesh != null and batch.multimesh.instance_count > 0)
		assert_true(orbit.clouds.has(batch.material_override))
		if not layers.has(batch.material_override):
			layers.append(batch.material_override)
	assert_eq(layers.size(), 3)
	assert_true(orbit.meshes.has("island"))
	main.queue_free()
	await tree.process_frame

func test_sunlight_and_moonlight_follow_calendar() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://test_calendar_light_%d.json" % get_instance_id()
	tree.root.add_child(main)
	var clock := main.get_node("TickManager")
	clock.set_paused(true)
	var world := main.get_node("World") as Node2D
	var colors: Array[Color] = []
	for hour in [0, 6, 12, 24]:
		clock.set_tick_state(hour, clock.tick_interval)
		await tree.process_frame
		await tree.process_frame
		colors.append(world.self_modulate)
	assert_true(colors[0].b > colors[0].r)
	assert_true(colors[2].r > colors[2].b)
	assert_true(colors[0].r < colors[1].r and colors[1].r < colors[2].r)
	assert_eq(colors[0], colors[3])
	main.queue_free()
	await tree.process_frame

func test_lobby_lights_target_island_and_buildings_only() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://test_lobby_lights_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World") as Node2D
	var lights := world.find_children("*", "DirectionalLight3D", true, false)
	assert_eq(lights.size(), 1)
	assert_true(world.find_children("*", "Light2D", true, false).is_empty())
	for light: DirectionalLight3D in lights:
		assert_true(light.light_energy > 0 and light.shadow_enabled)
		var orbit := light.get_parent()
		var island_found := false
		for model: MeshInstance3D in orbit.find_children("*", "MeshInstance3D", false, false):
			if model.material_override == orbit.paint:
				assert_true(light.light_cull_mask & model.layers != 0)
				island_found = island_found or model.mesh == orbit.meshes["island"]
		assert_true(island_found)
		for model: MeshInstance3D in orbit.buildings.values():
			assert_true(light.light_cull_mask & model.layers != 0)
			assert_eq(model.material_override, orbit.paint)
	main.queue_free()
	await tree.process_frame
