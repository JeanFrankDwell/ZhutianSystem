class_name ArtifactManager
extends RefCounted
## 神器管理器：全局唯一固定神器，不升级、不升星、无随机词条、不可复制/分解/强化/觉醒。
## 0.7 仅实现圣天眼与诸天镜，其余神器预留。

const CONFIG_PATH := "res://data/artifacts.json"
static var _cfg_cache: Dictionary = {}
static var _owned: Dictionary = {}          # artifact_id -> ownership record
static var _history: Array = []             # 获得记录
static var _claimed_rewards: Dictionary = {} # reward_id -> {artifact_id, day, acquired_at}
static var _completed_ruins: Dictionary = {} # quest_id -> {completed_at, artifact_id}

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) if FileAccess.file_exists(CONFIG_PATH) else null
		_cfg_cache = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _cfg_cache

static func reload_config() -> void:
	_cfg_cache = {}

static func reset_runtime_state() -> void:
	_owned.clear()
	_history.clear()
	_claimed_rewards.clear()
	_completed_ruins.clear()

static func get_definitions() -> Array:
	var defs = get_config().get("artifacts", [])
	return defs if typeof(defs) == TYPE_ARRAY else []

static func get_definition(artifact_id: String) -> Dictionary:
	for d in get_definitions():
		if typeof(d) == TYPE_DICTIONARY and str(d.get("artifact_id", "")) == artifact_id:
			return d
	return {}

static func get_future_artifacts() -> Array:
	var defs = get_config().get("future_artifacts", [])
	return defs if typeof(defs) == TYPE_ARRAY else []

static func is_valid_artifact(artifact_id: String) -> bool:
	return not get_definition(artifact_id).is_empty()

static func owns(artifact_id: String) -> bool:
	return _owned.has(artifact_id)

static func get_owned_ids() -> Array:
	var out: Array = []
	for k in _owned.keys():
		out.append(str(k))
	out.sort()
	return out

static func get_owned_record(artifact_id: String) -> Dictionary:
	var rec = _owned.get(artifact_id, {})
	return (rec as Dictionary).duplicate(true) if typeof(rec) == TYPE_DICTIONARY else {}

static func get_history() -> Array:
	return _history.duplicate(true)

static func get_collection() -> Array:
	var out: Array = []
	for d in get_definitions():
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var aid: String = str(d.get("artifact_id", ""))
		var owned: bool = owns(aid)
		var rec: Dictionary = get_owned_record(aid)
		out.append({
			"artifact_id": aid, "name": str(d.get("name", aid)), "description": str(d.get("description", "")),
			"lore": str(d.get("lore", "")), "ability_id": str(d.get("ability_id", "")),
			"icon_path": str(d.get("icon_path", "")), "unlock_conditions": (d.get("unlock_conditions", {}) as Dictionary).duplicate(true) if typeof(d.get("unlock_conditions", {})) == TYPE_DICTIONARY else {},
			"owned": owned, "owned_record": rec, "history": _history_for(aid),
		})
	return out

static func _history_for(artifact_id: String) -> Array:
	var out: Array = []
	for h in _history:
		if typeof(h) == TYPE_DICTIONARY and str(h.get("artifact_id", "")) == artifact_id:
			out.append(h.duplicate(true))
	return out

## 解锁条件检查（不含遗迹任务是否已完成，由 claim 时自动完成）。
static func check_unlock_conditions(artifact_id: String, game_state = null, world_manager = null) -> Dictionary:
	var def: Dictionary = get_definition(artifact_id)
	if def.is_empty():
		return {"ok": false, "reason": "未知神器"}
	if owns(artifact_id):
		return {"ok": false, "reason": "已拥有该神器"}
	var cond: Dictionary = def.get("unlock_conditions", {}) if typeof(def.get("unlock_conditions", {})) == TYPE_DICTIONARY else {}
	if bool(cond.get("requires_first_faith_return", false)):
		var done: bool = false
		if game_state != null and bool(game_state.get("first_faith_return_done")):
			done = true
		if not done:
			return {"ok": false, "reason": "需要先完成首次信仰回流"}
	var req_worlds: int = int(cond.get("requires_connected_worlds", 0))
	if req_worlds > 0:
		var connected_n: int = 0
		if world_manager != null and world_manager.has_method("get_distinct_connected_world_count"):
			connected_n = int(world_manager.get_distinct_connected_world_count())
		elif world_manager != null and world_manager.has_method("get_connected_worlds"):
			connected_n = (world_manager.get_connected_worlds() as Array).size()
		if connected_n < req_worlds:
			return {"ok": false, "reason": "需要成功连接 %d 个不同世界（当前 %d）" % [req_worlds, connected_n]}
	return {"ok": true, "reason": "", "quest_id": str(cond.get("quest_id", "")), "quest_name": str(cond.get("quest_name", "")), "reward_id": str(cond.get("reward_id", "artifact_" + artifact_id))}

static func can_claim(artifact_id: String, game_state = null, world_manager = null) -> bool:
	return bool(check_unlock_conditions(artifact_id, game_state, world_manager).get("ok", false))

## 完成遗迹任务并领取神器（唯一奖励 ID；重复领取不生效、不重复发奖）。
static func claim_artifact(artifact_id: String, game_state = null, world_manager = null, acquisition_event_id: String = "", event_manager = null) -> Dictionary:
	var chk: Dictionary = check_unlock_conditions(artifact_id, game_state, world_manager)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": str(chk.get("reason", "不满足条件")), "artifact_id": artifact_id}
	var def: Dictionary = get_definition(artifact_id)
	var cond: Dictionary = def.get("unlock_conditions", {}) if typeof(def.get("unlock_conditions", {})) == TYPE_DICTIONARY else {}
	var reward_id: String = str(cond.get("reward_id", "artifact_" + artifact_id))
	if _claimed_rewards.has(reward_id):
		return {"ok": false, "reason": "该神器奖励已领取", "artifact_id": artifact_id, "reward_id": reward_id}
	if _owned.has(artifact_id):
		return {"ok": false, "reason": "已拥有该神器", "artifact_id": artifact_id}
	var quest_id: String = str(cond.get("quest_id", ""))
	var quest_name: String = str(cond.get("quest_name", "遗迹"))
	var now_str: String = Time.get_datetime_string_from_system()
	if _completed_ruins.has(quest_id):
		# 遗迹已完成后再次领取：仍走唯一奖励校验
		pass
	else:
		_completed_ruins[quest_id] = {"quest_id": quest_id, "quest_name": quest_name, "artifact_id": artifact_id, "completed_at": now_str, "completed_day": int(game_state.get("current_day")) if game_state != null and game_state.get("current_day") != null else 0}
	var acquisition_from: String = "遗迹任务：" + quest_name
	var rec: Dictionary = {
		"artifact_id": artifact_id, "owned": true, "acquired_at": now_str,
		"acquired_from": acquisition_from, "acquisition_event_id": acquisition_event_id,
		"world_day": int(game_state.get("current_day")) if game_state != null and game_state.get("current_day") != null else 0,
		"reward_id": reward_id, "quest_id": quest_id,
	}
	_owned[artifact_id] = rec
	var hist: Dictionary = rec.duplicate(true)
	hist["name"] = str(def.get("name", artifact_id))
	_history.append(hist)
	_claimed_rewards[reward_id] = {"artifact_id": artifact_id, "day": rec["world_day"], "acquired_at": now_str, "acquisition_event_id": acquisition_event_id}
	var ruin_completed_event: String = ""
	if artifact_id == "heavenly_eye":
		ruin_completed_event = "heavenly_eye_ruin_completed"
	elif artifact_id == "heavenly_mirror":
		ruin_completed_event = "heavenly_mirror_ruin_completed"
	if event_manager != null and event_manager.has_method("record_main_event"):
		var ev_id: String = acquisition_event_id
		var ruin_ev: Dictionary = event_manager.record_main_event(ruin_completed_event if ruin_completed_event != "" else "artifact_ruin_completed", [], {"artifact_id": artifact_id, "quest_id": quest_id, "reward_id": reward_id}, {"ruin_name": quest_name, "artifact_name": str(def.get("name", artifact_id))})
		if typeof(ruin_ev) == TYPE_DICTIONARY:
			ev_id = str(ruin_ev.get("event_id", ev_id))
		var acq_ev: Dictionary = event_manager.record_main_event("artifact_acquired", [], {"artifact_id": artifact_id, "reward_id": reward_id, "acquisition_event_id": ev_id}, {"artifact_name": str(def.get("name", artifact_id)), "artifact_lore": str(def.get("lore", ""))})
		if typeof(acq_ev) == TYPE_DICTIONARY:
			rec["acquisition_event_id"] = str(acq_ev.get("event_id", ev_id))
			_owned[artifact_id]["acquisition_event_id"] = str(rec["acquisition_event_id"])
			if not _history.is_empty() and typeof(_history[_history.size() - 1]) == TYPE_DICTIONARY:
				_history[_history.size() - 1]["acquisition_event_id"] = str(rec["acquisition_event_id"])
	# 圣天眼立即同步所有已知世界的深层情报
	if artifact_id == "heavenly_eye" and world_manager != null:
		IntelManager.refresh_all_worlds(world_manager, game_state, "获得圣天眼")
	return {"ok": true, "reason": "", "artifact_id": artifact_id, "name": str(def.get("name", artifact_id)), "reward_id": reward_id, "record": _owned[artifact_id].duplicate(true), "quest_id": quest_id, "quest_name": quest_name}

## 当前可领取的遗迹任务列表（条件满足且尚未领取）。
static func get_available_ruin_quests(game_state = null, world_manager = null) -> Array:
	var out: Array = []
	for d in get_definitions():
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var aid: String = str(d.get("artifact_id", ""))
		var chk: Dictionary = check_unlock_conditions(aid, game_state, world_manager)
		if bool(chk.get("ok", false)):
			out.append({"artifact_id": aid, "name": str(d.get("name", aid)), "quest_id": str(chk.get("quest_id", "")), "quest_name": str(chk.get("quest_name", "")), "reward_id": str(chk.get("reward_id", ""))})
	return out

static func get_claim_block_reason(artifact_id: String, game_state = null, world_manager = null) -> String:
	if owns(artifact_id):
		return "已拥有该神器"
	var chk: Dictionary = check_unlock_conditions(artifact_id, game_state, world_manager)
	if bool(chk.get("ok", false)):
		return ""
	return str(chk.get("reason", "不满足条件"))

## 兼容直接授权（仅测试/存档迁移使用；仍遵守唯一性）。正常玩法请使用 claim_artifact。
static func grant_artifact_scoped(artifact_id: String, acquired_from: String, acquisition_event_id: String = "", world_day: int = 0) -> Dictionary:
	if not is_valid_artifact(artifact_id):
		return {"ok": false, "reason": "未知神器"}
	if owns(artifact_id):
		return {"ok": false, "reason": "已拥有该神器"}
	var def: Dictionary = get_definition(artifact_id)
	var cond: Dictionary = def.get("unlock_conditions", {}) if typeof(def.get("unlock_conditions", {})) == TYPE_DICTIONARY else {}
	var reward_id: String = str(cond.get("reward_id", "artifact_" + artifact_id))
	if _claimed_rewards.has(reward_id):
		return {"ok": false, "reason": "该神器奖励已领取"}
	var now_str: String = Time.get_datetime_string_from_system()
	var rec: Dictionary = {
		"artifact_id": artifact_id, "owned": true, "acquired_at": now_str, "acquired_from": acquired_from,
		"acquisition_event_id": acquisition_event_id, "world_day": world_day, "reward_id": reward_id,
	}
	_owned[artifact_id] = rec
	var hist: Dictionary = rec.duplicate(true)
	hist["name"] = str(def.get("name", artifact_id))
	_history.append(hist)
	_claimed_rewards[reward_id] = {"artifact_id": artifact_id, "day": world_day, "acquired_at": now_str, "acquisition_event_id": acquisition_event_id}
	return {"ok": true, "artifact_id": artifact_id, "record": rec.duplicate(true)}

static func get_completed_ruins() -> Dictionary:
	return _completed_ruins.duplicate(true)

static func has_completed_ruin(quest_id: String) -> bool:
	return _completed_ruins.has(quest_id)

static func collect_save_state() -> Dictionary:
	return {
		"owned": _owned.duplicate(true),
		"history": _history.duplicate(true),
		"claimed_rewards": _claimed_rewards.duplicate(true),
		"completed_ruins": _completed_ruins.duplicate(true),
	}

static func restore_save_state(data: Dictionary) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var raw_owned = data.get("owned", {})
	if typeof(raw_owned) != TYPE_DICTIONARY:
		return false
	for aid in raw_owned.keys():
		if not is_valid_artifact(str(aid)):
			continue
		var rec = raw_owned[aid]
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var clean: Dictionary = rec.duplicate(true)
		clean["artifact_id"] = str(aid)
		clean["owned"] = true
		_owned[str(aid)] = clean
	var raw_hist = data.get("history", [])
	if typeof(raw_hist) == TYPE_ARRAY:
		for h in raw_hist:
			if typeof(h) == TYPE_DICTIONARY and is_valid_artifact(str(h.get("artifact_id", ""))) and owns(str(h.get("artifact_id", ""))):
				_history.append(h.duplicate(true))
	var raw_claims = data.get("claimed_rewards", {})
	if typeof(raw_claims) == TYPE_DICTIONARY:
		for rid in raw_claims.keys():
			if typeof(raw_claims[rid]) == TYPE_DICTIONARY:
				_claimed_rewards[str(rid)] = raw_claims[rid].duplicate(true)
	var raw_ruins = data.get("completed_ruins", {})
	if typeof(raw_ruins) == TYPE_DICTIONARY:
		for qid in raw_ruins.keys():
			if typeof(raw_ruins[qid]) == TYPE_DICTIONARY:
				_completed_ruins[str(qid)] = raw_ruins[qid].duplicate(true)
	return true
