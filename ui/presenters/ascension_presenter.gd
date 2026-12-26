extends RefCounted
## 飞升名录与档案的显示模型。飞升、暂缓与接引仍由 AscensionManager 校验和结算。

var ascension_manager: Node
var system_manager: Node

func _init(ascensions: Node, systems: Node = null) -> void:
	ascension_manager = ascensions
	system_manager = systems

func ascended_list_view(filter_mode: String, sort_mode: String) -> Dictionary:
	var items: Array[AscendedCharacter] = []
	for raw in ascension_manager.get_all_ascended():
		if not (raw is AscendedCharacter):
			continue
		var ascended: AscendedCharacter = raw
		if filter_mode == "healthy" and ascended.is_injured():
			continue
		if filter_mode == "injured" and not ascended.is_injured():
			continue
		if filter_mode == "idle" and ascended.deployment_state != "idle":
			continue
		if filter_mode == "formation" and ascension_manager.get_formation_slot(ascended.ascended_id) == "":
			continue
		items.append(ascended)
	items.sort_custom(func(left: AscendedCharacter, right: AscendedCharacter) -> bool:
		if sort_mode == "world":
			return (left.origin_world_name + left.name) < (right.origin_world_name + right.name)
		if sort_mode == "name":
			return left.name < right.name
		return left.get_power_score() > right.get_power_score()
	)
	var rows: Array[Dictionary] = []
	for ascended in items:
		var rank: Dictionary = _rank_info(ascended.ascension_rank)
		rows.append({
			"id": ascended.ascended_id,
			"name": "%s ｜ %s" % [ascended.name, ascended.ascension_title],
			"rank": "◆ %s ｜ %s" % [str(rank.get("symbol", ascended.ascension_rank)), str(rank.get("title", ascended.ascension_rank))],
			"rank_color": str(rank.get("color", "#ffd76a")),
			"origin": "来自 %s（原 %s）｜ 战斗流派：%s ｜ 当前定位：%s" % [
				ascended.origin_world_name, ascended.original_realm_name, _school_display_name(ascended.combat_school), ascended.current_role,
			],
			"status": _status_text(ascended),
			"portrait_spec": ascended.portrait_spec,
		})
	return {"items": rows, "empty": rows.is_empty()}

func ascended_profile_view(requested_id: String) -> Dictionary:
	var ascended: AscendedCharacter = ascension_manager.get_ascended(requested_id)
	if ascended == null:
		var all_ascended: Array = ascension_manager.get_all_ascended()
		if all_ascended.is_empty():
			return {"empty": true}
		ascended = all_ascended[0]
	var rank: Dictionary = _rank_info(ascended.ascension_rank)
	var combat: Dictionary = ascended.combat_stats
	var attributes: Array[String] = []
	attributes.append("评级系数 ×%.2f（标准化境界 %d）｜ 生命 %d ｜ 法力 %d ｜ 攻击 %.1f ｜ 防御 %.1f ｜ 速度 %.1f" % [
		ascended.rank_coefficient, ascended.normalized_realm, int(combat.get("max_hp", 0)), int(combat.get("max_mp", 0)),
		float(combat.get("attack", 0.0)), float(combat.get("defense", 0.0)), float(combat.get("move_speed", 0.0)),
	])
	attributes.append("原世界境界：%s ｜ 流派：%s ｜ 技能：%s" % [
		ascended.original_realm_name, _school_display_name(ascended.combat_school), "、".join(_skill_names(ascended.combat_skills)),
	])
	attributes.append("继承系统词条：%s" % ("无" if ascended.inherited_affixes.is_empty() else "、".join(_affix_names(ascended.inherited_affixes))))
	attributes.append("护命继承：剩余 %d 次（耗尽的护命次数不会因飞升刷新）%s" % [
		ascended.life_guard_charges,
		" ｜ 护命配置：受致命伤时保留 %d 点生命并自动脱离战斗（共 %d 次）" % [
			int(ascended.life_guard_config.get("hp_after", 1)), maxi(1, int(ascended.life_guard_config.get("charges", 0))),
		] if not ascended.life_guard_config.is_empty() else "",
	])
	var equipment: Array[Dictionary] = []
	for raw in EquipmentManager.get_equipped(ascended.ascended_id):
		if typeof(raw) == TYPE_DICTIONARY:
			var item: Dictionary = raw
			equipment.append({
				"instance_id": str(item.get("instance_id", "")),
				"text": "%s ｜ %s ｜ 来源：%s" % [
					str(item.get("name", "")), _item_type_label(str(item.get("item_type", ""))),
					_acquisition_source_label(str(item.get("acquisition_source", ""))),
				],
			})
	var life: Array[String] = []
	life.append("普通记忆 %d 条 ｜ 重要记忆 %d 条 ｜ 原世界关系 %d 条 ｜ 人生目标 %d 条 ｜ 完整记忆与经历已随飞升保留。" % [
		ascended.memories.size(), ascended.important_memories.size(), ascended.relationship_snapshot.size(), ascended.personal_goals.size(),
	])
	for index in range(ascended.important_memories.size() - 1, maxi(-1, ascended.important_memories.size() - 6), -1):
		var memory = ascended.important_memories[index]
		var memory_text: String = str(memory.get("text", memory.get("summary", memory.get("content", "")))) if typeof(memory) == TYPE_DICTIONARY else str(memory)
		if memory_text.strip_edges() != "":
			life.append("· 重要记忆：%s" % memory_text)
	var relation_names: Array[String] = []
	for rid in ascended.relationship_snapshot:
		relation_names.append("%s(%+d)" % [
			_relationship_name(ascended.origin_world_id, str(rid)),
			int(ascended.relationship_snapshot[rid]),
		])
	if not relation_names.is_empty():
		life.append("原世界关系：%s" % "、".join(relation_names))
	var goals: Array[String] = []
	for goal in ascended.personal_goals:
		goals.append(str(goal.get("name", goal.get("text", "旧愿"))) if typeof(goal) == TYPE_DICTIONARY else str(goal))
	if not goals.is_empty():
		life.append("原世界目标：%s" % "、".join(goals))
	var corruption: Array[String] = []
	corruption.append("原污染值 %.1f ｜ 污染阶段 %s ｜ 净化状态：%s ｜ 曾被净化：%s" % [
		ascended.corruption_value, CharacterCorruption.stage_name(CharacterCorruption.stage_for_value(ascended.corruption_value)),
		{"none":"未净化","resisting":"抵抗中","purified":"已净化","sealed":"已封印","fallen":"已堕魔"}.get(ascended.purification_state, "未知"),
		"是" if ascended.was_purified else "否",
	])
	corruption.append("污染历史记录：%d 条" % ascended.corruption_history.size())
	for raw in ascended.corruption_history:
		if typeof(raw) == TYPE_DICTIONARY:
			corruption.append("· 第 %d 天 · %s %s" % [
				int(raw.get("day", 0)), "净化" if float(raw.get("delta", 0)) < 0 else "侵蚀", str(raw.get("text", "")),
			])
	return {
		"empty": false,
		"id": ascended.ascended_id,
		"name": ascended.name,
		"rank_text": "◆ %s ｜ %s" % [str(rank.get("symbol", ascended.ascension_rank)), str(rank.get("title", ascended.ascension_rank))],
		"rank_color": str(rank.get("color", "#ffd76a")),
		"portrait_spec": ascended.portrait_spec,
		"origin_line": "来自 %s（%d 星）｜ 原 %s ｜ 原系统 %s" % [
			ascended.origin_world_name, ascended.origin_world_stars, ascended.original_realm_name,
			_system_display_name(ascended.system_type_id, ascended.original_system_id),
		],
		"meta_line": "飞升时辰 %d ｜ 世界日 %d ｜ 当前定位：%s ｜ 对主神态度：%s（%d）" % [
			ascended.ascension_tick, ascended.ascension_world_day, ascended.current_role, ascended.attitude_label, ascended.attitude,
		],
		"status_line": _status_text(ascended),
		"parting_line": "飞升前评价：%s" % ascended.parting_words if ascended.attitude_label in ["敬仰", "信任"] else "",
		"attributes": attributes,
		"equipment": equipment,
		"life": life,
		"corruption": corruption,
		"origin_world_id": ascended.origin_world_id,
		"origin_character_id": ascended.origin_character_id,
	}

func platform_view() -> Dictionary:
	var ascended_list: Array = ascension_manager.get_all_ascended()
	var platform_built: bool = ascension_manager.get_platform_level() > 0
	var candidates: Array[Dictionary] = []
	for raw in ascension_manager.get_platform_candidates():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var record: Dictionary = raw
		var world_id: String = str(record.get("world_id", ""))
		var character_id: String = str(record.get("character_id", ""))
		var world = ascension_manager.world_manager.get_world(world_id) if ascension_manager.world_manager != null else null
		var host = world.get_character(character_id) if world != null else null
		if host == null:
			continue
		var evaluation: Dictionary = ascension_manager.evaluate_host_read_only(world_id, character_id)
		var state: String = str(evaluation.get("state", record.get("state", "not_eligible")))
		var rank: String = str(evaluation.get("rank", record.get("rank", "A")))
		var rank_data: Dictionary = _rank_info(rank)
		var lines: Array[String] = []
		lines.append("%s ｜ %s · %s ｜ %s ｜ 飞升评级 %s（%s）" % [
			host.name, world.name, world.get_realm_name(host.realm), _state_label_cn(state),
			rank, str(rank_data.get("title", "")),
		])
		lines.append("宿主状态：生命 %d ｜ 系统信任 %d ｜ 突破 %d 次 ｜ 声望 %d ｜ 当前境界圆满进度 %d/%d" % [
			host.health, host.system_trust, host.breakthrough_count, host.reputation,
			host.cultivation_progress, world.get_realm_required_progress(host.realm),
		])
		if bool(evaluation.get("eligible", false)):
			var goal_names: Array = evaluation.get("goal_names", []) if typeof(evaluation.get("goal_names", [])) == TYPE_ARRAY else []
			lines.append("人生目标：已完成「%s」" % "、".join(goal_names) if not goal_names.is_empty()
				else "合法替代目标：登临本界绝巅 / 突破 / 声望 / 世界信仰贡献（由真实人生数据判定）")
		else:
			var reasons: Array = evaluation.get("reasons", []) if typeof(evaluation.get("reasons", [])) == TYPE_ARRAY else []
			lines.append("未满足：" + "；".join(reasons))
		var record_state: Dictionary = ascension_manager.get_candidate_record(world_id, character_id)
		if not record_state.is_empty() and record_state.has("decision_mechanics"):
			var mechanics: Dictionary = record_state["decision_mechanics"]
			lines.append("累计邀请 %d 次 ｜ 上次答复：%s" % [
				int(record_state.get("invite_count", 0)), _state_label_cn(str(record_state.get("state", ""))),
			])
			lines.append("依据：信任 %.2f ｜ 感激 %.2f ｜ 疑虑 %.2f ｜ 抱负 %.2f ｜ 牵挂 %.2f ｜ 帮助 %d 次 ｜ 高风险 %d 次" % [
				float(mechanics.get("trust", 0.0)), float(mechanics.get("gratitude", 0.0)),
				float(mechanics.get("suspicion", 0.0)), float(mechanics.get("ambition", 0.0)),
				float(mechanics.get("attachment", 0.0)), int(mechanics.get("help_count", 0)),
				int(mechanics.get("high_risk_count", 0)),
			])
			var cooldown: int = int(record_state.get("cooldown_until_tick", 0)) - ascension_manager.get_main_tick()
			if cooldown > 0:
				lines.append("邀请冷却：剩余 %d 个时辰" % cooldown)
			if bool(record_state.get("respected", false)):
				lines.append("主神已尊重宿主留在原世界的选择（历史已记录）。")
		var actions: Array[Dictionary] = []
		if bool(evaluation.get("eligible", false)) and state != "ascended":
			if state == "accepted":
				actions.append({"kind": "confirm", "label": "举行飞升接引", "enabled": platform_built})
			elif state in ["eligible", "deferred", "declined", "not_eligible"]:
				actions.append({"kind": "invite", "label": "发出飞升邀请", "enabled": platform_built})
			if state in ["accepted", "eligible", "deferred"]:
				actions.append({"kind": "defer", "label": "暂缓接引", "enabled": true})
			if state == "declined" and not bool(record_state.get("respected", false)):
				actions.append({"kind": "respect", "label": "尊重宿主选择", "enabled": true})
		var existing_ascended: AscendedCharacter = ascension_manager.get_ascended_by_origin(world_id, character_id)
		if state == "ascended" and existing_ascended != null:
			actions.append({"kind": "profile", "label": "查看飞升者档案", "enabled": true,
				"ascended_id": existing_ascended.ascended_id})
		actions.append({"kind": "host_profile", "label": "查看宿主人生", "enabled": true})
		actions.append({"kind": "story", "label": "查看飞升剧情", "enabled": true})
		candidates.append({
			"world_id": world_id,
			"host_id": character_id,
			"name": host.name,
			"rank": rank,
			"rank_color": str(rank_data.get("color", "#ffd76a")),
			"rank_symbol": str(rank_data.get("symbol", rank)),
			"rank_title": str(rank_data.get("title", rank)),
			"lines": lines,
			"actions": actions,
			"state": state,
		})
	var invitation_lines: Array[String] = []
	var invitations: Array = ascension_manager.get_invitations()
	for index in range(invitations.size() - 1, maxi(-1, invitations.size() - 11), -1):
		var invitation: Dictionary = invitations[index]
		invitation_lines.append("时辰 %d · %s（%s）→ %s ｜ 评级 %s" % [
			int(invitation.get("tick", 0)), str(invitation.get("character_name", "")),
			_world_name(str(invitation.get("world_id", ""))), _state_label_cn(str(invitation.get("decision", ""))),
			str(invitation.get("rank", "")),
		])
	return {
		"ascended_count": ascended_list.size(),
		"summary": "飞升台 · 飞升者档案库 ｜ 已归档 %d 位 ｜ 不限飞升名额" % ascended_list.size(),
		"platform_line": "尚未建造飞升台：请先在主神殿 Lv.2 后建造飞升台。" if not platform_built
			else "飞升台保存评级、来源世界、记忆、关系、装备与人生纪事，不限制飞升名额；邀请发出后宿主会自主决定（接受 / 暂缓 / 婉拒），尊重其留在原世界的选择同样会被记录。",
		"candidates": candidates,
		"candidate_empty": candidates.is_empty(),
		"invitations": invitation_lines,
	}

func invite(world_id: String, host_id: String) -> Dictionary:
	var result: Dictionary = ascension_manager.invite_host(world_id, host_id)
	if bool(result.get("ok", false)):
		return {"ok": true, "message": "飞升邀请已发出：%s（评级 %s）。可查看飞升剧情。" % [
			_state_label_cn(str(result.get("decision", ""))),
			str(result.get("mechanics", {}).get("rank", "")) if typeof(result.get("mechanics", {})) == TYPE_DICTIONARY else "",
		]}
	return {"ok": false, "message": "无法发出邀请：%s" % str(result.get("reason", "未知原因"))}

func confirm(world_id: String, host_id: String) -> Dictionary:
	var result: Dictionary = ascension_manager.confirm_ascension(world_id, host_id)
	if bool(result.get("ok", false)):
		var ascended: AscendedCharacter = result.get("ascended", null)
		return {"ok": true, "ascended": ascended, "message": "飞升接引完成：%s 已登临神域（%s）。系统已解绑，原世界行动冻结。" % [
			ascended.name if ascended != null else host_id, ascended.ascension_rank if ascended != null else "",
		]}
	return {"ok": false, "message": "接引失败：%s" % str(result.get("reason", "未知原因"))}

func defer(world_id: String, host_id: String) -> Dictionary:
	var result: Dictionary = ascension_manager.defer_invitation(world_id, host_id, "主神选择暂缓接引")
	return {"ok": bool(result.get("ok", false)),
		"message": "已暂缓接引。" if bool(result.get("ok", false)) else str(result.get("reason", "无法暂缓"))}

func respect(world_id: String, host_id: String) -> Dictionary:
	var result: Dictionary = ascension_manager.respect_host_choice(world_id, host_id)
	return {"ok": bool(result.get("ok", false)),
		"message": "已尊重宿主留在原世界的选择，历史已记录。" if bool(result.get("ok", false)) else str(result.get("reason", "无法确认"))}

func story_view(filter_id: String) -> Dictionary:
	var stories: Array = ascension_manager.get_story_log(filter_id)
	var filter_text: String = "全部飞升纪事"
	if filter_id != "":
		var filtered: AscendedCharacter = ascension_manager.get_ascended(filter_id)
		filter_text = filtered.name if filtered != null else "指定飞升者"
	var rows: Array[Dictionary] = []
	for index in range(stories.size() - 1, -1, -1):
		var story = stories[index]
		if typeof(story) != TYPE_DICTIONARY:
			continue
		var meta: Dictionary = story.get("meta", {}) if typeof(story.get("meta", {})) == TYPE_DICTIONARY else {}
		var paragraphs: Array[String] = []
		var raw_paragraphs = story.get("paragraphs", [])
		if typeof(raw_paragraphs) == TYPE_ARRAY:
			for paragraph in raw_paragraphs:
				var line := str(paragraph)
				# 旧版本将内部编号写进纪事正文，只转换显示，不改原始存档。
				if story.get("stage") == "system_origin" and line.begins_with("原宿主系统 ") and "已解绑" in line:
					line = "原宿主系统已解绑，绑定历史已保留在系统档案中。"
				paragraphs.append(line)
		var mechanics_line: String = ""
		if meta.has("mechanics") and typeof(meta.get("mechanics")) == TYPE_DICTIONARY:
			var mechanics: Dictionary = meta["mechanics"]
			mechanics_line = "宿主的考量：信任 %.2f ｜ 感激 %.2f ｜ 疑虑 %.2f ｜ 抱负 %.2f ｜ 牵挂 %.2f ｜ 帮助 %d ｜ 高风险 %d ｜ 接受概率 %.2f ｜ 结果 %s" % [
				float(mechanics.get("trust", 0.0)), float(mechanics.get("gratitude", 0.0)),
				float(mechanics.get("suspicion", 0.0)), float(mechanics.get("ambition", 0.0)),
				float(mechanics.get("attachment", 0.0)), int(mechanics.get("help_count", 0)),
				int(mechanics.get("high_risk_count", 0)), float(mechanics.get("accept_chance", 0.0)),
				_state_label_cn(str(mechanics.get("decision", ""))),
			]
		var choices: Array = meta.get("choices", []) if typeof(meta.get("choices", [])) == TYPE_ARRAY else []
		rows.append({
			"title": "【%s】%s" % [_story_stage_label(str(story.get("stage", ""))), str(story.get("title", ""))],
			"meta": "时辰 %d ｜ 世界 %s ｜ 人物 %s" % [
				int(story.get("main_tick", 0)),
				str(meta.get("world_name", "")) if str(meta.get("world_name", "")) != "" else _world_name(str(meta.get("world_id", ""))),
				_character_name(str(meta.get("world_id", "")), str(meta.get("character_id", meta.get("ascended_id", "")))),
			],
			"body": "\n".join(paragraphs),
			"choices": "可选行动：" + "、".join(choices) if not choices.is_empty() else "",
			"mechanics": mechanics_line,
		})
	return {
		"filter_text": filter_text,
		"count": stories.size(),
		"rows": rows,
		"empty": rows.is_empty(),
	}

func _rank_info(rank: String) -> Dictionary:
	var ranks: Dictionary = ascension_manager.config.get("ranks", {}) if typeof(ascension_manager.config.get("ranks", {})) == TYPE_DICTIONARY else {}
	var config = ranks.get(rank, {})
	if typeof(config) != TYPE_DICTIONARY:
		return {"symbol": rank, "title": rank + "级飞升者", "color": "#ffd76a"}
	return {"symbol": str(config.get("symbol", rank)), "title": str(config.get("title", rank + "级飞升者")), "color": str(config.get("color", "#ffd76a"))}

func _status_text(ascended: AscendedCharacter) -> String:
	var slot: String = ascension_manager.get_formation_slot(ascended.ascended_id)
	var slot_text: String = {"front": "前卫", "mid": "中卫", "rear": "后卫"}.get(slot, "未编队")
	var injury: String = "健康"
	var remaining: int = maxi(0, ascended.injury_until_tick - ascension_manager.get_main_tick())
	if ascended.injury_state == "injured":
		injury = "受伤（还需 %d 时辰 恢复，战斗属性 ×%.1f）" % [remaining, ascended.get_injury_penalty()]
	elif ascended.injury_state == "recovering":
		injury = "恢复中（还需 %d 时辰，战斗属性 ×%.2f）" % [remaining, ascended.get_injury_penalty()]
	return "状态：%s ｜ 部署：%s ｜ 编队：%s" % [
		injury, {"idle":"待命","injured":"休养","deployed":"出战","defending":"守卫"}.get(ascended.deployment_state, "待命"), slot_text,
	]

func _school_display_name(school: String) -> String:
	return str({"sword":"剑修","body":"体修","mage":"法修","poison":"毒修"}.get(school, "未定流派"))

func _system_display_name(system_type_id: String, original_system_id: String = "") -> String:
	if system_type_id == "":
		return "已解绑系统" if original_system_id != "" else "无系统"
	if system_manager != null and system_manager.has_method("get_system_name"):
		var display_name: String = str(system_manager.get_system_name(system_type_id))
		if display_name != "" and display_name != system_type_id:
			return display_name
	return "未知系统"

func _skill_names(skill_ids: Array) -> Array[String]:
	var names: Array[String] = []
	for raw in skill_ids:
		names.append(str(SkillDefinition.get_skill(str(raw)).get("name", "秘术")))
	return names

func _affix_names(affix_ids: Array) -> Array[String]:
	var names: Array[String] = []
	for raw in affix_ids:
		var affix_id: String = str(raw)
		var display_name: String = str(system_manager.get_affix_name(affix_id)) if system_manager != null and system_manager.has_method("get_affix_name") else ""
		names.append(display_name if display_name != "" and display_name != affix_id else "未知词条")
	return names

func _item_type_label(item_type: String) -> String:
	return {"weapon":"武器","relic":"法宝","seal":"印玺","orb":"宝珠","lotus":"灵莲","bow":"长弓","array":"阵盘","lamp":"灵灯"}.get(item_type, item_type if item_type != "" else "道具")

func _acquisition_source_label(source: String) -> String:
	return {"top_secret_realm":"顶级秘境","corrupted_boss":"污染强者战利品","world_purified":"世界净化奖励","special_event":"特殊世界事件","ascension_gift":"宿主飞升携带","host_gift":"宿主主动赠予"}.get(source, "其他来源")

func _state_label_cn(state: String) -> String:
	return {
		"not_eligible": "未满足条件", "eligible": "可邀请", "invited": "已邀请",
		"accepted": "已接受邀请", "deferred": "暂缓", "declined": "婉拒",
		"ascending": "接引中", "ascended": "已飞升",
	}.get(state, "待定")

func _world_name(world_id: String) -> String:
	if ascension_manager.world_manager == null:
		return "未知世界"
	var world: WorldInstance = ascension_manager.world_manager.get_world(world_id)
	return world.name if world != null else "未知世界"

func _character_name(world_id: String, character_id: String) -> String:
	var ascended: AscendedCharacter = ascension_manager.get_ascended(character_id)
	if ascended != null and ascended.origin_world_id == world_id:
		return ascended.name
	if ascension_manager.world_manager == null or character_id == "":
		return "—"
	var world: WorldInstance = ascension_manager.world_manager.get_world(world_id)
	if world == null:
		return "未知人物"
	var character: CharacterInstance = world.get_character(character_id)
	return character.name if character != null else "未知人物"

func _relationship_name(world_id: String, character_id: String) -> String:
	if ascension_manager.world_manager == null or character_id == "":
		return "故人"
	var world: WorldInstance = ascension_manager.world_manager.get_world(world_id)
	if world == null:
		return "故人"
	var character: CharacterInstance = world.get_character(character_id)
	return character.name if character != null else "故人"

func _story_stage_label(stage: String) -> String:
	if stage.begins_with("invitation_"):
		return "接引邀请"
	return {
		"first_meeting": "初见主神", "farewell": "告别宿主", "arrival": "登神长阶",
		"arrival_gate": "登神长阶", "meet_ascended": "结识同道",
		"system_origin": "系统起源", "origin": "系统起源", "invitation": "接引邀请",
	}.get(stage, "往事")
