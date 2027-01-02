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
var _paper := TextureRect.new()
var _atlas_material := ShaderMaterial.new()

# 使用单独的绘图随机源，观察、移动或读档均不会推进世界的模拟随机数。
func _prepare_chart() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world.seed, world.world_id, world.template_id])
	var sources := ["atlas.png", "lakes.png", "canyon.png"]
	var first := rng.randi_range(0,2)
	var second := (first + rng.randi_range(1,2)) % 3
	_paper.texture = PixelTheme.texture(sources[first])
	_paper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paper.show_behind_parent = true
	_paper.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_atlas_material.shader = preload("res://resources/realm_atlas.gdshader")
	_atlas_material.set_shader_parameter("other", PixelTheme.texture(sources[second]))
	_atlas_material.set_shader_parameter("phase",Vector2(rng.randf_range(1,85),rng.randf_range(1,85)))
	_atlas_material.set_shader_parameter("flip",rng.randf()>0.5)
	_atlas_material.set_shader_parameter("season",Color.from_hsv(rng.randf(),0.22,1.0))
	_paper.material = _atlas_material
	if _paper.get_parent() == null:
		add_child(_paper)
		_paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func setup(value: WorldInstance, travel: Dictionary = {}, expanded := false) -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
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
	_prepare_chart()
	clip_contents = true
	_hero = world.focus_host()
	_motion = travel
	if _hero != null and not full:
		sync_travel()
		_avatar = PortraitView.create_for_character(_hero, world, Vector2(34,40))
		_avatar.size = Vector2(34,40)
		add_child(_avatar)
	queue_redraw()

func sync_travel() -> void:
	if _hero != null and not full:
		var key := str(world.seed) + "/" + world.world_id + "/" + _hero.character_id
		if _motion.get("key","") != key or _motion.get("to","") != _hero.location_id:
			var start: String = _motion.get("to","") if _motion.get("key","") == key else ""
			_motion.clear()
			_motion.merge({"key":key,"from":start,"to":_hero.location_id,"time":Time.get_ticks_msec()})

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
	_avatar.position = (origin.lerp(dest, smoothstep(0,1,t)) - Vector2(-17,55 + sin(t*PI)*10)).round()
	if t >= 1.0:
		set_process(false)

func _tri(a:Vector2,b:Vector2,c:Vector2,col:Color) -> void:
	draw_colored_polygon(PackedVector2Array([a,b,c]),col)

func _terrain(origin: Vector2i) -> void:
	var frame := Rect2(Vector2.ZERO, size)
	var count := Vector2(WorldInstance.ATLAS_SIZE)
	var span := count if full else Vector2(3,3)
	var start := Vector2.ZERO if full else Vector2(origin)
	_atlas_material.set_shader_parameter("window",Vector4(start.x/count.x,start.y/count.y,span.x/count.x,span.y/count.y))
	draw_rect(frame.grow(-1.5), Color("152833"), false, 3)
	draw_rect(frame.grow(-4), Color("edd093"), false, 1)
	if not full:
		var compass := Vector2(30,32)
		draw_circle(compass,19,Color("102833d9"))
		draw_arc(compass,17,0,TAU,32,PixelTheme.GOLD,1,true)
		_tri(compass+Vector2(0,-15),compass+Vector2(-5,4),compass+Vector2(5,4),PixelTheme.GOLD)
		_tri(compass+Vector2(0,14),compass+Vector2(-5,4),compass+Vector2(5,4),PixelTheme.JADE)

func _road(a: Vector2, b: Vector2, active: bool) -> void:
	var delta := b-a
	var bend := delta.orthogonal().normalized()*minf(delta.length()*0.09,16)
	var curve := PackedVector2Array()
	for i in 17:
		var t := i/16.0
		curve.append(a.lerp(b,t)+bend*sin(PI*t))
	draw_polyline(curve,Color("352922db"),6 if active else 4,true)
	for i in range(0,16,2):
		draw_line(curve[i],curve[i+1],PixelTheme.JADE if active else Color("ffdf99"),3 if active else 2,true)

static func landmark_texture(kind: String) -> Texture2D:
	var asset := kind if REGION_TYPE_LABELS.has(kind) else "village"
	return PixelTheme.texture("cel/map/map_%s.png" % asset)

func _landmark(p:Vector2, kind:String) -> void:
	var tex := landmark_texture(kind)
	var h := 44.0 if full else 65.0
	var w := minf(h*1.35,h*tex.get_width()/tex.get_height())
	var base := p + Vector2(0,16 if full else 23)
	draw_texture_rect(tex,Rect2(base-Vector2(w*0.5,h),Vector2(w,h)),false)

func _draw() -> void:
	if world == null:
		return
	var font := get_theme_default_font()
	_centers.clear()
	_region_rects.clear()
	var focus := WorldInstance.map_cell(world.get_region(_hero.location_id)) if _hero != null else Vector2i(4,2)
	var window := Vector2i(clampi(focus.x-1,0,6),clampi(focus.y-1,0,3))
	_terrain(window)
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
			p = (Vector2(cell)+Vector2(0.5,0.5)) * ((size-Vector2(0,20))/Vector2(WorldInstance.ATLAS_SIZE)) + Vector2(0,6)
		else:
			if not Rect2i(window,Vector2i(3,3)).has_point(cell):
				continue
			p = Vector2(90,73) + Vector2(cell-window) * (size-Vector2(180,150))*0.5
		# 同一地点在局部图和全图采用相同的相对偏移。
		var code := hash([world.seed, id])
		var variation := Vector2(float(code & 255)/255.0-0.5,float((code>>8)&255)/255.0-0.5)
		p += variation * (Vector2(10,4) if full else Vector2(22,10))
		if not seen:
			for to in r.connections:
				if world.seen_region(to):
					frontier[id] = p
			continue
		_centers[id] = p
	for id in _centers:
		for target in world.get_region(id).connections:
			var a: Vector2 = _centers[id]
			if _centers.has(target) and str(target)>str(id):
				var b: Vector2 = _centers[target]
				_road(a,b,id == selected_region_id or target == selected_region_id)
			elif frontier.has(target):
				draw_dashed_line(a,frontier[target],Color("432f25d9"),2.5,5)
	for p in frontier.values():
		draw_circle(p,15,Color("e4c792"))
		draw_circle(p,13,Color("3c3932"))
		draw_string(font,p+Vector2(-12,6),"?",HORIZONTAL_ALIGNMENT_CENTER,24,16,PixelTheme.PAPER)
	for id in _centers:
		var p: Vector2 = _centers[id]
		var r := world.get_region(id)
		var here: bool = _hero != null and id == _hero.location_id
		var highlight: bool = id == _hover_region_id or id == selected_region_id
		var tone := PixelTheme.GOLD if here else (Color("83ffea") if highlight else PixelTheme.PAPER)
		var radius := 18 if full else 24
		draw_set_transform(p+Vector2(0,9),0,Vector2(1.5,0.5))
		draw_circle(Vector2.ZERO,radius+3,Color("10231f99"))
		if here or highlight:
			draw_circle(Vector2.ZERO,radius+6,Color(tone,0.32))
			draw_arc(Vector2.ZERO,radius+4,0,TAU,48,tone,3,true)
		draw_set_transform(Vector2.ZERO)
		_landmark(p,str(r.type))
		var title := str(r.name)
		var span := minf(104, maxf(70,font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+18))
		var plaque := Rect2(p+Vector2(-span*0.5,14 if full else 20),Vector2(span,20))
		draw_rect(plaque,Color("624021") if here else Color("102932"))
		draw_rect(plaque,tone,false,1)
		draw_string(font,plaque.position+Vector2(2,15),title,HORIZONTAL_ALIGNMENT_CENTER,span-4,13,tone)
		var reach := 29 if full else 43
		_region_rects[id] = Rect2(p-Vector2(radius+10,reach),Vector2((radius+10)*2,reach+16)).merge(plaque)
		if here and full:
			draw_circle(plaque.position+Vector2(6,10),3,PixelTheme.GOLD)
	if not full:
		draw_rect(Rect2(3,size.y-27,size.x-6,24),Color("132830"))
		draw_string(font,Vector2(13,size.y-10),"附近山河    ·    已到访 %d 处    ·    金色为宿主    ·    右上角展开全图" % known,HORIZONTAL_ALIGNMENT_LEFT,-1,12,PixelTheme.PAPER)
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
			tooltip_text = ""
			if hovered != "":
				var place := world.get_region(hovered)
				tooltip_text = "%s  ·  %s" % [place.name,REGION_TYPE_LABELS.get(place.type,"山野")]
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hovered != "" else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var clicked: String = _hit_test(event.position)
			if clicked != "":
				select_region(clicked)
				region_clicked.emit(clicked)
				accept_event()
