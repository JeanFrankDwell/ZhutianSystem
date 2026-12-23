extends Node2D
## 飞升者世界层（MVP 0.8）：在主世界神域中真实绘制已飞升的宿主，支持点击查看飞升者档案。
## 只读取 AscensionManager 的飞升者数据，不修改任何游戏状态。

var ascension_manager: Node = null
var building_manager: Node = null
var world_panels: Node = null

var _time: float = 0.0
var _positions: Dictionary = {}

func _ready() -> void:
	ascension_manager = get_node_or_null("../../AscensionManager")
	building_manager = get_node_or_null("../../BuildingManager")
	world_panels = get_node_or_null("../../UI/MainUI/WorldPanels")
	if ascension_manager != null and ascension_manager.has_signal("ascension_state_changed"):
		ascension_manager.ascension_state_changed.connect(queue_redraw)
	if ascension_manager != null and ascension_manager.has_signal("ascension_completed"):
		ascension_manager.ascension_completed.connect(func(_a): queue_redraw())

func _process(delta: float) -> void:
	_time += delta
	if ascension_manager != null and not _get_ascended_list().is_empty():
		queue_redraw()

func _get_ascended_list() -> Array:
	if ascension_manager == null or not ascension_manager.has_method("get_all_ascended"):
		return []
	return ascension_manager.get_all_ascended()

func _anchor_position() -> Vector2:
	if building_manager != null and building_manager.has_method("get_all_buildings"):
		for inst in building_manager.get_all_buildings():
			if inst != null and str(inst.building_id) == "ascension_platform":
				return GridUtils.get_footprint_center(inst.grid_position, inst.size) + Vector2(0, -18)
		for inst in building_manager.get_all_buildings():
			if inst != null and str(inst.building_id) == "main_temple":
				return GridUtils.get_footprint_center(inst.grid_position, inst.size) + Vector2(0, 22)
	return GridUtils.get_map_center_local()

func _get_display_position(asc, index: int) -> Vector2:
	var pos := _anchor_position()
	var col: int = index % 4
	var row: int = int(index / 4)
	return pos + Vector2((col - 1.5) * 46.0, row * 26.0 - 10.0)

## 返回当前所有可见飞升者的点击矩形（供交互与测试使用）。
func get_hit_rects() -> Array:
	var rects: Array = []
	var list: Array = _get_ascended_list()
	for i in range(list.size()):
		var asc = list[i]
		var p: Vector2 = _get_display_position(asc, i)
		rects.append({"ascended_id": str(asc.ascended_id), "rect": Rect2(p + Vector2(-15, -34), Vector2(30, 42)), "position": p})
	return rects

func _get_profile_panel() -> Node:
	if world_panels == null or not is_instance_valid(world_panels):
		world_panels = get_node_or_null("../../UI/MainUI/WorldPanels")
	return world_panels

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var panels := _get_profile_panel()
	if panels != null and panels.visible:
		return
	var local: Vector2 = get_global_mouse_position()
	try_click_at(local)

## 以世界局部坐标尝试点击某位飞升者；命中则打开其档案并返回 true（供输入与测试复用）。
func try_click_at(local: Vector2) -> bool:
	var panels := _get_profile_panel()
	if panels != null and panels.visible:
		return false
	var rects: Array = get_hit_rects()
	for i in range(rects.size() - 1, -1, -1):
		var r: Rect2 = rects[i]["rect"]
		if r.has_point(local):
			if panels != null and panels.has_method("open_ascended_profile"):
				panels.open_ascended_profile(str(rects[i]["ascended_id"]))
				return true
			return false
	return false

func _rank_color(rank: String) -> Color:
	var col_hex: String = "#ffd76a"
	if ascension_manager != null and typeof(ascension_manager.config) == TYPE_DICTIONARY:
		var ranks = ascension_manager.config.get("ranks", {})
		if typeof(ranks) == TYPE_DICTIONARY and typeof(ranks.get(rank, null)) == TYPE_DICTIONARY:
			col_hex = str(ranks[rank].get("color", col_hex))
	if Color.html_is_valid(col_hex):
		return Color(col_hex)
	return Color(1.0, 0.82, 0.42)

func _draw() -> void:
	var list: Array = _get_ascended_list()
	if list.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	for i in range(list.size()):
		var asc = list[i]
		var p: Vector2 = _get_display_position(asc, i)
		var rank_col: Color = _rank_color(str(asc.ascension_rank))
		var rank_str: String = str(asc.ascension_rank)
		var bob: float = sin(_time * 2.0 + float(i) * 1.3) * 1.5
		var base := p + Vector2(0, bob)
		# 脚下光环
		draw_circle(base + Vector2(0, 2), 14.0, Color(rank_col.r, rank_col.g, rank_col.b, 0.16))
		draw_arc(base + Vector2(0, 2), 14.0, 0.0, TAU, 20, Color(rank_col.r, rank_col.g, rank_col.b, 0.65), 1.5)
		# 像素化小立绘（暗色描边 + 主色衣袍 + 肤色头部）
		var robe_col: Color = Color(0.34, 0.46, 0.74) if asc.combat_school != "法术" else Color(0.52, 0.36, 0.72)
		if asc.is_injured():
			robe_col = Color(0.56, 0.36, 0.34)
		draw_rect(Rect2(base + Vector2(-9, -22), Vector2(18, 22)), Color(0.05, 0.06, 0.12))
		draw_rect(Rect2(base + Vector2(-7, -20), Vector2(14, 18)), robe_col)
		draw_rect(Rect2(base + Vector2(-6, -34), Vector2(12, 12)), Color(0.05, 0.06, 0.12))
		draw_rect(Rect2(base + Vector2(-5, -33), Vector2(10, 10)), Color(0.92, 0.76, 0.62))
		draw_rect(Rect2(base + Vector2(-5, -33), Vector2(10, 4)), Color(0.14, 0.12, 0.20))
		# 评级徽记
		draw_rect(Rect2(base + Vector2(-13, -47), Vector2(26, 13)), Color(0.08, 0.08, 0.14, 0.92))
		draw_rect(Rect2(base + Vector2(-13, -47), Vector2(26, 13)), rank_col, false, 1.0)
		draw_string(font, base + Vector2(-12, -37), rank_str, HORIZONTAL_ALIGNMENT_CENTER, 24.0, 10, rank_col)
		# 姓名
		draw_string(font, base + Vector2(-52, 18), asc.name, HORIZONTAL_ALIGNMENT_CENTER, 104.0, 11, Color(0.06, 0.06, 0.12, 0.95))
		draw_string(font, base + Vector2(-52, 17), asc.name, HORIZONTAL_ALIGNMENT_CENTER, 104.0, 11, Color(0.98, 0.90, 0.70))
