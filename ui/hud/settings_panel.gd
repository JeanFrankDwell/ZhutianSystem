class_name SettingsPanelView
extends PanelContainer
## 设置面板：网格、教程和 AI 设置入口由场景固定，只向主界面发出操作意图。

signal close_requested
signal tutorial_requested
signal ai_settings_requested
signal grid_toggled(enabled: bool)
signal new_game_requested
signal save_requested
signal load_requested

@onready var settings_close_button: Button = %SettingsCloseButton
@onready var grid_check: CheckBox = %GridCheck
@onready var tutorial_button: Button = %TutorialButton
@onready var ai_settings_button: Button = %AIButton
@onready var save_button: Button = %SaveButton
@onready var load_button: Button = %LoadButton
@onready var new_game_button: Button = %NewGameButton

var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	resized.connect(_center_pivot)
	_center_pivot()
	settings_close_button.pressed.connect(func() -> void: close_requested.emit())
	tutorial_button.pressed.connect(func() -> void: tutorial_requested.emit())
	ai_settings_button.pressed.connect(func() -> void: ai_settings_requested.emit())
	PixelTheme.set_control_icon(save_button, "save", 20)
	PixelTheme.set_control_icon(load_button, "load", 20)
	save_button.pressed.connect(func() -> void: save_requested.emit())
	load_button.pressed.connect(func() -> void: load_requested.emit())
	new_game_button.pressed.connect(func() -> void: new_game_requested.emit())
	grid_check.toggled.connect(func(enabled: bool) -> void: grid_toggled.emit(enabled))
	UIMotion.bind_buttons(self)
	if _has_pending:
		bind(_pending)
		_pending = {}
		_has_pending = false

func _center_pivot() -> void:
	pivot_offset = size * 0.5

func bind(data: Dictionary) -> void:
	if not is_node_ready():
		_pending = data.duplicate(true)
		_has_pending = true
		return
	if data.has("show_grid"):
		grid_check.set_pressed_no_signal(bool(data["show_grid"]))
