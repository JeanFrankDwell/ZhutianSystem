class_name AscensionManager
extends Node
## 宿主飞升、飞升者管理、接引剧情、编队与演武场模拟（MVP 0.8）。
## 所有判定读取真实世界/宿主/系统/任务数据；飞升接引以结算 ID 保证幂等。

signal ascension_state_changed
signal ascension_completed(ascended)
signal story_recorded(story)

const CONFIG_PATH := "res://data/ascension.json"

var config: Dictionary = {}
var world_manager: Node = null
var system_manager: Node = null
var quest_manager: Node = null
var event_manager: Node = null
var game_state: Node = null
var main_line_manager: Node = null
var building_manager: Node = null
var invasion_manager: Node = null

var _main_tick: int = 0
var _candidates: Dictionary = {}          # "world|char" -> record
var _notified_eligible: Dictionary = {}   # "world|char" -> true
var _ascended: Dictionary = {}            # ascended_id -> AscendedCharacter
var _ascended_order: Array = []
var _invitations: Array = []
var _story_log: Array = []
var _settlement_ids: Dictionary = {}
var _formation: Dictionary = {"preset": "balanced", "slots": {"front": "", "mid": "", "rear": ""}}
var _arena_reports: Array = []
var _next_story_seq: int = 0
var _first_ascension_done: bool = false
var _pending_gift_claim: Dictionary = {}

func _ready() -> void:
	_ensure_refs()
	_load_config()
	var tm := get_parent().get_node_or_null("TickManager") if get_parent() != null else null
	if tm != null and tm.has_signal("tick"):
		if not tm.tick.is_connected(on_main_tick):
			tm.tick.connect(on_main_tick)

func _ensure_refs() -> void:
	var p := get_parent()
	if p == null:
		return
	if world_manager == null or not is_instance_valid(world_manager):
		world_manager = p.get_node_or_null("WorldManager")
	if system_manager == null or not is_instance_valid(system_manager):
		system_manager = p.get_node_or_null("SystemManager")
	if quest_manager == null or not is_instance_valid(quest_manager):
		quest_manager = p.get_node_or_null("QuestManager")
	if event_manager == null or not is_instance_valid(event_manager):
		event_manager = p.get_node_or_null("EventManager")
	if game_state == null or not is_instance_valid(game_state):
		game_state = p.get_node_or_null("GameState")
	if main_line_manager == null or not is_instance_valid(main_line_manager):
		main_line_manager = p.get_node_or_null("MainLineManager")
	if building_manager == null or not is_instance_valid(building_manager):
		building_manager = p.get_node_or_null("BuildingManager")
	if invasion_manager == null or not is_instance_valid(invasion_manager):
		invasion_manager = p.get_node_or_null("InvasionManager")
	_load_config()

func _load_config() -> void:
	if not config.is_empty():
		return
	if not FileAccess.file_exists(CONFIG_PATH):
		config = {}
		return
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		config = {}
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	config = parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func refresh_config() -> void:
	config = {}
	_load_config()

func reset_runtime_state() -> void:
	_main_tick = 0
	_candidates = {}
	_notified_eligible = {}
	_ascended = {}
	_ascended_order = []
	_invitations = []
	_story_log = []
	_settlement_ids = {}
	_formation = {"preset": "balanced", "slots": {"front": "", "mid": "", "rear": ""}}
	_arena_reports = []
	_next_story_seq = 0
	_first_ascension_done = false
	_pending_gift_claim = {}

# ---------------- 查询与基础 ----------------

func get_main_tick() -> int:
	return _main_tick

func find_system_by_id(system_id: String) -> SystemInstance:
	if system_id == "" or system_manager == null:
		return null
	if system_manager.has_method("get_system"):
		return system_manager.get_system(system_id)
	for s in system_manager.get_all_systems():
		if s.system_id == system_id:
			return s
	return null

func get_system_affix_definition(affix_id: String) -> Dictionary:
	if system_manager != null and system_manager.has_method("get_affix_definition"):
		return system_manager.get_affix_definition(affix_id)
	return {}

func get_platform_level() -> int:
	if building_manager == null:
		return 0
	var inst = building_manager.get_instance_by_building_id("ascension_platform")
	if inst == null:
		return 0
	return int(inst.level)

func get_ascended(ascended_id: String) -> AscendedCharacter:
	return _ascended.get(ascended_id, null)

func get_all_ascended() -> Array:
	var out: Array = []
	for id in _ascended_order:
		var a = _ascended.get(id, null)
		if a is AscendedCharacter:
			out.append(a)
	return out

func has_ascended(ascended_id: String) -> bool:
	return _ascended.has(ascended_id)

func get_ascended_by_origin(world_id: String, character_id: String) -> AscendedCharacter:
	for a in get_all_ascended():
		if a.origin_world_id == world_id and a.origin_character_id == character_id:
			return a
	return null

func get_invitations() -> Array:
	return _invitations.duplicate(true)

func get_story_log(ascended_id_or_char_id: String = "") -> Array:
	var out: Array = []
	for st in _story_log:
		if typeof(st) != TYPE_DICTIONARY:
			continue
		if ascended_id_or_char_id == "":
			out.append(st.duplicate(true))
			continue
		var meta: Dictionary = st.get("meta", {}) if typeof(st.get("meta", {})) == TYPE_DICTIONARY else {}
		if str(meta.get("ascended_id", "")) == ascended_id_or_char_id or str(meta.get("character_id", "")) == ascended_id_or_char_id:
			out.append(st.duplicate(true))
	return out

func get_story(story_id: String) -> Dictionary:
	for st in _story_log:
		if typeof(st) == TYPE_DICTIONARY and str(st.get("story_id", "")) == story_id:
			return st
	return {}

# ---------------- 飞升资格 ----------------

func _candidate_key(world_id: String, host_id: String) -> String:
	return world_id + "|" + host_id

func _host_in_active_battle(world: WorldInstance, host: CharacterInstance) -> bool:
	if host.in_battle or host.in_battle_id != "":
		return true
	if world == null or typeof(world.active_battle) != TYPE_DICTIONARY:
		return false
	var ab: Dictionary = world.active_battle
	if ab.is_empty():
		return false
	for key in ["team0", "team1", "combatants", "participants"]:
		var raw = ab.get(key, [])
		if typeof(raw) == TYPE_ARRAY:
			for item in raw:
				if item is CharacterInstance and item.character_id == host.character_id:
					return true
				if typeof(item) == TYPE_DICTIONARY and (str(item.get("character_id", "")) == host.character_id or str(item.get("id", "")) == host.character_id):
					return true
				if str(item) == host.character_id:
					return true
	return false

func _goals_completed(host: CharacterInstance) -> Array:
	var out: Array = []
	for g in host.long_term_goals:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "")) in ["completed", "done", "achieved"]:
			out.append(str(g.get("name", g.get("type", "重要人生目标"))))
	for g in host.short_term_goals:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "")) in ["completed", "done", "achieved"]:
			out.append(str(g.get("name", g.get("type", "短期目标"))))
	for ev in host.personal_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("type", "")) in ["goal_completed", "long_goal_completed", "important_goal_completed"]:
			out.append(str(ev.get("text", ev.get("description", "重要人生目标"))))
	return out

func _check_eligibility(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var elig_cfg: Dictionary = config.get("eligibility", {}) if typeof(config.get("eligibility", {})) == TYPE_DICTIONARY else {}
	var checks: Dictionary = {}
	var reasons: Array = []
	checks["host_alive"] = host != null and host.alive and not host.ascended
	if not checks["host_alive"]:
		reasons.append("宿主不存在、已身故或已经飞升")
	checks["player_host"] = host != null and host.system_id != "" and not host.is_competitor
	if host != null and host.system_id == "" and host.ascended:
		checks["player_host"] = false
		reasons.append("宿主已飞升")
	elif not checks["player_host"]:
		reasons.append("不是已绑定玩家系统的宿主")
	checks["world_valid"] = world != null and str(world.world_flags.get("world_state", "normal")) != WorldInstance.WORLD_STATE_COLLAPSED
	if bool(elig_cfg.get("require_connected_world", true)):
		checks["world_valid"] = checks["world_valid"] and world != null and world.connection_state == WorldInstance.CONNECTION_CONNECTED
	if not checks["world_valid"]:
		reasons.append("世界未连接或已崩溃")
	checks["system_bound"] = false
	if host != null:
		var sys := find_system_by_id(host.system_id)
		checks["system_bound"] = sys != null and sys.bound_host_id == host.character_id and sys.bound_world_id == (world.world_id if world != null else "") and sys.deployment_state == SystemInstance.DEPLOYMENT_DEPLOYED
	if not checks["system_bound"]:
		reasons.append("缺少有效的系统绑定")
	checks["not_fallen"] = host != null and not host.demon_fallen and host.purification_state != "fallen" and host.corruption_stage < 5
	if not checks["not_fallen"]:
		reasons.append("宿主已完全堕魔，无法正常飞升")
	checks["not_in_battle"] = host != null and not _host_in_active_battle(world, host)
	if not checks["not_in_battle"]:
		reasons.append("宿主正处于未结算战斗中")
	checks["last_realm"] = false
	var limit: int = world.get_realm_limit() if world != null else 0
	if host != null and world != null and bool(elig_cfg.get("require_last_realm", true)):
		checks["last_realm"] = host.realm >= limit
	elif host != null:
		checks["last_realm"] = true
	if not checks["last_realm"]:
		reasons.append("尚未达到本世界最高境界")
	checks["full_progress"] = false
	if host != null:
		var definition: WorldDefinition = world_manager.get_world_definition(world) if world_manager != null and world != null else null
		var req: int = definition.get_realm_required_progress(host.realm) if definition != null else StarConfig.get_realm_required_progress(host.realm)
		checks["full_progress"] = (not bool(elig_cfg.get("require_full_progress", true))) or host.cultivation_progress >= req
	if not checks["full_progress"]:
		reasons.append("最高境界尚未圆满")
	checks["goal_or_alternative"] = false
	var goal_names: Array = _goals_completed(host) if host != null else []
	if not goal_names.is_empty():
		checks["goal_or_alternative"] = true
	else:
		var alt: Dictionary = elig_cfg.get("alternative_goal", {}) if typeof(elig_cfg.get("alternative_goal", {})) == TYPE_DICTIONARY else {}
		var alt_reasons: Array = []
		if host != null:
			if host.breakthrough_count >= int(alt.get("min_breakthroughs", 1)):
				alt_reasons.append("突破次数达到 %d（登临本界绝巅的合法替代目标）" % host.breakthrough_count)
			if host.reputation >= int(alt.get("min_reputation", 15)):
				alt_reasons.append("声望达到 %d" % host.reputation)
			if world != null and world.faith_contribution >= int(alt.get("min_world_faith_contribution", 5)):
				alt_reasons.append("世界信仰贡献达到 %d" % world.faith_contribution)
		checks["goal_or_alternative"] = not alt_reasons.is_empty()
	if not checks["goal_or_alternative"]:
		reasons.append("尚未完成重要人生目标，也未达成合法替代目标")
	# 新设定：飞升者必须是此界唯一的最高境界修行者
	checks["sole_peak"] = false
	var peak_rivals: Array = []
	if host != null and world != null:
		for c in world.characters:
			if c is CharacterInstance and c.character_id != host.character_id and c.alive and not c.ascended and int(c.realm) >= limit:
				peak_rivals.append(c.name)
		checks["sole_peak"] = peak_rivals.is_empty()
	if not checks["sole_peak"]:
		reasons.append("此界尚有其他最高境界修行者（%s）在世，须先将其除去方可飞升" % "、".join(peak_rivals))
	var eligible: bool = true
	for k in checks:
		if not bool(checks[k]):
			eligible = false
			break
	var rank: String = StarConfig.get_ascension_rank(world.stars) if world != null else "A"
	return {"eligible": eligible, "reasons": reasons, "checks": checks, "rank": rank, "goal_names": goal_names, "realm_limit": limit, "peak_rivals": peak_rivals}

func evaluate_host(world_id: String, host_id: String) -> Dictionary:
	_ensure_refs()
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	if world == null:
		return {"eligible": false, "reasons": ["世界不存在"], "state": "not_eligible", "checks": {}, "rank": "A"}
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return {"eligible": false, "reasons": ["宿主不存在"], "state": "not_eligible", "checks": {}, "rank": "A"}
	var res: Dictionary = _check_eligibility(world, host)
	var key: String = _candidate_key(world_id, host_id)
	var rec: Dictionary = _candidates.get(key, {})
	var prev_state: String = str(rec.get("state", ""))
	var state: String = prev_state
	if prev_state in ["invited", "accepted", "deferred", "declined", "ascending", "ascended"]:
		state = prev_state
	else:
		state = "eligible" if bool(res.get("eligible", false)) else "not_eligible"
	res["state"] = state
	res["record"] = rec.duplicate(true)
	# 仅在首次满足资格时产生一次飞升通知，并同步 0.7 飞升资格记录
	if bool(res.get("eligible", false)) and not _notified_eligible.has(key):
		_notified_eligible[key] = true
		if typeof(world.ascension_state) != TYPE_DICTIONARY:
			world.ascension_state = {"qualified_ids": [], "ranks": {}, "updated_day": -1}
		var qids = world.ascension_state.get("qualified_ids", [])
		if typeof(qids) != TYPE_ARRAY:
			qids = []
		if not qids.has(host_id):
			qids.append(host_id)
		world.ascension_state["qualified_ids"] = qids
		var ranks: Dictionary = world.ascension_state.get("ranks", {}) if typeof(world.ascension_state.get("ranks", {})) == TYPE_DICTIONARY else {}
		ranks[host_id] = str(res.get("rank", "A"))
		world.ascension_state["ranks"] = ranks
		world.ascension_state["updated_day"] = world.world_time
		host.ascension_eligible = true
		host.ascension_rank = str(res.get("rank", "A"))
		_notify_eligible(world, host, res)
	# 刷新候选记录
	if rec.is_empty() or not (prev_state in ["invited", "accepted", "ascending", "ascended"]):
		rec["world_id"] = world_id
		rec["character_id"] = host_id
		rec["state"] = state if not (prev_state in ["accepted"]) else prev_state
		rec["eligible"] = bool(res.get("eligible", false))
		rec["rank"] = str(res.get("rank", "A"))
		rec["reasons"] = (res.get("reasons", []) as Array).duplicate()
		_candidates[key] = rec
	return res

## 只读资格预览：不写候选记录、不更新 ascension_state、不写记忆/历史、不发送通知。
func evaluate_host_read_only(world_id: String, host_id: String) -> Dictionary:
	_ensure_refs()
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	if world == null:
		return {"eligible": false, "reasons": ["世界不存在"], "state": "not_eligible", "checks": {}, "rank": "A", "record": {}}
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return {"eligible": false, "reasons": ["宿主不存在"], "state": "not_eligible", "checks": {}, "rank": "A", "record": {}}
	var res: Dictionary = _check_eligibility(world, host)
	var key: String = _candidate_key(world_id, host_id)
	var rec: Dictionary = _candidates.get(key, {})
	var prev_state: String = str(rec.get("state", ""))
	var state: String = prev_state
	if not (prev_state in ["invited", "accepted", "deferred", "declined", "ascending", "ascended"]):
		state = "eligible" if bool(res.get("eligible", false)) else "not_eligible"
	var view_rec: Dictionary = rec.duplicate(true)
	view_rec["world_id"] = world_id
	view_rec["character_id"] = host_id
	view_rec["state"] = state
	view_rec["eligible"] = bool(res.get("eligible", false))
	view_rec["rank"] = str(res.get("rank", rec.get("rank", "A")))
	view_rec["reasons"] = (res.get("reasons", []) as Array).duplicate()
	res["state"] = state
	res["record"] = view_rec
	return res

func refresh_eligible_hosts_read_only(world_id: String = "") -> Array:
	_ensure_refs()
	var out: Array = []
	if world_manager == null:
		return out
	var worlds: Array = []
	if world_id != "":
		var w: WorldInstance = world_manager.get_world(world_id)
		if w != null:
			worlds.append(w)
	else:
		worlds.append_array(world_manager.get_connected_worlds())
	for w in worlds:
		for raw in w.characters:
			if not (raw is CharacterInstance):
				continue
			var host: CharacterInstance = raw
			if host.is_competitor or host.ascended or host.system_id == "":
				continue
			var res: Dictionary = evaluate_host_read_only(w.world_id, host.character_id)
			if bool(res.get("eligible", false)):
				out.append({"world_id": w.world_id, "world_name": w.name, "character_id": host.character_id, "name": host.name, "rank": str(res.get("rank", "A")), "state": str(res.get("state", "eligible")), "reasons": res.get("reasons", [])})
	return out

## 飞升台专用只读候选集合：包含既有候选/飞升记录以及当前纯资格计算结果，不提交任何状态。
func get_platform_candidates() -> Array:
	_ensure_refs()
	var out: Array = []
	var seen: Dictionary = {}
	if world_manager == null:
		return out
	for w in world_manager.get_connected_worlds():
		if w == null:
			continue
		for raw in w.characters:
			if not (raw is CharacterInstance):
				continue
			var host: CharacterInstance = raw
			if host.is_competitor:
				continue
			var key: String = _candidate_key(w.world_id, host.character_id)
			var existing: Dictionary = _candidates.get(key, {})
			if host.system_id == "" and existing.is_empty():
				continue
			var eval_res: Dictionary = evaluate_host_read_only(w.world_id, host.character_id)
			var rec: Dictionary = eval_res.get("record", {})
			out.append(rec.duplicate(true) if typeof(rec) == TYPE_DICTIONARY else existing.duplicate(true))
			seen[key] = true
	# 保留旧逻辑中仍可读取的既有记录（例如已归档来源或特殊测试夹具），但绝不因读取新建记录。
	for key2 in _candidates:
		if seen.has(key2):
			continue
		var rec2 = _candidates[key2]
		if typeof(rec2) == TYPE_DICTIONARY:
			out.append((rec2 as Dictionary).duplicate(true))
	out.sort_custom(func(a, b): return str(a.get("world_id", "") + a.get("character_id", "")) < str(b.get("world_id", "") + b.get("character_id", "")))
	return out

func _notify_eligible(world: WorldInstance, host: CharacterInstance, res: Dictionary) -> void:
	var text: String = "飞升通知：%s 在 %s 已达 %s 圆满，满足飞升资格（%s）。可在飞升台发出接引邀请。" % [host.name, world.name, world.get_realm_name(host.realm), str(res.get("rank", "A"))]
	host.add_memory(world.world_time, "ascension_eligible", text, 30)
	host.personal_history.append({"type": "ascension_eligible", "day": world.world_time, "text": text})
	if event_manager != null:
		event_manager.record_main_event("ascension_eligible", [world.world_id + ":" + host.character_id], {"world_id": world.world_id, "character_id": host.character_id, "rank": str(res.get("rank", "A"))}, {"_narrative": text})
	ascension_state_changed.emit()

func refresh_eligible_hosts(world_id: String = "") -> Array:
	_ensure_refs()
	var out: Array = []
	if world_manager == null:
		return out
	var worlds: Array = []
	if world_id != "":
		var w: WorldInstance = world_manager.get_world(world_id)
		if w != null:
			worlds.append(w)
	else:
		worlds.append_array(world_manager.get_connected_worlds())
	for w in worlds:
		for raw in w.characters:
			if not (raw is CharacterInstance):
				continue
			var host: CharacterInstance = raw
			if host.is_competitor or host.ascended:
				continue
			if host.system_id == "":
				continue
			var res: Dictionary = evaluate_host(w.world_id, host.character_id)
			if bool(res.get("eligible", false)):
				out.append({"world_id": w.world_id, "world_name": w.name, "character_id": host.character_id, "name": host.name, "rank": str(res.get("rank", "A")), "state": str(res.get("state", "eligible")), "reasons": res.get("reasons", [])})
	return out

func get_candidates(world_id: String = "", include_all: bool = false) -> Array:
	_ensure_refs()
	if world_id != "":
		refresh_eligible_hosts(world_id)
	else:
		refresh_eligible_hosts()
	var out: Array = []
	for key in _candidates:
		var rec: Dictionary = _candidates[key]
		var wid: String = str(rec.get("world_id", ""))
		if world_id != "" and wid != world_id:
			continue
		if not include_all and not bool(rec.get("eligible", false)) and not (str(rec.get("state", "")) in ["invited", "accepted", "deferred", "declined", "ascending", "ascended"]):
			continue
		out.append(rec.duplicate(true))
	out.sort_custom(func(a, b): return str(a.get("world_id", "") + a.get("character_id", "")) < str(b.get("world_id", "") + b.get("character_id", "")))
	return out

func get_candidate_record(world_id: String, host_id: String) -> Dictionary:
	return _candidates.get(_candidate_key(world_id, host_id), {})

# ---------------- 邀请与宿主自主决定 ----------------

func _count_help_and_risk(host: CharacterInstance) -> Dictionary:
	var help_count: int = 0
	var high_risk_count: int = 0
	for ev in host.personal_history:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var t: String = str(ev.get("type", ""))
		var txt: String = str(ev.get("text", ev.get("description", ""))) + str(ev.get("reason", ""))
		if t in ["host_purified", "advice_accepted", "quest_rewarded", "system_help", "host_rescued", "purified"]:
			help_count += 1
		if txt.find("高风险") >= 0 or txt.find("险死") >= 0 or t in ["high_risk_quest", "risk_task"]:
			high_risk_count += 1
	for mem in host.important_memories:
		var mt: String = _memory_text(mem)
		if mt.find("主神") >= 0 or mt.find("系统") >= 0 or mt.find("帮助") >= 0:
			help_count += 1
		if mt.find("险死") >= 0 or mt.find("高风险") >= 0:
			high_risk_count += 1
	for c in host.corruption_history:
		if typeof(c) == TYPE_DICTIONARY and str(c.get("event", c.get("type", c.get("action", "")))) == "purified":
			help_count += 1
	return {"help_count": help_count, "high_risk_count": high_risk_count}

func _memory_text(mem) -> String:
	if typeof(mem) == TYPE_DICTIONARY:
		for key in ["text", "summary", "content", "description", "narrative"]:
			if mem.has(key):
				return str(mem.get(key, ""))
		return str(mem)
	return str(mem)

func _relationship_attachment(host: CharacterInstance, world: WorldInstance) -> Dictionary:
	var names: Array = []
	var threshold: int = int((config.get("attachment", {}) as Dictionary).get("positive_relation_threshold", 20))
	var count: int = 0
	var sorted: Array = []
	for tid in host.relationships:
		var aff: int = int(host.relationships[tid])
		if aff >= threshold:
			count += 1
			sorted.append({"id": str(tid), "affection": aff})
		elif str(tid) in host.relations and typeof(host.relations[tid]) == TYPE_DICTIONARY:
			var rec: Dictionary = host.relations[tid]
			var eff: int = int(rec.get("affection", 0)) + int(rec.get("trust", 0)) / 2 - int(rec.get("hostility", 0))
			if eff >= threshold:
				count += 1
				sorted.append({"id": str(tid), "affection": eff})
	sorted.sort_custom(func(a, b): return int(a["affection"]) > int(b["affection"]))
	for item in sorted:
		var ch: CharacterInstance = world.get_character(str(item["id"])) if world != null else null
		if ch != null:
			names.append(ch.name)
		if names.size() >= 3:
			break
	if names.is_empty():
		names.append("门中故人")
	return {"count": count, "names": names}

func _trait_value(host: CharacterInstance, key: String, fallback: float = 50.0) -> float:
	if typeof(host.personality_traits) == TYPE_DICTIONARY:
		return float(host.personality_traits.get(key, fallback))
	return fallback

func _decision_mechanics(host: CharacterInstance, world: WorldInstance, invite_count: int) -> Dictionary:
	var dcfg: Dictionary = config.get("decision", {}) if typeof(config.get("decision", {})) == TYPE_DICTIONARY else {}
	var hr: Dictionary = _count_help_and_risk(host)
	var attachment: Dictionary = _relationship_attachment(host, world)
	var ambition: float = _trait_value(host, "ambition") / 100.0
	var trust: float = clampf(float(host.system_trust) / 100.0, 0.0, 1.0)
	var gratitude: float = clampf(float(hr["help_count"]) / 5.0, 0.0, 1.0)
	var suspicion: float = clampf(float(hr["high_risk_count"]) / 5.0 + (0.3 if host.host_corruption_refused_advice else 0.0), 0.0, 1.0)
	var attach_norm: float = clampf(float(attachment["count"]) / 5.0, 0.0, 1.0)
	var goals_done: bool = not _goals_completed(host).is_empty()
	var accept: float = float(dcfg.get("base_accept", 0.48))
	accept += trust * float(dcfg.get("trust_weight", 0.32))
	accept += gratitude * float(dcfg.get("gratitude_weight", 0.10))
	accept -= suspicion * float(dcfg.get("suspicion_weight", 0.10))
	accept += ambition * float(dcfg.get("ambition_weight", 0.12))
	accept -= attach_norm * float(dcfg.get("attachment_weight", 0.12))
	if goals_done:
		accept += float(dcfg.get("goals_completed_bonus", 0.05))
	accept += float(invite_count) * float(dcfg.get("reinvite_bonus", 0.14))
	accept = clampf(accept, float(dcfg.get("min_chance", 0.05)), float(dcfg.get("max_chance", 0.95)))
	var seed_value: int = int(hash("%d|%s|%s|%d|%d" % [int(world.seed), host.character_id, world.world_id, invite_count, int(dcfg.get("rng_salt", 8017))]))
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed_value) + 1
	var roll: float = rng.randf()
	var defer_chance: float = float(dcfg.get("defer_base_chance", 0.25)) + attach_norm * 0.12
	var decision: String = "declined"
	if roll < accept:
		decision = "accepted"
	elif roll < accept + defer_chance:
		decision = "deferred"
	var reasons: Array = []
	if gratitude >= 0.4:
		reasons.append("感念主神与系统多次相助")
	if trust >= 0.6:
		reasons.append("对主神信任深厚")
	if suspicion >= 0.4:
		reasons.append("对高风险任务心存疑虑")
	if attach_norm >= 0.4:
		reasons.append("牵挂原世界亲友")
	if ambition >= 0.6:
		reasons.append("心怀向道之志")
	if invite_count > 0:
		reasons.append("第 %d 次邀请" % (invite_count + 1))
	return {
		"trust": trust, "gratitude": gratitude, "suspicion": suspicion, "ambition": ambition,
		"attachment": attach_norm, "attachment_count": int(attachment["count"]), "attachment_names": attachment["names"],
		"help_count": int(hr["help_count"]), "high_risk_count": int(hr["high_risk_count"]),
		"goals_completed": goals_done, "accept_chance": accept, "defer_chance": defer_chance,
		"roll": roll, "decision": decision, "reasons": reasons, "invite_count": invite_count,
	}

func invite_host(world_id: String, host_id: String, options: Dictionary = {}) -> Dictionary:
	_ensure_refs()
	_load_config()
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	if world == null:
		return {"ok": false, "reason": "世界不存在"}
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return {"ok": false, "reason": "宿主不存在"}
	if get_platform_level() <= 0:
		return {"ok": false, "reason": "尚未建造飞升台"}
	if host.ascended:
		return {"ok": false, "reason": "该宿主已经飞升"}
	var ev: Dictionary = evaluate_host(world_id, host_id)
	if not bool(ev.get("eligible", false)):
		return {"ok": false, "reason": "；".join(ev.get("reasons", [])) if typeof(ev.get("reasons", [])) == TYPE_ARRAY and not (ev.get("reasons", []) as Array).is_empty() else "尚不满足飞升条件", "eligibility": ev}
	var key: String = _candidate_key(world_id, host_id)
	var rec: Dictionary = _candidates.get(key, {})
	if not rec.is_empty():
		var st: String = str(rec.get("state", ""))
		if st == "accepted":
			return {"ok": true, "decision": "accepted", "state": "accepted", "reason": "宿主已接受邀请，可进行接引", "already": true, "record": rec.duplicate(true)}
		var cooldown_until: int = int(rec.get("cooldown_until_tick", 0))
		if _main_tick < cooldown_until and not bool(options.get("ignore_cooldown", false)) and str(options.get("force_decision", "")) == "":
			return {"ok": false, "reason": "邀请冷却中，剩余 %d 个时辰" % (cooldown_until - _main_tick), "cooldown_until_tick": cooldown_until}
	var invite_count: int = int(rec.get("invite_count", 0))
	var mech: Dictionary = _decision_mechanics(host, world, invite_count)
	var decision: String = str(options.get("force_decision", "")) if str(options.get("force_decision", "")) in ["accepted", "deferred", "declined"] else str(mech["decision"])
	mech["decision"] = decision
	var dcfg: Dictionary = config.get("decision", {}) if typeof(config.get("decision", {})) == TYPE_DICTIONARY else {}
	var cooldown_ticks: int = int(dcfg.get("invite_cooldown_ticks", 6))
	rec["world_id"] = world_id
	rec["character_id"] = host_id
	rec["state"] = decision
	rec["invite_count"] = invite_count + 1
	rec["invite_count_total"] = int(rec.get("invite_count_total", 0)) + 1
	rec["last_invite_tick"] = _main_tick
	rec["cooldown_until_tick"] = _main_tick + cooldown_ticks
	rec["decision_reason"] = "；".join(mech.get("reasons", []))
	rec["decision_mechanics"] = mech.duplicate(true)
	rec["respected"] = false
	_candidates[key] = rec
	var story: Dictionary = _compose_invitation_story(world, host, decision, mech, str(ev.get("rank", "A")))
	var inv: Dictionary = {
		"invitation_id": "inv_%04d" % (_invitations.size() + 1),
		"world_id": world_id, "character_id": host_id, "character_name": host.name,
		"rank": str(ev.get("rank", "A")), "decision": decision, "tick": _main_tick,
		"story_id": str(story.get("story_id", "")), "mechanics": mech.duplicate(true),
	}
	_invitations.append(inv)
	host.personal_history.append({"type": "ascension_invited", "day": world.world_time, "decision": decision, "text": "主神通过飞升台发出接引邀请：" + _decision_label(decision)})
	ascension_state_changed.emit()
	if main_line_manager != null and main_line_manager.has_method("refresh"):
		main_line_manager.refresh()
	return {"ok": true, "decision": decision, "state": decision, "story_id": str(story.get("story_id", "")), "mechanics": mech, "record": rec.duplicate(true)}

func _decision_label(decision: String) -> String:
	match decision:
		"accepted":
			return "宿主接受邀请"
		"deferred":
			return "宿主希望暂缓"
		"declined":
			return "宿主婉拒"
		_:
			return "等待答复"

func defer_invitation(world_id: String, host_id: String, reason: String = "") -> Dictionary:
	_ensure_refs()
	var key: String = _candidate_key(world_id, host_id)
	if not _candidates.has(key):
		return {"ok": false, "reason": "尚无邀请记录"}
	var rec: Dictionary = _candidates[key]
	if not (str(rec.get("state", "")) in ["accepted", "deferred", "eligible"]):
		return {"ok": false, "reason": "当前状态无法暂缓接引"}
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	rec["state"] = "deferred"
	rec["player_deferred"] = true
	rec["defer_reason"] = reason
	rec["cooldown_until_tick"] = _main_tick + int((config.get("decision", {}) as Dictionary).get("invite_cooldown_ticks", 6))
	_candidates[key] = rec
	var paragraphs: Array = []
	var title: String = "暂缓接引 · " + (host.name if host != null else host_id)
	if host != null and world != null:
		paragraphs.append("主神选择暂缓接引 %s。%s 仍留在 %s，等待更合适的时机。" % [host.name, host.name, world.name])
		if reason != "":
			paragraphs.append("暂缓缘由：" + reason)
		host.personal_history.append({"type": "ascension_deferred_by_god", "day": world.world_time, "text": reason})
	var story: Dictionary = _add_story("deferred", title, paragraphs, {"world_id": world_id, "character_id": host_id, "decision": "deferred"})
	ascension_state_changed.emit()
	return {"ok": true, "state": "deferred", "story_id": str(story.get("story_id", ""))}

func respect_host_choice(world_id: String, host_id: String) -> Dictionary:
	_ensure_refs()
	var key: String = _candidate_key(world_id, host_id)
	if not _candidates.has(key):
		return {"ok": false, "reason": "无飞升记录"}
	var rec: Dictionary = _candidates[key]
	if not (str(rec.get("state", "")) in ["declined", "deferred", "accepted"]):
		return {"ok": false, "reason": "当前状态无需确认宿主选择"}
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	rec["respected"] = true
	rec["respected_tick"] = _main_tick
	_candidates[key] = rec
	var paragraphs: Array = []
	if host != null and world != null:
		paragraphs.append("主神尊重 %s 留在 %s 的选择。飞升并非唯一道路，%s 的人生仍被记录。" % [host.name, world.name, host.name])
		host.personal_history.append({"type": "ascension_declined_respected", "day": world.world_time, "text": "主神尊重宿主留在原世界的选择"})
	var story: Dictionary = _add_story("respect_choice", "尊重选择 · " + (host.name if host != null else host_id), paragraphs, {"world_id": world_id, "character_id": host_id})
	ascension_state_changed.emit()
	return {"ok": true, "respected": true, "story_id": str(story.get("story_id", ""))}

# ---------------- 接引飞升 ----------------

func confirm_ascension(world_id: String, host_id: String, options: Dictionary = {}) -> Dictionary:
	_ensure_refs()
	_load_config()
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	if world == null:
		return {"ok": false, "reason": "世界不存在"}
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return {"ok": false, "reason": "宿主不存在"}
	var settlement_id: String = "ascend:%s:%s" % [world_id, host_id]
	if _settlement_ids.has(settlement_id):
		var existing: AscendedCharacter = get_ascended_by_origin(world_id, host_id)
		return {"ok": true, "already_granted": true, "ascended_id": existing.ascended_id if existing != null else "", "ascended": existing, "settlement_id": settlement_id}
	var key: String = _candidate_key(world_id, host_id)
	var rec: Dictionary = _candidates.get(key, {})
	if str(rec.get("state", "")) != "accepted":
		return {"ok": false, "reason": "宿主尚未接受飞升邀请"}
	if get_platform_level() <= 0:
		return {"ok": false, "reason": "尚未建造飞升台"}
	var ev: Dictionary = _check_eligibility(world, host)
	if not bool(ev.get("eligible", false)):
		return {"ok": false, "reason": "条件已变化：" + "；".join(ev.get("reasons", []))}
	var rank: String = str(ev.get("rank", StarConfig.get_ascension_rank(world.stars)))
	var a: AscendedCharacter = AscendedCharacter.create_from_host(host, world, rank, config, _main_tick, self)
	rec = _candidates.get(key, rec)
	rec["state"] = "ascended"
	rec["ascended_id"] = a.ascended_id
	rec["ascended_tick"] = _main_tick
	_candidates[key] = rec
	_settlement_ids[settlement_id] = true
	# 1) 原世界宿主冻结：保留人物/关系/记忆/身份，但停止一切原世界行动
	host.ascended = true
	host.ascended_id = a.ascended_id
	host.ascension_tick = _main_tick
	host.current_action = "ascended"
	host.action_state = "ascended"
	host.in_battle = false
	host.in_battle_id = ""
	# 2) 系统解绑：保留原绑定历史，系统回到待投放
	var sys: SystemInstance = find_system_by_id(host.system_id)
	if sys != null:
		sys.bind_history.append({"action": "ascension_unbind", "host_id": host.character_id, "world_id": world.world_id, "tick": _main_tick, "ascended_id": a.ascended_id})
		sys.bound_host_id = ""
		sys.bound_world_id = ""
		sys.deployment_state = SystemInstance.DEPLOYMENT_IDLE
	world.deployed_system_ids.erase(host.system_id)
	host.system_id = ""
	host.system_suspended = true
	# 3) 任务与预留资源安全处理
	var quest_result: Dictionary = {}
	if quest_manager != null and quest_manager.has_method("handle_host_ascension"):
		quest_result = quest_manager.handle_host_ascension(world, host)
	# 4) 宿主主动赠予主神一件超品道具（每个宿主飞升只结算一次）
	var gift_res: Dictionary = TreasureManager.grant_host_gift(host, "", "ascension_gift:%s:%s" % [world_id, host_id], _main_tick, world_id)
	if bool(gift_res.get("ok", false)):
		a.gift_instance_id = str(gift_res.get("instance_id", ""))
		_pending_gift_claim[host_id] = str(gift_res.get("instance_id", ""))
	# 5) 携带道具（由宿主实际持有的超品道具决定）
	var carry_raw = options.get("carry_items", [])
	if typeof(carry_raw) == TYPE_ARRAY and not (carry_raw as Array).is_empty():
		TreasureManager.grant_ascension_carry(a.ascended_id, world_id, host_id, carry_raw, _main_tick)
	# 6) 飞升者加入神域
	a.location_id = "main_temple"
	a.map_position = {"x": 0.0, "y": 0.0}
	a.target_position = a.map_position.duplicate()
	a.activity = "arriving"
	_ascended[a.ascended_id] = a
	_ascended_order.append(a.ascended_id)
	# 7) 原世界飞升记录
	var asc_state: Dictionary = world.ascension_state
	if typeof(asc_state.get("ascended_ids", null)) != TYPE_ARRAY:
		asc_state["ascended_ids"] = []
	var asc_ids_arr: Array = asc_state["ascended_ids"]
	asc_ids_arr.append(a.ascended_id)
	asc_state["ascended_ids"] = asc_ids_arr
	asc_state["last_ascended_tick"] = _main_tick
	asc_state["last_ascended_id"] = a.ascended_id
	world.ascension_state = asc_state
	var ascend_text: String = "%s 自 %s 飞升神域，评级 %s，原系统 %s 已解绑并保留绑定历史。" % [host.name, world.name, a.ascension_rank, a.original_system_id]
	host.add_memory(world.world_time, "ascension", ascend_text, 30)
	host.personal_history.append({"type": "ascension", "day": world.world_time, "tick": _main_tick, "ascended_id": a.ascended_id, "rank": a.ascension_rank, "text": ascend_text})
	# 8) 飞升剧情：告别 → 登神长阶 → 初见主神 → 系统起源 → 结识先飞升者
	var farewell: Dictionary = _compose_farewell_story(world, host, a)
	var arrival: Dictionary = _compose_arrival_story(world, a)
	var first_meeting: Dictionary = _compose_first_meeting_story(world, a)
	var origin_story: Dictionary = _compose_system_origin_story(a)
	var had_others: bool = get_all_ascended().size() > 1
	if had_others:
		_compose_meet_ascended_story(a)
	var arrival_text: String = ""
	var arrival_ps = arrival.get("paragraphs", [])
	if typeof(arrival_ps) == TYPE_ARRAY and not (arrival_ps as Array).is_empty():
		arrival_text = str(arrival_ps[0])
	var meeting_text: String = ""
	var meeting_ps = first_meeting.get("paragraphs", [])
	if typeof(meeting_ps) == TYPE_ARRAY and not (meeting_ps as Array).is_empty():
		meeting_text = str(meeting_ps[0])
	if event_manager != null:
		event_manager.record_main_event("ascension_complete", [a.ascended_id], {"ascended_id": a.ascended_id, "world_id": world_id, "character_id": host_id, "rank": a.ascension_rank}, {"_narrative": "%s\n%s" % [arrival_text if arrival_text != "" else ascend_text, meeting_text]})
		if world_manager != null and world_manager.has_method("get_world_definition"):
			var def: WorldDefinition = world_manager.get_world_definition(world)
			if def != null:
				event_manager.record_event(world, "host_ascended", [host.character_id], host.location_id, {"ascended_id": a.ascended_id, "rank": a.ascension_rank}, {"_narrative": ascend_text}, def)
	_first_ascension_done = true
	ascension_completed.emit(a)
	ascension_state_changed.emit()
	if invasion_manager != null and invasion_manager.has_method("on_ascension_completed"):
		invasion_manager.on_ascension_completed(a)
	if main_line_manager != null and main_line_manager.has_method("refresh"):
		main_line_manager.refresh()
	return {"ok": true, "already_granted": false, "ascended_id": a.ascended_id, "ascended": a, "settlement_id": settlement_id, "quest_result": quest_result, "gift": gift_res, "stories": [str(farewell.get("story_id", "")), str(arrival.get("story_id", "")), str(first_meeting.get("story_id", "")), str(origin_story.get("story_id", ""))]}

# ---------------- 剧情模板（基于真实历史条件） ----------------

func _story_text(key: String) -> String:
	var stories = config.get("stories", {})
	if typeof(stories) != TYPE_DICTIONARY:
		return ""
	var melodies = stories.get("melodies", {})
	if typeof(melodies) == TYPE_DICTIONARY and melodies.has(key):
		return str(melodies.get(key, ""))
	return str(stories.get(key, ""))

func _latest_memory_text(host: CharacterInstance) -> String:
	for i in range(host.important_memories.size() - 1, -1, -1):
		var t: String = _memory_text(host.important_memories[i])
		if t != "":
			return t
	for i in range(host.memories.size() - 1, -1, -1):
		var t2: String = _memory_text(host.memories[i])
		if t2 != "":
			return t2
	return ""

func _add_story(stage: String, title: String, paragraphs: Array, meta: Dictionary = {}) -> Dictionary:
	_next_story_seq += 1
	var story: Dictionary = {
		"story_id": "story_%04d" % _next_story_seq,
		"stage": stage, "title": title, "paragraphs": paragraphs.duplicate(), "meta": meta.duplicate(true),
		"main_tick": _main_tick,
	}
	_story_log.append(story)
	if _story_log.size() > 200:
		_story_log.pop_front()
	story_recorded.emit(story)
	return story

func _fill(text: String, values: Dictionary) -> String:
	var out: String = text
	for k in values:
		out = out.replace("{" + str(k) + "}", str(values[k]))
	return out

func _compose_invitation_story(world: WorldInstance, host: CharacterInstance, decision: String, mech: Dictionary, rank: String) -> Dictionary:
	var realm_name: String = world.get_realm_name(host.realm) if world != null else StarConfig.get_realm_name(host.realm)
	var attachment_names: Array = mech.get("attachment_names", []) if typeof(mech.get("attachment_names", [])) == TYPE_ARRAY else ["门中故人"]
	var att_text: String = "、".join(attachment_names) if not attachment_names.is_empty() else "门中故人"
	var goal_names: Array = _goals_completed(host)
	var goal_line: String = ("你已完成「%s」，" % str(goal_names[0])) if not goal_names.is_empty() else ("你以 %d 次突破走到此界之巅，" % host.breakthrough_count)
	var corruption_line: String = ""
	if host.corruption_history.size() > 0 or host.corruption_stage > 0 or host.purification_state == "purified":
		corruption_line = "那些被魔气侵蚀又挣扎回来的记忆并未消失，反而成了此刻判断的底色。"
	else:
		corruption_line = "一路行来，你守护本心，未被魔气吞没。"
	var paragraphs: Array = []
	paragraphs.append("%s · %d星世界 ｜ 评级 %s\n在 %s 的 %s 之巅，%s 已停留 %d 个世界日，累计突破 %d 次，声望 %d。" % [world.name, world.stars, rank, world.name, realm_name, host.name, world.world_time, host.breakthrough_count, host.reputation])
	var recent: String = _latest_memory_text(host)
	if recent != "":
		paragraphs.append("记忆深处仍清晰的一幕：%s" % recent)
	paragraphs.append(_fill(_story_text("invite_goal"), {"host": host.name, "realm_name": realm_name, "goal_line": goal_line}))
	if int(mech.get("help_count", 0)) > 0:
		paragraphs.append(_fill(_story_text("invite_grateful"), {"host": host.name, "help_count": int(mech.get("help_count", 0)), "corruption_line": corruption_line}))
	if int(mech.get("high_risk_count", 0)) > 0 or float(mech.get("suspicion", 0.0)) >= 0.4:
		paragraphs.append(_fill(_story_text("invite_suspicious"), {"host": host.name}))
	if int(mech.get("attachment_count", 0)) > 0:
		paragraphs.append(_fill(_story_text("invite_attachment"), {"host": host.name, "attachment_names": att_text}))
	match decision:
		"accepted":
			paragraphs.append("%s 抬起头，给出了自己的答复：%s" % [host.name, ("「若神域需要我，我愿登阶。」" if float(mech.get("gratitude", 0.0)) >= 0.4 else "「我想看看更高的天。」")])
		"deferred":
			paragraphs.append(_fill(_story_text("defer"), {"host": host.name}))
		_:
			paragraphs.append(_fill(_story_text("decline"), {"host": host.name, "world_name": world.name}))
	var title: String = "飞升邀请 · %s（%s）" % [host.name, _decision_label(decision)]
	var choices: Array = []
	if decision == "accepted":
		choices = ["举行飞升接引", "暂缓接引", "查看宿主人生"]
	elif decision == "deferred":
		choices = ["等待宿主", "暂缓接引", "查看宿主人生"]
	else:
		choices = ["尊重宿主留在原世界的选择", "查看宿主人生"]
	var meta: Dictionary = {"world_id": world.world_id, "character_id": host.character_id, "decision": decision, "rank": rank, "mechanics": mech.duplicate(true), "choices": choices}
	return _add_story("invitation_" + decision, title, paragraphs, meta)

func _compose_farewell_story(world: WorldInstance, host: CharacterInstance, a: AscendedCharacter) -> Dictionary:
	var att: Dictionary = _relationship_attachment(host, world)
	var att_text: String = "、".join(att.get("names", [])) if typeof(att.get("names", [])) == TYPE_ARRAY and not (att.get("names", []) as Array).is_empty() else "门中故人"
	var corruption_line: String = "临行前，%s 将曾被魔气侵蚀的旧伤与新悟一并收好。" % host.name if host.corruption_history.size() > 0 or host.corruption_stage > 0 else ""
	var p: String = _fill(_story_text("farewell"), {"host": host.name, "world_name": world.name, "attachment_names": att_text, "corruption_line": corruption_line})
	var paragraphs: Array = [p]
	if a.parting_words != "":
		paragraphs.append("%s 留下的话：「%s」" % [host.name, a.parting_words])
	var story: Dictionary = _add_story("farewell", "告别 · " + host.name, paragraphs, {"world_id": world.world_id, "character_id": host.character_id, "ascended_id": a.ascended_id})
	a.parting_story_id = str(story.get("story_id", ""))
	return story

func _compose_arrival_story(world: WorldInstance, a: AscendedCharacter) -> Dictionary:
	var p: String = _fill(_story_text("arrival_gate"), {"host": a.name, "world_name": a.origin_world_name, "realm_name": a.original_realm_name, "rank": a.ascension_rank})
	var paragraphs: Array = [p, "飞升评级 %s：%s，气息经神域重新校准（系数 ×%.2f）。" % [a.ascension_rank, a.ascension_title, a.rank_coefficient]]
	return _add_story("arrival_gate", "登神长阶 · " + a.name, paragraphs, {"world_id": a.origin_world_id, "character_id": a.origin_character_id, "ascended_id": a.ascended_id, "rank": a.ascension_rank})

func _compose_first_meeting_story(world: WorldInstance, a: AscendedCharacter) -> Dictionary:
	var hr: Dictionary = _count_help_and_risk_from_ascended(a)
	var help_line: String = ("%s 曾在原世界 %d 次得到主神与系统的帮助，此刻终于见到应答之人。" % [a.name, int(hr["help_count"])]) if int(hr["help_count"]) > 0 else ("%s 此前只听过系统背后的主神，此刻第一次真正相见。" % a.name)
	var p: String = _fill(_story_text("first_meeting"), {"host": a.name, "help_line": help_line})
	var paragraphs: Array = [p, "当前态度：%s（%d）；伤情：%s。" % [a.attitude_label, a.attitude, "健康" if not a.is_injured() else "负伤"]]
	return _add_story("first_meeting", "初见主神 · " + a.name, paragraphs, {"world_id": a.origin_world_id, "character_id": a.origin_character_id, "ascended_id": a.ascended_id})

func _count_help_and_risk_from_ascended(a: AscendedCharacter) -> Dictionary:
	var help_count: int = 0
	for mem in a.important_memories:
		var mt: String = _memory_text(mem)
		if mt.find("主神") >= 0 or mt.find("系统") >= 0 or mt.find("帮助") >= 0:
			help_count += 1
	for c in a.corruption_history:
		if typeof(c) == TYPE_DICTIONARY and str(c.get("event", c.get("type", c.get("action", "")))) == "purified":
			help_count += 1
	return {"help_count": help_count, "high_risk_count": 0}

func _compose_system_origin_story(a: AscendedCharacter) -> Dictionary:
	var p: String = _fill(_story_text("system_origin"), {"host": a.name})
	var paragraphs: Array = [p]
	if a.original_system_id != "":
		paragraphs.append("原宿主系统 %s（%s）已解绑，其绑定历史被完整保留在系统档案中。" % [a.original_system_id, a.system_type_id if a.system_type_id != "" else "未知类型"])
	else:
		paragraphs.append("原宿主系统已完成解绑，绑定历史被完整保留。")
	return _add_story("system_origin", "系统起源 · " + a.name, paragraphs, {"world_id": a.origin_world_id, "ascended_id": a.ascended_id})

func _compose_meet_ascended_story(a: AscendedCharacter) -> Dictionary:
	var others: Array = []
	for other in get_all_ascended():
		if other.ascended_id != a.ascended_id:
			others.append(other.name)
	if others.is_empty():
		return {}
	var p: String = _fill(_story_text("meet_ascended"), {"host": a.name, "other_names": "、".join(others)})
	var paragraphs: Array = [p]
	return _add_story("meet_ascended", "结识飞升者 · " + a.name, paragraphs, {"world_id": a.origin_world_id, "ascended_id": a.ascended_id, "others": others})

# ---------------- 编队与演武场 ----------------

func get_formation() -> Dictionary:
	ensure_formation_valid()
	return _formation.duplicate(true)

func ensure_formation_valid() -> void:
	if typeof(_formation.get("slots", null)) != TYPE_DICTIONARY:
		_formation["slots"] = {"front": "", "mid": "", "rear": ""}
	for slot in ["front", "mid", "rear"]:
		if not _formation["slots"].has(slot):
			_formation["slots"][slot] = ""
		var aid: String = str(_formation["slots"][slot])
		if aid != "" and not _ascended.has(aid):
			_formation["slots"][slot] = ""
	if not (str(_formation.get("preset", "")) in ["balanced", "assault", "guard", "custom"]):
		_formation["preset"] = "balanced"

func set_formation(preset: String, slots: Dictionary = {}) -> Dictionary:
	ensure_formation_valid()
	var fcfg: Dictionary = config.get("formation", {}) if typeof(config.get("formation", {})) == TYPE_DICTIONARY else {}
	var presets: Dictionary = fcfg.get("presets", {}) if typeof(fcfg.get("presets", {})) == TYPE_DICTIONARY else {}
	if not presets.has(preset):
		return {"ok": false, "reason": "未知阵型：" + preset}
	var new_slots: Dictionary = _formation["slots"].duplicate()
	if not slots.is_empty():
		for slot in ["front", "mid", "rear"]:
			if slots.has(slot):
				new_slots[slot] = str(slots[slot])
	var seen: Dictionary = {}
	for slot in ["front", "mid", "rear"]:
		var aid: String = str(new_slots[slot])
		if aid == "":
			continue
		if not _ascended.has(aid):
			return {"ok": false, "reason": "飞升者不存在：" + aid}
		if seen.has(aid):
			return {"ok": false, "reason": "同一飞升者不能占据多个编队位置"}
		seen[aid] = true
	_formation["preset"] = preset
	_formation["slots"] = new_slots
	if main_line_manager != null and main_line_manager.has_method("refresh"):
		main_line_manager.refresh()
	return {"ok": true, "formation": _formation.duplicate(true), "effects": get_formation_effects()}

func get_formation_members() -> Array:
	ensure_formation_valid()
	var out: Array = []
	for slot in ["front", "mid", "rear"]:
		var aid: String = str(_formation["slots"].get(slot, ""))
		if aid != "" and _ascended.has(aid):
			out.append({"slot": slot, "ascended": _ascended[aid]})
	return out

func get_formation_slot(ascended_id: String) -> String:
	ensure_formation_valid()
	for slot in ["front", "mid", "rear"]:
		if str(_formation["slots"].get(slot, "")) == ascended_id:
			return slot
	return ""

func get_formation_effects() -> Dictionary:
	ensure_formation_valid()
	var fcfg: Dictionary = config.get("formation", {}) if typeof(config.get("formation", {})) == TYPE_DICTIONARY else {}
	var presets: Dictionary = fcfg.get("presets", {}) if typeof(fcfg.get("presets", {})) == TYPE_DICTIONARY else {}
	var preset_cfg: Dictionary = presets.get(str(_formation.get("preset", "balanced")), {}) if typeof(presets.get(str(_formation.get("preset", "balanced")), {})) == TYPE_DICTIONARY else {}
	var eff: Dictionary = {"attack_multiplier": 1.0, "defense_multiplier": 1.0, "barrier_damage_multiplier": 1.0}
	var pe: Dictionary = preset_cfg.get("effect", {}) if typeof(preset_cfg.get("effect", {})) == TYPE_DICTIONARY else {}
	match str(pe.get("type", "")):
		"team_defense_multiplier":
			eff["defense_multiplier"] = float(pe.get("value", 1.0))
		"team_attack_multiplier":
			eff["attack_multiplier"] = float(pe.get("value", 1.0))
		"barrier_damage_multiplier":
			eff["barrier_damage_multiplier"] = float(pe.get("value", 1.0))
	var members: Array = get_formation_members()
	var combo: Dictionary = {"name": "无", "description": "编队未满 3 人", "attack_multiplier": 1.0, "defense_multiplier": 1.0, "barrier_damage_multiplier": 1.0}
	if members.size() >= 3:
		var schools: Dictionary = {}
		for m in members:
			schools[str((m["ascended"] as AscendedCharacter).combat_school)] = true
		if schools.size() >= 3:
			combo = {"name": "三才合阵", "description": "三名不同流派飞升者齐列：全队攻击 +3%，防御 +3%", "attack_multiplier": 1.03, "defense_multiplier": 1.03, "barrier_damage_multiplier": 1.0}
		else:
			combo = {"name": "同心阵列", "description": "三名飞升者齐列：全队防御 +2%", "attack_multiplier": 1.0, "defense_multiplier": 1.02, "barrier_damage_multiplier": 1.0}
	eff["attack_multiplier"] = float(eff["attack_multiplier"]) * float(combo["attack_multiplier"])
	eff["defense_multiplier"] = float(eff["defense_multiplier"]) * float(combo["defense_multiplier"])
	eff["barrier_damage_multiplier"] = float(eff["barrier_damage_multiplier"]) * float(combo["barrier_damage_multiplier"])
	eff["preset_name"] = str(preset_cfg.get("name", "自由编队"))
	eff["preset_description"] = str(preset_cfg.get("description", ""))
	eff["combo"] = combo
	eff["member_count"] = members.size()
	return eff

func build_ascended_combatant_data(ascended: AscendedCharacter, team: int, slot_id: String = "", formation_effects: Dictionary = {}) -> Dictionary:
	if ascended == null:
		return {}
	var st: Dictionary = ascended.combat_stats
	if st.is_empty():
		ascended.refresh_combat_stats()
		st = ascended.combat_stats
	# 装备在战斗构建时读取，避免快照过期；演武场不消耗耐久
	var bundle: Dictionary = EquipmentManager.get_equipment_bundle_for(ascended.ascended_id)
	var skill_ids: Array = []
	if typeof(ascended.combat_skills) == TYPE_ARRAY:
		for sid in ascended.combat_skills:
			if not SkillDefinition.get_skill(str(sid)).is_empty():
				skill_ids.append(str(sid))
	if skill_ids.is_empty():
		skill_ids = SkillDefinition.get_school_skill_ids(ascended.combat_school)
	var pref: Dictionary = {
		"aggression": clampf(0.6 + float(ascended.original_traits.get("ambition", 50)) / 100.0 * 0.2, 0.3, 1.2),
		"caution": clampf(0.4 + float(ascended.original_traits.get("discipline", 50)) / 100.0 * 0.2, 0.2, 0.9),
		"preferred_range": float(SkillDefinition.get_school_config(ascended.combat_school).get("preferred_range", 120.0)),
		"retreat_hp_ratio": 0.25,
		"formation_slot": slot_id,
	}
	var attack: float = float(st.get("attack", 20.0))
	var defense: float = float(st.get("defense", 8.0))
	var max_hp: int = int(round(float(st.get("max_hp", 200))))
	var move_speed: float = float(st.get("move_speed", 140.0))
	var reaction_multiplier: float = 1.0
	var zone_warning_lead: float = 0.0
	var aggression_bonus: float = 0.0
	for raw_affix in ascended.inherited_affixes:
		var adef: Dictionary = get_system_affix_definition(str(raw_affix))
		if adef.is_empty():
			adef = CompetitionManager.get_system_affix_def(str(raw_affix))
		var eff: Dictionary = adef.get("effect", {}) if typeof(adef.get("effect", {})) == TYPE_DICTIONARY else {}
		match str(eff.get("type", "")):
			"combat_danger_sense":
				reaction_multiplier *= float(eff.get("reaction_multiplier", 0.65))
				zone_warning_lead = maxf(zone_warning_lead, float(eff.get("zone_warning_lead", 0.35)))
			"combat_swift":
				reaction_multiplier *= float(eff.get("reaction_multiplier", 0.75))
				move_speed *= float(eff.get("move_speed_multiplier", 1.1))
			"combat_battle_lust":
				aggression_bonus += float(eff.get("aggression_bonus", 0.25))
				attack *= float(eff.get("attack_multiplier", 1.15))
			"combat_desperate":
				pass
	# 编队效果
	var fe: Dictionary = formation_effects
	if not fe.is_empty() and int(fe.get("member_count", 0)) >= 0:
		attack *= float(fe.get("attack_multiplier", 1.0))
		defense *= float(fe.get("defense_multiplier", 1.0))
	var slot_cfg: Dictionary = {}
	for s in ((config.get("formation", {}) as Dictionary).get("slots", []) if typeof(config.get("formation", {}) as Dictionary) else []):
		if typeof(s) == TYPE_DICTIONARY and str(s.get("id", "")) == slot_id:
			slot_cfg = s
	var damage_reduction: float = 0.0
	if slot_id == "front":
		damage_reduction = 0.08
	var data: Dictionary = {
		"character_id": ascended.ascended_id, "name": ascended.name, "gender": ascended.gender, "team_id": team,
		"school": ascended.combat_school, "realm": int(st.get("realm", 2)),
		"max_hp": max_hp, "current_hp": max_hp, "max_mp": int(st.get("max_mp", 100)), "current_mp": int(st.get("max_mp", 100)),
		"attack": attack, "defense": defense, "move_speed": move_speed,
		"attack_range": float(st.get("attack_range", 78.0)), "critical_rate": float(st.get("critical_rate", 0.08)),
		"critical_multiplier": float(st.get("critical_multiplier", 1.6)), "dodge": float(st.get("dodge", 0.06)),
		"accuracy": float(st.get("accuracy", 0.94)), "equipped_skills": skill_ids, "combat_preferences": pref,
		"reaction_multiplier": reaction_multiplier, "zone_warning_lead": zone_warning_lead, "aggression_bonus": aggression_bonus,
		"damage_reduction": damage_reduction,
		"is_ascended": true, "ascension_rank": ascended.ascension_rank, "origin_world_id": ascended.origin_world_id,
		"origin_character_id": ascended.origin_character_id, "portrait_spec": ascended.portrait_spec.duplicate(true),
		"formation_slot": slot_id, "role": str(slot_cfg.get("role", slot_id)),
		"system_affixes": ascended.inherited_affixes.duplicate(),
		"life_guard_config": ascended.life_guard_config.duplicate(true),
		"life_guard_charges": ascended.life_guard_charges,
		"life_guard_active": ascended.life_guard_charges > 0 and not ascended.life_guard_config.is_empty(),
		"equipment_bundle": bundle,
		"equipment_snapshot": {"items": bundle.get("items", []).duplicate(true)},
		"tags": ["ascended"],
		"snapshot_mode": true,
	}
	return data

func simulate_arena_battle(options: Dictionary = {}) -> Dictionary:
	_ensure_refs()
	if building_manager == null or building_manager.get_instance_by_building_id("training_arena") == null:
		return {"ok": false, "reason": "尚未建造神庭演武场"}
	var members: Array = get_formation_members()
	if members.is_empty():
		return {"ok": false, "reason": "编队中没有飞升者"}
	var fe: Dictionary = get_formation_effects()
	var participants: Array = []
	for m in members:
		var a: AscendedCharacter = m["ascended"]
		# 演示场使用只读快照：不写入任何飞升者/装备/护命状态
		var data: Dictionary = build_ascended_combatant_data(a, 0, str(m["slot"]), fe)
		data["snapshot_mode"] = true
		data["full_hp"] = true
		participants.append(data)
	# 训练傀儡：读取真实入侵配置，降低强度用于演武
	var dummy_count: int = clampi(members.size() + 1, 2, 4)
	var base_unit: Dictionary = InvasionManager.get_demon_unit_config("void_soldier")
	if base_unit.is_empty():
		var vcfg: Dictionary = _load_invasion_cfg()
		base_unit = ((vcfg.get("demon_units", {}) as Dictionary).get("void_soldier", {}) if typeof(vcfg.get("demon_units", {})) == TYPE_DICTIONARY else {})
	for i in range(dummy_count):
		var d: Dictionary = {
			"character_id": "arena_dummy_%d" % (i + 1), "name": "演武傀儡·%d" % (i + 1), "team_id": 1,
			"school": "body", "realm": 2, "max_hp": 120, "current_hp": 120, "max_mp": 50,
			"attack": 15.0, "defense": 6.0, "move_speed": 120.0, "attack_range": 78.0,
			"critical_rate": 0.04, "critical_multiplier": 1.5, "dodge": 0.03, "accuracy": 0.9,
			"equipped_skills": ["void_slash"], "combat_preferences": {"aggression": 0.7, "caution": 0.3, "preferred_range": 78.0, "retreat_hp_ratio": 0.2},
			"is_demon": false, "tags": ["training_dummy"], "visual": {"shape": "training_dummy", "color": "#b8a27a", "accent": "#f2d49b"},
			"target_weights": {"low_hp": 1.0}, "prefer_barrier": false,
		}
		participants.append(d)
	var battle_id: String = "arena_%04d" % (_arena_reports.size() + 1)
	var sim := CombatSimulation.new()
	sim.setup(null, participants, {
		"battle_id": battle_id, "world_id": "main", "seed": int(options.get("seed", 8801 + _arena_reports.size())),
		"source": {"type": "arena_simulation", "read_only": true}, "max_seconds": float(options.get("max_seconds", 45.0)),
	})
	var result: Dictionary = sim.run_to_end()
	var report: Dictionary = {
		"battle_id": battle_id, "tick": _main_tick, "formation": _formation.duplicate(true), "effects": fe.duplicate(true),
		"result": result.duplicate(true), "record": sim.to_record("arena:" + battle_id),
		"read_only": true,
	}
	_arena_reports.append(report)
	if _arena_reports.size() > 10:
		_arena_reports.pop_front()
	return {"ok": true, "report": report, "simulation": sim, "snapshot": sim.get_snapshot_for_view()}

func _load_invasion_cfg() -> Dictionary:
	if not FileAccess.file_exists("res://data/invasion.json"):
		return {}
	var f := FileAccess.open("res://data/invasion.json", FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func get_arena_reports() -> Array:
	return _arena_reports.duplicate(true)

# ---------------- 伤病、位置与主神 tick ----------------

func set_ascended_location(ascended_id: String, location_id: String, map_pos = null) -> void:
	var a: AscendedCharacter = _ascended.get(ascended_id, null)
	if a == null:
		return
	a.location_id = location_id
	if typeof(map_pos) == TYPE_DICTIONARY:
		a.map_position = {"x": float(map_pos.get("x", 0.0)), "y": float(map_pos.get("y", 0.0))}
		a.target_position = a.map_position.duplicate()

func injure_ascended(ascended_id: String, ticks: int = -1, reason: String = "") -> Dictionary:
	var a: AscendedCharacter = _ascended.get(ascended_id, null)
	if a == null:
		return {"ok": false, "reason": "飞升者不存在"}
	var rcfg: Dictionary = config.get("recovery", {}) if typeof(config.get("recovery", {})) == TYPE_DICTIONARY else {}
	var dur: int = ticks if ticks > 0 else int(rcfg.get("defeat_injury_ticks", 8))
	a.injury_state = "injured"
	a.injury_until_tick = _main_tick + dur
	a.deployment_state = "injured"
	a.current_role = "养伤中"
	a.refresh_combat_stats()
	ascension_state_changed.emit()
	return {"ok": true, "ascended_id": ascended_id, "injury_state": a.injury_state, "until_tick": a.injury_until_tick, "reason": reason}

func on_main_tick() -> void:
	_main_tick += 1
	_update_recovery()
	ascension_state_changed.emit()

func _update_recovery() -> void:
	for a in get_all_ascended():
		if a.injury_state in ["injured", "recovering"]:
			var remaining: int = a.injury_until_tick - _main_tick
			if remaining <= 0:
				a.injury_state = "healthy"
				a.injury_until_tick = 0
				a.deployment_state = "idle"
				a.current_role = "飞升者"
				a.refresh_combat_stats()
			elif remaining <= 2 and a.injury_state == "injured":
				a.injury_state = "recovering"
				a.refresh_combat_stats()

func advance_ticks(count: int) -> void:
	for i in range(maxi(0, count)):
		on_main_tick()

# ---------------- 存档 ----------------

func collect_save_state() -> Dictionary:
	ensure_formation_valid()
	var asc_map: Dictionary = {}
	for id in _ascended:
		asc_map[id] = (_ascended[id] as AscendedCharacter).to_dict()
	return {
		"main_tick": _main_tick, "candidates": _candidates.duplicate(true),
		"notified_eligible": _notified_eligible.duplicate(true),
		"ascended": asc_map, "ascended_order": _ascended_order.duplicate(),
		"invitations": _invitations.duplicate(true), "story_log": _story_log.duplicate(true),
		"settlement_ids": _settlement_ids.duplicate(true), "formation": _formation.duplicate(true),
		"arena_reports": _arena_reports.duplicate(true), "next_story_seq": _next_story_seq,
		"first_ascension_done": _first_ascension_done, "pending_gift_claim": _pending_gift_claim.duplicate(true),
	}

func restore_save_state(data: Dictionary) -> void:
	reset_runtime_state()
	if typeof(data) != TYPE_DICTIONARY or data.is_empty():
		return
	_main_tick = int(data.get("main_tick", 0))
	if typeof(data.get("candidates", {})) == TYPE_DICTIONARY:
		_candidates = (data["candidates"] as Dictionary).duplicate(true)
	if typeof(data.get("notified_eligible", {})) == TYPE_DICTIONARY:
		_notified_eligible = (data["notified_eligible"] as Dictionary).duplicate(true)
	if typeof(data.get("ascended_order", [])) == TYPE_ARRAY:
		_ascended_order = (data["ascended_order"] as Array).duplicate()
	var raw_asc: Dictionary = data.get("ascended", {}) if typeof(data.get("ascended", {})) == TYPE_DICTIONARY else {}
	for id in raw_asc:
		if typeof(raw_asc[id]) == TYPE_DICTIONARY:
			var a: AscendedCharacter = AscendedCharacter.from_dict(raw_asc[id])
			if a.ascended_id != "":
				_ascended[a.ascended_id] = a
				if not _ascended_order.has(a.ascended_id):
					_ascended_order.append(a.ascended_id)
	if typeof(data.get("invitations", [])) == TYPE_ARRAY:
		_invitations = (data["invitations"] as Array).duplicate(true)
	if typeof(data.get("story_log", [])) == TYPE_ARRAY:
		_story_log = (data["story_log"] as Array).duplicate(true)
	if typeof(data.get("settlement_ids", {})) == TYPE_DICTIONARY:
		_settlement_ids = (data["settlement_ids"] as Dictionary).duplicate(true)
	if typeof(data.get("formation", {})) == TYPE_DICTIONARY:
		_formation = (data["formation"] as Dictionary).duplicate(true)
	if typeof(data.get("arena_reports", [])) == TYPE_ARRAY:
		_arena_reports = (data["arena_reports"] as Array).duplicate(true)
	_next_story_seq = int(data.get("next_story_seq", _story_log.size()))
	_first_ascension_done = bool(data.get("first_ascension_done", false))
	if typeof(data.get("pending_gift_claim", {})) == TYPE_DICTIONARY:
		_pending_gift_claim = (data["pending_gift_claim"] as Dictionary).duplicate(true)
	ensure_formation_valid()
