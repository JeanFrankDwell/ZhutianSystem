extends RefCounted
## 世界观察页的只读显示模型。页面负责节点装配，观察、跟随仍由会话控制器和管理器处理。

const AIPresence := preload("res://scripts/world/ai_presence.gd")

var world_manager: Node
var system_manager: Node
var quest_manager: Node
var session: Node
var ascension_manager: Node

func _init(worlds: Node, systems: Node, quests: Node, world_session: Node, ascensions: Node) -> void:
	world_manager = worlds
	system_manager = systems
	quest_manager = quests
	session = world_session
	ascension_manager = ascensions

func overview(world_id: String, selected_region_id: String, page_request: int, rewards_expanded: bool) -> Dictionary:
	var world: WorldInstance = world_manager.get_world(world_id)
	if world == null:
		return {"exists": false, "region_text": "尚未选择世界。", "events": [], "quests": []}
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var host: CharacterInstance = world.focus_host()
	var region_id: String = selected_region_id
	if region_id == "" and host != null:
		region_id = host.location_id
	var events_all: Array = world.journey_events(host)
	var recent: Array = []
	for index in range(events_all.size() - 1, -1, -1):
		var event = events_all[index]
		if event is Dictionary and journey_worthy(event):
			recent.append(event)
			if recent.size() == 6:
				break
	var chronicle: Dictionary = {}
	if host != null:
		for index in range(events_all.size() - 1, -1, -1):
			var candidate = events_all[index]
			if candidate is Dictionary and (candidate.has("ai_narrative")
				or candidate.get("event_type", "") in ["trail_discovered", "system_bound", "host_intent",
					"realm_breakthrough", "character_meeting", "battle_result", "master_injured", "last_ferry"]):
				chronicle = candidate
				break
	var friends: Array = world.known_people()
	var friend_total: int = maxi(0, friends.size() - 1)
	var friends_per_page: int = 8
	var page_count: int = maxi(1, ceili(float(friend_total) / float(friends_per_page)))
	var page: int = clampi(page_request, 0, page_count - 1)
	var friend_rows: Array = []
	if host != null:
		for index in range(1 + page * friends_per_page, mini(friends.size(), 1 + (page + 1) * friends_per_page)):
			var friend: CharacterInstance = friends[index]
			friend_rows.append({"id": friend.character_id, "name": friend.name, "character": friend})
	var quests: Array = []
	var claimed: Array = []
	if host != null:
		quests = quest_manager.get_quests_for_host(world.world_id, host.character_id)
		quests.sort_custom(func(left, right): return left.state == "active" and right.state != "active")
		for quest in quests:
			if quest.state == "rewarded":
				claimed.append(quest)
	var active_rows: Array = []
	for quest in quests:
		if quest.state != "rewarded":
			active_rows.append(quest_row(world, quest))
	var claimed_rows: Array = []
	for quest in claimed:
		claimed_rows.append(quest_row(world, quest))
	var follow_rows: Array = []
	if host != null:
		var visible_ids: Dictionary = _visible_character_ids(world, host)
		for hero in world.characters:
			if not visible_ids.has(hero.character_id):
				continue
			if not hero.is_competitor and hero.system_id != "" and hero != host and not hero.ascended:
				follow_rows.append({"id": hero.character_id, "name": hero.name})
	return {
		"exists": true,
		"world": world,
		"template": template,
		"host": host,
		"host_id": host.character_id if host != null else "",
		"title": "%s · %d 星世界" % [world.name, world.stars],
		"subtitle": "第 %d 天    ·    %s    ·    已回流 %d 信仰    ·    本界上限 %s" % [
			maxi(1, world.world_time), "尚未投放" if host == null else host.name + "的旅程",
			world.faith_contribution, template.get_realm_name(world.get_realm_limit()) if template != null else "未知",
		],
		"selected_region_id": region_id,
		"region_text": region_info_text(world, region_id),
		"friends": friend_rows,
		"friend_total": friend_total,
		"friend_page": page,
		"friend_pages": page_count,
		"friend_page_key": "%s/%s/%s" % [str(world.seed), world.world_id, host.character_id] if host != null else "",
		"events": recent,
		"chronicle": chronicle,
		"host_lines": host_lines(world, template, host),
		"thought": AIPresence.get_thought(world, host.character_id) if host != null else {"visible": false},
		"last_decision": AIPresence.latest_decision(host),
		"scribe_summary": AIPresence.get_scribe_summary(world),
		"realm_logs": AIPresence.get_realm_logs(world, host.character_id) if host != null else [],
		"ascension": ascension_summary(world, host),
		"peak_kill_list": peak_kill_list_summary(world, host),
		"quests": active_rows,
		"claimed": claimed_rows,
		"claimed_expanded": rewards_expanded,
		"follow": follow_rows,
		"duel": duel_summary(world, host),
	}

func _visible_character_ids(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var ids: Dictionary = {}
	if host != null:
		ids[host.character_id] = true
	for person in world.known_people():
		if person is CharacterInstance:
			ids[person.character_id] = true
	if host != null:
		for event in world.journey_events(host):
			if typeof(event) != TYPE_DICTIONARY:
				continue
			for participant_id in event.get("participants", []):
				if str(participant_id) != "":
					ids[str(participant_id)] = true
	if IntelManager.is_deep_unlocked(world):
		var deep: Dictionary = IntelManager.get_deep_intel(world)
		for key in ["observed_strong", "identified_hosts", "corrupted_strong_clues"]:
			var group = deep.get(key, {})
			if typeof(group) == TYPE_DICTIONARY:
				for character_id in group.keys():
					ids[str(character_id)] = true
	return ids

func journey_worthy(event: Dictionary) -> bool:
	if event.get("event_type", "") in ["host_cultivation", "npc_cultivation", "host_checkin", "special_checkin", "faith_return"]:
		return false
	var line := (str(event.get("narrative_text", "")) + str(event.get("ai_narrative", ""))).replace(" ", "").replace("＋", "+")
	return not ("修为+" in line and not event.get("event_type", "") in ["quest_completed", "realm_breakthrough", "host_peak_realm"])

func region_info_text(world: WorldInstance, region_id: String) -> String:
	if world == null or not world.seen_region(region_id):
		return "尚未踏足此地。"
	var region: Dictionary = world.get_region(region_id)
	var names: Array[String] = []
	var roads: Array[String] = []
	for character in world.known_people():
		if character.location_id == region_id and character.alive:
			names.append(character.name)
	for destination in region.connections:
		if world.seen_region(str(destination)):
			roads.append(world.get_region_name(destination))
	var role: String = str(RegionMapControl.REGION_TYPE_LABELS.get(region.type, "山野"))
	var info := "【%s · %s】%s\n此地相识：%s    ｜    已知道路：%s\n修炼加成 +%d%%    ·    %s" % [
		str(region.get("name", "")), role, str(region.get("description", "")),
		"、".join(names) if not names.is_empty() else "暂无",
		"、".join(roads) if not roads.is_empty() else "尚未探明",
		roundi(float(region.get("cultivation_bonus", 0.0)) * 100.0),
		"可签到" if bool(region.get("supports_checkin", false)) else "不可签到",
	]
	var rumor := AIPresence.get_region_rumor(world, region_id)
	if bool(rumor.get("visible", false)):
		info += "\n风闻：%s" % str(rumor.get("text", ""))
	return info

func host_lines(world: WorldInstance, template: WorldDefinition, host: CharacterInstance) -> Array[String]:
	if host == null:
		return ["投放一个系统后，宿主走过的地方会逐一出现在地图上。"]
	var realm_name: String = template.get_realm_name(host.realm) if template != null else "未知"
	var required: int = template.get_realm_required_progress(host.realm) if template != null else 100
	var talent_name: String = str(host.talent.get("name", "凡骨"))
	var lines: Array[String] = [
		"%s（%s） ｜ %d 岁 ｜ %s ｜ 性格：%s" % [host.name, host.gender_label(), host.age, host.identity_name(), host.personality],
		CombatPowerCalculator.get_detail_text(host),
		"天赋：%s ｜ 境界：%s（修为 %d / %d）｜ 健康 %d / 100" % [
			talent_name, realm_name, host.cultivation_progress, required, host.health,
		],
		"所在地：%s ｜ 当前行动：%s ｜ 状态：%s" % [
			world.get_region_name(host.location_id), HostBehavior.get_action_name(str(host.action_state)),
			"存活" if host.alive else "已故",
		],
		"个人目标：%s" % "、".join(host.personal_goals),
	]
	var system: SystemInstance = system_manager.get_system(host.system_id)
	if system != null:
		var names: Array[String] = []
		for affix_id in system.affixes:
			names.append(system_manager.get_affix_name(str(affix_id)))
		lines.append("绑定系统：%s（%s）｜ 词条：%s ｜ 信任度：%d" % [
			system_manager.get_system_name(system.system_type_id), system.personality,
			"、".join(names) if not names.is_empty() else "无", host.system_trust,
		])
	lines.append("签到：累计 %d 次 ｜ 连续 %d 天 ｜ 突破 %d 次 ｜ 到访区域 %d 处" % [
		host.checkin_total, host.checkin_streak, host.breakthrough_count, host.visited_regions.size(),
	])
	return lines

func ascension_summary(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	if host == null or host.realm < world.get_realm_limit() or host.ascended:
		return {"visible": false}
	var result: Dictionary = ascension_manager.evaluate_host(world.world_id, host.character_id)
	var body: String
	if ascension_manager.get_platform_level() <= 0:
		body = "已至%s最高境界。建造飞升台后，可在此发出接引邀请（主神殿 Lv.2 解锁）。" % world.name
	elif bool(result.get("eligible", false)):
		body = "飞升资格已备（%s 级）。发出邀请后，宿主会自行决定去留。" % str(result.get("rank", "A"))
	else:
		var reasons: Array = result.get("reasons", []) if typeof(result.get("reasons", [])) == TYPE_ARRAY else []
		body = "尚缺：" + "；".join(reasons)
		if not bool(result.get("checks", {}).get("sole_peak", true)):
			body += "\n可打开「飞升击杀名单」查看对手并发布击杀令。"
	return {"visible": true, "title": "飞升之路", "body": body}

func peak_kill_list_summary(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	if world == null or host == null or not host.alive or host.ascended or host.is_competitor or host.system_id == "":
		return {"visible": false, "count": 0, "order_target_id": ""}
	if int(host.realm) < world.get_realm_limit():
		return {"visible": false, "count": 0, "order_target_id": ""}
	var ids: Dictionary = {}
	for c in world.characters:
		if c is CharacterInstance and c.character_id != host.character_id and c.alive and not c.ascended and int(c.realm) >= world.get_realm_limit():
			ids[c.character_id] = true
	var order_id := ""
	var raw = world.world_flags.get("peak_hunt_order_" + host.character_id, {})
	if typeof(raw) == TYPE_DICTIONARY:
		order_id = str(raw.get("target_id", ""))
	elif typeof(raw) == TYPE_STRING:
		order_id = str(raw)
	if order_id != "" and not ids.has(order_id):
		order_id = ""
	# 宿主达到最高境界后入口常驻显示：即使当前没有目标，也可点开查看空名单说明。
	return {"visible": true, "count": ids.size(), "order_target_id": order_id}

func duel_summary(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	if host == null:
		return {"visible": false}
	var skill_names: Array[String] = []
	for skill_id in host.combat_skills:
		skill_names.append(str(SkillDefinition.get_skill(str(skill_id)).get("name", "秘术")))
	var replay_battle_id: String = ""
	var replay_tooltip: String = ""
	for index in range(world.battle_history.size() - 1, -1, -1):
		var record: Dictionary = world.battle_history[index]
		if record.get("record_type", "full") != "full":
			continue
		if record.get("combatants", []).any(func(character): return character.character_id == host.character_id):
			replay_battle_id = str(record.get("battle_id", ""))
			var combatant_names: Array[String] = []
			for character in record.get("combatants", []):
				combatant_names.append(str(character.name))
			replay_tooltip = "第 %d 天 · %s" % [int(record.get("world_day", 0)), " 对阵 ".join(combatant_names)]
			break
	return {
		"visible": true,
		"title": "%s · %s" % [host.get_school_name(), " / ".join(skill_names)],
		"can_practice": host.alive and not host.ascended,
		"replay_battle_id": replay_battle_id,
		"replay_tooltip": replay_tooltip,
	}

func quest_row(world: WorldInstance, quest: Dictionary) -> Dictionary:
	var is_player: bool = str(quest.get("source", "")) == quest_manager.SOURCE_PLAYER
	var definition: Dictionary = quest_manager.get_quest_definition(str(quest.get("quest_id", "")))
	if definition.is_empty() and typeof(quest.get("custom_def", null)) == TYPE_DICTIONARY:
		definition = quest["custom_def"]
	var name: String = quest_manager.get_quest_title(quest) if is_player else str(definition.get("name", quest_manager.get_quest_title(quest)))
	var state: String = str(quest.get("state", ""))
	var state_text: String = {
		"available": "可接取", "offered": "待宿主决定", "active": "进行中", "completed": "已完成（结算中）",
		"rewarded": "已领取奖励", "failed": "已失败", "declined": "宿主已拒绝（预留已退）",
		"cancelled": "玩家已取消（预留已退）",
	}.get(state, state)
	var main_line: String = "「%s」%s%s" % [name, state_text, "【玩家任务】" if is_player else ""]
	var description: String = str(quest.get("description", "")) if is_player else str(definition.get("description", ""))
	var target: int = maxi(1, int(definition.get("target", 1)))
	var progress: int = int(quest.get("progress", 0))
	var rewards: Array[String] = []
	if is_player:
		var custom: Dictionary = quest.get("custom_def", {}) if typeof(quest.get("custom_def", {})) == TYPE_DICTIONARY else {}
		var host_reward: Dictionary = custom.get("host_reward", {}) if typeof(custom.get("host_reward", {})) == TYPE_DICTIONARY else {}
		rewards.append("宿主修为 +%d" % int(host_reward.get("cultivation", 0)))
		var items = host_reward.get("items", {})
		if typeof(items) == TYPE_DICTIONARY:
			for item_id in items:
				rewards.append("%s×%d" % [world_manager.get_world_definition(world).get_resource_name(str(item_id)), int(items[item_id])])
		rewards.append("已预留信仰 %d（不返还/不增收益，取消失败退回）" % int(quest.get("reserved_faith", 0)))
	else:
		var host_reward2: Dictionary = definition.get("host_reward", {}) if typeof(definition.get("host_reward", {})) == TYPE_DICTIONARY else {}
		if int(host_reward2.get("cultivation", 0)) > 0:
			rewards.append("修为 +%d" % int(host_reward2.get("cultivation", 0)))
		var items2 = host_reward2.get("items", {})
		var template: WorldDefinition = world_manager.get_world_definition(world)
		if typeof(items2) == TYPE_DICTIONARY:
			for item_id in items2:
				rewards.append("%s×%d" % [template.get_resource_name(str(item_id)) if template != null else str(item_id), int(items2[item_id])])
		rewards.append("主世界信仰 +%d" % int(definition.get("faith_reward", 0)))
	var hint: String = ""
	if not is_player and str(definition.get("type", "")) == "visit_region_type" and state == "active":
		var target_type: String = str(definition.get("target_region_type", ""))
		var region_names: Array[String] = []
		for region in world.regions:
			if typeof(region) == TYPE_DICTIONARY and str(region.get("type", "")) == target_type and world.seen_region(region.region_id):
				region_names.append(str(region.get("name", region.get("region_id", ""))))
		hint = "目标区域：%s" % "、".join(region_names) if not region_names.is_empty() else "宿主尚在寻访灵脉。"
	return {
		"name": name,
		"main": main_line,
		"detail": "%s\n进度：%d / %d ｜ 奖励：%s" % [description, mini(progress, target), target, "、".join(rewards)],
		"hint": hint,
		"active": state in ["active", "completed"],
	}
