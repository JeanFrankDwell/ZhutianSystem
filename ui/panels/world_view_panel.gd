class_name WorldViewPanel
extends WorldPageView
## 世界观察与山河全图：固定按钮、地图槽和列表容器由场景持有，运行时只绑定页面数据。

var sp: Control
var world_id: String = ""
var selected_region_id: String = ""
var region_info_label: Label = null
var _presenter: RefCounted
var _bound: bool = false
var _show_map := false
var _return_scene: Button
var _atlas_mode: bool = false
var _map_control: RegionMapControl
var _map_host_id: String = ""
var _atlas_map_control: RegionMapControl
var _atlas_world_id: String = ""
var _host_id: String = ""
var _friend_page_key: String = ""
var _last_view: Dictionary = {}

func setup(panel_host_value: Control, wid: String = "", selected_region: String = "") -> void:
	panel_host = panel_host_value
	sp = panel_host_value
	world_id = wid
	selected_region_id = selected_region
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_presenter = load("res://ui/presenters/world_view_presenter.gd").new(
		sp.world_manager, sp.system_manager, sp.quest_manager, sp.session, sp.ascension_manager
	)
	region_info_label = %RegionInfoLabel
	_bind_once()
	refresh()

func build_page() -> void:
	refresh()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	refresh()

func _bind_once() -> void:
	if _bound:
		return
	_bound = true
	%LocationView.map_requested.connect(_set_map_mode.bind(true))
	%ReturnMainButton.pressed.connect(func() -> void: sp._on_return_main_pressed())
	%DeployButton.pressed.connect(func() -> void: sp._on_world_view_deploy_pressed(world_id))
	for button in [%HostStatusButton, %HostBookButton]:
		button.pressed.connect(func() -> void: sp.open_host_status(world_id))
	%CharacterProfileButton.pressed.connect(func() -> void: sp.open_character_profile(world_id, _host_id))
	%RelationshipButton.pressed.connect(func() -> void: sp.open_relationship_graph(world_id, _host_id))
	%TimelineButton.pressed.connect(func() -> void: sp.open_event_timeline(world_id, "all"))
	%CommunicationButton.pressed.connect(func() -> void: sp.open_system_communication(world_id, _host_id))
	%QuestEditorButton.pressed.connect(func() -> void: sp.open_quest_editor(world_id, _host_id))
	%AISettingsButton.pressed.connect(func() -> void: sp.open_ai_settings())
	%AtlasButton.pressed.connect(func() -> void: sp.open_atlas())
	%ChaptersButton.pressed.connect(func() -> void: sp.open_chapters())
	%IntelButton.pressed.connect(func() -> void: sp.open_world_intel(world_id))
	%PollutionButton.pressed.connect(func() -> void: sp.open_world_pollution(world_id))
	%EndingButton.pressed.connect(func() -> void: sp.open_world_ending(world_id))
	%ArtifactButton.pressed.connect(func() -> void: sp.open_artifact_collection())
	%KillListButton.pressed.connect(func() -> void: sp.open_peak_kill_list(world_id, _host_id))
	%MoreEventsButton.pressed.connect(func() -> void: sp.open_event_timeline(world_id, "all"))
	%AscensionButton.pressed.connect(func() -> void: sp.open_ascension_platform())
	%CollapseAtlasButton.pressed.connect(func() -> void: sp.open_world_view(world_id))
	%LocateHostButton.pressed.connect(_locate_host)
	%PrevFriendsButton.pressed.connect(_change_friend_page.bind(-1))
	%NextFriends.pressed.connect(_change_friend_page.bind(1))
	%ClaimedToggleButton.pressed.connect(_toggle_claimed)

func _set_map_mode(enabled: bool) -> void:
	_show_map = enabled
	refresh()

func refresh() -> void:
	if sp == null or _presenter == null:
		return
	var current_world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = current_world.focus_host() if current_world != null else null
	_friend_page_key = "%s/%s/%s" % [str(current_world.seed), current_world.world_id, host.character_id] if current_world != null and host != null else ""
	if _last_view.is_empty() and host != null and selected_region_id != host.location_id:
		_show_map = current_world.seen_region(selected_region_id)
	if not _atlas_mode and not _show_map and host != null:
		selected_region_id = host.location_id
	var requested_page: int = int(sp.friend_pages.get(_friend_page_key, 0))
	var data: Dictionary = _presenter.overview(world_id, selected_region_id, requested_page, bool(sp.rewards_expanded))
	_last_view = data
	_host_id = str(data.get("host_id", ""))
	if bool(data.get("exists", false)):
		selected_region_id = str(data.get("selected_region_id", selected_region_id))
		sp._selected_region_id = selected_region_id
		sp._title_label.text = str(data.get("title", "世界观察"))
		sp._subtitle_label.text = str(data.get("subtitle", ""))
	else:
		sp._title_label.text = "世界观察"
		sp._subtitle_label.text = ""
	if _atlas_mode:
		_refresh_atlas(data)
	else:
		_refresh_overview(data)

func _refresh_overview(data: Dictionary) -> void:
	%PrimaryActions.visible = true
	%SecondaryActions.visible = true
	%AtlasActions.visible = false
	%AtlasContent.visible = false
	%BodyRow.visible = true
	if not bool(data.get("exists", false)):
		%RegionInfoLabel.text = str(data.get("region_text", "世界不存在或已被移除。"))
		%LocationView.hide()
		_clear(%FollowList)
		_clear(%MapSlot)
		_map_control = null
		_clear(%FriendGrid)
		%FriendEmptyLabel.visible = true
		%FriendNav.visible = false
		_clear(%EventList)
		%LatestDayLabel.visible = false
		%LatestStoryLabel.visible = false
		_clear(%DuelBox)
		%AscensionSection.visible = false
		%ChronicleSection.visible = false
		%KillListButton.visible = false
		_clear(%HostCardSlot)
		_clear(%QuestList)
		%QuestEmptyLabel.visible = true
		%ClaimedToggleButton.visible = false
		%ClaimedSummaryLabel.visible = false
		_clear(%ClaimedList)
		return
	var world: WorldInstance = data["world"]
	var host: CharacterInstance = data.get("host", null)
	%DeployButton.visible = host == null
	for button in [%HostStatusButton, %HostBookButton, %CharacterProfileButton, %RelationshipButton, %TimelineButton, %CommunicationButton, %QuestEditorButton]:
		button.visible = host != null
	%MoreEventsButton.visible = host != null
	%ChaptersButton.visible = host != null
	var kill_summary: Dictionary = data.get("peak_kill_list", {}) if typeof(data.get("peak_kill_list", {})) == TYPE_DICTIONARY else {}
	%KillListButton.visible = bool(kill_summary.get("visible", false))
	if %KillListButton.visible:
		%KillListButton.text = "飞升击杀名单（%d）" % int(kill_summary.get("count", 0))
	%RegionInfoLabel.text = str(data.get("region_text", ""))
	_rebuild_follow_rows(data.get("follow", []))
	_refresh_map(world, host)
	_rebuild_friends(data)
	_refresh_feed(world, host, data)
	_rebuild_duel(world, host, data.get("duel", {}))
	_rebuild_host(world, host, data.get("host_lines", []))
	_refresh_ascension(data.get("ascension", {}))
	_refresh_chronicle(world, data.get("chronicle", {}))
	_rebuild_quests(data)

func _refresh_atlas(data: Dictionary) -> void:
	%PrimaryActions.visible = false
	%SecondaryActions.visible = false
	%AtlasActions.visible = true
	%AtlasContent.visible = true
	%BodyRow.visible = false
	var world: WorldInstance = data.get("world", null)
	if world == null:
		%AtlasRegionLabel.text = str(data.get("region_text", "世界不存在或已被移除。"))
		return
	var host: CharacterInstance = world.focus_host()
	sp._title_label.text = "%s · 山河全图" % world.name
	sp._subtitle_label.text = "金色为宿主所在  ·  虚线为已知路径  ·  问号为未踏足的岔路"
	if host != null and not world.seen_region(selected_region_id):
		selected_region_id = host.location_id
	%LocateHostButton.visible = host != null
	%LocateHostButton.text = "定位%s" % host.name if host != null else "定位宿主"
	%AtlasSummary.text = "  已到访 %d 处   ·   第 %d 天" % [host.visited_regions.size(), world.world_time] if host != null else ""
	if _atlas_map_control == null or _atlas_world_id != world.world_id:
		_clear(%AtlasMapSlot)
		_atlas_map_control = RegionMapControl.new()
		_atlas_map_control.name = "Atlas"
		_atlas_map_control.custom_minimum_size = Vector2(1000, 416)
		_atlas_map_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		%AtlasMapSlot.add_child(_atlas_map_control)
		_atlas_map_control.setup(world, sp.map_motion, true)
		_atlas_map_control.region_clicked.connect(select_region)
		_atlas_world_id = world.world_id
	_atlas_map_control.select_region(selected_region_id)
	%AtlasRegionLabel.text = str(data.get("region_text", ""))

func _refresh_map(world: WorldInstance, host: CharacterInstance) -> void:
	var host_id: String = host.character_id if host != null else ""
	if _map_control == null or _map_control.world != world or _map_host_id != host_id:
		_clear(%MapSlot)
		_map_control = RegionMapControl.new()
		_map_control.name = "WorldMap"
		_map_control.custom_minimum_size = Vector2(540, 354)
		_map_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map_control.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		%MapSlot.add_child(_map_control)
		_map_control.setup(world, sp.map_motion, false)
		_map_control.region_clicked.connect(select_region)
		_return_scene = Button.new()
		_return_scene.name = "ReturnScene"
		_return_scene.text = "宿主现场"
		_return_scene.position = Vector2(10, 8)
		_return_scene.custom_minimum_size = Vector2(94, 38)
		_return_scene.pressed.connect(_set_map_mode.bind(false))
		_map_control.add_child(_return_scene)
		_map_control.expand_requested.connect(func() -> void: sp.open_atlas())
		_map_host_id = host_id
	var available: bool = %LocationView.observe(world, host)
	_return_scene.visible = available
	%LocationView.visible = available and not _show_map
	%MapSlot.visible = not %LocationView.visible
	_map_control.sync_travel()
	_map_control.select_region(selected_region_id)
	_map_control.queue_redraw()

func _rebuild_follow_rows(rows: Array) -> void:
	_clear(%FollowList)
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var character_id: String = str(row.get("id", ""))
		var button: Button = ui_button("跟随" + str(row.get("name", "")), _follow.bind(character_id), 105, 32)
		%FollowList.add_child(button)

func _rebuild_friends(data: Dictionary) -> void:
	_clear(%FriendGrid)
	var host: CharacterInstance = data.get("host", null)
	var rows: Array = data.get("friends", [])
	var total: int = int(data.get("friend_total", 0))
	%FriendsHeader.visible = host != null
	%FriendsHeader.text = "萍水相逢 · 已结识 %d 人" % total
	%FriendEmptyLabel.visible = host != null and rows.is_empty()
	%FriendNav.visible = host != null and int(data.get("friend_pages", 1)) > 1
	%FriendsPageLabel.text = "  第 %d / %d 页  " % [int(data.get("friend_page", 0)) + 1, int(data.get("friend_pages", 1))]
	%PrevFriendsButton.disabled = int(data.get("friend_page", 0)) == 0
	%NextFriends.disabled = int(data.get("friend_page", 0)) >= int(data.get("friend_pages", 1)) - 1
	var world: WorldInstance = data.get("world", null)
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var friend: CharacterInstance = row.get("character", null)
		if friend == null or world == null:
			continue
		var column := VBoxContainer.new()
		var portrait := PortraitView.create_for_character(friend, world, Vector2(80, 93))
		portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(portrait)
		column.add_child(ui_button(friend.name, sp.open_character_profile.bind(world_id, friend.character_id), 112, 28))
		%FriendGrid.add_child(column)
	if host != null:
		sp.friend_pages[_friend_page_key] = int(data.get("friend_page", 0))

func _refresh_feed(world: WorldInstance, host: CharacterInstance, data: Dictionary) -> void:
	_clear(%EventList)
	var scribe: Dictionary = data.get("scribe_summary", {})
	if bool(scribe.get("visible", false)):
		%EventList.add_child(ui_label("世界书记官（第 %d 天）：%s" % [maxi(1, int(scribe.get("day", 0))), str(scribe.get("text", ""))], 12, Color(0.78, 0.82, 0.66)))
	var events: Array = data.get("events", [])
	sp.sync_journey(world, host, {} if events.is_empty() else events[0])
	%LatestDayLabel.visible = not events.is_empty()
	%LatestStoryLabel.visible = not events.is_empty()
	if events.is_empty():
		%LatestDayLabel.text = ""
		%LatestStoryLabel.text = ""
		%EventList.add_child(ui_label("投放系统后，宿主的经历会记录在这里。" if host == null else "尚无事件记录。", 13))
		return
	var latest: Dictionary = events[0]
	%LatestDayLabel.text = "最新   ·   第 %d 天" % maxi(1, int(latest.get("world_time", 0)))
	%LatestStoryLabel.text = world.story_text(latest)
	%LatestStoryLabel.tooltip_text = %LatestStoryLabel.text
	%LatestDayLabel.add_theme_stylebox_override("normal", sp.journey_style())
	%LatestStoryLabel.add_theme_stylebox_override("normal", sp.journey_style())
	for index in range(1, events.size()):
		%EventList.add_child(_build_event_row(world, events[index]))

func _rebuild_duel(world: WorldInstance, host: CharacterInstance, duel: Dictionary) -> void:
	_clear(%DuelBox)
	if not bool(duel.get("visible", false)) or host == null:
		%DuelBox.visible = false
		return
	%DuelBox.visible = true
	%DuelBox.add_child(ui_label(str(duel.get("title", "")), 13, PixelTheme.GOLD))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	%DuelBox.add_child(row)
	var battle = sp._get_battle_panel()
	if bool(duel.get("can_practice", false)):
		row.add_child(ui_label("镜中切磋", 13, PixelTheme.PAPER, false))
		for school in ["sword", "body", "mage", "poison"]:
			var practice_button: Button = ui_button(SkillDefinition.get_school_name(school),
				battle.practice.bind(world, host, school), 70, 30)
			practice_button.tooltip_text = "与同境界镜像演练，不消耗道具或生命"
			row.add_child(practice_button)
	var replay_id: String = str(duel.get("replay_battle_id", ""))
	if replay_id != "":
		var replay_button: Button = ui_button("回看交锋", battle.open_replay.bind(world_id, replay_id), 94, 30)
		replay_button.tooltip_text = str(duel.get("replay_tooltip", ""))
		row.add_child(replay_button)

func _rebuild_host(world: WorldInstance, host: CharacterInstance, lines: Array) -> void:
	_clear(%HostCardSlot)
	if host == null:
		%HostCardSlot.add_child(ui_label(str(lines[0]) if not lines.is_empty() else "尚未投放系统。", 13))
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var portrait := PortraitView.create_for_character(host, world, Vector2(102, 119))
	portrait.show_power_badge(CombatPowerCalculator.get_total(host))
	row.add_child(portrait)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	for index in range(lines.size()):
		var color: Color = Color(0.98, 0.88, 0.60) if index == 0 else (Color(0.80, 0.86, 0.88) if index >= lines.size() - 2 else Color(0.84, 0.90, 0.88))
		info.add_child(ui_label(str(lines[index]), 15 if index == 0 else (11 if index == lines.size() - 1 else 12), color))
	var thought: Dictionary = _last_view.get("thought", {})
	if bool(thought.get("visible", false)):
		info.add_child(ui_label("此刻所想：%s" % str(thought.get("text", "")), 13, Color(0.99, 0.93, 0.72)))
	var last_decision: Dictionary = _last_view.get("last_decision", {})
	if not last_decision.is_empty():
		var dtext := "最近抉择（第 %d 天）：%s" % [maxi(1, int(last_decision.get("day", 0))), str(last_decision.get("label", ""))]
		var dreason := str(last_decision.get("reason", ""))
		if dreason != "":
			dtext += "——“%s”" % dreason
		info.add_child(ui_label(dtext, 12, Color(0.86, 0.90, 0.80)))
	var realm_logs: Array = _last_view.get("realm_logs", [])
	if not realm_logs.is_empty():
		var latest_log: Dictionary = realm_logs[realm_logs.size() - 1]
		var log_text := str(latest_log.get("text", ""))
		if log_text.length() > 64:
			log_text = log_text.substr(0, 64) + "…"
		info.add_child(ui_label("境界纪事 · %s（第 %d 天）：%s" % [str(latest_log.get("realm_name", "")), maxi(1, int(latest_log.get("day", 0))), log_text], 12, Color(0.86, 0.90, 0.80)))
	var template: WorldDefinition = sp.world_manager.get_world_definition(world)
	var item_power: int = ItemCatalog.get_inventory_power_bonus(host.inventory)
	info.add_child(sp._make_rich_label("所习招式（%d 式 · 按品阶着色）：%s" % [
		host.combat_skills.size(), SkillDefinition.format_skill_list_bbcode(host.combat_skills, true, "  "),
	], 12))
	info.add_child(ui_label("背包明细（道具/丹药/符箓/功法/法宝 ｜ 战力加成 +%d）：" % item_power, 12, Color(0.92, 0.84, 0.64)))
	info.add_child(sp._make_rich_label(ItemCatalog.format_inventory_bbcode(host.inventory, template, 12), 12))
	info.add_child(ui_label("身份：%s ｜ 势力职阶：%s ｜ 声望 %d ｜ 系统通讯/任务可在上方入口打开" % [
		host.identity_name(), host.status_name(), host.reputation,
	], 11, Color(0.72, 0.82, 0.86)))
	row.add_child(info)
	%HostCardSlot.add_child(ui_card([row], 8))

func _refresh_ascension(summary: Dictionary) -> void:
	var visible_now: bool = bool(summary.get("visible", false))
	%AscensionSection.visible = visible_now
	if not visible_now:
		return
	%AscensionTitle.text = str(summary.get("title", "飞升之路"))
	%AscensionBody.text = str(summary.get("body", ""))

func _refresh_chronicle(world: WorldInstance, chronicle: Dictionary) -> void:
	var visible_now: bool = not chronicle.is_empty()
	%ChronicleSection.visible = visible_now
	if not visible_now:
		return
	var label: String = "   ·   模型生成" if _show_ai_source() and chronicle.has("ai_narrative") else ""
	%ChronicleTitle.text = "命书 · 第 %d 天%s" % [maxi(1, int(chronicle.get("world_time", 0))), label]
	%ChronicleBody.text = world.story_text(chronicle)

func _rebuild_quests(data: Dictionary) -> void:
	_clear(%QuestList)
	_clear(%ClaimedList)
	var quests: Array = data.get("quests", [])
	%QuestEmptyLabel.visible = quests.is_empty()
	for raw in quests:
		if typeof(raw) == TYPE_DICTIONARY:
			%QuestList.add_child(_quest_card(raw))
	var claimed: Array = data.get("claimed", [])
	%ClaimedToggleButton.visible = not claimed.is_empty()
	%ClaimedToggleButton.text = ("收起" if bool(data.get("claimed_expanded", false)) else "展开") + "已领奖励（%d）" % claimed.size()
	var expanded: bool = bool(data.get("claimed_expanded", false))
	%ClaimedSummaryLabel.visible = not claimed.is_empty() and not expanded
	%ClaimedSummaryLabel.text = "、".join(claimed.map(func(row): return str(row.get("name", "")))) if not claimed.is_empty() else ""
	if expanded:
		for raw in claimed:
			if typeof(raw) == TYPE_DICTIONARY:
				%ClaimedList.add_child(_quest_card(raw))

func _quest_card(row: Dictionary) -> PanelContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(ui_label(str(row.get("main", "")), 14,
		Color(0.98, 0.88, 0.60) if bool(row.get("active", false)) else Color(0.84, 0.88, 0.86)))
	var detail: Label = ui_label(str(row.get("detail", "")), 12, Color(0.80, 0.86, 0.86))
	box.add_child(detail)
	var hint: String = str(row.get("hint", ""))
	if hint != "":
		box.add_child(ui_label(hint, 11, Color(0.66, 0.80, 0.88)))
	return ui_card([box], 6)

func _build_event_row(world: WorldInstance, event: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var time_label: Label = ui_label("第 %d 天" % maxi(1, int(event.get("world_time", 0))), 13, Color(0.62, 0.74, 0.86), false)
	time_label.custom_minimum_size = Vector2(84, 0)
	row.add_child(time_label)
	var event_type: String = str(event.get("event_type", ""))
	var highlight: bool = event_type in ["faith_return", "quest_completed", "realm_breakthrough",
		"world_connected", "world_discovered", "special_checkin"] or int(MemoryManager._importance_for(event_type)) >= 70
	var text_label: Label = ui_label(world.story_text(event), 14,
		Color(1.0, 0.88, 0.58) if highlight else Color(0.86, 0.88, 0.86))
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.max_lines_visible = 2
	text_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text_label.tooltip_text = text_label.text
	text_label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(text_label)
	return row

func _change_friend_page(step: int) -> void:
	if _friend_page_key == "":
		return
	var current: int = int(sp.friend_pages.get(_friend_page_key, 0))
	sp.friend_pages[_friend_page_key] = maxi(0, current + step)
	refresh()

func _toggle_claimed() -> void:
	sp.rewards_expanded = not bool(sp.rewards_expanded)
	refresh()

func _follow(character_id: String) -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	if world == null or not sp.session.request_focus_host(world.world_id, character_id):
		sp._set_status("无法跟随该人物：仅可观察已绑定且未飞升的宿主", true)
		return
	sp._request_opening_current()
	sp._selected_region_id = ""
	sp._selected_host_id = character_id
	sp._selected_character_id = character_id
	selected_region_id = ""
	refresh()

func select_region(region_id: String) -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	if world == null or not world.seen_region(region_id):
		return
	if not _atlas_mode:
		_show_map = true
	selected_region_id = region_id
	sp._selected_region_id = region_id
	refresh()

func _locate_host() -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.focus_host() if world != null else null
	if host != null:
		select_region(host.location_id)

func show_atlas() -> void:
	_atlas_mode = true
	refresh()

func _build_region_info_text(world: WorldInstance, _template: WorldDefinition, id: String) -> String:
	if _presenter == null:
		_presenter = load("res://ui/presenters/world_view_presenter.gd").new(
			sp.world_manager, sp.system_manager, sp.quest_manager, sp.session, sp.ascension_manager
		)
	return _presenter.region_info_text(world, id)

func _show_ai_source() -> bool:
	var ai := sp.get_node_or_null("../../../AIServiceClient")
	return ai != null and bool(ai.get_config().get("show_ai_source", false))

func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
