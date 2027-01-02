class_name PortraitView
extends Control
## 通用 7 层像素级 1:1 锁定立绘控件（6:7 比例）：
## 层级顺序：bg -> L3_acc_back -> L2_hair_back -> L1_base_body -> L2_hair_front -> L3_acc_front -> L0_frame
## 所有透明 PNG 均已统一为同画布坐标（434×506），可直接满铺叠放实现 0px 错位拼装。

var _bg: ColorRect
var _acc_back: TextureRect
var _hair_back: TextureRect
var _base_body: TextureRect
var _hair_front: TextureRect
var _acc_front: TextureRect
var _frame: TextureRect
var _badge_panel: PanelContainer
var _badge_label: Label
var _resolved: Dictionary = {}

func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_layers()

func _build_layers() -> void:
	_bg = ColorRect.new()
	_bg.color = Color(0.063, 0.086, 0.165, 1.0)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	_acc_back = _make_layer("AccBack")
	_hair_back = _make_layer("HairBack")
	_base_body = _make_layer("BaseBody")
	_hair_front = _make_layer("HairFront")
	_acc_front = _make_layer("AccFront")
	_frame = _make_layer("Frame")
	_badge_panel = PanelContainer.new()
	_badge_panel.anchor_left = 0.0
	_badge_panel.anchor_right = 1.0
	_badge_panel.anchor_top = 1.0
	_badge_panel.anchor_bottom = 1.0
	_badge_panel.offset_left = 2.0
	_badge_panel.offset_right = -2.0
	_badge_panel.offset_top = -22.0
	_badge_panel.offset_bottom = -2.0
	_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = Color(0.035, 0.055, 0.11, 0.90)
	badge_style.border_color = Color(0.95, 0.76, 0.35, 0.90)
	badge_style.set_border_width_all(1)
	badge_style.set_corner_radius_all(PixelTheme.RADIUS_SMALL)
	_badge_panel.add_theme_stylebox_override("panel", badge_style)
	_badge_label = Label.new()
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge_label.add_theme_font_size_override("font_size", 11)
	_badge_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.62))
	_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel.add_child(_badge_label)
	_badge_panel.visible = false
	add_child(_badge_panel)

func _make_layer(layer_name: String) -> TextureRect:
	var tr := TextureRect.new()
	tr.name = layer_name
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
	return tr

func set_character(character: CharacterInstance, world: WorldInstance = null) -> void:
	var spec: Dictionary = PortraitComposer.resolve_character(character, world)
	apply_spec(spec)

func set_snapshot(snap_c: Dictionary, world: WorldInstance = null) -> void:
	var spec: Dictionary = PortraitComposer.resolve_from_snapshot(snap_c, world)
	apply_spec(spec)

func apply_spec(spec: Dictionary) -> void:
	_resolved = spec
	if spec.is_empty():
		_acc_back.texture = null
		_hair_back.texture = null
		_base_body.texture = null
		_hair_front.texture = null
		_acc_front.texture = null
		_frame.texture = null
		return
	var base_id: String = str(spec.get("base_id", ""))
	var wig_id: String = str(spec.get("wig_id", ""))
	var acc_id: String = str(spec.get("acc_id", ""))
	var frame_id: String = str(spec.get("frame_id", "common_npc"))
	var alive: bool = bool(spec.get("alive", true))

	_bg.color = Color(0.063, 0.086, 0.165, 1.0) if frame_id != "common_npc" else Color(0.078, 0.102, 0.157, 1.0)
	_base_body.texture = PortraitComposer.get_texture("bases/%s.png" % base_id) if base_id != "" else null
	_hair_back.texture = PortraitComposer.get_texture("wigs/%s__back.png" % wig_id) if wig_id != "" else null
	_hair_front.texture = PortraitComposer.get_texture("wigs/%s__front.png" % wig_id) if wig_id != "" else null
	_acc_back.texture = PortraitComposer.get_texture("acc/%s__back.png" % acc_id) if acc_id != "" else null
	_acc_front.texture = PortraitComposer.get_texture("acc/%s__front.png" % acc_id) if acc_id != "" else null
	_frame.texture = PortraitComposer.get_texture("frames/%s.png" % frame_id) if frame_id != "" else null

	modulate = Color(1.0, 1.0, 1.0, 1.0) if alive else Color(0.55, 0.58, 0.65, 0.92)

func get_resolved_spec() -> Dictionary:
	return _resolved

static func create_for_character(character: CharacterInstance, world: WorldInstance = null, target_size: Vector2 = Vector2(108, 126)) -> PortraitView:
	var pv := PortraitView.new()
	pv.custom_minimum_size = target_size
	pv.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv.set_character(character, world)
	return pv

static func create_for_snapshot(snap_c: Dictionary, world: WorldInstance = null, target_size: Vector2 = Vector2(54, 63)) -> PortraitView:
	var pv := PortraitView.new()
	pv.custom_minimum_size = target_size
	pv.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv.set_snapshot(snap_c, world)
	return pv

func show_badge(text: String, color: Color = Color(1.0, 0.90, 0.62)) -> void:
	if _badge_panel == null or _badge_label == null:
		return
	_badge_label.text = text
	_badge_label.add_theme_color_override("font_color", color)
	_badge_panel.visible = text != ""

func show_power_badge(power: int) -> void:
	show_badge("战力 %d" % maxi(0, power))

func hide_badge() -> void:
	if _badge_panel != null:
		_badge_panel.visible = false
