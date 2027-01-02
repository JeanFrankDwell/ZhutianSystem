class_name BottomBarView
extends PanelContainer
## 底部操作栏：只转发意图，面板切换由主界面协调。

signal action_requested(action: String)

@onready var build_button: Button = %BuildButton
@onready var manage_button: Button = %ManageButton
@onready var settings_button: Button = %SettingsButton
@onready var camera_reset_button: Button = %CameraResetButton
var _actions: Dictionary = {}
var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_actions = {
		build_button: "build",
		manage_button: "manage",
		settings_button: "settings",
		camera_reset_button: "camera_reset",
	}
	for button: Button in _actions:
		PixelTheme.set_control_icon(button, _actions[button], 22)
		button.pressed.connect(_emit_action.bind(str(_actions[button])))
	UIMotion.bind_buttons(self)
	UIMotion.set_click_sfx(manage_button, "")
	UIMotion.set_click_sfx(settings_button, "")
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

func get_action_for_button(button: BaseButton) -> String:
	return str(_actions.get(button, ""))

func _apply(data: Dictionary) -> void:
	if data.has("manage_text"):
		manage_button.text = str(data["manage_text"])

func _emit_action(action: String) -> void:
	if action != "":
		action_requested.emit(action)
