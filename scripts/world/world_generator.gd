class_name WorldGenerator
extends RefCounted
## 世界生成器：根据 WorldDefinition + 固定种子生成可复现的 WorldInstance。
## 纯数据生成，不依赖场景 / UI。相同模板 + 相同种子 + 相同 (world_id, stars) 输出完全一致。

static func generate(definition: WorldDefinition, seed_value: int, world_id: String, stars: int, options: Dictionary = {}) -> WorldInstance:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var world := WorldInstance.new()
	world.world_id = world_id
	world.template_id = definition.template_id
	world.seed = seed_value
	world.stars = clampi(stars, 1, 6)
	world.cultivation_path_id = StarConfig.pick_cultivation_system(definition.template_id, world_id, seed_value, world.stars)
	var runtime_def: WorldDefinition = definition.with_cultivation_path(world.cultivation_path_id)
	if runtime_def == null:
		runtime_def = definition
	world.star_config_id = StarConfig.id_for(world.stars)
	world.ascension_state = {"qualified_ids": [], "ranks": {}, "updated_day": -1}
	world.name = _generate_world_name(definition, rng)
	var star_cfg: Dictionary = StarConfig.get_config(world.stars)
	var faction_range: Array = StarConfig.get_faction_strength_range(world.stars)
	var rival_range: Array = StarConfig.get_rival_host_strength_range(world.stars)
	# 星级派生随机使用独立 RNG，不改变既有世界生成主 RNG 序列（保持旧种子兼容）
	var star_rng := RandomNumberGenerator.new()
	star_rng.seed = int((seed_value * 33 + 17) & 0x7FFFFFFF)
	if star_rng.seed == 0:
		star_rng.seed = 1
	world.world_flags = {
		"portrait_seed": seed_value,
		"world_state": WorldInstance.WORLD_STATE_NORMAL,
		"is_six_star_special": world.stars >= 6,
		"star_config_id": world.star_config_id,
		"cultivation_path_id": world.cultivation_path_id,
		"cultivation_system_name": str(runtime_def.cultivation_system.get("name", "灵脉修真")),
		"cultivation_system_description": str(runtime_def.cultivation_system.get("description", "")),
		"star": world.stars,
		"faith_multiplier": StarConfig.get_faith_multiplier(world.stars),
		"resource_multiplier": StarConfig.get_resource_multiplier(world.stars),
		"faction_strength_range": faction_range.duplicate(),
		"rival_host_strength_range": rival_range.duplicate(),
		"faction_strength": star_rng.randf_range(float(faction_range[0]), float(faction_range[1])) if faction_range.size() >= 2 else 1.0,
		"rival_host_strength": star_rng.randf_range(float(rival_range[0]), float(rival_range[1])) if rival_range.size() >= 2 else 1.0,
		"corruption_strength": StarConfig.get_corruption_strength(world.stars),
		"special_item_pool": StarConfig.get_special_item_pool(world.stars),
		"system_competition": false,
		"demon_corruption": false,
		"tianmo_corruption": false,
		"world_disaster": false,
		"corruption_roll": false,
	}
	world.competition_tag = ""
	world.world_time = 0
	world.connection_state = WorldInstance.CONNECTION_CANDIDATE
	world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	world.regions = _generate_regions(runtime_def)
	world.factions = _generate_factions(runtime_def)
	world.characters = _generate_characters(runtime_def, world, rng)
	world.candidate_host_ids = _select_candidate_hosts(runtime_def, world, rng)
	world.deployed_system_ids = []
	world.event_history = []
	world.corruption_state = CorruptionManager.default_state()
	world.faith_contribution = 0
	world.intel_state = {}
	# 飞升资格记录（0.7 不执行真正飞升）
	var limit: int = StarConfig.get_realm_limit(world.stars)
	var req_progress: int = runtime_def.get_realm_required_progress(limit) if limit < runtime_def.realm_definitions.size() else StarConfig.get_realm_required_progress(limit, world.cultivation_path_id)
	for c in world.characters:
		if c is CharacterInstance and c.realm >= limit:
			if StarConfig.evaluate_ascension(c, world.stars, req_progress):
				world.ascension_state["qualified_ids"].append(c.character_id)
				world.ascension_state["ranks"][c.character_id] = StarConfig.get_ascension_rank(world.stars)
	world.ascension_state["updated_day"] = 0
	# MVP 0.6：竞争世界（可由 WorldManager 按 30% 概率传入，或测试/开发强制 options.competition=true）
	var force_competition = options.get("competition", null)
	if force_competition == null:
		force_competition = bool(options.get("force_competition", false))
	if bool(force_competition):
		CompetitionManager.setup_competition_world(world, runtime_def, rng, options)
		world.world_flags["system_competition"] = true
	# MVP 0.7：天魔污染世界（独立 20% 概率；与竞争可叠加）
	var force_corruption = options.get("corruption", null)
	if force_corruption == null:
		force_corruption = bool(options.get("force_corruption", false))
	if bool(force_corruption):
		world.world_flags["corruption_roll"] = bool(options.get("corruption_roll", true))
		CorruptionManager.setup_corrupted_world(world, runtime_def, rng, options)
	else:
		world.world_flags["demon_corruption"] = false
		world.world_flags["tianmo_corruption"] = false
		world.world_flags["world_disaster"] = false
	world.intel_state = IntelManager.default_world_intel(world)
	world.set_rng_state_from(rng)
	return world

## 供 WorldManager 使用：按外部配置概率判定是否生成污染世界（独立于竞争判定，使用探索 RNG，可复现）。
static func roll_corruption_world(rng: RandomNumberGenerator, chance_override: float = -1.0) -> bool:
	var chance: float = chance_override if chance_override >= 0.0 else float(CorruptionManager.get_config().get("chance", 0.2))
	return rng.randf() < clampf(chance, 0.0, 1.0)

## 供 WorldManager 使用：按外部配置概率判定是否生成竞争世界（使用探索 RNG，可复现）。
static func roll_competition_world(rng: RandomNumberGenerator, chance_override: float = -1.0) -> bool:
	var chance: float = chance_override if chance_override >= 0.0 else CompetitionManager.get_competition_chance()
	return rng.randf() < clampf(chance, 0.0, 1.0)

static func _generate_world_name(definition: WorldDefinition, rng: RandomNumberGenerator) -> String:
	var prefixes: Array = definition.name_pool.get("world_prefixes", [definition.display_name])
	var suffixes: Array = definition.name_pool.get("world_suffixes", ["界"])
	if prefixes.is_empty():
		return definition.display_name
	var prefix: String = str(prefixes[rng.randi_range(0, prefixes.size() - 1)])
	var suffix: String = str(suffixes[rng.randi_range(0, suffixes.size() - 1)]) if suffixes.size() > 0 else "界"
	return prefix + suffix

static func _generate_regions(definition: WorldDefinition) -> Array:
	var result: Array = []
	for raw in definition.region_templates:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var region: Dictionary = raw.duplicate(true)
		result.append(region)
	return result

static func _generate_factions(definition: WorldDefinition) -> Array:
	var result: Array = []
	for raw in definition.faction_templates:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var faction: Dictionary = raw.duplicate(true)
		faction["leader_character_id"] = ""
		result.append(faction)
	return result

static func _generate_characters(definition: WorldDefinition, world: WorldInstance, rng: RandomNumberGenerator) -> Array:
	var result: Array = []
	var ct: Dictionary = definition.character_templates
	var surnames: Array = ct.get("surnames", ["无名"])
	var given_names: Array = ct.get("given_names", ["氏"])
	var personalities: Array = ct.get("personalities", ["谨慎"])
	var talents: Array = ct.get("talents", [{"id": "ordinary", "name": "凡骨", "description": "", "cultivation_multiplier": 1.0}])
	var goals_pool: Array = ct.get("personal_goal_pool", ["安稳度日"])
	var age_min: int = int(ct.get("age_min", 16))
	var age_max: int = int(ct.get("age_max", 42))
	var character_count: int = int(ct.get("character_count", 20))
	var faction_weights: Array = ct.get("faction_weights", [])
	var resource_defs: Dictionary = definition.resource_definitions

	var used_names: Dictionary = {}
	for i in range(character_count):
		var c := CharacterInstance.new()
		c.character_id = "char_%04d" % (i + 1)
		c.world_id = world.world_id
		# 生成不重复姓名
		var display_name: String = ""
		for attempt in range(30):
			var sn: String = str(surnames[rng.randi_range(0, surnames.size() - 1)])
			var gn: String = str(given_names[rng.randi_range(0, given_names.size() - 1)])
			display_name = sn + gn
			if not used_names.has(display_name):
				break
		used_names[display_name] = true
		c.name = display_name
		c.age = rng.randi_range(age_min, maxi(age_min, age_max))
		c.personality = str(personalities[rng.randi_range(0, personalities.size() - 1)])
		var raw_talent = talents[rng.randi_range(0, talents.size() - 1)]
		c.talent = raw_talent.duplicate(true) if typeof(raw_talent) == TYPE_DICTIONARY else {"id": "ordinary", "name": "凡骨", "description": "", "cultivation_multiplier": 1.0}
		# 保持 0.6 主 RNG 序列不变（旧种子兼容）：先消耗一次原修为随机，再用独立 RNG 做星级初始境界分布
		var _legacy_progress_draw: int = rng.randi_range(0, 60)
		var realm_rng := RandomNumberGenerator.new()
		realm_rng.seed = int(hash(world.world_id + "|" + c.character_id + "|realm|" + str(world.seed)) & 0x7FFFFFFF)
		if realm_rng.seed == 0:
			realm_rng.seed = 1
		var init_realm: int = StarConfig.pick_initial_realm(world.stars, realm_rng)
		c.realm = init_realm
		var init_required: int = maxi(1, definition.get_realm_required_progress(init_realm))
		c.cultivation_progress = realm_rng.randi_range(0, 60 if init_realm == 0 else maxi(30, int(init_required * 0.5)))
		c.health = rng.randi_range(70, 100)

		# 势力分配（按权重）
		c.faction_id = _pick_faction(faction_weights, rng)
		# 初始所在地：势力驻地；无势力者随机在村镇
		if c.faction_id != "":
			var faction_def: Dictionary = definition.get_faction(c.faction_id)
			c.location_id = str(faction_def.get("home_region_id", "town"))
			if c.location_id == "" or world.get_region(c.location_id).is_empty():
				c.location_id = world.resolve_region_id("town")
				if c.location_id == "" and not world.regions.is_empty():
					c.location_id = str(world.regions[0].get("region_id", ""))
		else:
			if not world.get_region("village").is_empty() and not world.get_region("town").is_empty():
				c.location_id = "village" if rng.randf() < 0.5 else "town"
			else:
				var landless_regions: Array = []
				for r in world.regions:
					if typeof(r) == TYPE_DICTIONARY:
						var rtype: String = str(r.get("type", ""))
						if rtype != "secret_realm" and rtype != "sect":
							landless_regions.append(str(r.get("region_id", "")))
				if landless_regions.is_empty():
					for r2 in world.regions:
						if typeof(r2) == TYPE_DICTIONARY and str(r2.get("region_id", "")) != "":
							landless_regions.append(str(r2.get("region_id", "")))
				c.location_id = str(landless_regions[rng.randi_range(0, landless_regions.size() - 1)]) if not landless_regions.is_empty() else "town"

		# 初始背包
		for resource_id in resource_defs:
			var rdef = resource_defs[resource_id]
			if typeof(rdef) != TYPE_DICTIONARY:
				continue
			var rng_range = rdef.get("starts_with_range", [0, 0])
			var low: int = 0
			var high: int = 0
			if typeof(rng_range) == TYPE_ARRAY and rng_range.size() >= 2:
				low = int(rng_range[0])
				high = int(rng_range[1])
			c.inventory[str(resource_id)] = rng.randi_range(mini(low, high), maxi(low, high))

		# 个人目标
		var goal_count: int = rng.randi_range(1, 2)
		for g in range(goal_count):
			var goal: String = str(goals_pool[rng.randi_range(0, goals_pool.size() - 1)])
			if not c.personal_goals.has(goal):
				c.personal_goals.append(goal)

		c.visited_regions = [c.location_id]
		result.append(c)

	# 建立初始关系（同势力或同区域的一两位熟人）
	for c in result:
		var same_place: Array[CharacterInstance] = []
		for other in result:
			if other.character_id == c.character_id:
				continue
			if (c.faction_id != "" and other.faction_id == c.faction_id) or other.location_id == c.location_id:
				same_place.append(other)
		if same_place.is_empty():
			continue
		var rel_count: int = mini(same_place.size(), rng.randi_range(1, 2))
		for k in range(rel_count):
			var target: CharacterInstance = same_place[rng.randi_range(0, same_place.size() - 1)]
			c.relationships[target.character_id] = rng.randi_range(5, 25)

	# 指派各势力首领（该势力中第一位人物）
	for faction in world.factions:
		if typeof(faction) != TYPE_DICTIONARY:
			continue
		var faction_id: String = str(faction.get("faction_id", ""))
		for c in result:
			if c.faction_id == faction_id:
				faction["leader_character_id"] = c.character_id
				break

	# MVP 0.5：初始化扩展人物字段（确定性：由既有属性与人物 ID 哈希生成，不消耗 rng）
	world.characters = result
	for c in result:
		c.ensure_extended_defaults(0)
	ItemCatalog.grant_starter_items(world, result)
	for faction in world.factions:
		if typeof(faction) != TYPE_DICTIONARY:
			continue
		var lid: String = str(faction.get("leader_character_id", ""))
		var leader: CharacterInstance = world.get_character(lid)
		if leader != null:
			leader.social_status = "leader"
			leader.reputation = maxi(leader.reputation, 55)
	# 建立有方向的关系记录（镜像生成阶段的关系数值，不消耗 rng）
	RelationshipManager.initialize_world_relations(world)
	return result

static func _pick_faction(faction_weights: Array, rng: RandomNumberGenerator) -> String:
	if faction_weights.is_empty():
		return ""
	var total: int = 0
	for entry in faction_weights:
		if typeof(entry) == TYPE_DICTIONARY:
			total += int(entry.get("weight", 0))
	if total <= 0:
		return ""
	var roll: int = rng.randi_range(0, total - 1)
	var acc: int = 0
	for entry in faction_weights:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		acc += int(entry.get("weight", 0))
		if roll < acc:
			return str(entry.get("faction_id", ""))
	return ""

## 从真实世界人物中筛选候选宿主（确定性），并确保候选人有基本修炼根基。
static func _select_candidate_hosts(definition: WorldDefinition, world: WorldInstance, rng: RandomNumberGenerator) -> Array:
	var ct: Dictionary = definition.character_templates
	var candidate_count: int = int(ct.get("candidate_count", 3))
	var scored: Array = []
	var leader_ids: Dictionary = {}
	for faction in world.factions:
		if typeof(faction) == TYPE_DICTIONARY:
			var lid: String = str(faction.get("leader_character_id", ""))
			if lid != "":
				leader_ids[lid] = true
	for c in world.characters:
		if not c.alive:
			continue
		if leader_ids.has(c.character_id):
			continue
		if c.age < 16 or c.age > 45:
			continue
		# 优先未入门的年轻人，不再专挑临近突破的天才。
		var score: float = rng.randf() - c.realm * 2.0
		scored.append({"id": c.character_id, "score": score})
	# 简单按分数降序（分数相同按 ID 升序保证稳定）
	scored.sort_custom(func(a, b):
		if is_equal_approx(a["score"], b["score"]):
			return str(a["id"]) < str(b["id"])
		return float(a["score"]) > float(b["score"])
	)
	var selected: Array = []
	for i in range(mini(candidate_count, scored.size())):
		var cid: String = str(scored[i]["id"])
		selected.append(cid)
		var ch: CharacterInstance = world.get_character(cid)
		ch.realm = 0
		ch.cultivation_progress = rng.randi_range(4, 28)
	return selected
