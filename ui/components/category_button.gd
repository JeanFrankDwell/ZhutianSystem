class_name CategoryButton
extends Button
## 建筑分类按钮：选择状态由外部绑定，点击只回传当前分类 ID。

signal category_requested(category_id: String)

var _category_id: String = ""

func _ready() -> void:
	toggle_mode = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 30)
	add_theme_font_size_override("font_size", 13)
	pressed.connect(func() -> void:
		if _category_id != "":
			category_requested.emit(_category_id)
	)
	UIMotion.bind_button(self)

func bind(category_id: String, display_name: String, selected: bool) -> void:
	_category_id = category_id
	text = display_name
	set_pressed_no_signal(selected)
