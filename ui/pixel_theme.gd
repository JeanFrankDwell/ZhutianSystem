class_name PixelTheme
extends RefCounted
## 玄幻修仙像素风统一主题：像素字体 + 九宫格素材（assets/ui，由 tools/gen_ui_assets.py 生成）。
## 素材通过 Image 直接加载，无需先在编辑器里导入；缺失时自动回退为硬边 StyleBoxFlat。

const UI_DIR := "res://assets/ui/"
const FONT_PATH := "res://assets/fonts/zpix.ttf"
const SCALE := 2  # 素材导出放大倍数，与 gen_ui_assets.py 的 S 一致

const GOLD := Color(0.96, 0.82, 0.46)
const GOLD_DIM := Color(0.80, 0.64, 0.33)
const JADE := Color(0.44, 0.88, 0.75)
const CINNABAR := Color(0.92, 0.42, 0.34)
const PAPER := Color(0.93, 0.90, 0.80)

static var _tex_cache: Dictionary = {}
static var _font: Font = null

static func texture(file: String) -> Texture2D:
	if _tex_cache.has(file):
		return _tex_cache[file]
	var path: String = UI_DIR + file
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_tex_cache[file] = tex
	return tex

static func font() -> Font:
	# 清晰锐利的无衬线字体（系统微软雅黑），带抗锯齿与轻度 hinting
	if _font != null:
		return _font
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "PingFang SC", "SimHei"])
	sf.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	sf.hinting = TextServer.HINTING_LIGHT
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	sf.oversampling = 0.0
	_font = sf
	return _font
## 九宫格盒子。margin 为美术点数（会乘 SCALE）；content 为内容边距（屏幕像素）。
static func box(file: String, margin: int, content_h: float, content_v: float, tile: bool = false) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	var tex: Texture2D = texture(file)
	if tex == null:
		return null
	sb.texture = tex
	var m: float = float(margin * SCALE)
	sb.texture_margin_left = m
	sb.texture_margin_right = m
	sb.texture_margin_top = m
	sb.texture_margin_bottom = m
	sb.content_margin_left = content_h
	sb.content_margin_right = content_h
	sb.content_margin_top = content_v
	sb.content_margin_bottom = content_v
	if tile:
		sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	return sb

static func _flat(bg: Color, border: Color, bw: int, ch: float, cv: float) -> StyleBoxFlat:
	var f := StyleBoxFlat.new()
	f.bg_color = bg
	f.border_color = border
	f.set_border_width_all(bw)
	f.set_corner_radius_all(0)
	f.anti_aliasing = false
	f.content_margin_left = ch
	f.content_margin_right = ch
	f.content_margin_top = cv
	f.content_margin_bottom = cv
	return f

static func panel_box() -> StyleBox:
	var b: StyleBox = box("panel.png", 9, 8, 6, true)
	return b if b != null else _flat(Color(0.05, 0.06, 0.13, 0.96), GOLD_DIM, 2, 12, 10)

static func card_box(padding: float = 12.0, highlight: bool = false) -> StyleBox:
	var b: StyleBox = box("card_hl.png" if highlight else "card.png", 5, padding, padding - 2.0)
	return b if b != null else _flat(Color(0.07, 0.10, 0.22, 0.92), Color(0.35, 0.45, 0.70), 2, padding, padding - 2.0)

static func toast_box(is_error: bool = false) -> StyleBox:
	var b: StyleBox = box("toast_error.png" if is_error else "toast.png", 6, 22, 10)
	return b if b != null else _flat(Color(0.04, 0.05, 0.12, 0.95), CINNABAR if is_error else GOLD, 2, 20, 8)

static func button_box(state: String) -> StyleBox:
	var b: StyleBox = box("btn_%s.png" % state, 5, 14, 7)
	if b != null:
		return b
	var fb := {
		"normal": [Color(0.10, 0.15, 0.30), Color(0.25, 0.50, 0.48)],
		"hover": [Color(0.14, 0.22, 0.42), JADE],
		"pressed": [Color(0.28, 0.22, 0.10), GOLD],
		"disabled": [Color(0.06, 0.07, 0.12), Color(0.2, 0.22, 0.28)],
	}
	return _flat(fb[state][0], fb[state][1], 2, 14, 7)

static func build() -> Theme:
	var t := Theme.new()
	var f: Font = font()
	if f != null:
		t.default_font = f
	t.default_font_size = 14

	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_stylebox("panel", "PopupPanel", panel_box())
	t.set_stylebox("panel", "PopupMenu", panel_box())
	t.set_stylebox("panel", "TooltipPanel", box("panel_dark.png", 9, 12, 8, true) if texture("panel_dark.png") != null else panel_box())

	for btn_type in ["Button", "OptionButton", "MenuButton", "CheckButton"]:
		t.set_stylebox("normal", btn_type, button_box("normal"))
		t.set_stylebox("hover", btn_type, button_box("hover"))
		t.set_stylebox("pressed", btn_type, button_box("pressed"))
		t.set_stylebox("hover_pressed", btn_type, button_box("pressed"))
		t.set_stylebox("disabled", btn_type, button_box("disabled"))
		t.set_stylebox("focus", btn_type, StyleBoxEmpty.new())
		t.set_color("font_color", btn_type, Color(0.90, 0.93, 0.89))
		t.set_color("font_hover_color", btn_type, Color(1.0, 0.97, 0.82))
		t.set_color("font_pressed_color", btn_type, Color(1.0, 0.90, 0.55))
		t.set_color("font_hover_pressed_color", btn_type, Color(1.0, 0.92, 0.60))
		t.set_color("font_disabled_color", btn_type, Color(0.48, 0.50, 0.55))
		t.set_font_size("font_size", btn_type, 14)
		t.set_constant("outline_size", btn_type, 0)

	t.set_color("font_color", "Label", PAPER)
	t.set_font_size("font_size", "Label", 14)
	t.set_constant("line_spacing", "Label", 4)
	t.set_color("font_color", "TooltipLabel", PAPER)
	t.set_font_size("font_size", "TooltipLabel", 13)

	# 分隔线：金色虚线感的细线
	var line := StyleBoxLine.new()
	line.color = Color(0.80, 0.64, 0.33, 0.45)
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	t.set_stylebox("separator", "VSeparator", line)
	t.set_constant("separation", "HSeparator", 10)

	t.set_color("font_color", "CheckBox", Color(0.90, 0.88, 0.78))
	t.set_color("font_hover_color", "CheckBox", Color(1.0, 0.96, 0.80))
	t.set_font_size("font_size", "CheckBox", 14)

	# 滚动条：方块像素
	var track := _flat(Color(0.02, 0.03, 0.08, 0.7), Color(0.18, 0.22, 0.40), 1, 0, 0)
	var grab := _flat(Color(0.62, 0.48, 0.22), Color(0.05, 0.04, 0.02), 1, 0, 0)
	var grab_hl := _flat(Color(0.88, 0.72, 0.36), Color(0.05, 0.04, 0.02), 1, 0, 0)
	for bar_type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar_type, track)
		t.set_stylebox("grabber", bar_type, grab)
		t.set_stylebox("grabber_highlight", bar_type, grab_hl)
		t.set_stylebox("grabber_pressed", bar_type, grab_hl)

	# 进度条：灵气槽
	t.set_stylebox("background", "ProgressBar", _flat(Color(0.03, 0.04, 0.09), Color(0.80, 0.64, 0.33, 0.8), 2, 0, 0))
	t.set_stylebox("fill", "ProgressBar", _flat(Color(0.30, 0.78, 0.68), Color(0.62, 0.96, 0.86), 1, 0, 0))

	# 输入框
	var edit_n := _flat(Color(0.03, 0.04, 0.10, 0.96), Color(0.35, 0.45, 0.70), 2, 8, 5)
	var edit_f := _flat(Color(0.04, 0.06, 0.13, 0.98), GOLD, 2, 8, 5)
	for edit_type in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", edit_type, edit_n)
		t.set_stylebox("focus", edit_type, edit_f)
		t.set_color("font_color", edit_type, PAPER)
		t.set_color("caret_color", edit_type, GOLD)
		t.set_color("selection_color", edit_type, Color(0.30, 0.55, 0.60, 0.55))
		t.set_font_size("font_size", edit_type, 14)
	t.set_stylebox("hover", "PopupMenu", _flat(Color(0.20, 0.30, 0.48), Color(0.44, 0.88, 0.75), 1, 4, 2))
	t.set_color("font_color", "PopupMenu", PAPER)
	t.set_color("font_hover_color", "PopupMenu", Color(1, 0.96, 0.8))
	t.set_font_size("font_size", "PopupMenu", 14)
	return t
