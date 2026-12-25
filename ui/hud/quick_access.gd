class_name QuickAccessView
extends VBoxContainer
## 右上快捷入口：按钮子树由场景固定，Presenter 决定披露、文案和图标。

signal quick_requested(key: String)

var _buttons: Dictionary = {}
var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_constant_override("separation", 7)
	for child in get_children():
		if child is Button:
			var key: String = str(child.name)
			_buttons[key] = child
			child.pressed.connect(_on_button_pressed.bind(key))
			if not key in ["host", "artifacts"]:
				child.expand_icon = true
				child.add_theme_constant_override("icon_max_width", 27)
				child.add_theme_constant_override("h_separation", 6)
			else:
				child.add_theme_color_override("font_color", PixelTheme.GOLD)
				child.add_theme_stylebox_override("normal", PixelTheme.card_box(8, true))
	UIMotion.bind_buttons(self)
	if _has_pending:
		_apply(_pending)
		_pending = {}
		_has_pending = false

func bind(data: Dictionary) -> void:
	if not is_node_ready():
		_pending = data.duplicate(true)
		_has_pending = true
		return
	_apply(data)

func get_button(key: String) -> Button:
	var button = _buttons.get(key, null)
	return button if is_instance_valid(button) else null

func _apply(data: Dictionary) -> void:
	visible = bool(data.get("visible", false))
	var button_data: Dictionary = data.get("buttons", {})
	for key in _buttons.keys():
		var button: Button = _buttons[key]
		var state: Dictionary = button_data.get(key, {})
		button.visible = bool(state.get("visible", false))
		button.text = str(state.get("text", button.text))
		button.tooltip_text = str(state.get("tooltip", ""))
		var icon: Texture2D = state.get("icon", null) as Texture2D
		button.icon = icon

func _on_button_pressed(key: String) -> void:
	quick_requested.emit(key)
