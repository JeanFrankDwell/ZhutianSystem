extends WorldPageView
## 宿主命卷。只读当前世界，切页不改变宿主或模拟状态。

const INK := Color("263e39")
const JADE := Color("185b52")
const GOLD := Color("d9bc7c")
const CINNABAR := Color("99442c")
const TABS := ["信息", "背景", "物品", "事件", "社交"]
var _tab := 0
var _portrait_key := ""
var _world: WorldInstance
var _hero: CharacterInstance
var _by_power := false

func _box(fill: Color, border: Color, pad: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(pad)
	return style

func build_page() -> void:
	%Jade.add_theme_stylebox_override("panel", _box(Color("123738"), GOLD, 12))
	%Paper.add_theme_stylebox_override("panel", _box(Color("eee8cf"), GOLD, 14))
	%Jade.draw.connect(_draw_corners.bind(%Jade, GOLD))
	%Paper.draw.connect(_draw_corners.bind(%Paper, Color("b19b61")))
	%Scroll.get_v_scroll_bar().add_theme_stylebox_override("scroll", _box(Color("ded3ae"), Color("cfbf92"), 5))
	%Tasks.pressed.connect(func(): panel_host.open_quest_editor(_world.world_id, _hero.character_id))
	%History.pressed.connect(func(): panel_host.open_event_timeline(_world.world_id))
	%Relations.pressed.connect(func(): panel_host.open_relationship_graph(_world.world_id, _hero.character_id))
	var group := ButtonGroup.new()
	for i in TABS.size():
		var button := Button.new()
		button.text = TABS[i]
		button.custom_minimum_size.y = 39
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_font_size_override("font_size", 17)
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var selected: bool = "pressed" in state
			var fill := Color("f7dc97") if selected else (Color("29635d") if state == "hover" else Color("1e4746"))
			button.add_theme_stylebox_override(state, _box(fill, Color("a58949")))
			var key: String = "font_color" if state == "normal" else "font_" + state + "_color"
			button.add_theme_color_override(key, INK if selected else Color("fff6dc"))
		button.add_theme_color_override("font_focus_color", INK)
		button.pressed.connect(_select.bind(i))
		%Tabs.add_child(button)
	%Profile.pressed.connect(func(): panel_host.open_character_profile(_world.world_id, _hero.character_id))
	%Contact.pressed.connect(func(): panel_host.open_system_communication(_world.world_id, _hero.character_id))
	%Tabs.get_child(0).button_pressed = true
	refresh_live_data()

func _draw_corners(frame: Control, tint: Color) -> void:
	for x in [1, -1]:
		for y in [1, -1]:
			var origin := Vector2(0 if x == 1 else frame.size.x, 0 if y == 1 else frame.size.y)
			var path := PackedVector2Array()
			for point in [Vector2(6, 32), Vector2(6, 11), Vector2(11, 11), Vector2(11, 6), Vector2(6, 6), Vector2(6, 11), Vector2(11, 6), Vector2(32, 6)]:
				path.append(origin + point * Vector2(x, y))
			frame.draw_polyline(path, tint, 1.0)

func handles_live_refresh() -> bool:
	return true

func _select(index: int) -> void:
	_tab = index
	%Tabs.get_child(index).button_pressed = true
	%Scroll.scroll_vertical = 0
	refresh_live_data()

func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func refresh_live_data() -> void:
	_world = context_world()
	_hero = _world.focus_host() if _world != null else null
	_clear(%Details)
	%Jade.visible = _hero != null
	%Tabs.visible = _hero != null
	%Actions.visible = _hero != null
	if _hero == null:
		_note("此界暂无在任宿主，可返回世界查看投放或飞升记录。")
		return
	var key := "%s/%s/%s/%s/%s" % [_world.seed, _world.world_id, _hero.character_id, _hero.resolved_gender(), _hero.combat_school]
	if _portrait_key != key:
		_clear(%Portrait)
		%Portrait.add_child(PortraitView.create_for_character(_hero, _world, Vector2(162, 189)))
		_portrait_key = key
	%Realm.text = "◇  %s  ◇" % _world.get_realm_name(_hero.realm)
	%HostName.text = _hero.name
	%Role.text = "%s  ·  %s  ·  %s" % [_hero.gender_label(), _hero.identity_name(), _hero.get_school_name()]
	%Power.text = "战力   %d" % CombatPowerCalculator.get_total(_hero)
	%Contact.disabled = not _hero.alive
	%Tasks.disabled = not _hero.alive
	panel_host._subtitle_label.text = "%s    ·    %d 星    /    第 %d 天    ·    %s" % [
		_world.name, _world.stars, _world.world_time,
		HostBehavior.get_action_name(_hero.action_state) if _hero.alive else "宿主已故"]
	panel_host._subtitle_label.visible = true
	match _tab:
		0: _info()
		1: _origins()
		2: _inventory()
		3: _events()
		4: _social()

func _label(value: String, color: Color = INK, font_size: int = 15) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("line_spacing", 3)
	return label

func _heading(title: String) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	for side in 2:
		var rule := ColorRect.new()
		rule.color = Color("b7a675")
		rule.custom_minimum_size.y = 1
		rule.size_flags_horizontal = SIZE_EXPAND_FILL
		rule.size_flags_vertical = SIZE_SHRINK_CENTER
		line.add_child(rule)
		if side == 0:
			line.add_child(_label("◇  " + title + "  ◇", JADE, 17))
	%Details.add_child(line)

func _card() -> PanelContainer:
	var card := PanelContainer.new()
	var box := _box(Color("fff9e6"), Color("d4c69d"), 9)
	box.content_margin_left = 13
	box.content_margin_right = 13
	card.add_theme_stylebox_override("panel", box)
	%Details.add_child(card)
	return card

func _note(value: String, color: Color = INK) -> void:
	var label := _label(value, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card().add_child(label)

func _pair(key: String, value: String, key2: String, value2: String) -> void:
	var row := HBoxContainer.new()
	_card().add_child(row)
	for item in [[key, value], [key2, value2]]:
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		var title := _label(item[0], JADE)
		title.custom_minimum_size.x = 58
		cell.add_child(title)
		var text := _label(item[1])
		text.size_flags_horizontal = SIZE_EXPAND_FILL
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell.add_child(text)
		row.add_child(cell)

func _meter(title: String, amount: int, limit: int, color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_label(title, JADE))
	var bar := ProgressBar.new()
	bar.max_value = maxi(1, limit)
	bar.value = amount
	bar.show_percentage = false
	bar.custom_minimum_size.y = 9
	bar.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_theme_stylebox_override("background", _box(Color("d8cfad"), Color("cbbd96")))
	bar.add_theme_stylebox_override("fill", _box(color, color))
	row.add_child(bar)
	var text := _label("%d / %d" % [amount, limit])
	text.custom_minimum_size.x = 115
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(text)
	%Details.add_child(row)

func _info() -> void:
	_heading("修行近况")
	_pair("年龄", "%d 岁" % _hero.get_age_years(_world.world_time), "结缘", "%d 天" % maxi(0, _world.world_time - _hero.system_bind_day))
	_pair("所在", _world.get_region_name(_hero.location_id) if _world.seen_region(_hero.location_id) else "行踪不明", "突破", "%d 次" % _hero.breakthrough_count)
	_meter("健康", _hero.health, 100, CINNABAR)
	_meter("修为", _hero.cultivation_progress, _world.get_realm_required_progress(_hero.realm), JADE)
	_heading("绑定系统")
	var manager: Node = panel_host.system_manager
	var system: SystemInstance = manager.get_system(_hero.system_id)
	if system == null:
		_note("暂无系统记录")
		return
	_pair("系统", manager.get_system_name(system.system_type_id), "性格", system.personality)
	_meter("信任", _hero.system_trust, 100, Color("a2752d"))
	var traits: Array[String] = []
	for id in system.affixes:
		traits.append(manager.get_affix_name(id))
	_note("系统失联，宿主档案已保留。" if system.is_lost_contact() else "词条   " + ("、".join(traits) if not traits.is_empty() else "暂无词条"), CINNABAR)

	if _hero.alive:
		var active: Array[String] = []
		for quest in panel_host.quest_manager.get_quests_for_host(_world.world_id, _hero.character_id):
			if quest.get("state") == "active":
				active.append(panel_host.quest_manager.get_quest_title(quest))
		if not active.is_empty():
			_note("进行中   " + _world.display_text(active[0]) + ("   等 %d 项" % active.size() if active.size() > 1 else ""))

func _origins() -> void:
	_heading("出身与志向")
	_pair("天赋", str(_hero.talent.get("name", "凡骨")), "性格", _hero.personality)
	_pair("势力", _world.get_faction_name(_hero.faction_id), "声望", str(_hero.reputation))
	if _hero.profession_description != "":
		_note(_world.display_text(_hero.profession_description))
	var goals: Array[String] = []
	for goal in _hero.personal_goals:
		var value := str(goal.get("name", "")) if goal is Dictionary else str(goal)
		if not value.is_empty():
			goals.append(_world.display_text(value))
	if not goals.is_empty():
		_note("初心   " + "、".join(goals), CINNABAR)
	_heading("此界修行之路")
	var steps: Array[String] = []
	for i in range(_world.get_realm_limit() + 1):
		var realm := _world.get_realm_name(i)
		steps.append("【" + realm + "】" if i == _hero.realm else realm)
	_note("   →   ".join(steps), JADE)

func _inventory() -> void:
	_heading("所习招式  ·  %d" % _hero.combat_skills.size())
	var skills: Array[String] = []
	for id in _hero.combat_skills:
		skills.append("〔%s〕%s" % [SkillDefinition.get_skill_grade(id), SkillDefinition.get_skill(id).get("name", "未知招式")])
	if skills.is_empty():
		_note("尚未习得招式")
	else:
		var grid := GridContainer.new()
		grid.columns = 2
		_card().add_child(grid)
		for skill in skills:
			var label := _label(skill, CINNABAR)
			label.size_flags_horizontal = SIZE_EXPAND_FILL
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			grid.add_child(label)
	var lines := ItemCatalog.format_inventory_lines(_hero.inventory, panel_host.world_manager.get_world_definition(_world), _hero.inventory.size())
	_heading("随身物品  ·  %d" % lines.size())
	if lines.is_empty():
		_note("行囊尚空，游历和完成任务可获得物品。")
	for line in lines:
		_note(_world.display_text(line))

func _events() -> void:
	_heading("亲历事件  ·  最近 30 条")
	var events := _world.journey_events(_hero)
	var count := 0
	for i in range(events.size() - 1, -1, -1):
		var event: Dictionary = events[i]
		if not event.has("event_type") or not _hero.character_id in event.get("participants", []):
			continue
		var text := _world.story_text(event)
		if text.is_empty():
			continue
		_note("第 %d 天    %s" % [event.get("world_time", 0), text])
		count += 1
		if count >= 30:
			break
	if count == 0:
		_note("尚无亲历记录，待宿主启程后再来看看。")

func _social() -> void:
	var people := _world.known_people()
	people.erase(_hero)
	_heading("相识之人  ·  %d" % people.size())
	if people.is_empty():
		_note("尚未结识他人。宿主游历途中遇到的朋友与对手会记在这里。")
		return
	var sort_button := CheckButton.new()
	sort_button.text = "按战力从高到低"
	sort_button.add_theme_color_override("font_color", Color("fff0c0"))
	sort_button.button_pressed = _by_power
	sort_button.toggled.connect(_sort_contacts)
	%Details.add_child(sort_button)
	if _by_power:
		people.sort_custom(func(a, b): return CombatPowerCalculator.get_total(a) > CombatPowerCalculator.get_total(b))
	for person in people:
		var rel := RelationshipManager.get_record(_world, _hero.character_id, person.character_id)
		var row := HBoxContainer.new()
		_card().add_child(row)
		row.add_child(ui_button(person.name, panel_host.open_character_profile.bind(_world.world_id, person.character_id), 105, 30))
		var stats := _label("  战力 %d    好感 %d    信任 %d    敌意 %d" % [CombatPowerCalculator.get_total(person), rel.get("affection", 0), rel.get("trust", 0), rel.get("hostility", 0)], INK, 14)
		stats.size_flags_horizontal = SIZE_EXPAND_FILL
		stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(stats)

func _sort_contacts(enabled: bool) -> void:
	_by_power = enabled
	refresh_live_data()
