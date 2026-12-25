extends RefCounted
## 系统通讯的查询、文案与操作适配。页面只保存宿主选择、未发送草稿和当前控件。

var world_manager: Node
var quest_manager: Node
var system_manager: Node
var intervention: Node
var game_state: Node

func _init(worlds: Node, quests: Node, systems: Node, interventions: Node, state: Node) -> void:
	world_manager = worlds
	quest_manager = quests
	system_manager = systems
	intervention = interventions
	game_state = state

func resolve_world(world_id: String, fallback: WorldInstance = null) -> WorldInstance:
	var world: WorldInstance = world_manager.get_world(world_id) if world_id != "" else fallback
	if world == null:
		var connected: Array = world_manager.get_connected_worlds()
		if not connected.is_empty():
			world = connected[0]
	return world

func eligible_hosts(world: WorldInstance) -> Array[CharacterInstance]:
	var result: Array[CharacterInstance] = []
	if world == null:
		return result
	var seen: Dictionary = {}
	var focus: CharacterInstance = world.focus_host()
	if focus != null and focus.system_id != "" and not focus.is_competitor:
		seen[focus.character_id] = true
		result.append(focus)
	for person in world.known_people():
		if person is CharacterInstance and seen.has(person.character_id):
			continue
		if person is CharacterInstance and person.system_id != "" and not person.is_competitor and not person.ascended:
			seen[person.character_id] = true
			result.append(person)
	if focus != null:
		for event in world.journey_events(focus):
			if typeof(event) != TYPE_DICTIONARY:
				continue
			for participant_id in event.get("participants", []):
				var pid: String = str(participant_id)
				if pid == "" or seen.has(pid):
					continue
				var person2: CharacterInstance = world.get_character(pid)
				if person2 != null and person2.system_id != "" and not person2.is_competitor and not person2.ascended:
					seen[pid] = true
					result.append(person2)
	if IntelManager.is_deep_unlocked(world):
		var deep: Dictionary = IntelManager.get_deep_intel(world)
		var identified = deep.get("identified_hosts", {})
		if typeof(identified) == TYPE_DICTIONARY:
			for cid in identified.keys():
				var known_id: String = str(cid)
				if seen.has(known_id):
					continue
				var known_host: CharacterInstance = world.get_character(known_id)
				if known_host != null and known_host.system_id != "" and not known_host.is_competitor and not known_host.ascended:
					seen[known_id] = true
					result.append(known_host)
	return result

func resolve_host(world: WorldInstance, hosts: Array[CharacterInstance], host_id: String) -> CharacterInstance:
	var selected: CharacterInstance = world.get_character(host_id)
	if selected != null and hosts.has(selected):
		return selected
	return hosts[0] if not hosts.is_empty() else null

func block_reason(world_id: String) -> String:
	if intervention == null:
		return "干预管理器不可用"
	return str(intervention.get_intervention_block_reason(world_id))

func advice_types() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var raw = quest_manager.get_player_config().get("advice_types", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return result
	for type_id in raw:
		var definition = raw[type_id]
		if typeof(definition) == TYPE_DICTIONARY:
			result.append({
				"id": str(type_id),
				"label": str(definition.get("label", type_id)),
			})
	return result

func gift_items() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var raw = quest_manager.get_player_config().get("gift_items", [])
	if typeof(raw) != TYPE_ARRAY:
		return result
	for definition in raw:
		if typeof(definition) == TYPE_DICTIONARY:
			result.append(definition.duplicate(true))
	return result

func order_label(order: String) -> String:
	return str({"cultivate": "专心修炼", "rest": "调养休整", "system_task": "优先完成系统任务", "pause_pursuit": "暂缓远行与冒险"}.get(order, order))

func subtitle(block: String) -> String:
	var mode: String = "干预型（可通讯/建议/发布任务/赐予道具）" if block == "" else "观察型（只读，不可干预）"
	return "当前模式：%s。系统人格影响措辞；低信任宿主会质疑但不会解除绑定；预留奖励拒绝/取消/失败退回。信仰：%d" % [
		mode, int(game_state.faith),
	]

func system_text(host: CharacterInstance) -> String:
	var system: SystemInstance = system_manager.get_system(host.system_id)
	if system == null:
		return "未绑定"
	return "%s ｜ 人格：%s ｜ 状态：%s ｜ 信任：%d" % [
		system_manager.get_system_name(system.system_type_id),
		system.personality,
		"失联" if system.is_lost_contact() else ("已投放" if system.is_deployed() else "待命"),
		host.system_trust,
	]

func location_text(world: WorldInstance, host: CharacterInstance) -> String:
	return "当前位置：%s ｜ 流派：%s ｜ 健康 %d/100" % [
		world.get_region_name(host.location_id), host.get_school_name(), host.health,
	]

func recent_records(world: WorldInstance, host_id: String, limit: int = 18) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if intervention == null:
		return result
	var communications: Array = intervention.get_communications(world.world_id, 50)
	for index in range(communications.size() - 1, -1, -1):
		var record = communications[index]
		if typeof(record)==TYPE_DICTIONARY and str(record.get("host_id",host_id))==host_id:
			result.append(record)
			if result.size() >= limit:
				break
	return result

func open_requests(world: WorldInstance, host_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if intervention == null:
		return result
	for request in intervention.get_host_requests(world.world_id, false):
		if typeof(request) == TYPE_DICTIONARY \
			and str(request.get("status", "")) == "open" \
			and str(request.get("host_id", host_id)) == host_id:
			result.append(request)
	return result
