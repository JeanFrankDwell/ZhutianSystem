extends WorldPageView
class_name ChaptersPageView
## 浮生录：固定空态和条目容器，按真实战斗与旧事记录生成可回顾条目。

func build_page() -> void:
	if panel_host == null:
		return
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if panel_host == null:
		return
	panel_host._title_label.text = "浮生录"
	panel_host._subtitle_label.text = "按时间倒序收录宿主的际遇。旧战报压缩后，仍可阅读前因与结局。"
	var list: VBoxContainer = %EntryList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var world: WorldInstance = panel_host.world_manager.get_world(panel_host._view_world_id)
	var hero: CharacterInstance = world.focus_host() if world != null else null
	if world == null or hero == null:
		%EmptyLabel.visible = true
		%EmptyLabel.text = "尚未结缘。"
		return
	var entries: Array = []
	for raw in world.battle_history:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var record: Dictionary = raw
		var source = record.get("source", {})
		var story = source.get("scene", {}) if typeof(source) == TYPE_DICTIONARY else {}
		var cast: Array = story.get("cast", []) if typeof(story) == TYPE_DICTIONARY and typeof(story.get("cast", [])) == TYPE_ARRAY else []
		if typeof(story) == TYPE_DICTIONARY and not story.is_empty() and not cast.is_empty() and str(cast[0]) == hero.character_id:
			entries.append({"scene": story, "record": record})
	var days = world.world_flags.get("days_" + hero.character_id, [])
	if typeof(days) == TYPE_ARRAY:
		for story in days:
			if typeof(story) == TYPE_DICTIONARY:
				entries.append({"scene": story, "record": {}})
	entries.sort_custom(func(left, right): return int(left.scene.get("day", 0)) > int(right.scene.get("day", 0)))
	%EmptyLabel.visible = entries.is_empty()
	if entries.is_empty():
		%EmptyLabel.text = "初入江湖，故事尚未落笔。结缘数日后，留意第一张比武帖。"
		return
	var battle_panel = panel_host._get_battle_panel()
	for index in range(mini(40, entries.size())):
		var item: Dictionary = entries[index]
		var data: Dictionary = item["scene"]
		var record2: Dictionary = item["record"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cast2: Array = data.get("cast", [])
		var guest: CharacterInstance = world.get_character(str(cast2[1])) if cast2.size() > 1 else null
		if guest != null:
			row.add_child(PortraitView.create_for_character(guest, world, Vector2(66, 77)))
		row.add_child(words)
		words.add_child(_label("第 %d 天   ·   %s    %s" % [int(data.get("day", 0)), str(data.get("title", "")), str(data.get("place", ""))], 16, PixelTheme.GOLD))
		var names: Array = data.get("names", [])
		words.add_child(_label("%s  ×  %s" % [str(names[0]) if names.size() > 0 else "宿主", str(names[1]) if names.size() > 1 else "故人"], 13, PixelTheme.JADE))
		var lines: Array = data.get("lines", [])
		if not lines.is_empty() and typeof(lines[0]) == TYPE_ARRAY and (lines[0] as Array).size() > 1:
			words.add_child(_label(str(lines[0][1]), 13))
		var action: Button
		if record2.is_empty():
			action = _button("阅读", battle_panel.open_story.bind(world, data), 108, 36)
		else:
			action = _button("剧情与战斗" if record2.get("record_type", "") == "full" else "回顾剧情",
				battle_panel.open_replay.bind(world.world_id, str(record2.get("battle_id", ""))), 108, 36)
		action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(action)
		list.add_child(ui_card([row], 6))

func _label(text: String, font_size: int, color: Color = Color(0.93, 0.90, 0.80)) -> Label:
	var label := Label.new()
	label.text = WorldInstance.clean_ui(text)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _button(text: String, callback: Callable, min_width: float, height: float) -> Button:
	var button: Button = ui_button(text, callback, min_width, height)
	button.focus_mode = Control.FOCUS_NONE
	return button
