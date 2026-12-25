class_name IntelManager
extends RefCounted
## 世界情报隔离层：真实状态保存在世界对象，玩家可见情报单独保存（world.intel_state）。
## 无圣天眼：仅基础信息/星级/公开修为/有限异常迹象；有圣天眼：深层情报（势力/关系/控制区域/强者/其他宿主/污染/线索/机缘）。
## 所有情报带 confidence（confirmed/suspected/unknown）、source、observed_day；不编造未发生事实或未来隐藏目标。

const CONFIDENCE_CONFIRMED := "confirmed"
const CONFIDENCE_SUSPECTED := "suspected"
const CONFIDENCE_UNKNOWN := "unknown"

static func confidence_label(c: String) -> String:
	match c:
		CONFIDENCE_CONFIRMED:
			return "已确认"
		CONFIDENCE_SUSPECTED:
			return "疑似"
		_:
			return "未知"

static func _deep_enabled() -> bool:
	return ArtifactManager.owns("heavenly_eye")

static func default_world_intel(world: WorldInstance) -> Dictionary:
	var st: Dictionary = {
		"_v": 1, "deep_unlocked": false, "deep_reason": "", "deep_observed_day": -1,
		"basic": {}, "major_factions": {}, "faction_relations": {}, "controlled_regions": {},
		"observed_strong": {}, "identified_hosts": {}, "world_corruption": {},
		"discovered_polluted_regions": {}, "corrupted_strong_clues": {}, "special_opportunities": {},
		"anomaly_signs": [], "source_notes": [],
	}
	if world != null:
		st["basic"] = _build_basic(world)
		st["world_corruption"] = _unknown_corruption()
	return st

static func _unknown_corruption() -> Dictionary:
	return {"known": false, "confidence": CONFIDENCE_UNKNOWN, "stage_name": "未知", "value": null, "stage": null, "source": "", "observed_day": -1, "detail": "尚未获得可靠情报"}

static func _build_basic(world: WorldInstance) -> Dictionary:
	var public_cultivation: Array = []
	# 公开修为：势力首领、候选宿主等公开人物的姓名/境界/流派（不包含隐藏状态）
	var ids: Array = []
	for fid in world.factions:
		if typeof(fid) == TYPE_DICTIONARY and str(fid.get("leader_character_id", "")) != "":
			var lid: String = str(fid.get("leader_character_id", ""))
			if not ids.has(lid):
				ids.append(lid)
	for cid in world.candidate_host_ids:
		if not ids.has(str(cid)):
			ids.append(str(cid))
	for cid2 in ids:
		var ch: CharacterInstance = world.get_character(str(cid2))
		if ch == null or not ch.alive:
			continue
		var realm_name: String = world.get_realm_name(ch.realm)
		public_cultivation.append({
			"character_id": ch.character_id, "name": ch.name, "realm": ch.realm,
			"realm_name": realm_name,
			"school": ch.get_school_name() if ch.has_method("get_school_name") else ch.combat_school,
			"social_status": ch.social_status, "faction_id": ch.faction_id, "faction_name": world.get_faction_name(ch.faction_id),
			"confidence": CONFIDENCE_CONFIRMED, "source": "公开名录", "observed_day": int(world.world_time),
		})
	var def: WorldDefinition = _resolve_def(world)
	var template_name: String = def.display_name if def != null else world.template_id
	var archetype: String = ""
	if def != null:
		archetype = str(def.get_template_traits().get("archetype", ""))
	return {
		"world_id": world.world_id, "world_name": world.name, "stars": world.stars,
		"star_name": StarConfig.star_name(world.stars),
		"template_id": world.template_id, "template_name": template_name, "archetype": archetype,
		"public_cultivation": public_cultivation,
		"public_cultivation_summary": _cultivation_summary(world),
		"observed_day": int(world.world_time),
	}

static func _cultivation_summary(world: WorldInstance) -> Dictionary:
	var counts: Dictionary = {}
	var total: int = 0
	for c in world.characters:
		if c is CharacterInstance and c.alive:
			total += 1
			var r: int = c.realm
			counts[str(r)] = int(counts.get(str(r), 0)) + 1
	# 全界修士人口：世界不是只有二十名“在册人物”，普通修士以确定性统计口径呈现（低境多、高境少）。
	var stars: int = clampi(int(world.stars), 1, 5)
	var seed_hash: int = absi(hash(str(world.seed) + "|" + str(world.world_id) + "|population"))
	# 星级越高，全界修士越多：按星级几何放大（1→2.4→5.5→13→32 倍），星级差距一眼可见
	var star_factors: Array = [1.0, 2.4, 5.5, 13.0, 32.0]
	var star_factor: float = float(star_factors[clampi(stars, 1, 5) - 1])
	var base_total: int = int(round(float(900 + seed_hash % 600) * star_factor))
	var growth: int = 1 + int(maxi(0, world.world_time)) / 720
	var world_total_target: int = base_total * growth
	var limit: int = clampi(world.get_realm_limit(), 1, 8)
	var weights: Array = [0.56, 0.25, 0.11, 0.05, 0.02, 0.007, 0.0025, 0.0005]
	var weight_sum: float = 0.0
	for i in range(limit + 1):
		weight_sum += float(weights[mini(i, weights.size() - 1)])
	var world_counts: Dictionary = {}
	var world_total: int = 0
	for i in range(limit + 1):
		var share: float = float(weights[mini(i, weights.size() - 1)]) / maxf(0.0001, weight_sum)
		var n: int = maxi(1, int(round(float(world_total_target) * share)))
		world_counts[str(i)] = n
		world_total += n
	return {"total_alive": total, "by_realm": counts, "world_cultivators": world_total, "world_by_realm": world_counts}

static func _resolve_def(world: WorldInstance) -> WorldDefinition:
	if world == null:
		return null
	if FileAccess.file_exists("res://data/worlds.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/worlds.json"))
		if typeof(parsed) == TYPE_DICTIONARY:
			var templates = parsed.get("templates", [])
			if typeof(templates) == TYPE_ARRAY:
				for raw in templates:
					if typeof(raw) == TYPE_DICTIONARY and str(raw.get("template_id", "")) == world.template_id:
						return WorldDefinition.from_dict(raw)
	return null

static func ensure_world_intel(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	if typeof(world.intel_state) != TYPE_DICTIONARY or int((world.intel_state as Dictionary).get("_v", 0)) != 1:
		world.intel_state = default_world_intel(world)
	else:
		var st: Dictionary = world.intel_state
		var def: Dictionary = default_world_intel(world)
		for k in def:
			if not st.has(k):
				st[k] = def[k]
	world.intel_state["basic"] = _build_basic(world)
	return world.intel_state

static func refresh_all_worlds(world_manager, game_state = null, reason: String = "") -> int:
	if world_manager == null:
		return 0
	var count: int = 0
	var worlds: Array = []
	if world_manager.has_method("get_connected_worlds"):
		worlds.append_array(world_manager.get_connected_worlds())
	if world_manager.has_method("get_candidate_worlds"):
		worlds.append_array(world_manager.get_candidate_worlds())
	if world_manager.has_method("get_archived_worlds"):
		worlds.append_array(world_manager.get_archived_worlds())
	for w in worlds:
		if w is WorldInstance:
			refresh_world_intel(w, game_state, reason)
			count += 1
	return count

static func refresh_world_intel(world: WorldInstance, game_state = null, reason: String = "") -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_world_intel(world)
	if not _deep_enabled() and not bool(st.get("deep_unlocked", false)):
		# 深层情报锁定：清空任何深层数据，避免旧档/调试字段泄露
		st["deep_unlocked"] = false
		st["major_factions"] = {}
		st["faction_relations"] = {}
		st["controlled_regions"] = {}
		st["observed_strong"] = {}
		st["identified_hosts"] = {}
		st["world_corruption"] = _unknown_corruption()
		st["discovered_polluted_regions"] = {}
		st["corrupted_strong_clues"] = {}
		st["special_opportunities"] = {}
		return st
	var obs_day: int = int(world.world_time)
	var src: String = "圣天眼观测" if _deep_enabled() else "既有情报"
	st["deep_unlocked"] = true
	st["deep_reason"] = reason if reason != "" else "获得圣天眼"
	st["deep_observed_day"] = obs_day
	# 1) 主要势力、关系、控制区域
	var major: Dictionary = {}
	var controlled: Dictionary = {}
	var faction_ids: Array = []
	for f in world.factions:
		if typeof(f) != TYPE_DICTIONARY:
			continue
		var fid: String = str(f.get("faction_id", ""))
		if fid == "":
			continue
		faction_ids.append(fid)
		var fstate = world.faction_states.get(fid, {})
		var fs: Dictionary = fstate if typeof(fstate) == TYPE_DICTIONARY else {}
		var ctrl: Array = []
		for rid in fs.get("controlled_regions", []):
			if not ctrl.has(str(rid)):
				ctrl.append(str(rid))
		for region in world.regions:
			if typeof(region) == TYPE_DICTIONARY and str(region.get("faction_id", region.get("owner_faction_id", ""))) == fid:
				var rid2: String = str(region.get("region_id", ""))
				if rid2 != "" and not ctrl.has(rid2):
					ctrl.append(rid2)
		var total_res: int = 0
		var resd = fs.get("resources", {})
		if typeof(resd) == TYPE_DICTIONARY:
			for rk in resd:
				total_res += int(resd[rk])
		major[fid] = {
			"faction_id": fid, "name": str(f.get("name", fid)), "description": str(f.get("description", "")),
			"leader_id": str(fs.get("leader_id", f.get("leader_character_id", ""))),
			"leader_name": _char_name(world, str(fs.get("leader_id", f.get("leader_character_id", "")))),
			"controlled_regions": ctrl, "reputation": int(fs.get("reputation", 0)), "resource_total": total_res,
			"confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
		}
		for rid3 in ctrl:
			controlled[str(rid3)] = {"region_id": str(rid3), "region_name": world.get_region_name(str(rid3)), "faction_id": fid, "faction_name": str(f.get("name", fid)), "confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day}
	var rels: Dictionary = {}
	for i in range(faction_ids.size()):
		for j in range(i + 1, faction_ids.size()):
			var fa: String = str(faction_ids[i])
			var fb: String = str(faction_ids[j])
			var fsa = world.faction_states.get(fa, {})
			var rel_val: int = 0
			if typeof(fsa) == TYPE_DICTIONARY and typeof(fsa.get("relations", null)) == TYPE_DICTIONARY:
				rel_val = int(fsa.get("relations", {}).get(fb, 0))
			var key: String = fa + "|" + fb if fa < fb else fb + "|" + fa
			rels[key] = {"a": fa, "a_name": world.get_faction_name(fa), "b": fb, "b_name": world.get_faction_name(fb), "relation": rel_val, "confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day}
	st["major_factions"] = major
	st["controlled_regions"] = controlled
	st["faction_relations"] = rels
	# 2) 观测到的重要强者（按境界/声望取样，不暴露隐藏目标）
	var strong_scored: Array = []
	for c in world.characters:
		if not (c is CharacterInstance) or not c.alive:
			continue
		var is_host: bool = c.system_id != "" or c.is_competitor
		var is_leader: bool = c.social_status == "leader" or c.social_status == "elder"
		if not (is_host or is_leader or c.realm >= maxi(2, world.get_realm_limit() - 2)):
			continue
		strong_scored.append({"id": c.character_id, "score": c.realm * 100 + c.reputation + (50 if is_host else 0) + int(c.cultivation_progress) / 10})
	strong_scored.sort_custom(func(a, b):
		if is_equal_approx(float(a["score"]), float(b["score"])):
			return str(a["id"]) < str(b["id"])
		return float(a["score"]) > float(b["score"])
	)
	var observed: Dictionary = {}
	var max_obs: int = 12
	for i in range(mini(max_obs, strong_scored.size())):
		var cid: String = str(strong_scored[i]["id"])
		var ch: CharacterInstance = world.get_character(cid)
		if ch == null:
			continue
		observed[cid] = {
			"character_id": cid, "name": ch.name, "realm": ch.realm, "realm_name": world.get_realm_name(ch.realm),
			"faction_id": ch.faction_id, "faction_name": world.get_faction_name(ch.faction_id),
			"school": ch.get_school_name() if ch.has_method("get_school_name") else ch.combat_school,
			"social_status": ch.social_status, "reputation": ch.reputation,
			"confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
		}
	st["observed_strong"] = observed
	# 3) 已识别其他系统宿主（竞争宿主）
	var hosts: Dictionary = {}
	for ch2 in world.get_competitor_hosts():
		if ch2 == null:
			continue
		var known_sys: Array = []
		for ks in ch2.known_systems:
			if typeof(ks) == TYPE_DICTIONARY:
				known_sys.append(ks.duplicate(true))
			elif typeof(ks) == TYPE_STRING:
				known_sys.append(str(ks))
		hosts[ch2.character_id] = {
			"character_id": ch2.character_id, "name": ch2.name, "realm": ch2.realm, "realm_name": world.get_realm_name(ch2.realm),
			"faction_id": ch2.faction_id, "faction_name": world.get_faction_name(ch2.faction_id),
			"is_competitor": true, "competitor_type": "系统宿主",
			"known_systems": known_sys, "confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
		}
	st["identified_hosts"] = hosts
	# 4) 世界污染等级、已发现污染区域、被侵蚀强者线索
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	var val: float = float(cst.get("corruption_value", 0.0))
	var stage: int = int(cst.get("corruption_stage", 0))
	st["world_corruption"] = {
		"known": true, "value": val, "stage": stage, "stage_name": CorruptionManager.stage_name(stage),
		"confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
		"detail": "污染值 %d / 100" % int(round(val)),
	}
	var poll_regions: Dictionary = {}
	var regs: Dictionary = cst.get("corrupted_regions", {}) if typeof(cst.get("corrupted_regions", {})) == TYPE_DICTIONARY else {}
	for rid4 in regs.keys():
		var rc: RegionCorruption = RegionCorruption.from_any(regs[rid4])
		if rc == null or rc.value <= 0.0:
			continue
		poll_regions[str(rid4)] = {
			"region_id": str(rid4), "region_name": world.get_region_name(str(rid4)),
			"value": rc.value, "stage": rc.stage, "stage_name": CorruptionManager.stage_name(rc.stage),
			"source_ids": rc.source_ids.duplicate(), "confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
		}
	st["discovered_polluted_regions"] = poll_regions
	var clues: Dictionary = {}
	var cc_map: Dictionary = cst.get("corrupted_characters", {}) if typeof(cst.get("corrupted_characters", {})) == TYPE_DICTIONARY else {}
	for cid3 in cc_map.keys():
		var ch3: CharacterInstance = world.get_character(str(cid3))
		if ch3 == null or not ch3.alive or ch3.corruption_stage < 2:
			continue
		clues[str(cid3)] = {
			"character_id": str(cid3), "name": ch3.name, "stage": ch3.corruption_stage,
			"stage_name": CharacterCorruption.stage_name(ch3.corruption_stage),
			"value": ch3.corruption_value, "region_id": ch3.location_id, "region_name": world.get_region_name(ch3.location_id),
			"clue": "已被魔气侵蚀，可能成为污染源", "confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
		}
	st["corrupted_strong_clues"] = clues
	# 5) 特殊机缘线索（真实存在的秘境/唯一机会，仅已发生）
	var opps: Dictionary = {}
	var comp_state: Dictionary = world.competition_state if typeof(world.competition_state) == TYPE_DICTIONARY else {}
	var oc = comp_state.get("opportunities", null)
	if typeof(oc) == TYPE_DICTIONARY:
		for oid in oc.keys():
			if typeof(oc[oid]) != TYPE_DICTIONARY:
				continue
			var opp: Dictionary = oc[oid]
			if bool(opp.get("claimed", false)):
				continue
			opps[str(oid)] = {
				"opportunity_id": str(oid), "name": str(opp.get("name", opp.get("opportunity_id", "机缘"))),
				"region_id": str(opp.get("region_id", "")), "region_name": world.get_region_name(str(opp.get("region_id", ""))),
				"kind": str(opp.get("kind", opp.get("type", "opportunity"))),
				"confidence": CONFIDENCE_CONFIRMED, "source": src, "observed_day": obs_day,
			}
	for region in world.regions:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("type", "")) == "secret_realm":
			var rid5: String = str(region.get("region_id", ""))
			var oid2: String = "region_opportunity_" + rid5
			if not opps.has(oid2):
				opps[oid2] = {
					"opportunity_id": oid2, "name": str(region.get("name", rid5)) + "探索机缘",
					"region_id": rid5, "region_name": str(region.get("name", rid5)),
					"kind": "secret_realm", "confidence": CONFIDENCE_SUSPECTED, "source": src, "observed_day": obs_day,
				}
	st["special_opportunities"] = opps
	return st

static func _char_name(world: WorldInstance, cid: String) -> String:
	var ch: CharacterInstance = world.get_character(cid)
	return ch.name if ch != null else ""

# ---------------------------------------------------------------------------
# 供 UI / 外部读取的隔离视图
# ---------------------------------------------------------------------------

static func get_basic_info(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_world_intel(world)
	if typeof(st.get("basic", {})) != TYPE_DICTIONARY or (st.get("basic", {}) as Dictionary).is_empty():
		st["basic"] = _build_basic(world)
	return (st.get("basic", {}) as Dictionary).duplicate(true)

static func is_deep_unlocked(world: WorldInstance) -> bool:
	if world == null:
		return false
	var st: Dictionary = ensure_world_intel(world)
	return bool(st.get("deep_unlocked", false)) and _deep_enabled()

static func get_deep_intel(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_world_intel(world)
	if not bool(st.get("deep_unlocked", false)) or not _deep_enabled():
		return {}
	return {
		"major_factions": (st.get("major_factions", {}) as Dictionary).duplicate(true),
		"faction_relations": (st.get("faction_relations", {}) as Dictionary).duplicate(true),
		"controlled_regions": (st.get("controlled_regions", {}) as Dictionary).duplicate(true),
		"observed_strong": (st.get("observed_strong", {}) as Dictionary).duplicate(true),
		"identified_hosts": (st.get("identified_hosts", {}) as Dictionary).duplicate(true),
		"world_corruption": (st.get("world_corruption", {}) as Dictionary).duplicate(true),
		"discovered_polluted_regions": (st.get("discovered_polluted_regions", {}) as Dictionary).duplicate(true),
		"corrupted_strong_clues": (st.get("corrupted_strong_clues", {}) as Dictionary).duplicate(true),
		"special_opportunities": (st.get("special_opportunities", {}) as Dictionary).duplicate(true),
		"deep_observed_day": int(st.get("deep_observed_day", -1)),
		"source": "圣天眼观测",
	}

## 可见世界状态标签：未解锁深层情报时，隐藏污染/灾变真实标记。
static func get_visible_state_tags(world: WorldInstance) -> Array:
	if world == null:
		return []
	if is_deep_unlocked(world):
		return world.get_state_tags()
	var tags: Array = []
	if world.get_world_state() == WorldInstance.WORLD_STATE_COLLAPSED:
		tags.append(WorldInstance.STATE_TAG_NORMAL)
		return tags
	if world.is_competition_world():
		tags.append(WorldInstance.STATE_TAG_COMPETITION)
	if tags.is_empty():
		tags.append(WorldInstance.STATE_TAG_NORMAL)
	return tags

static func get_visible_anomaly_signs(world: WorldInstance) -> Array:
	if world == null:
		return []
	var st: Dictionary = ensure_world_intel(world)
	var out: Array = []
	for a in st.get("anomaly_signs", []):
		if typeof(a) == TYPE_DICTIONARY:
			out.append(a.duplicate(true))
		elif typeof(a) == TYPE_STRING:
			out.append({"text": str(a), "confidence": CONFIDENCE_SUSPECTED})
	if is_deep_unlocked(world):
		var wc: Dictionary = st.get("world_corruption", {})
		if bool(wc.get("known", false)) and int(wc.get("stage", 0)) >= 1:
			out.append({"text": "圣天眼观测：世界污染已达「%s」阶段" % str(wc.get("stage_name", "未知")), "confidence": CONFIDENCE_CONFIRMED, "source": "圣天眼观测", "observed_day": int(wc.get("observed_day", -1))})
	return out

## 世界污染面板视图：未获情报时不返回真实污染数值/来源。
static func get_world_pollution_view(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var st: Dictionary = ensure_world_intel(world)
	if not bool(st.get("deep_unlocked", false)) or not _deep_enabled():
		return {
			"known": false, "confidence": CONFIDENCE_UNKNOWN, "stage_name": "未知", "value": null, "trend": "unknown",
			"discovered_sources": [], "sealed_sources": [], "crisis_state": "", "purification_progress": 0.0,
			"corrupted_regions": [], "message": "尚未获得世界深层情报（圣天眼可解锁）",
		}
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	var sources: Array = []
	for s in CorruptionManager.get_all_sources(world):
		if s == null:
			continue
		sources.append({
			"source_id": s.source_id, "source_type": s.source_type, "name": str(s.get_definition().get("name", s.source_type)),
			"region_id": s.region_id, "region_name": world.get_region_name(s.region_id), "strength": s.strength,
			"active": s.is_effective(), "sealed": s.sealed, "discovered": s.discovered or true,
			"confidence": CONFIDENCE_CONFIRMED, "source": "圣天眼观测", "observed_day": int(world.world_time),
			"purification_requirements": s.purification_requirements.duplicate(true),
		})
	var trend: String = "stable"
	var log: Array = cst.get("change_log", []) if typeof(cst.get("change_log", [])) == TYPE_ARRAY else []
	if not log.is_empty() and typeof(log[log.size() - 1]) == TYPE_DICTIONARY:
		var d: float = float(log[log.size() - 1].get("delta", 0.0))
		trend = "rising" if d > 0.2 else ("falling" if d < -0.2 else "stable")
	var regs: Array = []
	var cregs: Dictionary = cst.get("corrupted_regions", {}) if typeof(cst.get("corrupted_regions", {})) == TYPE_DICTIONARY else {}
	for rid in cregs.keys():
		var rc: RegionCorruption = RegionCorruption.from_any(cregs[rid])
		if rc == null:
			continue
		regs.append({"region_id": str(rid), "region_name": world.get_region_name(str(rid)), "value": rc.value, "stage": rc.stage, "stage_name": CorruptionManager.stage_name(rc.stage), "source_ids": rc.source_ids.duplicate(), "discovered": true})
	return {
		"known": true, "confidence": CONFIDENCE_CONFIRMED, "value": float(cst.get("corruption_value", 0.0)),
		"stage": int(cst.get("corruption_stage", 0)), "stage_name": CorruptionManager.stage_name(int(cst.get("corruption_stage", 0))),
		"trend": trend, "discovered_sources": sources, "sealed_count": (cst.get("sealed_sources", []) as Array).size(),
		"crisis_state": str(cst.get("crisis_state", "")), "world_outcome": str(cst.get("world_outcome", "")),
		"world_outcome_name": CorruptionManager.world_ending_name(str(cst.get("world_outcome", ""))),
		"host_outcome": str(cst.get("host_outcome", "")), "host_outcome_name": CorruptionManager.host_ending_name(str(cst.get("host_outcome", ""))),
		"purification_progress": float(cst.get("purification_progress", 0.0)),
		"resistance_strength": float(cst.get("resistance_strength", 0.0)),
		"corrupted_regions": regs,
		"change_log": log.duplicate(true),
		"message": "圣天眼观测数据",
	}

## 地图标记（污染区域/裂隙/封印/被侵蚀强者）；未解锁不返回任何污染标记。
static func get_map_markers(world: WorldInstance) -> Array:
	if world == null or not is_deep_unlocked(world):
		return []
	var st: Dictionary = ensure_world_intel(world)
	var markers: Array = []
	for rid in (st.get("discovered_polluted_regions", {}) as Dictionary).keys():
		var reg = st.get("discovered_polluted_regions", {}).get(rid, {})
		if typeof(reg) == TYPE_DICTIONARY:
			markers.append({"type": "polluted_region", "region_id": str(rid), "label": "污染:%s" % CorruptionManager.stage_name(int(reg.get("stage", 0))), "value": float(reg.get("value", 0.0)), "confidence": CONFIDENCE_CONFIRMED})
	for s in CorruptionManager.get_all_sources(world):
		if s == null:
			continue
		var mtype: String = "sealed" if s.sealed else ("rift" if s.source_type == "demon_rift" else ("strong" if s.source_type == "corrupted_strong" else "source"))
		markers.append({"type": mtype, "region_id": s.region_id, "source_id": s.source_id, "label": str(s.get_definition().get("name", s.source_type)) + ("（已封印）" if s.sealed else ""), "confidence": CONFIDENCE_CONFIRMED})
	for cid in (st.get("corrupted_strong_clues", {}) as Dictionary).keys():
		var clue = st.get("corrupted_strong_clues", {}).get(cid, {})
		if typeof(clue) == TYPE_DICTIONARY:
			markers.append({"type": "corrupted_strong", "region_id": str(clue.get("region_id", "")), "character_id": str(cid), "label": str(clue.get("name", "被侵蚀者")) + "（%s）" % str(clue.get("stage_name", "")), "confidence": CONFIDENCE_CONFIRMED})
	return markers

static func record_source_discovery(world: WorldInstance, source: CorruptionSource) -> void:
	if world == null or source == null:
		return
	var st: Dictionary = ensure_world_intel(world)
	if bool(st.get("deep_unlocked", false)) and _deep_enabled():
		refresh_world_intel(world)
		return
	# 未解锁：只记录有限异常迹象，不泄露具体污染数值/来源位置
	var signs: Array = st.get("anomaly_signs", [])
	if typeof(signs) != TYPE_ARRAY:
		signs = []
	var text: String = "有修士在偏远区域调查异常灵气"
	var exists: bool = false
	for a in signs:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("text", "")) == text:
			exists = true
			break
	if not exists:
		signs.append({"text": text, "confidence": CONFIDENCE_SUSPECTED, "source": "修士回报", "observed_day": int(world.world_time)})
		while signs.size() > 5:
			signs.pop_front()
	st["anomaly_signs"] = signs

## 竞争/污染事件中由公开展示获得的情报（带置信度/来源/时间）。
static func add_known_fact(world: WorldInstance, key: String, fact: Dictionary) -> void:
	if world == null:
		return
	var st: Dictionary = ensure_world_intel(world)
	if not (key in ["public_facts", "source_notes"]):
		key = "source_notes"
	var arr: Array = st.get(key, []) if typeof(st.get(key, [])) == TYPE_ARRAY else []
	var entry: Dictionary = fact.duplicate(true)
	entry["observed_day"] = int(world.world_time)
	if not entry.has("confidence"):
		entry["confidence"] = CONFIDENCE_SUSPECTED
	if not entry.has("source"):
		entry["source"] = "事件"
	arr.append(entry)
	while arr.size() > 40:
		arr.pop_front()
	st[key] = arr

static func collect_save_state_for_world(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	return ensure_world_intel(world).duplicate(true)
