class_name CorruptionManager
extends RefCounted
## 天魔污染管理器：世界污染值、污染源、区域/人物污染、净化、自主抵抗、危机与结局。
## 所有阈值/概率/来源定义来自 data/corruption.json；所有变化记录真实原因，可由存档恢复。

const CONFIG_PATH := "res://data/corruption.json"
static var _cfg_cache: Dictionary = {}

# ---------------------------------------------------------------------------
# 配置与基础状态
# ---------------------------------------------------------------------------

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) if FileAccess.file_exists(CONFIG_PATH) else null
		_cfg_cache = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _cfg_cache

static func reload_config() -> void:
	_cfg_cache = {}

static func get_corruption_chance() -> float:
	return clampf(float(get_config().get("chance", 0.2)), 0.0, 1.0)

static func stage_for_value(value: float) -> int:
	var v: float = clampf(value, 0.0, 100.0)
	var stages: Array = get_config().get("world_stages", [])
	for d in stages:
		if typeof(d) == TYPE_DICTIONARY:
			var mn: float = float(d.get("min", 0.0))
			var mx: float = float(d.get("max", 0.0))
			if v >= mn and v <= mx and not (int(d.get("stage", 0)) == 0 and v > 0.0):
				return int(d.get("stage", 0))
	if v <= 0.0:
		return 0
	if v >= 100.0:
		return 5
	if v < 20.0:
		return 1
	if v < 50.0:
		return 2
	if v < 80.0:
		return 3
	return 4

static func stage_name(stage: int) -> String:
	var stages: Array = get_config().get("world_stages", [])
	for d in stages:
		if typeof(d) == TYPE_DICTIONARY and int(d.get("stage", -1)) == stage:
			return str(d.get("name", "未知"))
	return "未知"

static func stage_id(stage: int) -> String:
	var stages: Array = get_config().get("world_stages", [])
	for d in stages:
		if typeof(d) == TYPE_DICTIONARY and int(d.get("stage", -1)) == stage:
			return str(d.get("id", "unknown"))
	return "unknown"

static func default_state() -> Dictionary:
	return {
		"_v": 1,
		"corruption_value": 0.0,
		"corruption_stage": 0,
		"active_sources": [],
		"sealed_sources": [],
		"corrupted_regions": {},
		"corrupted_characters": {},
		"purification_progress": 0.0,
		"resistance_strength": 0.0,
		"purification_arrays": [],
		"last_update_day": 0,
		"crisis_state": "",
		"world_outcome": "",
		"host_outcome": "",
		"host_tracking_id": "",
		"warning_issued": false,
		"purification_quest": {},
		"change_log": [],
		"response_log": [],
		"settled_event_ids": [],
		"discovered_sources": {},
		"story": {},
		"rng_state": "",
		"evacuated_count": 0,
		"cooperation_count": 0,
		"endings": {},
		"endings_history": [],
		"rescue_interface": {"available": false, "methods": ["rescue_ritual", "purge_projection"], "note": "0.8 衔接接口：仅记录，不在 0.7 执行主世界神战"},
	}

## 规范化污染状态（兼容旧存档 {"level":0,"sources":[]}）。普通旧世界不会被强制污染。
static func ensure_state(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	if typeof(world.corruption_state) != TYPE_DICTIONARY:
		world.corruption_state = {}
	var st: Dictionary = world.corruption_state
	if int(st.get("_v", 0)) == 1 and st.has("corrupted_regions") and st.has("active_sources") and st.has("corrupted_characters"):
		return st
	var defaults: Dictionary = default_state()
	if st.has("level") and not st.has("corruption_value"):
		st["corruption_value"] = float(st.get("level", 0))
	if not st.has("active_sources") and typeof(st.get("sources", null)) == TYPE_ARRAY:
		var converted: Array = []
		for raw in st.get("sources", []):
			if raw is CorruptionSource:
				converted.append(raw.to_dict())
			elif typeof(raw) == TYPE_DICTIONARY and str(raw.get("source_id", "")) != "":
				converted.append(raw.duplicate(true))
		st["active_sources"] = converted
	for k in defaults:
		if not st.has(k):
			st[k] = defaults[k]
	# 旧档竞争世界可能带有 tianmo_corruption=false；只在状态确有污染时设置标记
	st["corruption_value"] = clampf(float(st.get("corruption_value", 0.0)), 0.0, 100.0)
	st["corruption_stage"] = stage_for_value(float(st["corruption_value"]))
	_sync_flags(world, st)
	return st

static func _sync_flags(world: WorldInstance, st: Dictionary) -> void:
	if world == null:
		return
	if typeof(world.world_flags) != TYPE_DICTIONARY:
		world.world_flags = {}
	var collapsed: bool = str(st.get("world_outcome", "")) == "collapsed" or world.get_world_state() == WorldInstance.WORLD_STATE_COLLAPSED
	var v: float = float(st.get("corruption_value", 0.0))
	var active_n: int = (st.get("active_sources", []) as Array).size() if typeof(st.get("active_sources", [])) == TYPE_ARRAY else 0
	var corrupted: bool = collapsed or v > 0.0 or active_n > 0
	world.world_flags["demon_corruption"] = corrupted
	world.world_flags["tianmo_corruption"] = corrupted
	world.world_flags["world_disaster"] = collapsed or v >= 80.0
	world.world_flags["corruption_stage"] = int(st.get("corruption_stage", 0))

static func is_polluted(world: WorldInstance) -> bool:
	if world == null:
		return false
	var st: Dictionary = ensure_state(world)
	return float(st.get("corruption_value", 0.0)) > 0.0 or _active_source_dicts(st).size() > 0

static func get_star_strength(world: WorldInstance) -> float:
	if world == null:
		return 1.0
	return maxf(0.5, StarConfig.get_corruption_strength(world.stars))

static func get_value(world: WorldInstance) -> float:
	if world == null:
		return 0.0
	return float(ensure_state(world).get("corruption_value", 0.0))

static func get_stage(world: WorldInstance) -> int:
	if world == null:
		return 0
	return int(ensure_state(world).get("corruption_stage", 0))

static func get_active_sources(world: WorldInstance) -> Array[CorruptionSource]:
	var out: Array[CorruptionSource] = []
	if world == null:
		return out
	var st: Dictionary = ensure_state(world)
	for raw in st.get("active_sources", []):
		var s: CorruptionSource = CorruptionSource.from_any(raw)
		if s != null and s.is_effective():
			out.append(s)
	return out

static func get_all_sources(world: WorldInstance) -> Array:
	var out: Array = []
	if world == null:
		return out
	var st: Dictionary = ensure_state(world)
	for raw in st.get("active_sources", []):
		var s: CorruptionSource = CorruptionSource.from_any(raw)
		if s != null:
			out.append(s)
	for raw2 in st.get("sealed_sources", []):
		var s2: CorruptionSource = CorruptionSource.from_any(raw2)
		if s2 != null:
			out.append(s2)
	return out

static func get_source(world: WorldInstance, source_id: String) -> CorruptionSource:
	for s in get_all_sources(world):
		if s != null and s.source_id == source_id:
			return s
	return null

static func get_region_corruption(world: WorldInstance, region_id: String) -> RegionCorruption:
	if world == null:
		return null
	var st: Dictionary = ensure_state(world)
	var regs = st.get("corrupted_regions", {})
	if typeof(regs) != TYPE_DICTIONARY or not regs.has(region_id):
		return null
	return RegionCorruption.from_any(regs[region_id])

static func _active_source_dicts(st: Dictionary) -> Array:
	var out: Array = []
	if typeof(st.get("active_sources", [])) != TYPE_ARRAY:
		return out
	for raw in st.get("active_sources", []):
		var s: CorruptionSource = CorruptionSource.from_any(raw)
		if s != null and s.is_effective():
			out.append(raw)
	return out

static func _set_sources(st: Dictionary, active: Array, sealed: Array) -> void:
	st["active_sources"] = active
	st["sealed_sources"] = sealed

static func _touch_region(world: WorldInstance, region_id: String, delta: float, source_id: String = "", discovered: bool = false) -> RegionCorruption:
	var st: Dictionary = ensure_state(world)
	var regs: Dictionary = st.get("corrupted_regions", {})
	if typeof(regs) != TYPE_DICTIONARY:
		regs = {}
		st["corrupted_regions"] = regs
	var rc: RegionCorruption
	if regs.has(region_id):
		rc = RegionCorruption.from_dict(regs[region_id]) if typeof(regs[region_id]) == TYPE_DICTIONARY else RegionCorruption.new()
	else:
		rc = RegionCorruption.new()
	rc.region_id = region_id
	rc.value = clampf(rc.value + delta, 0.0, 100.0)
	rc.stage = stage_for_value(rc.value)
	rc.corrupted = rc.value > 0.0
	rc.purification_progress = maxf(0.0, rc.purification_progress + maxf(0.0, -delta) * 0.5)
	if source_id != "" and not rc.source_ids.has(source_id):
		rc.source_ids.append(source_id)
	if discovered:
		rc.discovered = true
	rc.last_update_day = int(world.world_time)
	if rc.value <= 0.0 and rc.source_ids.is_empty():
		regs.erase(region_id)
	else:
		regs[region_id] = rc.to_dict()
	st["corrupted_regions"] = regs
	return rc

# ---------------------------------------------------------------------------
# 污染世界初始化
# ---------------------------------------------------------------------------

static func _region_risk(region: Dictionary) -> float:
	var t: String = str(region.get("type", region.get("region_type", "")))
	var risk: float = float(region.get("corruption_risk", -1.0))
	if risk >= 0.0:
		return risk
	if t == "secret_realm":
		return 0.9
	if t == "cultivation_area":
		return 0.55
	if t == "town":
		return 0.3
	return 0.2

static func _is_hotspot(region: Dictionary) -> bool:
	if bool(region.get("corruption_hotspot", false)):
		return true
	if typeof(region.get("tags", [])) == TYPE_ARRAY and (region.get("tags", []) as Array).has("corruption_hotspot"):
		return true
	if typeof(region.get("features", [])) == TYPE_ARRAY and (region.get("features", []) as Array).has("corruption_hotspot"):
		return true
	return str(region.get("type", "")) == "secret_realm" and _region_risk(region) >= 0.8

static func _risk_sorted_regions(world: WorldInstance) -> Array:
	var scored: Array = []
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid: String = str(region.get("region_id", ""))
		if rid == "":
			continue
		var risk: float = _region_risk(region) + (0.35 if _is_hotspot(region) else 0.0)
		scored.append({"region_id": rid, "risk": risk})
	scored.sort_custom(func(a, b):
		if is_equal_approx(float(a["risk"]), float(b["risk"])):
			return str(a["region_id"]) < str(b["region_id"])
		return float(a["risk"]) > float(b["risk"])
	)
	return scored

static func setup_corrupted_world(world: WorldInstance, definition: WorldDefinition, rng: RandomNumberGenerator, options: Dictionary = {}) -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_state(world)
	if typeof(world.world_flags) != TYPE_DICTIONARY:
		world.world_flags = {}
	world.world_flags["demon_corruption"] = true
	world.world_flags["tianmo_corruption"] = true
	world.world_flags["world_disaster"] = false
	if options.has("corruption_roll"):
		world.world_flags["corruption_roll"] = bool(options.get("corruption_roll", true))
	var cfg: Dictionary = get_config()
	var icfg: Dictionary = cfg.get("initial_world", {}) if typeof(cfg.get("initial_world", {})) == TYPE_DICTIONARY else {}
	var strength: float = get_star_strength(world)
	var sorted_regions: Array = _risk_sorted_regions(world)
	if sorted_regions.is_empty():
		return st
	var hotspot_ids: Array = []
	hotspot_ids.append(str(sorted_regions[0]["region_id"]))
	var extra_pool: Array = []
	for i in range(1, sorted_regions.size()):
		extra_pool.append(str(sorted_regions[i]["region_id"]))
	var rifts_needed: int = rng.randi_range(int(icfg.get("rift_count_min", 1)), maxi(1, int(icfg.get("rift_count_max", 2))))
	rifts_needed = clampi(rifts_needed, 1, maxi(1, world.regions.size()))
	while hotspot_ids.size() < rifts_needed and not extra_pool.is_empty():
		var pick_idx: int = rng.randi_range(0, extra_pool.size() - 1)
		hotspot_ids.append(str(extra_pool[pick_idx]))
		extra_pool.remove_at(pick_idx)
	for i in range(hotspot_ids.size()):
		var rid: String = str(hotspot_ids[i])
		add_source(world, {
			"source_id": "src_%s_rift_%d" % [world.world_id, i + 1],
			"source_type": "demon_rift", "region_id": rid,
			"strength": 1.0 * strength * rng.randf_range(0.88, 1.14),
			"purification_requirements": {"item": "purification_crystal", "count": 1},
			"created_day": int(world.world_time),
		})
	# 污染秘境
	if rng.randf() < float(icfg.get("corrupted_secret_chance", 0.5)):
		var secret_region: String = ""
		for r in world.regions:
			if typeof(r) == TYPE_DICTIONARY and str(r.get("type", "")) == "secret_realm":
				secret_region = str(r.get("region_id", ""))
				break
		if secret_region == "":
			secret_region = str(hotspot_ids[0])
		add_source(world, {
			"source_id": "src_%s_secret_1" % world.world_id,
			"source_type": "corrupted_secret_realm", "region_id": secret_region,
			"strength": 0.85 * strength * rng.randf_range(0.9, 1.12),
			"purification_requirements": {"item": "purification_crystal", "count": 1},
			"created_day": int(world.world_time),
		})
	# 污染道具
	if rng.randf() < float(icfg.get("polluted_item_chance", 0.55)):
		var item_region: String = str(hotspot_ids[rng.randi_range(0, hotspot_ids.size() - 1)])
		add_source(world, {
			"source_id": "src_%s_item_1" % world.world_id,
			"source_type": "polluted_item", "region_id": item_region,
			"strength": 0.7 * strength * rng.randf_range(0.9, 1.1),
			"item_id": "polluted_relic",
			"purification_requirements": {"item": "purification_crystal", "count": 1},
			"created_day": int(world.world_time),
		})
	# 被侵蚀的强者（优先非玩家宿主/非势力首领）
	if rng.randf() < float(icfg.get("corrupted_strong_chance", 0.75)):
		var strong: CharacterInstance = null
		var host_ids: Dictionary = {}
		for hid in world.candidate_host_ids:
			host_ids[str(hid)] = true
		var leader_ids: Dictionary = {}
		for f in world.factions:
			if typeof(f) == TYPE_DICTIONARY and str(f.get("leader_character_id", "")) != "":
				leader_ids[str(f.get("leader_character_id", ""))] = true
		var strong_region: String = str(hotspot_ids[0])
		var in_hotspot: Array[CharacterInstance] = world.get_characters_in_region(strong_region, true)
		for c in in_hotspot:
			if c == null or c.is_competitor or c.system_id != "":
				continue
			if strong == null or (leader_ids.has(c.character_id) and not leader_ids.has(strong.character_id)) or (leader_ids.has(c.character_id) == leader_ids.has(strong.character_id) and c.realm > strong.realm):
				strong = c
		if strong == null:
			for c2 in world.characters:
				if c2 is CharacterInstance and c2.alive and c2.system_id == "" and not c2.is_competitor and not host_ids.has(c2.character_id):
					if strong == null or c2.realm > strong.realm:
						strong = c2
		if strong != null:
			var src: CorruptionSource = add_source(world, {
				"source_id": "src_%s_strong_1" % world.world_id,
				"source_type": "corrupted_strong", "region_id": strong.location_id,
				"strength": 1.1 * strength * rng.randf_range(0.9, 1.15),
				"host_id": strong.character_id,
				"purification_requirements": {"item": "purification_crystal", "count": 1},
				"created_day": int(world.world_time),
			})
			CharacterCorruption.apply(world, strong, rng.randf_range(38.0, 58.0), src.source_id)
	# 初始被侵蚀人物
	if rng.randf() < float(icfg.get("corrupted_character_chance", 0.75)):
		var region_chars: Array[CharacterInstance] = world.get_characters_in_region(str(hotspot_ids[0]), true)
		var applied_n: int = 0
		for c3 in region_chars:
			if applied_n >= 2:
				break
			if c3.system_id != "" or c3.is_competitor or c3.corruption_value > 0.0:
				continue
			if rng.randf() < 0.65:
				CharacterCorruption.apply(world, c3, rng.randf_range(18.0, 32.0), "src_%s_rift_1" % world.world_id)
				applied_n += 1
	# 初始污染值
	var base_min: float = float(icfg.get("base_value_min", 8.0))
	var base_max: float = float(icfg.get("base_value_max", 16.0))
	var init_val: float = clampf(rng.randf_range(base_min, base_max) * strength + _active_source_dicts(st).size() * 1.5, 1.0, 45.0)
	st["corruption_value"] = init_val
	st["corruption_stage"] = stage_for_value(init_val)
	st["last_update_day"] = int(world.world_time)
	st["crisis_state"] = ""
	st["world_outcome"] = ""
	_sync_flags(world, st)
	_add_change_log(st, world, init_val, "world_generated_corrupted", "污染世界生成：初始污染源 %d 个" % _active_source_dicts(st).size())
	return st

static func add_source(world: WorldInstance, data: Dictionary) -> CorruptionSource:
	var st: Dictionary = ensure_state(world)
	var src: CorruptionSource = CorruptionSource.from_dict(data)
	if src.source_id == "":
		src.source_id = "src_%s_%d" % [world.world_id, get_all_sources(world).size() + 1]
	src.active = true
	src.sealed = false
	var active = st.get("active_sources", [])
	if typeof(active) != TYPE_ARRAY:
		active = []
	active.append(src.to_dict())
	st["active_sources"] = active
	var spread: float = float(src.get_definition().get("region_spread", 8.0)) * src.strength
	_touch_region(world, src.region_id, maxf(8.0, spread), src.source_id)
	_sync_flags(world, st)
	return src

# ---------------------------------------------------------------------------
# 污染变化与封印
# ---------------------------------------------------------------------------

static func _add_change_log(st: Dictionary, world: WorldInstance, delta: float, reason: String, detail: String = "") -> void:
	var log: Array = st.get("change_log", [])
	if typeof(log) != TYPE_ARRAY:
		log = []
	log.append({
		"day": int(world.world_time) if world != null else 0,
		"delta": delta, "reason": reason, "detail": detail,
		"value_before": float(st.get("corruption_value", 0.0)) - delta,
		"value_after": float(st.get("corruption_value", 0.0)),
		"stage": int(st.get("corruption_stage", 0)),
	})
	while log.size() > 200:
		log.pop_front()
	st["change_log"] = log

static func apply_pollution_change(world: WorldInstance, delta: float, reason: String, ctx: Dictionary = {}, detail: String = "") -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_state(world)
	var before: float = float(st.get("corruption_value", 0.0))
	var old_stage: int = int(st.get("corruption_stage", 0))
	var after: float = clampf(before + delta, 0.0, 100.0)
	var real_delta: float = after - before
	st["corruption_value"] = after
	st["corruption_stage"] = stage_for_value(after)
	if real_delta < 0.0:
		st["purification_progress"] = float(st.get("purification_progress", 0.0)) + absf(real_delta)
	if real_delta != 0.0:
		_add_change_log(st, world, real_delta, reason, detail)
	_sync_flags(world, st)
	var new_stage: int = int(st.get("corruption_stage", 0))
	if new_stage != old_stage:
		var tpl = _resolve_template(world, ctx)
		var ev: Dictionary = _emit_event(world, "corruption_stage_changed", [], "", {
			"old_stage": old_stage, "stage": new_stage, "value": after,
			"stage_name": stage_name(new_stage), "reason": reason,
		}, {"world_name": world.name, "stage_name": stage_name(new_stage), "value": int(round(after)), "reason": reason}, ctx, tpl)
		if not ev.is_empty():
			st["settled_event_ids"].append(str(ev.get("event_id", "")))
	if after >= 100.0 and str(st.get("world_outcome", "")) != "collapsed":
		collapse_world(world, ctx)
		return {"delta": real_delta, "value": after, "stage": int(st.get("corruption_stage", 0)), "collapsed": true}
	_evaluate_world_outcome(world, ctx)
	return {"delta": real_delta, "value": after, "stage": int(st.get("corruption_stage", 0)), "collapsed": false}

static func seal_source(world: WorldInstance, source_id: String, actor = null, ctx: Dictionary = {}, reason: String = "sealed_by_npc") -> Dictionary:
	if world == null:
		return {"success": false, "reason": "invalid_world"}
	var st: Dictionary = ensure_state(world)
	var active: Array = st.get("active_sources", []) if typeof(st.get("active_sources", [])) == TYPE_ARRAY else []
	var found_idx: int = -1
	var found_src: CorruptionSource = null
	for i in range(active.size()):
		var s: CorruptionSource = CorruptionSource.from_any(active[i])
		if s != null and s.source_id == source_id:
			found_idx = i
			found_src = s
			break
	if found_idx < 0 or found_src == null:
		return {"success": false, "reason": "not_found"}
	if actor is CharacterInstance:
		var req_item: String = str(found_src.purification_requirements.get("item", ""))
		var req_count: int = int(found_src.purification_requirements.get("count", 0))
		if req_item != "" and req_count > 0 and actor.get_item_count(req_item) < req_count:
			return {"success": false, "reason": "missing_item", "item": req_item, "count": req_count}
		actor.add_item(req_item, -req_count)
	var cfg: Dictionary = get_config()
	var def: Dictionary = found_src.get_definition()
	var reduction: float = float(cfg.get("rift_seal_immediate_reduction", 12.0)) if found_src.source_type == "demon_rift" else float(def.get("seal_reduction", 6.0))
	found_src.active = false
	found_src.sealed = true
	found_src.sealed_day = int(world.world_time)
	found_src.discovered = true
	active.remove_at(found_idx)
	var sealed_list: Array = st.get("sealed_sources", []) if typeof(st.get("sealed_sources", [])) == TYPE_ARRAY else []
	sealed_list.append(found_src.to_dict())
	_set_sources(st, active, sealed_list)
	var disc: Dictionary = st.get("discovered_sources", {})
	disc[source_id] = true
	st["discovered_sources"] = disc
	var tpl = _resolve_template(world, ctx)
	var actor_id: String = actor.character_id if actor is CharacterInstance else ""
	var actor_name: String = actor.name if actor is CharacterInstance else "义勇之士"
	var params: Dictionary = {
		"source_name": str(def.get("name", found_src.source_type)),
		"region_name": world.get_region_name(found_src.region_id),
		"actor_name": actor_name, "world_name": world.name, "reduction": int(round(reduction)),
	}
	var ev: Dictionary = _emit_event(world, "corruption_source_sealed", [actor_id] if actor_id != "" else [], found_src.region_id, {
		"source_id": source_id, "source_type": found_src.source_type, "region_id": found_src.region_id,
		"reduction": reduction, "actor_id": actor_id, "reason": reason,
	}, params, ctx, tpl)
	if not ev.is_empty():
		st["settled_event_ids"].append(str(ev.get("event_id", "")))
	if actor is CharacterInstance:
		actor.add_memory(int(world.world_time), "seal_source", "在%s封印了%s，污染减轻。" % [world.get_region_name(found_src.region_id), str(def.get("name", found_src.source_type))], 30, str(ev.get("event_id", "")))
	_touch_region(world, found_src.region_id, -reduction, "", true)
	# 被侵蚀强者被封印/净化：降低其人物污染；不删除人物
	if found_src.source_type == "corrupted_strong" and found_src.host_id != "":
		var strong: CharacterInstance = world.get_character(found_src.host_id)
		if strong != null:
			CharacterCorruption.purify(world, strong, 30.0, "source_sealed", ctx)
	# 清理区域中的该污染源索引
	var regs: Dictionary = st.get("corrupted_regions", {})
	if typeof(regs) == TYPE_DICTIONARY:
		for rid in regs.keys():
			if typeof(regs[rid]) != TYPE_DICTIONARY:
				continue
			var rc: RegionCorruption = RegionCorruption.from_dict(regs[rid])
			if rc.source_ids.has(source_id):
				rc.source_ids.erase(source_id)
				rc.discovered = true
				regs[rid] = rc.to_dict()
		st["corrupted_regions"] = regs
	var change: Dictionary = apply_pollution_change(world, -reduction, "seal_source:" + source_id, ctx, "封印%s（%s）" % [str(def.get("name", found_src.source_type)), actor_name])
	_evaluate_world_outcome(world, ctx)
	return {"success": true, "source_id": source_id, "reduction": reduction, "value": float(st.get("corruption_value", 0.0)), "stage": int(st.get("corruption_stage", 0)), "sealed": true, "event_id": str(ev.get("event_id", ""))}

# ---------------------------------------------------------------------------
# 每 10 世界日结算
# ---------------------------------------------------------------------------

static func run_pollution_tick(world: WorldInstance, template = null, rng: RandomNumberGenerator = null, ctx: Dictionary = {}, force: bool = false) -> Dictionary:
	if world == null:
		return {"ran": false, "reason": "invalid_world"}
	var st: Dictionary = ensure_state(world)
	var cfg: Dictionary = get_config()
	if str(st.get("world_outcome", "")) == "collapsed":
		return {"ran": false, "reason": "collapsed"}
	var interval: int = maxi(1, int(cfg.get("tick_interval_days", 10)))
	var r: RandomNumberGenerator = rng if rng != null else world.make_rng()
	if not force and not is_polluted(world) and str(st.get("world_outcome", "")) == "":
		# 正常世界绝不自动污染，也不消耗随机数
		return {"ran": false, "reason": "normal_world", "value": float(st.get("corruption_value", 0.0))}
	if not force and int(world.world_time) - int(st.get("last_update_day", 0)) < interval:
		return {"ran": false, "reason": "not_due", "value": float(st.get("corruption_value", 0.0))}
	st["last_update_day"] = int(world.world_time)
	var strength: float = get_star_strength(world)
	var active_dicts: Array = _active_source_dicts(st)
	# 1) 污染增长：每个活跃污染源按 base_growth * strength；单次上限来自配置 * 星级
	var growth: float = 0.0
	var growth_parts: Array = []
	for raw in active_dicts:
		var src: CorruptionSource = CorruptionSource.from_any(raw)
		if src == null:
			continue
		var src_def: Dictionary = src.get_definition()
		var g: float = float(src_def.get("base_growth", 2.0)) * src.strength
		growth += g
		growth_parts.append("%s+%.1f" % [str(src_def.get("name", src.source_type)), g])
		if typeof(raw) == TYPE_DICTIONARY:
			raw["next_update_day"] = int(world.world_time) + interval
	var max_growth: float = float(cfg.get("max_growth_per_tick", 12.0)) * maxf(1.0, strength)
	if growth > max_growth:
		growth = max_growth
	# 2) 净化：净化阵每座 -3；区域净化进度与NPC抵抗提供有限恢复（仅在有污染时）
	var reduction: float = 0.0
	var red_parts: Array = []
	var arrays: Array = st.get("purification_arrays", []) if typeof(st.get("purification_arrays", [])) == TYPE_ARRAY else []
	var new_arrays: Array = []
	for raw_a in arrays:
		if typeof(raw_a) != TYPE_DICTIONARY:
			continue
		if bool(raw_a.get("active", true)):
			var a_red: float = float(cfg.get("purification_array_reduction", 3.0)) * maxf(0.5, float(raw_a.get("strength", 1.0)))
			reduction += a_red
			red_parts.append("净化阵-%.1f" % a_red)
			raw_a["last_active_day"] = int(world.world_time)
		new_arrays.append(raw_a)
	st["purification_arrays"] = new_arrays
	var resist: float = float(st.get("resistance_strength", 0.0))
	if resist > 0.0:
		var r_red: float = minf(6.0, resist * 0.25)
		reduction += r_red
		red_parts.append("抵抗-%.1f" % r_red)
		st["resistance_strength"] = maxf(0.0, resist * 0.88)
	# 没有活跃污染源时，净化阵与抵抗仍可逐步恢复；并允许缓慢自然净化（真正净化仍需净化行为）
	if active_dicts.is_empty():
		if not new_arrays.is_empty():
			pass
		elif float(st.get("purification_progress", 0.0)) > 0.0:
			reduction += 0.75
			red_parts.append("余毒净化-0.8")
		elif float(st.get("corruption_value", 0.0)) > 0.0 and str(st.get("world_outcome", "")) == "sealed":
			reduction += 0.5
			red_parts.append("封印余毒-0.5")
	var raw_delta: float = growth - reduction
	var delta: float = clampf(raw_delta, -40.0, max_growth)
	var reason: String = "settlement_tick"
	var detail: String = "增长[%s] 净化[%s]" % [", ".join(growth_parts) if not growth_parts.is_empty() else "无", ", ".join(red_parts) if not red_parts.is_empty() else "无"]
	if absf(delta) > 0.001 or growth > 0.0 or reduction > 0.0:
		apply_pollution_change(world, delta, reason, ctx, detail)
	# 3) 区域扩散（只处理有活跃污染源的区域，避免全量扫描）
	var cur_value: float = float(st.get("corruption_value", 0.0))
	for raw2 in active_dicts:
		var src2: CorruptionSource = CorruptionSource.from_any(raw2)
		if src2 == null or not src2.is_effective():
			continue
		var def2: Dictionary = src2.get_definition()
		var rspread: float = float(def2.get("region_spread", 6.0)) * src2.strength * (0.25 + cur_value / 160.0)
		var rc_after: RegionCorruption = _touch_region(world, src2.region_id, rspread, src2.source_id)
		if rc_after != null and rc_after.value >= 20.0 and rc_after.stage >= 2:
			# 向相邻区域少量扩散（通过区域邻接缓存）
			for nb in _adjacent_regions(world, src2.region_id):
				if nb == src2.region_id:
					continue
				_touch_region(world, nb, rspread * 0.35, "")
	# 4) 人物侵蚀（仅检查污染区域索引，不遍历全量普通人物）
	_spread_to_characters(world, st, active_dicts, r, cur_value, strength)
	# 5) NPC / 势力自主抵抗
	_run_autonomous_response(world, st, r, ctx)
	# 6) 污染与竞争宿主联动事件
	if not (str(st.get("world_outcome", "")) == "collapsed"):
		CorruptionEventManager.on_pollution_tick(world, template, r, ctx)
		CorruptionStoryManager.on_pollution_tick(world, template, r, ctx)
	# 7) 宿主状态检测、结局
	st = ensure_state(world)
	_ensure_tracked_host(world, st)
	_check_tracked_host_dead(world, st, ctx)
	_evaluate_world_outcome(world, ctx)
	world.set_rng_state_from(r)
	st["rng_state"] = str(r.state)
	return {
		"ran": true, "delta": delta, "value": float(st.get("corruption_value", 0.0)),
		"stage": int(st.get("corruption_stage", 0)), "growth": growth, "reduction": reduction,
		"detail": detail, "world_outcome": str(st.get("world_outcome", "")),
	}

static func _adjacent_regions(world: WorldInstance, region_id: String) -> Array:
	var out: Array = []
	if world.regions.is_empty():
		return out
	for r in world.regions:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var rid: String = str(r.get("region_id", ""))
		if rid == "" or rid == region_id:
			continue
		var conns = r.get("connections", r.get("adjacent_regions", null))
		var linked: bool = false
		if typeof(conns) == TYPE_ARRAY and (conns.has(region_id)):
			linked = true
		if not linked and str(r.get("parent_region_id", "")) == region_id or str(r.get("region_id", "")) == region_id:
			linked = linked or false
		if linked:
			out.append(rid)
	if out.is_empty():
		# 没有显式邻接数据时，使用所有其他区域（数量很小）
		for r2 in world.regions:
			if typeof(r2) == TYPE_DICTIONARY and str(r2.get("region_id", "")) != region_id:
				out.append(str(r2.get("region_id", "")))
	return out

static func _spread_to_characters(world: WorldInstance, st: Dictionary, active_dicts: Array, rng: RandomNumberGenerator, value: float, strength: float) -> void:
	var regs: Dictionary = st.get("corrupted_regions", {}) if typeof(st.get("corrupted_regions", {})) == TYPE_DICTIONARY else {}
	var cc_map: Dictionary = st.get("corrupted_characters", {}) if typeof(st.get("corrupted_characters", {})) == TYPE_DICTIONARY else {}
	var spread: Dictionary = {}
	var spread_source: Dictionary = {}
	for rid in regs.keys():
		var rc: RegionCorruption = RegionCorruption.from_any(regs[rid])
		if rc != null and rc.value >= 12.0 and rc.stage >= 1:
			spread[rid] = rc.value
			spread_source[rid] = rc.source_ids[0] if not rc.source_ids.is_empty() else ""
	for raw in active_dicts:
		var src: CorruptionSource = CorruptionSource.from_any(raw)
		if src == null or not src.is_effective():
			continue
		if not spread.has(src.region_id):
			spread[src.region_id] = 12.0
			spread_source[src.region_id] = src.source_id
	for rid2 in spread.keys():
		if rng.randf() > 0.55:
			continue
		var region_chars: Array[CharacterInstance] = world.get_characters_in_region(str(rid2), true)
		if region_chars.is_empty():
			continue
		# 每区域每次最多抽取 2 名（通过 rng 采样索引，避免全量遍历）
		var attempts: int = mini(2, region_chars.size())
		for k in range(attempts):
			var idx: int = rng.randi_range(0, region_chars.size() - 1)
			var target: CharacterInstance = region_chars[idx]
			if target == null or not target.alive or target.in_battle or target.corruption_stage >= 5:
				continue
			var is_tracked_host: bool = target.character_id == str(st.get("host_tracking_id", ""))
			var is_important: bool = target.system_id != "" or is_tracked_host or target.character_id in world.candidate_host_ids
			var chance: float = 0.16 * strength * (0.4 + float(value) / 100.0) * (0.65 if is_important else 1.0)
			if target.corruption_stage >= 3:
				chance *= 0.5
			if rng.randf() < chance:
				var amount: float = rng.randf_range(5.0, 10.0) * strength * (1.0 + float(value) / 200.0)
				CharacterCorruption.apply(world, target, amount, str(spread_source.get(rid2, "")), {})

# ---------------------------------------------------------------------------
# NPC / 势力自主抵抗
# ---------------------------------------------------------------------------

static func _trait(character: CharacterInstance, key: String) -> float:
	if character == null:
		return 0.0
	var raw: int = int(character.personality_traits.get(key, 0))
	# 污染会扭曲行为倾向（侵略/猜疑上升，温柔下降），但不改原始性格数据
	var mod: Dictionary = CharacterCorruption.get_modifiers(character)
	if key == "warmth":
		raw -= int(round(float(character.corruption_value) * 0.25))
	elif key == "bravery" or key == "ambition":
		raw += int(round(float(character.corruption_value) * 0.18))
	elif key == "integrity":
		raw -= int(round(float(character.corruption_value) * 0.20))
	return clampf(float(raw) / 100.0, -1.0, 1.0)

static func _pick_safe_region(world: WorldInstance, from_region: String, regs: Dictionary) -> String:
	var candidates: Array = []
	for nb in _adjacent_regions(world, from_region):
		if not regs.has(nb):
			candidates.append(nb)
	if candidates.is_empty():
		for r in world.regions:
			if typeof(r) != TYPE_DICTIONARY:
				continue
			var rid: String = str(r.get("region_id", ""))
			if rid != from_region and not regs.has(rid) and str(r.get("type", "")) != "secret_realm":
				candidates.append(rid)
	if candidates.is_empty():
		return ""
	return str(candidates[0])

static func _collect_responders(world: WorldInstance, st: Dictionary, rng: RandomNumberGenerator, limit: int) -> Array[CharacterInstance]:
	var candidates: Array[CharacterInstance] = []
	var seen: Dictionary = {}
	# 1) 被追踪宿主/玩家宿主（参与抵抗，但单独逻辑）
	var host: CharacterInstance = _tracked_host(world, st)
	if host != null and host.alive and not host.in_battle:
		_add_if_absent(candidates, seen, host)
	# 2) 竞争宿主
	for c in world.get_competitor_hosts():
		if c is CharacterInstance and c.alive and not c.in_battle:
			_add_if_absent(candidates, seen, c)
	# 3) 候选宿主
	for cid in world.candidate_host_ids:
		var ch: CharacterInstance = world.get_character(str(cid))
		if ch != null and ch.alive and not ch.in_battle:
			_add_if_absent(candidates, seen, ch)
	# 4) 污染区域的人物（只查索引，采样）
	var regs: Dictionary = st.get("corrupted_regions", {}) if typeof(st.get("corrupted_regions", {})) == TYPE_DICTIONARY else {}
	var region_count: int = 0
	for rid in regs.keys():
		if region_count >= 3:
			break
		region_count += 1
		var chars_in: Array[CharacterInstance] = world.get_characters_in_region(str(rid), true)
		if chars_in.is_empty():
			continue
		var picks: int = mini(3, chars_in.size())
		for k in range(picks):
			var idx: int = rng.randi_range(0, chars_in.size() - 1)
			var c2: CharacterInstance = chars_in[idx]
			if c2 != null and c2.alive and not c2.in_battle:
				_add_if_absent(candidates, seen, c2)
	# 5) 势力首领（有组织的抵抗）
	for fid in world.faction_states.keys():
		var fstate = world.faction_states.get(fid, {})
		if typeof(fstate) == TYPE_DICTIONARY:
			var lid: String = str(fstate.get("leader_id", ""))
			if lid != "":
				var leader: CharacterInstance = world.get_character(lid)
				if leader != null and leader.alive and not leader.in_battle:
					_add_if_absent(candidates, seen, leader)
	# 首轮固定带上追踪宿主（如果其已墮魔则跳过）；其余按 rng 抽样
	var result: Array[CharacterInstance] = []
	if host != null and candidates.has(host) and not host.demon_fallen:
		result.append(host)
	var others: Array[CharacterInstance] = []
	for c3 in candidates:
		if c3 != host and not c3.demon_fallen:
			others.append(c3)
	while result.size() < limit and not others.is_empty():
		var pick_i: int = rng.randi_range(0, others.size() - 1)
		result.append(others[pick_i])
		others.remove_at(pick_i)
	return result

static func _add_if_absent(list: Array[CharacterInstance], seen: Dictionary, c: CharacterInstance) -> bool:
	if c == null or seen.has(c.character_id):
		return false
	seen[c.character_id] = true
	list.append(c)
	return true

static func _record_response(st: Dictionary, world: WorldInstance, actor: CharacterInstance, action: String, detail: String, changed: Dictionary = {}) -> void:
	var log: Array = st.get("response_log", [])
	if typeof(log) != TYPE_ARRAY:
		log = []
	log.append({"day": int(world.world_time), "character_id": actor.character_id if actor != null else "", "character_name": actor.name if actor != null else "", "action": action, "detail": detail, "changed": changed.duplicate(true)})
	while log.size() > 120:
		log.pop_front()
	st["response_log"] = log

static func _run_autonomous_response(world: WorldInstance, st: Dictionary, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var acfg: Dictionary = get_config().get("autonomous", {}) if typeof(get_config().get("autonomous", {})) == TYPE_DICTIONARY else {}
	var limit: int = maxi(1, int(acfg.get("responders_per_tick", 4)))
	var responders: Array[CharacterInstance] = _collect_responders(world, st, rng, limit)
	if responders.is_empty():
		return
	var active_list: Array[CorruptionSource] = []
	for raw in _active_source_dicts(st):
		var s: CorruptionSource = CorruptionSource.from_any(raw)
		if s != null:
			active_list.append(s)
	var cc_map: Dictionary = st.get("corrupted_characters", {}) if typeof(st.get("corrupted_characters", {})) == TYPE_DICTIONARY else {}
	for c in responders:
		if c == null or not c.alive or c.in_battle or str(st.get("world_outcome", "")) == "collapsed":
			continue
		if c.demon_fallen:
			continue
		var log_before: int = (st.get("response_log", []) as Array).size() if typeof(st.get("response_log", [])) == TYPE_ARRAY else 0
		var loc_before: String = c.location_id
		if c.character_id == str(st.get("host_tracking_id", "")):
			_host_response(world, st, c, active_list, cc_map, rng, ctx, acfg)
		else:
			_generic_response(world, st, c, active_list, cc_map, rng, ctx, acfg)
			cc_map = st.get("corrupted_characters", {}) if typeof(st.get("corrupted_characters", {})) == TYPE_DICTIONARY else {}
		var log_after: Array = st.get("response_log", []) if typeof(st.get("response_log", [])) == TYPE_ARRAY else []
		if log_after.size() > log_before:
			var last = log_after[log_after.size() - 1]
			if typeof(last) == TYPE_DICTIONARY:
				var act_key: String = str(last.get("action", ""))
				var label_map := {"resist_corruption": "压制魔气", "seek_purification": "寻找净化灵晶", "seal_source": "封印污染源", "self_purify": "净化自身", "join_demon": "倒向天魔", "evacuate": "撤离污染区", "heal_corrupted": "救治被侵蚀者", "crusade_corrupted_strong": "讨伐被侵蚀强者", "seek_purification_resource": "搜集净化资源", "investigate_source": "调查污染源", "ally_factions": "联合势力抗魔", "abandon_territory": "放弃污染领地", "build_purification_array": "建立净化阵"}
				var ev_auto: Dictionary = _emit_event(world, "corruption_auto_response", [c.character_id], loc_before, {
					"character_id": c.character_id, "action": act_key, "detail": str(last.get("detail", "")),
				}, {
					"character_name": c.name, "region_name": world.get_region_name(loc_before),
					"response_label": str(label_map.get(act_key, act_key)), "detail": str(last.get("detail", "")),
				}, ctx, _resolve_template(world, ctx))
				if not ev_auto.is_empty():
					var settled: Array = st.get("settled_event_ids", []) if typeof(st.get("settled_event_ids", [])) == TYPE_ARRAY else []
					var eid: String = str(ev_auto.get("event_id", ""))
					if eid != "" and not settled.has(eid):
						settled.append(eid)
					st["settled_event_ids"] = settled

static func _host_response(world: WorldInstance, st: Dictionary, host: CharacterInstance, active_list: Array, cc_map: Dictionary, rng: RandomNumberGenerator, ctx: Dictionary, acfg: Dictionary) -> void:
	var hcfg: Dictionary = get_config().get("host", {}) if typeof(get_config().get("host", {})) == TYPE_DICTIONARY else {}
	# 宿主主动抵抗：降低自身污染、提升世界抵抗
	if host.corruption_value > 0.0 and host.corruption_stage < 5:
		var resist_amt: float = float(hcfg.get("active_resist_per_tick", 4.0)) * (0.6 + maxf(0.0, _trait(host, "bravery")) * 0.8)
		host.purification_state = "resisting"
		var before: float = host.corruption_value
		CharacterCorruption.purify(world, host, resist_amt, "host_active_resistance", ctx)
		st["resistance_strength"] = float(st.get("resistance_strength", 0.0)) + 1.5
		_record_response(st, world, host, "resist_corruption", "宿主主动抵抗污染 -%.1f" % (before - host.corruption_value), {"character_id": host.character_id, "value": host.corruption_value})
		host.add_memory(int(world.world_time), "corruption_resist", "我主动运功压制魔气，污染降至 %d。" % int(round(host.corruption_value)), 30)
	# 宿主若仍有行动力，尝试寻找净化物或封印据点污染源
	if host.corruption_stage >= 3 and rng.randf() < 0.4:
		host.purification_state = "resisting"
	if host.get_item_count("purification_crystal") <= 0 and rng.randf() < float(acfg.get("seek_purification_chance", 0.52)) and active_list.size() > 0:
		host.add_item("purification_crystal", 1)
		_record_response(st, world, host, "seek_purification", "宿主在废墟中找到净化灵晶", {"item": "purification_crystal"})
		host.add_memory(int(world.world_time), "corruption_quest", "为净化魔气，我找到一枚净化灵晶。", 30)
		return
	for src in active_list:
		if src == null or not src.is_effective():
			continue
		if src.region_id == host.location_id and host.get_item_count("purification_crystal") >= 1 and rng.randf() < 0.5:
			seal_source(world, src.source_id, host, ctx, "host_seal")
			_record_response(st, world, host, "seal_source", "宿主封印了附近污染源", {"source_id": src.source_id})
			return
	if host.corruption_value > 0.0 and host.get_item_count("purification_crystal") >= 1 and rng.randf() < 0.35:
		host.add_item("purification_crystal", -1)
		CharacterCorruption.purify(world, host, rng.randf_range(float(acfg.get("heal_reduction_min", 10.0)), float(acfg.get("heal_reduction_max", 22.0))), "host_self_purify", ctx)
		_record_response(st, world, host, "self_purify", "宿主使用净化灵晶压制魔气", {"character_id": host.character_id})

static func _generic_response(world: WorldInstance, st: Dictionary, actor: CharacterInstance, active_list: Array, cc_map: Dictionary, rng: RandomNumberGenerator, ctx: Dictionary, acfg: Dictionary) -> void:
	var active_n: int = 0
	for s in active_list:
		if s != null and s.is_effective():
			active_n += 1
	var bravery: float = _trait(actor, "bravery")
	var caution: float = 1.0 - bravery
	var integrity: float = _trait(actor, "integrity")
	var warmth: float = _trait(actor, "warmth")
	var ambition: float = _trait(actor, "ambition")
	# 1) 严重污染者可能选择堕魔/加入天魔；否则尝试压制
	if actor.corruption_stage >= 2:
		var join_chance: float = float(acfg.get("join_demon_chance", 0.12)) * (1.0 + maxf(0.0, ambition) * 1.5 + maxf(0.0, -warmth) * 0.8)
		if actor.corruption_stage >= 3:
			join_chance += 0.14
		if rng.randf() < join_chance:
			CharacterCorruption.apply(world, actor, rng.randf_range(12.0, 22.0), actor.corruption_source_id, ctx)
			if actor.corruption_value >= 100.0:
				actor.purification_state = "fallen"
				actor.corruption_stage = 5
			_record_response(st, world, actor, "join_demon", "被侵蚀者倒向天魔", {"character_id": actor.character_id, "value": actor.corruption_value})
			actor.add_memory(int(world.world_time), "corruption_fall", "魔气吞没了我的理智，我选择了沉沦。", 30)
			return
		if actor.corruption_stage < 4 and rng.randf() < 0.45:
			var red: float = rng.randf_range(3.0, 7.0) * (1.0 + maxf(0.0, integrity))
			CharacterCorruption.purify(world, actor, red, "self_resist", ctx)
			actor.purification_state = "resisting"
			st["resistance_strength"] = float(st.get("resistance_strength", 0.0)) + 1.0
			_record_response(st, world, actor, "resist_corruption", "被侵蚀者顽强抵抗魔气", {"character_id": actor.character_id, "value": actor.corruption_value})
			return
	# 2) 区域危险时撤离（谨慎/低勇武优先）
	var regs: Dictionary = st.get("corrupted_regions", {}) if typeof(st.get("corrupted_regions", {})) == TYPE_DICTIONARY else {}
	var here_rc: RegionCorruption = RegionCorruption.from_any(regs.get(actor.location_id, null)) if regs.has(actor.location_id) else null
	if active_n > 0 and here_rc != null and here_rc.value >= 28.0 and rng.randf() < float(acfg.get("evacuate_chance_by_caution", 0.55)) * (0.5 + caution * 0.9):
		var safe: String = _pick_safe_region(world, actor.location_id, regs)
		if safe != "":
			actor.location_id = safe
			st["evacuated_count"] = int(st.get("evacuated_count", 0)) + 1
			_record_response(st, world, actor, "evacuate", "离开污染区域前往%s" % world.get_region_name(safe), {"from": here_rc.region_id, "to": safe})
			actor.add_memory(int(world.world_time), "corruption_evacuate", "魔气蔓延，我被迫撤离到%s。" % world.get_region_name(safe), 30)
			return
	# 3) 治疗被侵蚀者（师徒/亲友/高温柔者优先）
	if actor.get_item_count("purification_crystal") > 0 and not cc_map.is_empty() and rng.randf() < float(acfg.get("heal_corrupted_chance", 0.5)) * (0.7 + maxf(0.0, warmth + warmth * 0.6)):
		var target: CharacterInstance = _pick_corrupted_target(world, actor, cc_map)
		if target != null:
			actor.add_item("purification_crystal", -1)
			var heal: float = rng.randf_range(float(acfg.get("heal_reduction_min", 10.0)), float(acfg.get("heal_reduction_max", 22.0)))
			var before_v: float = target.corruption_value
			CharacterCorruption.purify(world, target, heal, "npc_purification", ctx)
			st["resistance_strength"] = float(st.get("resistance_strength", 0.0)) + 1.0
			_record_response(st, world, actor, "heal_corrupted", "为%s净化魔气 -%.1f" % [target.name, before_v - target.corruption_value], {"target_id": target.character_id, "value": target.corruption_value})
			if actor.relations.has(target.character_id):
				actor.relations[target.character_id]["trust"] = int(actor.relations[target.character_id].get("trust", 0)) + 6
			return
	# 4) 尝试封印附近污染源（需要净化灵晶）
	for src in active_list:
		if src == null or not src.is_effective():
			continue
		if src.region_id != actor.location_id and not _adjacent_regions(world, actor.location_id).has(src.region_id):
			continue
		var req_item: String = str(src.purification_requirements.get("item", ""))
		var req_count: int = int(src.purification_requirements.get("count", 0))
		if req_item != "" and actor.get_item_count(req_item) >= req_count:
			var seal_chance: float = float(acfg.get("seal_source_chance", 0.42)) * (0.75 + maxf(0.0, bravery) * 0.6 + maxf(0.0, integrity) * 0.4)
			if rng.randf() < seal_chance:
				var res: Dictionary = seal_source(world, src.source_id, actor, ctx, "npc_autonomous_seal")
				if bool(res.get("success", false)):
					_record_response(st, world, actor, "seal_source", "自主封印%s" % src.source_id, res)
					return
	# 5) 讨伐被侵蚀的强者（真实战斗模拟器）
	for src2 in active_list:
		if src2 == null or not src2.is_effective() or src2.source_type != "corrupted_strong" or src2.host_id == "":
			continue
		var target_strong: CharacterInstance = world.get_character(src2.host_id)
		if target_strong == null or not target_strong.alive or target_strong.in_battle or target_strong.character_id == actor.character_id:
			continue
		if target_strong.location_id != actor.location_id and not _adjacent_regions(world, actor.location_id).has(target_strong.location_id):
			continue
		var crusade_chance: float = float(acfg.get("crusade_chance", 0.36)) * (0.8 + maxf(0.0, bravery) * 0.7 + maxf(0.0, integrity) * 0.5)
		if actor.corruption_stage >= 3:
			crusade_chance *= 0.4
		if rng.randf() < crusade_chance:
			var battle_res: Dictionary = _execute_crusade_battle(world, actor, target_strong, src2, rng, ctx)
			_record_response(st, world, actor, "crusade_corrupted_strong", "讨伐被侵蚀的强者 %s" % target_strong.name, battle_res)
			return
	# 6) 调查污染源 / 搜集净化资源 / 建立净化阵 / 联合势力 / 放弃污染领地
	if rng.randf() < float(acfg.get("seek_purification_chance", 0.52)):
		actor.add_item("purification_crystal", 1)
		_record_response(st, world, actor, "seek_purification_resource", "搜集到净化灵晶", {"item": "purification_crystal"})
		actor.add_memory(int(world.world_time), "corruption_quest", "为应对魔气，我搜集到一枚净化灵晶。", 30)
		return
	if not active_list.is_empty() and rng.randf() < 0.5 * (0.6 + maxf(0.0, integrity)):
		var target_src: CorruptionSource = active_list[0]
		if target_src != null:
			target_src.discovered = true
			var disc: Dictionary = st.get("discovered_sources", {})
			disc[target_src.source_id] = true
			st["discovered_sources"] = disc
			IntelManager.record_source_discovery(world, target_src)
			_touch_region(world, target_src.region_id, 0.0, target_src.source_id, true)
			st["resistance_strength"] = float(st.get("resistance_strength", 0.0)) + 2.0
			_record_response(st, world, actor, "investigate_source", "调查并发现污染源 %s" % target_src.source_id, {"source_id": target_src.source_id})
			return
	if rng.randf() < float(acfg.get("ally_chance", 0.35)) * (0.5 + maxf(0.0, warmth) + maxf(0.0, integrity) * 0.4):
		var fids: Array = world.faction_states.keys()
		if fids.size() >= 2:
			var fa: String = str(fids[rng.randi_range(0, fids.size() - 1)])
			var fb: String = str(fids[rng.randi_range(0, fids.size() - 1)])
			if fa != fb:
				var rels: Dictionary = st.get("faction_alliances", {}) if typeof(st.get("faction_alliances", {})) == TYPE_DICTIONARY else {}
				var key: String = fa + "|" + fb if fa < fb else fb + "|" + fa
				rels[key] = int(rels.get(key, 0)) + 1
				st["faction_alliances"] = rels
				st["cooperation_count"] = int(st.get("cooperation_count", 0)) + 1
				st["resistance_strength"] = float(st.get("resistance_strength", 0.0)) + 3.0
				var fsa = world.faction_states.get(fa, {})
				var fsb = world.faction_states.get(fb, {})
				if typeof(fsa) == TYPE_DICTIONARY and typeof(fsb) == TYPE_DICTIONARY:
					var frel_a: Dictionary = fsa.get("relations", {}) if typeof(fsa.get("relations", {})) == TYPE_DICTIONARY else {}
					var frel_b: Dictionary = fsb.get("relations", {}) if typeof(fsb.get("relations", {})) == TYPE_DICTIONARY else {}
					frel_a[fb] = int(frel_a.get(fb, 0)) + 8
					frel_b[fa] = int(frel_b.get(fa, 0)) + 8
					fsa["relations"] = frel_a
					fsb["relations"] = frel_b
					world.faction_states[fa] = fsa
					world.faction_states[fb] = fsb
				_record_response(st, world, actor, "ally_factions", "联合%s与%s共同抗魔" % [world.get_faction_name(fa), world.get_faction_name(fb)], {"factions": [fa, fb]})
				return
	if actor.faction_id != "" and not active_list.is_empty():
		var fstate = world.faction_states.get(actor.faction_id, {})
		if typeof(fstate) == TYPE_DICTIONARY and rng.randf() < float(acfg.get("abandon_territory_chance", 0.25)):
			var ctrl: Array = fstate.get("controlled_regions", [])
			var removed: String = ""
			for rid3 in ctrl.duplicate():
				if rid3 == actor.location_id and regs.has(rid3):
					ctrl.erase(rid3)
					removed = str(rid3)
					break
			if removed != "":
				fstate["controlled_regions"] = ctrl
				fstate["abandoned_regions"] = (fstate.get("abandoned_regions", []) as Array) + [removed] if typeof(fstate.get("abandoned_regions", [])) == TYPE_ARRAY else [removed]
				world.faction_states[actor.faction_id] = fstate
				_record_response(st, world, actor, "abandon_territory", "放弃被污染的%s" % world.get_region_name(removed), {"region_id": removed, "faction_id": actor.faction_id})
				return
	# 7) 建立净化阵（需要净化灵晶）
	if actor.get_item_count("purification_crystal") > 0 and here_rc != null and rng.randf() < 0.45 * (0.6 + maxf(0.0, integrity)):
		var arrays: Array = st.get("purification_arrays", []) if typeof(st.get("purification_arrays", [])) == TYPE_ARRAY else []
		var has_array_here: bool = false
		for a in arrays:
			if typeof(a) == TYPE_DICTIONARY and str(a.get("region_id", "")) == actor.location_id and bool(a.get("active", true)):
				has_array_here = true
				break
		if not has_array_here:
			actor.add_item("purification_crystal", -1)
			add_purification_array(world, actor.location_id, actor.character_id, 1.0)
			_record_response(st, world, actor, "build_purification_array", "在%s布置净化阵" % world.get_region_name(actor.location_id), {"region_id": actor.location_id})
			actor.add_memory(int(world.world_time), "purification_array", "我在%s布置了一座净化阵。" % world.get_region_name(actor.location_id), 30)
			return
	# 8) 调查/压制：对污染源进行日常压制
	if not active_list.is_empty():
		var src3: CorruptionSource = active_list[rng.randi_range(0, active_list.size() - 1)]
		if src3 != null:
			var sup: float = float(acfg.get("source_suppression_reduction", 6.0)) * 0.5
			apply_pollution_change(world, -sup, "npc_suppress:" + src3.source_id, ctx, "%s尝试压制魔气" % actor.name)
			st["resistance_strength"] = float(st.get("resistance_strength", 0.0)) + 0.8
			_record_response(st, world, actor, "suppress_source", "压制%s魔气" % src3.source_id, {"source_id": src3.source_id})

static func _pick_corrupted_target(world: WorldInstance, actor: CharacterInstance, cc_map: Dictionary) -> CharacterInstance:
	# 优先师徒/亲友/同区域
	var best: CharacterInstance = null
	var best_score: float = -999.0
	for cid in world.candidate_host_ids:
		if cc_map.has(str(cid)):
			var ch: CharacterInstance = world.get_character(str(cid))
			if ch != null and ch.alive:
				return ch
	for cid in world.candidate_host_ids:
		var ch2: CharacterInstance = world.get_character(str(cid))
		if ch2 != null and ch2.alive and ch2.corruption_value > 0.0 and cid != actor.character_id:
			return ch2
	var host: CharacterInstance = world.get_host()
	if host != null and host.alive and host.corruption_value > 0.0 and host.character_id != actor.character_id:
		return host
	# 通过 corrupted_characters 索引找（只遍历被污染者，不扫描全部 NPC）
	var idx: int = 0
	for cid2 in cc_map.keys():
		idx += 1
		if idx > 12:
			break
		var target: CharacterInstance = world.get_character(str(cid2))
		if target == null or not target.alive or target.character_id == actor.character_id:
			continue
		var score: float = 0.0
		if target.location_id == actor.location_id:
			score += 2.0
		if target.master_id == actor.character_id or actor.master_id == target.character_id:
			score += 5.0
		if actor.relationships.has(target.character_id):
			score += 1.5
		if target.corruption_stage >= 3:
			score += 1.0
		if score > best_score:
			best_score = score
			best = target
	return best

static func add_purification_array(world: WorldInstance, region_id: String, builder_id: String, strength: float = 1.0) -> Dictionary:
	var st: Dictionary = ensure_state(world)
	var arrays: Array = st.get("purification_arrays", []) if typeof(st.get("purification_arrays", [])) == TYPE_ARRAY else []
	var arr: Dictionary = {"array_id": "array_%s_%d" % [world.world_id, arrays.size() + 1], "region_id": region_id, "builder_id": builder_id, "strength": maxf(0.5, strength), "active": true, "created_day": int(world.world_time)}
	arrays.append(arr)
	st["purification_arrays"] = arrays
	_touch_region(world, region_id, -2.0, "", true)
	_sync_flags(world, st)
	_emit_event(world, "corruption_purified", [builder_id] if builder_id != "" else [], region_id, {"array_id": arr["array_id"], "region_id": region_id}, {"region_name": world.get_region_name(region_id), "actor_name": world.get_character(builder_id).name if world.get_character(builder_id) != null else "义士"}, {}, _resolve_template(world, {}))
	return arr

static func _execute_crusade_battle(world: WorldInstance, actor: CharacterInstance, target: CharacterInstance, source: CorruptionSource, rng: RandomNumberGenerator, ctx: Dictionary) -> Dictionary:
	if world == null or actor == null or target == null or not actor.alive or not target.alive:
		return {"ok": false, "reason": "invalid"}
	if not world.active_battle.is_empty() or actor.in_battle or target.in_battle:
		return {"ok": false, "reason": "busy"}
	var cm = ctx.get("combat_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	var temp_cm: CombatManager = null
	if cm == null:
		temp_cm = CombatManager.new()
		cm = temp_cm
	var seed_value: int = rng.randi_range(1, 2000000000)
	var info: Dictionary = cm.start_battle(world, [actor.character_id], [target.character_id], {
		"seed": seed_value, "defer_resolution": false,
		"source": {"type": "corruption_crusade", "source_id": source.source_id if source != null else "", "world_id": world.world_id},
	})
	if temp_cm != null:
		temp_cm.free()
	if not bool(info.get("ok", false)):
		return {"ok": false, "reason": str(info.get("reason", "battle_failed"))}
	var winner_id: String = str(info.get("winner_id", ""))
	var loser_id: String = str(info.get("loser_id", ""))
	var out: Dictionary = {"ok": true, "battle_id": str(info.get("battle_id", "")), "winner_id": winner_id, "loser_id": loser_id, "outcome": str(info.get("battle_outcome", ""))}
	var tpl: WorldDefinition = _resolve_template(world, ctx)
	if winner_id == actor.character_id and not target.alive:
		# 讨伐成功：被侵蚀强者死亡，污染源解除（可能留有残余需净化）；人物历史保留（死于讨伐，不生成怪物替代）
		if source != null and source.is_effective():
			var sealed_res: Dictionary = seal_source(world, source.source_id, null, ctx, "crusade_victory")
			out["source_sealed"] = bool(sealed_res.get("success", false))
			out["reduction"] = float(sealed_res.get("reduction", 0.0))
		st_add_event(world, "corruption_purified", [actor.character_id, target.character_id], target.location_id, {"reason": "crusade", "target_id": target.character_id, "actor_id": actor.character_id}, {"actor_name": actor.name, "target_name": target.name, "region_name": world.get_region_name(target.location_id)}, ctx, tpl)
		actor.add_memory(int(world.world_time), "crusade_victory", "我讨伐了被魔气侵蚀的%s，终结了这场灾祸。" % target.name, 30)
	else:
		st_add_event(world, "corruption_combat_phase", [actor.character_id, target.character_id], target.location_id, {"reason": "crusade_failed", "winner_id": winner_id, "loser_id": loser_id}, {"actor_name": actor.name, "target_name": target.name, "region_name": world.get_region_name(target.location_id)}, ctx, tpl)
	if tpl != null:
		pass
	return out

static func st_add_event(world: WorldInstance, event_type: String, participants: Array, location_id: String, changes: Dictionary, params: Dictionary, ctx: Dictionary, template = null) -> Dictionary:
	return _emit_event(world, event_type, participants, location_id, changes, params, ctx, template)

# ---------------------------------------------------------------------------
# 宿主污染状态、警告、拒绝建议、堕魔、净化
# ---------------------------------------------------------------------------

static func _tracked_host(world: WorldInstance, st: Dictionary = {}) -> CharacterInstance:
	if world == null:
		return null
	var state: Dictionary = st if not st.is_empty() else ensure_state(world)
	var hid: String = str(state.get("host_tracking_id", ""))
	if hid != "":
		var c: CharacterInstance = world.get_character(hid)
		if c != null:
			return c
	var host: CharacterInstance = world.get_host()
	if host != null:
		state["host_tracking_id"] = host.character_id
		return host
	# 没有已投放系统宿主时，用第一位候选宿主作为世界内主要宿主（用于污染统计/剧情触发）
	for cid in world.candidate_host_ids:
		var ch: CharacterInstance = world.get_character(str(cid))
		if ch != null and ch.alive:
			state["host_tracking_id"] = ch.character_id
			return ch
	return null

static func _ensure_tracked_host(world: WorldInstance, st: Dictionary) -> CharacterInstance:
	var existing: CharacterInstance = _tracked_host(world, st)
	if existing != null:
		st["host_tracking_id"] = existing.character_id
	return existing

static func _check_tracked_host_dead(world: WorldInstance, st: Dictionary, ctx: Dictionary) -> void:
	var host: CharacterInstance = _tracked_host(world, st)
	if host == null:
		return
	if not host.alive and str(st.get("host_outcome", "")) != "host_dead":
		st["host_outcome"] = "host_dead"
		st["endings"]["host"] = "host_dead"
		if typeof(st.get("endings_history", null)) != TYPE_ARRAY:
			st["endings_history"] = []
		(st["endings_history"] as Array).append({"type": "host", "ending": "host_dead", "day": int(world.world_time), "character_id": host.character_id})
		_emit_event(world, "world_endings", [host.character_id], host.location_id, {"host_outcome": "host_dead", "world_outcome": str(st.get("world_outcome", ""))}, {"world_name": world.name, "world_ending": world_ending_name(str(st.get("world_outcome", ""))), "host_ending": host_ending_name("host_dead")}, ctx, _resolve_template(world, ctx))

static func on_character_corruption_changed(world: WorldInstance, character: CharacterInstance, old_stage: int, new_stage: int, ctx: Dictionary = {}) -> void:
	if world == null or character == null:
		return
	var st: Dictionary = ensure_state(world)
	var tracked: CharacterInstance = _tracked_host(world, st)
	var hcfg: Dictionary = get_config().get("host", {}) if typeof(get_config().get("host", {})) == TYPE_DICTIONARY else {}
	if tracked != null and tracked.character_id == character.character_id:
		var warn_stage: int = int(hcfg.get("warning_stage", 2))
		if new_stage >= warn_stage and not bool(st.get("warning_issued", false)):
			st["warning_issued"] = true
			_emit_event(world, "host_corruption_warning", [character.character_id], character.location_id, {
				"world_day": int(world.world_time), "value": character.corruption_value, "stage": new_stage,
			}, {"host_name": character.name, "value": int(round(character.corruption_value)), "stage_name": CharacterCorruption.stage_name(new_stage), "world_name": world.name}, ctx, _resolve_template(world, ctx))
			character.add_memory(int(world.world_time), "corruption_warning", "系统警告：魔气正在侵蚀我（%d / 100），必须尽快找到净化之法。" % int(round(character.corruption_value)), 30)
			_add_system_comm(world, "system", "【警告】宿主%s已被魔气侵蚀至 %d，进入「%s」阶段。" % [character.name, int(round(character.corruption_value)), CharacterCorruption.stage_name(new_stage)])
		if new_stage >= int(hcfg.get("purification_quest_stage", 2)) and (st.get("purification_quest", {}) as Dictionary).is_empty():
			st["purification_quest"] = {
				"quest_id": "purify_host_%s" % world.world_id, "host_id": character.character_id,
				"title": "净化宿主魔气", "target_value": float(hcfg.get("purification_target", 100.0)),
				"start_value": float(character.corruption_value), "status": "active", "started_day": int(world.world_time),
				"rewards": {"faith": 60}, "source": "host_corruption",
			}
			_emit_event(world, "purification_quest", [character.character_id], character.location_id, {
				"quest_id": st["purification_quest"]["quest_id"], "target": "host_purification",
			}, {"host_name": character.name, "world_name": world.name}, ctx, _resolve_template(world, ctx))
		if new_stage >= int(hcfg.get("advice_refuse_stage", 3)):
			character.host_corruption_refused_advice = true
		if float(character.corruption_value) >= float(hcfg.get("fallen_value", 100.0)):
			_force_host_fall(world, st, character, ctx)
		elif character.corruption_value > 0.0 and str(st.get("host_outcome", "")) == "":
			st["host_outcome"] = "host_polluted"

static func _force_host_fall(world: WorldInstance, st: Dictionary, host: CharacterInstance, ctx: Dictionary) -> void:
	if host == null:
		return
	host.corruption_value = 100.0
	host.corruption_stage = 5
	host.purification_state = "fallen"
	host.demon_fallen = true
	host.system_suspended = true
	st["host_outcome"] = "host_fallen"
	st["crisis_state"] = "host_fallen"
	if typeof(st.get("endings_history", null)) != TYPE_ARRAY:
		st["endings_history"] = []
	(st["endings_history"] as Array).append({"type": "host", "ending": "host_fallen", "day": int(world.world_time), "character_id": host.character_id})
	st["endings"]["host"] = "host_fallen"
	host.add_memory(int(world.world_time), "host_fallen", "我彻底堕入魔道。但我仍记得自己是谁、从何而来，也记得与系统的契约。", 40)
	_add_system_comm(world, "system", "【失控】宿主%s已完全堕魔。系统绑定保留，任务奖励暂停；可通过净化/救援事件尝试挽回。" % host.name)
	_emit_event(world, "host_fallen", [host.character_id], host.location_id, {"host_id": host.character_id, "value": 100.0, "system_suspended": true}, {"host_name": host.name, "world_name": world.name}, ctx, _resolve_template(world, ctx))

static func host_refuses_advice(world: WorldInstance, host: CharacterInstance = null, ctx: Dictionary = {}) -> bool:
	if world == null:
		return false
	var st: Dictionary = ensure_state(world)
	var target: CharacterInstance = host if host != null else _tracked_host(world, st)
	if target == null:
		return false
	var hcfg: Dictionary = get_config().get("host", {}) if typeof(get_config().get("host", {})) == TYPE_DICTIONARY else {}
	if target.corruption_stage < int(hcfg.get("advice_refuse_stage", 3)):
		return false
	# 可能拒绝主神建议：污染越深越倾向拒绝
	var chance: float = clampf(0.35 + (target.corruption_value - 50.0) / 120.0, 0.25, 0.9)
	if target.host_corruption_refused_advice:
		chance = 1.0
	if chance >= 1.0 or target.corruption_stage >= 4:
		if not target.pending_advice.is_empty():
			target.pending_advice["refused"] = true
			target.pending_advice["refused_day"] = int(world.world_time)
		target.host_corruption_refused_advice = true
		st["host_refused_advice"] = true
		_emit_event(world, "host_corruption_warning", [target.character_id], target.location_id, {"refused_advice": true, "stage": target.corruption_stage, "value": target.corruption_value}, {"host_name": target.name, "value": int(round(target.corruption_value)), "stage_name": CharacterCorruption.stage_name(target.corruption_stage), "world_name": world.name}, ctx, _resolve_template(world, ctx))
		target.add_memory(int(world.world_time), "advice_refused", "主神的建议让我烦躁。我不愿再听从——这是我的路。", 30)
		return true
	return false

static func on_character_purified(world: WorldInstance, character: CharacterInstance, before_value: float, ctx: Dictionary = {}) -> void:
	if world == null or character == null:
		return
	var st: Dictionary = ensure_state(world)
	var tracked: CharacterInstance = _tracked_host(world, st)
	if tracked == null or tracked.character_id != character.character_id:
		return
	if character.corruption_value <= 0.0:
		st["host_outcome"] = "host_saved"
		st["endings"]["host"] = "host_saved"
		if typeof(st.get("endings_history", null)) != TYPE_ARRAY:
			st["endings_history"] = []
		(st["endings_history"] as Array).append({"type": "host", "ending": "host_saved", "day": int(world.world_time), "character_id": character.character_id})
		var pq: Dictionary = st.get("purification_quest", {})
		if typeof(pq) == TYPE_DICTIONARY and not pq.is_empty() and str(pq.get("status", "")) == "active":
			pq["status"] = "completed"
			pq["completed_day"] = int(world.world_time)
			st["purification_quest"] = pq
		_emit_event(world, "host_purified", [character.character_id], character.location_id, {"host_id": character.character_id, "before": before_value, "after": character.corruption_value, "host_outcome": "host_saved"}, {"host_name": character.name, "world_name": world.name}, ctx, _resolve_template(world, ctx))
		character.add_memory(int(world.world_time), "host_purified", "魔气终于散尽。被侵蚀的记忆没有消失，它们成为了我的一部分。", 40)
	elif character.demon_fallen and character.corruption_value < 100.0:
		character.demon_fallen = false
		character.system_suspended = false
		st["host_outcome"] = "host_polluted"
	else:
		if str(st.get("host_outcome", "")) == "" or str(st.get("host_outcome", "")) == "host_fallen":
			st["host_outcome"] = "host_polluted"

static func _add_system_comm(world: WorldInstance, speaker: String, text: String) -> void:
	if world == null:
		return
	if typeof(world.system_communications) != TYPE_ARRAY:
		world.system_communications = []
	world.system_communications.append({"day": int(world.world_time), "speaker": speaker, "text": text, "kind": "corruption"})
	while world.system_communications.size() > 120:
		world.system_communications.pop_front()

## 后续救援/净化堕魔宿主（0.8 接口；0.7 提供可调用的真实结算）。
static func rescue_fallen_host(world: WorldInstance, amount: float, method: String, ctx: Dictionary = {}) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "invalid_world"}
	var st: Dictionary = ensure_state(world)
	var host: CharacterInstance = _tracked_host(world, st)
	if host == null or not host.alive:
		return {"ok": false, "reason": "no_host"}
	if not host.demon_fallen and host.corruption_stage < 4:
		return {"ok": false, "reason": "not_fallen"}
	var res: Dictionary = CharacterCorruption.purify(world, host, amount, method, ctx)
	if host.corruption_value < 100.0:
		host.demon_fallen = false
		host.system_suspended = false
	if host.corruption_value <= 0.0:
		st["host_outcome"] = "host_saved"
	else:
		st["host_outcome"] = "host_polluted"
	st["rescue_interface"]["last_rescue_day"] = int(world.world_time)
	st["rescue_interface"]["last_method"] = method
	return {"ok": true, "result": res, "host_outcome": st.get("host_outcome", "")}

static func purge_fallen_host(world: WorldInstance, ctx: Dictionary = {}) -> Dictionary:
	return rescue_fallen_host(world, 100.0, "purge_projection", ctx)

# ---------------------------------------------------------------------------
# 世界结局与沦陷
# ---------------------------------------------------------------------------

static func world_ending_name(outcome: String) -> String:
	var names: Dictionary = {"purified": "成功净化", "sealed": "暂时封印", "evacuated": "成功撤离", "collapsed": "世界崩溃", "joint_resistance": "联合抵抗", "": "未结算"}
	return str(names.get(outcome, outcome))

static func host_ending_name(outcome: String) -> String:
	var names: Dictionary = {"host_saved": "宿主获救", "host_sealed": "宿主被封印", "host_dead": "宿主战死", "host_fallen": "宿主堕魔", "host_polluted": "宿主受污染", "": "未结算"}
	return str(names.get(outcome, outcome))

static func _evaluate_world_outcome(world: WorldInstance, ctx: Dictionary = {}) -> void:
	if world == null:
		return
	var st: Dictionary = ensure_state(world)
	var cur: String = str(st.get("world_outcome", ""))
	if cur in ["collapsed", "evacuated", "joint_resistance"]:
		return
	var active_n: int = _active_source_dicts(st).size()
	var value: float = float(st.get("corruption_value", 0.0))
	var new_outcome: String = ""
	if active_n == 0 and value <= 0.0:
		new_outcome = "purified"
	elif active_n == 0 and value > 0.0:
		new_outcome = "sealed"
	elif value > 0.0 and active_n > 0:
		return
	if new_outcome == "" or new_outcome == cur:
		return
	# 联合抵抗：存在合作记录且世界净化/封印成功
	var joint_flag: bool = bool(st.get("joint_resistance_achieved", false))
	if new_outcome in ["purified", "sealed"] and (int(st.get("cooperation_count", 0)) >= 2 or joint_flag) and (float(st.get("resistance_strength", 0.0)) >= 8.0 or joint_flag):
		new_outcome = "joint_resistance"
	st["world_outcome"] = new_outcome
	st["crisis_state"] = "" if new_outcome != "sealed" else "sealed"
	st["endings"]["world"] = new_outcome
	if typeof(st.get("endings_history", null)) != TYPE_ARRAY:
		st["endings_history"] = []
	(st["endings_history"] as Array).append({"type": "world", "ending": new_outcome, "day": int(world.world_time), "value": value})
	if new_outcome == "purified":
		st["rescue_interface"]["available"] = false
	_sync_flags(world, st)
	var ending_event: String = "world_endings"
	if new_outcome == "purified":
		ending_event = "corruption_purified"
	_emit_event(world, ending_event, [], "", {"world_outcome": new_outcome, "host_outcome": str(st.get("host_outcome", "")), "value": value}, {"world_name": world.name, "world_ending": world_ending_name(new_outcome), "host_ending": host_ending_name(str(st.get("host_outcome", "")))}, ctx, _resolve_template(world, ctx))

static func set_world_outcome(world: WorldInstance, outcome: String, ctx: Dictionary = {}, reason: String = "") -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_state(world)
	if outcome == "collapsed":
		return collapse_world(world, ctx, reason)
	var valid: Array = get_config().get("world_endings", [])
	if not valid.is_empty() and not valid.has(outcome):
		return {"ok": false, "reason": "invalid_outcome"}
	st["world_outcome"] = outcome
	st["endings"]["world"] = outcome
	if typeof(st.get("endings_history", null)) != TYPE_ARRAY:
		st["endings_history"] = []
	(st["endings_history"] as Array).append({"type": "world", "ending": outcome, "day": int(world.world_time), "reason": reason})
	_sync_flags(world, st)
	_emit_event(world, "world_endings", [], "", {"world_outcome": outcome, "host_outcome": str(st.get("host_outcome", "")), "reason": reason}, {"world_name": world.name, "world_ending": world_ending_name(outcome), "host_ending": host_ending_name(str(st.get("host_outcome", "")))}, ctx, _resolve_template(world, ctx))
	return {"ok": true, "world_outcome": outcome}

## 成功撤离：人物与历史保留，世界进入撤离结局。
static func evacuate_world(world: WorldInstance, ctx: Dictionary = {}, reason: String = "evacuation") -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_state(world)
	if str(st.get("world_outcome", "")) == "collapsed":
		return {"ok": false, "reason": "collapsed"}
	var res: Dictionary = set_world_outcome(world, "evacuated", ctx, reason)
	if bool(res.get("ok", false)):
		var host: CharacterInstance = _tracked_host(world, st)
		if host != null and host.alive:
			_add_system_comm(world, "system", "世界「%s」完成撤离，幸存者保留了完整记忆与历史。" % [world.name])
	return res

static func collapse_world(world: WorldInstance, ctx: Dictionary = {}, reason: String = "corruption_100") -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_state(world)
	if str(st.get("world_outcome", "")) == "collapsed":
		return {"ok": true, "already_collapsed": true, "world_outcome": "collapsed"}
	st["corruption_value"] = 100.0
	st["corruption_stage"] = 5
	st["world_outcome"] = "collapsed"
	st["crisis_state"] = "collapsed"
	st["endings"]["world"] = "collapsed"
	if typeof(st.get("endings_history", null)) != TYPE_ARRAY:
		st["endings_history"] = []
	(st["endings_history"] as Array).append({"type": "world", "ending": "collapsed", "day": int(world.world_time), "reason": reason})
	st["rescue_interface"]["available"] = true
	st["rescue_interface"]["archived_day"] = int(world.world_time)
	world.world_flags["world_state"] = WorldInstance.WORLD_STATE_COLLAPSED
	world.world_flags["demon_corruption"] = true
	world.world_flags["world_disaster"] = true
	world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	# 结束未完成任务、处理玩家预留资源（QuestManager 实现）
	var qm = ctx.get("quest_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	var quest_result: Dictionary = {}
	if qm != null and qm.has_method("handle_world_collapse"):
		quest_result = qm.handle_world_collapse(world, ctx)
	# 归档并释放投射门连接名额；保留最终存档与救援接口
	var wm = ctx.get("world_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	if wm != null and wm.has_method("archive_world"):
		wm.archive_world(world.world_id, "collapsed", "corruption_100")
	else:
		world.connection_state = "archived"
	_emit_event(world, "world_collapsed", [], "", {"world_id": world.world_id, "reason": reason, "quest_result": quest_result}, {"world_name": world.name, "world_ending": world_ending_name("collapsed"), "host_ending": host_ending_name(str(st.get("host_outcome", "")))}, ctx, _resolve_template(world, ctx))
	_add_system_comm(world, "system", "【世界崩溃】「%s」已被天魔污染吞没。该世界已归档，未完成任务已按规则处理，预留资源已结算，投射门名额已释放。" % world.name)
	st["archive_snapshot"] = {"world_id": world.world_id, "world_name": world.name, "day": int(world.world_time), "stars": world.stars, "template_id": world.template_id, "world_outcome": "collapsed", "host_outcome": str(st.get("host_outcome", "")), "quest_result": quest_result.duplicate(true)}
	return {"ok": true, "world_outcome": "collapsed", "archived": true, "quest_result": quest_result, "rescue_interface": st["rescue_interface"].duplicate(true)}

# ---------------------------------------------------------------------------
# 工具
# ---------------------------------------------------------------------------

static func _resolve_template(world: WorldInstance, ctx: Dictionary) -> WorldDefinition:
	if typeof(ctx) == TYPE_DICTIONARY:
		var wm = ctx.get("world_manager", null)
		if wm != null and wm.has_method("get_world_definition"):
			var d = wm.get_world_definition(world)
			if d is WorldDefinition:
				return d
	if world == null:
		return null
	# 读取 worlds.json 首个匹配模板（无上下文时用于事件模板格式化）
	if FileAccess.file_exists("res://data/worlds.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/worlds.json"))
		if typeof(parsed) == TYPE_DICTIONARY:
			var templates = parsed.get("templates", [])
			if typeof(templates) == TYPE_ARRAY:
				for raw in templates:
					if typeof(raw) == TYPE_DICTIONARY and str(raw.get("template_id", "")) == world.template_id:
						return WorldDefinition.from_dict(raw)
				if not templates.is_empty() and typeof(templates[0]) == TYPE_DICTIONARY:
					return WorldDefinition.from_dict(templates[0])
	return null

static func _emit_event(world: WorldInstance, event_type: String, participants: Array, location_id: String, changes: Dictionary, params: Dictionary, ctx: Dictionary, template = null) -> Dictionary:
	if world == null:
		return {}
	var em = ctx.get("event_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	if em != null and em.has_method("record_event"):
		var tpl: WorldDefinition = template if template is WorldDefinition else _resolve_template(world, ctx)
		var ev = em.record_event(world, event_type, participants, location_id, changes, params, tpl)
		return ev if typeof(ev) == TYPE_DICTIONARY else {}
	return {}

static func get_summary(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_state(world)
	var active: Array = []
	for s in get_active_sources(world):
		active.append({"source_id": s.source_id, "source_type": s.source_type, "region_id": s.region_id, "strength": s.strength, "region_name": world.get_region_name(s.region_id)})
	return {
		"value": float(st.get("corruption_value", 0.0)), "stage": int(st.get("corruption_stage", 0)),
		"stage_name": stage_name(int(st.get("corruption_stage", 0))),
		"active_sources": active, "sealed_count": (st.get("sealed_sources", []) as Array).size(),
		"corrupted_regions": (st.get("corrupted_regions", {}) as Dictionary).size(),
		"corrupted_characters": (st.get("corrupted_characters", {}) as Dictionary).size(),
		"purification_progress": float(st.get("purification_progress", 0.0)),
		"resistance_strength": float(st.get("resistance_strength", 0.0)),
		"crisis_state": str(st.get("crisis_state", "")), "world_outcome": str(st.get("world_outcome", "")),
		"world_outcome_name": world_ending_name(str(st.get("world_outcome", ""))),
		"host_outcome": str(st.get("host_outcome", "")), "host_outcome_name": host_ending_name(str(st.get("host_outcome", ""))),
		"purification_quest": (st.get("purification_quest", {}) as Dictionary).duplicate(true) if typeof(st.get("purification_quest", {})) == TYPE_DICTIONARY else {},
	}
