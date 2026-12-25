extends RefCounted
## 玩家任务编辑器的数据查询与操作适配。控件与草稿始终由页面场景持有。

var world_manager: Node
var quest_manager: Node
var intervention: Node
var game_state: Node

func _init(worlds: Node, quests: Node, interventions: Node, state: Node) -> void:
	world_manager = worlds
	quest_manager = quests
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
	for person in world.known_people():
		if person is CharacterInstance and person.system_id != "" and not person.is_competitor:
			result.append(person)
	return result

func resolve_host(world: WorldInstance, hosts: Array[CharacterInstance], host_id: String) -> CharacterInstance:
	var host: CharacterInstance = world.get_character(host_id)
	if host != null and host.system_id != "" and not host.is_competitor:
		return host
	return hosts[0] if not hosts.is_empty() else null

func block_reason(world_id: String) -> String:
	if intervention == null:
		return "干预管理器不可用"
	return str(intervention.get_intervention_block_reason(world_id))

func type_options() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var config: Dictionary = quest_manager.get_player_config()
	var types = config.get("quest_types", {})
	if typeof(types) != TYPE_DICTIONARY:
		return result
	for type_id in types:
		var definition = types[type_id]
		if typeof(definition) != TYPE_DICTIONARY:
			continue
		result.append({
			"id": str(type_id),
			"label": str(definition.get("label", type_id)),
			"definition": definition,
		})
	return result

func type_definition(type_id: String) -> Dictionary:
	return quest_manager.get_player_quest_type_def(type_id)

func region_options(world: WorldInstance, host: CharacterInstance) -> Array[Array]:
	var result: Array[Array] = []
	for raw in world.regions:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var region_id: String = str(raw.get("region_id", ""))
		if region_id != "" and region_id != host.location_id and world.seen_region(region_id):
			result.append([str(raw.get("name", region_id)), region_id])
	return result

func item_options(world: WorldInstance) -> Array[Array]:
	var result: Array[Array] = []
	var template: WorldDefinition = world_manager.get_world_definition(world)
	if template == null:
		return result
	var seen_items: Dictionary = {}
	for resource_id in template.resource_definitions:
		if str(resource_id) != "ferry_seal":
			seen_items[str(resource_id)] = true
			result.append([template.get_resource_name(str(resource_id)), str(resource_id)])
	for raw_item in ItemCatalog.get_definitions():
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var item_id: String = str(raw_item.get("id", ""))
		if item_id != "" and item_id != "ferry_seal" and not seen_items.has(item_id):
			seen_items[item_id] = true
			result.append([str(raw_item.get("name", item_id)), item_id])
	return result

func character_options(world: WorldInstance, host: CharacterInstance) -> Array[Array]:
	var result: Array[Array] = []
	for person in world.known_people():
		if person is CharacterInstance and person.alive and person.character_id != host.character_id:
			result.append([person.name, person.character_id])
	return result

func preview_text(type_id: String) -> String:
	var definition: Dictionary = type_definition(type_id)
	var host_reward = definition.get("host_reward", {})
	if typeof(host_reward) != TYPE_DICTIONARY:
		host_reward = {}
	return "风险 %d ｜ 预留 %d 信仰 ｜ 宿主修为 +%d ｜ 自定任务不额外产出信仰" % [
		int(definition.get("risk", 0)),
		int(definition.get("reserve_faith", 0)),
		int(host_reward.get("cultivation", 0)),
	]

func publish_params(world: WorldInstance, host: CharacterInstance, type_id: String, values: Dictionary) -> Dictionary:
	var definition: Dictionary = type_definition(type_id)
	var params: Dictionary = {}
	match str(definition.get("completion_type", "")):
		"visited_region":
			params["target_region_id"] = str(values.get("region_id", ""))
		"item_at_least":
			params["item_id"] = str(values.get("item_id", ""))
			params["amount"] = maxi(1, int(values.get("amount", 1)))
		"action_count":
			params["count"] = maxi(1, int(values.get("count", 1)))
		"helped_character":
			params["target_id"] = str(values.get("target_id", ""))
		"affection_at_least":
			params["target_id"] = str(values.get("target_id", ""))
			params["min_affection"] = maxi(1, int(values.get("min_affection", 1)))
	return params

func player_quests(world: WorldInstance, host_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for quest in quest_manager.get_all_quests():
		if typeof(quest) == TYPE_DICTIONARY \
			and str(quest.get("source", "")) == "player" \
			and str(quest.get("world_id", "")) == world.world_id \
			and str(quest.get("host_id", "")) == host_id:
			result.append(quest)
	return result

func host_info(host: CharacterInstance) -> String:
	return "主世界信仰：%d ｜ 宿主信任：%d ｜ 健康：%d ｜ 性格：%s" % [
		int(game_state.faith), host.system_trust, host.health, host.personality,
	]
