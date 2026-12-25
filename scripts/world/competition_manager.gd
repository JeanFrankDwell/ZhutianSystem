class_name CompetitionManager
extends RefCounted
## MVP 0.6 竞争世界 / 其他系统宿主 / 竞争事件管理器。
## 所有竞争宿主均来自真实世界人物，继承其性格/关系/目标/境界/背包/装备；
## 系统、任务、成长与战斗结果全部来自真实状态，不写死胜负，不向玩家结算信仰。

const CONFIG_PATH := "res://data/competition.json"
const SYSTEMS_PATH := "res://data/systems.json"
const OPPORTUNITY_TYPES := ["treasure", "secret_realm", "sect_assessment", "system_quest"]
const UNIQUE_ITEM_NAMES := {
	"treasure": ["星陨灵玉", "赤霄古镜", "沧澜宝珠", "太虚残卷"],
	"secret_realm": ["秘境灵种", "古修洞府令", "归元灵泉"],
	"sect_assessment": ["首席弟子令", "镇宗法剑"],
	"system_quest": ["天机玉简", "气运灵签"],
}
const ENCOUNTER_ACTIONS := ["cooperate", "trade", "negotiate", "abandon", "threaten", "flee", "fight"]
const ENCOUNTER_ACTION_LABELS := {
	"cooperate": "合作", "trade": "交易", "negotiate": "谈判", "abandon": "放弃",
	"threaten": "威胁", "flee": "逃离", "fight": "战斗",
}
const EVENT_DEFS := {
	"simultaneous_discovery": {"name": "同时发现机缘", "action_kinds": ["negotiate", "cooperate", "trade", "threaten", "flee", "fight", "abandon"]},
	"unique_treasure_contest": {"name": "唯一宝物争夺", "action_kinds": ["negotiate", "cooperate", "trade", "threaten", "flee", "fight", "abandon"]},
	"secret_realm_competition": {"name": "秘境探索竞争", "action_kinds": ["cooperate", "negotiate", "trade", "threaten", "flee", "fight", "abandon"]},
	"system_quest_conflict": {"name": "系统任务目标冲突", "action_kinds": ["negotiate", "trade", "threaten", "flee", "fight", "abandon"]},
	"sect_assessment_competition": {"name": "宗门考核竞争", "action_kinds": ["negotiate", "cooperate", "threaten", "flee", "fight", "abandon"]},
	"suspect_other_system": {"name": "怀疑对方身负系统", "action_kinds": []},
	"competitor_negotiation": {"name": "竞争对手主动谈判", "action_kinds": ["cooperate", "trade", "negotiate", "abandon", "threaten", "flee"]},
	"temporary_cooperation": {"name": "临时合作", "action_kinds": ["cooperate", "negotiate", "trade", "abandon"]},
	"reunion_revenge": {"name": "多年后重逢复仇", "action_kinds": ["fight", "negotiate", "threaten", "flee", "abandon"]},
}

static var _cfg_cache: Dictionary = {}
static var _systems_cache: Dictionary = {}

static func reload_config() -> void:
	_cfg_cache = {}
	_systems_cache = {}

static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		_cfg_cache = _read_json(CONFIG_PATH)
	return _cfg_cache

static func get_systems_config() -> Dictionary:
	if _systems_cache.is_empty():
		_systems_cache = _read_json(SYSTEMS_PATH)
	return _systems_cache

static func get_competition_chance() -> float:
	return clampf(float(get_config().get("competition_world_chance", 0.3)), 0.0, 1.0)

static func get_event_def(event_type: String) -> Dictionary:
	var events = get_config().get("competition_events", {})
	if typeof(events) == TYPE_DICTIONARY and typeof(events.get(event_type, {})) == TYPE_DICTIONARY:
		return events[event_type]
	return {}

static func get_supplier_defs() -> Array:
	var raw = get_config().get("suppliers", [])
	return raw if typeof(raw) == TYPE_ARRAY else []

static func get_system_affix_def(affix_id: String) -> Dictionary:
	var affixes = get_systems_config().get("affixes", [])
	if typeof(affixes) == TYPE_ARRAY:
		for a in affixes:
			if typeof(a) == TYPE_DICTIONARY and str(a.get("id", "")) == affix_id:
				return a
	return {}

# ---------------------------------------------------------------------------
# 竞争世界初始化
# ---------------------------------------------------------------------------

## 在已生成的普通世界基础上添加竞争标签、其他系统宿主、供应商、独立系统与机缘。
## 返回摘要 {competition, competitor_ids, supplier_ids, system_ids}。
static func setup_competition_world(world: WorldInstance, definition: WorldDefinition, rng: RandomNumberGenerator, options: Dictionary = {}) -> Dictionary:
	var cfg := get_config()
	var tag: String = str(cfg.get("competition_tag", "competition"))
	world.competition_tag = tag
	world.world_flags["competition"] = true
	world.world_flags["competition_tag"] = tag
	world.world_flags["world_state"] = WorldInstance.WORLD_STATE_NORMAL
	world.competition_state = default_competition_state()
	world.suppliers.clear()
	world.competitor_systems.clear()
	world.competitors.clear()

	var min_c: int = maxi(1, int(options.get("competitor_count_min", cfg.get("competitor_host_count_min", 1))))
	var max_c: int = maxi(min_c, int(options.get("competitor_count_max", cfg.get("competitor_host_count_max", 2))))
	var target_count: int = int(options.get("competitor_count", rng.randi_range(min_c, max_c)))
	target_count = clampi(target_count, 1, 2)

	var supplier_defs: Array = get_supplier_defs()
	var system_types: Array = cfg.get("competitor_system_types", ["treasure_system", "quest_system", "combat_aux_system"])
	if system_types.is_empty():
		system_types = ["treasure_system", "quest_system", "combat_aux_system"]

	# 从真实 NPC 中筛选：排除势力首领，优先年轻、有修炼潜质的非候选宿主
	var leader_ids: Dictionary = {}
	for faction in world.factions:
		if typeof(faction) == TYPE_DICTIONARY and str(faction.get("leader_character_id", "")) != "":
			leader_ids[str(faction["leader_character_id"])] = true
	var pool: Array = []
	for c in world.characters:
		if not (c is CharacterInstance) or not c.alive:
			continue
		if leader_ids.has(c.character_id):
			continue
		if c.age < 16 or c.age > 50:
			continue
		var mult: float = float(c.talent.get("cultivation_multiplier", 1.0))
		var score: float = mult * 10.0 + float(50 - absi(c.age - 24)) * 0.1 + rng.randf_range(0.0, 4.0)
		pool.append({"c": c, "score": score})
	pool.sort_custom(func(a, b):
		if is_equal_approx(float(a["score"]), float(b["score"])):
			return str(a["c"].character_id) < str(b["c"].character_id)
		return float(a["score"]) > float(b["score"])
	)
	var chosen: Array = []
	for entry in pool:
		if chosen.size() >= target_count:
			break
		chosen.append(entry["c"])
	if chosen.is_empty():
		# 极端情况下（无合适人物）从存活非首领人物中按 ID 选
		for c in world.characters:
			if c is CharacterInstance and c.alive and not leader_ids.has(c.character_id):
				chosen.append(c)
				if chosen.size() >= target_count:
					break

	var comp_ids: Array = []
	var sup_ids: Array = []
	var sys_ids: Array = []
	var used_suppliers: Array = []
	var idx: int = 0
	for c in chosen:
		idx += 1
		var host: CharacterInstance = c
		var sup_def: Dictionary = {}
		if not supplier_defs.is_empty():
			var pick: int = int(abs(hash(host.character_id + "|" + world.world_id)) % supplier_defs.size())
			sup_def = supplier_defs[pick] if typeof(supplier_defs[pick]) == TYPE_DICTIONARY else {}
		var supplier := SupplierInstance.new()
		supplier.supplier_id = str(sup_def.get("supplier_id", "supplier_%d" % idx))
		if used_suppliers.has(supplier.supplier_id) and supplier_defs.size() > idx:
			var alt: Dictionary = supplier_defs[idx % supplier_defs.size()]
			supplier.supplier_id = str(alt.get("supplier_id", supplier.supplier_id))
			sup_def = alt
		used_suppliers.append(supplier.supplier_id)
		supplier.name = str(sup_def.get("name", "未知神域·行者"))
		supplier.personality = str(sup_def.get("personality", "冷静计算"))
		supplier.alignment = str(sup_def.get("alignment", "守序中立"))
		supplier.strategy = str(sup_def.get("strategy", "稳健经营"))
		supplier.deploy_system("", world.world_id)

		var sys_type: String = str(system_types[(idx - 1 + int(abs(hash(world.world_id)) % system_types.size())) % system_types.size()])
		var csys := _create_competitor_system(world, host, sys_type, supplier, rng, idx)
		world.suppliers[supplier.supplier_id] = supplier
		world.competitor_systems[csys.system_id] = csys
		supplier.deploy_system(csys.system_id, world.world_id)
		host.is_competitor = true
		host.supplier_id = supplier.supplier_id
		host.system_id = csys.system_id
		host.system_bind_day = -int(rng.randi_range(60, 240))
		host.combat_school = _pick_competitor_school(host, csys.system_type_id)
		host.combat_skills = SkillDefinition.build_character_skills(host.combat_school, host.realm, int(hash(host.character_id + "|skills|0.9")) & 0x7FFFFFFF, host.combat_skills)
		host.equipment = {}
		host.ensure_extended_defaults(0)
		# 独立系统词条：按系统类型给予真实可用词条；护命给 1 次预存次数
		if csys.system_type_id == "combat_aux_system" and csys.affixes.has("life_guard"):
			host.add_combat_affix_charges("life_guard", 1)
		# 竞争宿主在玩家投放前已有真实成长历史（不对比玩家、不无条件追赶）
		_generate_competitor_growth(world, definition, host, csys, rng)
		host.known_systems = [{"system_id": csys.system_id, "system_type_id": csys.system_type_id, "owner": "self", "known_day": -1}]
		world.competitors[host.character_id] = {
			"character_id": host.character_id,
			"supplier_id": supplier.supplier_id,
			"system_id": csys.system_id,
			"system_type_id": csys.system_type_id,
			"school": host.combat_school,
			"joined_day": int(host.system_bind_day),
			"last_action": "idle",
			"last_event_day": -1,
			"defeats": 0,
			"victories": 0,
			"cooperation_until": -1,
			"hostility_events": 0,
		}
		comp_ids.append(host.character_id)
		sup_ids.append(supplier.supplier_id)
		sys_ids.append(csys.system_id)

	var comp_set: Dictionary = {}
	for cid in comp_ids:
		comp_set[str(cid)] = true
	var filtered_candidates: Array = []
	for cid2 in world.candidate_host_ids:
		if not comp_set.has(str(cid2)):
			filtered_candidates.append(cid2)
	if filtered_candidates.is_empty():
		for c in world.characters:
			if c is CharacterInstance and c.alive and not comp_set.has(c.character_id):
				filtered_candidates.append(c.character_id)
				break
	world.candidate_host_ids = filtered_candidates
	world.competition_state["competitor_ids"] = comp_ids.duplicate()
	world.competition_state["supplier_ids"] = sup_ids.duplicate()
	world.competition_state["system_ids"] = sys_ids.duplicate()
	world.competition_state["opportunities"] = generate_opportunities(world, rng)
	world.competition_state["next_event_day"] = int(options.get("next_event_day", 0))
	world.competition_state["active_contests"] = {}
	world.competition_state["events_history"] = []
	world.competition_state["unique_claims"] = {}
	world.competition_state["revenge"] = []
	world.competition_state["cooperations"] = []
	world.competition_state["next_opportunity_seq"] = int(world.competition_state.get("opportunities", {}).size()) + 1
	return {"competition": true, "competitor_ids": comp_ids, "supplier_ids": sup_ids, "system_ids": sys_ids}

static func default_competition_state() -> Dictionary:
	return {
		"opportunities": {},
		"unique_claims": {},
		"active_contests": {},
		"events_history": [],
		"cooldowns": {},
		"next_event_day": 0,
		"next_opportunity_seq": 1,
		"revenge": [],
		"cooperations": [],
		"competitor_ids": [],
		"supplier_ids": [],
		"system_ids": [],
		"last_event": {},
	}

static func _pick_competitor_school(host: CharacterInstance, system_type_id: String) -> String:
	# 由人物性格/天赋/系统类型决定流派（确定性，真实属性驱动）
	var seed_val: int = absi(hash(host.character_id + "|" + host.personality + "|" + system_type_id))
	var idx: int = seed_val % CharacterInstance.COMBAT_SCHOOLS.size()
	if host.personality == "坚韧" or host.personality == "勤勉":
		idx = 1 if seed_val % 2 == 0 else 0
	elif host.personality == "好奇":
		idx = 2
	elif host.personality == "孤僻":
		idx = 3
	return CharacterInstance.COMBAT_SCHOOLS[idx]

static func _create_competitor_system(world: WorldInstance, host: CharacterInstance, system_type_id: String, supplier: SupplierInstance, rng: RandomNumberGenerator, idx: int) -> SystemInstance:
	var sys := SystemInstance.new()
	sys.system_id = "csys_%s_%02d" % [world.world_id, idx]
	sys.system_type_id = system_type_id
	sys.is_competitor = true
	sys.owner_supplier_id = supplier.supplier_id
	sys.personality = supplier.personality
	sys.research_state = SystemInstance.RESEARCH_COMPLETED
	sys.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
	sys.bound_host_id = host.character_id
	sys.bound_world_id = world.world_id
	sys.research_slot_count = 1
	sys.research_total_ticks = 6
	sys.research_ticks_remaining = 0
	sys.affix_seed = rng.randi() & 0x7FFFFFFF
	# 按系统类型给词条（确定性）
	var pool: Array = []
	match system_type_id:
		"combat_aux_system":
			pool = ["life_guard", "danger_sense", "swift", "battle_lust", "desperate"]
		"treasure_system":
			pool = ["danger_sense", "swift", "spirit_affinity"]
		"quest_system":
			pool = ["battle_lust", "desperate", "spirit_affinity"]
		_:
			pool = ["spirit_affinity"]
	var pick: int = rng.randi_range(0, pool.size() - 1)
	sys.affixes = [pool[pick]]
	return sys

static func _generate_competitor_growth(world: WorldInstance, definition: WorldDefinition, host: CharacterInstance, system: SystemInstance, rng: RandomNumberGenerator) -> void:
	var cfg := get_config()
	var years: int = rng.randi_range(int(cfg.get("growth_years_min", 1)), int(cfg.get("growth_years_max", 4)))
	var dpy: int = LifeSimulation.days_per_year()
	var talent_mult: float = float(host.talent.get("cultivation_multiplier", 1.0))
	var sys_bonus: float = 1.0
	match system.system_type_id:
		"treasure_system":
			sys_bonus = 1.15
		"quest_system":
			sys_bonus = 1.1
		"combat_aux_system":
			sys_bonus = 1.05
		_:
			sys_bonus = 1.0
	var region_bonus: float = float(world.get_region(host.location_id).get("cultivation_bonus", 0.0))
	var rival_range: Array = StarConfig.get_rival_host_strength_range(world.stars)
	var rival_bonus: float = rng.randf_range(float(rival_range[0]), float(rival_range[1])) if rival_range.size() >= 2 else 1.0
	var world_limit: int = world.get_realm_limit()
	var history: Array = []
	for y in range(years):
		var day: int = -(years - y) * dpy
		var gain: int = maxi(1, int(round(90.0 * talent_mult * sys_bonus * (1.0 + region_bonus) * rival_bonus * rng.randf_range(0.8, 1.2))))
		var before_realm: int = int(host.realm)
		host.cultivation_progress += gain
		if definition != null:
			while not definition.is_last_realm(host.realm) and host.realm < world_limit and host.cultivation_progress >= definition.get_realm_required_progress(host.realm):
				host.cultivation_progress -= definition.get_realm_required_progress(host.realm)
				host.realm += 1
				host.breakthrough_count += 1
				host.lifespan = maxi(host.lifespan, LifeSimulation.base_lifespan_days(int(host.realm)))
			if host.realm >= world_limit:
				StarConfig.evaluate_ascension(host, world.stars, definition.get_realm_required_progress(world_limit))
		var entry: Dictionary = {
			"world_day": day,
			"year_index": y + 1,
			"type": "cultivation_growth",
			"source": system.system_type_id,
			"cultivation_gain": gain,
			"realm_before": before_realm,
			"realm_after": int(host.realm),
			"text": "在系统指引下独自修行，修为增长 %d%s" % [gain, ("，突破至" + (definition.get_realm_name(host.realm) if definition != null else str(host.realm))) if int(host.realm) > before_realm else ""],
		}
		history.append(entry)
		host.personal_history.append({"world_day": day, "type": "competitor_growth", "text": str(entry["text"])})
		if rng.randf() < 0.5:
			var item: String = ["spirit_stone", "spirit_herb", "cultivation_pill", "healing_pill"][rng.randi_range(0, 3)]
			host.add_item(item, 1)
			history.append({"world_day": day + 30, "type": "item_found", "item_id": item, "count": 1, "text": "系统指引下获得 %s" % item})
		if system.system_type_id == "treasure_system" and y == 0:
			history.append({"world_day": day + 90, "type": "ruin_discovered", "region_id": host.location_id, "text": "寻宝系统感应到附近遗迹的资源波动"})
	host.competitor_growth_history = history

# ---------------------------------------------------------------------------
# 机缘 / 唯一物品
# ---------------------------------------------------------------------------

static func generate_opportunities(world: WorldInstance, rng: RandomNumberGenerator, count: int = 4) -> Dictionary:
	var result: Dictionary = {}
	var regions: Array = []
	for r in world.regions:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("region_id", "")) != "":
			regions.append(str(r["region_id"]))
	if regions.is_empty():
		regions = ["town"]
	for i in range(count):
		var opp_type: String = str(OPPORTUNITY_TYPES[i % OPPORTUNITY_TYPES.size()])
		var rid: String = str(regions[rng.randi_range(0, regions.size() - 1)])
		if opp_type == "secret_realm" and not world.get_region("secret_realm").is_empty():
			rid = world.resolve_region_id("secret_realm")
		elif opp_type == "sect_assessment" and not world.get_region("sect_hall").is_empty():
			rid = world.resolve_region_id("sect_hall")
		var names = UNIQUE_ITEM_NAMES.get(opp_type, ["机缘之物"])
		var item_name: String = str(names[rng.randi_range(0, names.size() - 1)])
		var oid: String = "opp_%s_%02d" % [world.world_id, i + 1]
		var unique_item_id: String = "unique_%s_%02d" % [opp_type, i + 1]
		result[oid] = {
			"opportunity_id": oid,
			"type": opp_type,
			"name": "%s·%s" % [item_name, world.get_region_name(rid)],
			"region_id": rid,
			"unique_item_id": unique_item_id,
			"unique_item_name": item_name,
			"rarity": ["common", "rare", "epic"][rng.randi_range(0, 2)],
			"reward_cultivation": rng.randi_range(18, 42),
			"state": "open",
			"discovered_day": -1,
			"discovered_by": [],
			"claimed_by": "",
			"claimed_day": -1,
			"contested_by": [],
			"created_day": 0,
		}
	return result

static func get_opportunity(world: WorldInstance, opportunity_id: String) -> Dictionary:
	if world == null:
		return {}
	var opps = world.competition_state.get("opportunities", {})
	if typeof(opps) == TYPE_DICTIONARY and typeof(opps.get(opportunity_id, {})) == TYPE_DICTIONARY:
		return opps[opportunity_id]
	return {}

static func get_open_opportunities(world: WorldInstance) -> Array:
	var out: Array = []
	var opps = world.competition_state.get("opportunities", {})
	if typeof(opps) == TYPE_DICTIONARY:
		for oid in opps:
			var o = opps[oid]
			if typeof(o) == TYPE_DICTIONARY and str(o.get("state", "open")) == "open":
				out.append(o)
	return out

static func find_open_opportunity_in_region(world: WorldInstance, region_id: String, types: Array = []) -> Dictionary:
	for o in get_open_opportunities(world):
		if str(o.get("region_id", "")) != region_id:
			continue
		if not types.is_empty() and not types.has(str(o.get("type", ""))):
			continue
		return o
	return {}

static func find_nearest_open_opportunity(world: WorldInstance, from_region_id: String, types: Array = []) -> Dictionary:
	var best: Dictionary = {}
	var best_len: int = 9999
	for o in get_open_opportunities(world):
		if not types.is_empty() and not types.has(str(o.get("type", ""))):
			continue
		var path: Array = HostBehavior.find_path(world, from_region_id, str(o.get("region_id", "")))
		if not path.is_empty() and path.size() < best_len:
			best = o
			best_len = path.size()
	return best

static func record_unique_claim(world: WorldInstance, unique_item_id: String, item_name: String, claimed_by: String, source: String, day: int) -> bool:
	if world == null or unique_item_id == "":
		return false
	var claims = world.competition_state.get("unique_claims", {})
	if typeof(claims) != TYPE_DICTIONARY:
		claims = {}
		world.competition_state["unique_claims"] = claims
	if claims.has(unique_item_id):
		return false
	claims[unique_item_id] = {"unique_item_id": unique_item_id, "name": item_name, "claimed_by": claimed_by, "source": source, "world_day": day}
	return true

static func claim_opportunity(world: WorldInstance, opportunity_id: String, host: CharacterInstance, template, ctx: Dictionary, source: String = "claim") -> Dictionary:
	var opp := get_opportunity(world, opportunity_id)
	if opp.is_empty():
		return {"ok": false, "reason": "机缘不存在"}
	if str(opp.get("state", "open")) != "open":
		return {"ok": false, "reason": "机缘已被取得"}
	if host == null or not host.alive:
		return {"ok": false, "reason": "人物不存在"}
	var item_id: String = str(opp.get("unique_item_id", ""))
	var item_name: String = str(opp.get("unique_item_name", "机缘之物"))
	if item_id != "" and not record_unique_claim(world, item_id, item_name, host.character_id, source, int(world.world_time)):
		return {"ok": false, "reason": "唯一物品已被取得"}
	opp["state"] = "claimed"
	opp["claimed_by"] = host.character_id
	opp["claimed_day"] = int(world.world_time)
	if item_id != "":
		host.add_item(item_id, 1)
	var gain: int = int(opp.get("reward_cultivation", 20))
	_grant_cultivation(world, host, gain, template, ctx, "opportunity_" + str(opp.get("type", "")), true)
	host.personal_history.append({"world_day": int(world.world_time), "type": "opportunity_claimed", "opportunity_id": opportunity_id, "text": "取得机缘「%s」" % str(opp.get("name", ""))})
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_opportunity_claimed", [host.character_id], str(opp.get("region_id", host.location_id)), {
			"opportunity_id": opportunity_id, "opportunity_type": str(opp.get("type", "")),
			"unique_item_id": item_id, "unique_item_name": item_name, "cultivation_gain": gain, "source": source,
		}, {"character_name": host.name, "item_name": item_name, "region_name": world.get_region_name(str(opp.get("region_id", host.location_id)))}, template if template is WorldDefinition else null)
	return {"ok": true, "reason": "", "opportunity_id": opportunity_id, "unique_item_id": item_id, "unique_item_name": item_name, "cultivation_gain": gain}

# ---------------------------------------------------------------------------
# 每日推进
# ---------------------------------------------------------------------------

static func on_world_day(world: WorldInstance, template, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> Array:
	var triggered: Array = []
	if world == null or not world.is_competition_world():
		return triggered
	_ensure_state(world)
	var day: int = int(world.world_time)
	_update_competitor_quests(world, template, rng, ctx)
	# 复仇/合作到期检查
	_update_relationships_state(world, day, ctx)
	# 事件调度：有竞争宿主且玩家/其他宿主存在时按冷却与概率触发
	var next_day: int = int(world.competition_state.get("next_event_day", 0))
	if day < next_day:
		return triggered
	var cooldowns = world.competition_state.get("cooldowns", {})
	if typeof(cooldowns) != TYPE_DICTIONARY:
		cooldowns = {}
		world.competition_state["cooldowns"] = cooldowns
	var event_types: Array = EVENT_DEFS.keys()
	var sched = get_config().get("event_scheduler", {})
	var sched_cfg: Dictionary = sched if typeof(sched) == TYPE_DICTIONARY else {}
	var chance_scale: float = clampf(float(sched_cfg.get("chance_scale", 0.12)), 0.0, 1.0)
	var success_min: int = maxi(1, int(sched_cfg.get("success_interval_min_days", 14)))
	var success_max: int = maxi(success_min, int(sched_cfg.get("success_interval_max_days", 28)))
	var failure_delay: int = maxi(1, int(sched_cfg.get("failure_delay_days", 2)))
	# 复仇事件只在存在复仇记录时触发；suspect 需要知识条件
	for et in event_types:
		var et_s: String = str(et)
		if day < int(cooldowns.get(et_s, -1)):
			continue
		if et_s == "reunion_revenge":
			var revs = world.competition_state.get("revenge", [])
			if typeof(revs) != TYPE_ARRAY or revs.is_empty():
				continue
		var edef := get_event_def(et_s)
		var chance: float = float(edef.get("base_chance", 0.3))
		# 全局节流：竞争事件属于低频重大遭遇，避免连续弹窗打断经营。
		if rng.randf() > clampf(chance * chance_scale, 0.0, 1.0):
			continue
		var res := trigger_competition_event(world, et_s, ctx, {"rng": rng})
		if bool(res.get("ok", false)):
			cooldowns[et_s] = day + int(edef.get("cooldown_days", 20))
			triggered.append(res)
			world.competition_state["next_event_day"] = day + rng.randi_range(success_min, success_max)
			break
	if triggered.is_empty():
		world.competition_state["next_event_day"] = day + failure_delay
	return triggered

static func _ensure_state(world: WorldInstance) -> void:
	ensure_competition_state(world)

static func ensure_competition_state(world: WorldInstance) -> void:
	if world == null:
		return
	if typeof(world.competition_state) != TYPE_DICTIONARY:
		world.competition_state = {}
	var st: Dictionary = world.competition_state
	for key in ["opportunities", "unique_claims", "active_contests", "cooldowns"]:
		if not st.has(key) or typeof(st[key]) != TYPE_DICTIONARY:
			st[key] = {}
	for key in ["events_history", "revenge", "cooperations", "competitor_ids", "supplier_ids", "system_ids"]:
		if not st.has(key) or typeof(st[key]) != TYPE_ARRAY:
			st[key] = []
	if not st.has("next_event_day"):
		st["next_event_day"] = 0
	if not st.has("next_opportunity_seq"):
		st["next_opportunity_seq"] = 1

static func _update_relationships_state(world: WorldInstance, day: int, ctx: Dictionary) -> void:
	var st: Dictionary = world.competition_state
	var coops = st.get("cooperations", [])
	if typeof(coops) == TYPE_ARRAY:
		for c in coops:
			if typeof(c) == TYPE_DICTIONARY and int(c.get("until_day", -1)) == day and str(c.get("state", "")) == "active":
				c["state"] = "expired"
	var revs = st.get("revenge", [])
	if typeof(revs) == TYPE_ARRAY:
		for r in revs:
			if typeof(r) == TYPE_DICTIONARY and str(r.get("state", "")) == "pending" and day >= int(r.get("trigger_day", 999999)):
				# 到期后由事件调度触发 reunion_revenge
				pass

static func _update_competitor_quests(world: WorldInstance, template, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	for host in world.get_competitor_hosts():
		if not host.alive or host.in_battle:
			continue
		var sys := world.get_competitor_system(host.system_id)
		if sys == null or sys.system_type_id != "quest_system":
			continue
		update_system_quests(world, host, sys, template, ctx, true)

# ---------------------------------------------------------------------------
# 竞争宿主每日模拟（由 WorldSimulation 调用）
# ---------------------------------------------------------------------------

static func simulate_competitor_day(world: WorldInstance, template: WorldDefinition, host: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	if world == null or host == null or not host.alive or host.in_battle:
		return
	_ensure_state(world)
	var sys := world.get_competitor_system(host.system_id)
	if sys == null:
		return
	var info: Dictionary = world.competitors.get(host.character_id, {})
	if typeof(info) != TYPE_DICTIONARY:
		info = {}
	var action_id: String = "cultivate"
	var day: int = int(world.world_time)
	# 低健康先休整
	if int(host.health) < 35:
		host.health = mini(100, int(host.health) + 20)
		host.action_state = "rest"
		host.current_action = "rest"
		action_id = "rest"
	else:
		match sys.system_type_id:
			"treasure_system":
				var opp := find_open_opportunity_in_region(world, host.location_id, ["treasure", "secret_realm"])
				if not opp.is_empty():
					action_id = "claim_opportunity"
					_handle_competitor_opportunity(world, host, opp, template, rng, ctx)
				else:
					var near := find_nearest_open_opportunity(world, host.location_id, ["treasure", "secret_realm"])
					if not near.is_empty() and str(near.get("region_id", "")) != host.location_id:
						var path: Array = HostBehavior.find_path(world, host.location_id, str(near.get("region_id", "")))
						if path.size() > 1:
							host.location_id = str(path[1])
							host.action_state = "move"
							host.current_action = "move"
							action_id = "move_to_opportunity"
						else:
							action_id = "cultivate"
					else:
						action_id = "seek_treasure"
						_grant_cultivation(world, host, 10, template, ctx, "treasure_system_search", false)
			"quest_system":
				action_id = "system_quest"
				update_system_quests(world, host, sys, template, ctx, true)
				_grant_cultivation(world, host, 8, template, ctx, "quest_system_practice", false)
			"combat_aux_system":
				action_id = "combat_prepare"
				_grant_cultivation(world, host, 7, template, ctx, "combat_aux_training", false)
				# 战斗辅助：遇到其他宿主/竞争者时尝试约战或谈判（真实条件驱动）
				if rng.randf() < 0.08:
					var other := _find_other_host_in_region(world, host)
					if other != null:
						trigger_competition_event(world, "competitor_negotiation", ctx, {"host_id": host.character_id, "other_host_id": other.character_id, "rng": rng})
			_:
				action_id = "cultivate"
				_grant_cultivation(world, host, 8, template, ctx, "competitor_cultivate", false)
	if action_id == "cultivate" or action_id == "seek_treasure" or action_id == "system_quest" or action_id == "combat_prepare":
		if int(host.health) > 20:
			host.health = maxi(1, int(host.health) - 1)
	if info.is_empty():
		info = {"character_id": host.character_id, "supplier_id": host.supplier_id, "system_id": host.system_id, "system_type_id": sys.system_type_id}
	info["last_action"] = action_id
	info["last_action_day"] = day
	world.competitors[host.character_id] = info

static func _find_other_host_in_region(world: WorldInstance, host: CharacterInstance) -> CharacterInstance:
	for c in world.get_alive_characters_in_region(host.location_id):
		if c.character_id == host.character_id:
			continue
		if c.system_id != "" or c.is_competitor:
			return c
	return null

static func _handle_competitor_opportunity(world: WorldInstance, host: CharacterInstance, opp: Dictionary, template, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var opp_id: String = str(opp.get("opportunity_id", ""))
	var discovered = opp.get("discovered_by", [])
	if typeof(discovered) != TYPE_ARRAY:
		discovered = []
		opp["discovered_by"] = discovered
	if not discovered.has(host.character_id):
		discovered.append(host.character_id)
		opp["discovered_day"] = int(world.world_time)
	var contested = opp.get("contested_by", [])
	if typeof(contested) != TYPE_ARRAY:
		contested = []
		opp["contested_by"] = contested
	# 若另一位宿主也已知晓/在同区域，则触发竞争事件而不是直接取得
	for other in world.get_competitor_hosts():
		if other.character_id == host.character_id or not other.alive:
			continue
		var other_knows: bool = discovered.has(other.character_id) or other.location_id == str(opp.get("region_id", ""))
		var player_host := _find_player_host(world)
		if other_knows or (player_host != null and player_host.location_id == str(opp.get("region_id", "")) and int(world.world_time) >= 3 and rng.randf() < 0.25):
			if not contested.has(other.character_id):
				contested.append(other.character_id)
			if not contested.has(host.character_id):
				contested.append(host.character_id)
			var ev_type := "unique_treasure_contest" if str(opp.get("type", "")) == "treasure" else "simultaneous_discovery"
			trigger_competition_event(world, ev_type, ctx, {"opportunity_id": opp_id, "host_id": host.character_id, "other_host_id": other.character_id, "rng": rng})
			return
	var res := claim_opportunity(world, opp_id, host, template, ctx, "competitor_treasure")
	if not bool(res.get("ok", false)):
		# 已被他人取得，则转而修炼
		_grant_cultivation(world, host, 6, template, ctx, "competitor_cultivate", false)

static func _find_player_host(world: WorldInstance) -> CharacterInstance:
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.system_id != "" and not c.is_competitor:
			if world.competitor_systems.has(c.system_id):
				continue
			return c
	return null

# ---------------------------------------------------------------------------
# 玩家宿主新系统行动（寻宝/任务/战斗辅助）
# ---------------------------------------------------------------------------

static func perform_host_system_action(world: WorldInstance, host: CharacterInstance, system: SystemInstance, action_id: String, ctx: Dictionary = {}) -> bool:
	if world == null or host == null or system == null or not host.alive:
		return false
	var template = ctx.get("world_manager").get_world_definition(world) if ctx.get("world_manager", null) != null else null
	var day: int = int(world.world_time)
	match action_id:
		"seek_treasure":
			var opp := find_open_opportunity_in_region(world, host.location_id, ["treasure", "secret_realm"])
			if opp.is_empty():
				opp = find_nearest_open_opportunity(world, host.location_id, ["treasure", "secret_realm"])
			if opp.is_empty():
				# 没有机缘时进行探索式搜寻（真实收益）
				host.add_item("spirit_stone", 1)
				host.health = maxi(1, int(host.health) - 1)
				_grant_cultivation(world, host, 3, template, ctx, "treasure_search", true)
				host.action_state = "seek_treasure"
				return true
			var rid: String = str(opp.get("region_id", ""))
			if rid != host.location_id:
				var path: Array = HostBehavior.find_path(world, host.location_id, rid)
				if path.size() > 1:
					host.location_id = str(path[1])
					host.action_state = "move"
					host.current_action = "move"
					return true
			# 与竞争对手竞争判定：若对手已知/在场，触发竞争事件而不是直接拿取
			var rival := _find_competitor_rival(world, host, opp)
			if rival != null and int(world.world_time) >= 2:
				trigger_competition_event(world, "simultaneous_discovery", ctx, {"opportunity_id": str(opp.get("opportunity_id", "")), "host_id": host.character_id, "other_host_id": rival.character_id})
				host.action_state = "seek_treasure"
				return true
			var res := claim_opportunity(world, str(opp.get("opportunity_id", "")), host, template, ctx, "treasure_system")
			if bool(res.get("ok", false)):
				host.action_state = "seek_treasure"
				return true
			return false
		"system_quest":
			if not update_system_quests(world, host, system, template, ctx, false):
				# 生成/推进任务（真实目标），无任务时进行修炼积累
				_grant_cultivation(world, host, 4, template, ctx, "quest_system_practice", true)
			host.action_state = "system_quest"
			return true
		"combat_patrol":
			_grant_cultivation(world, host, 4, template, ctx, "combat_aux_training", true)
			host.action_state = "combat_patrol"
			# 与竞争宿主相遇时可能触发谈判/约战
			var rival2 := _find_other_host_in_region(world, host)
			if rival2 != null and int(world.world_time) - int(world.competition_state.get("last_host_encounter_day", -99)) >= 5:
				world.competition_state["last_host_encounter_day"] = int(world.world_time)
				trigger_competition_event(world, "competitor_negotiation", ctx, {"host_id": host.character_id, "other_host_id": rival2.character_id})
			return true
	return false

static func _find_competitor_rival(world: WorldInstance, host: CharacterInstance, opp: Dictionary) -> CharacterInstance:
	var rid: String = str(opp.get("region_id", ""))
	var discovered = opp.get("discovered_by", [])
	for c in world.get_competitor_hosts():
		if c.character_id == host.character_id or not c.alive:
			continue
		if c.location_id == rid or (typeof(discovered) == TYPE_ARRAY and discovered.has(c.character_id)):
			return c
	return null

static func update_system_quests(world: WorldInstance, host: CharacterInstance, system: SystemInstance, template, ctx: Dictionary, is_competitor: bool = false) -> bool:
	if host == null or system == null:
		return false
	var changed: bool = false
	# 清理/检查进行中的任务
	var active: Array = []
	for q in host.competitor_quests:
		if typeof(q) != TYPE_DICTIONARY:
			continue
		if str(q.get("state", "active")) != "active":
			continue
		var done: bool = _check_system_quest_done(world, host, q)
		if done:
			q["state"] = "completed"
			q["completed_day"] = int(world.world_time)
			changed = true
			var reward_cult: int = int(q.get("reward_cultivation", 10))
			_grant_cultivation(world, host, reward_cult, template, ctx, "system_quest_completed", true)
			if str(q.get("reward_item", "")) != "":
				host.add_item(str(q["reward_item"]), 1)
			var em = ctx.get("event_manager", null)
			if em != null:
				em.record_event(world, "competitor_quest_completed" if is_competitor else "system_quest_completed", [host.character_id], host.location_id, {
					"quest_id": str(q.get("quest_id", "")), "objective": str(q.get("objective", "")),
					"reward_cultivation": reward_cult, "reward_item": str(q.get("reward_item", "")),
					"is_competitor": is_competitor, "faith_granted_to_player": 0,
				}, {"character_name": host.name, "quest_title": str(q.get("title", "")), "region_name": world.get_region_name(host.location_id)}, template if template is WorldDefinition else null)
		else:
			active.append(q)
	var max_active: int = 2
	if active.is_empty():
		var q := _generate_system_quest(world, host, template)
		if not q.is_empty():
			active.append(q)
			host.competitor_quests.append(q)
			changed = true
	host.competitor_quests = active
	return changed

static func _generate_system_quest(world: WorldInstance, host: CharacterInstance, template) -> Dictionary:
	var candidates: Array = []
	# 从世界事件/人物目标/真实状态生成任务目标
	for g in host.short_term_goals:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "active")) == "active":
			candidates.append({"type": "personal_goal", "goal_id": str(g.get("goal_id", "")), "title": "推进目标：%s" % str(g.get("text", "目标")), "objective": str(g.get("type", ""))})
	if host.faction_id != "":
		candidates.append({"type": "faction_task", "title": "完成一次势力委托", "objective": "faction_task"})
	if not get_open_opportunities(world).is_empty():
		candidates.append({"type": "opportunity", "title": "探查一处机缘", "objective": "claim_opportunity"})
	candidates.append({"type": "breakthrough", "title": "积累修为寻求突破", "objective": "cultivation_progress", "target": int(host.cultivation_progress) + 40})
	candidates.append({"type": "relation", "title": "维系一段人际关系", "objective": "interaction"})
	var pick: Dictionary = candidates[int(abs(hash(host.character_id + "|" + str(world.world_time))) % candidates.size())]
	return {
		"quest_id": "csq_%s_%d" % [host.character_id, int(world.world_time)],
		"title": str(pick.get("title", "系统任务")),
		"type": str(pick.get("type", "")),
		"objective": str(pick.get("objective", "")),
		"goal_id": str(pick.get("goal_id", "")),
		"target": int(pick.get("target", 0)),
		"baseline": int(host.cultivation_progress) if str(pick.get("objective", "")) == "cultivation_progress" else 0,
		"created_day": int(world.world_time),
		"deadline_day": int(world.world_time) + 30,
		"state": "active",
		"reward_cultivation": 12,
		"reward_item": "spirit_stone",
	}

static func _check_system_quest_done(world: WorldInstance, host: CharacterInstance, q: Dictionary) -> bool:
	var objective: String = str(q.get("objective", ""))
	match objective:
		"cultivation_progress":
			return int(host.cultivation_progress) + int(host.realm) * 1000 >= int(q.get("target", 0))
		"claim_opportunity":
			var claims = world.competition_state.get("unique_claims", {})
			if typeof(claims) == TYPE_DICTIONARY:
				for uid in claims:
					if str(claims[uid].get("claimed_by", "")) == host.character_id and int(claims[uid].get("world_day", -1)) >= int(q.get("created_day", 0)):
						return true
			return false
		"faction_task":
			return int(host.faction_task_count) > int(q.get("baseline_faction_tasks", int(q.get("faction_tasks_at_create", 0)))) if q.has("faction_tasks_at_create") else false
		"personal_goal":
			var gid: String = str(q.get("goal_id", ""))
			for g in host.short_term_goals + host.long_term_goals:
				if typeof(g) == TYPE_DICTIONARY and str(g.get("goal_id", "")) == gid and str(g.get("state", "")) == "completed":
					return true
			return false
		"interaction":
			return int(q.get("progress", 0)) >= 1
		"explore_region":
			return host.visited_regions.has(str(q.get("target_region", "")))
	return false

static func _grant_cultivation(world: WorldInstance, host: CharacterInstance, amount: int, template, ctx: Dictionary, source: String, record_event: bool) -> int:
	if host == null or not host.alive or amount <= 0:
		return 0
	var sim = ctx.get("world_simulation", null) if typeof(ctx) == TYPE_DICTIONARY else null
	if sim != null and sim.has_method("apply_cultivation"):
		return int(sim.apply_cultivation(world, host, amount, source, record_event, template if template is WorldDefinition else null))
	# 无模拟节点时（生成/测试）直接按世界模板推进境界
	host.cultivation_progress += amount
	var breakthroughs: int = 0
	var world_limit: int = world.get_realm_limit()
	if template is WorldDefinition:
		while not template.is_last_realm(host.realm) and host.realm < world_limit and host.cultivation_progress >= template.get_realm_required_progress(host.realm):
			host.cultivation_progress -= template.get_realm_required_progress(host.realm)
			host.realm += 1
			host.breakthrough_count += 1
			breakthroughs += 1
			host.lifespan = maxi(host.lifespan, LifeSimulation.base_lifespan_days(int(host.realm)))
		if host.realm >= world_limit:
			StarConfig.evaluate_ascension(host, world.stars, template.get_realm_required_progress(world_limit))
	return breakthroughs

# ---------------------------------------------------------------------------
# 竞争事件与决策
# ---------------------------------------------------------------------------

static func trigger_competition_event(world: WorldInstance, event_type: String, ctx: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "无效世界"}
	if not EVENT_DEFS.has(event_type):
		return {"ok": false, "reason": "未知竞争事件类型"}
	_ensure_state(world)
	var rng: RandomNumberGenerator = options.get("rng", null) if options.get("rng", null) is RandomNumberGenerator else null
	if rng == null:
		rng = world.make_rng()
	var day: int = int(world.world_time)
	var actor: CharacterInstance = null
	var other: CharacterInstance = null
	if str(options.get("host_id", "")) != "":
		actor = world.get_character(str(options["host_id"]))
	if str(options.get("other_host_id", "")) != "":
		other = world.get_character(str(options["other_host_id"]))
	if actor == null:
		# 优先玩家宿主与竞争宿主，否则两名竞争宿主
		var player_host := _find_player_host(world)
		var competitors := world.get_competitor_hosts()
		if player_host != null and not competitors.is_empty():
			actor = player_host
			other = competitors[0]
		elif competitors.size() >= 2:
			actor = competitors[0]
			other = competitors[1]
		elif competitors.size() == 1:
			actor = competitors[0]
			other = player_host
	if actor == null or other == null or actor.character_id == other.character_id:
		return {"ok": false, "reason": "缺少两名可竞争的宿主"}
	if not actor.alive or not other.alive:
		return {"ok": false, "reason": "竞争宿主已死亡"}
	var opp: Dictionary = {}
	if str(options.get("opportunity_id", "")) != "":
		opp = get_opportunity(world, str(options["opportunity_id"]))
	if opp.is_empty():
		opp = _pick_opportunity_for_event(world, event_type, rng)
	var template = ctx.get("world_manager").get_world_definition(world) if ctx.get("world_manager", null) != null else null
	var context: Dictionary = {
		"competition_event": event_type,
		"event_name": str(EVENT_DEFS[event_type].get("name", event_type)),
		"opportunity_id": str(opp.get("opportunity_id", "")),
		"other_host_id": other.character_id,
		"other_id": other.character_id,
		"other_name": other.name,
		"allowed_actions": (EVENT_DEFS[event_type].get("action_kinds", []) as Array).duplicate(),
		"actor_id": actor.character_id,
		"actor_name": actor.name,
		"region_id": str(opp.get("region_id", actor.location_id)),
		"unique_item_id": str(opp.get("unique_item_id", "")),
		"unique_item_name": str(opp.get("unique_item_name", "")),
		"event_day": day,
	}
	# 记录事件与参与者的知识/关系
	_register_competition_knowledge(world, actor, other, event_type, day)
	var em = ctx.get("event_manager", null)
	var event_id: String = ""
	if em != null:
		var ev: Dictionary = em.record_event(world, "competition_" + event_type, [actor.character_id, other.character_id], str(context["region_id"]), {
			"competition_event": event_type, "event_name": str(context["event_name"]),
			"opportunity_id": str(context["opportunity_id"]), "unique_item_id": str(context["unique_item_id"]),
			"unique_item_name": str(context["unique_item_name"]), "hostility": int(RelationshipManager.get_record(world, actor.character_id, other.character_id).get("hostility", 0)),
		}, {"actor_name": actor.name, "other_name": other.name, "event_name": str(context["unique_item_name"]) if str(context["unique_item_name"]) != "" else str(context["event_name"]), "action_label": "对峙", "region_name": world.get_region_name(str(context["region_id"]))}, template if template is WorldDefinition else null)
		event_id = str(ev.get("event_id", ""))
	context["event_id"] = event_id
	# 无决策事件（怀疑/知识类）直接产生规则后果
	if event_type == "suspect_other_system":
		var res := _resolve_suspect(world, actor, other, template, ctx)
		res["ok"] = true
		res["event_type"] = event_type
		res["event_id"] = event_id
		_append_event_history(world, res, actor, other)
		return res
	if event_type == "temporary_cooperation":
		# 临时合作可由事件直接生成合作状态（若双方无直接敌意），否则进入决策
		var rec: Dictionary = RelationshipManager.get_record(world, actor.character_id, other.character_id)
		if int(rec.get("hostility", 0)) < 40:
			var res2 := _apply_cooperation(world, actor, other, context, template, ctx, "temporary_cooperation")
			res2["ok"] = true
			res2["event_type"] = event_type
			res2["event_id"] = event_id
			_append_event_history(world, res2, actor, other)
			return res2
	var dm = ctx.get("decision_manager", null)
	if dm == null or not dm.has_method("create_decision"):
		# 无决策管理器时按规则直接选择
		var chosen := choose_encounter_action_rule(world, actor, other, event_type, context, rng)
		var res3 := resolve_encounter_choice(world, actor, other, event_type, context, chosen, ctx, template)
		res3["ok"] = bool(res3.get("ok", true))
		res3["event_type"] = event_type
		res3["event_id"] = event_id
		res3["chosen_action"] = chosen
		_append_event_history(world, res3, actor, other)
		return res3
	var decision: Dictionary = dm.create_decision(world, actor, "competition_encounter", context, ctx)
	if decision.is_empty():
		return {"ok": false, "reason": "无法创建竞争决策"}
	var res4: Dictionary = {"ok": true, "event_type": event_type, "event_id": event_id, "decision_id": str(decision.get("decision_id", "")), "chosen_action": str(decision.get("chosen_action", "")), "outcome": str(decision.get("outcome", "")), "state": str(decision.get("state", "")), "context": context, "result": decision.get("result", {})}
	_append_event_history(world, res4, actor, other)
	return res4

static func _pick_opportunity_for_event(world: WorldInstance, event_type: String, rng: RandomNumberGenerator) -> Dictionary:
	var open_list := get_open_opportunities(world)
	if not open_list.is_empty():
		return open_list[rng.randi_range(0, open_list.size() - 1)]
	# 没有开放机缘则动态创建一个（真实世界状态中生成）
	_ensure_state(world)
	var seq: int = int(world.competition_state.get("next_opportunity_seq", 1))
	world.competition_state["next_opportunity_seq"] = seq + 1
	var regions: Array = []
	for r in world.regions:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("region_id", "")) != "":
			regions.append(str(r["region_id"]))
	var rid: String = str(regions[rng.randi_range(0, regions.size() - 1)]) if not regions.is_empty() else "town"
	var opp_type: String = "treasure" if event_type in ["unique_treasure_contest", "simultaneous_discovery"] else ("secret_realm" if event_type == "secret_realm_competition" else ("sect_assessment" if event_type == "sect_assessment_competition" else "system_quest"))
	if opp_type == "secret_realm" and not world.get_region("secret_realm").is_empty():
		rid = world.resolve_region_id("secret_realm")
	if opp_type == "sect_assessment" and not world.get_region("sect_hall").is_empty():
		rid = world.resolve_region_id("sect_hall")
	var names = UNIQUE_ITEM_NAMES.get(opp_type, ["机缘之物"])
	var item_name: String = str(names[rng.randi_range(0, names.size() - 1)])
	var oid: String = "opp_%s_%02d" % [world.world_id, seq]
	var opp: Dictionary = {
		"opportunity_id": oid, "type": opp_type, "name": "%s·%s" % [item_name, world.get_region_name(rid)],
		"region_id": rid, "unique_item_id": "unique_%s_%02d" % [opp_type, seq], "unique_item_name": item_name,
		"rarity": "rare", "reward_cultivation": rng.randi_range(18, 42), "state": "open",
		"discovered_day": int(world.world_time), "discovered_by": [], "claimed_by": "", "claimed_day": -1,
		"contested_by": [], "created_day": int(world.world_time),
	}
	world.competition_state["opportunities"][oid] = opp
	return opp

static func _register_competition_knowledge(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, event_type: String, day: int) -> void:
	var other_sys := other.system_id
	if other_sys == "":
		return
	for c in [actor, other]:
		if c == null:
			continue
		var known: Array = c.known_systems if typeof(c.known_systems) == TYPE_ARRAY else []
		var found := false
		for k in known:
			if typeof(k) == TYPE_DICTIONARY and str(k.get("system_id", "")) == other_sys:
				found = true
				break
		if not found:
			known.append({"system_id": other_sys, "system_type_id": str(world.competitor_systems[other_sys].system_type_id if world.competitor_systems.has(other_sys) and world.competitor_systems[other_sys] is SystemInstance else ""), "owner": "other", "known_day": day, "source": event_type, "suspected": event_type == "suspect_other_system"})
		c.known_systems = known

static func _append_event_history(world: WorldInstance, res: Dictionary, actor: CharacterInstance, other: CharacterInstance) -> void:
	var hist = world.competition_state.get("events_history", [])
	if typeof(hist) != TYPE_ARRAY:
		hist = []
		world.competition_state["events_history"] = hist
	hist.append({
		"day": int(world.world_time),
		"event_type": str(res.get("event_type", "")),
		"actor_id": actor.character_id if actor != null else "",
		"other_id": other.character_id if other != null else "",
		"decision_id": str(res.get("decision_id", "")),
		"chosen_action": str(res.get("chosen_action", "")),
		"outcome": str(res.get("outcome", "")),
		"event_id": str(res.get("event_id", "")),
		"battle_id": str(res.get("battle_id", "")),
	})
	while hist.size() > 200:
		hist.pop_front()
	world.competition_state["last_event"] = hist[hist.size() - 1] if not hist.is_empty() else {}

static func _resolve_suspect(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, template, ctx: Dictionary) -> Dictionary:
	# 怀疑对方有系统：记录知识、提高警惕/敌意或试探关系
	var rec: Dictionary = RelationshipManager.get_record(world, actor.character_id, other.character_id)
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"familiarity": 3, "hostility": 4, "trust": -2}, "", [], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"familiarity": 2}, "", [], [])
	actor.personal_history.append({"world_day": int(world.world_time), "type": "suspect_system", "target_id": other.character_id, "text": "开始怀疑 %s 也身负系统" % other.name})
	var mem_id: String = ""
	var em = ctx.get("event_manager", null)
	if em != null:
		mem_id = str(em.record_event(world, "competition_suspect_system", [actor.character_id, other.character_id], actor.location_id, {"suspect_id": actor.character_id, "target_id": other.character_id, "known_system_id": other.system_id}, {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null).get("event_id", ""))
	return {"outcome": "suspected", "action_label": "暗中观察", "result": {"suspect_id": actor.character_id, "target_id": other.character_id, "memory_event_id": mem_id}}

static func _apply_cooperation(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary, event_type: String) -> Dictionary:
	var until_day: int = int(world.world_time) + 30
	var coops = world.competition_state.get("cooperations", [])
	if typeof(coops) != TYPE_ARRAY:
		coops = []
		world.competition_state["cooperations"] = coops
	coops.append({"actor_id": actor.character_id, "other_id": other.character_id, "event_type": event_type, "start_day": int(world.world_time), "until_day": until_day, "state": "active"})
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"trust": 8, "affection": 6, "familiarity": 5, "hostility": -6}, "", [RelationshipManager.TAG_COMPETITOR], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"trust": 7, "affection": 5, "familiarity": 5, "hostility": -5}, "", [RelationshipManager.TAG_COMPETITOR], [])
	# 合作分享机缘奖励：唯一物品只归一人，另一人获得修为补偿（不复制唯一物品）
	var opp_id: String = str(context.get("opportunity_id", ""))
	var result: Dictionary = {"cooperation_until": until_day}
	if opp_id != "":
		var opp := get_opportunity(world, opp_id)
		if not opp.is_empty() and str(opp.get("state", "open")) == "open":
			var claim_res := claim_opportunity(world, opp_id, actor, template, ctx, "cooperation_shared")
			if bool(claim_res.get("ok", false)):
				result["opportunity_claimed_by"] = actor.character_id
				result["unique_item_id"] = str(claim_res.get("unique_item_id", ""))
				result["compensation_cultivation"] = 12
				_grant_cultivation(world, other, 12, template, ctx, "cooperation_compensation", true)
			else:
				_grant_cultivation(world, actor, 8, template, ctx, "cooperation_fallback", true)
		else:
			_grant_cultivation(world, actor, 8, template, ctx, "cooperation_fallback", true)
			_grant_cultivation(world, other, 8, template, ctx, "cooperation_fallback", true)
	else:
		_grant_cultivation(world, actor, 8, template, ctx, "cooperation", true)
		_grant_cultivation(world, other, 8, template, ctx, "cooperation", true)
	actor.personal_history.append({"world_day": int(world.world_time), "type": "competition_cooperate", "target_id": other.character_id, "text": "与 %s 达成临时合作" % other.name})
	other.personal_history.append({"world_day": int(world.world_time), "type": "competition_cooperate", "target_id": actor.character_id, "text": "与 %s 达成临时合作" % actor.name})
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_cooperation", [actor.character_id, other.character_id], actor.location_id, result.merged({"event_type": event_type, "outcome": "cooperated"}, true), {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null)
	return {"outcome": "cooperated", "action_label": "合作", "result": result}

static func _resolve_trade(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary) -> Dictionary:
	# 真实交易：双方各取所需（灵石/丹药/灵草），缺少可交易物时拒绝
	var give_actor: String = ""
	var give_other: String = ""
	if actor.get_item_count("spirit_stone") >= 1 and other.get_item_count("cultivation_pill") >= 1:
		give_actor = "spirit_stone"
		give_other = "cultivation_pill"
	elif actor.get_item_count("cultivation_pill") >= 1 and other.get_item_count("spirit_stone") >= 1:
		give_actor = "cultivation_pill"
		give_other = "spirit_stone"
	elif actor.get_item_count("spirit_herb") >= 1 and other.get_item_count("spirit_stone") >= 1:
		give_actor = "spirit_herb"
		give_other = "spirit_stone"
	elif actor.get_item_count("spirit_stone") >= 1 and other.get_item_count("spirit_herb") >= 1:
		give_actor = "spirit_stone"
		give_other = "spirit_herb"
	if give_actor == "" or give_other == "":
		return {"outcome": "trade_failed", "action_label": "交易", "result": {"reason": "双方缺少可交易资源"}, "ok": true}
	actor.add_item(give_actor, -1)
	other.add_item(give_other, -1)
	actor.add_item(give_other, 1)
	other.add_item(give_actor, 1)
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"trust": 4, "familiarity": 5, "affection": 2}, "", [RelationshipManager.TAG_COMPETITOR], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"trust": 4, "familiarity": 5, "affection": 2}, "", [RelationshipManager.TAG_COMPETITOR], [])
	var result: Dictionary = {"actor_gave": give_actor, "actor_received": give_other, "other_gave": give_other, "other_received": give_actor}
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_trade", [actor.character_id, other.character_id], actor.location_id, result.merged({"outcome": "traded"}, true), {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null)
	return {"outcome": "traded", "action_label": "交易", "result": result}

static func _resolve_negotiate(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary) -> Dictionary:
	# 谈判：分配机缘（唯一物品给实力/关系更占优一方，另一方获得补偿），双方关系缓和
	var opp_id: String = str(context.get("opportunity_id", ""))
	var opp := get_opportunity(world, opp_id)
	var result: Dictionary = {}
	var receiver: CharacterInstance = actor
	var other_c: CharacterInstance = other
	# 实力比较：境界 + 健康/2 + 关系好感/信任，不随机写死
	var score_actor: float = float(actor.realm) * 10.0 + float(actor.health) * 0.1 + float(RelationshipManager.get_record(world, actor.character_id, other.character_id).get("affection", 0)) * 0.2
	var score_other: float = float(other.realm) * 10.0 + float(other.health) * 0.1 + float(RelationshipManager.get_record(world, other.character_id, actor.character_id).get("affection", 0)) * 0.2
	if score_other > score_actor:
		receiver = other
		other_c = actor
	if not opp.is_empty() and str(opp.get("state", "open")) == "open":
		var claim_res := claim_opportunity(world, opp_id, receiver, template, ctx, "negotiated")
		if bool(claim_res.get("ok", false)):
			result["opportunity_claimed_by"] = receiver.character_id
			result["unique_item_id"] = str(claim_res.get("unique_item_id", ""))
			result["compensation_cultivation"] = 10
			_grant_cultivation(world, other_c, 10, template, ctx, "negotiation_compensation", true)
		else:
			_grant_cultivation(world, actor, 5, template, ctx, "negotiation", true)
			_grant_cultivation(world, other, 5, template, ctx, "negotiation", true)
	else:
		_grant_cultivation(world, actor, 6, template, ctx, "negotiation", true)
		_grant_cultivation(world, other, 6, template, ctx, "negotiation", true)
	result["receiver_id"] = receiver.character_id
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"respect": 5, "trust": 4, "hostility": -8, "familiarity": 4}, "", [], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"respect": 4, "trust": 3, "hostility": -7, "familiarity": 4}, "", [], [])
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_negotiation", [actor.character_id, other.character_id], actor.location_id, result.merged({"outcome": "negotiated"}, true), {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null)
	return {"outcome": "negotiated", "action_label": "谈判", "result": result}

static func _resolve_abandon(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary) -> Dictionary:
	var opp_id: String = str(context.get("opportunity_id", ""))
	var opp := get_opportunity(world, opp_id)
	var result: Dictionary = {"abandoned_by": actor.character_id}
	if not opp.is_empty() and str(opp.get("state", "open")) == "open":
		# 对方获得机缘（真实取得）
		var claim_res := claim_opportunity(world, opp_id, other, template, ctx, "abandoned_to_other")
		result["claimed_by"] = other.character_id if bool(claim_res.get("ok", false)) else ""
		result["unique_item_id"] = str(claim_res.get("unique_item_id", ""))
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"respect": -2, "familiarity": 2}, "", [], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"trust": 3, "affection": 2}, "", [], [])
	actor.personal_history.append({"world_day": int(world.world_time), "type": "competition_abandon", "target_id": other.character_id, "text": "在竞争中选择退让，将机缘让给 %s" % other.name})
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_abandon", [actor.character_id, other.character_id], actor.location_id, result.merged({"outcome": "abandoned"}, true), {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null)
	return {"outcome": "abandoned", "action_label": "放弃", "result": result}

static func _resolve_threaten(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary) -> Dictionary:
	var rec: Dictionary = RelationshipManager.get_record(world, actor.character_id, other.character_id)
	var actor_power: float = float(actor.realm) * 20.0 + float(actor.health) * 0.2 + float(actor.reputation) * 0.2
	var other_power: float = float(other.realm) * 20.0 + float(other.health) * 0.2 + float(other.reputation) * 0.2 + float(rec.get("hostility", 0)) * 0.5
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"hostility": 12, "affection": -8, "respect": -2}, "", [], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"hostility": 15, "affection": -10, "trust": -6, "familiarity": 3}, "", [RelationshipManager.TAG_COMPETITOR], [])
	var result: Dictionary = {"actor_power": actor_power, "other_power": other_power}
	var outcome: String = "threatened_refused"
	if actor_power >= other_power:
		# 对方退让：机缘归威胁者（真实取得）
		var opp_id: String = str(context.get("opportunity_id", ""))
		var opp := get_opportunity(world, opp_id)
		if not opp.is_empty() and str(opp.get("state", "open")) == "open":
			var claim_res := claim_opportunity(world, opp_id, actor, template, ctx, "threatened")
			result["claimed_by"] = actor.character_id if bool(claim_res.get("ok", false)) else ""
			result["unique_item_id"] = str(claim_res.get("unique_item_id", ""))
		result["other_backed_down"] = true
		outcome = "threatened_backdown"
		other.personal_history.append({"world_day": int(world.world_time), "type": "competition_threatened", "by": actor.character_id, "text": "在 %s 的威胁下退让" % actor.name})
	else:
		result["other_backed_down"] = false
		other.personal_history.append({"world_day": int(world.world_time), "type": "competition_threat_refused", "by": actor.character_id, "text": "拒绝 %s 的威胁" % actor.name})
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_threaten", [actor.character_id, other.character_id], actor.location_id, result.merged({"outcome": outcome}, true), {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null)
	return {"outcome": outcome, "action_label": "威胁", "result": result}

static func _resolve_flee(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary) -> Dictionary:
	# 逃离：移动到相邻区域（真实移动），放弃机缘
	var adj: Array = HostBehavior.build_adjacency(world).get(actor.location_id, [])
	var from_region: String = actor.location_id
	var moved_to: String = ""
	if not adj.is_empty():
		# 选择远离对方的相邻区域（无则第一个）
		var candidates: Array = []
		for rid in adj:
			var reg: Dictionary = world.get_region(str(rid))
			if not reg.is_empty():
				candidates.append(str(rid))
		if not candidates.is_empty():
			var pick: String = candidates[abs(hash(actor.character_id + "|" + str(world.world_time))) % candidates.size()]
			if pick != other.location_id:
				moved_to = pick
			else:
				moved_to = candidates[0]
			actor.location_id = moved_to
			if not actor.visited_regions.has(moved_to):
				actor.visited_regions.append(moved_to)
	RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"respect": -3, "hostility": -2}, "", [], [])
	RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"respect": -4, "trust": -2}, "", [], [])
	actor.personal_history.append({"world_day": int(world.world_time), "type": "competition_flee", "from_region": from_region, "to_region": moved_to, "text": "面对 %s 选择暂避锋芒" % other.name})
	var result: Dictionary = {"from_region": from_region, "to_region": moved_to, "abandoned_opportunity": str(context.get("opportunity_id", ""))}
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "competition_flee", [actor.character_id, other.character_id], moved_to if moved_to != "" else actor.location_id, result.merged({"outcome": "fled"}, true), {"actor_name": actor.name, "other_name": other.name, "region_name": world.get_region_name(moved_to if moved_to != "" else actor.location_id)}, template if template is WorldDefinition else null)
	return {"outcome": "fled", "action_label": "逃离", "result": result}

static func _resolve_fight(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, template, ctx: Dictionary) -> Dictionary:
	var cm = ctx.get("combat_manager", null)
	if cm == null:
		# 没有战斗管理器时按真实属性快速判定（确定性），仍记录结果与结算
		var actor_score: float = float(actor.realm) * 30.0 + float(actor.health) + float(actor.cultivation_progress) * 0.05
		var other_score: float = float(other.realm) * 30.0 + float(other.health) + float(other.cultivation_progress) * 0.05
		var winner: CharacterInstance = actor if actor_score >= other_score else other
		var loser: CharacterInstance = other if winner == actor else actor
		var battle_id: String = "bt_%s_%d" % [world.world_id, int(world.next_battle_seq) + 1]
		world.next_battle_seq = int(world.next_battle_seq) + 1
		var result: Dictionary = {"battle_id": battle_id, "winner_id": winner.character_id, "loser_id": loser.character_id, "draw": false, "settled": true, "fallback": true}
		_apply_battle_consequences(world, winner, loser, result, template, ctx)
		return {"outcome": "fought", "action_label": "战斗", "result": result}
	var res: Dictionary = cm.start_competition_battle(world, actor, other, context, ctx)
	return {"outcome": str(res.get("outcome", "fought")), "action_label": "战斗", "result": res}

static func resolve_encounter_choice(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, event_type: String, context: Dictionary, action_id: String, ctx: Dictionary, template = null) -> Dictionary:
	if world == null or actor == null or other == null or not actor.alive or not other.alive:
		return {"ok": false, "reason": "参与者不存在"}
	if not ENCOUNTER_ACTIONS.has(action_id):
		return {"ok": false, "reason": "未知竞争行动"}
	var edef: Dictionary = EVENT_DEFS.get(event_type, {})
	var allowed: Array = edef.get("action_kinds", [])
	if not allowed.is_empty() and not allowed.has(action_id):
		return {"ok": false, "reason": "该竞争事件不支持此行动"}
	var tpl = template if template is WorldDefinition else null
	if tpl == null and ctx.get("world_manager", null) != null and ctx["world_manager"].has_method("get_world_definition"):
		tpl = ctx["world_manager"].get_world_definition(world)
	var res: Dictionary = {}
	match action_id:
		"cooperate":
			res = _apply_cooperation(world, actor, other, context, tpl, ctx, event_type)
		"trade":
			res = _resolve_trade(world, actor, other, context, tpl, ctx)
		"negotiate":
			res = _resolve_negotiate(world, actor, other, context, tpl, ctx)
		"abandon":
			res = _resolve_abandon(world, actor, other, context, tpl, ctx)
		"threaten":
			res = _resolve_threaten(world, actor, other, context, tpl, ctx)
		"flee":
			res = _resolve_flee(world, actor, other, context, tpl, ctx)
		"fight":
			res = _resolve_fight(world, actor, other, context, tpl, ctx)
		_:
			return {"ok": false, "reason": "未知竞争行动"}
	res["ok"] = bool(res.get("ok", true))
	res["action_id"] = action_id
	res["action_label"] = str(res.get("action_label", ENCOUNTER_ACTION_LABELS.get(action_id, action_id)))
	# 重要记忆：通过真实事件记录自动进入 MemoryManager；额外写入人生摘要相关重要记忆由事件完成
	if res.get("ok", true) and not res.has("event_id"):
		var em = ctx.get("event_manager", null)
		if em != null and action_id != "fight":
			var ev: Dictionary = em.record_event(world, "competition_" + event_type, [actor.character_id, other.character_id], actor.location_id, {
				"competition_event": event_type, "chosen_action": action_id, "action_label": str(res.get("action_label", action_id)),
				"outcome": str(res.get("outcome", "")), "event_id_existing": str(context.get("event_id", "")),
			}, {"actor_name": actor.name, "other_name": other.name, "event_name": str(context.get("unique_item_name", "")) if str(context.get("unique_item_name", "")) != "" else str(EVENT_DEFS.get(event_type, {}).get("name", event_type)), "action_label": str(res.get("action_label", action_id)), "region_name": world.get_region_name(actor.location_id)}, tpl)
			res["event_id"] = str(ev.get("event_id", ""))
	return res

static func choose_encounter_action_rule(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, event_type: String, context: Dictionary, rng: RandomNumberGenerator) -> String:
	var allowed: Array = EVENT_DEFS.get(event_type, {}).get("action_kinds", [])
	if allowed.is_empty():
		return "negotiate"
	var rec: Dictionary = RelationshipManager.get_record(world, actor.character_id, other.character_id)
	var hostility: int = int(rec.get("hostility", 0))
	var trust: int = int(rec.get("trust", 0))
	var actor_power: float = float(actor.realm) * 20.0 + float(actor.health) * 0.2
	var other_power: float = float(other.realm) * 20.0 + float(other.health) * 0.2
	var bravery: float = float(actor.personality_traits.get("bravery", 0)) / 100.0
	var warmth: float = float(actor.personality_traits.get("warmth", 0)) / 100.0
	var ambition: float = float(actor.personality_traits.get("ambition", 0)) / 100.0
	var best_action: String = str(allowed[0])
	var best_score: float = -INF
	var scores: Dictionary = {}
	for a in allowed:
		var s: float = 0.0
		match str(a):
			"cooperate":
				s = 20.0 + warmth * 25.0 + trust * 0.3 - hostility * 0.4
			"trade":
				s = 18.0 + (10.0 if actor.get_item_count("spirit_stone") > 0 or actor.get_item_count("spirit_herb") > 0 else -10.0) + trust * 0.15 - hostility * 0.2
			"negotiate":
				s = 26.0 + warmth * 15.0 + trust * 0.25 - hostility * 0.15
			"abandon":
				s = 10.0 - bravery * 12.0 + (8.0 if actor_power < other_power * 0.8 else 0.0)
			"threaten":
				s = 12.0 + ambition * 20.0 + bravery * 18.0 + (actor_power - other_power) * 0.12 - hostility * 0.05
			"flee":
				s = 8.0 - bravery * 20.0 + (18.0 if actor_power < other_power * 0.7 else 0.0) + (8.0 if int(actor.health) < 35 else 0.0)
			"fight":
				s = 6.0 + bravery * 30.0 + ambition * 12.0 + hostility * 0.25 + (actor_power - other_power) * 0.18
				if event_type == "reunion_revenge":
					s += 25.0 + hostility * 0.3
				if int(actor.health) < 30:
					s -= 20.0
				if actor.combat_affix_charges.has("life_guard") and actor.get_combat_affix_charge("life_guard") > 0:
					s += 8.0
			_:
				s = 0.0
		# 性格/历史记忆微调（真实长期记忆）
		for mem in actor.important_memories:
			if typeof(mem) == TYPE_DICTIONARY and str(mem.get("event_type", "")).begins_with("competition_"):
				if str(mem.get("event_type", "")).find("cooperation") >= 0 and str(a) == "cooperate":
					s += 6.0
				if str(mem.get("event_type", "")).find("battle") >= 0 and str(a) == "fight":
					s += 5.0
		s += rng.randf_range(0.0, 4.0)
		scores[str(a)] = s
		if s > best_score:
			best_score = s
			best_action = str(a)
	return best_action

# ---------------------------------------------------------------------------
# 战斗结果 → 竞争状态（复仇/合作/知识）
# ---------------------------------------------------------------------------

static func _apply_battle_consequences(world: WorldInstance, winner: CharacterInstance, loser: CharacterInstance, result: Dictionary, template, ctx: Dictionary) -> void:
	var day: int = int(world.world_time)
	if winner != null and loser != null:
		RelationshipManager.apply_directed_delta(world, loser.character_id, winner.character_id, {"hostility": 30, "affection": -15, "trust": -10, "respect": 5, "familiarity": 10}, "", [RelationshipManager.TAG_ENEMY, RelationshipManager.TAG_COMPETITOR], [])
		RelationshipManager.apply_directed_delta(world, winner.character_id, loser.character_id, {"hostility": 10, "familiarity": 8, "respect": 3}, "", [RelationshipManager.TAG_COMPETITOR], [])
		var revs = world.competition_state.get("revenge", [])
		if typeof(revs) != TYPE_ARRAY:
			revs = []
			world.competition_state["revenge"] = revs
		revs.append({"loser_id": loser.character_id, "winner_id": winner.character_id, "defeat_day": day, "trigger_day": day + 360, "state": "pending", "battle_id": str(result.get("battle_id", ""))})
		if loser.is_competitor:
			var info: Dictionary = world.competitors.get(loser.character_id, {})
			if typeof(info) == TYPE_DICTIONARY:
				info["defeats"] = int(info.get("defeats", 0)) + 1
				world.competitors[loser.character_id] = info
		if winner.is_competitor:
			var info2: Dictionary = world.competitors.get(winner.character_id, {})
			if typeof(info2) == TYPE_DICTIONARY:
				info2["victories"] = int(info2.get("victories", 0)) + 1
				world.competitors[winner.character_id] = info2
		# 败者若未死亡且逃跑，记录；重伤等由 CombatManager 结算
		winner.personal_history.append({"world_day": day, "type": "competition_battle_won", "loser_id": loser.character_id, "text": "在竞争中击败 %s" % loser.name})
		loser.personal_history.append({"world_day": day, "type": "competition_battle_lost", "winner_id": winner.character_id, "text": "在竞争中败给 %s" % winner.name})

static func on_battle_settled(world: WorldInstance, record: Dictionary, result: Dictionary, ctx: Dictionary = {}) -> void:
	# 由 CombatManager 在正式结算后调用：更新复仇/竞争知识/唯一物品归属
	if world == null or not world.is_competition_world():
		return
	_ensure_state(world)
	var participants: Array = record.get("combatants", [])
	var winner_id: String = str(result.get("winner_id", ""))
	var loser_id: String = str(result.get("loser_id", ""))
	var winner: CharacterInstance = world.get_character(winner_id) if winner_id != "" else null
	var loser: CharacterInstance = world.get_character(loser_id) if loser_id != "" else null
	if winner != null and loser != null:
		var revs = world.competition_state.get("revenge", [])
		if typeof(revs) != TYPE_ARRAY:
			revs = []
			world.competition_state["revenge"] = revs
		revs.append({"loser_id": loser.character_id, "winner_id": winner.character_id, "defeat_day": int(world.world_time), "trigger_day": int(world.world_time) + 360, "state": "pending", "battle_id": str(result.get("battle_id", record.get("battle_id", "")))})
	# 更新知识：战斗双方知道对方有系统
	for cid in participants:
		var c: CharacterInstance = world.get_character(str(cid))
		if c == null:
			continue
		for other_id in participants:
			if str(other_id) == c.character_id:
				continue
			var other: CharacterInstance = world.get_character(str(other_id))
			if other != null and other.system_id != "":
				_register_competition_knowledge(world, c, other, "battle", int(world.world_time))

# ---------------------------------------------------------------------------
# 研究/投放集成
# ---------------------------------------------------------------------------

static func on_system_researched(system: SystemInstance) -> void:
	if system == null:
		return
	# 研发完成时若含护命词条，不在此处发放次数；次数在宿主绑定/投放时写入宿主并永久保存

static func on_system_deployed(world: WorldInstance, host: CharacterInstance, system: SystemInstance) -> void:
	if system == null or host == null:
		return
	var affix_def: Dictionary = get_system_affix_def("life_guard")
	if system.affixes.has("life_guard") and not host.combat_affix_charges.has("life_guard_granted_for_" + system.system_id):
		var charges: int = int(affix_def.get("effect", {}).get("charges", 1))
		host.add_combat_affix_charges("life_guard", maxi(1, charges))
		host.combat_affix_charges["life_guard_granted_for_" + system.system_id] = true
	if world != null and world.is_competition_world():
		register_player_system_deployment(world, host, system)

## 玩家系统投放后：竞争宿主获得"对方也身负系统"的知识，并可能触发怀疑事件。
static func register_player_system_deployment(world: WorldInstance, host: CharacterInstance, system: SystemInstance) -> void:
	if world == null or host == null or system == null:
		return
	ensure_competition_state(world)
	world.competition_state["player_host_id"] = host.character_id
	world.competition_state["player_system_id"] = system.system_id
	world.competition_state["player_system_type_id"] = system.system_type_id
	var known: Array = host.known_systems if typeof(host.known_systems) == TYPE_ARRAY else []
	var found := false
	for k in known:
		if typeof(k) == TYPE_DICTIONARY and str(k.get("system_id", "")) == system.system_id:
			found = true
			break
	if not found:
		known.append({"system_id": system.system_id, "system_type_id": system.system_type_id, "owner": "player", "known_day": int(world.world_time), "source": "deployment"})
	host.known_systems = known
	for c in world.get_competitor_hosts():
		if c.character_id == host.character_id:
			continue
		var ck: Array = c.known_systems if typeof(c.known_systems) == TYPE_ARRAY else []
		var has_it := false
		for k2 in ck:
			if typeof(k2) == TYPE_DICTIONARY and str(k2.get("system_id", "")) == system.system_id:
				has_it = true
				break
		if not has_it:
			ck.append({"system_id": system.system_id, "system_type_id": system.system_type_id, "owner": "player", "known_day": int(world.world_time), "source": "deployment", "suspected": false})
		c.known_systems = ck
	# 竞争宿主得知另一宿主存在系统后，安排一次"怀疑/试探"事件（真实知识驱动）
	var cd = world.competition_state.get("cooldowns", {})
	if typeof(cd) != TYPE_DICTIONARY:
		cd = {}
		world.competition_state["cooldowns"] = cd
	cd["suspect_other_system"] = -1

static func get_competition_summary(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	_ensure_state(world)
	return {
		"is_competition": world.is_competition_world(),
		"tag": world.competition_tag,
		"competitor_count": world.get_competitor_host_ids().size(),
		"supplier_count": world.suppliers.size(),
		"opportunities_open": get_open_opportunities(world).size(),
		"events": world.competition_state.get("events_history", []).size(),
	}
