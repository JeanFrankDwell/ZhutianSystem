class_name BuildingDetailView
extends PanelContainer
## 建筑详情：固定控件由场景保存，Presenter 只提供当前选中实例的显示数据。

signal close_requested
signal upgrade_requested
signal move_requested
signal special_requested

@onready var detail_name: Label = %DetailName
@onready var close_button: Button = %CloseButton
@onready var preview_box: PanelContainer = %BuildingPreview
@onready var preview_button: TextureButton = %PreviewButton
@onready var special_button: Button = %SpecialButton
@onready var detail_level: Label = %DetailLevel
@onready var detail_description: Label = %DetailDescription
@onready var detail_current: Label = %DetailCurrent
@onready var detail_next: Label = %DetailNext
@onready var detail_cost: Label = %DetailCost
@onready var detail_reason: Label = %DetailReason
@onready var upgrade_button: Button = %UpgradeButton
@onready var move_button: Button = %MoveButton

var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	preview_box.add_theme_stylebox_override("panel", PixelTheme.card_box(6))
	close_button.pressed.connect(func() -> void: close_requested.emit())
	upgrade_button.pressed.connect(func() -> void: upgrade_requested.emit())
	move_button.pressed.connect(func() -> void: move_requested.emit())
	special_button.pressed.connect(func() -> void: special_requested.emit())
	preview_button.pressed.connect(func() -> void: special_requested.emit())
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
	detail_name.text = str(data.get("display_name", ""))
	detail_description.text = str(data.get("description", ""))
	var icon: Texture2D = data.get("icon", null) as Texture2D
	preview_button.texture_normal = icon
	preview_box.visible = icon != null
	detail_level.text = str(data.get("level_text", ""))
	detail_current.text = str(data.get("current_text", ""))
	detail_next.text = str(data.get("next_text", ""))
	detail_cost.text = str(data.get("cost_text", ""))
	var reason: String = str(data.get("reason", ""))
	detail_reason.text = reason
	detail_reason.visible = reason != ""
	upgrade_button.disabled = not bool(data.get("can_upgrade", false))
	move_button.disabled = not bool(data.get("visible", false))
	var special_text: String = str(data.get("special_text", ""))
	special_button.text = special_text
	special_button.visible = special_text != ""
	var has_special: bool = special_text != ""
	preview_button.disabled = not has_special
	preview_button.tooltip_text = special_text if has_special else "该建筑没有独立功能页"
	preview_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if has_special else Control.CURSOR_ARROW
