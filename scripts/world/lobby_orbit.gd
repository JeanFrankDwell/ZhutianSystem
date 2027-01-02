extends Node3D

const LIBRARY := preload("res://assets/buildings/lobby_orbit.glb")
const LobbyFx := preload("res://scripts/world/lobby_fx.gd")
const UNIT := 32.0 * sqrt(2.0)
const DRIFT := [Vector2(1008,336), Vector2(1848,504), Vector2(2856,672)]

var sunlight := DirectionalLight3D.new()
var lens := Camera3D.new()
var background := ShaderMaterial.new()
var paint := ShaderMaterial.new()
var clouds: Array[ShaderMaterial] = []
var meshes := {}
var _pivots: Dictionary[String, Vector3] = {}
var _moving: Dictionary[String, MeshInstance3D] = {}
var _pick_meshes: Dictionary[Mesh, TriangleMesh] = {}
var buildings := {}
var anchors := {}
var effects := {}
var light_tint := Color.WHITE
var _night := 0.0
var _flame := ShaderMaterial.new()

func _ready() -> void:
	var library := LIBRARY.instantiate()
	for model: MeshInstance3D in library.find_children("*", "MeshInstance3D", true, false):
		meshes[model.name] = model.mesh
		if model.name.ends_with("_motion"):
			_pivots[model.name] = model.position
	library.free()
	paint.shader = preload("res://scripts/world/lobby_orbit.gdshader")
	_flame.shader = preload("res://scripts/world/furnace_flame.gdshader")
	sunlight.shadow_enabled = true
	sunlight.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sunlight.directional_shadow_max_distance = 120.0
	add_child(sunlight)
	_add_model("island")
	var dust := LobbyFx.new()
	dust.setup("island_dust")
	dust.position = Vector3(0, 0.85, 0)
	add_child(dust)
	effects["island_dust"] = dust
	_add_clouds()
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	lens.far = 200.0
	add_child(lens)
	lens.make_current()
	var sky := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	sky.mesh = quad
	background.shader = preload("res://scripts/world/orbit_sky.gdshader")
	background.set_shader_parameter("mountains",preload("res://assets/ui/mountains.png"))
	sky.material_override = background
	sky.extra_cull_margin = 120.0
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sky)

func _add_model(id: String) -> MeshInstance3D:
	var model := MeshInstance3D.new()
	model.mesh = meshes[id]
	model.material_override = paint
	add_child(model)
	return model


# 导出时已将静态朝向烘进网格，主神殿光环须绕倾斜后的法线转。
class BuildingMotion extends MeshInstance3D:
	const PERIOD := {
		"main_temple": 12.0, "faith_furnace": 7.0, "observatory": 14.0,
		"projection_gate": -8.0, "system_lab": 20.0, "ascension_platform": 12.0,
		"celestial_treasury": -17.0, "training_arena": 24.0, "divine_barrier": 18.0,
	}
	var kind: String
	var pivot: Vector3
	var phase := 0.0
	var axis := Vector3.UP
	var fire: OmniLight3D
	var fire_energy := 0.0

	func setup(id: String, center: Vector3) -> void:
		name = "Motion"
		kind = id
		pivot = center
		position = center
		if kind == "main_temple":
			axis = Vector3.BACK.rotated(Vector3.UP, PI / 6.0)
		elif kind == "projection_gate":
			axis = Vector3.BACK

	func set_night(night: float) -> void:
		if fire:
			fire_energy = lerpf(0.05, 0.62, night)
			fire.light_energy = fire_energy

	func _process(delta: float) -> void:
		phase = fposmod(phase + delta * TAU / float(PERIOD[kind]), TAU)
		var stretch := 1.0
		match kind:
			"faith_furnace":
				stretch += 0.095 * sin(phase * 13.0) + 0.045 * sin(phase * 23.0)
				fire.light_energy = fire_energy * stretch
			"ascension_platform":
				stretch += 0.16 * sin(phase * 4.0)
			"system_lab", "celestial_treasury", "divine_barrier":
				position.y = pivot.y + 0.045 * sin(phase * 4.0)
		basis = Basis(axis, phase).scaled(Vector3(1.0, stretch, 1.0))

func _add_clouds() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 4231
	for layer in 3:
		var cloud := ShaderMaterial.new()
		cloud.render_priority = layer
		cloud.shader = preload("res://scripts/world/orbit_clouds.gdshader")
		cloud.set_shader_parameter("cloud_normal", preload("res://assets/ui/cloud_normal.png"))
		cloud.set_shader_parameter("edge_transmission", 0.14)
		cloud.set_shader_parameter("bank_scale", 1.65)
		cloud.set_shader_parameter("drift", DRIFT[layer])
		clouds.append(cloud)
		var count := 3 if layer == 2 else 6
		var spacing := 84.0 / count
		var variants := 3 if layer == 1 else 1
		for variant in variants:
			var batch := MultiMeshInstance3D.new()
			var data := MultiMesh.new()
			data.transform_format = MultiMesh.TRANSFORM_3D
			var index := 0 if layer == 0 else (variant + 1 if layer == 1 else 4)
			data.mesh = meshes["cloud_%d" % index]
			data.instance_count = count * count / variants
			var slot := 0
			for row in count:
				for column in count:
					if (row+column) % variants != variant:
						continue
					var east := (column + 0.5 * (row%2) + random.randf()*0.32)*spacing - 42.0
					var south := (row + 0.22 + random.randf()*0.48)*spacing - 42.0
					var up := float([-7.1,-5.5,-4.7][layer]) + random.randf_range(-0.55,0.55)
					var basis3 := Basis(Vector3.UP, random.randf_range(-PI,PI))
					basis3 = basis3.scaled(Vector3.ONE * random.randf_range(0.94,1.08))
					data.set_instance_transform(slot, Transform3D(basis3,Vector3(east,up,south)))
					slot += 1
			batch.multimesh = data
			batch.custom_aabb = AABB(Vector3(-60,-16,-60),Vector3(120,20,120))
			batch.material_override = cloud
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(batch)

func sync_buildings(views: Dictionary) -> void:
	for id in buildings.keys():
		# 读档或新游戏可复用实例编号，只有建筑类型相同才能沿用模型和粒子。
		if not views.has(id) or buildings[id].mesh != meshes[views[id].building_id]:
			buildings[id].queue_free()
			buildings.erase(id)
			_moving.erase(id)
			anchors.erase(id)
			effects.erase(id)
	for id in views:
		var view: BuildingView = views[id]
		if not buildings.has(id):
			buildings[id] = _add_model(view.building_id)
			var key := view.building_id + "_motion"
			var moving := BuildingMotion.new()
			moving.setup(view.building_id, _pivots[key])
			moving.mesh = meshes[key]
			moving.material_override = paint
			buildings[id].add_child(moving)
			if view.building_id == "faith_furnace":
				moving.material_override = _flame
				moving.fire = OmniLight3D.new()
				moving.fire.light_color = Color("ff9a52")
				moving.fire.omni_range = 2.65
				moving.fire.position = moving.pivot + Vector3.UP * 0.35
				buildings[id].add_child(moving.fire)
				moving.set_night(_night)
			if view.building_id in ["faith_furnace", "ascension_platform", "projection_gate"]:
				moving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				moving.set_instance_shader_parameter("glow_strength", 0.98 if view.building_id == "faith_furnace" else 0.53)
			_moving[id] = moving
			var effect := LobbyFx.new()
			effect.setup(view.building_id)
			buildings[id].add_child(effect)
			effect.set_tint(light_tint)
			effects[id] = effect
		var point := view.position - GridUtils.get_map_center_local()
		var model: MeshInstance3D = buildings[id]
		anchors[id] = Vector3(point.y/32.0 + point.x/64.0, 0.01, point.y/32.0 - point.x/64.0)
		model.position = anchors[id]
		model.set_instance_shader_parameter("selected", float(view.is_selected))
		_moving[id].set_instance_shader_parameter("selected", float(view.is_selected))

func sync_light(source: Vector3, tint: Color, night: float, colors: Dictionary) -> void:
	light_tint = tint
	if _night != night:
		_night = night
		_flame.set_shader_parameter("night", night)
		for moving: BuildingMotion in _moving.values():
			moving.set_night(night)
	background.set_shader_parameter("source", source)
	sunlight.basis = Basis.looking_at(-source, Vector3.UP)
	var linear := tint.srgb_to_linear()
	paint.set_shader_parameter("tint", Vector3(linear.r,linear.g,linear.b))
	for effect in effects.values():
		effect.set_tint(tint)
	background.set_shader_parameter("night",night)
	for cloud in clouds:
		cloud.set_shader_parameter("cloud_light",source)
		cloud.set_shader_parameter("night",night)
	for key in colors:
		var color: Color = colors[key].srgb_to_linear()
		if key in ["zenith","disc","ridge","horizon"]:
			background.set_shader_parameter(key,Vector3(color.r,color.g,color.b))
		if key in ["shadow","mist","crest","horizon"]:
			for cloud in clouds:
				cloud.set_shader_parameter(key, Vector3(color.r,color.g,color.b))

func sync_camera(rect: Rect2, degrees: float, yaw: float) -> void:
	background.set_shader_parameter("tilt", degrees * 0.42)
	var overhead := smoothstep(30.0, 75.0, degrees)
	lens.size = rect.size.y / UNIT
	lens.rotation = Vector3(-deg_to_rad(degrees), PI/4 + deg_to_rad(yaw), 0)
	var offset := (rect.get_center() - GridUtils.get_map_center_local()) / UNIT
	offset.y -= 57.0 / UNIT * (1.0 - smoothstep(0.0, 8.0, degrees) + overhead)
	lens.v_offset = -maxf(offset.y - 90.0 * tan(deg_to_rad(degrees)), 0.0)
	offset.y += lens.v_offset
	lens.position = lens.basis * Vector3(offset.x, -offset.y, 90.0)

func pick(screen: Vector2) -> String:
	var origin := lens.project_ray_origin(screen)
	var ray := lens.project_ray_normal(screen)
	var nearest := INF
	var picked := ""
	for id in buildings:
		var distance := minf(_hit_distance(buildings[id], origin, ray), _hit_distance(_moving[id], origin, ray))
		if distance < nearest:
			nearest = distance
			picked = id
	return picked

func _hit_distance(model: MeshInstance3D, origin: Vector3, ray: Vector3) -> float:
	var to_local_space := model.global_transform.affine_inverse()
	var local_origin := to_local_space * origin
	var local_ray := (to_local_space.basis * ray).normalized()
	if model.get_aabb().intersects_ray(local_origin, local_ray) == null:
		return INF
	# 活动构件也按当前姿态拾取，复用局部三角网格。
	var mesh := model.mesh
	if not _pick_meshes.has(mesh):
		_pick_meshes[mesh] = mesh.generate_triangle_mesh()
	var hit := _pick_meshes[mesh].intersect_ray(local_origin, local_ray)
	return INF if hit.is_empty() else origin.distance_squared_to(model.to_global(hit.position))
