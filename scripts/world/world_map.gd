extends Node2D
## 岛面与建造坐标独立，贴图的草甸覆盖全部合法格。
## 逻辑坐标全部来自 BuildingManager 的 Vector2i 网格坐标，视觉坐标由 GridUtils 换算。
## 节点位于 Main 下，名称为 World。

const BUILDING_VIEW_SCENE := "res://scenes/buildings/building_view.tscn"

@onready var building_manager: Node = get_node("../BuildingManager")
@onready var game_state: Node = get_node("../GameState")
@onready var grid_overlay: Node2D = $GridOverlay
@onready var top_overlay: Node2D = $TopOverlay
@onready var buildings_root: Node2D = $Buildings
@onready var preview_layer: Node2D = $PreviewLayer
@onready var camera: Camera2D = $Camera2D
@onready var build_mode_controller: Node = $BuildModeController

var _views: Dictionary = {}   # instance_id -> BuildingView
var _effects := Node2D.new()
var _time: float = 0.0

func _ready() -> void:
	var sky := TextureRect.new()
	sky.texture = PixelTheme.texture("sky.png")
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky.modulate = Color("b1bfd4")
	sky.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var backdrop := get_node("../Backdrop/Sky") as ColorRect
	backdrop.material = null
	backdrop.add_child(sky)
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.flip_h = true
	sky.offset_top = 50
	_effects.name = "IslandEffects"
	add_child(_effects)
	move_child(_effects, 0)
	_effects.draw.connect(_draw_effects)
	grid_overlay.setup(building_manager)
	top_overlay.setup(building_manager)
	building_manager.building_changed.connect(_on_building_changed)
	game_state.game_loaded.connect(_on_game_loaded)
	_sync_buildings()
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	if int((_time - delta) * 24) != int(_time * 24):
		_effects.queue_redraw()

# 坐标标定以原画 680 × 459 为基准，岛面中心对应建造区中心。
func _island_point(p:Vector2) -> Vector2:
	return GridUtils.get_map_center_local() + (p - Vector2(340,175)) * Vector2(2.10,2.0)

func _draw() -> void:
	var image := PixelTheme.texture("isle.png")
	var destination := Rect2(_island_point(Vector2.ZERO), Vector2(1428,918))
	draw_texture_rect(image, destination, false, Color("d7e2f8"))

func _draw_effects() -> void:
	# 两条瀑布的水光和池畔飞沫。
	for source in [Vector2(231,278),Vector2(497,255)]:
		var length := 82.0 if source.x < 300 else 84.0
		for i in 8:
			var u := fposmod(_time*0.79+i*0.377,1.)
			var a := _island_point(source+Vector2(sin(i*4.3)*3,length*u))
			_effects.draw_line(a,a+Vector2(0,16),Color(0.72,1,1,sin(u*PI)*0.65),1.5)
			var drop := _island_point(source+Vector2((i-4)*u*3,length+3-6*sin(PI*u)))
			_effects.draw_circle(drop,1.8, Color(0.9,1,1,1-u))
	for i in 38:
		var t := fposmod(_time*0.09+i*0.618,1.)
		var start := Vector2(150+fposmod(i*137.3,370),200+sin(i*2.7)*62)
		var a := _island_point(start+Vector2(8*sin(t*6+i),-t*55))
		var light := sin(PI*t)*(0.6+0.4*sin(_time*2+i))
		_effects.draw_circle(a,5,Color(1,0.82,0.28,0.16*light))
		_effects.draw_circle(a,1.8,Color(1,0.97,0.66,light))

func _on_building_changed() -> void:
	_sync_buildings()

func _on_game_loaded() -> void:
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

## 地图局部坐标处是否有建筑；返回 instance_id，没有返回 ""。
func get_building_at_local(local_point: Vector2) -> String:
	var grid: Vector2i = GridUtils.visual_to_grid(local_point)
	# 1. 先按所在逻辑格检测占地（最准确）
	if GridUtils.is_inside_map(grid):
		for inst in building_manager.get_all_buildings():
			var cells: Array[Vector2i] = GridUtils.get_footprint_cells(inst.grid_position, inst.size)
			if cells.has(grid):
				return inst.instance_id
	# 2. 未命中地面格时，按视觉包围盒检测建筑高耸部分（取视觉最靠前者）
	var best_id: String = ""
	var best_y: float = -INF
	for instance_id in _views:
		var view: BuildingView = _views[instance_id]
		if not is_instance_valid(view) or view.is_preview:
			continue
		if view.contains_local_point(local_point):
			var inst: BuildingInstance = building_manager.get_building(instance_id)
			if inst == null:
				continue
			if view.position.y > best_y:
				best_y = view.position.y
				best_id = instance_id
	return best_id
