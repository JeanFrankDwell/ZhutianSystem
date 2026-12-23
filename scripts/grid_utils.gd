class_name GridUtils
extends RefCounted
## 等距（2:1 菱形）逻辑网格 ↔ 地图局部坐标 的转换工具。
## 地图局部坐标的原点是逻辑格 (0,0) 的菱形上顶点，与 GridOverlay / 地图节点同一坐标系。
##
## 正向公式（pure 投影，不含半格偏移）：
##   screen_x = (grid_x - grid_y) * tile_width / 2
##   screen_y = (grid_x + grid_y) * tile_height / 2
## 地块中心 = grid_to_visual() + (0, tile_height / 2)。
## 建筑实例只保存 Vector2i 逻辑坐标，屏幕/视觉坐标一律由这里换算，不进存档。

# 地块尺寸与地图尺寸（由 game_config.json 经 configure() 注入）
static var tile_width: float = 64.0
static var tile_height: float = 32.0
static var map_size: Vector2i = Vector2i(12, 12)

## 用配置初始化投影参数（BuildingManager / 测试启动时调用）。
static func configure(tile_w: float, tile_h: float, grid_size: Vector2i) -> void:
	tile_width = maxf(8.0, tile_w)
	tile_height = maxf(4.0, tile_h)
	map_size = Vector2i(maxi(1, grid_size.x), maxi(1, grid_size.y))

## 逻辑坐标 → 地图局部坐标（菱形上顶点）。
static func grid_to_visual(grid_position: Vector2i) -> Vector2:
	return Vector2(
		float(grid_position.x - grid_position.y) * tile_width * 0.5,
		float(grid_position.x + grid_position.y) * tile_height * 0.5
	)

## 地图局部坐标 → 逻辑坐标（所在菱形地块）。
static func visual_to_grid(local_position: Vector2) -> Vector2i:
	var fx: float = (local_position.y / tile_height) + (local_position.x / tile_width)
	var fy: float = (local_position.y / tile_height) - (local_position.x / tile_width)
	# 加极小 epsilon，避免恰好落在整数边界时浮点误差把坐标压到上一格
	return Vector2i(int(floor(fx + 0.000001)), int(floor(fy + 0.000001)))

## 逻辑坐标格子的中心点（地图局部坐标）。
static func get_tile_center(grid_position: Vector2i) -> Vector2:
	return grid_to_visual(grid_position) + Vector2(0.0, tile_height * 0.5)

## 单个地块的菱形四个顶点（上、右、下、左，顺时针）。
static func get_tile_polygon(grid_position: Vector2i) -> PackedVector2Array:
	var top: Vector2 = grid_to_visual(grid_position)
	var half_w: float = tile_width * 0.5
	var half_h: float = tile_height * 0.5
	return PackedVector2Array([
		top,
		top + Vector2(half_w, half_h),
		top + Vector2(0.0, tile_height),
		top + Vector2(-half_w, half_h),
	])

## 多格建筑占地（grid_position 为占地左上格，size 为 x*y 格）的菱形四顶点。
static func get_building_footprint(grid_position: Vector2i, size: Vector2i) -> PackedVector2Array:
	var sx: int = maxi(1, size.x)
	var sy: int = maxi(1, size.y)
	# 单位格的四个角在逻辑坐标上分别对应 (gx,gy) / (gx+1,gy) / (gx+1,gy+1) / (gx,gy+1)
	return PackedVector2Array([
		grid_to_visual(grid_position),
		grid_to_visual(Vector2i(grid_position.x + sx, grid_position.y)),
		grid_to_visual(Vector2i(grid_position.x + sx, grid_position.y + sy)),
		grid_to_visual(Vector2i(grid_position.x, grid_position.y + sy)),
	])

## 建筑占地中心（视觉节点 / Y 轴排序锚点）。
static func get_footprint_center(grid_position: Vector2i, size: Vector2i) -> Vector2:
	var poly: PackedVector2Array = get_building_footprint(grid_position, size)
	var center := Vector2.ZERO
	for point in poly:
		center += point
	return center / float(poly.size())

## 建筑占地的所有逻辑格。
static func get_footprint_cells(grid_position: Vector2i, size: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for dy in range(maxi(1, size.y)):
		for dx in range(maxi(1, size.x)):
			cells.append(Vector2i(grid_position.x + dx, grid_position.y + dy))
	return cells

## 逻辑坐标是否在地图范围内。
static func is_inside_map(grid_position: Vector2i) -> bool:
	return grid_position.x >= 0 and grid_position.y >= 0 \
		and grid_position.x < map_size.x and grid_position.y < map_size.y

## 多格占地是否完全在地图范围内。
static func is_footprint_inside(grid_position: Vector2i, size: Vector2i) -> bool:
	if grid_position.x < 0 or grid_position.y < 0:
		return false
	return grid_position.x + maxi(1, size.x) <= map_size.x \
		and grid_position.y + maxi(1, size.y) <= map_size.y

## 整张地图逻辑区域对应的局部坐标包围盒（含顶部到最底格）。
static func get_map_bounds_local() -> Rect2:
	var top: Vector2 = grid_to_visual(Vector2i(0, 0))
	var right: Vector2 = grid_to_visual(Vector2i(map_size.x, 0))
	var bottom: Vector2 = grid_to_visual(Vector2i(map_size.x, map_size.y))
	var left: Vector2 = grid_to_visual(Vector2i(0, map_size.y))
	return Rect2(left.x, top.y, right.x - left.x, bottom.y - top.y)

## 地图逻辑中心（局部坐标，可用于摄像机默认位置）。
static func get_map_center_local() -> Vector2:
	return get_map_bounds_local().get_center()
