extends Node3D

static var _dot_texture_cache: Texture2D
static var _halo_texture_cache: Texture2D
static var _ring_texture_cache: Texture2D

var particle_emitters: Array[GPUParticles3D] = []
var glow_nodes: Array[MeshInstance3D] = []
var _particle_materials: Array[StandardMaterial3D] = []
var _glow_materials: Array[StandardMaterial3D] = []
var _glow_colors: Array[Color] = []
var _glow_base_scales: Array[Vector3] = []
var _glow_pulse_speeds: Array[float] = []
var _glow_phases: Array[float] = []
var _time := 0.0
var _tint_light := Color.WHITE

func setup(building_id: String) -> void:
	match building_id:
		"main_temple":
			_add_glow(Vector3(0, 2.95, 0), 2.0, Color(1.0, 0.84, 0.42, 0.72), 2.4)
			_add_particles(Vector3(0, 2.95, 0), Color(1.0, 0.88, 0.45), 12, 3.2, 0.85, 0.10, 0.24, 24.0, Vector3(0, 0.05, 0), 0.17)
		"faith_furnace":
			_add_glow(Vector3(0, 1.75, 0), 2.05, Color(1.0, 0.56, 0.16, 0.82), 6.0)
			_add_particles(Vector3(0, 1.75, 0), Color(1.0, 0.78, 0.30), 12, 1.8, 0.30, 0.32, 0.62, 18.0, Vector3(0, 0.18, 0), 0.15)
		"observatory":
			_add_glow(Vector3(0, 2.60, 0), 1.55, Color(0.45, 0.88, 1.0, 0.72), 2.8)
			_add_particles(Vector3(0, 2.66, 0), Color(0.82, 0.98, 1.0), 10, 2.6, 0.58, 0.04, 0.16, 180.0, Vector3(0, 0.02, 0), 0.15)
		"projection_gate":
			_add_glow(Vector3(0, 1.30, 0), 1.75, Color(0.52, 0.56, 1.0, 0.78), 3.2)
			_add_particles(Vector3(0, 1.38, 0), Color(0.68, 0.64, 1.0), 10, 2.6, 0.48, 0.12, 0.26, 26.0, Vector3(0, 0.05, 0), 0.16)
		"system_lab":
			_add_glow(Vector3(0, 2.55, 0), 1.35, Color(0.42, 0.92, 0.95, 0.68), 2.5)
			_add_particles(Vector3(0, 1.85, 0), Color(0.55, 0.95, 0.95), 10, 3.4, 1.0, 0.04, 0.14, 180.0, Vector3(0, 0.04, 0), 0.15)
		"ascension_platform":
			_add_glow(Vector3(0, 1.35, 0), 1.75, Color(1.0, 0.86, 0.45, 0.80), 3.0)
			_add_particles(Vector3(0, 1.15, 0), Color(1.0, 0.94, 0.66), 12, 3.2, 0.60, 0.20, 0.40, 20.0, Vector3(0, 0.10, 0), 0.16)
		"celestial_treasury":
			_add_glow(Vector3(0, 1.20, 0), 1.35, Color(1.0, 0.82, 0.38, 0.64), 2.2)
			_add_particles(Vector3(0, 1.25, 0), Color(1.0, 0.86, 0.42), 8, 2.8, 0.42, 0.09, 0.20, 26.0, Vector3(0, 0.04, 0), 0.15)
		"training_arena":
			_add_glow(Vector3(0, 0.20, 0), 3.4, Color(1.0, 0.86, 0.50, 0.60), 2.0, 1.0, false)
			_add_particles(Vector3(0, 0.55, 0), Color(1.0, 0.90, 0.55), 11, 3.2, 1.25, 0.07, 0.17, 180.0, Vector3(0, 0.03, 0), 0.15)
		"divine_barrier":
			_add_glow(Vector3(0, 1.05, 0), 2.2, Color(0.35, 0.80, 1.0, 0.72), 2.8, 0.85)
			_add_particles(Vector3(0, 1.25, 0), Color(0.62, 0.92, 1.0), 10, 3.2, 0.68, 0.04, 0.14, 180.0, Vector3(0, 0.03, 0), 0.15)
		"island_dust":
			_add_particles(Vector3.ZERO, Color(1.0, 0.86, 0.40), 24, 5.5, 6.2, 0.07, 0.20, 20.0, Vector3(0, 0.035, 0), 0.10)

func set_tint(tint: Color) -> void:
	_tint_light = Color.WHITE.lerp(tint, 0.46)
	for material in _particle_materials:
		material.albedo_color = _tint_light
	_apply_glow_colors()

func _process(delta: float) -> void:
	_time += delta
	_apply_glow_colors()
	for index in glow_nodes.size():
		var breathe := 1.0 + 0.055 * sin(_time * _glow_pulse_speeds[index] + _glow_phases[index])
		glow_nodes[index].scale = _glow_base_scales[index] * breathe

func _apply_glow_colors() -> void:
	for index in _glow_materials.size():
		var base := _glow_colors[index]
		var pulse := 0.82 + 0.18 * sin(_time * _glow_pulse_speeds[index] + _glow_phases[index])
		_glow_materials[index].albedo_color = Color(
			base.r * _tint_light.r,
			base.g * _tint_light.g,
			base.b * _tint_light.b,
			base.a * pulse
		)

func _add_glow(pos: Vector3, size: float, color: Color, pulse_speed: float, ring: float = 0.0, billboard: bool = true) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.render_priority = 10
	material.albedo_texture = _ring_texture() if ring > 0.5 else _halo_texture()
	material.albedo_color = color
	if billboard:
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.billboard_keep_scale = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var glow := MeshInstance3D.new()
	glow.mesh = quad
	glow.material_override = material
	glow.position = pos
	glow.scale = Vector3(size, size, 1.0)
	if not billboard:
		glow.rotation.x = -PI * 0.5
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	glow_nodes.append(glow)
	_glow_materials.append(material)
	_glow_colors.append(color)
	_glow_base_scales.append(Vector3(size, size, 1.0))
	_glow_pulse_speeds.append(pulse_speed)
	_glow_phases.append(float(glow_nodes.size()) * 0.73)

func _add_particles(pos: Vector3, color: Color, amount: int, lifetime: float, radius: float, velocity_min: float, velocity_max: float, spread: float, gravity: Vector3, size: float) -> void:
	var surface := StandardMaterial3D.new()
	surface.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	surface.billboard_keep_scale = true
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surface.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surface.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	surface.vertex_color_use_as_albedo = true
	surface.albedo_texture = _dot_texture()
	surface.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	surface.render_priority = 10
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = surface
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = radius
	process.direction = Vector3.UP
	process.spread = spread
	process.initial_velocity_min = velocity_min
	process.initial_velocity_max = velocity_max
	process.gravity = gravity
	process.scale_min = 0.65
	process.scale_max = 1.15
	process.color_ramp = _fade_ramp(color)
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.position = pos
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var extent := maxf(radius + 2.0, 3.0)
	particles.visibility_aabb = AABB(Vector3(-extent, -2.0, -extent), Vector3(extent * 2.0, extent + 4.0, extent * 2.0))
	add_child(particles)
	particle_emitters.append(particles)
	_particle_materials.append(surface)

func _fade_ramp(color: Color) -> ImageTexture:
	var image := Image.create(32, 1, false, Image.FORMAT_RGBA8)
	for x in 32:
		var progress := float(x) / 31.0
		var alpha := smoothstep(0.0, 0.16, progress) * (1.0 - smoothstep(0.72, 1.0, progress))
		image.set_pixel(x, 0, Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)

func _dot_texture() -> Texture2D:
	if _dot_texture_cache != null:
		return _dot_texture_cache
	_dot_texture_cache = _radial_texture(32, false)
	return _dot_texture_cache

func _halo_texture() -> Texture2D:
	if _halo_texture_cache != null:
		return _halo_texture_cache
	_halo_texture_cache = _radial_texture(64, false)
	return _halo_texture_cache

func _ring_texture() -> Texture2D:
	if _ring_texture_cache != null:
		return _ring_texture_cache
	_ring_texture_cache = _radial_texture(128, true)
	return _ring_texture_cache

func _radial_texture(size: int, ring: bool) -> ImageTexture:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in size:
		for x in size:
			var offset := Vector2(float(x) + 0.5 - half, float(y) + 0.5 - half) / half
			var radius := offset.length()
			var alpha := 0.0
			if ring:
				var band := (radius - 0.74) / 0.085
				alpha = exp(-band * band)
				alpha *= 1.0 - smoothstep(0.92, 1.0, radius)
			else:
				alpha = pow(maxf(0.0, 1.0 - radius), 2.25)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)
