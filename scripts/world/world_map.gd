extends Node2D
## 岛体和建筑始终共用三维深度，默认朝向叠加等距网格与交互反馈。
## 逻辑坐标全部来自 BuildingManager 的 Vector2i 网格坐标，视觉坐标由 GridUtils 换算。
## 节点位于 Main 下，名称为 World。

const BUILDING_VIEW_SCENE := "res://scenes/buildings/building_view.tscn"
const SKY_COLORS := {
	"zenith": [Color("09132f"), Color("6588b7"), Color("2879af"), Color("575486")],
	"horizon": [Color("5184aa"), Color("ffdfbf"), Color("d4edf3"), Color("ffb379")],
	"disc": [Color("eaffff"), Color("fff2bc"), Color("fff7bd"), Color("ffe09b")],
	"ridge": [Color("122648"), Color("57799a"), Color("346e84"), Color("504977")],
	"shadow": [Color("254678"), Color("849ec2"), Color("659dc3"), Color("807baa")],
	"mist": [Color("4576a4"), Color("ded8e5"), Color("b4d7ed"), Color("f2aa9d")],
	"crest": [Color("9fcbe1"), Color("fff3dc"), Color("fffdf1"), Color("ffe3b3")],
}

@onready var building_manager: Node = get_node("../BuildingManager")
@onready var game_state: Node = get_node("../GameState")
@onready var clock: Node = get_node("../TickManager")
@onready var grid_overlay: Node2D = $GridOverlay
@onready var top_overlay: Node2D = $TopOverlay
@onready var buildings_root: Node2D = $Buildings
@onready var preview_layer: Node2D = $PreviewLayer
@onready var camera: Camera2D = $Camera2D
@onready var build_mode_controller: Node = $BuildModeController

var _views: Dictionary = {}   # instance_id -> BuildingView
var _orbit: Node3D
var _light_direction := Vector3.UP
var _cloud_rect := Rect2()
var _last_phase := -1.0
var _passing := preload("res://scripts/world/passing_clouds.gd").new()
var _beams := ShaderMaterial.new()

func _ready() -> void:
	process_priority = 1
	var layer := CanvasLayer.new()
	layer.name = "Sunbeams"
	layer.layer = 1
	layer.follow_viewport_enabled = true
	add_child(layer)
	var rays := ColorRect.new()
	rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rays.size = Vector2.ONE * 3840.0
	rays.position = GridUtils.get_map_center_local() - rays.size * 0.5
	_beams.shader = preload("res://scripts/world/sunbeams.gdshader")
	rays.material = _beams
	layer.add_child(rays)
	_passing.name = "PassingClouds"
	layer.add_child(_passing)
	grid_overlay.setup(building_manager)
	top_overlay.setup(building_manager)
	building_manager.building_changed.connect(_on_building_changed)
	game_state.game_loaded.connect(_on_game_loaded)
	camera.orbit_changed.connect(_change_orbit)
	build_mode_controller.mode_changed.connect(_on_mode_changed)
	# 朝向归零、建造和移动只改变镜头，不能重建模型或切换光照管线。
	_orbit = preload("res://scripts/world/lobby_orbit.gd").new()
	add_child(_orbit)
	_sync_cloud_camera()
	_sync_buildings()
	_update_daylight()
	_change_orbit(camera.pitch, camera.yaw)

func _on_mode_changed(mode: int, _info: Dictionary) -> void:
	if mode != 0:
		camera.reset_angles()

func _change_orbit(degrees: float, yaw: float) -> void:
	var aligned: bool = degrees == camera.DEFAULT_PITCH and yaw == 0.0
	grid_overlay.visible = aligned
	top_overlay.visible = aligned
	$AscendedOverlay.visible = aligned
	_update_beam_direction(degrees, yaw)
	_orbit.sync_camera(_cloud_rect, degrees, yaw)

func _sync_cloud_camera() -> void:
	var rect := get_canvas_transform().affine_inverse() * get_viewport_rect()
	if rect == _cloud_rect:
		return
	_cloud_rect = rect
	_orbit.sync_camera(rect, camera.pitch, camera.yaw)

func _process(delta: float) -> void:
	_sync_cloud_camera()
	_update_daylight()
	_passing.advance(delta, _light_direction, camera.yaw, self_modulate)

func _update_beam_direction(degrees: float, yaw: float) -> void:
	var basis := Basis.from_euler(Vector3(-deg_to_rad(degrees), PI / 4 + deg_to_rad(yaw), 0))
	var projected := _light_direction * basis
	_beams.set_shader_parameter("direction", Vector2(projected.x, projected.y))

func _update_daylight() -> void:
	var phase: float = clock.get_day_fraction()
	if phase == _last_phase:
		return
	_last_phase = phase
	var altitude := -cos(phase * TAU)
	var daylight := smoothstep(-0.42, 0.42, altitude)
	var twilight := 1.0 - smoothstep(0.0, 0.48, absf(altitude))
	var dusk := smoothstep(-0.8, 0.8, -sin(phase * TAU))
	var track := -sin(phase * TAU)
	var elevation := maxf(0.0, altitude)
	var sun := Vector3(track * 0.85 - 0.38 - 0.46 * elevation, 0.38 + 0.60 * elevation, -track * 0.85 - 0.22)
	var moon := Vector3(-0.65, 0.64, 0.25)
	_light_direction = moon.lerp(sun, smoothstep(-0.46, 0.0, altitude)).normalized()
	_update_beam_direction(camera.pitch, camera.yaw)
	_beams.set_shader_parameter("strength", 0.024 + daylight * 0.078 + twilight * 0.24)
	var ambient := Color("7d9aca").lerp(Color("fff1d8"), daylight)
	self_modulate = ambient.lerp(Color("eed6bf").lerp(Color("e4ae99"), dusk), twilight)
	var horizon_color := Color("ffdfaa").lerp(Color("ff995c"), dusk)
	var radiance := Color("80baff").lerp(Color("ffdf99"), daylight).lerp(horizon_color, twilight)
	_beams.set_shader_parameter("radiance", radiance)
	var colors := {}
	for key in SKY_COLORS:
		var palette: Array = SKY_COLORS[key]
		var base: Color = palette[0].lerp(palette[2], daylight)
		var glow: Color = palette[1].lerp(palette[3], dusk)
		colors[key] = base.lerp(glow, twilight)
	_orbit.sync_light(_light_direction, self_modulate, 1.0 - daylight, colors)

func _on_building_changed() -> void:
	_sync_buildings()

func _on_game_loaded() -> void:
	camera.reset_angles()
	_sync_buildings()

## 按 BuildingManager 的实例列表增删 / 更新 BuildingView，保证节点不重复、不残留。
func _sync_buildings() -> void:
	var current_ids: Dictionary = {}
	for inst in building_manager.get_all_buildings():
		current_ids[inst.instance_id] = true
		var view: BuildingView = null
		if _views.has(inst.instance_id):
			view = _views[inst.instance_id]
			if not is_instance_valid(view):
				view = null
		if view == null:
			view = _create_view(inst.instance_id)
			_views[inst.instance_id] = view
		view.sync_from_instance()
	# 移除已不存在的实例视图
	for instance_id in _views.keys():
		if not current_ids.has(instance_id):
			var old_view: BuildingView = _views[instance_id]
			if is_instance_valid(old_view):
				old_view.queue_free()
			_views.erase(instance_id)
	_orbit.sync_buildings(_views)

func _create_view(instance_id: String) -> BuildingView:
	var view: BuildingView = load(BUILDING_VIEW_SCENE).instantiate()
	buildings_root.add_child(view)
	view.bind(instance_id, building_manager)
	return view

func get_view(instance_id: String) -> BuildingView:
	if _views.has(instance_id) and is_instance_valid(_views[instance_id]):
		return _views[instance_id]
	return null

func get_view_ids() -> Array[String]:
	var ids: Array[String] = []
	for instance_id in _views:
		if is_instance_valid(_views[instance_id]):
			ids.append(instance_id)
	return ids

func get_view_count() -> int:
	return _views.size()

## 当前选中高亮同步到所有建筑视图。
func set_selected_instance(instance_id: String) -> void:
	for vid in _views:
		var view: BuildingView = _views[vid]
		if is_instance_valid(view):
			view.set_selected(vid == instance_id and instance_id != "")
	_orbit.sync_buildings(_views)

## 地图局部坐标处是否有建筑；返回 instance_id，没有返回 ""。
func get_building_at_local(local_point: Vector2) -> String:
	return _orbit.pick(get_global_transform_with_canvas() * local_point)
