extends Node2D
## 主世界地图：绘制浮空岛（等距地块 + 侧面岩层 + 轮廓），并同步建筑视觉节点。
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
var _time: float = 0.0

func _ready() -> void:
	grid_overlay.setup(building_manager)
	top_overlay.setup(building_manager)
	building_manager.building_changed.connect(_on_building_changed)
	game_state.game_loaded.connect(_on_game_loaded)
	_sync_buildings()
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	# 地图上的云气 / 浮石 / 能量微粒有缓慢动画，因此持续重绘（仅绘制，无游戏逻辑）
	queue_redraw()

func _draw() -> void:
	_draw_clouds()
	_draw_island_underbody()
	_draw_island_skirt()
	_draw_island_surface()
	_draw_island_boundary()
	_draw_floating_rocks()

# ---------------------------------------------------------------------------
# 建筑视觉节点同步（instance_id 关联，数据永远从 BuildingManager 读取）
# ---------------------------------------------------------------------------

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

# ---------------------------------------------------------------------------
# 浮空岛绘制
# ---------------------------------------------------------------------------

func _map_corners() -> Dictionary:
	var w: int = GridUtils.map_size.x
	var h: int = GridUtils.map_size.y
	return {
		"top": GridUtils.grid_to_visual(Vector2i(0, 0)),
		"right": GridUtils.grid_to_visual(Vector2i(w, 0)),
		"bottom": GridUtils.grid_to_visual(Vector2i(w, h)),
		"left": GridUtils.grid_to_visual(Vector2i(0, h)),
	}

func _draw_clouds() -> void:
	var corners: Dictionary = _map_corners()
	var base_y: float = corners["bottom"].y
	for i in range(5):
		var drift: float = sin(_time * 0.12 + float(i) * 1.7) * 26.0
		var cx: float = (float(i) - 2.0) * 165.0 + drift
		var cy: float = base_y - 40.0 + float(i % 3) * 34.0
		var alpha: float = 0.07 + 0.03 * sin(_time * 0.4 + float(i))
		draw_set_transform(Vector2(cx, cy), 0.0, Vector2(1.0, 0.34))
		draw_circle(Vector2.ZERO, 120.0, Color(0.72, 0.80, 1.0, alpha))
		draw_circle(Vector2(90, 20), 80.0, Color(0.78, 0.84, 1.0, alpha * 0.8))
		draw_circle(Vector2(-96, 16), 72.0, Color(0.64, 0.72, 1.0, alpha * 0.8))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _edge_points(a: Vector2, b: Vector2, count: int) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for i in range(count + 1):
		pts.append(a.lerp(b, float(i) / float(count)))
	return pts

func _jitter(seed_value: float) -> float:
	# 固定伪随机，保证岛屿轮廓在每次重绘时稳定
	return sin(seed_value * 12.9898 + 4.1414) * 0.5 + sin(seed_value * 7.233) * 0.5

## 岛底倒锥形岩体（浮空岛下半部）。
func _draw_island_underbody() -> void:
	var corners: Dictionary = _map_corners()
	var left_pt: Vector2 = corners["left"]
	var bottom_pt: Vector2 = corners["bottom"]
	var right_pt: Vector2 = corners["right"]
	var upper := _edge_points(left_pt, bottom_pt, 10) + _edge_points(bottom_pt, right_pt, 10)
	var apex := Vector2(bottom_pt.x, bottom_pt.y + 200.0)
	var polygon := PackedVector2Array()
	for p in upper:
		polygon.append(p)
	polygon.append(apex)
	draw_colored_polygon(polygon, Color(0.13, 0.10, 0.20))
	# 岩面分层色块（更深的底部与偏紫的受光面）
	for i in range(5):
		var t: float = float(i + 1) / 6.0
		var p1: Vector2 = left_pt.lerp(bottom_pt, t * 0.40)
		var p2: Vector2 = bottom_pt.lerp(right_pt, 1.0 - t * 0.40)
		var shrink: float = 1.0 - t * 0.72
		var inner_a := Vector2(apex.x + (p1.x - apex.x) * shrink, apex.y - (apex.y - p1.y) * shrink)
		var inner_b := Vector2(apex.x + (p2.x - apex.x) * shrink, apex.y - (apex.y - p2.y) * shrink)
		draw_line(inner_a.lerp(bottom_pt, 0.5) , inner_b.lerp(bottom_pt, 0.5), Color(0.20, 0.16, 0.30, 0.55), 2.0)
	# 岩体内的蓝紫色空间能量裂纹
	for i in range(4):
		var t: float = 0.22 + 0.16 * float(i)
		var start: Vector2 = left_pt.lerp(bottom_pt, t).lerp(apex, 0.22 + 0.10 * float(i))
		var end_pt: Vector2 = bottom_pt.lerp(right_pt, 0.30 + 0.12 * float(i)).lerp(apex, 0.30 + 0.10 * float(i))
		var mid: Vector2 = (start + end_pt) * 0.5 + Vector2(0, 10.0 * _jitter(float(i)))
		var glow: float = 0.35 + 0.25 * sin(_time * 1.4 + float(i) * 1.3)
		draw_polyline(PackedVector2Array([start, mid, end_pt]), Color(0.48, 0.38, 0.95, glow), 2.2)
		draw_circle(mid, 3.0, Color(0.65, 0.55, 1.0, glow))

## 岛屿侧面岩层（草皮下方悬挂的岩石裙边）。
func _draw_island_skirt() -> void:
	var corners: Dictionary = _map_corners()
	var left_pt: Vector2 = corners["left"]
	var bottom_pt: Vector2 = corners["bottom"]
	var right_pt: Vector2 = corners["right"]
	var steps: int = 12
	var top_points: Array[Vector2] = _edge_points(left_pt, bottom_pt, steps) + _edge_points(bottom_pt, right_pt, steps)
	var bottom_points: Array[Vector2] = []
	var total: int = top_points.size()
	for i in range(total):
		var s: float = float(i) / float(total - 1)
		var depth: float = 30.0 + 46.0 * pow(sin(s * PI), 0.6) + _jitter(float(i) * 1.37 + 0.5) * 7.0
		bottom_points.append(top_points[i] + Vector2(0, depth))
	var skirt := PackedVector2Array()
	for p in top_points:
		skirt.append(p)
	for i in range(total - 1, -1, -1):
		skirt.append(bottom_points[i])
	draw_colored_polygon(skirt, Color(0.27, 0.22, 0.34))
	# 岩石层理（明暗两条色带）
	for layer in range(2):
		var offset_y: float = 14.0 + float(layer) * 16.0
		var layer_points := PackedVector2Array()
		for i in range(total):
			var p: Vector2 = top_points[i].lerp(bottom_points[i], minf(1.0, offset_y / 70.0))
			layer_points.append(p)
		draw_polyline(layer_points, Color(0.38, 0.32, 0.46, 0.9) if layer == 0 else Color(0.18, 0.14, 0.24, 0.9), 2.0)
	# 岩壁裂隙
	for i in range(3, total - 2, 3):
		var top_p: Vector2 = top_points[i]
		var bot_p: Vector2 = bottom_points[i]
		draw_line(top_p.lerp(bot_p, 0.2) + Vector2(3, 0), top_p.lerp(bot_p, 0.8) + Vector2(-2, 0), Color(0.14, 0.11, 0.20, 0.8), 1.6)
	# 草皮边缘（青绿色草沿）
	var grass_rim := PackedVector2Array()
	for i in range(total):
		grass_rim.append(top_points[i] + Vector2(0, 5.0))
	draw_polyline(grass_rim, Color(0.25, 0.66, 0.50), 6.0)
	draw_polyline(grass_rim, Color(0.38, 0.82, 0.62), 2.0)

## 岛屿顶面：144 块等距地块。
func _draw_island_surface() -> void:
	var base_colors: Array[Color] = [
		Color(0.24, 0.62, 0.49), Color(0.27, 0.67, 0.53), Color(0.22, 0.58, 0.46), Color(0.29, 0.70, 0.56)
	]
	for y in range(GridUtils.map_size.y):
		for x in range(GridUtils.map_size.x):
			var grid := Vector2i(x, y)
			var poly: PackedVector2Array = GridUtils.get_tile_polygon(grid)
			var hash_index: int = abs((x * 7 + y * 13 + (x * y) % 5)) % base_colors.size()
			var color: Color = base_colors[hash_index]
			# 越靠外的地块略微变暗，形成浮空岛边缘的立体感
			var edge_dist: int = mini(mini(x, GridUtils.map_size.x - 1 - x), mini(y, GridUtils.map_size.y - 1 - y))
			if edge_dist == 0:
				color = color.darkened(0.10)
			draw_colored_polygon(poly, color)
			# 草叶细节（确定性散布）
			var center: Vector2 = GridUtils.get_tile_center(grid)
			if (x * 3 + y * 5) % 7 == 0:
				draw_line(center + Vector2(-6, 2), center + Vector2(-4, -3), Color(0.55, 0.90, 0.72, 0.75), 1.5)
				draw_line(center + Vector2(-2, 3), center + Vector2(-1, -2), Color(0.18, 0.48, 0.38, 0.8), 1.5)
			elif (x * 11 + y * 7) % 11 == 0:
				draw_circle(center + Vector2(3, 1), 2.0, Color(1.0, 0.86, 0.45, 0.7))

func _draw_island_boundary() -> void:
	var corners: Dictionary = _map_corners()
	var outline := PackedVector2Array([corners["top"], corners["right"], corners["bottom"], corners["left"]])
	# 金色神性描边（地图边界）
	draw_polyline(outline, Color(1.0, 0.84, 0.42, 0.9), 2.5)
	outline.append(outline[0])
	draw_polyline(outline, Color(1.0, 0.84, 0.42, 0.35), 6.0)
	# 四角金色光点
	for key in ["top", "right", "bottom", "left"]:
		var corner: Vector2 = corners[key]
		var pulse: float = 0.6 + 0.4 * sin(_time * 2.0 + corner.x * 0.01)
		draw_circle(corner, 8.0 + pulse * 3.0, Color(1.0, 0.82, 0.36, 0.16))
		draw_circle(corner, 4.0, Color(1.0, 0.90, 0.55, 0.95))

func _draw_floating_rocks() -> void:
	var corners: Dictionary = _map_corners()
	var bottom_pt: Vector2 = corners["bottom"]
	# 岛屿周围的浮空碎石与上升微粒
	for i in range(7):
		var seed_f: float = float(i) * 2.37
		var px: float = bottom_pt.x + sin(seed_f) * 240.0
		var py: float = bottom_pt.y + 40.0 + cos(seed_f * 1.6) * 66.0 + sin(_time * 0.7 + seed_f) * 6.0
		var rock_size: float = 7.0 + float((i * 3) % 5) * 2.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(px, py - rock_size), Vector2(px + rock_size, py), Vector2(px, py + rock_size * 0.8), Vector2(px - rock_size, py)
		]), Color(0.30, 0.25, 0.38))
		draw_line(Vector2(px, py + rock_size * 0.8), Vector2(px, py + rock_size * 2.4), Color(0.22, 0.18, 0.30), 1.5)
	for i in range(8):
		var seed_f2: float = float(i) * 1.91 + 0.7
		var rise: float = fmod(_time * 9.0 + float(i) * 17.0, 90.0)
		var mx: float = bottom_pt.x + sin(seed_f2 * 3.0) * 190.0
		var my: float = bottom_pt.y - 60.0 - rise
		var alpha: float = clampf(1.0 - rise / 90.0, 0.0, 1.0) * 0.7
		draw_circle(Vector2(mx, my), 2.0, Color(0.58, 0.52, 1.0, alpha))
