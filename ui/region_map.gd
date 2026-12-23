class_name RegionMapControl
extends Control
## 世界观察面板内的交互式区域地图（纯 Control 自绘，不依赖主世界等距地图）。
## 显示区域节点与连接、区域类型、人物数量、宿主标记与候选宿主；点击区域发出 region_clicked。

signal region_clicked(region_id: String)

const REGION_TYPE_LABELS := {
	"sect": "宗门",
	"town": "城镇",
	"village": "村落",
	"cultivation_area": "修炼区域",
	"secret_realm": "秘境",
}
const REGION_TYPE_COLORS := {
	"sect": Color(0.30, 0.26, 0.52),
	"town": Color(0.46, 0.34, 0.20),
	"village": Color(0.22, 0.40, 0.27),
	"cultivation_area": Color(0.14, 0.40, 0.44),
	"secret_realm": Color(0.36, 0.20, 0.46),
}
const REGION_BOX_SIZE := Vector2(140.0, 90.0)

var world: WorldInstance = null
var selected_region_id: String = ""
var _hover_region_id: String = ""
var _region_rects: Dictionary = {}   # region_id -> Rect2

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	clip_contents = false

func setup(world_instance: WorldInstance) -> void:
	world = world_instance
	if world != null and selected_region_id != "" and world.get_region(selected_region_id).is_empty():
		selected_region_id = ""
	_hover_region_id = ""
	queue_redraw()

func select_region(region_id: String) -> void:
	selected_region_id = region_id
	queue_redraw()

func _draw() -> void:
	_region_rects.clear()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.045, 0.07, 0.14, 0.92)
	bg.border_color = Color(0.80, 0.64, 0.33, 0.55)
	bg.set_border_width_all(3)
	bg.set_corner_radius_all(0)
	draw_style_box(bg, Rect2(Vector2.ZERO, size))
	if world == null:
		return
	var font: Font = get_theme_default_font()
	if font == null:
		return
	# 背景星点（固定位置，不依赖 rng）
	for i in range(26):
		var px: float = fmod(float(i * 137 + 29), maxf(1.0, size.x))
		var py: float = fmod(float(i * 79 + 17), maxf(1.0, size.y))
		draw_rect(Rect2(Vector2(floorf(px), floorf(py)), Vector2(2, 2)), Color(0.75, 0.88, 1.0, 0.30))
	draw_string(font, Vector2(12.0, 20.0), "%s · 区域星图" % world.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.96, 0.82, 0.46, 0.92))
	draw_string(font, Vector2(12.0, size.y - 10.0), "点击区域查看详情", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.62, 0.70, 0.78, 0.85))
	# 圣天眼地图标记（污染区域/裂隙/封印/被侵蚀强者）；未解锁时 IntelManager 返回空数组
	var marker_map: Dictionary = {}
	var markers: Array = IntelManager.get_map_markers(world)
	for m in markers:
		if typeof(m) == TYPE_DICTIONARY:
			var mrid: String = str(m.get("region_id", ""))
			if mrid != "":
				if not marker_map.has(mrid):
					marker_map[mrid] = []
				(marker_map[mrid] as Array).append(m)
	if not markers.is_empty():
		draw_string(font, Vector2(size.x - 330.0, 20.0), "图例：污=污染区域 裂=裂隙 封=封印 魔=侵蚀强者", HORIZONTAL_ALIGNMENT_RIGHT, 318.0, 10, Color(0.88, 0.76, 0.94, 0.92))

	# 计算位置映射（基于区域内坐标的包围盒）
	var min_x: float = INF
	var max_x: float = -INF
	var min_y: float = INF
	var max_y: float = -INF
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var pos: Dictionary = region.get("position", {}) if typeof(region.get("position", {})) == TYPE_DICTIONARY else {}
		var rx: float = float(pos.get("x", 0))
		var ry: float = float(pos.get("y", 0))
		min_x = minf(min_x, rx)
		max_x = maxf(max_x, rx)
		min_y = minf(min_y, ry)
		max_y = maxf(max_y, ry)
	if min_x == INF:
		return
	var span_x: float = maxf(1.0, max_x - min_x)
	var span_y: float = maxf(1.0, max_y - min_y)
	var inner := Rect2(90.0, 80.0, maxf(20.0, size.x - 180.0), maxf(20.0, size.y - 160.0))
	var centers: Dictionary = {}
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid: String = str(region.get("region_id", ""))
		var pos: Dictionary = region.get("position", {}) if typeof(region.get("position", {})) == TYPE_DICTIONARY else {}
		var rx: float = float(pos.get("x", 0))
		var ry: float = float(pos.get("y", 0))
		var nx: float = (rx - min_x) / span_x if span_x > 0.0001 else 0.5
		var ny: float = (ry - min_y) / span_y if span_y > 0.0001 else 0.5
		var center := Vector2(inner.position.x + nx * inner.size.x, inner.position.y + ny * inner.size.y)
		centers[rid] = center
		_region_rects[rid] = Rect2(center - REGION_BOX_SIZE * 0.5, REGION_BOX_SIZE)

	# 连接线（双向去重）
	var drawn_links: Dictionary = {}
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid: String = str(region.get("region_id", ""))
		if not centers.has(rid):
			continue
		var conns = region.get("connections", [])
		if typeof(conns) != TYPE_ARRAY:
			continue
		for target_raw in conns:
			var tid: String = str(target_raw)
			if not centers.has(tid) or tid == rid:
				continue
			var key: String = rid + "|" + tid if rid < tid else tid + "|" + rid
			if drawn_links.has(key):
				continue
			drawn_links[key] = true
			draw_line(centers[rid], centers[tid], Color(0.62, 0.78, 0.86, 0.60), 3.0, false)

	# 区域节点
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid: String = str(region.get("region_id", ""))
		if not _region_rects.has(rid):
			continue
		var rect: Rect2 = _region_rects[rid]
		var rtype: String = str(region.get("type", region.get("region_type", "")))
		var base_color: Color = REGION_TYPE_COLORS.get(rtype, Color(0.24, 0.30, 0.46))
		if rid == selected_region_id:
			draw_style_box(_box(Color(0.96, 0.82, 0.46, 0.28), Color(0.98, 0.86, 0.48, 0.9), 2, 10), rect.grow(4.0))
		elif rid == _hover_region_id:
			draw_style_box(_box(Color(0.55, 0.85, 0.95, 0.20), Color(0.65, 0.90, 1.0, 0.8), 1, 10), rect.grow(3.0))
		var border_color: Color = Color(0.96, 0.82, 0.46, 0.95) if rid == selected_region_id else Color(0.55, 0.72, 0.85, 0.65)
		draw_style_box(_box(base_color, border_color, 2 if rid == selected_region_id else 1, 6), rect)
		# 名称
		draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 23.0), str(region.get("name", rid)), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 15, Color(0.98, 0.94, 0.82))
		# 类型
		draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 40.0), str(REGION_TYPE_LABELS.get(rtype, rtype)), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 11, Color(0.78, 0.86, 0.88, 0.9))
		# 在场人物统计与标记
		var total_chars: int = 0
		var host_count: int = 0
		var candidate_count: int = 0
		for c in world.characters:
			if not (c is CharacterInstance) or c.location_id != rid:
				continue
			total_chars += 1
			if c.system_id != "":
				host_count += 1
			elif world.candidate_host_ids.has(c.character_id) and c.alive:
				candidate_count += 1
		var footer: String = "人物 %d" % total_chars
		if host_count > 0:
			footer += " · 宿主 %d" % host_count
		draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 68.0), footer, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 10, Color(0.72, 0.90, 0.82, 0.92))
		# 势力归属
		var owner_text: String = "掌控：无主"
		for fid in world.faction_states.keys():
			var fs = world.faction_states[fid]
			if typeof(fs) == TYPE_DICTIONARY and typeof(fs.get("controlled_regions", [])) == TYPE_ARRAY and (fs.get("controlled_regions", []) as Array).has(rid):
				owner_text = "掌控：" + world.get_faction_name(str(fid))
				break
		draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 83.0), owner_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 10, Color(0.88, 0.82, 0.62, 0.92))
		# 污染/裂隙/封印/侵蚀强者标记
		var mlist: Array = marker_map.get(rid, [])
		var badge_i: int = 0
		for m in mlist:
			var mt: String = str(m.get("type", ""))
			if mt == "polluted_region":
				draw_style_box(_box(Color(0.24, 0.04, 0.26, 0.24), Color(0.86, 0.36, 0.82, 0.95), 2, 8), rect.grow(2.0))
			var badge_text: String = ""
			var badge_col: Color = Color(0.70, 0.42, 0.86)
			match mt:
				"polluted_region": badge_text = "污"; badge_col = Color(0.74, 0.34, 0.82)
				"rift": badge_text = "裂"; badge_col = Color(0.56, 0.16, 0.72)
				"sealed": badge_text = "封"; badge_col = Color(0.24, 0.62, 0.78)
				"corrupted_strong", "strong": badge_text = "魔"; badge_col = Color(0.84, 0.22, 0.28)
				_: badge_text = "源"; badge_col = Color(0.66, 0.36, 0.72)
			if badge_text == "":
				continue
			var bc: Vector2 = Vector2(rect.position.x + rect.size.x - 14.0 - float(badge_i % 3) * 15.0, rect.position.y + 10.0 + float(badge_i / 3) * 14.0)
			draw_circle(bc, 7.0, badge_col)
			draw_string(font, Vector2(bc.x - 6.0, bc.y + 4.0), badge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1))
			badge_i += 1
		# 重大事件标记
		var major_count: int = 0
		for ev in world.event_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("location_id", "")) == rid and int(MemoryManager._importance_for(str(ev.get("event_type", "")))) >= 70:
				major_count += 1
		if major_count > 0:
			draw_string(font, Vector2(rect.position.x + 5.0, rect.position.y + 16.0), "★%d" % major_count, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.86, 0.46, 0.96))
		# 在场人物小圆点（最多 6 个；宿主金色、候选青色、普通人物灰蓝）
		var dot_i: int = 0
		for c in world.characters:
			if not (c is CharacterInstance) or c.location_id != rid or not c.alive:
				continue
			if dot_i >= 6:
				break
			var dot_pos: Vector2 = Vector2(rect.position.x + rect.size.x * 0.5 - float(mini(_alive_count_at(rid), 6) - 1) * 5.0 + float(dot_i) * 10.0, rect.position.y + 53.0)
			var dot_col: Color = Color(1.0, 0.82, 0.36) if c.system_id != "" else (Color(0.48, 0.86, 0.96) if world.candidate_host_ids.has(c.character_id) else Color(0.72, 0.78, 0.86))
			draw_circle(dot_pos, 3.6, dot_col)
			dot_i += 1
		if host_count > 0:
			var marker: Vector2 = rect.position + Vector2(rect.size.x - 10.0, 10.0)
			draw_circle(marker, 5.5, Color(1.0, 0.82, 0.36))
			draw_circle(marker, 2.5, Color(0.35, 0.22, 0.05))
		elif candidate_count > 0:
			var marker2: Vector2 = rect.position + Vector2(rect.size.x - 10.0, 10.0)
			draw_circle(marker2, 4.0, Color(0.50, 0.85, 0.95))

func _alive_count_at(rid: String) -> int:
	var n: int = 0
	for c in world.characters:
		if c is CharacterInstance and c.location_id == rid and c.alive:
			n += 1
	return n

func _box(bg: Color, border: Color, border_width: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(0)
	box.anti_aliasing = false
	box.shadow_color = Color(0, 0, 0, 0.45)
	box.shadow_size = 0
	box.shadow_offset = Vector2(3, 3)
	return box

func _hit_test(point: Vector2) -> String:
	for rid in _region_rects:
		if (_region_rects[rid] as Rect2).has_point(point):
			return str(rid)
	return ""

func _gui_input(event: InputEvent) -> void:
	if world == null:
		return
	if event is InputEventMouseMotion:
		var hovered: String = _hit_test(event.position)
		if hovered != _hover_region_id:
			_hover_region_id = hovered
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hovered != "" else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var clicked: String = _hit_test(event.position)
			if clicked != "":
				select_region(clicked)
				region_clicked.emit(clicked)
				accept_event()
