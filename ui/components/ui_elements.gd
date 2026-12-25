class_name UiElements
extends RefCounted
## 固定页面内按数据数量动态生成的基础控件。布局与会话仍由所属场景和 Presenter 管理。

static func label(text: String, font_size: int = 14,
		color: Color = Color(0.93, 0.90, 0.80), wrap: bool = true,
		expand: bool = false, world: WorldInstance = null) -> Label:
	if "_" in text or "{" in text:
		if world != null:
			text = world.display_text(text)
		else:
			text = WorldInstance.clean_ui(text)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

static func section(title: String, world: WorldInstance = null) -> Label:
	var heading := label(title, 16, Color(0.96, 0.82, 0.46), false, false, world)
	heading.custom_minimum_size = Vector2(0, 26)
	var stripe := PixelTheme._flat(Color("23485066"), PixelTheme.GOLD_DIM, 0, 9, 2)
	stripe.border_width_left = 3
	heading.add_theme_stylebox_override("normal", stripe)
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return heading

static func button(text: String, callback: Callable, min_width: float = 120.0,
		height: float = 32.0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(min_width, height)
	if callback.is_valid():
		button.pressed.connect(callback)
	UIMotion.bind_button(button)
	return button

static func card(children: Array, padding: int = 10) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", PixelTheme.card_box(float(padding + 4)))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	for child in children:
		if child is Node:
			box.add_child(child)
	card.add_child(box)
	return card
