extends PanelContainer
class_name BuildingCard
## 单张建筑卡片：场景保存固定层级，运行时只负责显示绑定数据与转发玩家意图。

signal build_requested(building_id: String)
signal help_requested(building_id: String)

@onready var icon_rect: TextureRect = %Icon
@onready var name_label: Label = %NameLabel
@onready var info_label: Label = %InfoLabel
@onready var reason_label: Label = %ReasonLabel
@onready var build_button: Button = %BuildButton
@onready var help_button: Button = %HelpButton

var _building_id: String = ""
var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.card_box(7))
	build_button.pressed.connect(_on_build_pressed)
	help_button.pressed.connect(_on_help_pressed)
	UIMotion.bind_button(build_button)
	UIMotion.bind_button(help_button)
	if _has_pending:
		_apply(_pending)
		_pending = {}
		_has_pending = false

func bind(data: Dictionary) -> void:
	_building_id = str(data.get("building_id", ""))
	if not is_node_ready():
		_pending = data.duplicate(true)
		_has_pending = true
		return
	_apply(data)

func _apply(data: Dictionary) -> void:
	var display_name: String = str(data.get("display_name", ""))
	name_label.text = display_name
	var texture: Texture2D = data.get("icon", null) as Texture2D
	icon_rect.texture = texture
	icon_rect.visible = texture != null
	info_label.text = "成本 %d 信仰 · %s" % [int(data.get("cost", 0)), str(data.get("effect_text", ""))]
	var built: bool = bool(data.get("built", false))
	var reason_text: String = "已建成" if built else str(data.get("reason", ""))
	reason_label.text = reason_text
	reason_label.visible = reason_text != ""
	reason_label.add_theme_color_override("font_color", PixelTheme.JADE if built else Color("f39d86"))
	build_button.disabled = not bool(data.get("can_build", false))
	help_button.tooltip_text = "查看「%s」的用途与建造提示" % display_name if display_name != "" else "查看建筑图鉴"

func _on_build_pressed() -> void:
	if _building_id != "":
		build_requested.emit(_building_id)

func _on_help_pressed() -> void:
	if _building_id != "":
		help_requested.emit(_building_id)