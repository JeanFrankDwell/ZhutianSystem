class_name ComboRowView
extends VBoxContainer
## 已激活组合的一行：只显示 Presenter 已整理好的名称、说明和颜色。

@onready var name_label: Label = %NameLabel
@onready var description_label: Label = %DescriptionLabel

func _ready() -> void:
	add_theme_constant_override("separation", 1)

func bind(data: Dictionary) -> void:
	name_label.text = str(data.get("title", ""))
	var color_text: String = str(data.get("color", "#ffd166"))
	name_label.add_theme_color_override(
		"font_color",
		Color(color_text) if Color.html_is_valid(color_text) else Color(1.0, 0.82, 0.4)
	)
	description_label.text = str(data.get("description", ""))
