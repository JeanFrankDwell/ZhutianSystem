extends ColorRect
## 基于 dominonotesexpert/hd2d-nano-banana-3-pipeline (705392a) 的单图模式。
## 只渲染当前地点。宿主位置由世界模拟决定，观察窗不接管键盘和存档。
const NATIVE_W := 960
const NATIVE_H := 540
const CAM_FOV := 38.0
const CAM_BASE_Z := 10.0

const LAYER_SPECS := [
	{"name": "L0_sky_mountains", "z": -5.2, "haze": 0.22, "sway": 0.0, "frame": Color(0.32, 0.62, 1.0)},
	{"name": "L1_harbor_village", "z": -2.2, "haze": 0.14, "sway": 0.0, "frame": Color(0.28, 0.85, 1.0)},
	{"name": "L2_stone_bridge", "z": 0.0, "haze": 0.0, "sway": 0.0, "frame": Color(1.0, 0.78, 0.30)},
	{"name": "L3_near_props", "z": 0.95, "haze": 0.0, "sway": 0.0, "frame": Color(1.0, 0.56, 0.24)},
	{"name": "L4_fg_branches", "z": 2.15, "haze": 0.0, "sway": 0.045, "frame": Color(0.42, 0.96, 0.72)},
]

var vp_main: SubViewport
var cam_main: Camera3D
var post_mat: ShaderMaterial
var layer_nodes: Array[MeshInstance3D] = []
var layer_mats: Array[ShaderMaterial] = []
var mist_far: MeshInstance3D
var mist_far_mat: ShaderMaterial
var lantern_cones: MeshInstance3D
var lantern_cones_mat: ShaderMaterial
var hero_node: MeshInstance3D
var hero_mat: ShaderMaterial

var t_sec := 0.0
var hero_x := -.46
var hero_dir := 1.0
var cam_yaw := 0.0
var cam_pitch := -.19
var key: String
var school: String
var gender: String
var deck=preload("res://assets/hd2d/terrace.gd").new()
var custom_brazier_base := Vector3(-3.39, -1.55, 0.95)



func _load_scene_config() -> Dictionary:
	var p := "res://assets/hd2d/%s/scene_config.json"%key
	if not FileAccess.file_exists(p):
		return {}
	var txt := FileAccess.get_file_as_string(p)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed
	return {}


func _load_tex(file: String) -> Texture2D:
	return load("res://assets/hd2d/%s/%s" % [key, file])

func _plane_size_at_z(z_val: float) -> Vector2:
	var dist := CAM_BASE_Z - z_val
	var h := 2.0 * dist * tan(deg_to_rad(CAM_FOV * 0.5))
	return Vector2(h * (16.0 / 9.0), h)


func _make_quad(world: Node3D, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	mi.mesh = qm
	mi.material_override = mat
	world.add_child(mi)
	return mi


func _ready() -> void:
	vp_main = SubViewport.new()
	vp_main.size = Vector2i(NATIVE_W, NATIVE_H)
	vp_main.own_world_3d = true
	vp_main.transparent_bg = false
	vp_main.msaa_3d = Viewport.MSAA_DISABLED
	vp_main.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp_main.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(vp_main)

	var world := Node3D.new()
	vp_main.add_child(world)

	var wenv := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.04, 0.06, 0.13, 1.0)
	wenv.environment = env
	world.add_child(wenv)

	cam_main = Camera3D.new()
	cam_main.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam_main.fov = CAM_FOV
	cam_main.near = 0.2
	cam_main.far = 80.0
	cam_main.position = Vector3(0.0, 0.0, CAM_BASE_Z)
	world.add_child(cam_main)
	cam_main.current = true

	var layer_shader := load("res://assets/hd2d/shaders/hd2d_layer.gdshader") as Shader
	var mist_shader := load("res://assets/hd2d/shaders/hd2d_mist.gdshader") as Shader
	var cones_shader := load("res://assets/hd2d/shaders/hd2d_lantern_cones.gdshader") as Shader
	var smooth_dep_tex := _load_tex("smooth_depth_640.png")
	var noise_tex := preload("res://assets/hd2d/noise_tile_256.png")
	var tex_hero_col := PortraitComposer.fighter_texture(school, gender, 0)

	for i in range(LAYER_SPECS.size()):
		var spec: Dictionary = LAYER_SPECS[i]
		var lname: String = spec["name"]
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1.0, 1.0)
		if i == 2:
			qm.subdivide_width = 63
			qm.subdivide_depth = 35
		if i == 4:
			qm.subdivide_width = 24
			qm.subdivide_depth = 14
		mi.mesh = qm

		var mat := ShaderMaterial.new()
		mat.shader = layer_shader
		mat.set_shader_parameter("albedo_tex", _load_tex("%s.png" % lname))
		mat.set_shader_parameter("normal_tex_pixel", _load_tex("%s_normal.png" % lname))
		mat.set_shader_parameter("normal_tex_smooth", smooth_dep_tex)
		mat.set_shader_parameter("emissive_tex", _load_tex("%s_emissive.png" % lname))
		mat.set_shader_parameter("depth_tex", smooth_dep_tex)
		mat.set_shader_parameter("noise_tex", noise_tex)
		mat.set_shader_parameter("layer_id", float(i))
		mat.set_shader_parameter("u_haze_amount", float(spec["haze"]))
		mat.set_shader_parameter("u_sway_amp", float(spec["sway"]))
		mat.set_shader_parameter("u_frame_color", spec["frame"])
		mi.material_override = mat
		world.add_child(mi)
		layer_nodes.append(mi)
		layer_mats.append(mat)
	mist_far_mat = ShaderMaterial.new(); mist_far_mat.shader = mist_shader
	mist_far_mat.set_shader_parameter("noise_tex", noise_tex)
	mist_far_mat.set_shader_parameter("u_drift_speed", 0.030)
	mist_far_mat.set_shader_parameter("u_y_top", 0.25)
	mist_far_mat.set_shader_parameter("u_y_bot", 0.56)
	mist_far_mat.set_shader_parameter("u_opacity", 0.44)
	mist_far_mat.set_shader_parameter("u_mist_color", Vector3(0.42, 0.58, 0.86))
	mist_far_mat.set_shader_parameter("u_seed", 0.13)
	mist_far = _make_quad(world, mist_far_mat)

	lantern_cones_mat = ShaderMaterial.new(); lantern_cones_mat.shader = cones_shader
	lantern_cones = _make_quad(world, lantern_cones_mat)

	hero_node = MeshInstance3D.new()
	var hqm := QuadMesh.new()
	hqm.size = Vector2(1.30,1.20)
	hero_node.mesh = hqm
	hero_mat = ShaderMaterial.new()
	hero_mat.shader = load("res://assets/hd2d/shaders/traveller.gdshader") as Shader
	hero_mat.set_shader_parameter("art", tex_hero_col)
	hero_node.material_override = hero_mat
	world.add_child(hero_node)

	post_mat = ShaderMaterial.new()
	post_mat.shader = load("res://assets/hd2d/shaders/hd2d_post.gdshader") as Shader
	post_mat.set_shader_parameter("vp_main", vp_main.get_texture())
	post_mat.set_shader_parameter("vp_alt", vp_main.get_texture())
	material = post_mat

	var cfg := _load_scene_config()
	if cfg.get("preset") == "custom":
		var bw: Array = cfg.get("brazier_world", [-3.39, -1.55, 0.95])
		custom_brazier_base = Vector3(float(bw[0]), float(bw[1]), float(bw[2]))
		var lw: Array = cfg.get("lantern_world", [[-2.697, 0.172, 0.22], [-0.019, 0.172, 0.22], [2.678, 0.172, 0.22]])
		var lu: Array = cfg.get("lantern_uvs", [[0.280, 0.470, 1.0], [0.498, 0.470, 1.0], [0.719, 0.470, 1.0]])
		var bu: Array = cfg.get("brazier_uv", [0.194, 0.758, 0.0])
		var hc: Array = cfg.get("haze_color", [0.08, 0.13, 0.25])
		var sl: Array = cfg.get("sky_light_uv", [0.650, 0.140])
		for mat in layer_mats:
			mat.set_shader_parameter("u_is_custom", 1.0)
			mat.set_shader_parameter("u_water_y", float(cfg.get("water_y", 1.25)))
			mat.set_shader_parameter("u_shadow_uv_y", Vector2(float(cfg.get("shadow_uv_min", 0.66)), float(cfg.get("shadow_uv_max", 0.76))))
			mat.set_shader_parameter("u_ambient_boost", float(cfg.get("ambient_boost", 1.0)))
			mat.set_shader_parameter("u_haze_color", Vector3(float(hc[0]), float(hc[1]), float(hc[2])))
			mat.set_shader_parameter("u_lantern_0", Vector3(float(lw[0][0]), float(lw[0][1]), float(lw[0][2])))
			mat.set_shader_parameter("u_lantern_1", Vector3(float(lw[1][0]), float(lw[1][1]), float(lw[1][2])))
			mat.set_shader_parameter("u_lantern_2", Vector3(float(lw[2][0]), float(lw[2][1]), float(lw[2][2])))
			mat.set_shader_parameter("u_lantern_0_str", float(lu[0][2]))
			mat.set_shader_parameter("u_lantern_1_str", float(lu[1][2]))
			mat.set_shader_parameter("u_lantern_2_str", float(lu[2][2]))
			mat.set_shader_parameter("u_brazier_str", float(bu[2]))
		lantern_cones_mat.set_shader_parameter("u_cone_0", Vector3(float(lu[0][0]), float(lu[0][1]), float(lu[0][2])))
		lantern_cones_mat.set_shader_parameter("u_cone_1", Vector3(float(lu[1][0]), float(lu[1][1]), float(lu[1][2])))
		lantern_cones_mat.set_shader_parameter("u_cone_2", Vector3(float(lu[2][0]), float(lu[2][1]), float(lu[2][2])))
		lantern_cones_mat.set_shader_parameter("u_brazier_cone", Vector3(float(bu[0]), float(bu[1]), float(bu[2])))
		post_mat.set_shader_parameter("u_sky_light_uv", Vector2(float(sl[0]), float(sl[1])))
	world.add_child(deck)
	deck.build(key,noise_tex,_load_tex("pixel_normal_full.png"),tex_hero_col)
	for mat in layer_mats:
		mat.set_shader_parameter("u_hero_light_power",0.)
		mat.set_shader_parameter("waterway",1. if key=="town" else 0.)
		mat.set_shader_parameter("profile",1 if key in ["town","ash_town","spirit_well_city","cangxuan_league","blackwater_crossing"] else (2 if key in ["sect_hall","ruins","lighthouse_keep","secret_realm","peak"] else 3))
		mat.set_shader_parameter("u_shadow_uv_y",Vector2(1.3,1.4))
	post_mat.set_shader_parameter("u_godray_color",Vector3(1.,.69,.32))
	post_mat.set_shader_parameter("u_hero_aura",0.0)
	post_mat.set_shader_parameter("u_dof_strength",1.0)
	post_mat.set_shader_parameter("u_bloom_strength",.23)
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()
	_process(0.0)

func _sync_visibility() -> void:
	set_process(is_visible_in_tree())
	vp_main.render_target_update_mode = SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED

func _process(delta: float) -> void:
	t_sec += delta
	hero_node.position = Vector3(hero_x, -.765, .93)
	for i in range(LAYER_SPECS.size()):
		var z_val := float(LAYER_SPECS[i]["z"])
		var sz := _plane_size_at_z(z_val)
		var overscan := 1.058 if (i == 0) else 1.055
		layer_nodes[i].position = Vector3(0.,z_val*.153-.24,z_val)
		layer_nodes[i].scale = Vector3(sz.x * overscan, sz.y * overscan, 1.0)
		var mat := layer_mats[i]
		mat.set_shader_parameter("u_time", t_sec)
		mat.set_shader_parameter("u_brazier_pos", Vector3(custom_brazier_base.x, custom_brazier_base.y, custom_brazier_base.z + 0.12))
	var z_mf := -3.7
	var sz_mf := _plane_size_at_z(z_mf)
	mist_far.position = Vector3(0.0, 0.0, z_mf); mist_far.scale = Vector3(sz_mf.x * 1.06, sz_mf.y * 1.06, 1.0)
	mist_far_mat.set_shader_parameter("u_time", t_sec)
	var z_lc := 0.06
	var sz_lc := _plane_size_at_z(z_lc)
	lantern_cones.position = Vector3(0.0, 0.0, z_lc); lantern_cones.scale = Vector3(sz_lc.x, sz_lc.y, 1.0)
	lantern_cones_mat.set_shader_parameter("u_time", t_sec)

	var yaw := cam_yaw + sin(t_sec * .55) * .016
	var pitch := cam_pitch
	var cam_pos := Vector3(
		sin(yaw) * CAM_BASE_Z,
		-sin(pitch) * CAM_BASE_Z * 0.72,
		cos(yaw) * cos(pitch) * CAM_BASE_Z
	)
	cam_main.position = cam_pos
	cam_main.look_at(Vector3(hero_x * 0.035, -0.16, 0.0), Vector3.UP)

	post_mat.set_shader_parameter("u_time", t_sec)
	deck.update_actor(hero_x,hero_dir)
