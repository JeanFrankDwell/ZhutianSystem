class_name BuildingView
extends Node2D
## 建筑视觉节点：只负责外观与动画，不保存/不修改建筑等级、产量等核心数据。
## 通过 instance_id 关联 BuildingInstance，绘制时按需向 BuildingManager 查询等级等状态。
## 坐标为 GridUtils 的地图局部坐标系；节点原点 = 建筑占地中心（用于 Y 轴排序）。

const BUILDING_SPRITE_ROOT := "res://assets/buildings"

static var _tex_cache: Dictionary = {}

static func get_building_texture(p_building_id: String) -> Texture2D:
	if p_building_id == "":
		return null
	if _tex_cache.has(p_building_id):
		return _tex_cache[p_building_id] as Texture2D
	var res_path: String = "%s/%s.png" % [BUILDING_SPRITE_ROOT, p_building_id]
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	_tex_cache[p_building_id] = tex
	return tex

# 实例 ID（正式建筑）或空字符串（建造/移动预览）
var instance_id: String = ""
# 建筑类型 ID（视觉绘制用，从定义/实例同步）
var building_id: String = ""
# 占地尺寸（格）
var footprint_size: Vector2i = Vector2i.ONE
# 是否为建造/移动预览（预览不创建正式实例）
var is_preview: bool = false
# 是否被选中
var is_selected: bool = false

var _manager: Node = null
var _time: float = 0.0
var _visible_accum: float = 0.0

func _process(delta: float) -> void:
	_time += delta
	if visible:
		# 动画重绘：每个可见建筑每帧重绘一次（建筑数量很少，开销可忽略）
		queue_redraw()

# ---------------------------------------------------------------------------
# 绑定 / 同步
# ---------------------------------------------------------------------------

## 绑定正式建筑实例。
func bind(p_instance_id: String, manager: Node) -> void:
	instance_id = p_instance_id
	_manager = manager
	is_preview = false
	sync_from_instance()

## 设置为建造/移动预览（不创建正式实例，等级按 1 级预览）。
func setup_preview(p_building_id: String, size: Vector2i) -> void:
	instance_id = ""
	_manager = null
	is_preview = true
	building_id = p_building_id
	footprint_size = size

## 从建筑实例同步位置、类型、尺寸；这是视觉层与数据层唯一的同步入口。
func sync_from_instance() -> void:
	if is_preview or _manager == null:
		return
	var inst: BuildingInstance = _manager.get_building(instance_id)
	if inst == null:
		visible = false
		return
	visible = true
	building_id = inst.building_id
	footprint_size = inst.size if inst.size != Vector2i.ZERO else Vector2i.ONE
	position = GridUtils.get_footprint_center(inst.grid_position, inst.size)
	queue_redraw()

func set_selected(selected: bool) -> void:
	if is_selected == selected:
		return
	is_selected = selected
	queue_redraw()

## 当前等级：正式建筑从 BuildingManager 读取，预览按 1 级。
func _get_level() -> int:
	if is_preview or _manager == null:
		return 1
	var inst: BuildingInstance = _manager.get_building(instance_id)
	if inst == null:
		return 1
	return inst.level

# ---------------------------------------------------------------------------
# 命中检测（供地图点击已存在建筑使用）
# ---------------------------------------------------------------------------

static func get_visual_height(p_building_id: String) -> float:
	match p_building_id:
		"main_temple": return 170.0
		"faith_furnace": return 80.0
		"observatory": return 190.0
		"projection_gate": return 150.0
		"system_lab": return 135.0
		"ascension_platform": return 150.0
		"celestial_treasury": return 120.0
		"training_arena": return 110.0
		"divine_barrier": return 160.0
	return 80.0

func _half_w() -> float:
	return float(footprint_size.x + footprint_size.y) * GridUtils.tile_width * 0.25

func _half_h() -> float:
	return float(footprint_size.x + footprint_size.y) * GridUtils.tile_height * 0.25

## 点击是否落在该建筑的可视范围内（地图局部坐标）。
func contains_local_point(local_point: Vector2) -> bool:
	var p: Vector2 = local_point - position
	var hw: float = _half_w() + 6.0
	var hh: float = _half_h() + 4.0
	if absf(p.x) > hw:
		return false
	var height: float = get_visual_height(building_id) + 8.0
	return p.y >= -height and p.y <= hh

## 建筑视觉中心相对节点原点的偏移（排序/定位辅助）。
func get_visual_center_offset() -> Vector2:
	return Vector2(0.0, -get_visual_height(building_id) * 0.5)

# ---------------------------------------------------------------------------
# 绘制入口
# ---------------------------------------------------------------------------

func _draw() -> void:
	if building_id == "":
		return
	var hw: float = _half_w()
	var hh: float = _half_h()
	# 选中高亮：金色描边（画在最底层）
	if is_selected and not is_preview:
		var pulse: float = 0.55 + 0.25 * sin(_time * 4.0)
		var outline_poly := PackedVector2Array([
			Vector2(0, -hh - 4), Vector2(hw + 5, 0), Vector2(0, hh + 5), Vector2(-hw - 5, 0)
		])
		outline_poly.append(outline_poly[0])
		draw_polyline(outline_poly, Color(1.0, 0.85, 0.35, pulse), 3.0)

	var tex: Texture2D = get_building_texture(building_id)
	if tex != null:
		_draw_sprite_building(tex, hw, hh)
		return

	match building_id:
		"main_temple": _draw_main_temple()
		"faith_furnace": _draw_faith_furnace()
		"observatory": _draw_observatory()
		"projection_gate": _draw_projection_gate()
		"system_lab": _draw_system_lab()
		_: _draw_box(0.0, hw * 0.6, hh * 0.6, 36.0, Color(0.6, 0.8, 0.7), Color(0.4, 0.6, 0.5), Color(0.5, 0.7, 0.6))

func _draw_sprite_building(tex: Texture2D, hw: float, hh: float) -> void:
	var tex_size: Vector2 = tex.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	_ground_shadow(hw * 0.94, hh * 0.94)
	# 按真实 2:1 等距占地宽度对齐石台底座（留出 12px 去底透明边距补偿）
	var width_mult: float = 1.06
	var bottom_pad: float = 9.0
	var x_offset: float = 0.0
	match building_id:
		"main_temple":
			width_mult = 1.05
			bottom_pad = 12.0
		"faith_furnace":
			width_mult = 1.05
			bottom_pad = 8.0
		"observatory":
			width_mult = 1.04
			bottom_pad = 8.0
		"projection_gate":
			width_mult = 1.05
			bottom_pad = 9.0
		"system_lab":
			# 3x2 占地：让底座菱形自然居中贴合占地中心
			width_mult = 0.94
			bottom_pad = 7.0
		"ascension_platform":
			width_mult = 1.02
			bottom_pad = 8.0
		"celestial_treasury":
			width_mult = 1.04
			bottom_pad = 8.0
		"training_arena":
			width_mult = 0.96
			bottom_pad = 8.0
		"divine_barrier":
			width_mult = 1.04
			bottom_pad = 8.0
	var draw_w: float = 2.0 * hw * width_mult
	var draw_h: float = draw_w * (tex_size.y / tex_size.x)
	var dst := Rect2(x_offset - draw_w * 0.5, hh + bottom_pad - draw_h, draw_w, draw_h)
	draw_texture_rect(tex, dst, false)
	if not is_preview:
		_draw_sprite_ambient_fx(dst, hh)
		_draw_level_pips(hh + bottom_pad - 3.0)

func _draw_sprite_ambient_fx(dst: Rect2, hh: float) -> void:
	var t: float = _time
	var cx: float = dst.position.x + dst.size.x * 0.5
	match building_id:
		"main_temple":
			# 屋顶宝珠柔和神性脉冲 + 漂浮金光微粒
			var orb_pos := Vector2(cx, dst.position.y + dst.size.y * 0.10)
			var pulse: float = 0.5 + 0.5 * sin(t * 2.4)
			draw_circle(orb_pos, 16.0 + pulse * 5.0, Color(1.0, 0.85, 0.36, 0.14 + 0.06 * pulse))
			for i in range(5):
				var phase: float = t * 0.75 + float(i) * 1.25
				var px: float = cx + sin(phase) * (dst.size.x * 0.28)
				var py: float = dst.position.y + dst.size.y * 0.45 - fmod(t * 14.0 + float(i) * 21.0, 62.0)
				draw_circle(Vector2(px, py), 2.0, Color(1.0, 0.88, 0.45, 0.35 + 0.35 * sin(t * 3.0 + float(i))))
		"faith_furnace":
			# 炉火温暖脉冲光晕 + 上升金色火星
			var fire_pos := Vector2(cx, dst.position.y + dst.size.y * 0.30)
			var pulse: float = 0.5 + 0.5 * sin(t * 6.0)
			draw_circle(fire_pos, 26.0 + pulse * 6.0, Color(1.0, 0.56, 0.16, 0.12 + 0.06 * pulse))
			for i in range(5):
				var si: float = float(i) * 29.0
				var rise: float = fmod(t * 22.0 + si, 44.0)
				var ex: float = cx + sin(t * 2.2 + si) * 10.0 + (float(i) - 2.0) * 3.0
				var alpha: float = clampf(1.0 - rise / 44.0, 0.0, 1.0) * 0.85
				draw_circle(Vector2(ex, fire_pos.y - rise), 1.8, Color(1.0, 0.78, 0.30, alpha))
		"observatory":
			# 顶部悬浮水晶脉动光晕 + 星光闪烁
			var cry_pos := Vector2(cx, dst.position.y + dst.size.y * 0.10)
			var pulse: float = 0.5 + 0.5 * sin(t * 2.8)
			draw_circle(cry_pos, 18.0 + pulse * 5.0, Color(0.45, 0.88, 1.0, 0.15 + 0.07 * pulse))
			var orb_pos := Vector2(cx, dst.position.y + dst.size.y * 0.25)
			var orbit := orb_pos + Vector2(cos(t * 1.4) * 24.0, sin(t * 1.4) * 7.0)
			draw_circle(orbit, 2.4, Color(0.82, 0.98, 1.0, 0.9))
		"projection_gate":
			# 星门中心能量呼吸 + 蓝紫微粒
			var core := Vector2(cx - dst.size.x * 0.02, dst.position.y + dst.size.y * 0.36)
			var pulse: float = 0.5 + 0.5 * sin(t * 3.2)
			draw_circle(core, 24.0 + pulse * 6.0, Color(0.50, 0.42, 1.0, 0.12 + 0.07 * pulse))
			for i in range(5):
				var rise: float = fmod(t * 20.0 + float(i) * 17.0, 48.0)
				var px: float = core.x + sin(t * 1.4 + float(i) * 1.5) * 14.0
				var alpha: float = clampf(1.0 - rise / 48.0, 0.0, 1.0) * 0.8
				var pcol := Color(0.52, 0.88, 1.0, alpha) if i % 2 == 0 else Color(0.76, 0.56, 1.0, alpha)
				draw_circle(Vector2(px, core.y + 12.0 - rise), 2.0, pcol)
		"system_lab":
			# 屋脊青玉水晶微光 + 符文光点
			var top_cry := Vector2(cx, dst.position.y + dst.size.y * 0.12)
			var pulse: float = 0.5 + 0.5 * sin(t * 2.5)
			draw_circle(top_cry, 14.0 + pulse * 4.0, Color(0.42, 0.92, 0.95, 0.16 + 0.06 * pulse))
			for i in range(4):
				var a: float = t * 0.9 + float(i) * 1.57
				draw_circle(Vector2(cx + cos(a) * 38.0, hh * 0.25 + sin(a) * 16.0), 1.8, Color(0.55, 0.95, 0.95, 0.55))
		"ascension_platform":
			# 飞升光柱 + 上升星光
			var pillar := Vector2(cx, dst.position.y + dst.size.y * 0.30)
			var pulse2: float = 0.5 + 0.5 * sin(t * 3.0)
			draw_circle(pillar, 20.0 + pulse2 * 7.0, Color(1.0, 0.86, 0.45, 0.14 + 0.07 * pulse2))
			for i in range(5):
				var rise: float = fmod(t * 18.0 + float(i) * 15.0, 54.0)
				draw_circle(Vector2(pillar.x + sin(t * 1.8 + float(i)) * 13.0, pillar.y + 18.0 - rise), 1.8, Color(1.0, 0.94, 0.66, clampf(1.0 - rise / 54.0, 0.0, 1.0)))
		"celestial_treasury":
			# 宝库金色暖光
			var door := Vector2(cx, dst.position.y + dst.size.y * 0.62)
			var pulse3: float = 0.5 + 0.5 * sin(t * 2.2)
			draw_circle(door, 16.0 + pulse3 * 4.0, Color(1.0, 0.82, 0.38, 0.12 + 0.06 * pulse3))
		"training_arena":
			# 擂台边缘光点
			var p4: float = 0.5 + 0.5 * sin(t * 2.0)
			draw_arc(Vector2(cx, dst.position.y + dst.size.y * 0.62), dst.size.x * 0.30, 0.0, TAU, 28, Color(1.0, 0.86, 0.5, 0.20 + 0.10 * p4), 2.0)
		"divine_barrier":
			# 屏障脉动
			var gate := Vector2(cx, dst.position.y + dst.size.y * 0.46)
			var p5: float = 0.5 + 0.5 * sin(t * 2.8)
			draw_circle(gate, 24.0 + p5 * 6.0, Color(0.35, 0.80, 1.0, 0.10 + 0.07 * p5))
			draw_arc(gate, 18.0 + p5 * 4.0, 0.0, TAU, 24, Color(0.62, 0.92, 1.0, 0.32), 2.0)

# ---------------------------------------------------------------------------
# 通用绘图辅助
# ---------------------------------------------------------------------------

func _poly(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)

func _outline(points: Array, color: Color, width: float = 2.0) -> void:
	var packed := PackedVector2Array(points)
	packed.append(points[0])
	draw_polyline(packed, color, width)

func _ellipse_points(center: Vector2, rx: float, ry: float, segments: int = 28, rotation: float = 0.0) -> PackedVector2Array:
	var result := PackedVector2Array()
	var cos_r: float = cos(rotation)
	var sin_r: float = sin(rotation)
	for i in range(segments):
		var angle: float = TAU * float(i) / float(segments)
		var local := Vector2(cos(angle) * rx, sin(angle) * ry)
		result.append(center + Vector2(local.x * cos_r - local.y * sin_r, local.x * sin_r + local.y * cos_r))
	return result

func _fill_ellipse(center: Vector2, rx: float, ry: float, color: Color, rotation: float = 0.0) -> void:
	draw_colored_polygon(_ellipse_points(center, rx, ry, 28, rotation), color)

func _ring_outline(center: Vector2, rx: float, ry: float, color: Color, width: float = 2.0, rotation: float = 0.0) -> void:
	var pts := _ellipse_points(center, rx, ry, 32, rotation)
	pts.append(pts[0])
	draw_polyline(pts, color, width)

## 软阴影（压扁的椭圆）
func _ground_shadow(hw: float, hh: float) -> void:
	draw_set_transform(Vector2(0, hh * 0.35), 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, hw * 0.95, Color(0.05, 0.08, 0.18, 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## 菱形地基石板：y_top 为菱形上下方向的中心，hw/hh 为半宽/半高，thickness 为可见侧面厚度。
func _draw_slab(y_top: float, hw: float, hh: float, thickness: float, top_color: Color, left_color: Color, right_color: Color, edge_color: Color) -> void:
	var t := Vector2(0.0, y_top - hh)
	var r := Vector2(hw, y_top)
	var b := Vector2(0.0, y_top + hh)
	var l := Vector2(-hw, y_top)
	var down := Vector2(0.0, thickness)
	_poly([l, b, b + down, l + down], left_color)
	_poly([b, r, r + down, b + down], right_color)
	_poly([t, r, b, l], top_color)
	draw_polyline(PackedVector2Array([l, b, r]), edge_color, 2.0)
	# 顶部高光边
	draw_polyline(PackedVector2Array([t, r]), Color(1, 1, 1, 0.22), 1.0)

## 等距方盒：base_y 为底面菱形中心，hw/hh 为底面半宽/半高，height 为高度。
func _draw_box(base_y: float, hw: float, hh: float, height: float, top_color: Color, left_color: Color, right_color: Color) -> void:
	var t := Vector2(0.0, base_y - hh)
	var r := Vector2(hw, base_y)
	var b := Vector2(0.0, base_y + hh)
	var l := Vector2(-hw, base_y)
	var up := Vector2(0.0, -height)
	_poly([l, b, b + up, l + up], left_color)
	_poly([b, r, r + up, b + up], right_color)
	_poly([t + up, r + up, b + up, l + up], top_color)
	draw_polyline(PackedVector2Array([l + up, b + up, r + up]), left_color.darkened(0.35), 1.5)

## 小星星/闪光点
func _draw_sparkle(pos: Vector2, size: float, color: Color) -> void:
	_poly([pos + Vector2(0, -size), pos + Vector2(size * 0.3, -size * 0.3), pos + Vector2(size, 0),
		pos + Vector2(size * 0.3, size * 0.3), pos + Vector2(0, size), pos + Vector2(-size * 0.3, size * 0.3),
		pos + Vector2(-size, 0), pos + Vector2(-size * 0.3, -size * 0.3)], color)

## 等级标记：地基前沿的一排金色小菱形（从 BuildingManager 读取当前等级）
func _draw_level_pips(hh: float) -> void:
	var level: int = _get_level()
	for i in range(level):
		var x: float = -minf(36.0, float(level - 1) * 4.0) + float(i) * 8.0
		var p := Vector2(x, hh - 5.0)
		_poly([p + Vector2(0, -3), p + Vector2(3, 0), p + Vector2(0, 3), p + Vector2(-3, 0)], Color(1.0, 0.86, 0.38, 0.95))

# ---------------------------------------------------------------------------
# 1. 主神殿 main_temple（3x3）：东方宫殿、金色屋顶、台阶、玉柱
# ---------------------------------------------------------------------------

func _draw_main_temple() -> void:
	_ground_shadow(96.0, 48.0)
	# 底层石台
	_draw_slab(4.0, 88.0, 44.0, 18.0, Color(0.80, 0.74, 0.62), Color(0.48, 0.42, 0.34), Color(0.60, 0.53, 0.42), Color(0.30, 0.25, 0.18))
	# 第二层玉台
	_draw_slab(-12.0, 70.0, 35.0, 10.0, Color(0.86, 0.90, 0.84), Color(0.52, 0.62, 0.58), Color(0.66, 0.76, 0.70), Color(0.34, 0.42, 0.38))
	# 正面台阶（朝向南侧）
	for step in range(3):
		var y: float = 44.0 + float(step) * 5.0
		var w: float = 18.0 - float(step) * 2.0
		_poly([Vector2(-w, y - 4), Vector2(0, y + 6), Vector2(w, y - 4), Vector2(w, y + 3), Vector2(0, y + 13), Vector2(-w, y + 3)], Color(0.86, 0.80, 0.68).darkened(0.06 * float(step)))
		draw_polyline(PackedVector2Array([Vector2(-w, y - 4), Vector2(0, y + 6), Vector2(w, y - 4)]), Color(0.98, 0.86, 0.52), 1.5)
	# 宫殿墙体
	_draw_box(-16.0, 52.0, 26.0, 48.0, Color(0.82, 0.70, 0.50), Color(0.66, 0.28, 0.22), Color(0.52, 0.20, 0.16))
	# 墙面金色窗格
	for side in [-1.0, 1.0]:
		for i in range(2):
			var wx: float = side * (18.0 + float(i) * 16.0)
			var wy: float = -32.0 + absf(wx) * 0.0
			_poly([Vector2(wx - 5, wy), Vector2(wx + 5, wy - 2.5), Vector2(wx + 5, wy - 14), Vector2(wx - 5, wy - 11.5)], Color(1.0, 0.82, 0.36, 0.95))
			draw_polyline(PackedVector2Array([Vector2(wx - 5, wy), Vector2(wx + 5, wy - 2.5), Vector2(wx + 5, wy - 14), Vector2(wx - 5, wy - 11.5), Vector2(wx - 5, wy)]), Color(0.45, 0.28, 0.10), 1.0)
	# 玉柱（前侧六根）
	var pillar_x := [-44.0, -30.0, -14.0, 14.0, 30.0, 44.0]
	for raw_px in pillar_x:
		var px: float = float(raw_px)
		var py: float = -14.0 - (44.0 - absf(px)) * 0.34
		_poly([Vector2(px - 4, py), Vector2(px + 4, py - 2), Vector2(px + 4, py - 46), Vector2(px - 4, py - 44)], Color(0.45, 0.72, 0.64))
		_poly([Vector2(px, py - 1), Vector2(px + 4, py - 2), Vector2(px + 4, py - 46), Vector2(px, py - 45)], Color(0.62, 0.90, 0.80))
		_poly([Vector2(px - 5, py - 45), Vector2(px + 5, py - 47), Vector2(px + 5, py - 51), Vector2(px - 5, py - 49)], Color(0.98, 0.82, 0.38))
	# 下层金色飞檐屋顶
	_poly([Vector2(-86, -54), Vector2(-78, -64), Vector2(-44, -80), Vector2(0, -90), Vector2(44, -80), Vector2(78, -64), Vector2(86, -54), Vector2(48, -50), Vector2(0, -66), Vector2(-48, -50)], Color(0.86, 0.64, 0.22))
	_poly([Vector2(-86, -54), Vector2(-78, -64), Vector2(-44, -80), Vector2(0, -90), Vector2(44, -80), Vector2(78, -64), Vector2(86, -54), Vector2(80, -60), Vector2(44, -70), Vector2(0, -79), Vector2(-44, -70), Vector2(-80, -60)], Color(0.96, 0.78, 0.36))
	draw_polyline(PackedVector2Array([Vector2(-86, -54), Vector2(-78, -64), Vector2(-44, -80), Vector2(0, -90), Vector2(44, -80), Vector2(78, -64), Vector2(86, -54)]), Color(1.0, 0.90, 0.55), 2.0)
	draw_polyline(PackedVector2Array([Vector2(-86, -54), Vector2(-48, -50), Vector2(0, -66), Vector2(48, -50), Vector2(86, -54)]), Color(0.42, 0.28, 0.10), 1.5)
	# 上层屋顶
	_poly([Vector2(-58, -86), Vector2(-50, -94), Vector2(-24, -104), Vector2(0, -110), Vector2(24, -104), Vector2(50, -94), Vector2(58, -86), Vector2(30, -82), Vector2(0, -94), Vector2(-30, -82)], Color(0.82, 0.60, 0.20))
	_poly([Vector2(-58, -86), Vector2(-50, -94), Vector2(-24, -104), Vector2(0, -110), Vector2(24, -104), Vector2(50, -94), Vector2(58, -86), Vector2(52, -91), Vector2(24, -98), Vector2(0, -103), Vector2(-24, -98), Vector2(-52, -91)], Color(0.98, 0.82, 0.42))
	draw_polyline(PackedVector2Array([Vector2(-58, -86), Vector2(-50, -94), Vector2(-24, -104), Vector2(0, -110), Vector2(24, -104), Vector2(50, -94), Vector2(58, -86)]), Color(1.0, 0.92, 0.60), 1.8)
	# 屋檐金饰点
	for tip in [Vector2(-86, -54), Vector2(86, -54), Vector2(-58, -86), Vector2(58, -86)]:
		draw_circle(tip, 3.0, Color(1.0, 0.88, 0.45))
	# 屋顶宝珠（金色神性光效）
	var pulse: float = 0.6 + 0.4 * sin(_time * 2.4)
	draw_circle(Vector2(0, -119), 16.0 + pulse * 4.0, Color(1.0, 0.82, 0.32, 0.14))
	draw_circle(Vector2(0, -119), 7.0, Color(1.0, 0.90, 0.55))
	draw_circle(Vector2(-2, -121), 2.4, Color(1.0, 1.0, 0.9))
	# 漂浮神性光点
	for i in range(6):
		var phase: float = _time * 0.7 + float(i) * 1.05
		var px: float = sin(phase) * (58.0 + float(i % 3) * 14.0)
		var py: float = -70.0 - fmod(_time * 14.0 + float(i) * 23.0, 62.0)
		var alpha: float = 0.35 + 0.35 * sin(_time * 3.0 + float(i))
		draw_circle(Vector2(px, py), 2.2, Color(1.0, 0.86, 0.42, alpha))
	_draw_level_pips(48.0)

# ---------------------------------------------------------------------------
# 2. 信仰熔炉 faith_furnace（2x2）：青铜炉体、底座、神火
# ---------------------------------------------------------------------------

func _draw_faith_furnace() -> void:
	_ground_shadow(64.0, 32.0)
	# 石质底座
	_draw_slab(6.0, 56.0, 28.0, 14.0, Color(0.52, 0.56, 0.62), Color(0.28, 0.31, 0.38), Color(0.37, 0.41, 0.48), Color(0.18, 0.20, 0.25))
	# 底座符文圈
	var rune_angle: float = _time * 0.6
	for i in range(6):
		var angle: float = TAU * float(i) / 6.0 + rune_angle
		var pt := Vector2(cos(angle) * 38.0, 4.0 + sin(angle) * 17.0)
		draw_circle(pt, 2.2, Color(1.0, 0.66, 0.25, 0.8))
	# 炉脚（三足）
	for fx in [-26.0, 0.0, 26.0]:
		var fy: float = -2.0 + absf(fx) * 0.18
		_poly([Vector2(fx - 6, fy - 12), Vector2(fx + 6, fy - 12), Vector2(fx + 4, fy + 4), Vector2(fx - 4, fy + 4)], Color(0.42, 0.31, 0.16))
	# 炉体（青铜大肚）
	var pot := [Vector2(-36, -20), Vector2(-30, -34), Vector2(-24, -46), Vector2(-14, -54), Vector2(0, -57), Vector2(14, -54), Vector2(24, -46), Vector2(30, -34), Vector2(36, -20), Vector2(26, -8), Vector2(0, -4), Vector2(-26, -8)]
	_poly(pot, Color(0.48, 0.34, 0.16))
	_poly([Vector2(-36, -20), Vector2(-30, -34), Vector2(-24, -46), Vector2(-14, -54), Vector2(-4, -56), Vector2(-10, -40), Vector2(-18, -22), Vector2(-26, -8)], Color(0.62, 0.46, 0.22))
	_poly([Vector2(10, -56), Vector2(24, -46), Vector2(30, -34), Vector2(36, -20), Vector2(26, -8), Vector2(16, -10), Vector2(20, -28), Vector2(16, -44)], Color(0.80, 0.60, 0.28))
	_outline(pot, Color(0.24, 0.16, 0.06), 2.0)
	# 炉身箍带与纹饰
	_poly([Vector2(-34, -24), Vector2(34, -24), Vector2(33, -19), Vector2(-33, -19)], Color(0.86, 0.68, 0.32))
	draw_polyline(PackedVector2Array([Vector2(-32, -47), Vector2(0, -52), Vector2(32, -47)]), Color(1.0, 0.80, 0.40), 2.5)
	# 炉口
	_fill_ellipse(Vector2(0, -56), 22.0, 9.0, Color(0.90, 0.72, 0.36))
	_fill_ellipse(Vector2(0, -56), 17.0, 6.5, Color(0.22, 0.10, 0.04))
	# 神火（跳动 + 发光）
	var t: float = _time
	var flicker1: float = 1.0 + 0.16 * sin(t * 9.0)
	var flicker2: float = 1.0 + 0.14 * sin(t * 12.0 + 1.3)
	var flicker3: float = 1.0 + 0.12 * sin(t * 7.0 + 2.1)
	var glow_pulse: float = 0.5 + 0.5 * sin(t * 5.0)
	draw_circle(Vector2(0, -70), 40.0 + glow_pulse * 6.0, Color(1.0, 0.52, 0.14, 0.10 + 0.05 * glow_pulse))
	draw_circle(Vector2(0, -70), 26.0, Color(1.0, 0.60, 0.20, 0.14))
	_poly([Vector2(-14, -55), Vector2(-13 * flicker1, -74), Vector2(-5, -66), Vector2(0, -92 * flicker2), Vector2(6, -68), Vector2(14 * flicker3, -78), Vector2(16, -55)], Color(1.0, 0.48, 0.12))
	_poly([Vector2(-9, -55), Vector2(-7 * flicker2, -70), Vector2(-2, -64), Vector2(1, -82 * flicker1), Vector2(4, -65), Vector2(8, -72), Vector2(10, -55)], Color(1.0, 0.76, 0.24))
	_poly([Vector2(-5, -55), Vector2(-2 * flicker3, -66), Vector2(1, -75 * flicker2), Vector2(3, -64), Vector2(6, -55)], Color(1.0, 0.96, 0.72))
	# 火星
	for i in range(5):
		var seed_i: float = float(i) * 37.0
		var rise: float = fmod(t * 22.0 + seed_i, 56.0)
		var ex: float = sin(t * 2.0 + seed_i) * 10.0 + (float(i) - 2.0) * 5.0
		var alpha: float = clampf(1.0 - rise / 56.0, 0.0, 1.0)
		draw_circle(Vector2(ex, -70 - rise), 2.0, Color(1.0, 0.72, 0.28, alpha))
	_draw_level_pips(28.0)

# ---------------------------------------------------------------------------
# 3. 诸天观测台 observatory（2x2）：高塔、星盘、悬浮水晶、旋转星环
# ---------------------------------------------------------------------------

func _draw_observatory() -> void:
	_ground_shadow(64.0, 32.0)
	# 石台底座
	_draw_slab(6.0, 56.0, 28.0, 14.0, Color(0.62, 0.64, 0.78), Color(0.32, 0.34, 0.48), Color(0.44, 0.46, 0.60), Color(0.20, 0.22, 0.34))
	# 塔身（圆柱）
	var base_center := Vector2(0, -10)
	var top_center := Vector2(0, -76)
	_fill_ellipse(base_center, 32.0, 14.0, Color(0.34, 0.38, 0.54))
	_poly([Vector2(-30, -10), Vector2(-24, -76), Vector2(24, -76), Vector2(30, -10)], Color(0.40, 0.44, 0.62))
	_poly([Vector2(-30, -10), Vector2(-24, -76), Vector2(-12, -76), Vector2(-16, -10)], Color(0.54, 0.58, 0.78))
	_poly([Vector2(14, -10), Vector2(10, -76), Vector2(24, -76), Vector2(30, -10)], Color(0.30, 0.34, 0.50))
	# 塔身窗口与星纹
	for wy in [-26.0, -48.0]:
		_poly([Vector2(-4, wy), Vector2(0, wy - 4), Vector2(4, wy), Vector2(0, wy + 4)], Color(0.55, 0.90, 1.0, 0.95))
		draw_circle(Vector2(0, wy), 6.0, Color(0.45, 0.82, 1.0, 0.18))
	# 塔顶平台
	_fill_ellipse(top_center, 34.0, 15.0, Color(0.68, 0.72, 0.88))
	_fill_ellipse(top_center + Vector2(0, 3), 28.0, 11.0, Color(0.46, 0.50, 0.68))
	# 顶阁
	_fill_ellipse(Vector2(0, -82), 22.0, 10.0, Color(0.42, 0.46, 0.64))
	_poly([Vector2(-20, -82), Vector2(-16, -100), Vector2(16, -100), Vector2(20, -82)], Color(0.46, 0.50, 0.70))
	_poly([Vector2(-20, -82), Vector2(-16, -100), Vector2(-8, -100), Vector2(-10, -82)], Color(0.60, 0.64, 0.86))
	# 星盘（圆形天球）
	var sphere := Vector2(0, -122)
	var twinkle: float = 0.75 + 0.25 * sin(_time * 3.0)
	draw_circle(sphere, 34.0, Color(0.35, 0.72, 1.0, 0.10))
	_fill_ellipse(sphere, 25.0, 25.0, Color(0.10, 0.16, 0.36))
	_ring_outline(sphere, 25.0, 25.0, Color(0.95, 0.82, 0.42), 3.0)
	_ring_outline(sphere, 20.0, 20.0, Color(0.48, 0.72, 0.96, 0.7), 1.2)
	# 星盘里的星星
	for i in range(7):
		var a: float = float(i) * 0.93 + 0.4
		var r: float = 6.0 + float((i * 5) % 11)
		var sp := sphere + Vector2(cos(a) * r, sin(a) * r * 0.9)
		draw_circle(sp, 1.6 + 0.8 * sin(_time * 2.5 + float(i)), Color(1.0, 0.96, 0.75, twinkle))
	# 旋转星环（两条倾斜椭圆环）
	var ring_angle: float = _time * 0.55
	_ring_outline(sphere, 36.0, 11.0, Color(0.55, 0.90, 1.0, 0.85), 2.2, ring_angle)
	_ring_outline(sphere, 36.0, 11.0, Color(0.75, 0.62, 1.0, 0.55), 1.6, ring_angle + 1.1)
	# 环上的运行光点
	var orbit := sphere + Vector2(cos(_time * 1.2) * 36.0, sin(_time * 1.2) * 11.0)
	draw_circle(orbit, 3.2, Color(0.80, 0.97, 1.0))
	draw_circle(orbit, 6.0, Color(0.5, 0.9, 1.0, 0.2))
	# 悬浮水晶
	var bob: float = sin(_time * 1.8) * 4.0
	var crystal_center := Vector2(0, -166.0 + bob)
	draw_circle(crystal_center, 20.0, Color(0.45, 0.85, 1.0, 0.12 + 0.05 * sin(_time * 3.0)))
	_poly([crystal_center + Vector2(0, -13), crystal_center + Vector2(8, -2), crystal_center + Vector2(0, 15), crystal_center + Vector2(-8, -2)], Color(0.35, 0.78, 0.95))
	_poly([crystal_center + Vector2(0, -13), crystal_center + Vector2(4, -2), crystal_center + Vector2(0, 15), crystal_center + Vector2(-2, -2)], Color(0.72, 0.95, 1.0, 0.9))
	draw_polyline(PackedVector2Array([crystal_center + Vector2(0, -13), crystal_center + Vector2(8, -2), crystal_center + Vector2(0, 15), crystal_center + Vector2(-8, -2), crystal_center + Vector2(0, -13)]), Color(0.12, 0.36, 0.58), 1.6)
	_draw_level_pips(28.0)

# ---------------------------------------------------------------------------
# 4. 诸天投射门 projection_gate（2x2）：石质圆环、符文、蓝紫色空间漩涡
# ---------------------------------------------------------------------------

func _draw_projection_gate() -> void:
	_ground_shadow(64.0, 32.0)
	# 深色石台
	_draw_slab(6.0, 56.0, 28.0, 14.0, Color(0.44, 0.42, 0.56), Color(0.24, 0.22, 0.34), Color(0.32, 0.30, 0.44), Color(0.14, 0.13, 0.22))
	# 能量光晕（地面）
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.2)
	draw_set_transform(Vector2(0, 8), 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, 46.0, Color(0.45, 0.35, 1.0, 0.10 + 0.08 * pulse))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 两侧门柱
	for side in [-1.0, 1.0]:
		_draw_box(-8.0, 9.0, 5.0, 34.0, Color(0.56, 0.54, 0.68), Color(0.34, 0.32, 0.46), Color(0.44, 0.42, 0.58))
	# 圆环中心与半径
	var center := Vector2(0, -74.0)
	var outer_rx: float = 44.0
	var outer_ry: float = 56.0
	var inner_rx: float = 28.0
	var inner_ry: float = 39.0
	# 圆环光晕
	draw_circle(center, 58.0, Color(0.42, 0.34, 1.0, 0.08 + 0.06 * pulse))
	# 外环（石质）
	var outer_pts := _ellipse_points(center, outer_rx, outer_ry, 36)
	draw_colored_polygon(outer_pts, Color(0.44, 0.42, 0.56))
	_ring_outline(center, outer_rx, outer_ry, Color(0.70, 0.68, 0.84), 2.5)
	_ring_outline(center, outer_rx - 5.0, outer_ry - 6.0, Color(0.26, 0.24, 0.38), 2.0)
	# 内环虚空
	var inner_pts := _ellipse_points(center, inner_rx, inner_ry, 32)
	draw_colored_polygon(inner_pts, Color(0.08, 0.07, 0.22))
	# 空间漩涡（旋转的蓝紫弧线）
	for swirl in range(3):
		var pts := PackedVector2Array()
		var twist: float = _time * (1.6 + 0.3 * float(swirl)) + float(swirl) * 2.1
		for step in range(14):
			var frac: float = float(step) / 13.0
			var radius: float = lerpf(3.0, 1.0, frac)
			var angle: float = twist + frac * 4.6
			pts.append(center + Vector2(cos(angle) * inner_rx * radius, sin(angle) * inner_ry * radius))
		var swirl_color := Color(0.42, 0.82, 1.0, 0.85) if swirl % 2 == 0 else Color(0.72, 0.52, 1.0, 0.85)
		draw_polyline(pts, swirl_color, 2.6 - float(swirl) * 0.4)
	# 中心能量核心
	draw_circle(center, 9.0 + pulse * 2.5, Color(0.62, 0.84, 1.0, 0.55))
	draw_circle(center, 4.5, Color(0.95, 0.98, 1.0))
	# 符文（绕环分布，闪烁）
	for i in range(8):
		var angle: float = TAU * float(i) / 8.0 + _time * 0.18
		var rp := center + Vector2(cos(angle) * (outer_rx - 2.0), sin(angle) * (outer_ry - 3.0))
		var rsize: float = 4.2
		var alpha: float = 0.55 + 0.4 * sin(_time * 4.0 + float(i) * 0.8)
		var rune_color := Color(0.55, 0.92, 1.0, alpha) if i % 2 == 0 else Color(0.82, 0.62, 1.0, alpha)
		_poly([rp + Vector2(0, -rsize), rp + Vector2(rsize * 0.7, 0), rp + Vector2(0, rsize), rp + Vector2(-rsize * 0.7, 0)], rune_color)
	# 上升的能量粒子
	for i in range(6):
		var seed_i: float = float(i) * 1.7
		var rise: float = fmod(_time * 26.0 + float(i) * 19.0, 64.0)
		var px: float = sin(seed_i + _time * 1.3) * 14.0
		var alpha2: float = clampf(1.0 - rise / 64.0, 0.0, 1.0) * 0.9
		var particle_color := Color(0.52, 0.86, 1.0, alpha2) if i % 2 == 0 else Color(0.74, 0.56, 1.0, alpha2)
		draw_circle(Vector2(px, -60.0 - rise), 2.2, particle_color)
	_draw_level_pips(28.0)

# ---------------------------------------------------------------------------
# 5. 系统研究院 system_lab（3x2）：东方楼阁 + 符文科技、浮空卷轴、水晶
# ---------------------------------------------------------------------------

func _draw_system_lab() -> void:
	_ground_shadow(80.0, 40.0)
	# 底座石板
	_draw_slab(6.0, 72.0, 36.0, 14.0, Color(0.74, 0.72, 0.66), Color(0.42, 0.40, 0.36), Color(0.55, 0.53, 0.47), Color(0.26, 0.24, 0.20))
	# 地面符文阵（旋转的青色光圈）
	var rune_angle: float = _time * 0.5
	_ring_outline(Vector2(0, 8), 46.0, 23.0, Color(0.42, 0.88, 0.90, 0.5), 1.6)
	var dash_pts := _ellipse_points(Vector2(0, 8), 38.0, 19.0, 24, rune_angle)
	for i in range(0, 24, 3):
		draw_circle(dash_pts[i], 2.0, Color(0.62, 0.95, 0.95, 0.75))
	# 一层楼阁
	_draw_box(-10.0, 46.0, 23.0, 36.0, Color(0.86, 0.82, 0.70), Color(0.84, 0.76, 0.60), Color(0.68, 0.60, 0.46))
	# 门窗与青色科技光带
	for side in [-1.0, 1.0]:
		for i in range(2):
			var wx: float = side * (16.0 + float(i) * 16.0)
			_poly([Vector2(wx - 5, -26), Vector2(wx + 5, -28.5), Vector2(wx + 5, -40), Vector2(wx - 5, -37.5)], Color(0.42, 0.86, 0.88, 0.95))
			draw_polyline(PackedVector2Array([Vector2(wx - 5, -26), Vector2(wx + 5, -28.5), Vector2(wx + 5, -40), Vector2(wx - 5, -37.5), Vector2(wx - 5, -26)]), Color(0.10, 0.38, 0.42), 1.2)
	# 一层飞檐（青蓝屋面 + 金边）
	_poly([Vector2(-64, -46), Vector2(-56, -54), Vector2(-30, -64), Vector2(0, -70), Vector2(30, -64), Vector2(56, -54), Vector2(64, -46), Vector2(34, -43), Vector2(0, -55), Vector2(-34, -43)], Color(0.16, 0.42, 0.46))
	_poly([Vector2(-64, -46), Vector2(-56, -54), Vector2(-30, -64), Vector2(0, -70), Vector2(30, -64), Vector2(56, -54), Vector2(64, -46), Vector2(58, -51), Vector2(30, -58), Vector2(0, -63), Vector2(-30, -58), Vector2(-58, -51)], Color(0.30, 0.64, 0.68))
	draw_polyline(PackedVector2Array([Vector2(-64, -46), Vector2(-56, -54), Vector2(-30, -64), Vector2(0, -70), Vector2(30, -64), Vector2(56, -54), Vector2(64, -46)]), Color(0.92, 0.80, 0.46), 2.0)
	# 二层阁楼
	_draw_box(-58.0, 30.0, 15.0, 26.0, Color(0.88, 0.84, 0.72), Color(0.80, 0.72, 0.56), Color(0.64, 0.56, 0.42))
	# 二层窗
	_poly([Vector2(-6, -70), Vector2(6, -73), Vector2(6, -82), Vector2(-6, -79)], Color(0.55, 0.95, 0.95, 0.95))
	# 二层屋顶
	_poly([Vector2(-46, -84), Vector2(-38, -91), Vector2(-18, -98), Vector2(0, -102), Vector2(18, -98), Vector2(38, -91), Vector2(46, -84), Vector2(24, -81), Vector2(0, -90), Vector2(-24, -81)], Color(0.14, 0.38, 0.42))
	_poly([Vector2(-46, -84), Vector2(-38, -91), Vector2(-18, -98), Vector2(0, -102), Vector2(18, -98), Vector2(38, -91), Vector2(46, -84), Vector2(40, -88), Vector2(18, -94), Vector2(0, -97), Vector2(-18, -94), Vector2(-40, -88)], Color(0.34, 0.68, 0.72))
	draw_polyline(PackedVector2Array([Vector2(-46, -84), Vector2(-38, -91), Vector2(-18, -98), Vector2(0, -102), Vector2(18, -98), Vector2(38, -91), Vector2(46, -84)]), Color(0.94, 0.82, 0.48), 1.8)
	# 屋脊金顶水晶
	var glow: float = 0.6 + 0.4 * sin(_time * 2.6)
	draw_circle(Vector2(0, -108), 12.0 + glow * 3.0, Color(0.45, 0.92, 0.95, 0.16))
	_poly([Vector2(0, -116), Vector2(5, -106), Vector2(0, -98), Vector2(-5, -106)], Color(0.48, 0.90, 0.94))
	# 浮空卷轴（两侧缓慢浮动/旋转）
	for side in [-1.0, 1.0]:
		var bob: float = sin(_time * 1.7 + side * 1.2) * 5.0
		var scroll_pos := Vector2(side * 62.0, -52.0 + bob)
		var tilt: float = sin(_time * 1.1 + side) * 0.18
		var half := Vector2(13.0, 6.0)
		var corners := [
			scroll_pos + Vector2(-half.x * cos(tilt), -half.y + half.x * sin(tilt) * side),
			scroll_pos + Vector2(half.x * cos(tilt), -half.y - half.x * sin(tilt) * side),
			scroll_pos + Vector2(half.x * cos(tilt), half.y - half.x * sin(tilt) * side),
			scroll_pos + Vector2(-half.x * cos(tilt), half.y + half.x * sin(tilt) * side),
		]
		_poly(corners, Color(0.93, 0.88, 0.74))
		_poly([corners[0], corners[1], (corners[1] + corners[2]) * 0.5 + Vector2(0, -2), (corners[0] + corners[3]) * 0.5 + Vector2(0, -2)], Color(0.82, 0.72, 0.52))
		_outline(corners, Color(0.48, 0.36, 0.20), 1.4)
		draw_circle(scroll_pos + Vector2(0, -1), 4.0, Color(0.95, 0.78, 0.36))
		draw_circle(scroll_pos + Vector2(0, 6.0 + bob * 0.2), 8.0, Color(0.5, 0.9, 0.95, 0.08))
		# 卷轴上的符文光点
		for k in range(3):
			draw_circle(scroll_pos + Vector2(-6.0 + float(k) * 6.0, -2.0), 1.6, Color(0.25, 0.72, 0.75, 0.85))
	# 两侧悬浮水晶
	for side in [-1.0, 1.0]:
		var bob2: float = sin(_time * 2.1 + side * 0.8) * 4.0
		var cp := Vector2(side * 42.0, -96.0 + bob2)
		_poly([cp + Vector2(0, -9), cp + Vector2(5, 0), cp + Vector2(0, 9), cp + Vector2(-5, 0)], Color(0.42, 0.86, 0.92))
		_poly([cp + Vector2(0, -9), cp + Vector2(2.5, 0), cp + Vector2(0, 9)], Color(0.78, 0.98, 1.0, 0.85))
		draw_circle(cp, 10.0, Color(0.5, 0.92, 0.95, 0.10))
	_draw_level_pips(36.0)
