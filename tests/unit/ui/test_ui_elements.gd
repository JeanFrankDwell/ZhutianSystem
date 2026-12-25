extends "res://tests/helpers/test_case.gd"

func test_label_keeps_plain_text_without_internal_markers() -> void:
	var label: Label = UiElements.label("model ready")
	assert_eq(label.text, "model ready", "普通文本不应被当作内部数据清洗")
	label.free()
