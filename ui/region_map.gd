class_name RegionMapControl
extends Control

signal expand_requested
var full := false
signal region_clicked(region_id: String)
const REGION_TYPE_LABELS := {"sect":"宗门", "town":"城镇", "village":"村落", "cultivation_area":"灵脉", "secret_realm":"秘境"}
var world: WorldInstance
var selected_region_id := ""
var _hover_region_id := ""
var _region_rects := {}
var _centers := {}
var _motion := {}
var _avatar: Control
var _hero: CharacterInstance

func setup(value: WorldInstance, travel: Dictionary = {}, expanded := false) -> void:
	full = expanded
	if not full:
		var zoom := Button.new()
		zoom.name = "ExpandMap"
		zoom.tooltip_text = "查看山河全图"
		zoom.custom_minimum_size = Vector2(42,40)
		zoom.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		zoom.offset_left = -50
		zoom.offset_right = -8
		zoom.offset_top = 8
		zoom.offset_bottom = 48
		zoom.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		zoom.pressed.connect(func(): expand_requested.emit())
		zoom.draw.connect(func():
			zoom.draw_arc(Vector2(18,16),8,0,TAU,24,PixelTheme.GOLD,2.5,true)
			zoom.draw_line(Vector2(24,22),Vector2(32,30),PixelTheme.GOLD,3,true)
			zoom.draw_line(Vector2(14,16),Vector2(22,16),PixelTheme.PAPER,2)
			zoom.draw_line(Vector2(18,12),Vector2(18,20),PixelTheme.PAPER,2))
		add_child(zoom)
	world = value
	clip_contents = true
	_hero = world.focus_host()
	_motion = travel
	if _hero != null and not full:
		var key := str(world.seed) + "/" + world.world_id + "/" + _hero.character_id
		if _motion.get("key","") != key or _motion.get("to","") != _hero.location_id:
			var start: String = _motion.get("to","") if _motion.get("key","") == key else ""
			_motion.clear()
			_motion.merge({"key":key,"from":start,"to":_hero.location_id,"time":Time.get_ticks_msec()})
		_avatar = PortraitView.create_for_character(_hero, world, Vector2(34,40))
		_avatar.size = Vector2(34,40)
		add_child(_avatar)
	queue_redraw()

func select_region(id: String) -> void:
	if world.seen_region(id):
		selected_region_id = id
		queue_redraw()

func _process(_dt:float) -> void:
	if full or _hero == null or not _centers.has(_motion.get("to","")):
		return
	var dest: Vector2 = _centers[_motion.to]
	var origin: Vector2 = _centers.get(_motion.from,dest)
	var t := clampf((Time.get_ticks_msec() - int(_motion.time)) / 780.0, 0.0, 1.0)
	_avatar.position = (origin.lerp(dest, smoothstep(0,1,t)) - Vector2(17,58 + sin(t*PI)*10)).round()
	if t >= 1.0:
		set_process(false)

func _tri(a:Vector2,b:Vector2,c:Vector2,col:Color) -> void:
	draw_colored_polygon(PackedVector2Array([a,b,c]),col)

func _terrain() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world.seed
	var dry := world.template_id == "chiyuan_world"
	var earth := Color("624446") if dry else Color("244f4e")
	var shadow := Color("342635") if dry else Color("142c3d")
	var light := Color("b17858") if dry else Color("60947a")
	draw_rect(Rect2(Vector2.ZERO,size),earth)
	for i in 160:
		var p := Vector2(rng.randf()*size.x,rng.randf()*size.y)
		draw_circle(p,rng.randf_range(9,65),Color(light,0.04))
	var river := PackedVector2Array()
	for y in range(-12,int(size.y)+18,4):
		river.append(Vector2(size.x*0.49 + sin(y*0.028+world.seed%7)*32 + sin(y*0.062)*8,y))
	for stroke in [[26,Color(light,0.6)],[19,Color("15394c")],[14,Color("33788b")],[3,Color("5fa9a5")]]:
		draw_polyline(river,stroke[1],stroke[0],true)
	for i in 95:
		var p := Vector2(rng.randf()*size.x,rng.randf()*size.y)
		if absf(p.x-size.x*0.49)<58:
			continue
		if i < 35:
			var h := rng.randf_range(19,58)
			var apex := p - Vector2(0,h)
			_tri(p-Vector2(h*0.77,0),apex,p+Vector2(h*0.85,0),shadow)
			_tri(p-Vector2(h*0.77,0),apex,p-Vector2(h*0.19,h*0.13),earth.lightened(0.18))
			_tri(apex,apex+Vector2(-h*0.24,h*0.31),apex+Vector2(h*0.18,h*0.21),Color("afc9bd"))
		else:
			for j in 5:
				var q := p + Vector2(rng.randf_range(-20,20),rng.randf_range(-8,8))
				_tri(q+Vector2(-5,3),q+Vector2(0,-12),q+Vector2(5,3),shadow)
				_tri(q+Vector2(-4,-4),q+Vector2(0,-16),q+Vector2(4,-4),light.darkened(0.25))
	for i in 26:
		var p := Vector2(rng.randf()*size.x,rng.randf()*size.y)
		draw_line(p,p+Vector2(rng.randf_range(10,80),0),Color("ffffff28"),1.0)
	draw_rect(Rect2(Vector2.ZERO,size),Color(0.03,0.06,0.13,0.21))
	draw_rect(Rect2(Vector2.ZERO,size),PixelTheme.GOLD_DIM,false,3)

func _landmark(p:Vector2, kind:String) -> void:
	if kind in ["cultivation_area","secret_realm"]:
		var glow := Color("cd9afd") if kind == "secret_realm" else Color("93ffe3")
		for i in 3:
			draw_circle(p,19-i*4,Color(glow,0.19))
		draw_arc(p,14,0,TAU,32,glow,2.0,true)
		_tri(p+Vector2(0,-12),p+Vector2(-6,2),p+Vector2(6,2),glow)
		_tri(p+Vector2(0,11),p+Vector2(-6,2),p+Vector2(6,2),glow.darkened(0.3))
		return
	var n := 3 if kind == "town" else 1
	for j in n:
		var v := p + Vector2((j-1)*17 if n==3 else 0, 5 if j!=1 else -1)
		for i in (3 if kind == "sect" else 1):
			var b := v-Vector2(0,i*8)
			draw_rect(Rect2(b-Vector2(9,9),Vector2(18,14)),Color("d5ac73"))
			draw_rect(Rect2(b-Vector2(3,4),Vector2(6,9)),Color("512e36"))
			_tri(b-Vector2(14,8),b-Vector2(0,18),b+Vector2(14,-8),Color("a44934"))
			draw_line(b-Vector2(14,8),b+Vector2(14,-8),Color("ffd585"),2)

func _draw() -> void:
	if world == null:
		return
	_terrain()
	var font := get_theme_default_font()
	_centers.clear()
	_region_rects.clear()
	var focus := WorldInstance.map_cell(world.get_region(_hero.location_id)) if _hero != null else Vector2i(4,2)
	var window := Vector2i(clampi(focus.x-1,0,6),clampi(focus.y-1,0,3))
	var known := 0
	var frontier := {}
	for r in world.regions:
		var id := str(r.region_id)
		var cell := WorldInstance.map_cell(r)
		var seen := world.seen_region(id)
		if seen:
			known += 1
		var p: Vector2
		if full:
			p = (Vector2(cell)+Vector2(0.5,0.43)) * ((size-Vector2(0,6))/Vector2(WorldInstance.ATLAS_SIZE))
		else:
			if not Rect2i(window,Vector2i(3,3)).has_point(cell):
				continue
			p = Vector2(78,76) + Vector2(cell-window) * (size-Vector2(156,151))*0.5
		if not seen:
			for to in r.connections:
				if world.seen_region(to):
					frontier[id] = p
			continue
		_centers[id] = p
		_region_rects[id] = Rect2(p-Vector2(53,26),Vector2(106,59))
	for id in _centers:
		for target in world.get_region(id).connections:
			var a: Vector2 = _centers[id]
			if _centers.has(target) and str(target)>str(id):
				var b: Vector2 = _centers[target]
				draw_line(a,b,Color("533a31"),6.0,true)
				draw_dashed_line(a,b,Color("f9d899"),3,7)
			elif frontier.has(target):
				draw_dashed_line(a,frontier[target],Color("bccec295"),2,5)
	for p in frontier.values():
		draw_circle(p,14,Color("142535"))
		draw_string(font,p+Vector2(-12,6),"?",HORIZONTAL_ALIGNMENT_CENTER,24,16,PixelTheme.PAPER)
	for id in _centers:
		var p: Vector2 = _centers[id]
		var r := world.get_region(id)
		var here: bool = _hero != null and id == _hero.location_id
		var highlight: bool = id == _hover_region_id or id == selected_region_id
		var tone := PixelTheme.GOLD if here else (Color("83ffea") if highlight else PixelTheme.PAPER)
		var radius := 18 if full else 24
		if here:
			draw_circle(p,radius+7,Color("ffce6344"))
		draw_circle(p,radius,Color("172834"))
		draw_arc(p,radius,0,TAU,36,tone,3 if here or highlight else 1,true)
		draw_set_transform(p,0,Vector2.ONE*(0.72 if full else 0.94))
		_landmark(Vector2.ZERO,str(r.type))
		draw_set_transform(Vector2.ZERO)
		draw_rect(Rect2(p+Vector2(-50,13),Vector2(100,21)),Color("101d2b"))
		draw_string(font,p+Vector2(-49,29),("◆ " if here and full else "")+str(r.name),HORIZONTAL_ALIGNMENT_CENTER,98,13,tone)
	if not full:
		draw_rect(Rect2(3,size.y-27,size.x-6,24),Color("132830"))
		draw_string(font,Vector2(13,size.y-10),"附近山河    ·    已到访 %d 处    ·    点右上角查看全图" % known,HORIZONTAL_ALIGNMENT_LEFT,-1,12,PixelTheme.PAPER)
	if _hero == null:
		draw_string_outline(font,Vector2(0,size.y*0.5),"尚未结缘，山河未明",HORIZONTAL_ALIGNMENT_CENTER,size.x,20,6,Color("132830"))
		draw_string(font,Vector2(0,size.y*0.5),"尚未结缘，山河未明",HORIZONTAL_ALIGNMENT_CENTER,size.x,20,PixelTheme.GOLD)
	elif not full:
		set_process(true)
		_process(0)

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
