class_name DynamicEventManager
extends RefCounted
## 动态事件管理器：由真实世界条件驱动（触发条件/参与者/地点条件/概率/冷却/优先级）。
## 事件只由程序规则产生后果；action_candidates 选择由规则/性格/关系决定；
## 具备冷却与每日上限，不按固定周期刷随机剧情。

const CONFIG_PATH := "res://data/dynamic_events.json"
const EVENTS := [
	"encounter_same_sect", "cultivation_fortune", "noticed_by_elder", "apprenticeship_opportunity",
	"peer_request", "resource_dispute", "friendship_deterioration", "master_injured",
	"secret_realm_opportunity", "breakthrough_failure", "sect_assessment",
	"personal_goal_completed", "natural_death", "system_doubt",
]
static var _cfg_cache: Dictionary = {}
static var _sorted_defs_cache: Array = []

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		_cfg_cache = _load_json(CONFIG_PATH, {})
	return _cfg_cache

static func reload_config() -> void:
	_cfg_cache = _load_json(CONFIG_PATH, {})
	_sorted_defs_cache.clear()

## 按优先级排序的事件定义（缓存；避免每个世界日重复排序）。
static func get_sorted_definitions() -> Array:
	if _sorted_defs_cache.is_empty():
		var defs: Array = get_definitions().duplicate()
		defs.sort_custom(func(a, b):
			var pa := int(a.get("priority", 0)) if typeof(a) == TYPE_DICTIONARY else 0
			var pb := int(b.get("priority", 0)) if typeof(b) == TYPE_DICTIONARY else 0
			if pa == pb:
				return str(a.get("event_type", "")) < str(b.get("event_type", ""))
			return pa > pb
		)
		_sorted_defs_cache = defs
	return _sorted_defs_cache

static func _load_json(path: String, fallback) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed != null else fallback

static func get_definitions() -> Array:
	var evs = get_config().get("events", [])
	return evs if typeof(evs) == TYPE_ARRAY else []

static func get_definition(event_type: String) -> Dictionary:
	for d in get_definitions():
		if typeof(d) == TYPE_DICTIONARY and str(d.get("event_type", "")) == event_type:
			return d
	return {}

static func _state(world) -> Dictionary:
	if typeof(world.dynamic_event_state) != TYPE_DICTIONARY:
		world.dynamic_event_state = {}
	var st: Dictionary = world.dynamic_event_state
	if not st.has("cooldowns") or typeof(st["cooldowns"]) != TYPE_DICTIONARY:
		st["cooldowns"] = {}
	if not st.has("pair_cooldowns") or typeof(st["pair_cooldowns"]) != TYPE_DICTIONARY:
		st["pair_cooldowns"] = {}
	if not st.has("triggered") or typeof(st["triggered"]) != TYPE_DICTIONARY:
		st["triggered"] = {}
	if not st.has("eval_next") or typeof(st["eval_next"]) != TYPE_DICTIONARY:
		st["eval_next"] = {}
	return st

static func _trait_norm(character, dim: String) -> float:
	if character == null or typeof(character.personality_traits) != TYPE_DICTIONARY:
		return 0.0
	return clampf(float(character.personality_traits.get(dim, 0)) / 100.0, -1.0, 1.0)

static func _region_type(region: Dictionary) -> String:
	return str(region.get("type", region.get("region_type", "")))

static func _is_elder_social(status: String) -> bool:
	return status == "elder" or status == "leader"

static func _pair_key(event_type: String, a_id: String, b_id: String) -> String:
	var ids := [a_id, b_id]
	ids.sort()
	return "%s|%s|%s" % [event_type, str(ids[0]), str(ids[1])]

static func _check_participant_def(c: CharacterInstance, pcond: Dictionary) -> bool:
	if c == null or not c.alive:
		return false
	if c.health < int(pcond.get("min_health", 0)):
		return false
	if pcond.has("max_health") and c.health > int(pcond["max_health"]):
		return false
	if pcond.has("max_realm") and c.realm > int(pcond["max_realm"]):
		return false
	if pcond.has("social_status_in") and not pcond["social_status_in"].has(c.social_status):
		return false
	if pcond.has("faction_id") and c.faction_id != str(pcond["faction_id"]):
		return false
	if bool(pcond.get("no_master", false)) and c.master_id != "":
		return false
	if bool(pcond.get("has_master", false)) and c.master_id == "":
		return false
	return true

static func _region_allowed(world, region_id: String, def: Dictionary) -> bool:
	var lcond: Dictionary = def.get("location_conditions", {}) if typeof(def.get("location_conditions", {})) == TYPE_DICTIONARY else {}
	var tcond: Dictionary = def.get("trigger_conditions", {}) if typeof(def.get("trigger_conditions", {})) == TYPE_DICTIONARY else {}
	var rtype := _region_type(world.get_region(region_id))
	if lcond.has("region_types") and not lcond["region_types"].has(rtype) and not lcond["region_types"].has(region_id):
		return false
	if lcond.has("exclude_region_types") and (lcond["exclude_region_types"].has(rtype) or lcond["exclude_region_types"].has(region_id)):
		return false
	if tcond.has("region_types") and not tcond["region_types"].has(rtype) and not tcond["region_types"].has(region_id):
		return false
	return true

static func _faction_scarce(world, faction_id: String) -> bool:
	var st: Dictionary = world.faction_states.get(faction_id, {}) if typeof(world.faction_states.get(faction_id, {})) == TYPE_DICTIONARY else {}
	var res: Dictionary = st.get("resources", {}) if typeof(st.get("resources", {})) == TYPE_DICTIONARY else {}
	var total := 0
	for rid in ["spirit_stone", "cultivation_pill", "spirit_herb"]:
		total += int(res.get(rid, 0))
	return total <= 6

# ---------------------------------------------------------------------------
# 候选参与者生成（仅返回满足真实条件的人物组合）
# ---------------------------------------------------------------------------
static var _cached_def: WorldDefinition = null
static func _default_definition(world) -> WorldDefinition:
	if world == null:
		return null
	# 默认使用 Worlds.json 首个模板的规则数据（用于境界需求/最后境界判定）
	if _cached_def == null:
		_cached_def = _load_first_definition()
	return _cached_def

static func _load_first_definition() -> WorldDefinition:
	if not FileAccess.file_exists("res://data/worlds.json"):
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/worlds.json"))
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	var templates = parsed.get("templates", [])
	if typeof(templates) == TYPE_ARRAY and not templates.is_empty() and typeof(templates[0]) == TYPE_DICTIONARY:
		return WorldDefinition.from_dict(templates[0])
	return null

static func _resolve_template(world, ctx: Dictionary = {}):
	var wm = ctx.get("world_manager", null)
	if wm != null and wm.has_method("get_world_definition"):
		return wm.get_world_definition(world)
	return _default_definition(world)

## 大世界候选采样：小世界原样返回（不改变既有行为）；超过上限时按世界日确定性轮转采样，
## 将候选生成从 O(N²) 限制为 O(limit)，同时随时间覆盖全体人物。
static func _sample_list(arr: Array, limit: int, salt: int) -> Array:
	if arr.size() <= limit or limit <= 0:
		return arr
	var out: Array = []
	var n: int = arr.size()
	var start: int = absi(salt) % n
	var step: int = maxi(1, int(floor(float(n) / float(limit))))
	for i in range(limit):
		out.append(arr[(start + i * step) % n])
	return out

# 仅在一次候选生成内复用，事件结算改变人物状态后重新查询。
static func _region_peers(world, region_id: String, cache: Dictionary) -> Array:
	if not cache.has(region_id):
		cache[region_id] = world.get_characters_in_region(region_id, true)
	return cache[region_id]

static func _candidates(world, def: Dictionary, template = null, alive_override: Array = []) -> Array:
	if not (template is WorldDefinition):
		template = _default_definition(world)
	var event_type := str(def.get("event_type", ""))
	var pcond: Dictionary = def.get("participant_conditions", {}) if typeof(def.get("participant_conditions", {})) == TYPE_DICTIONARY else {}
	var tcond: Dictionary = def.get("trigger_conditions", {}) if typeof(def.get("trigger_conditions", {})) == TYPE_DICTIONARY else {}
	var alive_full: Array = alive_override if not alive_override.is_empty() else world.get_alive_characters()
	var day_salt: int = int(world.world_time) * 131 + hash(event_type)
	# 仅当人数超过阈值时采样（大世界/压力测试）；小世界保持完整遍历
	var alive: Array = _sample_list(alive_full, 160, day_salt)
	var peer_limit: int = 40
	var peers_by_region := {}
	var out: Array = []
	match event_type:
		"encounter_same_sect":
			# 同区域有向索引取同门候选，避免全体人物两两遍历
			for a in alive:
				if not _check_participant_def(a, pcond) or not _region_allowed(world, a.location_id, def):
					continue
				var peers: Array = _sample_list(_region_peers(world, a.location_id, peers_by_region), peer_limit, day_salt + hash(a.character_id))
				for b in peers:
					if a.character_id >= b.character_id:
						continue
					if a.faction_id != "" and a.faction_id == b.faction_id and _check_participant_def(b, pcond):
						out.append([a, b])
		"cultivation_fortune":
			for a in alive:
				if _check_participant_def(a, pcond) and _region_allowed(world, a.location_id, def):
					if float(world.get_region(a.location_id).get("cultivation_bonus", 0.0)) > 0.0:
						out.append([a])
		"noticed_by_elder":
			for a in alive:
				if not _check_participant_def(a, pcond) or not _region_allowed(world, a.location_id, def):
					continue
				if a.faction_id == "":
					continue
				var leader_id := str(FactionManager.get_faction_state(world, a.faction_id).get("leader_id", ""))
				var peers2: Array = _sample_list(_region_peers(world, a.location_id, peers_by_region), peer_limit, day_salt + hash(a.character_id))
				for elder in peers2:
					if elder.character_id == a.character_id or elder.faction_id != a.faction_id:
						continue
					if _is_elder_social(elder.social_status) or elder.character_id == leader_id:
						out.append([a, elder])
		"apprenticeship_opportunity":
			for a in alive:
				if not _check_participant_def(a, pcond) or not _region_allowed(world, a.location_id, def):
					continue
				if a.master_id != "":
					continue
				var peers3: Array = _sample_list(_region_peers(world, a.location_id, peers_by_region), peer_limit, day_salt + hash(a.character_id))
				for teacher in peers3:
					if teacher.character_id == a.character_id:
						continue
					if int(teacher.realm) <= int(a.realm):
						continue
					var rec_t: Dictionary = RelationshipManager.get_record(world, teacher.character_id, a.character_id)
					if not rec_t.is_empty() and int(rec_t.get("hostility", 0)) >= 40:
						continue
					out.append([a, teacher])
		"peer_request":
			for helper in alive:
				if not _check_participant_def(helper, pcond) or not _region_allowed(world, helper.location_id, def):
					continue
				if helper.faction_id == "":
					continue
				if helper.get_item_count("healing_pill") <= 0 and helper.get_item_count("spirit_herb") <= 0:
					continue
				var peers4: Array = _sample_list(_region_peers(world, helper.location_id, peers_by_region), peer_limit, day_salt + hash(helper.character_id))
				for target in peers4:
					if target.character_id == helper.character_id or target.faction_id != helper.faction_id:
						continue
					if target.health > int(pcond.get("target_max_health", 75)):
						continue
					if target.health < 10:
						continue
					out.append([helper, target])
		"resource_dispute":
			for a in alive:
				if not _check_participant_def(a, pcond) or not _region_allowed(world, a.location_id, def):
					continue
				if a.faction_id == "":
					continue
				var scarce: bool = _faction_scarce(world, a.faction_id)
				if not scarce:
					continue
				var peers5: Array = _sample_list(_region_peers(world, a.location_id, peers_by_region), peer_limit, day_salt + hash(a.character_id))
				for b in peers5:
					if a.character_id >= b.character_id:
						continue
					if a.faction_id == b.faction_id and _check_participant_def(b, pcond):
						out.append([a, b])
		"friendship_deterioration":
			# 稀疏有向关系网络：只遍历实际存在的关系记录，不两两遍历全部人物
			for a in alive:
				if not _check_participant_def(a, pcond):
					continue
				if typeof(a.relations) != TYPE_DICTIONARY or a.relations.is_empty():
					continue
				for tid in a.relations.keys():
					var b: CharacterInstance = world.get_character(str(tid))
					if b == null or b.character_id == a.character_id or not b.alive:
						continue
					if a.location_id != b.location_id:
						continue
					var rec_ab: Dictionary = a.relations[tid] if typeof(a.relations[tid]) == TYPE_DICTIONARY else {}
					if not rec_ab.get("relationship_tags", []).has(RelationshipManager.TAG_FRIEND):
						continue
					if _check_participant_def(b, pcond):
						out.append([a, b])
		"master_injured":
			for a in alive:
				if not _check_participant_def(a, pcond) or a.master_id == "":
					continue
				var master: CharacterInstance = world.get_character(a.master_id)
				if master == null or not master.alive:
					continue
				out.append([a, master])
		"secret_realm_opportunity":
			for a in alive:
				if _check_participant_def(a, pcond) and _region_allowed(world, a.location_id, def):
					var rt := _region_type(world.get_region(a.location_id))
					if rt == "cultivation_area" or rt == "secret_realm":
						out.append([a])
		"breakthrough_failure":
			for a in alive:
				if not _check_participant_def(a, pcond) or not _region_allowed(world, a.location_id, def):
					continue
				var def_tpl: WorldDefinition = template if template is WorldDefinition else _default_definition(world)
				if def_tpl != null and (def_tpl.is_last_realm(int(a.realm)) or int(a.realm) >= world.get_realm_limit()):
					continue
				var required: int = 100
				if def_tpl != null:
					required = maxi(1, def_tpl.get_realm_required_progress(int(a.realm)))
				if float(a.cultivation_progress) / float(required) >= float(tcond.get("progress_ratio_at_least", 0.8)):
					out.append([a])
		"sect_assessment":
			for a in alive:
				if not _check_participant_def(a, pcond) or not _region_allowed(world, a.location_id, def):
					continue
				if int(a.faction_contribution) < int(pcond.get("min_contribution", 0)):
					continue
				out.append([a])
		"system_doubt":
			for a in alive:
				if _check_participant_def(a, pcond) and a.system_id != "" and _region_allowed(world, a.location_id, def):
					if int(world.world_time) - int(a.system_bind_day) < int(tcond.get("min_days_since_bind", 7)):
						continue
					if a.system_trust > int(tcond.get("max_trust", 5)):
						continue
					out.append([a])
	return out

static func _cooldown_reason(world, def: Dictionary, participants: Array) -> String:
	var st := _state(world)
	var event_type := str(def.get("event_type", ""))
	var day: int = int(world.world_time)
	if day < int(st["cooldowns"].get(event_type, -1)):
		return "事件类型冷却中"
	var cd: int = int(def.get("cooldown_days", 0))
	if cd > 0 and day < int(st["cooldowns"].get(event_type, -1)):
		return "冷却中"
	if participants.size() >= 2:
		var key := _pair_key(event_type, participants[0].character_id, participants[1].character_id)
		if day < int(st["pair_cooldowns"].get(key, -1)):
			return "组合冷却中"
	return ""

static func _set_cooldowns(world, def: Dictionary, participants: Array) -> void:
	var st := _state(world)
	var event_type := str(def.get("event_type", ""))
	var day: int = int(world.world_time)
	st["cooldowns"][event_type] = day + maxi(0, int(def.get("cooldown_days", 0)))
	if participants.size() >= 2:
		var key := _pair_key(event_type, participants[0].character_id, participants[1].character_id)
		st["pair_cooldowns"][key] = day + maxi(0, int(def.get("pair_cooldown_days", int(def.get("cooldown_days", 0)))))
	st["triggered"][event_type] = int(st["triggered"].get(event_type, 0)) + 1

static func _world_conditions_ok(world, def: Dictionary, alive_count: int = -1) -> bool:
	var tc: Dictionary = def.get("trigger_conditions", {}) if typeof(def.get("trigger_conditions", {})) == TYPE_DICTIONARY else {}
	if int(world.world_time) < int(tc.get("min_world_day", 1)):
		return false
	var count: int = alive_count if alive_count >= 0 else world.get_alive_count()
	if count < int(tc.get("min_alive", 1)):
		return false
	return true

## 每日评估动态事件（增量调度：按事件冷却 + 下次评估日 + 全局冷却；返回当日触发摘要数组）。
static func on_world_day(world, template, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> Array:
	var triggered: Array = []
	if world == null:
		return triggered
	var cfg: Dictionary = get_config()
	var defs: Array = get_sorted_definitions()
	var st: Dictionary = _state(world)
	var eval_next: Dictionary = st["eval_next"]
	var intervals: Dictionary = cfg.get("evaluation_intervals", {}) if typeof(cfg.get("evaluation_intervals", {})) == TYPE_DICTIONARY else {}
	var default_interval: int = maxi(1, int(cfg.get("default_evaluation_interval_days", 1)))
	var day: int = int(world.world_time)
	var max_events: int = int(cfg.get("max_events_per_day", 3))
	var alive_list: Array = []
	var alive_ready: bool = false
	for def in defs:
		if triggered.size() >= max_events:
			break
		if typeof(def) != TYPE_DICTIONARY or bool(def.get("handled_elsewhere", false)):
			continue
		var event_type := str(def.get("event_type", ""))
		# 事件类型冷却中：把下次评估推迟到冷却结束日，避免每日重复检查
		var cd_until: int = int(st["cooldowns"].get(event_type, -1))
		if day < cd_until:
			eval_next[event_type] = cd_until
			continue
		if day < int(eval_next.get(event_type, -1)):
			continue
		if not alive_ready:
			alive_list = world.get_alive_characters()
			alive_ready = true
		if not _world_conditions_ok(world, def, alive_list.size()):
			continue
		var interval: int = maxi(1, int(intervals.get(event_type, default_interval)))
		eval_next[event_type] = day + interval
		var cands := _candidates(world, def, template, alive_list)
		if cands.is_empty():
			continue
		var chosen = cands[rng.randi_range(0, cands.size() - 1)]
		if participants_cooldown(world, def, chosen):
			continue
		var prob: float = float(def.get("probability", 0.0))
		if interval > 1 and prob > 0.0 and prob < 1.0:
			# 按评估间隔折算概率，保持与逐日检查相近的期望触发频率
			prob = 1.0 - pow(1.0 - prob, float(interval))
		if rng.randf() > prob:
			continue
		var res := _trigger_with(world, def, chosen, template, rng, ctx, false)
		if bool(res.get("ok", false)):
			triggered.append(res)
	return triggered

static func participants_cooldown(world, def: Dictionary, chosen: Array) -> bool:
	var st := _state(world)
	var event_type := str(def.get("event_type", ""))
	var day: int = int(world.world_time)
	if day < int(st["cooldowns"].get(event_type, -1)):
		return true
	if chosen.size() >= 2:
		var key := _pair_key(event_type, chosen[0].character_id, chosen[1].character_id)
		if day < int(st["pair_cooldowns"].get(key, -1)):
			return true
	return false

## 外部/测试入口：在满足真实世界与参与者条件时立即触发指定事件（forced=true 跳过概率，仍尊重冷却）。
## participants_override 可指定参与者（仍校验其合法性）。返回 {ok, reason, event_type, outcome, ...}。
static func trigger_event_now(world, event_type: String, ctx: Dictionary = {}, rng: RandomNumberGenerator = null, forced: bool = true, participants_override: Array = []) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "无效世界"}
	var def := get_definition(event_type)
	if def.is_empty():
		return {"ok": false, "reason": "未定义的事件类型"}
	if bool(def.get("handled_elsewhere", false)):
		return {"ok": false, "reason": "该事件由对应模块独立处理"}
	if not _world_conditions_ok(world, def):
		return {"ok": false, "reason": "世界条件未满足"}
	if rng == null:
		rng = world.make_rng()
	var chosen: Array = []
	if not participants_override.is_empty():
		for pid in participants_override:
			var c: CharacterInstance = world.get_character(str(pid))
			if c == null or not c.alive:
				return {"ok": false, "reason": "参与者不存在或已死亡"}
			chosen.append(c)
		# 校验该组合确实在合法候选列表中
		var ok_pair := false
		for cand in _candidates(world, def, _resolve_template(world, ctx)):
			if cand.size() == chosen.size():
				var same := true
				for i in range(cand.size()):
					if cand[i].character_id != chosen[i].character_id:
						same = false
						break
				if same:
					ok_pair = true
					break
		if not ok_pair:
			return {"ok": false, "reason": "参与者条件未满足"}
	else:
		var cands := _candidates(world, def, _resolve_template(world, ctx))
		if cands.is_empty():
			return {"ok": false, "reason": "无满足条件的参与者"}
		chosen = cands[rng.randi_range(0, cands.size() - 1)]
	if participants_cooldown(world, def, chosen):
		return {"ok": false, "reason": "事件冷却中"}
	if not forced:
		if rng.randf() > float(def.get("probability", 0.0)):
			return {"ok": false, "reason": "未触发概率"}
	return _trigger_with(world, def, chosen, null, rng, ctx, forced)

static func _trigger_with(world, def: Dictionary, chosen: Array, template, rng: RandomNumberGenerator, ctx: Dictionary, forced: bool) -> Dictionary:
	var event_type := str(def.get("event_type", ""))
	var res: Dictionary = _resolve_event(world, def, chosen, template, rng, ctx)
	if not bool(res.get("ok", false)):
		return res
	_set_cooldowns(world, def, chosen)
	var st := _state(world)
	st["last_day"] = int(world.world_time)
	if not st.has("last_events") or typeof(st["last_events"]) != TYPE_ARRAY:
		st["last_events"] = []
	st["last_events"].append({"day": int(world.world_time), "event_type": event_type, "outcome": str(res.get("outcome", "")), "participants": chosen.map(func(c): return c.character_id)})
	while st["last_events"].size() > 40:
		st["last_events"].pop_front()
	res["event_type"] = event_type
	return res

static func _rel(world, src_id: String, tgt_id: String, deltas: Dictionary, event_id: String = "", tags_add: Array = [], tags_remove: Array = []) -> Dictionary:
	if deltas.is_empty() and tags_add.is_empty() and tags_remove.is_empty():
		return {}
	return RelationshipManager.apply_directed_delta(world, src_id, tgt_id, deltas, event_id, tags_add, tags_remove)

static func _record(world, ctx: Dictionary, template, event_type: String, participants: Array, location_id: String, state_changes: Dictionary, params: Dictionary) -> Dictionary:
	var em = ctx.get("event_manager", null)
	if em == null:
		return {}
	return em.record_event(world, event_type, participants, location_id, state_changes, params, template if template is WorldDefinition else null)

static func _resolve_event(world, def: Dictionary, chosen: Array, template, rng: RandomNumberGenerator, ctx: Dictionary) -> Dictionary:
	var event_type := str(def.get("event_type", ""))
	var actor: CharacterInstance = chosen[0]
	var other: CharacterInstance = chosen[1] if chosen.size() > 1 else null
	var params: Dictionary = {"character_name": actor.name, "region_name": world.get_region_name(actor.location_id)}
	if other != null:
		params["other_name"] = other.name
	var outcome := ""
	var state_changes: Dictionary = {}
	match event_type:
		"encounter_same_sect":
			params["region_name"] = world.get_region_name(actor.location_id)
			var a_delta: Dictionary = {"familiarity": 4, "affection": 3, "trust": 2, "respect": 1}
			var b_delta: Dictionary = {"familiarity": 2, "affection": 1}
			var fa := _rel(world, actor.character_id, other.character_id, a_delta, "", ["同门"], [])
			var rb := _rel(world, other.character_id, actor.character_id, b_delta, "", ["同门"], [])
			actor.emotional_state["mood"] = clampi(int(actor.emotional_state.get("mood", 0)) + 2, -100, 100)
			outcome = "encountered"
			state_changes = {"action": "encounter", "relationship_forward": fa, "relationship_reverse": rb}
			_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
		"cultivation_fortune":
			var gain: int = rng.randi_range(int(def.get("consequences", {}).get("cultivation_gain_min", 18)), int(def.get("consequences", {}).get("cultivation_gain_max", 36)))
			var sim_node = ctx.get("world_simulation", null)
			if sim_node != null and sim_node.has_method("apply_cultivation"):
				sim_node.apply_cultivation(world, actor, gain, "cultivation_fortune", true, template if template is WorldDefinition else null)
			else:
				actor.cultivation_progress += gain
			params["gain"] = gain
			outcome = "fortune_gained"
			state_changes = {"gain": gain, "cultivation_progress": actor.cultivation_progress}
			_record(world, ctx, template, event_type, [actor.character_id], actor.location_id, state_changes, params)
		"noticed_by_elder":
			actor.reputation = mini(100, int(actor.reputation) + 6)
			var fa2 := _rel(world, actor.character_id, other.character_id, {"respect": 4, "trust": 3, "affection": 2, "familiarity": 3}, "", [], [])
			var rg := _rel(world, other.character_id, actor.character_id, {"respect": 2}, "", [], [])
			var sim_node2 = ctx.get("world_simulation", null)
			if sim_node2 != null and sim_node2.has_method("apply_cultivation"):
				sim_node2.apply_cultivation(world, actor, 6, "elder_recognition", true, template if template is WorldDefinition else null)
			outcome = "recognized"
			state_changes = {"action": "humble_accept", "reputation_gain": 6, "relationship_forward": fa2, "relationship_reverse": rg}
			_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
		"apprenticeship_opportunity":
			# 规则选择：目标/性格倾向愿意拜师
			var accept_score: float = 50.0 + _trait_norm(actor, "warmth") * 15.0 + _trait_norm(actor, "ambition") * 20.0 + _trait_norm(actor, "discipline") * 10.0 - _trait_norm(actor, "bravery") * 5.0
			for g in actor.short_term_goals + actor.long_term_goals:
				if typeof(g) == TYPE_DICTIONARY and g.get("state", "active") == "active" and (str(g.get("type", "")) == "find_master" or str(g.get("type", "")) == "repay_master"):
					accept_score += 30.0
			var accept: bool = accept_score >= 55.0
			if accept:
				var ap: Dictionary = RelationshipManager.apply_interaction(world, other.character_id, actor.character_id, "apprentice", {"master_id": other.character_id, "target_id": actor.character_id})
				if bool(ap.get("ok", false)):
					outcome = "accepted"
					params["action_label"] = "拜师"
					state_changes = {"action": "request_master", "master_id": other.character_id, "disciple_id": actor.character_id}
					_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
					var sim_node3 = ctx.get("world_simulation", null)
					var em = ctx.get("event_manager", null)
					if em != null:
						em.record_event(world, "apprenticeship", [actor.character_id, other.character_id], actor.location_id, state_changes, {"character_name": actor.name, "master_name": other.name, "region_name": world.get_region_name(actor.location_id)}, template if template is WorldDefinition else null)
					GoalManager.rebalance_after_event(world, actor, "apprenticeship", int(world.world_time), ctx)
				else:
					accept = false
			if not accept:
				outcome = "declined"
				params["action_label"] = "婉拒"
				state_changes = {"action": "decline"}
				_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
		"peer_request":
			var willingness: float = 45.0 + _trait_norm(actor, "warmth") * 35.0 + _trait_norm(actor, "integrity") * 25.0 + _trait_norm(actor, "discipline") * 10.0
			var rec_hl: Dictionary = RelationshipManager.get_record(world, actor.character_id, other.character_id)
			willingness += float(rec_hl.get("affection", 0)) * 0.3 + float(rec_hl.get("trust", 0)) * 0.2
			var help: bool = willingness >= 42.0
			if help:
				var item := "healing_pill" if actor.get_item_count("healing_pill") > 0 else "spirit_herb"
				if actor.get_item_count(item) <= 0:
					help = false
				else:
					actor.add_item(item, -1)
					other.health = mini(100, int(other.health) + 20)
					var fa3 := _rel(world, actor.character_id, other.character_id, {"affection": 4, "trust": 4}, "", [], [])
					var rb3 := _rel(world, other.character_id, actor.character_id, {"trust": 12, "respect": 10, "affection": 8}, "", [RelationshipManager.TAG_BENEFACTOR], [])
					params["action_label"] = "伸出援手"
					outcome = "helped"
					state_changes = {"action": "help", "item_transferred": item, "target_health": other.health, "relationship_forward": fa3, "relationship_reverse": rb3}
					_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
			if not help:
				var rb4 := _rel(world, other.character_id, actor.character_id, {"affection": -5, "trust": -4, "hostility": 4}, "", [], [])
				params["action_label"] = "婉拒"
				outcome = "refused"
				state_changes = {"action": "refuse", "relationship_reverse": rb4}
				_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
		"resource_dispute":
			var argue_score: float = 20.0 + _trait_norm(actor, "ambition") * 30.0 - _trait_norm(actor, "warmth") * 25.0 - _trait_norm(actor, "discipline") * 20.0
			var yield_score: float = 20.0 + _trait_norm(actor, "discipline") * 20.0 + _trait_norm(actor, "warmth") * 20.0 - _trait_norm(actor, "ambition") * 15.0
			var argue: bool = argue_score >= yield_score
			if argue:
				var fa5 := _rel(world, actor.character_id, other.character_id, {"hostility": 8, "affection": -5, "trust": -3}, "", ["竞争者"], [])
				var rb5 := _rel(world, other.character_id, actor.character_id, {"hostility": 6, "affection": -4}, "", ["竞争者"], [])
				params["action_label"] = "争执"
				outcome = "argued"
				state_changes = {"action": "argue", "relationship_forward": fa5, "relationship_reverse": rb5}
			else:
				var fa6 := _rel(world, actor.character_id, other.character_id, {"respect": 3, "affection": 1}, "", [], [])
				var rb6 := _rel(world, other.character_id, actor.character_id, {"affection": 4, "trust": 2}, "", [], [])
				params["action_label"] = "退让"
				outcome = "yielded"
				state_changes = {"action": "yield", "relationship_forward": fa6, "relationship_reverse": rb6}
			var fstate: Dictionary = world.faction_states.get(actor.faction_id, {}) if typeof(world.faction_states.get(actor.faction_id, {})) == TYPE_DICTIONARY else {}
			if not fstate.is_empty():
				if not fstate.has("resources") or typeof(fstate["resources"]) != TYPE_DICTIONARY:
					fstate["resources"] = {}
				fstate["resources"]["spirit_stone"] = maxi(0, int(fstate["resources"].get("spirit_stone", 0)) - 1)
				state_changes["faction_resource_change"] = {"spirit_stone": -1}
			_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
		"friendship_deterioration":
			var rec_a: Dictionary = RelationshipManager.get_record(world, actor.character_id, other.character_id)
			var communicate_score: float = 20.0 + _trait_norm(actor, "warmth") * 25.0 + _trait_norm(actor, "discipline") * 20.0 + float(rec_a.get("affection", 0)) * 0.2 + float(rec_a.get("trust", 0)) * 0.1
			var accuse_score: float = 15.0 + float(rec_a.get("hostility", 0)) * 0.4 - _trait_norm(actor, "warmth") * 15.0 + _trait_norm(actor, "bravery") * 10.0
			var part_score: float = 10.0 - _trait_norm(actor, "warmth") * 20.0 - _trait_norm(actor, "integrity") * 10.0 + _trait_norm(actor, "discipline") * 5.0
			var chosen_action := "communicate"
			if accuse_score > communicate_score and accuse_score >= part_score:
				chosen_action = "accuse"
			elif part_score > communicate_score and part_score > accuse_score:
				chosen_action = "part"
			match chosen_action:
				"communicate":
					var f7 := _rel(world, actor.character_id, other.character_id, {"trust": 2, "affection": 2}, "", [], [])
					var r7 := _rel(world, other.character_id, actor.character_id, {"trust": 1, "affection": 1}, "", [], [])
					params["action_label"] = "坦诚沟通"
					outcome = "communicated"
					state_changes = {"action": "communicate", "relationship_forward": f7, "relationship_reverse": r7}
				"accuse":
					var f8 := _rel(world, actor.character_id, other.character_id, {"hostility": 15, "affection": -18, "trust": -10}, "", [], ["朋友"])
					var r8 := _rel(world, other.character_id, actor.character_id, {"hostility": 12, "affection": -15, "trust": -8}, "", [], ["朋友"])
					params["action_label"] = "激烈指责"
					outcome = "accused"
					state_changes = {"action": "accuse", "relationship_forward": f8, "relationship_reverse": r8}
					GoalManager.rebalance_after_event(world, actor, "enemy_made", int(world.world_time), ctx)
					GoalManager.rebalance_after_event(world, other, "enemy_made", int(world.world_time), ctx)
				_:
					var f9 := _rel(world, actor.character_id, other.character_id, {"familiarity": -8, "affection": -10}, "", [], ["朋友"])
					var r9 := _rel(world, other.character_id, actor.character_id, {"familiarity": -8, "affection": -10}, "", [], ["朋友"])
					params["action_label"] = "分道扬镳"
					outcome = "parted"
					state_changes = {"action": "part", "relationship_forward": f9, "relationship_reverse": r9}
			_record(world, ctx, template, event_type, [actor.character_id, other.character_id], actor.location_id, state_changes, params)
		"master_injured":
			var dm = ctx.get("decision_manager", null)
			if dm == null:
				return {"ok": false, "reason": "缺少决策管理器"}
			# 已有同类 pending 决策时不重复
			for did in world.decision_order:
				var ex: Dictionary = world.decisions.get(str(did), {})
				if not ex.is_empty() and str(ex.get("state", "")) == "pending" and str(ex.get("kind", "")) == "master_injured" and str(ex.get("character_id", "")) == actor.character_id:
					return {"ok": false, "reason": "已有待处理的同类重大决策"}
			var damage: int = int(def.get("consequences", {}).get("master_injury_damage", 35))
			var min_health: int = int(def.get("consequences", {}).get("minimum_master_health", 18))
			var old_health: int = int(other.health)
			other.health = maxi(min_health, old_health - damage)
			var context := {"master_id": other.character_id, "injury_damage": damage, "master_health_before": old_health, "master_health_after": other.health}
			var decision: Dictionary = dm.create_decision(world, actor, "master_injured", context, ctx)
			if decision.is_empty():
				return {"ok": false, "reason": "无法创建重大决策"}
			return {"ok": true, "outcome": "decision_created", "decision_id": str(decision.get("decision_id", "")), "master_id": other.character_id, "master_health": other.health}
		"secret_realm_opportunity":
			var enter_score: float = 10.0 + _trait_norm(actor, "bravery") * 40.0 + _trait_norm(actor, "ambition") * 20.0
			var retreat_score: float = 20.0 - _trait_norm(actor, "bravery") * 25.0 + _trait_norm(actor, "discipline") * 15.0
			if enter_score >= retreat_score:
				actor.health = maxi(1, int(actor.health) - 8)
				var reward_items := ["spirit_herb", "cultivation_pill", "spirit_stone"]
				var item_weights := [3, 2, 2]
				var total_w := 7
				var roll := rng.randi_range(1, total_w)
				var acc := 0
				var got := "spirit_herb"
				for i in range(reward_items.size()):
					acc += item_weights[i]
					if roll <= acc:
						got = reward_items[i]
						break
				actor.add_item(got, 1)
				var sim_n = ctx.get("world_simulation", null)
				if sim_n != null and sim_n.has_method("apply_cultivation"):
					sim_n.apply_cultivation(world, actor, 10, "secret_realm_opportunity", true, template if template is WorldDefinition else null)
				params["action_label"] = "进入探索"
				outcome = "entered"
				state_changes = {"action": "enter", "item_gained": got, "health": actor.health, "cultivation_gain": 10}
			else:
				params["action_label"] = "谨慎退走"
				outcome = "retreated"
				state_changes = {"action": "retreat"}
			_record(world, ctx, template, event_type, [actor.character_id], actor.location_id, state_changes, params)
		"breakthrough_failure":
			var force_score: float = 15.0 + _trait_norm(actor, "ambition") * 35.0 + _trait_norm(actor, "bravery") * 20.0 - _trait_norm(actor, "discipline") * 20.0
			var stabilize_score: float = 20.0 + _trait_norm(actor, "discipline") * 30.0 - _trait_norm(actor, "ambition") * 15.0
			var force: bool = force_score > stabilize_score
			var loss_ratio: float = 0.2 if force else 0.08
			var health_loss: int = 15 if force else 5
			var progress_loss: int = maxi(1, int(round(float(actor.cultivation_progress) * loss_ratio)))
			actor.cultivation_progress = maxi(0, int(actor.cultivation_progress) - progress_loss)
			actor.health = maxi(1, int(actor.health) - health_loss)
			params["action_label"] = "强行冲关" if force else "稳固根基"
			outcome = "forced" if force else "stabilized"
			state_changes = {"action": "force_breakthrough" if force else "stabilize", "progress_loss": progress_loss, "health_loss": health_loss, "cultivation_progress": actor.cultivation_progress, "health": actor.health}
			_record(world, ctx, template, event_type, [actor.character_id], actor.location_id, state_changes, params)
		"sect_assessment":
			var part_score: float = 15.0 + _trait_norm(actor, "discipline") * 25.0 + _trait_norm(actor, "ambition") * 15.0 + _trait_norm(actor, "integrity") * 10.0
			var skip_score: float = 10.0 - _trait_norm(actor, "discipline") * 20.0 - _trait_norm(actor, "ambition") * 10.0
			if part_score >= skip_score:
				actor.reputation = mini(100, int(actor.reputation) + 6)
				FactionManager.add_contribution(world, actor, 2)
				var sim_n2 = ctx.get("world_simulation", null)
				if sim_n2 != null and sim_n2.has_method("apply_cultivation"):
					sim_n2.apply_cultivation(world, actor, 8, "sect_assessment", true, template if template is WorldDefinition else null)
				FactionManager.try_promote(world, actor, ctx)
				params["action_label"] = "参加考核"
				outcome = "participated"
				state_changes = {"action": "participate", "reputation": actor.reputation, "contribution": actor.faction_contribution}
			else:
				actor.reputation = maxi(0, int(actor.reputation) - 2)
				params["action_label"] = "缺席考核"
				outcome = "skipped"
				state_changes = {"action": "skip", "reputation": actor.reputation}
			_record(world, ctx, template, event_type, [actor.character_id], actor.location_id, state_changes, params)
		"system_doubt":
			var question_score: float = 15.0 - _trait_norm(actor, "system_reliance") * 25.0 - float(actor.system_trust) * 2.0
			var reaffirm_score: float = 10.0 + _trait_norm(actor, "system_reliance") * 25.0 + float(actor.system_trust) * 2.0 + _trait_norm(actor, "discipline") * 10.0
			if question_score > reaffirm_score:
				actor.system_trust = maxi(0, int(actor.system_trust) - 2)
				actor.emotional_state["mood"] = clampi(int(actor.emotional_state.get("mood", 0)) - 3, -100, 100)
				params["action_label"] = "质问系统"
				outcome = "questioned"
				state_changes = {"action": "question_system", "trust": actor.system_trust}
			else:
				actor.system_trust = mini(100, int(actor.system_trust) + 1)
				params["action_label"] = "重新确认依赖"
				outcome = "reaffirmed"
				state_changes = {"action": "reaffirm", "trust": actor.system_trust}
			_record(world, ctx, template, event_type, [actor.character_id], actor.location_id, state_changes, params)
		_:
			return {"ok": false, "reason": "未实现的事件解析"}
	return {"ok": true, "reason": "", "outcome": outcome, "state_changes": state_changes, "decision_id": str(state_changes.get("decision_id", ""))}
