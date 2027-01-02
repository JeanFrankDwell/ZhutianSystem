extends Control
## 战斗前后的固定剧情演出；阅读控制与永久对白由 ui/encounter_stage.tscn 持有。

signal finished(watch: bool)

var story: Dictionary = {}
var _page: int = 0
var _portraits: Array[Control] = []
var _watch: bool = false
var _world: WorldInstance
var _finishing: bool = false

@onready var _vista: TextureRect = %Vista
@onready var _left_slot: Control = %PortraitLeftSlot
@onready var _right_slot: Control = %PortraitRightSlot
@onready var _left_plaque: Label = %PlaqueLeft
@onready var _right_plaque: Label = %PlaqueRight
@onready var _caption: Label = %Caption
@onready var _dialogue_panel: Panel = %DialoguePanel
@onready var _speaker: Label = %SpeakerLabel
@onready var _line: Label = %LineLabel
@onready var _counter: Label = %CounterLabel
@onready var _next: Button = %NextButton
@onready var _back: Button = %PreviousButton
@onready var _skip: Button = %SkipButton
@onready var _return: Button = %ReturnButton
@onready var _rewrite: Button = %RewriteButton

func _ready() -> void:
	_vista.texture = PixelTheme.texture("encounter.png")
	_dialogue_panel.add_theme_stylebox_override("panel", PixelTheme.panel_box())
	_caption.add_theme_stylebox_override("normal", PixelTheme.panel_box())
	_left_plaque.add_theme_stylebox_override("normal", PixelTheme.card_box(6))
	_right_plaque.add_theme_stylebox_override("normal", PixelTheme.card_box(6))
	for button in [_back, _skip, _next, _return, _rewrite]:
		UIMotion.bind_button(button)
	_back.pressed.connect(_prev)
	_skip.pressed.connect(func() -> void: _finish(_watch))
	_next.pressed.connect(advance)
	_return.pressed.connect(func() -> void: _finish(false))
	_rewrite.pressed.connect(_request_rewrite)

func setup(w: WorldInstance, scene: Dictionary, watch: bool) -> void:
	_world = w
	story = scene.duplicate(true)
	_watch = watch
	var vista_name := str(story.get("image", ""))
	if vista_name == "":
		vista_name = "encounter.png"
	var vista_tex: Texture2D = PixelTheme.texture(vista_name)
	if vista_tex != null:
		_vista.texture = vista_tex
	_page = 0
	for slot in [_left_slot, _right_slot]:
		for child in slot.get_children():
			slot.remove_child(child)
			child.queue_free()
	_portraits.clear()
	var cast_ids: Array = story.get("cast", []) if typeof(story.get("cast", [])) == TYPE_ARRAY else []
	var names: Array = story.get("names", []) if typeof(story.get("names", [])) == TYPE_ARRAY else []
	for index in range(2):
		var character_id: String = str(cast_ids[index]) if index < cast_ids.size() else ""
		var person: CharacterInstance = w.get_character(character_id) if w != null and character_id != "" else null
		var portrait: Control = PortraitView.create_for_character(person, w, Vector2(252, 294)) if person != null else Control.new()
		var slot: Control = _left_slot if index == 0 else _right_slot
		slot.add_child(portrait)
		portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_portraits.append(portrait)
	var plaque_names: Array = [_left_plaque, _right_plaque]
	for index in range(2):
		(plaque_names[index] as Label).text = str(names[index]) if index < names.size() else ""
	_caption.text = "第 %d 天   ·   %s   /   %s" % [
		int(story.get("day", 0)), str(story.get("place", "")), str(story.get("title", "")),
	]
	_skip.text = "跳过剧情" if _watch else "收起"
	var parent_node: Node = get_parent()
	var writer: Variant = parent_node.get("writer") if parent_node != null else null
	_rewrite.visible = writer != null and bool(writer.available()) and (_watch or not story.has("during"))
	if _rewrite.visible:
		_rewrite.disabled = false
		_rewrite.text = "本机续写"
		_rewrite.tooltip_text = "调用本机 Gemma，根据性格与过往重写本幕对话。完成后释放模型，不改变战果。"
	_paint()
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(self, 0.0, 0.14)
		for index in range(_portraits.size()):
			UIMotion.pop_in(_portraits[index], 0.02 + float(index) * 0.03, 0.94, 0.16)

func _request_rewrite() -> void:
	if _world == null:
		return
	var parent_node: Node = get_parent()
	var writer: Variant = parent_node.get("writer") if parent_node != null else null
	if writer != null and bool(writer.write_scene(self, _world, story)):
		_rewrite.disabled = true
		_rewrite.text = "推演中 · 可继续阅读"
	else:
		_rewrite.text = "暂不可用 · 再试"

func receive_scene(lines: Array) -> void:
	if lines.is_empty():
		_rewrite.text = "沿用原对白 · 重试"
		_rewrite.disabled = false
		return
	var source_lines: Array = story.get("lines", []) if typeof(story.get("lines", [])) == TYPE_ARRAY else []
	story.lines = ([source_lines[0]] if not source_lines.is_empty() else []) + lines
	_page = 1 if not source_lines.is_empty() else 0
	_rewrite.text = "已续写 · 仅本次观看"
	_paint()

func _prev() -> void:
	_page = maxi(0, _page - 1)
	_paint()

func _paint() -> void:
	var lines: Array = story.get("lines", []) if typeof(story.get("lines", [])) == TYPE_ARRAY else []
	if lines.is_empty():
		_speaker.text = "旁白"
		_line.text = ""
		_counter.text = "第 0 句   /   共 0 句"
		_back.disabled = true
		_next.disabled = true
		return
	_page = clampi(_page, 0, lines.size() - 1)
	var item: Array = lines[_page]
	var seat: int = int(item[0])
	var names: Array = story.get("names", []) if typeof(story.get("names", [])) == TYPE_ARRAY else []
	_speaker.text = str(names[seat]) if seat >= 0 and seat < names.size() else "旁白"
	_line.text = str(item[1])
	_line.visible_ratio = 0.0
	_back.disabled = _page == 0
	_next.disabled = false
	_counter.text = "第 %d 句   /   共 %d 句" % [_page + 1, lines.size()]
	for index in range(_portraits.size()):
		_portraits[index].modulate = Color.WHITE if seat < 0 or seat == index else Color("818694")
	_next.text = ("进入战斗" if _watch else "读完") if _page == lines.size() - 1 else "下一句"
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		UIMotion.fade_in(_speaker, 0.0, 0.08)
		UIMotion.fade_in(_line, 0.0, 0.06)

func _process(dt: float) -> void:
	if _finishing:
		return
	if _line != null and _line.visible_ratio < 1.0:
		_line.visible_ratio = minf(1.0, _line.visible_ratio + dt * 32.0 / maxi(1, _line.text.length()))

func advance() -> void:
	if _finishing:
		return
	var lines: Array = story.get("lines", []) if typeof(story.get("lines", [])) == TYPE_ARRAY else []
	if lines.is_empty():
		return
	if _line.visible_ratio < 1.0:
		_line.visible_ratio = 1.0
	elif _page + 1 < lines.size():
		_page += 1
		_paint()
	else:
		_finish(_watch)

func _finish(watch: bool) -> void:
	if _finishing:
		return
	_finishing = true
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		finished.emit(watch)
		return
	UIMotion.dismiss(self, _emit_finished.bind(watch), 0.0, 0.97, 0.14)

func _emit_finished(watch: bool) -> void:
	finished.emit(watch)

func _input(event: InputEvent) -> void:
	if _finishing or not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		if event.keycode == KEY_ESCAPE:
			_finish(false)
		elif event.keycode in [KEY_SPACE, KEY_ENTER, KEY_RIGHT]:
			advance()
		elif event.keycode == KEY_LEFT:
			_prev()
