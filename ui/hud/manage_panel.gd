class_name ManagePanelView
extends PanelContainer
## 建筑管理面板：按实例 ID 复用行，资源或等级变化只重绑可见数据。

signal close_requested
signal select_requested(instance_id: String)

const ROW_SCENE := preload("res://ui/components/building_manage_row.tscn")

@onready var close_button: Button = %ManageCloseButton
@onready var list: VBoxContainer = %ManageList
@onready var empty_label: Label = %EmptyLabel

var _rows: Dictionary = {}
var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	close_button.pressed.connect(func() -> void: close_requested.emit())
	UIMotion.bind_buttons(self)
	if _has_pending:
		bind(_pending)
		_pending = {}
		_has_pending = false

func bind(data: Dictionary) -> void:
	if not is_node_ready():
		_pending = data.duplicate(true)
		_has_pending = true
		return
	var items: Array = data.get("items", [])
	var wanted: Dictionary = {}
	for item in items:
		if typeof(item) == TYPE_DICTIONARY:
			wanted[str(item.get("instance_id", ""))] = true
	for instance_id in _rows.keys():
		if wanted.has(instance_id):
			continue
		var stale: Node = _rows[instance_id]
		_rows.erase(instance_id)
		if is_instance_valid(stale):
			if stale.get_parent() == list:
				list.remove_child(stale)
			stale.queue_free()
	for index in range(items.size()):
		var item: Dictionary = items[index]
		var instance_id: String = str(item.get("instance_id", ""))
		if instance_id == "":
			continue
		var row: BuildingManageRow = _rows.get(instance_id, null)
		if row == null or not is_instance_valid(row):
			row = ROW_SCENE.instantiate()
			_rows[instance_id] = row
			list.add_child(row)
			row.select_requested.connect(_on_row_select_requested)
		if row.get_index() != index:
			list.move_child(row, index)
		row.bind(item)
	empty_label.visible = _rows.is_empty()

func get_row(instance_id: String) -> BuildingManageRow:
	var row = _rows.get(instance_id, null)
	return row if is_instance_valid(row) else null

func _on_row_select_requested(instance_id: String) -> void:
	select_requested.emit(instance_id)
