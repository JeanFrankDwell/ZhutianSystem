class_name WorldPageView
extends VBoxContainer
## 数据页根场景：固定控件由本页场景持有，动态数据行不反向依赖窗口壳。

var panel_host: Control = null

func setup(panel_host_value: Control) -> void:
	panel_host = panel_host_value
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)

func build_page() -> void:
	pass

func refresh_live_data() -> void:
	build_page()

func handles_live_refresh() -> bool:
	return false

func context_world() -> WorldInstance:
	if panel_host != null and panel_host.has_method("current_display_world"):
		return panel_host.current_display_world()
	return null

func ui_label(text: String, font_size: int = 14,
		color: Color = Color(0.93, 0.90, 0.80), wrap: bool = true,
		expand: bool = false) -> Label:
	return UiElements.label(text, font_size, color, wrap, expand, context_world())

func ui_section(title: String) -> Label:
	return UiElements.section(title, context_world())

func ui_button(text: String, callback: Callable, min_width: float = 120.0,
		height: float = 32.0) -> Button:
	return UiElements.button(text, callback, min_width, height)

func ui_card(children: Array, padding: int = 10) -> PanelContainer:
	return UiElements.card(children, padding)
