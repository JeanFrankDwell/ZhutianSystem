class_name TopBarView
extends PanelContainer
## 顶部资源与时间栏：固定控件由场景保存，只显示绑定数据和转发玩家操作。

signal pause_requested
signal speed_cycle_requested

@onready var faith_label: Label = %FaithLabel
@onready var production_label: Label = %ProductionLabel
@onready var time_label: Label = %TimeLabel
@onready var pause_button: Button = %PauseButton
@onready var speed_button: Button = %SpeedButton

var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	var panel: StyleBoxFlat = PixelTheme.panel_box() as StyleBoxFlat
	if panel != null:
		panel.corner_radius_top_left = 0
		panel.corner_radius_top_right = 0
		add_theme_stylebox_override("panel", panel)
	for slot: TextureRect in [%FaithIcon, %TimeIcon]:
		slot.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pause_button.toggle_mode = true
	PixelTheme.set_control_icon(pause_button, "pause", 16)
	PixelTheme.set_control_icon(speed_button, "speed_1x", 22)
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	speed_button.pressed.connect(func() -> void: speed_cycle_requested.emit())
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
	time_label.text = str(data.get("time_text", ""))
	var paused: bool = bool(data.get("paused", false))
	pause_button.icon = PixelTheme.texture("cel/controls/icon_resume.png" if paused else "cel/controls/icon_pause.png")
	pause_button.button_pressed = paused
	pause_button.text = "继续" if paused else "暂停"
	var speed: int = int(data.get("speed", 1))
	if not TopBarPresenter.SPEED_OPTIONS.has(speed):
		speed = TopBarPresenter.SPEED_OPTIONS[0]
	speed_button.text = "%d×" % speed
	PixelTheme.set_control_icon(speed_button, "speed_%dx" % speed, 22)
	speed_button.tooltip_text = str(data.get("speed_hint", "点击切换倍速"))
