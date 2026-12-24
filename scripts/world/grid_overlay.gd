extends Node2D
## 地面网格层（位于建筑下方）：绘制网格线与普通鼠标悬停地块高亮。
## 建造/移动占地高亮、选中高亮与组合连线在顶层反馈层 combo_overlay.gd 中绘制。

var building_manager: Node = null

var show_grid: bool = false
# 普通鼠标悬停的逻辑格（mode == NONE 时显示金色边框）
var cursor_grid: Vector2i = Vector2i(-999, -999)
# 兼容旧字段（由 build_mode_controller 同步写入，供其它模块查询）
var footprint_visible: bool = false
var footprint_valid: bool = false
var selected_instance_id: String = ""

func setup(manager: Node) -> void:
	building_manager = manager

func _draw() -> void:
	if show_grid or footprint_visible:
		_draw_grid_lines()
	if cursor_grid.x >= 0 and GridUtils.is_inside_map(cursor_grid):
		_draw_cursor_highlight()

func _draw_grid_lines() -> void:
	var line_color := Color(0.72, 0.94, 0.85, 0.16)
	for y in range(GridUtils.map_size.y):
		for x in range(GridUtils.map_size.x):
			var poly: PackedVector2Array = GridUtils.get_tile_polygon(Vector2i(x, y))
			poly.append(poly[0])
			draw_polyline(poly, line_color, 1.0)

func _draw_cursor_highlight() -> void:
	var poly: PackedVector2Array = GridUtils.get_tile_polygon(cursor_grid)
	draw_colored_polygon(poly, Color(1.0, 0.88, 0.50, 0.14))
	poly.append(poly[0])
	draw_polyline(poly, Color(1.0, 0.88, 0.50, 0.85), 2.0)
