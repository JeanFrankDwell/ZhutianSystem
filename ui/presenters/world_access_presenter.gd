extends RefCounted
## 观测台与投射门的可见数据与操作适配。页面只负责固定控件和动态条目显示。

var world_manager: Node
var building_manager: Node
var system_manager: Node
var game_state: Node

func _init(worlds: Node, buildings: Node, systems: Node, state: Node) -> void:
	world_manager = worlds
	building_manager = buildings
	system_manager = systems
	game_state = state

func observatory_view() -> Dictionary:
	var obs: BuildingInstance = building_manager.get_instance_by_building_id("observatory")
	var view: Dictionary = {"has_building": obs != null, "candidates": [], "connected": []}
	if obs == null:
		view["summary"] = "尚未建造「诸天观测台」"
		view["cost_line"] = "请先在主世界建造诸天观测台（基础成本 20 信仰），建成后方可探索世界。"
		view["stats_line"] = ""
		view["ecology_line"] = ""
		view["block_reason"] = "尚未建造观测台"
		view["explore_text"] = "探索新世界"
		view["explore_hint"] = ""
		return view
	var template: WorldDefinition = world_manager.get_world_definition(_sample_world(obs)) if _sample_world(obs) != null else null
	var max_star: int = world_manager.get_max_explorable_star()
	var base_cost: int = world_manager.get_exploration_base_cost()
	var discount: int = world_manager.get_exploration_discount()
	var cost: int = world_manager.get_exploration_cost()
	var cost_line: String = "探索费用：%d 信仰" % cost
	if discount > 0:
		cost_line += "（基础 %d − 星门共鸣减免 %d）" % [base_cost, discount]
	else:
		cost_line += "（基础 %d；与诸天投射门相邻激活「星门共鸣」可减免 2）" % base_cost
	view["summary"] = "观测台等级：Lv.%d / %d ｜ 状态：%s ｜ 可探索最高星级：%d 星" % [
		obs.level, 5, "启用中" if obs.enabled else "已停用", max_star,
	]
	view["cost_line"] = cost_line
	view["stats_line"] = "已发现世界总数：%d ｜ 当前候选世界：%d ｜ 星门共鸣：%s" % [
		world_manager.get_discovered_world_count(), world_manager.get_candidate_count(),
		"已激活" if building_manager.has_combo("stargate_resonance") else "未激活",
	]
	view["ecology_line"] = "诸天生态：新发现世界有 %d%% 概率为竞争世界、%d%% 概率存在天魔污染（独立判定）；污染可能演化为世界灾变。拥有诸天镜时一次探索显现 3 个候选世界，仅可择一连接。" % [
		int(round(CompetitionManager.get_competition_chance() * 100.0)),
		int(round(CorruptionManager.get_corruption_chance() * 100.0)),
	]
	view["block_reason"] = world_manager.get_exploration_block_reason()
	view["explore_text"] = "探索新世界（%d 信仰）" % cost
	view["explore_hint"] = "每次探索消耗 %d 信仰；失败不扣费；每次发现 %d 个候选世界（仅择一连接）。" % [
		cost, world_manager.get_exploration_candidate_count(),
	]
	var candidates: Array = world_manager.get_candidate_worlds()
	for index in range(candidates.size()):
		view["candidates"].append(_candidate_view(candidates[index], candidates.size(), index))
	for world in world_manager.get_connected_worlds():
		view["connected"].append(_connected_view(world))
	return view

func explore() -> Dictionary:
	var result: Dictionary = game_state.request_explore_world()
	if not bool(result.get("ok", false)):
		return {"ok": false, "message": "无法探索：%s" % str(result.get("reason", "未知原因"))}
	var world: WorldInstance = result.get("world", null)
	if world == null:
		return {"ok": true, "message": "探索成功"}
	return {"ok": true, "message": "探索成功：发现 %s（%d 星%s），消耗 %d 信仰" % [
		world.name, world.stars, " · 竞争世界" if world.is_competition_world() else "", int(result.get("cost", 0)),
	], "world": world}

func accept_candidate(world_id: String) -> Dictionary:
	if game_state.request_accept_candidate(world_id):
		return {"ok": true, "message": "已接受候选世界并建立正式连接"}
	var reason: String = world_manager.get_connect_block_reason(world_id)
	return {"ok": false, "message": "无法连接：%s" % (reason if reason != "" else "条件不满足")}

func abandon_round() -> Dictionary:
	if world_manager.abandon_candidate_round():
		return {"ok": true, "message": "已放弃整轮候选世界，可重新探索"}
	return {"ok": false, "message": "放弃失败：当前没有候选轮次"}

func abandon_candidate(world_id: String) -> Dictionary:
	if game_state.request_abandon_candidate(world_id):
		return {"ok": true, "message": "已放弃候选世界"}
	return {"ok": false, "message": "放弃失败：候选世界不存在"}

func gate_view() -> Dictionary:
	var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
	var capacity: int = building_manager.get_world_capacity()
	var view: Dictionary = {"has_gate": gate != null, "connected": [], "candidate": {}, "idle": []}
	if gate == null:
		view["summary"] = "尚未建造「诸天投射门」"
		view["rules"] = "请先在主世界建造诸天投射门（2×2，基础成本 30 信仰）。没有投射门时，候选世界无法建立连接，系统也无法投放。"
		view["capacity_warning"] = ""
	else:
		view["summary"] = "投射门等级：Lv.%d / 5 ｜ 状态：%s ｜ 连接容量：%d ｜ 已占用：%d" % [
			gate.level, "启用中" if gate.enabled else "已停用", capacity, world_manager.get_connected_count(),
		]
		view["rules"] = "连接规则：候选世界不占名额；接受候选即建立连接并占用 1 个名额；同一世界不能重复连接；停用投射门后无法连接或投放。"
		view["capacity_warning"] = "投射门未启用或容量为 0，无法连接世界或投放系统。" if capacity <= 0 else ""
	for world in world_manager.get_connected_worlds():
		view["connected"].append(_gate_world_view(world))
	var candidate: WorldInstance = world_manager.get_candidate_world()
	if candidate != null:
		var block: String = world_manager.get_connect_block_reason(candidate.world_id)
		view["candidate"] = {
			"title": "发现候选世界：%s（%d 星），尚未建立连接。" % [candidate.name, candidate.stars],
			"body": "候选世界不占用连接名额，接受后才占用。" if block == "" else "当前无法连接：%s" % block,
			"blocked": block != "",
		}
	for system in system_manager.get_idle_researched_systems():
		var affix_names: Array[String] = []
		for affix_id in system.affixes:
			affix_names.append(system_manager.get_affix_name(str(affix_id)))
		view["idle"].append("◆ %s · %s ｜ 词条：%s ｜ 投放费用 %d 信仰" % [
			system.personality, system_manager.get_system_name(system.system_type_id),
			"、".join(affix_names) if not affix_names.is_empty() else "无", system_manager.get_deploy_cost(),
		])
	return view

func _sample_world(obs: BuildingInstance) -> WorldInstance:
	var connected: Array = world_manager.get_connected_worlds()
	if not connected.is_empty():
		return connected[0]
	return world_manager.get_candidate_world()

func _candidate_view(candidate: WorldInstance, total: int, index: int) -> Dictionary:
	var template: WorldDefinition = world_manager.get_world_definition(candidate)
	var lines: Array[String] = []
	lines.append("【候选 %d/%d】%s · %d 星世界 · %s" % [
		index + 1, total, candidate.name, candidate.stars, str(template.display_name) if template != null else "",
	])
	lines.append({"qingyun_world":"山川灵秀，仙门林立，求道者常在云中遇见同路人。","cangxuan_world":"灵泉散落荒原，城邦与部族争夺水脉。","chiyuan_world":"灰烬覆盖大地，长夜中仍有人守灯。"}.get(candidate.template_id,"天地未明，静待宿主探索。"))
	if template != null:
		lines.append(_cultivation_line(template, candidate.stars))
	var state_parts: Array[String] = []
	for tag in IntelManager.get_visible_state_tags(candidate):
		state_parts.append({"normal":"正常","system_competition":"竞争","demon_corruption":"天魔污染","world_disaster":"世界灾变","collapsed":"已崩溃"}.get(str(tag), str(tag)))
	lines.append("可见状态：%s ｜ 连接状态：候选（不占用投射门名额） ｜ 世界时间：第 %d 天" % [
		" / ".join(state_parts), maxi(1, candidate.world_time),
	])
	lines.append("此界另有天选者，投放后方知敌友。" if candidate.is_competition_world() else "尚无其他系统的踪迹。")
	var signs: Array = IntelManager.get_visible_anomaly_signs(candidate)
	if not signs.is_empty():
		var parts: Array[String] = []
		for sign_data in signs:
			if typeof(sign_data) == TYPE_DICTIONARY:
				parts.append("%s〔%s〕" % [str(sign_data.get("text", "")), _confidence_label(str(sign_data.get("confidence", "suspected")))])
		lines.append("异常迹象：%s" % "；".join(parts))
	if IntelManager.is_deep_unlocked(candidate):
		var deep: Dictionary = IntelManager.get_world_pollution_view(candidate)
		lines.append("圣天眼观测：污染 %d（%s）｜ 已发现污染源 %d ｜ 净化进度 %.1f%%" % [
			int(round(float(deep.get("value", 0.0)))), str(deep.get("stage_name", "未知")),
			(deep.get("discovered_sources", []) as Array).size(), float(deep.get("purification_progress", 0.0)),
		])
	return {
		"world_id": candidate.world_id,
		"lines": lines,
		"block_reason": world_manager.get_connect_block_reason(candidate.world_id),
		"can_abandon_once": total == 1,
	}

func _connected_view(world: WorldInstance) -> Dictionary:
	var host: CharacterInstance = world.focus_host()
	var host_text: String = "未投放系统" if host == null else "宿主 %s · %s" % [host.name, HostBehavior.get_action_name(host.action_state)]
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var lines: Array[String] = []
	if template != null:
		lines.append(_cultivation_line(template, world.stars))
	lines.append("%s · %d 星 · 第 %d 天 · %s%s" % [
		world.name, world.stars, world.world_time, host_text,
		" ｜ 竞争世界（其他宿主 %d 名）" % world.get_competitor_host_ids().size() if world.is_competition_world() else "",
	])
	return {"world_id": world.world_id, "lines": lines}

func _gate_world_view(world: WorldInstance) -> Dictionary:
	var host: CharacterInstance = world.focus_host()
	var host_text: String = "未投放系统"
	if host != null:
		var system: SystemInstance = system_manager.get_system(host.system_id)
		host_text = "宿主 %s（%s）· %s" % [
			host.name, HostBehavior.get_action_name(host.action_state),
			system_manager.get_system_name(system.system_type_id) if system != null else "未知系统",
		]
	var mode_text: String = "观察型（后台成长）" if world.interaction_mode == WorldInstance.INTERACTION_OBSERVING else "交互型（正在世界内）"
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var has_active_system: bool = world.get_host() != null or world.focus_host() != null or not world.deployed_system_ids.is_empty()
	return {
		"world_id": world.world_id,
		"title": "%s · %d 星 ｜ 第 %d 天 ｜ %s" % [world.name, world.stars, world.world_time, mode_text],
		"host_line": "宿主状态：%s ｜ 已投放系统 %d 个 ｜ 累计信仰贡献 %d" % [host_text, world.deployed_system_ids.size(), world.faith_contribution],
		"cultivation_line": _cultivation_line(template, world.stars) if template != null else "",
		"compass_line": "三生司命盘已点亮，可选定一位宿主。" if ArtifactManager.owns("fate_compass") else "随机结缘。首次信仰回流后，可在神器收藏领取三生司命盘。",
		"deploy_block": "此界已投放系统，当前宿主飞升前不可再次投放。" if has_active_system else "",
	}

func _cultivation_line(template: WorldDefinition, stars: int) -> String:
	var system: Dictionary = template.cultivation_system
	var ladder: Array[String] = []
	var limit: int = StarConfig.get_realm_limit(stars if stars > 0 else template.stars)
	for index in range(limit + 1):
		ladder.append(template.get_realm_name(index))
	return "修行体系：%s（%s / %s） ｜ %s  ·  本界上限 %s" % [
		system.get("name", template.display_name), system.get("energy_name", "灵气"),
		system.get("resource_name", "修为"), " → ".join(ladder), ladder.back(),
	]

func _confidence_label(confidence: String) -> String:
	return {"confirmed": "已确认", "suspected": "疑似"}.get(confidence, "未知")
