class_name QuickAccessView
extends VBoxContainer
## 右上快捷入口：按钮子树由场景固定，Presenter 决定披露、文案和图标。

signal quick_requested(key: String)

var _buttons: Dictionary = {}
var _pending: Dictionary = {}
var _has_pending: bool = false

const RIGHT_MARGIN := 16.0
const TOP_OFFSET := 98.0
const MIN_WIDTH := 141.0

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
				child.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				child.add_theme_constant_override("icon_max_width", 26)
				child.add_theme_color_override("font_color", PixelTheme.GOLD)
				child.add_theme_stylebox_override("normal", PixelTheme.card_box(8, true))
	UIMotion.bind_buttons(self)
	var parent_control := get_parent() as Control
	if parent_control != null and not parent_control.resized.is_connected(_dock_top_right):
		parent_control.resized.connect(_dock_top_right)
	_dock_top_right()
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
	var show_next := bool(data.get("visible", false))
	if DisplayServer.get_name() == "headless":
		UIMotion.hide_now(self)
		visible = show_next
	elif show_next:
		if not visible or UIMotion.is_dismissing(self):
			UIMotion.pop_in(self, 0.0, 0.97, 0.16)
	else:
		if visible:
			UIMotion.dismiss(self, Callable(), 0.0, 0.97, 0.12)
	var button_data: Dictionary = data.get("buttons", {})
	for key in _buttons.keys():
		var button: Button = _buttons[key]
		var state: Dictionary = button_data.get(key, {})
		button.visible = bool(state.get("visible", false))
		button.text = str(state.get("text", button.text))
		button.tooltip_text = str(state.get("tooltip", ""))
		var icon: Texture2D = state.get("icon", null) as Texture2D
		button.icon = icon
	_dock_top_right()

## 快捷列始终贴住主界面的右侧边缘，不依赖旧场景或瞬时偏移。
func _dock_top_right() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_END
	var required_width: float = maxf(MIN_WIDTH, get_combined_minimum_size().x + 3.0)
	offset_left = -RIGHT_MARGIN - required_width
	offset_right = -RIGHT_MARGIN
	offset_top = TOP_OFFSET
	offset_bottom = TOP_OFFSET

func _on_button_pressed(key: String) -> void:
	quick_requested.emit(key)
