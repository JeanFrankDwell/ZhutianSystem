extends RefCounted
## 研究院与系统投放页的数据适配。研发、回收、投放由既有管理器唯一校验和结算。

var building_manager: Node
var system_manager: Node
var world_manager: Node
var game_state: Node

func _init(buildings: Node, systems: Node, worlds: Node, state: Node) -> void:
	building_manager = buildings
	system_manager = systems
	world_manager = worlds
	game_state = state

func lab_view() -> Dictionary:
	var lab: BuildingInstance = building_manager.get_instance_by_building_id("system_lab")
	var multiplier_percent: int = int(round(building_manager.get_research_time_multiplier() * 100.0))
	var slots: int = building_manager.get_affix_capacity()
	var view: Dictionary = {"has_building": lab != null, "definitions": [], "affixes": [], "owned": []}
	if lab == null:
		view["summary"] = "尚未建造「系统研究院」"
		view["detail"] = "请先在主世界建造系统研究院（3×2，基础成本 30 信仰），解锁系统研发与词条槽位。"
		view["combo"] = ""
	else:
		view["summary"] = "研究院等级：Lv.%d / 5 ｜ 状态：%s ｜ 词条槽位：%d ｜ 研发耗时倍率：%d%%" % [
			lab.level, "启用中" if lab.enabled else "已停用", slots, multiplier_percent,
		]
		view["combo"] = "神庭智慧已激活：研发耗时 -20%（按配置取整）" if building_manager.has_combo("divine_wisdom") else "与主神殿相邻可激活「神庭智慧」，研发耗时 -20%"
		view["detail"] = "词条槽位随研究院等级提升（Lv.1~5：1/1/2/2/3）；当前槽位 %d，词条不会重复。" % slots
	for definition in system_manager.get_system_definitions_in_order():
		view["definitions"].append(_research_definition(definition, multiplier_percent, slots))
	for affix_id in system_manager.get_all_affix_ids():
		var affix: Dictionary = system_manager.get_affix_definition(str(affix_id))
		view["affixes"].append({"name": str(affix.get("name", "特殊词条")), "description": str(affix.get("description", ""))})
	for system in system_manager.get_all_systems():
		view["owned"].append(_owned_system(system))
	return view

func start_research(system_type_id: String) -> Dictionary:
	if game_state.request_start_research(system_type_id):
		return {"ok": true, "message": "开始研发「%s」，预计 %d 个时辰 完成" % [
			system_manager.get_system_name(system_type_id), system_manager.get_effective_research_ticks(system_type_id),
		]}
	var reason: String = system_manager.get_research_block_reason(system_type_id)
	return {"ok": false, "message": "无法开始研发：%s" % (reason if reason != "" else "条件不满足")}

func recycle_value(system_id: String) -> int:
	return system_manager.recycle_value(system_manager.get_system(system_id))

func recycle(system_id: String) -> Dictionary:
	var amount: int = system_manager.recycle_system(system_id)
	return {"ok": amount > 0, "amount": amount, "message": "回收完成，返还 %d 信仰。" % amount if amount > 0 else "当前无法回收。"}

func host_select_view(world_id: String, requested_system_id: String = "") -> Dictionary:
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null:
		return {
			"valid_world": false,
			"summary": "",
			"message": "目标世界不存在或尚未建立连接，无法投放系统。",
			"systems": [],
			"selected_system_id": "",
			"has_systems": false,
			"has_active_system": false,
			"deploy_notice": "",
			"has_compass": ArtifactManager.owns("fate_compass"),
			"candidates": [],
			"random_visible": false,
			"random_text": "",
			"random_disabled": true,
			"random_block": "",
		}
	var idle: Array[SystemInstance] = system_manager.get_idle_researched_systems()
	var systems: Array[Dictionary] = []
	var selected_id: String = ""
	for system in idle:
		if system.system_id == requested_system_id:
			selected_id = system.system_id
		systems.append({"id": system.system_id, "text": _system_option_text(system)})
	if selected_id == "" and not systems.is_empty():
		selected_id = str(systems[0].get("id", ""))
	var notice: String = system_manager.world_deploy_notice(world, "此界宿主已绑定系统，当前宿主飞升前不可重复投放；下方候选仅作观察展示。")
	var has_active_system := notice != ""
	var data: Dictionary = {
		"valid_world": true,
		"world": world,
		"summary": "目标世界：%s（%d 星，第 %d 天）｜ 投放消耗 %d 信仰。投放成功后宿主将开始自主行动并领取系统任务。" % [
			world.name, world.stars, world.world_time, system_manager.get_deploy_cost(world),
		],
		"message": "",
		"systems": systems,
		"selected_system_id": selected_id,
		"has_systems": not systems.is_empty(),
		"has_active_system": has_active_system,
		"deploy_notice": notice,
		"has_compass": ArtifactManager.owns("fate_compass") or system_manager.has_first_bond(world),
		"candidates": [],
		"random_visible": false,
		"random_text": "随机结缘 · 消耗 %d 信仰" % system_manager.get_deploy_cost(world),
		"random_disabled": true,
		"random_block": "",
	}
	if not bool(data.get("has_compass", false)):
		data["random_visible"] = bool(data.get("has_systems", false))
		var target: String = system_manager.draw_host(world, selected_id) if selected_id != "" else ""
		var block: String = "" if selected_id == "" else system_manager.get_deploy_block_reason(selected_id, world.world_id, target)
		data["random_disabled"] = block != ""
		data["random_block"] = block
		return data
	var template: WorldDefinition = world_manager.get_world_definition(world)
	for raw_id in system_manager.host_pool(world):
		var host: CharacterInstance = world.get_character(str(raw_id))
		if host == null:
			continue
		var reason: String = "没有可投放的系统" if selected_id == "" else system_manager.get_deploy_block_reason(selected_id, world.world_id, host.character_id)
		data["candidates"].append({
			"id": host.character_id,
			"name": host.name,
			"title": "【候选宿主】%s（%s） · %d 岁 · %s · %s · %s" % [
				host.name, host.gender_label(), host.age, host.identity_name(), host.get_school_name(), world.get_faction_name(host.faction_id),
			],
			"power_line": CombatPowerCalculator.get_detail_text(host),
			"talent_line": "身份：%s ｜ 性格：%s ｜ 天赋：%s（%s）" % [
				host.identity_line(), host.personality, str(host.talent.get("name", "凡骨")), str(host.talent.get("description", "")),
			],
			"skills_line": "所习招式（%d 式）：%s" % [
				host.combat_skills.size(), SkillDefinition.format_skill_list_bbcode(host.combat_skills, true, "  "),
			],
			"bag_line": "背包（道具法宝战力 +%d）：%s" % [
				ItemCatalog.get_inventory_power_bonus(host.inventory),
				ItemCatalog.format_inventory_summary(host.inventory, template, 8) if ItemCatalog.get_inventory_entry_count(host.inventory) > 0 else "空",
			],
			"realm_line": "境界：%s · 修为 %d / %d ｜ 健康 %d / 100 ｜ 所在地：%s" % [
				template.get_realm_name(host.realm) if template != null else "未知", host.cultivation_progress,
				template.get_realm_required_progress(host.realm) if template != null else 100,
				host.health, world.get_region_name(host.location_id),
			],
			"goal_line": "个人目标：%s" % "、".join(host.personal_goals),
			"bound_text": "已绑定系统" if host.system_id != "" else "尚未绑定系统",
			"reason": reason,
			"button_text": "将系统投放给 %s" % host.name,
		})
	return data

func deploy(system_id: String, world_id: String, host_id: String) -> Dictionary:
	if system_id == "":
		return {"ok": false, "message": "没有可投放的系统"}
	var world: WorldInstance = world_manager.get_world(world_id)
	var paid: int = system_manager.get_deploy_cost(world)
	if not game_state.request_deploy_system(system_id, world_id, host_id):
		var reason: String = system_manager.get_deploy_block_reason(system_id, world_id, host_id)
		return {"ok": false, "message": "投放失败：%s" % (reason if reason != "" else "条件不满足")}
	var system: SystemInstance = system_manager.get_system(system_id)
	var host: CharacterInstance = world.get_character(system.bound_host_id) if world != null and system != null else null
	return {
		"ok": true,
		"world": world,
		"host": host,
		"host_id": host.character_id if host != null else host_id,
		"message": "投放成功：%s 已绑定系统，花费 %d 信仰" % [
			host.name if host != null else host_id, paid,
		],
	}

func _system_option_text(system: SystemInstance) -> String:
	var affixes: Array[String] = []
	for affix_id in system.affixes:
		affixes.append(system_manager.get_affix_name(str(affix_id)))
	return "%s · %s（词条：%s）" % [
		system.personality, system_manager.get_system_name(system.system_type_id),
		"、".join(affixes) if not affixes.is_empty() else "无",
	]

func _research_definition(definition: Dictionary, multiplier_percent: int, slots: int) -> Dictionary:
	var type_id: String = str(definition.get("system_type_id", ""))
	var cost: int = system_manager.get_research_cost(type_id)
	var base_ticks: int = system_manager.get_base_research_ticks(type_id)
	var effective_ticks: int = system_manager.get_effective_research_ticks(type_id)
	var affixes: Array[String] = []
	for affix_id in system_manager.get_available_affix_ids(type_id):
		affixes.append(system_manager.get_affix_name(affix_id))
	var time_line: String = "研发费用：%d 信仰 ｜ 基础耗时：%d 时辰" % [cost, base_ticks]
	if multiplier_percent != 100:
		time_line += " → 实际耗时：%d 时辰（神庭智慧 -20%%，倍率 %d%%）" % [effective_ticks, multiplier_percent]
	else:
		time_line += " ｜ 实际耗时：%d 时辰（当前无神庭智慧加成）" % effective_ticks
	var progress: Dictionary = {}
	var researching: SystemInstance = null
	for system in system_manager.get_all_systems():
		if system.is_researching() and system.system_type_id == type_id:
			researching = system
			break
	if researching != null:
		progress = system_manager.get_research_progress(researching.system_id)
	return {
		"id": type_id,
		"name": str(definition.get("name", type_id)),
		"description": str(definition.get("description", "")),
		"cost": cost,
		"time_line": time_line,
		"affix_line": "词条槽位：%d ｜ 可抽取词条池：%s" % [slots, "、".join(affixes)],
		"affix_count": affixes.size(),
		"progress": progress,
		"block_reason": "" if researching != null else system_manager.get_research_block_reason(type_id),
	}

func _owned_system(system: SystemInstance) -> Dictionary:
	var definition: Dictionary = system_manager.get_system_definition(system.system_type_id)
	var state_text: String = "研发中 · 剩余 %d / %d 时辰" % [system.research_ticks_remaining, system.research_total_ticks] if system.is_researching() else "研发完成"
	var deploy_text: String = "待投放"
	if system.is_deployed():
		var world: WorldInstance = world_manager.get_world(system.bound_world_id)
		var host: CharacterInstance = world.get_character(system.bound_host_id) if world != null else null
		deploy_text = "已投放至 %s → 宿主 %s" % [world.name if world != null else "未知世界", host.name if host != null else "昔日宿主"]
	var affix_names: Array[String] = []
	for affix_id in system.affixes:
		affix_names.append(system_manager.get_affix_name(str(affix_id)))
	return {
		"id": system.system_id,
		"title": "%s ｜ 系统性格：%s" % [str(definition.get("name", system.system_type_id)), system.personality],
		"status": "状态：%s ｜ 投放：%s ｜ 词条：%s" % [state_text, deploy_text, "、".join(affix_names) if not affix_names.is_empty() else "—"],
		"refund": system_manager.recycle_value(system),
	}
