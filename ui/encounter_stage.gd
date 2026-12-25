extends Control

signal finished(watch:bool)
var story: Dictionary
var _page := 0
var _portraits: Array[Control] = []
var _speaker: Label
var _line: Label
var _counter: Label
var _next: Button
var _back: Button
var _skip: Button
var _watch := false
var _rewrite:Button

func _box(ctrl:Control, x:int,y:int,w:int,h:int) -> void:
	add_child(ctrl)
	ctrl.position = Vector2(x,y)
	ctrl.size = Vector2(w,h)

func _label(pos:Vector2, width:int, height:int, px:int,tone:Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",tone)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = MOUSE_FILTER_IGNORE
	_box(l,int(pos.x),int(pos.y),width,height)
	return l

func _btn(title:String,x:int,cb:Callable) -> Button:
	var btn := Button.new()
	btn.text=title
	_box(btn,x,603,117,41)
	btn.pressed.connect(cb)
	UIMotion.bind_button(btn)
	return btn

func setup(w:WorldInstance,scene:Dictionary,watch:bool) -> void:
	name = "StoryStage"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_STOP
	story=scene.duplicate(true)
	_watch=watch
	var vista:=TextureRect.new()
	vista.texture=PixelTheme.texture("encounter.png")
	vista.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	vista.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_box(vista,0,0,1280,720)
	var shade:=ColorRect.new()
	shade.color=Color("07102338")
	_box(shade,0,0,1280,720)
	for i in 2:
		var person:=w.get_character(str(story.cast[i]))
		var portrait:=PortraitView.create_for_character(person,w,Vector2(252,294)) if person!=null else Control.new()
		_box(portrait,114 if i==0 else 914,127,252,294)
		_portraits.append(portrait)
		var plaque:=_label(Vector2(114 if i==0 else 914,411),252,36,17,PixelTheme.GOLD)
		plaque.text=story.names[i]
		plaque.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		plaque.add_theme_stylebox_override("normal",PixelTheme.card_box(6))
	var cap:=_label(Vector2(345,39),590,49,24,PixelTheme.GOLD)
	cap.add_theme_stylebox_override("normal",PixelTheme.panel_box())
	cap.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	cap.text="第 %d 天   ·   %s   /   %s" % [story.day,story.place,story.title]
	var panel:=Panel.new()
	panel.add_theme_stylebox_override("panel",PixelTheme.panel_box())
	_box(panel,84,462,1112,210)
	_speaker=_label(Vector2(119,480),700,32,21,PixelTheme.JADE)
	_line=_label(Vector2(119,516),1032,78,21,PixelTheme.PAPER)
	_line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_counter=_label(Vector2(120,606),240,36,15,Color("a8c7c4"))
	_back=_btn("上一句",665,_prev)
	_skip=_btn("跳过剧情" if watch else "收起",797,func():finished.emit(_watch))
	_next=_btn("下一句",929,advance)
	_next.name="NextLine"
	_btn_close()
	if get_parent().writer.available() and (watch or not scene.has("during")):
		_rewrite=_btn("本机续写",385,func(): _request(w))
		_rewrite.name="LocalWriter"
		_rewrite.size.x=240
		_rewrite.tooltip_text="调用本机 Gemma，根据性格与过往重写本幕对话。完成后释放模型，不改变战果。"
	_paint()
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(self, 0.0, 0.14)
		for i in range(_portraits.size()):
			UIMotion.pop_in(_portraits[i], 0.02 + float(i) * 0.03, 0.94, 0.16)

func _request(w:WorldInstance) -> void:
	if get_parent().writer.write_scene(self,w,story):
		_rewrite.disabled=true
		_rewrite.text="推演中 · 可继续阅读"
	else:
		_rewrite.text="暂不可用 · 再试"

func receive_scene(lines:Array) -> void:
	if lines.is_empty():
		_rewrite.text="沿用原对白 · 重试"
		_rewrite.disabled=false
		return
	story.lines=[story.lines[0]]+lines
	_page=1
	_rewrite.text="已续写 · 仅本次观看"
	_paint()

func _btn_close() -> void:
	var close := Button.new()
	close.text="返回"
	_box(close,1136,42,100,39)
	close.pressed.connect(func():finished.emit(false))

func _prev() -> void:
	_page=maxi(0,_page-1)
	_paint()

func _paint() -> void:
	var item:Array=story.lines[_page]
	var seat:=int(item[0])
	_speaker.text=story.names[seat] if seat>=0 else "旁白"
	_line.text=str(item[1])
	_line.visible_ratio=0.
	_back.disabled=_page==0
	_counter.text="第 %d 句   /   共 %d 句" % [_page+1,story.lines.size()]
	for i in 2:
		_portraits[i].modulate=Color.WHITE if seat<0 or seat==i else Color("818694")
	_next.text=("进入战斗" if _watch else "读完") if _page==story.lines.size()-1 else "下一句"
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		UIMotion.fade_in(_speaker, 0.0, 0.08)
		UIMotion.fade_in(_line, 0.0, 0.06)

func _process(dt:float) -> void:
	if _line!=null and _line.visible_ratio<1:
		_line.visible_ratio=minf(1.,_line.visible_ratio+dt*32/maxi(1,_line.text.length()))

func advance() -> void:
	if _line.visible_ratio<1.:
		_line.visible_ratio=1.
	elif _page+1<story.lines.size():
		_page+=1
		_paint()
	else:
		finished.emit(_watch)

func _input(event:InputEvent) -> void:
	if not is_visible_in_tree(): return
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		if event.keycode==KEY_ESCAPE:
			finished.emit(false)
		elif event.keycode in [KEY_SPACE,KEY_ENTER,KEY_RIGHT]:
			advance()
		elif event.keycode==KEY_LEFT:
			_prev()
