extends "res://tests/helpers/test_case.gd"

func _assert_round(box: StyleBox, label: String, minimum: int = 6) -> void:
	assert_true(box is StyleBoxFlat, "%s 应为 StyleBoxFlat" % label)
	if box is StyleBoxFlat:
		var flat := box as StyleBoxFlat
		assert_true(flat.corner_radius_top_left >= minimum, "%s 左上角应为圆角" % label)
		assert_true(flat.corner_radius_top_right >= minimum, "%s 右上角应为圆角" % label)
		assert_true(flat.corner_radius_bottom_left >= minimum, "%s 左下角应为圆角" % label)
		assert_true(flat.corner_radius_bottom_right >= minimum, "%s 右下角应为圆角" % label)

func test_box_helpers_are_rounded() -> void:
	_assert_round(PixelTheme.panel_box(), "panel_box", 12)
	_assert_round(PixelTheme.card_box(), "card_box")
	_assert_round(PixelTheme.toast_box(), "toast_box")
	for state in ["normal", "hover", "pressed", "disabled"]:
		_assert_round(PixelTheme.button_box(state), "button_box(%s)" % state)

func test_built_theme_rounds_controls_and_surfaces() -> void:
	var theme := PixelTheme.build()
	assert_true(theme != null, "主题应可构建")
	for entry in [["panel", "PanelContainer"], ["panel", "PopupPanel"], ["panel", "PopupMenu"],
			["panel", "TooltipPanel"], ["panel", "Panel"], ["background", "ProgressBar"],
			["fill", "ProgressBar"], ["hover", "PopupMenu"],
			["scroll", "VScrollBar"], ["grabber", "VScrollBar"], ["grabber_highlight", "VScrollBar"],
			["scroll", "HScrollBar"], ["grabber", "HScrollBar"], ["grabber_highlight", "HScrollBar"],
			["normal", "LineEdit"], ["focus", "LineEdit"], ["normal", "TextEdit"], ["focus", "TextEdit"]]:
		_assert_round(theme.get_stylebox(entry[0], entry[1]), "%s/%s" % [entry[1], entry[0]])
	for btn_type in ["Button", "OptionButton", "MenuButton", "CheckButton"]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			_assert_round(theme.get_stylebox(state, btn_type), "%s/%s" % [btn_type, state])
