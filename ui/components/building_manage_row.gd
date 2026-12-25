class_name BuildingManageRow
extends HBoxContainer
## 建筑管理列表的一行：实例 ID 在绑定期间更新，按钮始终提交当前行。

signal select_requested(instance_id: String)

@onready var label: Label = %Label
@onready var select_button: Button = %SelectButton

var _instance_id: String = ""
var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	select_button.pressed.connect(_on_select_pressed)
	UIMotion.bind_button(select_button)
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
	_instance_id = str(data.get("instance_id", ""))
	label.text = str(data.get("label_text", ""))
	select_button.disabled = _instance_id == ""

func _on_select_pressed() -> void:
	if _instance_id != "":
		select_requested.emit(_instance_id)
