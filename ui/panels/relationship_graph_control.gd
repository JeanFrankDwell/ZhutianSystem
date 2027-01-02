class_name RelationshipGraphControl
extends Control
## 人物关系图（自绘）：以当前人物为中心展示有方向关系、标签、好感/敌意强度与人物状态。

var world: WorldInstance = null
var focus_id: String = ""

func setup(world_instance: WorldInstance, focus_character_id: String) -> void:
	world = world_instance
	focus_id = focus_character_id
	queue_redraw()

func _draw() -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.045, 0.07, 0.14, 0.92)
	bg.border_color = Color(0.80, 0.64, 0.33, 0.55)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(PixelTheme.RADIUS_MEDIUM)
	bg.anti_aliasing = true
	draw_style_box(bg, Rect2(Vector2.ZERO, size))
	var font: Font = get_theme_default_font()
	if world == null or font == null:
		return
	var focus: CharacterInstance = world.get_character(focus_id)
	draw_string(font, Vector2(14, 22), "人物关系网络 · %s（%s）" % [world.name, focus.name if focus != null else "—"], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.96, 0.82, 0.46))
	var nodes: Array[CharacterInstance] = []
	if focus != null:
		nodes.append(focus)
		var people := world.known_people()
		var ids: Array = focus.relations.keys()
		ids.sort_custom(func(a, b):
			var ra: Dictionary = focus.relations[a]
			var rb: Dictionary = focus.relations[b]
			var sa: int = int(ra.get("familiarity", 0)) + int(ra.get("affection", 0)) + int(ra.get("hostility", 0))
			var sb: int = int(rb.get("familiarity", 0)) + int(rb.get("affection", 0)) + int(rb.get("hostility", 0))
			if sa == sb:
				return str(a) < str(b)
			return sa > sb
		)
		for tid in ids:
			if nodes.size() >= 7:
				break
			var c: CharacterInstance = world.get_character(str(tid))
			if c in people:
				nodes.append(c)
	if nodes.is_empty():
		draw_string(font, Vector2(14, 52), "暂无人物数据", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.78, 0.82, 0.86))
		return
	# 布局：中心 + 环绕
	var center := Vector2(size.x * 0.5, size.y * 0.56)
	var radius: float = maxf(82.0, minf(size.x * 0.34, size.y * 0.43))
	var positions: Dictionary = {}
	for i in range(nodes.size()):
		var c: CharacterInstance = nodes[i]
		if i == 0:
			positions[c.character_id] = center
		else:
			var angle: float = -PI / 2.0 + TAU * float(i - 1) / float(maxi(1, nodes.size() - 1))
			positions[c.character_id] = center + Vector2(cos(angle) * radius * 1.28, sin(angle) * radius * 0.80)
	# 连线：优先只画中心人物到相识者的关系；非中心之间的弱关系不画，避免画面拥挤。
	for i in range(nodes.size()):
		for j in range(i + 1, nodes.size()):
			var a: CharacterInstance = nodes[i]
			var b: CharacterInstance = nodes[j]
			var a_is_focus: bool = a.character_id == focus_id
			var b_is_focus: bool = b.character_id == focus_id
			var rec: Dictionary = RelationshipManager.get_record(world, a.character_id, b.character_id)
			if rec.is_empty() and b_is_focus:
				rec = RelationshipManager.get_record(world, b.character_id, a.character_id)
			if rec.is_empty():
				continue
			var affinity: int = int(rec.get("affection", 0))
			var hostility: int = int(rec.get("hostility", 0))
			var strong: bool = hostility >= 25 or affinity >= 25
			if not a_is_focus and not b_is_focus and not strong:
				continue
			var col: Color = Color(0.86, 0.40, 0.38, 0.80) if hostility >= 25 else (Color(0.38, 0.82, 0.56, 0.82) if affinity >= 20 else Color(0.48, 0.62, 0.78, 0.58))
			var pa: Vector2 = positions[a.character_id]
			var pb: Vector2 = positions[b.character_id]
			draw_line(pa, pb, col, 2.0 if strong else 1.0, true)
			if a_is_focus or b_is_focus:
				var mid: Vector2 = (pa + pb) * 0.5
				var relation_record: Dictionary = RelationshipManager.get_record(world, focus_id, (b if a_is_focus else a).character_id)
				var tags = relation_record.get("relationship_tags", [])
				var tags_text: String = "、".join(tags.slice(0, 1)) if typeof(tags) == TYPE_ARRAY and tags.size() > 0 else ""
				if tags_text != "":
					draw_string(font, mid + Vector2(-20, -4), tags_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.92, 0.90, 0.78, 0.92))
	# 节点
	for c in nodes:
		var p: Vector2 = positions[c.character_id]
		var is_focus: bool = c.character_id == focus_id
		var node_radius: float = 21.0 if is_focus else 16.0
		var fill: Color = Color(0.16, 0.20, 0.34) if c.alive else Color(0.22, 0.20, 0.24)
		if c.system_id != "":
			fill = Color(0.36, 0.30, 0.14)
		elif world.candidate_host_ids.has(c.character_id):
			fill = Color(0.14, 0.30, 0.36)
		draw_circle(p, node_radius + (3.0 if is_focus else 0.0), Color(0.96, 0.82, 0.46, 0.95) if is_focus else Color(0.55, 0.72, 0.85, 0.8))
		draw_circle(p, node_radius, fill)
		draw_string(font, p + Vector2(-node_radius, 4.0), c.name.substr(0, 2), HORIZONTAL_ALIGNMENT_CENTER, node_radius * 2.0, 11, Color(0.98, 0.95, 0.85))
		draw_string(font, p + Vector2(-38, node_radius + 16.0), c.name.substr(0, 5), HORIZONTAL_ALIGNMENT_CENTER, 76.0, 10, Color(0.88, 0.90, 0.86))
		if c.system_id != "":
			draw_string(font, p + Vector2(-30, -node_radius - 6.0), "宿主", HORIZONTAL_ALIGNMENT_CENTER, 60.0, 10, Color(1.0, 0.86, 0.50))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		queue_redraw()
