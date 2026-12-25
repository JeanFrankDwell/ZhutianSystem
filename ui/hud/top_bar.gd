class_name TopBarView
extends PanelContainer
## 顶部资源与时间栏：固定控件由场景保存，只显示绑定数据和转发玩家操作。

signal pause_requested
signal speed_requested(speed: int)

@onready var faith_label: Label = %FaithLabel
@onready var production_label: Label = %ProductionLabel
@onready var domain_label: Label = %DomainLabel
@onready var time_label: Label = %TimeLabel
@onready var pause_button: Button = %PauseButton
@onready var speed1_button: Button = %Speed1Button
@onready var speed2_button: Button = %Speed2Button
@onready var speed4_button: Button = %Speed4Button

var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	for button: Button in [pause_button, speed1_button, speed2_button, speed4_button]:
		button.toggle_mode = true
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	speed1_button.pressed.connect(func() -> void: speed_requested.emit(1))
	speed2_button.pressed.connect(func() -> void: speed_requested.emit(2))
	speed4_button.pressed.connect(func() -> void: speed_requested.emit(4))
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

func _apply(data: Dictionary) -> void:
	faith_label.text = str(data.get("faith_text", ""))
	production_label.text = str(data.get("production_text", ""))
	domain_label.text = str(data.get("domain_text", ""))
	time_label.text = str(data.get("time_text", ""))
	var paused: bool = bool(data.get("paused", false))
	var speed: int = int(data.get("speed", 1))
	pause_button.button_pressed = paused
	pause_button.text = "继续" if paused else "暂停"
	speed1_button.button_pressed = not paused and speed == 1
	speed2_button.button_pressed = not paused and speed == 2
	speed4_button.button_pressed = not paused and speed == 4
