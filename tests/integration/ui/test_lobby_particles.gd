extends "res://tests/helpers/test_case.gd"

const LobbyFx := preload("res://scripts/world/lobby_fx.gd")
const BUILDING_IDS := [
	"main_temple", "faith_furnace", "observatory", "projection_gate",
	"system_lab", "ascension_platform", "celestial_treasury",
	"training_arena", "divine_barrier",
]

func test_garden_buildings_animate_parts_without_moving_base() -> void:
	var orbit := preload("res://scripts/world/lobby_orbit.gd").new()
	tree.root.add_child(orbit)
	var views := {}
	for id in BUILDING_IDS:
		var view := BuildingView.new()
		view.building_id = id
		view.is_selected = true
		views[id] = view
	orbit.sync_buildings(views)
	var initial := {}
	for id in views:
		var part := orbit.buildings[id].get_node_or_null("Motion") as MeshInstance3D
		assert_true(part != null and part.mesh != null, "%s 缺少活动构件" % id)
		if part != null:
			initial[id] = part.transform
	await tree.process_frame
	await tree.process_frame
	for id in initial:
		var model: MeshInstance3D = orbit.buildings[id]
		var part := model.get_node("Motion") as MeshInstance3D
		assert_false(part.transform.is_equal_approx(initial[id]), id)
		assert_eq(model.transform, Transform3D(Basis.IDENTITY, orbit.anchors[id]))
		assert_eq(part.get_instance_shader_parameter("selected"), 1.0)
		var pose := part.transform
		views[id].position += Vector2(64, 0)
		orbit.sync_buildings(views)
		assert_eq(part.transform, pose)
	for view in views.values():
		view.free()
	orbit.queue_free()
	await tree.process_frame

func test_furnace_casts_warm_local_light_at_night() -> void:
	var orbit := preload("res://scripts/world/lobby_orbit.gd").new()
	tree.root.add_child(orbit)
	var view := BuildingView.new()
	view.building_id = "faith_furnace"
	orbit.sync_light(Vector3.ONE.normalized(), Color("7d9aca"), 1.0, {})
	orbit.sync_buildings({"forge": view})
	var model: MeshInstance3D = orbit.buildings.forge
	var lights := model.find_children("*", "OmniLight3D", true, false)
	assert_eq(lights.size(), 1, "熔炉应照亮炉沿和附近地面")
	if lights.size() == 1:
		var fire: OmniLight3D = lights[0]
		var energy := fire.light_energy
		assert_true(energy > 0.0 and fire.light_color.r > fire.light_color.b)
		assert_true(fire.omni_range > fire.position.y and fire.omni_range < 4.0)
		assert_false(fire.shadow_enabled)
		var offset := fire.global_position - model.global_position
		view.position += Vector2(64, 32)
		orbit.sync_buildings({"forge": view})
		assert_true((fire.global_position - model.global_position).is_equal_approx(offset))
		orbit.sync_light(Vector3.ONE.normalized(), Color.WHITE, 0.0, {})
		assert_true(fire.light_energy < energy)
	view.free()
	orbit.queue_free()
	await tree.process_frame

func test_fire_and_light_shafts_keep_their_own_light_in_shadow() -> void:
	var orbit := preload("res://scripts/world/lobby_orbit.gd").new()
	tree.root.add_child(orbit)
	for id in ["faith_furnace", "ascension_platform"]:
		var view := BuildingView.new()
		view.building_id = id
		orbit.sync_buildings({id: view})
		var model: MeshInstance3D = orbit.buildings[id]
		var part := model.get_node("Motion") as MeshInstance3D
		assert_true(part.get_instance_shader_parameter("glow_strength") != null and part.get_instance_shader_parameter("glow_strength") > 0.0)
		assert_eq(part.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		assert_eq(model.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		view.free()
	orbit.queue_free()
	await tree.process_frame

func test_every_building_gets_3d_particles_and_glow() -> void:
	for building_id in BUILDING_IDS:
		var effect: Node3D = LobbyFx.new()
		effect.setup(building_id)
		tree.root.add_child(effect)
		await tree.process_frame
		assert_true(effect.particle_emitters.size() > 0, "%s 缺少三维粒子" % building_id)
		assert_true(effect.glow_nodes.size() > 0, "%s 缺少三维呼吸光效" % building_id)
		var glow: MeshInstance3D = effect.glow_nodes[0]
		var glow_material: StandardMaterial3D = glow.material_override
		assert_true(glow_material != null and glow_material.albedo_texture != null, "%s 光晕缺少可见贴图" % building_id)
		if glow_material != null and glow_material.albedo_texture != null:
			assert_true(_texture_has_visible_pixels(glow_material.albedo_texture), "%s 光晕贴图为全透明" % building_id)
		var particles: GPUParticles3D = effect.particle_emitters[0]
		assert_true(particles.emitting, "%s 粒子未开启发射" % building_id)
		var particle_material: StandardMaterial3D = particles.draw_pass_1.material
		assert_true(particle_material != null and particle_material.albedo_texture != null, "%s 粒子缺少柔边贴图" % building_id)
		effect.queue_free()
		await tree.process_frame

func _texture_has_visible_pixels(texture: Texture2D) -> bool:
	var image := texture.get_image()
	if image == null or image.is_empty():
		return false
	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			if image.get_pixel(x, y).a > 0.5:
				return true
	return false

func test_orbit_buildings_own_their_effects() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.get_node("SaveManager").save_path = "user://lobby_particles_%d.json" % get_instance_id()
	tree.root.add_child(main)
	await tree.process_frame
	var world := main.get_node("World")
	var camera := world.get_node("Camera2D")
	camera._set_angles(42.0, 0.0)
	await tree.process_frame
	var orbit: Variant = world._orbit
	assert_true(orbit != null)
	if orbit != null:
		assert_true(orbit.buildings.size() > 0)
		for instance_id in orbit.buildings:
			assert_true(orbit.effects.has(instance_id), "三维建筑实例应拥有特效节点")
			var effect: Node3D = orbit.effects[instance_id]
			assert_true(effect.get_parent() == orbit.buildings[instance_id], "特效应跟随所属建筑移动")
			assert_true(effect.particle_emitters.size() > 0, "大厅建筑应显示粒子")
	main.queue_free()
	await tree.process_frame
