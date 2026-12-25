class_name FighterCard
extends HBoxContainer
## 参战者卡：场景固定立绘槽、选择按钮和状态文字；快照只读绑定。

signal selected(character_id: String)

var character_id: String = ""
var select_button: Button
var value_label: Label
var _portrait_slot: Control

func _ready() -> void:
	select_button = %SelectButton
	value_label = %ValueLabel
	_portrait_slot = %PortraitSlot
	select_button.pressed.connect(func() -> void: selected.emit(character_id))

func bind_snapshot(snapshot: Dictionary, world: WorldInstance, title: String) -> void:
	character_id = str(snapshot.get("character_id", ""))
	name = "FighterCard_%s" % character_id
	select_button.name = "FighterCardButton_%s" % character_id
	select_button.text = title
	for child in _portrait_slot.get_children():
		_portrait_slot.remove_child(child)
		child.queue_free()
	if bool(snapshot.get("is_barrier", false)):
		var texture: Texture2D = BuildingView.get_building_texture("divine_barrier")
		if texture != null:
			var icon := TextureRect.new()
			icon.texture = texture
			icon.custom_minimum_size = Vector2(48, 56)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			_portrait_slot.add_child(icon)
		else:
			var label := Label.new()
			label.text = "结界"
			label.custom_minimum_size = Vector2(48, 56)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_portrait_slot.add_child(label)
	else:
		_portrait_slot.add_child(PortraitView.create_for_snapshot(snapshot, world, Vector2(48, 56)))

func set_brief(text: String) -> void:
	value_label.text = text
