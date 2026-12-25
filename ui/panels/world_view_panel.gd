class_name WorldViewPanel
extends VBoxContainer
## 世界观察面板（独立脚本）：增强区域地图、宿主状态、系统任务、事件预览与各功能面板入口。
## 只读展示，通过 GameState.request_return_to_main_world 等入口操作，不直接改核心状态。

var sp: Control
var world_id: String = ""
var selected_region_id: String = ""
var region_info_label: Label = null

func setup(panel_host: Control, wid: String, selected_region: String = "") -> void:
	sp = panel_host
	world_id = wid
	selected_region_id = selected_region
	add_theme_constant_override("separation", 8)

func refresh() -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	if world == null:
		sp._title_label.text = "世界观察"
		sp._subtitle_label.text = ""
		add_child(sp._make_label("世界不存在或已被移除。", 14, Color(0.96, 0.60, 0.52)))
		return
	var template: WorldDefinition = sp.world_manager.get_world_definition(world)
	var host_any: CharacterInstance = world.focus_host()
	sp._title_label.text = "%s · %d 星世界" % [world.name, world.stars]
	sp._subtitle_label.text = "第 %d 天    ·    %s    ·    已回流 %d 信仰" % [maxi(1,world.world_time), "尚未投放" if host_any == null else host_any.name + "的旅程",world.faith_contribution]
	sp._subtitle_label.text += "    ·    本界上限 " + template.get_realm_name(world.get_realm_limit())
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_row.add_child(sp._make_button("返回主世界", sp._on_return_main_pressed, 120, 32))
	if host_any == null:
		top_row.add_child(sp._make_button("投放系统", sp._on_world_view_deploy_pressed.bind(world.world_id), 100, 32))
	if host_any != null:
		var focus_cid := host_any.character_id
		top_row.add_child(sp._make_button("人物档案", func(): sp.open_character_profile(world_id, focus_cid), 96, 32))
		top_row.add_child(sp._make_button("关系网络", func(): sp.open_relationship_graph(world_id, focus_cid), 96, 32))
		top_row.add_child(sp._make_button("人生时间线", func(): sp.open_event_timeline(world_id), 110, 32))
		top_row.add_child(sp._make_button("系统通讯", func(): sp.open_system_communication(world_id, focus_cid), 96, 32))
		top_row.add_child(sp._make_button("任务编辑器", func(): sp.open_quest_editor(world_id, focus_cid), 106, 32))
	top_row.add_child(sp._make_button("AI设置", func(): sp.open_ai_settings(), 82, 32))
	add_child(top_row)
	var top_row2 := HBoxContainer.new()
	top_row2.add_theme_constant_override("separation", 8)
	if host_any!=null:
		var chapters:Button = sp._make_button("浮生录",sp.open_chapters,90,32)
		chapters.name="Chapters"
		chapters.add_theme_color_override("font_color",PixelTheme.GOLD)
		top_row2.add_child(chapters)
	top_row2.add_child(sp._make_button("世界情报", func(): sp.open_world_intel(world.world_id), 96, 32))
	top_row2.add_child(sp._make_button("污染面板", func(): sp.open_world_pollution(world.world_id), 96, 32))
	top_row2.add_child(sp._make_button("世界终局", func(): sp.open_world_ending(world.world_id), 96, 32))
	top_row2.add_child(sp._make_button("神器收藏", func(): sp.open_artifact_collection(), 96, 32))
	for hero in world.characters:
		if not hero.is_competitor and hero.system_id != "" and hero != host_any and not hero.ascended:
			top_row2.add_child(sp._make_button("跟随" + hero.name, _follow.bind(world, hero.character_id), 105, 32))
	add_child(top_row2)
	add_child(sp._make_separator())

	# 主体：左区域地图 + 右宿主与任务
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	add_child(body)
	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(540, 0)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 6)
	body.add_child(left_col)
	var map_control := RegionMapControl.new()
	map_control.custom_minimum_size = Vector2(540, 354)
	map_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_control.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	map_control.setup(world,sp.map_motion)
	if selected_region_id == "" and host_any != null:
		selected_region_id = host_any.location_id
	if selected_region_id != "":
		map_control.select_region(selected_region_id)
	map_control.region_clicked.connect(sp._on_region_clicked)
	map_control.expand_requested.connect(sp.open_atlas)
	left_col.add_child(map_control)
	region_info_label = sp._make_label(_build_region_info_text(world, template, selected_region_id), 12, Color(0.82, 0.88, 0.90))
	region_info_label.custom_minimum_size = Vector2(0, 82)
	region_info_label.add_theme_stylebox_override("normal", PixelTheme.card_box(8))
	region_info_label.name = "RegionInfoLabel"
	left_col.add_child(region_info_label)
	if host_any != null:
		var friends := world.known_people()
		left_col.add_child(sp._make_section("萍水相逢 · 已结识 %d 人" % (friends.size()-1)))
		if friends.size() < 2:
			left_col.add_child(sp._make_label("旅途才刚开始，遇见的人会留在这里。",13))
		else:
			var portraits := GridContainer.new()
			portraits.columns = 4
			portraits.add_theme_constant_override("h_separation", 12)
			left_col.add_child(portraits)
			var page_key := str(world.seed)+"/"+world_id+"/"+host_any.character_id
			var pages := ceili((friends.size()-1)/8.0)
			var page := clampi(sp.friend_pages.get(page_key,0),0,pages-1)
			if pages>1:
				var nav := HBoxContainer.new()
				var prev: Button = sp._make_button("上一页",_friend_page.bind(page_key,page-1),86,28)
				var next: Button = sp._make_button("下一页",_friend_page.bind(page_key,page+1),86,28)
				prev.disabled = page==0
				next.disabled = page==pages-1
				next.name = "NextFriends"
				nav.add_child(prev)
				nav.add_child(sp._make_label("  第 %d / %d 页  " % [page+1,pages],14,PixelTheme.GOLD,false))
				nav.add_child(next)
				left_col.add_child(nav)
				left_col.move_child(nav,portraits.get_index())
			for i in range(1+page*8,mini(friends.size(),9+page*8)):
				var friend: CharacterInstance = friends[i]
				var col := VBoxContainer.new()
				var portrait := PortraitView.create_for_character(friend,world,Vector2(80,93))
				portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				col.add_child(portrait)
				col.add_child(sp._make_button(friend.name, sp.open_character_profile.bind(world_id,friend.character_id),112,28))
				portraits.add_child(col)

	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(520, 0)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	body.add_child(right_col)
	var events := world.journey_events(host_any)
	_build_feed(world, host_any, events, right_col)
	if host_any != null:
		right_col.add_child(_duels(world,host_any))
	right_col.add_child(sp._make_section("宿主状态"))
	var quests: Array = []
	if host_any == null:
		right_col.add_child(sp._make_label("投放一个系统后，宿主走过的地方会逐一出现在地图上。"))
	else:
		right_col.add_child(sp._make_card(_build_host_card_children(world, template, host_any), 8))
		if host_any.realm >= world.get_realm_limit() and not host_any.ascended:
			var res: Dictionary = sp.ascension_manager.evaluate_host(world.world_id, host_any.character_id)
			var lines: Array = []
			if sp.ascension_manager.get_platform_level() <= 0:
				lines.append(sp._make_label("已至%s最高境界。建造飞升台后，可在此发出接引邀请（主神殿 Lv.2 解锁）。" % world.name, 13, Color(0.96, 0.86, 0.58)))
			elif bool(res.get("eligible", false)):
				lines.append(sp._make_label("飞升资格已备（%s 级）。发出邀请后，宿主会自行决定去留。" % str(res.get("rank", "A")), 13, Color(0.76, 0.92, 0.82)))
			else:
				lines.append(sp._make_label("尚缺：" + "；".join(res.get("reasons", [])), 13, Color(0.94, 0.80, 0.62)))
			lines.append(sp._make_button("前往飞升台", sp.open_ascension_platform, 140, 32))
			right_col.add_child(sp._make_section("飞升之路"))
			right_col.add_child(sp._make_card(lines, 8))
		var latest: Dictionary = {}
		for i in range(events.size()-1,-1,-1):
			var ev: Dictionary = events[i]
			if ev.has("ai_narrative") or ev.event_type in ["trail_discovered","system_bound","host_intent","realm_breakthrough","character_meeting","battle_result","master_injured","last_ferry"]:
				latest = ev
				break
		if not latest.is_empty():
			right_col.add_child(sp._make_section("命书 · 第 %d 天%s" % [maxi(1,int(latest.world_time)), "   AI 续写" if latest.has("ai_narrative") or latest.event_type == "host_intent" else ""]))
			right_col.add_child(sp._make_card([sp._make_label(world.story_text(latest), 14, PixelTheme.PAPER)], 10))
		quests = sp.quest_manager.get_quests_for_host(world.world_id,host_any.character_id)
		quests.sort_custom(func(a,b): return a.state == "active" and b.state != "active")
	right_col.add_child(sp._make_section("系统任务"))
	if quests.is_empty():
		right_col.add_child(sp._make_label("暂无系统任务（投放系统后自动生成）。", 13, Color(0.74, 0.78, 0.82)))
	else:
		var claimed := []
		var titles := PackedStringArray()
		for q in quests:
			if q.state == "rewarded":
				claimed.append(q)
				titles.append(sp.quest_manager.get_quest_title(q))
			else:
				right_col.add_child(sp._make_card([_build_quest_row(world, q)], 6))
		if not claimed.is_empty():
			var toggle: Button = sp._make_button(("收起" if sp.rewards_expanded else "展开") + "已领奖励（%d）" % claimed.size(), sp.toggle_rewards, 160, 30)
			right_col.add_child(toggle)
			if sp.rewards_expanded:
				for q in claimed:
					right_col.add_child(sp._make_card([_build_quest_row(world, q)], 6))
			else:
				var summary: Label = sp._make_label("、".join(titles), 12, Color("91a7bf"), false)
				summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				summary.clip_text = true
				right_col.add_child(summary)

func _build_feed(world: WorldInstance, host: CharacterInstance, events: Array, column: VBoxContainer) -> void:
	var heading := HBoxContainer.new()
	heading.add_child(sp._make_label("人生事件时间线", 18, PixelTheme.GOLD, false, true))
	if host != null:
		heading.add_child(sp._make_button("更多记录", sp.open_event_timeline.bind(world_id, "all"), 100, 28))
	column.add_child(heading)
	var recent := []
	for i in range(events.size() - 1, -1, -1):
		var ev = events[i]
		if ev is Dictionary and sp.journey_worthy(ev):
			recent.append(ev)
			if recent.size() == 6:
				break
	sp.sync_journey(world,host,{} if recent.is_empty() else recent[0])
	if recent.is_empty():
		column.add_child(sp._make_label("投放系统后，宿主的经历会记录在这里。" if host == null else "尚无事件记录。"))
		return
	var first: Dictionary = recent[0]
	var day: Label = sp._make_label("最新   ·   第 %d 天" % maxi(1, int(first.world_time)), 14, PixelTheme.JADE)
	var story: Label = sp._make_label(world.story_text(first), 16, PixelTheme.PAPER)
	_limit_preview(story, 3)
	var lead: PanelContainer = sp._make_card([day, story])
	lead.add_theme_stylebox_override("panel", sp.journey_style())
	column.add_child(lead)
	for index in range(1, recent.size()):
		column.add_child(_build_event_row(recent[index]))
	column.add_child(sp._make_separator())

func _limit_preview(label: Label, lines: int) -> void:
	label.max_lines_visible = lines
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = label.text
	label.mouse_filter = Control.MOUSE_FILTER_PASS

func _friend_page(key:String,page:int) -> void:
	sp.friend_pages[key] = page
	sp._refresh_content()

func _follow(world: WorldInstance, id: String) -> void:
	world.world_flags.focus_host = id
	sp._selected_region_id = ""
	sp._selected_host_id = id
	sp._selected_character_id = id
	sp._refresh_content()

func _build_host_card_children(world: WorldInstance, template: WorldDefinition, host: CharacterInstance) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var portrait := PortraitView.create_for_character(host, world, Vector2(102, 119))
	portrait.show_power_badge(CombatPowerCalculator.get_total(host))
	row.add_child(portrait)
	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 3)
	var realm_name: String = template.get_realm_name(host.realm) if template != null else "未知"
	var required: int = template.get_realm_required_progress(host.realm) if template != null else 100
	var talent_name: String = str(host.talent.get("name", "凡骨"))
	info_col.add_child(sp._make_label("%s ｜ %d 岁 ｜ %s ｜ 性格：%s" % [host.name, host.age, host.identity_name(), host.personality], 15, Color(0.98, 0.88, 0.60), true))
	info_col.add_child(sp._make_label(CombatPowerCalculator.get_detail_text(host), 13, Color(0.96, 0.80, 0.45), true))
	info_col.add_child(sp._make_label("天赋：%s ｜ 境界：%s（修为 %d / %d）｜ 健康 %d / 100" % [talent_name, realm_name, host.cultivation_progress, required, host.health], 13, Color(0.84, 0.90, 0.88)))
	info_col.add_child(sp._make_label("所在地：%s ｜ 当前行动：%s ｜ 状态：%s" % [
		world.get_region_name(host.location_id), HostBehavior.get_action_name(str(host.action_state)),
		"存活" if host.alive else "已故",
	], 13, Color(0.78, 0.90, 0.94)))
	info_col.add_child(sp._make_label("个人目标：%s" % "、".join(host.personal_goals), 12, Color(0.84, 0.86, 0.84)))
	var system: SystemInstance = sp.system_manager.get_system(host.system_id)
	if system != null:
		var anames: Array[String] = []
		for aid in system.affixes:
			anames.append(sp.system_manager.get_affix_name(str(aid)))
		info_col.add_child(sp._make_label("绑定系统：%s（%s）｜ 词条：%s ｜ 信任度：%d" % [
			sp.system_manager.get_system_name(system.system_type_id), system.personality,
			"、".join(anames) if not anames.is_empty() else "无", host.system_trust,
		], 13, Color(0.74, 0.90, 0.84)))
	info_col.add_child(sp._make_label("签到：累计 %d 次 ｜ 连续 %d 天 ｜ 突破 %d 次 ｜ 到访区域 %d 处" % [
		host.checkin_total, host.checkin_streak, host.breakthrough_count, host.visited_regions.size(),
	], 12, Color(0.80, 0.84, 0.88)))
	var item_power: int = ItemCatalog.get_inventory_power_bonus(host.inventory)
	info_col.add_child(sp._make_rich_label("所习招式（%d 式 · 按品阶着色）：%s" % [host.combat_skills.size(), SkillDefinition.format_skill_list_bbcode(host.combat_skills, true, "  ")], 12))
	info_col.add_child(sp._make_label("背包明细（道具/丹药/符箓/功法/法宝 ｜ 战力加成 +%d）：" % item_power, 12, Color(0.92, 0.84, 0.64), true))
	info_col.add_child(sp._make_rich_label(ItemCatalog.format_inventory_bbcode(host.inventory, template, 12), 12))
	info_col.add_child(sp._make_label("身份：%s ｜ 势力职阶：%s ｜ 声望 %d ｜ 系统通讯/任务可在上方入口打开" % [host.identity_name(), host.status_name(), host.reputation], 11, Color(0.72, 0.82, 0.86)))
	row.add_child(info_col)
	return [row]

func _build_quest_row(world: WorldInstance, quest: Dictionary) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var is_player: bool = str(quest.get("source", "")) == sp.quest_manager.SOURCE_PLAYER
	var def: Dictionary = sp.quest_manager.get_quest_definition(str(quest.get("quest_id", "")))
	var qname: String = sp.quest_manager.get_quest_title(quest) if is_player else str(def.get("name", "任务"))
	var state: String = str(quest.get("state", ""))
	var state_text: String = state
	match state:
		"available": state_text = "可接取"
		"offered": state_text = "待宿主决定"
		"active": state_text = "进行中"
		"completed": state_text = "已完成（结算中）"
		"rewarded": state_text = "已领取奖励"
		"failed": state_text = "已失败"
		"declined": state_text = "宿主已拒绝（预留已退）"
		"cancelled": state_text = "玩家已取消（预留已退）"
	var main_label := Label.new()
	main_label.text = "「%s」%s%s" % [qname, state_text, "【玩家任务】" if is_player else ""]
	main_label.add_theme_font_size_override("font_size", 14)
	main_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.60) if state in ["active", "completed"] else Color(0.84, 0.88, 0.86))
	box.add_child(main_label)
	var desc: String = str(quest.get("description", "")) if is_player else str(def.get("description", ""))
	var target: int = maxi(1, int(def.get("target", 1)))
	var progress: int = int(quest.get("progress", 0))
	var reward_parts: Array[String] = []
	if is_player:
		var custom: Dictionary = quest.get("custom_def", {}) if typeof(quest.get("custom_def", {})) == TYPE_DICTIONARY else {}
		var hr: Dictionary = custom.get("host_reward", {}) if typeof(custom.get("host_reward", {})) == TYPE_DICTIONARY else {}
		reward_parts.append("宿主修为 +%d" % int(hr.get("cultivation", 0)))
		var items = hr.get("items", {})
		if typeof(items) == TYPE_DICTIONARY:
			for item_id in items:
				reward_parts.append("%s×%d" % [sp.world_manager.get_world_definition(world).get_resource_name(str(item_id)), int(items[item_id])])
		reward_parts.append("已预留信仰 %d（不返还/不增收益，取消失败退回）" % int(quest.get("reserved_faith", 0)))
	else:
		var host_reward: Dictionary = def.get("host_reward", {}) if typeof(def.get("host_reward", {})) == TYPE_DICTIONARY else {}
		var cult_reward: int = int(host_reward.get("cultivation", 0))
		if cult_reward > 0:
			reward_parts.append("修为 +%d" % cult_reward)
		var items2 = host_reward.get("items", {})
		if typeof(items2) == TYPE_DICTIONARY:
			var template: WorldDefinition = sp.world_manager.get_world_definition(world)
			for item_id in items2:
				reward_parts.append("%s×%d" % [template.get_resource_name(str(item_id)) if template != null else str(item_id), int(items2[item_id])])
		reward_parts.append("主世界信仰 +%d" % int(def.get("faith_reward", 0)))
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", Color(0.80, 0.86, 0.86))
	info.text = "%s\n进度：%d / %d ｜ 奖励：%s" % [desc, mini(progress, target), target, "、".join(reward_parts)]
	box.add_child(info)
	if not is_player and str(def.get("type", "")) == "visit_region_type" and state == "active":
		var target_type: String = str(def.get("target_region_type", ""))
		var region_names: Array[String] = []
		for region in world.regions:
			if typeof(region) == TYPE_DICTIONARY and str(region.get("type", "")) == target_type and world.seen_region(region.region_id):
				region_names.append(str(region.get("name", region.get("region_id", ""))))
		var hint := Label.new()
		hint.text = "目标区域：%s" % "、".join(region_names) if not region_names.is_empty() else "宿主尚在寻访灵脉。"
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.66, 0.80, 0.88))
		box.add_child(hint)
	return box

func _build_event_row(ev: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var ev_type: String = str(ev.get("event_type", ""))
	var time_label := Label.new()
	time_label.text = "第 %d 天" % maxi(1,int(ev.get("world_time", 0)))
	time_label.custom_minimum_size = Vector2(84, 0)
	time_label.add_theme_font_size_override("font_size", 13)
	time_label.add_theme_color_override("font_color", Color(0.62, 0.74, 0.86))
	row.add_child(time_label)
	var narrative: String = sp.world_manager.get_world(world_id).story_text(ev)
	var highlight: bool = ev_type in ["faith_return", "quest_completed", "realm_breakthrough", "world_connected", "world_discovered", "special_checkin"] or int(MemoryManager._importance_for(ev_type)) >= 70
	var text_label := Label.new()
	text_label.text = narrative
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.add_theme_font_size_override("font_size", 14)
	_limit_preview(text_label, 2)
	text_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.58) if highlight else Color(0.86, 0.88, 0.86))
	row.add_child(text_label)
	return row

func _build_region_info_text(world: WorldInstance, _template: WorldDefinition, id: String) -> String:
	if not world.seen_region(id):
		return "尚未踏足此地。"
	var region := world.get_region(id)
	var names := []
	var roads := []
	for c in world.known_people():
		if c.location_id == id and c.alive:
			names.append(c.name)
	for to in region.connections:
		if world.seen_region(str(to)):
			roads.append(world.get_region_name(to))
	var role := str(RegionMapControl.REGION_TYPE_LABELS.get(region.type,"山野"))
	return "【%s · %s】%s\n此地相识：%s    ｜    已知道路：%s\n修炼加成 +%d%%    ·    %s" % [
		region.name,role,str(region.get("description","")), "、".join(names) if names else "暂无", "、".join(roads) if roads else "尚未探明", roundi(float(region.get("cultivation_bonus",0))*100), "可签到" if region.get("supports_checkin",false) else "不可签到"]

func show_atlas() -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	if world == null:
		return
	var host := world.focus_host()
	sp._title_label.text = world.name + " · 山河全图"
	sp._subtitle_label.text = "金色为宿主所在  ·  虚线为已知路径  ·  问号为未踏足的岔路"
	var row := HBoxContainer.new()
	row.add_child(sp._make_button("收起全图", sp.open_world_view.bind(world_id), 116, 30))
	if host != null:
		row.add_child(sp._make_button("定位" + host.name, sp._on_region_clicked.bind(host.location_id), 140, 30))
		if not world.seen_region(selected_region_id):
			selected_region_id = host.location_id
		row.add_child(sp._make_label("  已到访 %d 处   ·   第 %d 天" % [host.visited_regions.size(),world.world_time],14,PixelTheme.GOLD,false))
	add_child(row)
	var atlas := RegionMapControl.new()
	atlas.name = "Atlas"
	atlas.custom_minimum_size = Vector2(1000,416)
	atlas.setup(world,sp.map_motion,true)
	atlas.select_region(selected_region_id)
	atlas.region_clicked.connect(sp._on_region_clicked)
	add_child(atlas)
	var description: Label = sp._make_label(_build_region_info_text(world,null,selected_region_id),13,PixelTheme.PAPER)
	description.add_theme_stylebox_override("normal",PixelTheme.card_box(8))
	add_child(description)

func _duels(world: WorldInstance, hero: CharacterInstance) -> VBoxContainer:
	var box := VBoxContainer.new()
	var battle = sp._get_battle_panel()
	var names := []
	for sid in hero.combat_skills:
		names.append(SkillDefinition.get_skill(sid).get("name","秘术"))
	box.add_child(sp._make_label("%s  ·  %s" % [hero.get_school_name(),"  /  ".join(names)],13,PixelTheme.GOLD))
	var row := HBoxContainer.new()
	box.add_child(row)
	if hero.alive and not hero.ascended:
		row.add_child(sp._make_label("镜中切磋",13,PixelTheme.PAPER,false))
		for school in ["sword","body","mage","poison"]:
			var btn: Button = sp._make_button(SkillDefinition.get_school_name(school),battle.practice.bind(world,hero,school),70,30)
			btn.tooltip_text = "与同境界镜像演练，不消耗道具或生命"
			row.add_child(btn)
	for i in range(world.battle_history.size()-1,-1,-1):
		var rec: Dictionary = world.battle_history[i]
		if rec.get("record_type","full") != "full":
			continue
		if rec.get("combatants",[]).any(func(c): return c.character_id == hero.character_id):
			var replay: Button = sp._make_button("回看交锋",battle.open_replay.bind(world_id,rec.battle_id),94,30)
			replay.tooltip_text = "第 %d 天 · %s" % [int(rec.world_day)," 对阵 ".join(rec.combatants.map(func(c):return c.name))]
			row.add_child(replay)
			break
	return box
