extends RefCounted
## 世界情报的只读显示模型。深层字段只经 IntelManager 解锁后的公开观测结果进入页面。

var world_manager: Node

func _init(worlds: Node) -> void:
	world_manager = worlds

func intel_view(world_id: String) -> Dictionary:
	var world: WorldInstance = world_manager.get_world(world_id)
	if world == null:
		return {"valid": false, "title": "世界情报", "star_line": "", "cultivation_line": "", "public_line": "", "anomaly_lines": [], "locked": true, "sections": []}
	var basic: Dictionary = IntelManager.get_basic_info(world)
	var unlocked: bool = IntelManager.is_deep_unlocked(world)
	var tags: Array[String] = []
	for tag in IntelManager.get_visible_state_tags(world):
		tags.append({"normal":"正常","system_competition":"竞争","demon_corruption":"天魔污染","world_disaster":"世界灾变","collapsed":"已崩溃"}.get(str(tag), str(tag)))
	var view: Dictionary = {
		"valid": true,
		"title": "%s · %s ｜ %s" % [world.name, StarConfig.star_name(world.stars), " / ".join(tags)],
		"star_line": "",
		"cultivation_line": _cultivation_line(world_manager.get_world_definition(world), world.stars),
		"public_line": "公开修炼概况：%s" % _public_cultivation_text(basic, world),
		"anomaly_lines": [],
		"locked": not unlocked,
		"sections": [],
	}
	for sign_data in IntelManager.get_visible_anomaly_signs(world):
		if typeof(sign_data) == TYPE_DICTIONARY:
			view["anomaly_lines"].append("%s（%s ｜ 来源：%s ｜ 观测日：第 %d 天）" % [
				str(sign_data.get("text", "")), _confidence_label(str(sign_data.get("confidence", "suspected"))),
				str(sign_data.get("source", "未知")), int(sign_data.get("observed_day", -1)),
			])
	if unlocked:
		_build_deep_sections(world, view["sections"])
	return view

func pollution_view(world_id: String) -> Dictionary:
	var world: WorldInstance = world_manager.get_world(world_id)
	if world == null:
		return {"valid": false, "title": "世界污染面板", "locked": true, "message": "世界不存在或尚未选择世界。", "confidence_line": "", "stats_line": "", "crisis_line": "", "sources": [], "regions": [], "changes": []}
	var data: Dictionary = IntelManager.get_world_pollution_view(world)
	if not bool(data.get("known", false)):
		return {
			"valid": true,
			"title": "%s · 世界污染面板" % world.name,
			"locked": true,
			"message": str(data.get("message", "尚未获得世界深层情报（圣天眼可解锁）")),
			"confidence_line": "情报状态：未知（置信度：%s）" % _confidence_label(str(data.get("confidence", "unknown"))),
			"stats_line": "", "crisis_line": "", "sources": [], "regions": [], "changes": [],
		}
	var trend_names := {"rising":"上升","falling":"下降","stable":"平稳","unknown":"未知"}
	var source_lines: Array[String] = []
	for source in data.get("discovered_sources", []):
		if typeof(source) != TYPE_DICTIONARY:
			continue
		source_lines.append("%s · %s ｜ 区域：%s ｜ 强度 %.1f ｜ %s ｜ 净化需求：%s" % [
			str(source.get("name", source.get("source_id", ""))),
			"已封印" if bool(source.get("sealed", false)) else ("活跃" if bool(source.get("active", false)) else "已失效"),
			str(source.get("region_name", source.get("region_id", ""))), float(source.get("strength", 0.0)),
			_confidence_label(str(source.get("confidence", "confirmed"))),
			_purify_cost(_dict(source.get("purification_requirements"))),
		])
	var region_lines: Array[String] = []
	for region in data.get("corrupted_regions", []):
		if typeof(region) == TYPE_DICTIONARY:
			region_lines.append("%s：%d（%s）" % [
				str(region.get("region_name", region.get("region_id", ""))),
				int(round(float(region.get("value", 0.0)))), str(region.get("stage_name", "")),
			])
	var change_lines: Array[String] = []
	var changes: Array = _array(data.get("change_log"))
	for index in range(changes.size() - 1, maxi(-1, changes.size() - 9), -1):
		if typeof(changes[index]) == TYPE_DICTIONARY:
			var entry: Dictionary = changes[index]
			change_lines.append("第 %d 天：%+.2f（%s）%s" % [
				int(entry.get("day", 0)), float(entry.get("delta", 0.0)), _cause(str(entry.get("reason", ""))),
				" ｜ " + str(entry.get("detail", "")) if str(entry.get("detail", "")) != "" else "",
			])
	return {
		"valid": true,
		"title": "%s · 世界污染面板（圣天眼观测 ｜ 置信度：%s）" % [
			world.name, _confidence_label(str(data.get("confidence", "confirmed"))),
		],
		"locked": false,
		"message": "",
		"confidence_line": "",
		"stats_line": "污染值：%d / 100 ｜ 阶段：%s ｜ 趋势：%s ｜ 净化进度：%.1f%% ｜ 抵抗强度：%.1f" % [
			int(round(float(data.get("value", 0.0)))), str(data.get("stage_name", "未知")),
			trend_names.get(str(data.get("trend", "unknown")), "未知"),
			float(data.get("purification_progress", 0.0)) * 100.0, float(data.get("resistance_strength", 0.0)),
		],
		"crisis_line": "危机状态：%s ｜ 世界结局：%s ｜ 宿主结局：%s" % [
			{"host_fallen":"宿主堕魔","sealed":"暂时封印","collapsed":"世界崩溃"}.get(str(data.get("crisis_state", "")), "无"),
			str(data.get("world_outcome_name", "尚未终局")), str(data.get("host_outcome_name", "尚未终局")),
		],
		"sources": source_lines,
		"regions": region_lines,
		"changes": change_lines,
	}

func ending_view(world_id: String) -> Dictionary:
	var world: WorldInstance = world_manager.get_world(world_id)
	if world == null:
		return {"valid": false, "title": "世界终局", "world_outcome": "世界不存在或尚未选择世界。", "host_outcome": "", "deep": false, "key_people": [], "factions": [], "history": [], "rewards": []}
	var deep: bool = IntelManager.is_deep_unlocked(world)
	var summary: Dictionary = CorruptionManager.get_summary(world) if deep else {}
	var world_outcome: String = str(summary.get("world_outcome", "")) if deep else ""
	var host_outcome: String = str(summary.get("host_outcome", "")) if deep else ""
	if world.get_world_state() == WorldInstance.WORLD_STATE_COLLAPSED:
		world_outcome = "collapsed"
	var world_name: String = str(summary.get("world_outcome_name", "")) if deep else (CorruptionManager.world_ending_name(world_outcome) if world_outcome != "" else "")
	var host_name: String = str(summary.get("host_outcome_name", "")) if deep else ""
	var view: Dictionary = {
		"valid": true,
		"title": "%s · 世界终局" % world.name,
		"world_outcome": "世界结局：%s" % (world_name if world_name != "" else "尚未终局"),
		"host_outcome": "宿主结局：%s" % (host_name if host_name != "" else "尚未终局（宿主结局与世界结局分别记录）"),
		"deep": deep,
		"key_people": [], "factions": [], "history": [], "rewards": [],
	}
	if not deep:
		return view
	var state: Dictionary = CorruptionManager.ensure_state(world)
	var host: CharacterInstance = world.focus_host()
	if host != null:
		view["key_people"].append("已投放宿主：%s ｜ %s ｜ 存活：%s ｜ 污染阶段：%s" % [
			host.name, world.get_realm_name(host.realm), "是" if host.alive else "否",
			CharacterCorruption.stage_name(host.corruption_stage),
		])
	var deep_intel: Dictionary = IntelManager.get_deep_intel(world)
	var corrupted_clues: Dictionary = _dict(deep_intel.get("corrupted_strong_clues"))
	for cid in corrupted_clues.keys():
		var clue: Dictionary = _dict(corrupted_clues[cid])
		var clue_name: String = str(clue.get("name", ""))
		if clue_name == "":
			continue
		view["key_people"].append("被侵蚀者：%s（%s，污染 %d）" % [
			clue_name, str(clue.get("stage_name", "未知阶段")), int(round(float(clue.get("value", 0.0)))),
		])
	if str(state.get("host_outcome", "")) == "host_fallen":
		view["key_people"].append("宿主已完全魔化：保留人物身份、记忆与系统绑定历史；等待后续解救/净化事件。")
	for fid in world.faction_states.keys():
		var faction_state = world.faction_states[fid]
		if typeof(faction_state) == TYPE_DICTIONARY:
			var region_names: Array[String] = []
			for rid in faction_state.get("controlled_regions", []):
				region_names.append(world.get_region_name(str(rid)))
			view["factions"].append("%s ｜ 控制区域：%s ｜ 声望 %d" % [
				world.get_faction_name(str(fid)), "、".join(region_names) if not region_names.is_empty() else "暂无",
				int(faction_state.get("reputation", 0)),
			])
	var cooperation: Dictionary = _dict(world.competition_state.get("cooperations", {}))
	if not cooperation.is_empty():
		view["factions"].append("竞争宿主合作关系：%d 组" % cooperation.size())
	var history: Array = _array(state.get("endings_history"))
	for raw in history:
		if typeof(raw) == TYPE_DICTIONARY:
			var entry: Dictionary = raw
			var kind: String = str(entry.get("type", ""))
			var name: String = CorruptionManager.world_ending_name(str(entry.get("ending", ""))) if kind == "world" else CorruptionManager.host_ending_name(str(entry.get("ending", "")))
			var cause: String = _cause(str(entry.get("reason", "")))
			view["history"].append("第 %d 天 · %s结局：%s%s" % [
				int(entry.get("day", 0)), "世界" if kind == "world" else "宿主", name,
				" ｜ " + cause if cause != "" else "",
			])
	var changes: Array = _array(state.get("change_log"))
	for index in range(changes.size() - 1, maxi(-1, changes.size() - 11), -1):
		if typeof(changes[index]) == TYPE_DICTIONARY:
			var log_entry: Dictionary = changes[index]
			view["history"].append("第 %d 天 · 污染 %+.2f（%s）" % [
				int(log_entry.get("day", 0)), float(log_entry.get("delta", 0.0)), _cause(str(log_entry.get("reason", ""))),
			])
	view["rewards"].append("世界累计信仰贡献：%d ｜ 信仰倍率：×%.2f" % [world.faith_contribution, world.get_faith_multiplier()])
	var purification: Dictionary = _dict(state.get("purification_quest"))
	if not purification.is_empty():
		var rewards: Dictionary = _dict(purification.get("rewards"))
		view["rewards"].append("净化任务：%s ｜ 状态：%s ｜ 奖励：信仰 +%d" % [
			str(purification.get("title", "")),
			{"active":"进行中","completed":"已完成","failed":"失败","rewarded":"已领奖"}.get(str(purification.get("state", "")), "待领取"),
			int(rewards.get("faith", 0)),
		])
	var archive: Dictionary = _dict(state.get("archive_snapshot"))
	if not archive.is_empty():
		var rescue: Dictionary = _dict(state.get("rescue_interface"))
		view["rewards"].append("最终归档：第 %d 天归档 ｜ 已释放投射门名额 ｜ 救援：%s" % [
			int(archive.get("day", 0)), "保留" if bool(rescue.get("available", false)) else "未开启",
		])
	return view

func _build_deep_sections(world: WorldInstance, sections: Array) -> void:
	var deep: Dictionary = IntelManager.get_deep_intel(world)
	var observed_day: int = int(deep.get("deep_observed_day", -1))
	sections.append({
		"title": "圣天眼深层情报（观测日：第 %d 天 ｜ 来源：圣天眼观测）" % observed_day,
		"body": "以下内容仅来自已经观测到的世界事实。",
		"color": Color(0.88, 0.90, 0.84),
	})
	var major: Dictionary = _dict(deep.get("major_factions"))
	var faction_lines: Array[String] = []
	for fid in major.keys():
		var faction: Dictionary = _dict(major[fid])
		var region_names: Array[String] = []
		for rid in faction.get("controlled_regions", []):
			region_names.append(world.get_region_name(str(rid)))
		faction_lines.append("%s（首领：%s ｜ 声望 %d ｜ 资源 %d ｜ 控制：%s ｜ %s）" % [
			str(faction.get("name", fid)), str(faction.get("leader_name", "无")), int(faction.get("reputation", 0)),
			int(faction.get("resource_total", 0)), "、".join(region_names) if not region_names.is_empty() else "无",
			_confidence_label(str(faction.get("confidence", "confirmed"))),
		])
	sections.append({"title": "【主要势力】", "body": "\n".join(faction_lines) if not faction_lines.is_empty() else "无", "color": Color(0.88, 0.90, 0.84)})
	var relations: Dictionary = _dict(deep.get("faction_relations"))
	var relation_lines: Array[String] = []
	for key in relations.keys():
		var relation: Dictionary = _dict(relations[key])
		relation_lines.append("%s ↔ %s：%+d" % [str(relation.get("a_name", "")), str(relation.get("b_name", "")), int(relation.get("relation", 0))])
	sections.append({"title": "【势力关系】", "body": "\n".join(relation_lines) if not relation_lines.is_empty() else "暂无势力间关系记录", "color": Color(0.86, 0.90, 0.90)})
	var strong: Dictionary = _dict(deep.get("observed_strong"))
	var strong_lines: Array[String] = []
	for cid in strong.keys():
		var person: Dictionary = _dict(strong[cid])
		var actual: CharacterInstance = world.get_character(str(cid))
		strong_lines.append("%s · %s · %s ｜ 势力：%s ｜ 流派：%s ｜ 声望 %d" % [
			str(person.get("name", cid)), str(person.get("realm_name", "")), actual.status_name() if actual != null else "修士",
			str(person.get("faction_name", "")), str(person.get("school", "")), int(person.get("reputation", 0)),
		])
	sections.append({"title": "【观测到的重要强者】", "body": "\n".join(strong_lines) if not strong_lines.is_empty() else "无", "color": Color(0.90, 0.88, 0.80)})
	var hosts: Dictionary = _dict(deep.get("identified_hosts"))
	var host_lines: Array[String] = []
	for cid in hosts.keys():
		var host_data: Dictionary = _dict(hosts[cid])
		host_lines.append("%s（%s · 势力 %s · 体系 %s）" % [
			str(host_data.get("name", cid)), str(host_data.get("realm_name", "")),
			str(host_data.get("faction_name", "")), str(host_data.get("competitor_type", "系统宿主")),
		])
	sections.append({"title": "【已识别的其他系统宿主】", "body": "\n".join(host_lines) if not host_lines.is_empty() else "未识别到其他系统宿主", "color": Color(0.96, 0.86, 0.68)})
	var corruption: Dictionary = _dict(deep.get("world_corruption"))
	var corruption_text: String = "未知"
	if bool(corruption.get("known", false)):
		corruption_text = "%d / 100 · %s 阶段（%s ｜ 来源：%s ｜ 观测日：第 %d 天）" % [
			int(round(float(corruption.get("value", 0.0)))), str(corruption.get("stage_name", "")),
			_confidence_label(str(corruption.get("confidence", "confirmed"))), str(corruption.get("source", "圣天眼观测")),
			int(corruption.get("observed_day", observed_day)),
		]
	sections.append({"title": "【世界污染等级】", "body": corruption_text, "color": Color(0.90, 0.76, 0.94)})
	var polluted: Dictionary = _dict(deep.get("discovered_polluted_regions"))
	var polluted_lines: Array[String] = []
	for rid in polluted.keys():
		var region: Dictionary = _dict(polluted[rid])
		polluted_lines.append("%s：污染 %d（%s）" % [str(region.get("region_name", rid)), int(round(float(region.get("value", 0.0)))), str(region.get("stage_name", ""))])
	sections.append({"title": "【已发现的污染区域】", "body": "\n".join(polluted_lines) if not polluted_lines.is_empty() else "未发现污染区域", "color": Color(0.88, 0.80, 0.94)})
	var clues: Dictionary = _dict(deep.get("corrupted_strong_clues"))
	var clue_lines: Array[String] = []
	for cid in clues.keys():
		var clue: Dictionary = _dict(clues[cid])
		clue_lines.append("%s（%s ｜ 位置：%s ｜ 线索：%s ｜ %s）" % [
			str(clue.get("name", cid)), str(clue.get("stage_name", "")), str(clue.get("region_name", "")),
			str(clue.get("clue", "")), _confidence_label(str(clue.get("confidence", "confirmed"))),
		])
	sections.append({"title": "【被侵蚀强者线索】", "body": "\n".join(clue_lines) if not clue_lines.is_empty() else "暂无线索", "color": Color(0.94, 0.78, 0.82)})
	var opportunities: Dictionary = _dict(deep.get("special_opportunities"))
	var opportunity_lines: Array[String] = []
	for oid in opportunities.keys():
		var opportunity: Dictionary = _dict(opportunities[oid])
		opportunity_lines.append("%s（%s ｜ 类型：%s ｜ %s）" % [
			str(opportunity.get("name", "无名机缘")), str(opportunity.get("region_name", "")),
			{"secret_realm":"秘境","opportunity":"机缘","treasure":"宝藏","ruins":"遗迹"}.get(str(opportunity.get("kind", "")), "奇遇"),
			_confidence_label(str(opportunity.get("confidence", "suspected"))),
		])
	sections.append({"title": "【特殊机缘线索】", "body": "\n".join(opportunity_lines) if not opportunity_lines.is_empty() else "暂无线索", "color": Color(0.86, 0.90, 0.78)})

func _dict(value) -> Dictionary:
	return value if typeof(value) == TYPE_DICTIONARY else {}

func _array(value) -> Array:
	return value if typeof(value) == TYPE_ARRAY else []

func _purify_cost(requirement: Dictionary) -> String:
	if requirement.is_empty():
		return "无"
	var item_name: String = {"purification_crystal":"净化水晶","spirit_stone":"灵石"}.get(str(requirement.get("item", "")), "净化材料")
	return "%s × %d" % [item_name, int(requirement.get("count", 1))]

func _cause(value: String) -> String:
	var key: String = value.get_slice(":", 0)
	return str({"settlement_tick":"魔气蔓延","seal_source":"封印污染源","npc_suppress":"修士压制",
		"host_fallen":"宿主堕魔","crusade":"讨伐","purification":"净化","collapse":"天地崩塌",
		"":"", "world_collapse":"世界崩溃"}.get(key, "局势变化" if value.is_valid_ascii_identifier() or "_" in value else value))

func _cultivation_line(template: WorldDefinition, stars: int) -> String:
	if template == null:
		return ""
	var system: Dictionary = template.cultivation_system
	var ladder: Array[String] = []
	var limit: int = StarConfig.get_realm_limit(stars if stars > 0 else template.stars)
	for index in range(limit + 1):
		ladder.append(template.get_realm_name(index))
	return "修行体系：%s（%s / %s） ｜ %s  ·  本界上限 %s" % [
		system.get("name", template.display_name), system.get("energy_name", "灵气"),
		system.get("resource_name", "修为"), " → ".join(ladder), ladder.back(),
	]

func _public_cultivation_text(basic: Dictionary, world: WorldInstance = null) -> String:
	var summary: Dictionary = _dict(basic.get("public_cultivation_summary"))
	var by_realm: Dictionary = _dict(summary.get("by_realm"))
	var world_by_realm: Dictionary = _dict(summary.get("world_by_realm"))
	var world_total: int = int(summary.get("world_cultivators", 0))
	if world_total > 0 and not world_by_realm.is_empty():
		var world_parts: Array = _realm_parts(world_by_realm, world)
		var named_parts: Array = _realm_parts(by_realm, world)
		return "全界修士约 %d 人（%s）；名册在册 %d 人%s" % [
			world_total, "、".join(world_parts), int(summary.get("total_alive", 0)),
			("（%s）" % "、".join(named_parts)) if not named_parts.is_empty() else "",
		]
	var parts: Array = _realm_parts(by_realm, world)
	return "存活 %d 人%s" % [int(summary.get("total_alive", 0)), "（%s）" % "、".join(parts) if not parts.is_empty() else ""]

func _realm_parts(by_realm: Dictionary, world: WorldInstance) -> Array:
	var keys: Array = by_realm.keys()
	keys.sort_custom(func(a, b): return int(str(a)) < int(str(b)))
	var parts: Array[String] = []
	for key in keys:
		var realm_label: String = world.get_realm_name(int(str(key))) if world != null else StarConfig.get_realm_name(int(str(key)))
		parts.append("%s %d 人" % [realm_label, int(by_realm[key])])
	return parts

func _confidence_label(confidence: String) -> String:
	return {"confirmed": "已确认", "suspected": "疑似"}.get(confidence, "未知")
