extends WorldPageView
class_name AscensionStoryPageView
## 飞升纪事：固定筛选栏和正文容器，只展示由真实经历生成的只读记录。

var _presenter: RefCounted
var _bound: bool = false

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/ascension_presenter.gd").new(
			panel_host.ascension_manager, panel_host.system_manager
		)
	if not _bound:
		_bound = true
		%ShowAllButton.pressed.connect(func() -> void: panel_host.open_ascension_story(""))
		%ReturnButton.pressed.connect(panel_host.open_ascension_platform)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.story_view(panel_host._story_filter_ascended_id)
	%FilterSummary.text = "当前筛选：%s ｜ 共 %d 条记录" % [
		str(data.get("filter_text", "")), int(data.get("count", 0)),
	]
	%ShowAllButton.disabled = panel_host._story_filter_ascended_id == ""
	%EmptyLabel.visible = bool(data.get("empty", false))
	_rebuild_stories(data.get("rows", []))

func _rebuild_stories(rows: Array) -> void:
	var list: VBoxContainer = %StoryList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 5)
		var title := Label.new()
		title.text = str(row.get("title", ""))
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", Color(0.96, 0.84, 0.56))
		box.add_child(title)
		var meta := Label.new()
		meta.text = str(row.get("meta", ""))
		meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		meta.add_theme_font_size_override("font_size", 11)
		meta.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))
		box.add_child(meta)
		var body := Label.new()
		body.text = str(row.get("body", ""))
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_theme_font_size_override("font_size", 13)
		body.add_theme_color_override("font_color", Color(0.90, 0.90, 0.88))
		box.add_child(body)
		for key in ["choices", "mechanics"]:
			var extra_text: String = str(row.get(key, ""))
			if extra_text == "":
				continue
			var extra := Label.new()
			extra.text = extra_text
			extra.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			extra.add_theme_font_size_override("font_size", 11)
			extra.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
			box.add_child(extra)
		list.add_child(ui_card([box], 9))
