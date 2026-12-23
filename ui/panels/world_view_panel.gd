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
	var host_any: CharacterInstance = world.get_host()
	sp._title_label.text = "%s · %d 星世界" % [world.name, world.stars]
	var mode_text: String = "交互型（你正在此世界）" if world.interaction_mode == WorldInstance.INTERACTION_INTERACTIVE else "观察型（后台自动成长）"
	var visible_tags: String = sp._state_tags_text(IntelManager.get_visible_state_tags(world))
	var deep_unlocked: bool = IntelManager.is_deep_unlocked(world)
	sp._subtitle_label.text = "世界时间：第 %d 天 ｜ %s ｜ 世界状态：%s ｜ 累计信仰贡献：%d ｜ 区域 %d · 势力 %d · 人物 %d%s" % [
		maxi(1, world.world_time), mode_text, visible_tags,
		world.faith_contribution, world.regions.size(), world.factions.size(), world.characters.size(),
		" ｜ 竞争世界（其他供应商 %d 名）" % world.get_competitor_host_ids().size() if world.is_competition_world() else "",
	]
	# 顶部操作
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_row.add_child(sp._make_button("返回主世界", sp._on_return_main_pressed, 120, 32))
	if host_any == null:
		top_row.add_child(sp._make_button("投放系统", sp._on_world_view_deploy_pressed.bind(world.world_id), 100, 32))
	var focus_cid: String = host_any.character_id if host_any != null else (world.characters[0].character_id if world.characters.size() > 0 else "")
	top_row.add_child(sp._make_button("人物档案", func(): sp.open_character_profile(world.world_id, focus_cid), 96, 32))
	top_row.add_child(sp._make_button("关系网络", func(): sp.open_relationship_graph(world.world_id, focus_cid), 96, 32))
	top_row.add_child(sp._make_button("事件时间线", func(): sp.open_event_timeline(world.world_id, "all"), 106, 32))
	top_row.add_child(sp._make_button("系统通讯", func(): sp.open_system_communication(world.world_id, focus_cid), 96, 32))
	top_row.add_child(sp._make_button("任务编辑器", func(): sp.open_quest_editor(world.world_id, focus_cid), 106, 32))
	var bp = _get_battle_panel()
	if bp != null:
		top_row.add_child(sp._make_button("战斗观战", func(): _open_demo_battle(world), 96, 32))
	top_row.add_child(sp._make_button("AI设置", func(): sp.open_ai_settings(), 82, 32))
	add_child(top_row)
	var top_row2 := HBoxContainer.new()
	top_row2.add_theme_constant_override("separation", 8)
	top_row2.add_child(sp._make_button("世界情报", func(): sp.open_world_intel(world.world_id), 96, 32))
	top_row2.add_child(sp._make_button("污染面板", func(): sp.open_world_pollution(world.world_id), 96, 32))
	top_row2.add_child(sp._make_button("世界终局", func(): sp.open_world_ending(world.world_id), 96, 32))
	top_row2.add_child(sp._make_button("神器收藏", func(): sp.open_artifact_collection(), 96, 32))
	if deep_unlocked:
		var poll_view: Dictionary = IntelManager.get_world_pollution_view(world)
		top_row2.add_child(sp._make_label("圣天眼：污染 %d / 100（%s）｜ 净化 %.1f%%" % [
			int(round(float(poll_view.get("value", 0.0) if poll_view.get("value", null) != null else 0.0))),
			str(poll_view.get("stage_name", "未知")), float(poll_view.get("purification_progress", 0.0)) * 100.0,
		], 12, Color(0.88, 0.72, 0.94), false))
	else:
		var base_signs: Array = IntelManager.get_visible_anomaly_signs(world)
		top_row2.add_child(sp._make_label("深层情报未解锁（圣天眼可观测污染/势力/隐藏机缘）" + (" ｜ 异常迹象 %d 条" % base_signs.size() if not base_signs.is_empty() else ""), 12, Color(0.74, 0.80, 0.86), false))
	add_child(top_row2)
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 8)
	hint_row.add_child(sp._make_label("世界时间按主世界 tick 自动推进（每日 1 tick）；返回主世界后本世界自动进入观察型并继续成长。", 12, Color(0.70, 0.80, 0.86), true, true))
	var im = sp.get_node_or_null("../../../InterventionManager")
	if im != null:
		var blocked: bool = im.get_intervention_block_reason(world.world_id) != ""
		hint_row.add_child(sp._make_label("当前模式：%s" % ("观察型（只读）" if blocked else "干预型（可通讯/发布任务/赐予）"), 12, Color(1.0, 0.82, 0.52) if blocked else Color(0.68, 0.94, 0.80), false))
	add_child(hint_row)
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
	map_control.custom_minimum_size = Vector2(540, 380)
	map_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_control.setup(world)
	if selected_region_id != "":
		map_control.select_region(selected_region_id)
	map_control.region_clicked.connect(sp._on_region_clicked)
	left_col.add_child(map_control)
	region_info_label = sp._make_label(_build_region_info_text(world, template, selected_region_id), 12, Color(0.82, 0.88, 0.90))
	region_info_label.custom_minimum_size = Vector2(0, 94)
	region_info_label.name = "RegionInfoLabel"
	left_col.add_child(region_info_label)

	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(520, 0)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	body.add_child(right_col)
	right_col.add_child(sp._make_section("宿主状态"))
	var hosts: Array[CharacterInstance] = []
	for c in world.characters:
		if c is CharacterInstance and c.system_id != "" and not c.is_competitor:
			hosts.append(c)
	if hosts.is_empty():
		right_col.add_child(sp._make_card([
			sp._make_label("尚未投放系统", 14, Color(0.98, 0.88, 0.60)),
			sp._make_label("在诸天投射门中选择一名候选宿主投放已研发的系统，宿主将开始自主行动并领取系统任务。", 13),
		], 8))
	else:
		for host in hosts:
			right_col.add_child(sp._make_card(_build_host_card_children(world, template, host), 8))
	if world.is_competition_world():
		_build_competition_section(right_col, world, template)
	right_col.add_child(sp._make_section("系统任务"))
	var quests: Array[Dictionary] = []
	for c in world.characters:
		if c is CharacterInstance and c.system_id != "" and not c.is_competitor:
			for q in sp.quest_manager.get_quests_for_host(world.world_id, c.character_id):
				quests.append(q)
	if quests.is_empty():
		right_col.add_child(sp._make_label("暂无系统任务（投放系统后自动生成）。", 13, Color(0.74, 0.78, 0.82)))
	else:
		var shown_q: int = 0
		for q in quests:
			if shown_q >= 6:
				break
			shown_q += 1
			right_col.add_child(sp._make_card([_build_quest_row(world, q)], 6))

	add_child(sp._make_separator())
	add_child(sp._make_section("人生事件时间线（最近事件，最新的在前）"))
	var events: Array = world.event_history
	if events.is_empty():
		add_child(sp._make_label("尚无事件记录。", 13, Color(0.74, 0.78, 0.82)))
	else:
		var shown: int = 0
		for i in range(events.size() - 1, -1, -1):
			if shown >= 14:
				break
			var ev = events[i]
			if typeof(ev) != TYPE_DICTIONARY:
				continue
			shown += 1
			add_child(_build_event_row(ev))

func _get_main() -> Node:
	return sp.get_node_or_null("../../..")

func _get_battle_panel() -> Node:
	var main := _get_main()
	if main == null:
		return null
	return main.get_node_or_null("BattleLayer/BattlePanel")

func _make_competition_ctx() -> Dictionary:
	var main := _get_main()
	return {
		"event_manager": sp.event_manager,
		"system_manager": sp.system_manager,
		"world_manager": sp.world_manager,
		"quest_manager": sp.quest_manager,
		"decision_manager": main.get_node_or_null("DecisionManager") if main != null else null,
		"combat_manager": main.get_node_or_null("CombatManager") if main != null else null,
		"world_simulation": main.get_node_or_null("WorldSimulation") if main != null else null,
	}

func _build_competition_section(right_col: VBoxContainer, world: WorldInstance, template: WorldDefinition) -> void:
	var summary: Dictionary = CompetitionManager.get_competition_summary(world)
	right_col.add_child(sp._make_section("竞争世界 · 其他系统供应商"))
	var info_lines: Array = []
	info_lines.append(sp._make_label("竞争世界 ｜ 供应商 %d 名 ｜ 其他系统宿主 %d 名 ｜ 开放机缘 %d 个 ｜ 已发生竞争事件 %d 次" % [
		int(summary.get("supplier_count", 0)), int(summary.get("competitor_count", 0)),
		int(summary.get("opportunities_open", 0)), int(summary.get("events", 0)),
	], 13, Color(0.98, 0.88, 0.60), true))
	var suppliers: Array = world.get_suppliers()
	if not suppliers.is_empty():
		var sn: Array[String] = []
		for sup in suppliers:
			sn.append("%s（%s · %s）" % [sup.name, sup.get_strategy_label() if sup.has_method("get_strategy_label") else sup.strategy, sup.alignment])
		info_lines.append(sp._make_label("供应商：%s" % "；".join(sn), 12, Color(0.78, 0.88, 0.92), true))
	right_col.add_child(sp._make_card(info_lines, 8))
	# 其他系统宿主卡片（真实人物，独立系统）
	var comp_hosts: Array = world.get_competitor_hosts()
	for ch in comp_hosts:
		if not (ch is CharacterInstance):
			continue
		var host_c: CharacterInstance = ch
		var csys: SystemInstance = world.get_competitor_system(host_c.system_id)
		var csys_name: String = csys.system_type_id if csys != null else "未知系统"
		if csys != null and not sp.system_manager.get_system_definition(csys.system_type_id).is_empty():
			csys_name = sp.system_manager.get_system_name(csys.system_type_id)
		var sup: SupplierInstance = world.get_supplier(host_c.supplier_id)
		var sup_txt: String = ("%s（%s）" % [sup.name, sup.get_strategy_label()]) if sup != null else "未知供应商"
		var aff_txt: String = "—"
		if csys != null and not csys.affixes.is_empty():
			var an: Array[String] = []
			for aid in csys.affixes:
				an.append(sp.system_manager.get_affix_name(str(aid)))
			aff_txt = "、".join(an)
		var card_row := HBoxContainer.new()
		card_row.add_theme_constant_override("separation", 12)
		card_row.add_child(PortraitView.create_for_character(host_c, world, Vector2(96, 112)))
		var card_col := VBoxContainer.new()
		card_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_col.add_theme_constant_override("separation", 3)
		card_col.add_child(sp._make_label("【其他宿主】%s ｜ %d 岁 ｜ %s ｜ %s" % [host_c.name, host_c.age, world.get_faction_name(host_c.faction_id), "存活" if host_c.alive else "已故"], 14, Color(0.98, 0.86, 0.62), true))
		card_col.add_child(sp._make_label("供应商：%s ｜ 系统：%s（%s）｜ 词条：%s" % [sup_txt, csys_name, host_c.system_id, aff_txt], 12, Color(0.80, 0.90, 0.94), true))
		card_col.add_child(sp._make_label("流派：%s ｜ 境界 %d ｜ 健康 %d ｜ 护命剩余 %d 次 ｜ 所在地：%s" % [
			SkillDefinition.get_school_name(host_c.combat_school), host_c.realm, host_c.health,
			host_c.get_combat_affix_charge("life_guard"), world.get_region_name(host_c.location_id),
		], 12, Color(0.82, 0.88, 0.88), true))
		var growth: Array = host_c.competitor_growth_history
		if not growth.is_empty():
			var g: Dictionary = growth[growth.size() - 1] if typeof(growth[growth.size() - 1]) == TYPE_DICTIONARY else {}
			card_col.add_child(sp._make_label("部署前成长史：%d 条 ｜ 最近：%s" % [growth.size(), str(g.get("text", g.get("type", "成长")))] , 11, Color(0.72, 0.80, 0.86), true))
		if not host_c.known_systems.is_empty():
			var ks: Array[String] = []
			for k in host_c.known_systems:
				if typeof(k) == TYPE_DICTIONARY:
					ks.append("%s(%s)" % [str(k.get("system_type_id", k.get("system_id", ""))), str(k.get("owner", "?"))])
			card_col.add_child(sp._make_label("已知系统：%s" % "、".join(ks), 11, Color(0.72, 0.80, 0.86), true))
		var cq_show: Array[String] = []
		for cq in host_c.competitor_quests:
			if typeof(cq) == TYPE_DICTIONARY:
				cq_show.append("%s[%s]" % [str(cq.get("name", cq.get("type", "任务"))), str(cq.get("state", "active"))])
		card_col.add_child(sp._make_label("竞争任务：%s" % ("、".join(cq_show) if not cq_show.is_empty() else "暂无"), 11, Color(0.78, 0.84, 0.86), true))
		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 8)
		btn_row.add_child(sp._make_button("查看档案", func(): sp.open_character_profile(world.world_id, host_c.character_id), 90, 28))
		card_col.add_child(btn_row)
		card_row.add_child(card_col)
		right_col.add_child(sp._make_card([card_row], 8))
	# 开放机缘与唯一物品
	var opps: Array = CompetitionManager.get_open_opportunities(world)
	right_col.add_child(sp._make_section("机缘与唯一物品（争夺/交易/合作）"))
	if opps.is_empty():
		right_col.add_child(sp._make_label("当前没有开放机缘。", 12, Color(0.74, 0.78, 0.82)))
	else:
		for opp in opps:
			if typeof(opp) != TYPE_DICTIONARY:
				continue
			var o: Dictionary = opp
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var lbl: Label = sp._make_label("%s ｜ %s ｜ 唯一物：%s ｜ 区域：%s" % [
				str(o.get("name", "机缘")), str(o.get("type", "")), str(o.get("unique_item_name", "—")),
				world.get_region_name(str(o.get("region_id", ""))),
			], 12, Color(0.86, 0.90, 0.86), true, true)
			row.add_child(lbl)
			var bp_opp = _get_battle_panel()
			if bp_opp != null:
				row.add_child(sp._make_button("触发争夺", func(): _trigger_comp_event(world, "unique_treasure_contest", str(o.get("opportunity_id", ""))), 86, 28))
			right_col.add_child(row)
	# 唯一物品归属
	var claims = world.competition_state.get("unique_claims", {})
	if typeof(claims) == TYPE_DICTIONARY and not claims.is_empty():
		var cl: Array[String] = []
		for iid in claims:
			if typeof(claims[iid]) == TYPE_DICTIONARY:
				var cname: String = str(claims[iid].get("name", iid))
				var holder: CharacterInstance = world.get_character(str(claims[iid].get("claimed_by", "")))
				cl.append("%s → %s" % [cname, holder.name if holder != null else str(claims[iid].get("claimed_by", "无"))])
		right_col.add_child(sp._make_label("唯一物品归属（全局唯一）：%s" % "；".join(cl), 11, Color(0.82, 0.86, 0.80), true))
	# 操作按钮：触发竞争遭遇 / 演示观战
	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 8)
	action_row.add_child(sp._make_button("触发竞争遭遇（自动决策）", func(): _trigger_comp_event(world, "unique_treasure_contest", ""), 190, 30))
	var bp_btn = _get_battle_panel()
	if bp_btn != null:
		action_row.add_child(sp._make_button("观战演示切磋", func(): _open_demo_battle(world), 128, 30))
	right_col.add_child(action_row)
	var cm = _get_main().get_node_or_null("CombatManager") if _get_main() != null else null
	if cm != null:
		var chk := CheckBox.new()
		chk.text = "竞争战斗自动进入观战界面（可暂停/加速/跳过）"
		chk.button_pressed = bool(cm.get("auto_defer_competition_battles"))
		chk.add_theme_font_size_override("font_size", 12)
		chk.toggled.connect(func(pressed: bool): cm.set("auto_defer_competition_battles", pressed))
		right_col.add_child(chk)
	# 最近战斗记录与只读回放
	if not world.battle_history.is_empty():
		right_col.add_child(sp._make_section("战斗历史（只读回放）"))
		var shown_b: int = 0
		for i in range(world.battle_history.size() - 1, -1, -1):
			if shown_b >= 5:
				break
			var rec = world.battle_history[i]
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			shown_b += 1
			var row_b := HBoxContainer.new()
			row_b.add_theme_constant_override("separation", 6)
			var fr: Dictionary = rec.get("final_result", {}) if typeof(rec.get("final_result", {})) == TYPE_DICTIONARY else {}
			var txt: String = "%s ｜ %s ｜ %s" % [str(rec.get("battle_id", "")), str(rec.get("record_type", "full")), BattleRecorder.brief_text(fr)]
			row_b.add_child(sp._make_label(txt, 11, Color(0.82, 0.88, 0.94), true, true))
			var bp_h = _get_battle_panel()
			if bp_h != null:
				row_b.add_child(sp._make_button("回放", func(): bp_h.open_replay(world.world_id, str(rec.get("battle_id", ""))), 64, 28))
			right_col.add_child(row_b)

func _trigger_comp_event(world: WorldInstance, event_type: String, opportunity_id: String) -> void:
	var ctx: Dictionary = _make_competition_ctx()
	var opts: Dictionary = {}
	if opportunity_id != "":
		opts["opportunity_id"] = opportunity_id
	var res: Dictionary = CompetitionManager.trigger_competition_event(world, event_type, ctx, opts)
	if bool(res.get("ok", false)):
		sp._set_status("竞争事件「%s」：%s（%s）" % [str(res.get("event_type", event_type)), str(res.get("chosen_action", res.get("outcome", "已处理"))), str(res.get("outcome", res.get("state", "")))], false)
	else:
		sp._set_status("无法触发竞争事件：%s" % str(res.get("reason", "条件不满足")), true)
	if sp != null and sp.has_method("_refresh_content") and sp.visible:
		sp._refresh_content()

func _open_demo_battle(world: WorldInstance) -> void:
	var main := _get_main()
	var cm = main.get_node_or_null("CombatManager") if main != null else null
	var bp = _get_battle_panel()
	if cm == null or bp == null:
		return
	var candidates: Array[CharacterInstance] = []
	for c in world.characters:
		if not (c is CharacterInstance):
			continue
		var ch: CharacterInstance = c
		if not ch.alive or ch.in_battle:
			continue
		if ch.system_id != "" and not candidates.has(ch):
			candidates.append(ch)
	for c2 in world.characters:
		if not (c2 is CharacterInstance):
			continue
		var ch2: CharacterInstance = c2
		if not ch2.alive or ch2.in_battle or candidates.has(ch2):
			continue
		if ch2.is_competitor:
			candidates.append(ch2)
	if candidates.size() < 2:
		for c3 in world.characters:
			if c3 is CharacterInstance and c3.alive and not c3.in_battle and not candidates.has(c3):
				candidates.append(c3)
			if candidates.size() >= 2:
				break
	if candidates.size() < 2:
		sp._set_status("当前没有两名可交战的存活人物", true)
		return
	var info: Dictionary = cm.start_battle(world, [candidates[0].character_id], [candidates[1].character_id], {"defer_resolution": true, "source": {"type": "demo_exhibition"}})
	if not bool(info.get("ok", false)):
		sp._set_status("无法开始切磋：%s" % str(info.get("reason", "")), true)
		return
	sp.visible = false
	bp.open_live_battle(world.world_id, str(info.get("battle_id", "")))

func _build_host_card_children(world: WorldInstance, template: WorldDefinition, host: CharacterInstance) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(PortraitView.create_for_character(host, world, Vector2(102, 119)))
	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 3)
	var realm_name: String = template.get_realm_name(host.realm) if template != null else "未知"
	var required: int = template.get_realm_required_progress(host.realm) if template != null else 100
	var talent_name: String = str(host.talent.get("name", "凡骨"))
	info_col.add_child(sp._make_label("%s ｜ %d 岁 ｜ %s ｜ 性格：%s" % [host.name, host.age, world.get_faction_name(host.faction_id), host.personality], 15, Color(0.98, 0.88, 0.60), true))
	info_col.add_child(sp._make_label("天赋：%s ｜ 境界：%s（修为 %d / %d）｜ 健康 %d / 100" % [talent_name, realm_name, host.cultivation_progress, required, host.health], 13, Color(0.84, 0.90, 0.88)))
	info_col.add_child(sp._make_label("所在地：%s ｜ 当前行动：%s ｜ 自主状态：%s" % [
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
			sp.system_manager.get_system_name(system.system_type_id), system.system_id,
			"、".join(anames) if not anames.is_empty() else "无", host.system_trust,
		], 13, Color(0.74, 0.90, 0.84)))
	info_col.add_child(sp._make_label("签到：累计 %d 次 ｜ 连续 %d 天 ｜ 突破 %d 次 ｜ 到访区域 %d 处" % [
		host.checkin_total, host.checkin_streak, host.breakthrough_count, host.visited_regions.size(),
	], 12, Color(0.80, 0.84, 0.88)))
	var inv_parts: Array[String] = []
	if template != null:
		for resource_id in template.resource_definitions:
			var count: int = host.get_item_count(str(resource_id))
			if count > 0:
				inv_parts.append("%s×%d" % [template.get_resource_name(str(resource_id)), count])
	info_col.add_child(sp._make_label("背包：%s" % ("、".join(inv_parts) if not inv_parts.is_empty() else "空"), 12, Color(0.82, 0.86, 0.84)))
	info_col.add_child(sp._make_label("社交身份：%s ｜ 声望 %d ｜ 系统通讯/任务可在上方入口打开" % [str(host.social_status), host.reputation], 11, Color(0.72, 0.82, 0.86)))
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
				reward_parts.append("%s×%d" % [str(item_id), int(items[item_id])])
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
	info.text = "%s\n进度：%d / %d ｜ 宿主奖励：%s" % [desc, mini(progress, target), target, "、".join(reward_parts)]
	box.add_child(info)
	if not is_player and str(def.get("type", "")) == "visit_region_type" and state == "active":
		var target_type: String = str(def.get("target_region_type", ""))
		var region_names: Array[String] = []
		for region in world.regions:
			if typeof(region) == TYPE_DICTIONARY and str(region.get("type", "")) == target_type:
				region_names.append(str(region.get("name", region.get("region_id", ""))))
		var hint := Label.new()
		hint.text = "目标区域：%s" % "、".join(region_names)
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.66, 0.80, 0.88))
		box.add_child(hint)
	return box

func _build_event_row(ev: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var ev_type: String = str(ev.get("event_type", ""))
	var time_label := Label.new()
	time_label.text = "[第 %d 天]" % int(ev.get("world_time", 0))
	time_label.custom_minimum_size = Vector2(84, 0)
	time_label.add_theme_font_size_override("font_size", 12)
	time_label.add_theme_color_override("font_color", Color(0.62, 0.74, 0.86))
	row.add_child(time_label)
	var narrative: String = str(ev.get("narrative_text", ""))
	var highlight: bool = ev_type in ["faith_return", "quest_completed", "realm_breakthrough", "world_connected", "world_discovered", "special_checkin"] or int(MemoryManager._importance_for(ev_type)) >= 70
	var text_label := Label.new()
	text_label.text = narrative
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.add_theme_font_size_override("font_size", 13)
	text_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.58) if highlight else Color(0.86, 0.88, 0.86))
	row.add_child(text_label)
	return row

func _build_region_info_text(world: WorldInstance, template: WorldDefinition, region_id: String) -> String:
	if region_id == "":
		return "点击地图上的区域查看详情：区域类型、灵气加成、可签到状态、相邻区域、在场人物、势力归属与重大事件标记。"
	var region: Dictionary = world.get_region(region_id)
	if region.is_empty():
		return ""
	var rtype: String = str(region.get("type", region.get("region_type", "")))
	var type_label: String = str(RegionMapControl.REGION_TYPE_LABELS.get(rtype, rtype))
	var conn_names: Array[String] = []
	for cid in region.get("connections", []):
		conn_names.append(world.get_region_name(str(cid)))
	var names: Array[String] = []
	var host_names: Array[String] = []
	for c in world.characters:
		if c is CharacterInstance and c.location_id == region_id:
			var tag: String = ""
			if c.system_id != "":
				tag = "【宿主】"
				host_names.append(c.name)
			elif world.candidate_host_ids.has(c.character_id) and c.alive:
				tag = "【候选】"
			names.append("%s%s%s" % [c.name, tag, "" if c.alive else "（已故）"])
	var bonus: float = float(region.get("cultivation_bonus", 0.0))
	# 势力归属
	var owners: Array[String] = []
	for fid in world.faction_states.keys():
		var fstate = world.faction_states[fid]
		if typeof(fstate) == TYPE_DICTIONARY and typeof(fstate.get("controlled_regions", [])) == TYPE_ARRAY and (fstate.get("controlled_regions", []) as Array).has(region_id):
			owners.append(world.get_faction_name(str(fid)))
	# 重大事件标记
	var major_count: int = 0
	var recent_major: String = ""
	for i in range(world.event_history.size() - 1, -1, -1):
		var ev = world.event_history[i]
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("location_id", "")) == region_id and int(MemoryManager._importance_for(str(ev.get("event_type", "")))) >= 70:
			major_count += 1
			if recent_major == "":
				recent_major = str(ev.get("narrative_text", "")).substr(0, 30)
	return "【%s · %s】%s\n灵气加成 +%d%% ｜ 支持签到：%s ｜ 势力掌控：%s ｜ 相邻区域：%s\n在场人物（%d）：%s\n重大事件标记：%d 件%s" % [
		str(region.get("name", region_id)), type_label, str(region.get("description", "")),
		int(round(bonus * 100.0)), "是" if bool(region.get("supports_checkin", false)) else "否",
		"、".join(owners) if not owners.is_empty() else "无主",
		"、".join(conn_names), names.size(),
		"、".join(names) if not names.is_empty() else "无",
		major_count, ("（最近：%s…）" % recent_major) if recent_major != "" else "",
	]
