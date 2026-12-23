extends Node2D
## 顶层交互反馈层（位于建筑之上）：绘制建造/移动占地高亮（绿/红）、选中建筑描边、
## 邻接组合的连接光效与组合名称。只负责视觉反馈，不修改任何游戏数据。

var building_manager: Node = null

var footprint_origin: Vector2i = Vector2i(-999, -999)
var footprint_size: Vector2i = Vector2i.ONE
var footprint_visible: bool = false
var footprint_valid: bool = false
var selected_instance_id: String = ""

var _time: float = 0.0

func setup(manager: Node) -> void:
	building_manager = manager
	if building_manager != null:
		building_manager.building_changed.connect(queue_redraw)
		if building_manager.has_signal("combos_changed"):
			building_manager.combos_changed.connect(_on_combos_changed)

func _on_combos_changed(_ids: Array) -> void:
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	if footprint_visible or selected_instance_id != "" or _has_active_combos():
		queue_redraw()

func _has_active_combos() -> bool:
	if building_manager == null:
		return false
	return not building_manager.get_active_combos().is_empty()

func _draw() -> void:
	if footprint_visible:
		_draw_footprint_highlight()
	if selected_instance_id != "":
		_draw_selected_highlight()
	_draw_combo_links()

func _draw_footprint_highlight() -> void:
	var poly: PackedVector2Array = GridUtils.get_building_footprint(footprint_origin, footprint_size)
	var pulse: float = 0.75 + 0.25 * sin(_time * 5.0)
	var outline := poly.duplicate()
	outline.append(poly[0])
	if footprint_valid:
		draw_colored_polygon(poly, Color(0.25, 0.95, 0.50, 0.24 + 0.06 * pulse))
		draw_polyline(outline, Color(0.35, 1.0, 0.55, 0.98), 3.0)
		draw_polyline(outline, Color(0.35, 1.0, 0.55, 0.28), 8.0)
	else:
		draw_colored_polygon(poly, Color(1.0, 0.26, 0.24, 0.28 + 0.08 * pulse))
		draw_polyline(outline, Color(1.0, 0.32, 0.28, 1.0), 3.0)
		draw_polyline(outline, Color(1.0, 0.32, 0.28, 0.30), 8.0)
		# 内部叉号，强化“不可放置”提示
		var center: Vector2 = GridUtils.get_footprint_center(footprint_origin, footprint_size)
		var half_w: float = float(footprint_size.x + footprint_size.y) * GridUtils.tile_width * 0.20
		draw_line(center + Vector2(-half_w, -half_w * 0.5), center + Vector2(half_w, half_w * 0.5), Color(1.0, 0.36, 0.30, 0.85), 4.0)
		draw_line(center + Vector2(half_w, -half_w * 0.5), center + Vector2(-half_w, half_w * 0.5), Color(1.0, 0.36, 0.30, 0.85), 4.0)

func _draw_selected_highlight() -> void:
	if building_manager == null:
		return
	var inst: BuildingInstance = building_manager.get_building(selected_instance_id)
	if inst == null:
		return
	var poly: PackedVector2Array = GridUtils.get_building_footprint(inst.grid_position, inst.size)
	var pulse: float = 0.6 + 0.3 * sin(_time * 4.0)
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_colored_polygon(poly, Color(1.0, 0.86, 0.40, 0.10))
	draw_polyline(outline, Color(1.0, 0.86, 0.40, pulse), 3.2)
	# 四角金色光点
	for point in poly:
		draw_circle(point, 4.0, Color(1.0, 0.90, 0.55, 0.95))

func _draw_combo_links() -> void:
	if building_manager == null:
		return
	var combos: Array = building_manager.get_active_combos()
	var font: Font = ThemeDB.fallback_font
	for combo in combos:
		var color_str: String = str(combo.get("color", "#ffd166"))
		var color: Color = Color(color_str) if Color.html_is_valid(color_str) else Color(1.0, 0.82, 0.4)
		var pairs: Array = combo.get("pairs", [])
		for pair in pairs:
			var inst_a: BuildingInstance = building_manager.get_building(pair.get("a", ""))
			var inst_b: BuildingInstance = building_manager.get_building(pair.get("b", ""))
			if inst_a == null or inst_b == null:
				continue
			var pa: Vector2 = GridUtils.get_footprint_center(inst_a.grid_position, inst_a.size)
			var pb: Vector2 = GridUtils.get_footprint_center(inst_b.grid_position, inst_b.size)
			var pulse: float = 0.55 + 0.35 * sin(_time * 3.0)
			# 连接两座相邻建筑的能量线
			draw_line(pa, pb, Color(color.r, color.g, color.b, 0.22), 9.0)
			draw_line(pa, pb, Color(color.r, color.g, color.b, 0.9), 2.2)
			# 中点组合徽记
			var mid: Vector2 = (pa + pb) * 0.5
			draw_circle(mid, 15.0 + pulse * 4.0, Color(color.r, color.g, color.b, 0.18))
			draw_circle(mid, 8.0, Color(color.r, color.g, color.b, 0.95))
			draw_colored_polygon(PackedVector2Array([
				mid + Vector2(0, -13), mid + Vector2(3.8, -3.8), mid + Vector2(13, 0),
				mid + Vector2(3.8, 3.8), mid + Vector2(0, 13), mid + Vector2(-3.8, 3.8),
				mid + Vector2(-13, 0), mid + Vector2(-3.8, -3.8)
			]), Color(1.0, 0.96, 0.82, 0.95))
			# 组合名称（描边文字，位于徽记上方）
			var combo_name: String = str(combo.get("name", ""))
			if combo_name != "":
				var text_pos := mid + Vector2(-90.0, -22.0)
				draw_string(font, text_pos + Vector2(1, 1), combo_name, HORIZONTAL_ALIGNMENT_CENTER, 180.0, 13, Color(0.04, 0.04, 0.10, 0.9))
				draw_string(font, text_pos, combo_name, HORIZONTAL_ALIGNMENT_CENTER, 180.0, 13, color.lightened(0.25))
