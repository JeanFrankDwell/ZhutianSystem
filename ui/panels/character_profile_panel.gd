class_name CharacterProfilePanel
extends WorldPageView
## 人物档案面板（独立面板脚本）：展示人物完整 0.5 属性、关系、目标、记忆与人生摘要。
## 只读核心数据，不直接修改核心状态。

const AIPresence := preload("res://scripts/world/ai_presence.gd")

var sp: Control
var world_id: String = ""
var character_id: String = ""
var _picker: OptionButton
var _body: VBoxContainer
var _open_relationship: Button
var _open_timeline: Button
var _known_people: Array = []

func setup(panel_host: Control) -> void:
	super.setup(panel_host)
	sp = panel_host
	_picker = %CharacterSelect
	_body = %Body
	_open_relationship = %OpenRelationshipButton
	_open_timeline = %OpenTimelineButton
	_picker.item_selected.connect(_on_character_selected)
	_open_relationship.pressed.connect(_open_current_relationship)
	_open_timeline.pressed.connect(_open_current_timeline)

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	refresh(world_id, character_id)

func refresh(wid: String = "", cid: String = "") -> void:
	if wid != "":
		world_id = wid
	if cid != "":
		character_id = cid
	for ch in _body.get_children():
		_body.remove_child(ch)
		ch.queue_free()
	var world: WorldInstance = _resolve_world()
	if world == null:
		_known_people.clear()
		_picker.clear()
		_picker.disabled = true
		_set_buttons_enabled(false)
		_body.add_child(ui_label("没有可查看的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	sp._title_label.text = "人物档案 · %s" % world.name
	sp._subtitle_label.text = "查看宿主与旅途中结识的人。"
	var template: WorldDefinition = sp.world_manager.get_world_definition(world)
	var people := world.known_people()
	_known_people = []
	for person in people:
		if person is CharacterInstance:
			_known_people.append(person)
	var character: CharacterInstance = world.get_character(character_id)
	if not character in people:
		character = null
	if character == null:
		character = world.focus_host()
	if character == null and people.size() > 0:
		character = people[0]
	if character == null:
		_picker.clear()
		_picker.disabled = true
		_set_buttons_enabled(false)
		_body.add_child(ui_label("投放系统后，这里会记下宿主与相识之人。", 14))
		return
	character_id = character.character_id
	_picker.clear()
	var selected_idx: int = 0
	for idx in range(_known_people.size()):
		var c: CharacterInstance = _known_people[idx]
		_picker.add_item("%s%s%s" % [c.name, "【宿主】" if c.system_id != "" else "", "" if c.alive else "（已故）"], idx)
		if c.character_id == character.character_id:
			selected_idx = idx
	_picker.disabled = _picker.item_count == 0
	if _picker.item_count > 0:
		_picker.select(selected_idx)
	_set_buttons_enabled(true)

	# 基础档案（左：1:1 像素立绘，右：核心档案属性）
	var realm_name: String = template.get_realm_name(character.realm) if template != null else str(character.realm)
	var stage_label: String = LifeSimulation.get_life_stage_label(character) if character != null else ""
	var age_days: int = character.get_age_days(world.world_time)
	var remain_days: int = maxi(0, character.lifespan - age_days)
	var gender_label: String = character.gender_label()
	var hero_row := HBoxContainer.new()
	hero_row.add_theme_constant_override("separation", 14)
	var portrait := PortraitView.create_for_character(character, world, Vector2(132, 154))
	portrait.show_power_badge(CombatPowerCalculator.get_total(character))
	hero_row.add_child(portrait)
	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 5)
	info_col.add_child(ui_label("%s（%s）｜ %s ｜ %d 岁（%d 天，寿元 %d 年，余 %d 天）" % [character.name, gender_label, stage_label, character.get_age_years(world.world_time), age_days, int(character.lifespan / 360), remain_days], 16, Color(0.98, 0.88, 0.60)))
	info_col.add_child(ui_label(CombatPowerCalculator.get_detail_text(character), 13, Color(0.96, 0.80, 0.45)))
	info_col.add_child(ui_label("身份：%s ｜ 势力：%s ｜ 流派：%s ｜ 声望：%d ｜ 境界：%s ｜ 修为 %d ｜ 健康 %d/100" % [
		character.identity_line(), world.get_faction_name(character.faction_id), character.get_school_name(), character.reputation, realm_name,
		character.cultivation_progress, character.health,
	], 13, Color(0.86, 0.90, 0.88)))
	if character.profession_description != "":
		info_col.add_child(ui_label("人生道路：%s" % character.profession_description, 12, Color(0.76, 0.84, 0.88)))
	info_col.add_child(ui_label("位置：%s ｜ 当前行动：%s（持续 %d 天）｜ 状态：%s ｜ 突破 %d 次 ｜ 到访 %d 区域" % [
		world.get_region_name(character.location_id) if world.seen_region(character.location_id) else "行踪不明", HostBehavior.get_action_name(str(character.current_action)),
		character.action_duration, "存活" if character.alive else "已故（%s，第 %d 天）" % [character.death_cause, character.death_day],
		character.breakthrough_count, character.visited_regions.size(),
	], 12, Color(0.78, 0.90, 0.94)))
	var romance = world.world_flags.get("romance_" + character.character_id, {})
	if typeof(romance) == TYPE_DICTIONARY and str(romance.get("partner_id", "")) != "":
		var partner: CharacterInstance = world.get_character(str(romance.get("partner_id", "")))
		if RelationshipManager.can_romance(character, partner):
			var stage_names := {1: "心动", 2: "恋人", 3: "情深", 4: "道侣"}
			info_col.add_child(ui_label("情缘：%s%s ｜ 阶段：%s" % [partner.name, "" if partner.alive else "（已故）", str(stage_names.get(int(romance.get("stage", 1)), "心动"))], 12, Color(0.98, 0.78, 0.82)))
	if int(character.absorbed_power) > 0:
		var absorbed_count: int = int(world.world_flags.get("peak_absorbed_count_" + character.character_id, 0))
		info_col.add_child(ui_label("系统吞噬：已吞噬 %d 名巅峰修士 ｜ 永久战力 +%d" % [absorbed_count, int(character.absorbed_power)], 12, Color(0.86, 0.78, 0.96)))
	info_col.add_child(ui_label("天赋：%s ｜ 性格：%s ｜ 师父：%s ｜ 弟子：%s" % [
		str(character.talent.get("name", "凡骨")), character.personality,
		world.get_character(character.master_id).name if world.get_character(character.master_id) in people else "未闻",
		"、".join(people.filter(func(c): return c.character_id in character.apprentices).map(func(c): return c.name)) if not character.apprentices.is_empty() else "无",
	], 12, Color(0.80, 0.86, 0.84)))
	info_col.add_child(sp._make_rich_label("所习招式（%d 式 · 按品阶着色）：%s" % [character.combat_skills.size(), SkillDefinition.format_skill_list_bbcode(character.combat_skills, true, "  ")], 13))
	hero_row.add_child(info_col)
	_body.add_child(ui_card([hero_row], 8))

	if character != world.focus_host():
		_body.add_child(ui_label("此人的私事尚未向宿主倾诉。"))
		return
	# 腐化状态（0.7）：未获得世界深层情报时不显示隐藏腐化数值/历史
	_body.add_child(ui_section("天魔腐化状态"))
	if not IntelManager.is_deep_unlocked(world):
		_body.add_child(ui_card([
			ui_label("腐化状态：深层观测情报未解锁", 13, Color(0.78, 0.80, 0.86)),
			ui_label("未获得圣天眼深层情报时，不显示人物污染值、精神状态、净化状态与腐化历史，避免泄露隐藏信息。", 12, Color(0.70, 0.78, 0.86)),
		], 8))
	else:
		var pur_label_map := {"none": "未净化", "resisting": "抵抗中", "purified": "已净化（保留历史记忆）", "sealed": "已封印", "suppressed": "已压制", "fallen": "已完全魔化"}
		var trait_parts: Array[String] = []
		var trait_cn := {"warmth_shift": "温情偏移", "aggression_shift": "攻击性偏移", "discipline_shift": "自律偏移", "bravery_shift": "勇气偏移", "integrity_shift": "正直偏移", "ambition_shift": "野心偏移"}
		for tk in character.corrupted_traits.keys():
			var tname: String = str(trait_cn.get(str(tk), "性情变化"))
			var tv: float = float(character.corrupted_traits[tk])
			trait_parts.append("%s %+.2f" % [tname, tv])
		var cf_lines: Array[String] = []
		for ce in character.corruption_history:
			if typeof(ce) == TYPE_DICTIONARY:
				var ce_reason: String = "净化" if float(ce.get("delta", 0.0)) < 0 else "侵蚀"
				var ce_stage: int = int(ce.get("stage", ce.get("stage_after", character.corruption_stage)))
				cf_lines.append("第 %d 天：%+.1f（%s）→ 污染 %d · 阶段 %s" % [
					int(ce.get("world_day", ce.get("day", 0))), float(ce.get("delta", ce.get("amount", 0.0))), ce_reason,
					int(round(float(ce.get("value_after", character.corruption_value)))),
					CharacterCorruption.stage_name(ce_stage),
				])
		var cf_children: Array = [
			ui_label("污染值 %d / 100 ｜ 阶段：%s ｜ 精神（意识）%d / 100 ｜ 抵抗 %d" % [
				int(round(character.corruption_value)), CharacterCorruption.stage_name(character.corruption_stage),
				int(round(character.consciousness)), int(round(character.corruption_resistance)),
			], 14, Color(0.92, 0.78, 0.94), true),
			ui_label("净化状态：%s ｜ 污染源：%s ｜ 原阵营：%s" % [
				str(pur_label_map.get(character.purification_state, character.purification_state)),
				"魔气侵蚀" if character.corruption_source_id != "" else "无",
				world.get_faction_name(character.original_alignment) if world.get_faction_name(character.original_alignment) != character.original_alignment else "不详",
			], 12, Color(0.84, 0.82, 0.90), true),
			ui_label("魔化特质：%s ｜ 魔化技能：%s" % [
				"、".join(trait_parts) if not trait_parts.is_empty() else "无",
				"、".join(sp._skill_name_list(character.corrupted_skills)) if not character.corrupted_skills.is_empty() else "无",
			], 12, Color(0.86, 0.80, 0.86), true),
			ui_label("姓名：%s ｜ 原性格：%s ｜ 记忆 %d 条 · 重要长期 %d 条均保留" % [
				character.name, character.personality, character.memories.size(), character.important_memories.size(),
			], 12, Color(0.82, 0.90, 0.86), true),
			ui_label("腐化/净化历史：\n" + ("\n".join(cf_lines) if not cf_lines.is_empty() else "暂无记录"), 12, Color(0.80, 0.84, 0.88), true),
		]
		if character.system_id != "" and character.corruption_value >= 50.0:
			cf_children.append(ui_label("⚠ 宿主腐化高危警告：行为可能出现偏差，可能拒绝主神建议，并触发自主抵抗或净化任务。", 13, Color(0.98, 0.60, 0.50), true))
		_body.add_child(ui_card(cf_children, 8))

	# 六维性格 / 价值观 / 情绪 / 需求
	_body.add_child(ui_section("六维性格、价值观、情绪与需求"))
	var trait_names := {
		"bravery": "勇敢↔谨慎", "warmth": "重情↔冷漠", "integrity": "正直↔功利",
		"discipline": "自律↔懒散", "ambition": "野心↔淡泊", "system_reliance": "对系统依赖",
	}
	var tparts: Array[String] = []
	for k in trait_names:
		tparts.append("%s %d" % [trait_names[k], int(character.personality_traits.get(k, 0))])
	var vparts: Array[String] = []
	for k in character.values:
		vparts.append("%s %s" % [{"family":"亲情","freedom":"自由","order":"秩序","knowledge":"求知","power":"力量"}.get(k,"其他"), str(character.values[k])])
	var nparts: Array[String] = []
	for k in character.needs:
		nparts.append("%s %d" % [{"cultivation":"修炼","safety":"安全","belonging":"归属","esteem":"尊重","rest":"休息"}.get(k,"其他"), int(character.needs[k])])
	_body.add_child(ui_card([
		ui_label("性格：%s" % " ｜ ".join(tparts), 13),
		ui_label("价值观：%s" % (" ｜ ".join(vparts) if not vparts.is_empty() else "—"), 12, Color(0.82, 0.88, 0.86)),
		ui_label("情绪：心情 %d ｜ 压力 %d ｜ 需求：%s" % [int(character.emotional_state.get("mood", 0)), int(character.emotional_state.get("stress", 0)), " ｜ ".join(nparts)], 12, Color(0.82, 0.88, 0.86)),
	], 8))

	# 目标
	_body.add_child(ui_section("心愿与抱负"))
	var goal_lines: Array[String] = []
	for g in character.short_term_goals:
		if typeof(g) == TYPE_DICTIONARY:
			goal_lines.append("短期[%s] %s（进度 %d）" % [{"active":"进行中","completed":"已完成","failed":"未达成"}.get(g.get("state"),"待定"), str(g.get("text", g.get("name","修行心愿"))), GoalManager.goal_progress(world, character, g)])
	for g in character.long_term_goals:
		if typeof(g) == TYPE_DICTIONARY:
			goal_lines.append("长期[%s] %s（进度 %d）" % [{"active":"进行中","completed":"已完成","failed":"未达成"}.get(g.get("state"),"待定"), str(g.get("text", g.get("name","修行心愿"))), GoalManager.goal_progress(world, character, g)])
	if character.personal_goals.size() > 0:
		goal_lines.append("初心：%s" % "、".join(character.personal_goals))
	_body.add_child(ui_card([ui_label("\n".join(goal_lines) if not goal_lines.is_empty() else "暂无目标。", 12)], 8))

	# 关系
	_body.add_child(ui_section("关系网络（有方向：好感/信任/尊重/敌意）"))
	var rel_rows: Array[String] = []
	var rel_ids: Array = character.relations.keys()
	rel_ids.sort_custom(func(a, b):
		var ra: Dictionary = character.relations[a]
		var rb: Dictionary = character.relations[b]
		var sa: int = absi(int(ra.get("affection", 0))) + int(ra.get("hostility", 0))
		var sb: int = absi(int(rb.get("affection", 0))) + int(rb.get("hostility", 0))
		if sa == sb:
			return str(a) < str(b)
		return sa > sb
	)
	for tid_raw in rel_ids:
		if rel_rows.size() >= 10:
			break
		var tid := str(tid_raw)
		var rec: Dictionary = character.relations[tid]
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var other: CharacterInstance = world.get_character(tid)
		if other not in people:
			continue
		var tags = rec.get("relationship_tags", [])
		rel_rows.append("%s：好感 %d ｜ 信任 %d ｜ 尊重 %d ｜ 敌意 %d ｜ 熟悉 %d ｜ 标签：%s" % [
			other.name if other != null else "旧识", int(rec.get("affection", 0)), int(rec.get("trust", 0)),
			int(rec.get("respect", 0)), int(rec.get("hostility", 0)), int(rec.get("familiarity", 0)),
			"、".join(tags) if typeof(tags) == TYPE_ARRAY and tags.size() > 0 else "无",
		])
	_body.add_child(ui_card([ui_label("\n".join(rel_rows) if not rel_rows.is_empty() else "暂无关系记录。", 12)], 8))

	# 背包 / 系统
	_body.add_child(ui_section("背包与系统状态"))
	var item_power: int = ItemCatalog.get_inventory_power_bonus(character.inventory)
	var identity_tail: String = ""
	if not character.identity_history.is_empty():
		var last_id: Dictionary = character.identity_history[character.identity_history.size() - 1]
		identity_tail = "最近身份变化：第 %d 天 · %s" % [maxi(1, int(last_id.get("world_day", 0))), str(last_id.get("name", character.identity_name()))]
	var sys_text := "未绑定系统"
	if character.system_id != "":
		var sys: SystemInstance = sp.system_manager.get_system(character.system_id)
		if sys != null:
			sys_text = "%s（%s，%s，人格：%s）信任 %d" % [sp.system_manager.get_system_name(sys.system_type_id), "随身", "已失联" if sys.is_lost_contact() else "已投放", sys.personality, character.system_trust]
	_body.add_child(ui_card([
		ui_label("背包（道具/丹药/符箓/功法/法宝 ｜ 战力加成 +%d）：" % item_power, 13, Color(0.96, 0.84, 0.56)),
		sp._make_rich_label(ItemCatalog.format_inventory_bbcode(character.inventory, template, 16), 12),
		ui_label("系统：%s ｜ 签到 %d 次（连续 %d 天）｜ 势力贡献 %d ｜ 势力任务 %d" % [sys_text, character.checkin_total, character.checkin_streak, character.faction_contribution, character.faction_task_count], 12, Color(0.80, 0.90, 0.86)),
		ui_label(identity_tail if identity_tail != "" else "人生身份：%s" % character.identity_name(), 12, Color(0.78, 0.86, 0.92)),
	], 8))

	# 三层记忆
	_body.add_child(ui_section("回忆与人生摘要"))
	var mem_lines: Array[String] = []
	var retrieved: Array = MemoryManager.retrieve(character, {"limit": 6, "world_time": world.world_time}, world)
	for m in retrieved:
		mem_lines.append("第 %d 天  ·  %s" % [maxi(1,int(m.get("world_time", 0))), world.display_text(str(m.get("text", "")))])
	_body.add_child(ui_card([
		ui_label("人生摘要：%s" % (world.display_text(character.life_summary) if character.life_summary != "" else "尚未生成（每 %d 日自动摘要）" % MemoryManager.summary_interval_days()), 12, Color(0.88, 0.92, 0.90)),
		ui_label("近期记忆 %d 条 ｜ 重要长期记忆 %d 条 ｜ 决策记录 %d 条" % [character.memories.size(), character.important_memories.size(), character.decision_history.size()], 12, Color(0.78, 0.86, 0.90)),
		ui_label("\n".join(mem_lines) if not mem_lines.is_empty() else "暂无可检索记忆。", 12, Color(0.82, 0.86, 0.86)),
	], 8))
	# 年记自述与关系评语（AI 产出，随世界存档保存）
	var autobiography: Dictionary = AIPresence.get_autobiography(world, character.character_id)
	if bool(autobiography.get("visible", false)):
		_body.add_child(ui_card([
			ui_label("自述 · 第 %d 天" % maxi(1, int(autobiography.get("day", 0))), 12, Color(0.96, 0.84, 0.56)),
			ui_label(world.display_text(str(autobiography.get("text", ""))), 12, Color(0.88, 0.92, 0.90), true),
		], 8))
	var note_lines: Array[String] = []
	for tid in character.relations.keys():
		var note: Dictionary = AIPresence.get_relationship_note(world, character.character_id, str(tid))
		if not bool(note.get("visible", false)):
			continue
		var other: CharacterInstance = world.get_character(str(tid))
		if other == null:
			continue
		note_lines.append("%s：“%s”" % [other.name, str(note.get("text", ""))])
		if note_lines.size() >= 3:
			break
	if not note_lines.is_empty():
		_body.add_child(ui_card([
			ui_label("关系评语 · 心底话", 12, Color(0.96, 0.84, 0.56)),
			ui_label("\n".join(note_lines), 12, Color(0.86, 0.90, 0.88), true),
		], 8))
	# 境界纪事：每突破一个大境界由 AI 写一章小说体日志
	var realm_logs: Array = AIPresence.get_realm_logs(world, character.character_id)
	if not realm_logs.is_empty():
		_body.add_child(ui_section("境界纪事"))
		for idx in range(realm_logs.size() - 1, -1, -1):
			var log_entry: Dictionary = realm_logs[idx]
			_body.add_child(ui_card([
				ui_label("突破 · %s（第 %d 天）" % [str(log_entry.get("realm_name", "新境界")), maxi(1, int(log_entry.get("day", 0)))], 12, Color(0.96, 0.84, 0.56)),
				ui_label(world.display_text(str(log_entry.get("text", ""))), 12, Color(0.88, 0.92, 0.90), true),
			], 8))

func _resolve_world() -> WorldInstance:
	if world_id != "":
		var w: WorldInstance = sp.world_manager.get_world(world_id)
		if w != null:
			return w
	var current: WorldInstance = sp.session.get_current_world()
	if current != null:
		world_id = current.world_id
		return current
	var connected: Array = sp.world_manager.get_connected_worlds()
	if connected.size() > 0:
		world_id = connected[0].world_id
		return connected[0]
	return null

func _on_character_selected(index: int) -> void:
	if index < 0 or index >= _known_people.size():
		return
	var person: CharacterInstance = _known_people[index]
	sp._selected_character_id = person.character_id
	refresh(world_id, person.character_id)

func _set_buttons_enabled(enabled: bool) -> void:
	_open_relationship.disabled = not enabled
	_open_timeline.disabled = not enabled

func _open_current_relationship() -> void:
	if character_id != "":
		sp.open_relationship_graph(world_id, character_id)

func _open_current_timeline() -> void:
	if world_id != "":
		sp.open_event_timeline(world_id, "all")
