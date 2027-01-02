extends Node
## QuestManager：宿主任务创建、进度更新、完成与唯一结算。
## 状态：available -> active -> completed -> rewarded / failed。
## 结算幂等：同一任务实例的奖励只发放一次（唯一 settlement_id + settled_reward_ids 防重复）。
## 挂在主场景 Main 下，节点名 QuestManager。

signal quests_changed
signal quest_completed(quest_instance: Dictionary)
signal quest_rewarded(quest_instance: Dictionary, settlement_id: String)
signal quest_failed(quest_instance: Dictionary)

const QUESTS_CONFIG_PATH := "res://data/quests.json"
const PLAYER_QUESTS_CONFIG_PATH := "res://data/player_quests.json"

const SOURCE_SYSTEM_AUTO := "system_auto"
const SOURCE_PLAYER := "player"
const SOURCE_NPC_GOAL := "npc_goal"
const SOURCE_FACTION_TASK := "faction_task"

const STATE_AVAILABLE := "available"
const STATE_OFFERED := "offered"
const STATE_ACTIVE := "active"
const STATE_COMPLETED := "completed"
const STATE_REWARDED := "rewarded"
const STATE_FAILED := "failed"
const STATE_DECLINED := "declined"
const STATE_CANCELLED := "cancelled"

@onready var game_state: Node = get_node("../GameState")
@onready var world_manager: Node = get_node("../WorldManager")
@onready var event_manager: Node = get_node("../EventManager")
@onready var world_simulation: Node = get_node("../WorldSimulation")
@onready var system_manager: Node = get_node_or_null("../SystemManager")

var _quest_defs: Dictionary = {}        # quest_id -> Dictionary
var _quest_order: Array[String] = []
var _quests: Dictionary = {}            # quest_instance_id -> Dictionary
var _quest_instance_order: Array[String] = []
var _settled_reward_ids: Dictionary = {}  # settlement_id -> true
var _next_quest_seq: int = 1
var _updating: bool = false
var _player_cfg: Dictionary = {}

func _ready() -> void:
	_load_config()
	_load_player_config()
	reset_state()

func _load_player_config() -> void:
	if not FileAccess.file_exists(PLAYER_QUESTS_CONFIG_PATH):
		_player_cfg = {}
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PLAYER_QUESTS_CONFIG_PATH))
	_player_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func get_player_config() -> Dictionary:
	if _player_cfg.is_empty():
		_load_player_config()
	return _player_cfg

func get_player_quest_type_def(quest_type: String) -> Dictionary:
	var types: Dictionary = get_player_config().get("quest_types", {}) if typeof(get_player_config().get("quest_types", {})) == TYPE_DICTIONARY else {}
	var d = types.get(quest_type, {})
	return d if typeof(d) == TYPE_DICTIONARY else {}

func _load_config() -> void:
	_quest_defs.clear()
	_quest_order.clear()
	var parsed: Dictionary = _read_json(QUESTS_CONFIG_PATH)
	var raw_quests = parsed.get("quests", [])
	if typeof(raw_quests) != TYPE_ARRAY:
		return
	for raw in raw_quests:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = raw.duplicate(true)
		var qid: String = str(def.get("quest_id", ""))
		if qid == "" or _quest_defs.has(qid):
			continue
		_quest_defs[qid] = def
		_quest_order.append(qid)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

# ---------------------------------------------------------------------------
# 状态重置 / 存档
# ---------------------------------------------------------------------------

func reset_state() -> void:
	_quests.clear()
	_quest_instance_order.clear()
	_settled_reward_ids.clear()
	_next_quest_seq = 1
	_updating = false

func create_initial_save_state() -> Dictionary:
	return {
		"quests": [],
		"settled_reward_ids": [],
		"next_quest_seq": 1,
	}

func collect_save_state() -> Dictionary:
	var data: Array = []
	for qiid in _quest_instance_order:
		data.append((_quests[qiid] as Dictionary).duplicate(true))
	return {
		"quests": data,
		"settled_reward_ids": _settled_reward_ids.keys(),
		"next_quest_seq": _next_quest_seq,
	}

func restore_state(quest_list: Array, settled_ids: Array, next_seq: int) -> void:
	_quests.clear()
	_quest_instance_order.clear()
	_settled_reward_ids.clear()
	for raw in quest_list:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var q: Dictionary = _normalize_quest(raw)
		if q.get("quest_instance_id", "") == "" or _quests.has(q["quest_instance_id"]):
			continue
		_quests[q["quest_instance_id"]] = q
		_quest_instance_order.append(q["quest_instance_id"])
	for sid in settled_ids:
		_settled_reward_ids[str(sid)] = true
	_next_quest_seq = maxi(1, next_seq)
	_updating = false
	quests_changed.emit()

func _normalize_quest(raw: Dictionary) -> Dictionary:
	# 保留新增字段（来源/自定义定义/期限/预留奖励等），缺失字段补默认值
	var q: Dictionary = raw.duplicate(true)
	q["quest_instance_id"] = str(q.get("quest_instance_id", ""))
	q["quest_id"] = str(q.get("quest_id", ""))
	q["world_id"] = str(q.get("world_id", ""))
	q["host_id"] = str(q.get("host_id", ""))
	q["state"] = str(q.get("state", STATE_AVAILABLE))
	q["progress"] = int(q.get("progress", 0))
	q["created_world_time"] = int(q.get("created_world_time", 0))
	q["completed_world_time"] = int(q.get("completed_world_time", 0))
	q["settlement_id"] = str(q.get("settlement_id", ""))
	if not q.has("source"):
		q["source"] = SOURCE_PLAYER if q.has("custom_def") else SOURCE_SYSTEM_AUTO
	q["source"] = str(q.get("source", SOURCE_SYSTEM_AUTO))
	return q

# ---------------------------------------------------------------------------
# 配置查询
# ---------------------------------------------------------------------------

func get_quest_definition(quest_id: String) -> Dictionary:
	return _quest_defs.get(quest_id, {})

func get_quest_definitions_in_order() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for qid in _quest_order:
		result.append(_quest_defs[qid])
	return result

func get_quest_name(quest_id: String) -> String:
	return str(get_quest_definition(quest_id).get("name", quest_id))

func get_quest_description(quest_id: String) -> String:
	return str(get_quest_definition(quest_id).get("description", ""))

# ---------------------------------------------------------------------------
# 任务实例查询
# ---------------------------------------------------------------------------

func get_quest(quest_instance_id: String) -> Dictionary:
	return _quests.get(quest_instance_id, {})

func get_all_quests() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for qiid in _quest_instance_order:
		result.append(_quests[qiid])
	return result

func get_quests_for_host(world_id: String, host_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for qiid in _quest_instance_order:
		var q: Dictionary = _quests[qiid]
		if str(q.get("world_id", "")) == world_id and str(q.get("host_id", "")) == host_id:
			result.append(q)
	return result

func has_rewarded_quest() -> bool:
	for qiid in _quest_instance_order:
		if str((_quests[qiid] as Dictionary).get("state", "")) == STATE_REWARDED:
			return true
	return false

func has_rewarded_quest_for_host(world_id: String, host_id: String) -> bool:
	for q in get_quests_for_host(world_id, host_id):
		if str(q.get("state", "")) == STATE_REWARDED:
			return true
	return false

# ---------------------------------------------------------------------------
# 创建 / 更新 / 结算
# ---------------------------------------------------------------------------

## 系统绑定宿主时，为宿主创建该系统的全部任务（直接进入 active 状态）。
func create_host_quests(world: WorldInstance, host: CharacterInstance, system: SystemInstance) -> Array[Dictionary]:
	var created: Array[Dictionary] = []
	if world == null or host == null or system == null:
		return created
	for quest_id in _quest_order:
		var def: Dictionary = _quest_defs[quest_id]
		var requires_type: String = str(def.get("requires_system_type", ""))
		if requires_type != "" and requires_type != system.system_type_id:
			continue
		var qiid: String = "q_%04d" % _next_quest_seq
		_next_quest_seq += 1
		var quest: Dictionary = {
			"quest_instance_id": qiid,
			"quest_id": quest_id,
			"world_id": world.world_id,
			"host_id": host.character_id,
			"source": SOURCE_SYSTEM_AUTO,
			"bind_breakthroughs": host.breakthrough_count,
			"state": STATE_ACTIVE,
			"progress": 0,
			"created_world_time": world.world_time,
			"completed_world_time": 0,
			"settlement_id": "",
		}
		_quests[qiid] = quest
		_quest_instance_order.append(qiid)
		created.append(quest)
	if not created.is_empty():
		quests_changed.emit()
	return created

## 创建玩家发布任务（状态 offered，等待宿主决定；预留奖励已由调用方扣除）。
func create_player_quest(world: WorldInstance, host: CharacterInstance, quest_type: String, params: Dictionary, title: String = "", description: String = "", deadline_days: int = -1) -> Dictionary:
	if world == null or host == null:
		return {}
	var defc := get_player_quest_type_def(quest_type)
	if defc.is_empty():
		return {}
	var reserve: int = maxi(0, int(defc.get("reserve_faith", 0)))
	var dd: int = deadline_days if deadline_days > 0 else int(defc.get("deadline_days", 30))
	var qiid: String = "q_%04d" % _next_quest_seq
	_next_quest_seq += 1
	var custom_def: Dictionary = {
		"quest_type": quest_type,
		"name": title if title != "" else str(defc.get("label", quest_type)),
		"description": description if description != "" else str(defc.get("description_template", "")),
		"completion_type": str(defc.get("completion_type", "")),
		"host_reward": (defc.get("host_reward", {}) as Dictionary).duplicate(true) if typeof(defc.get("host_reward", {})) == TYPE_DICTIONARY else {},
		"risk": int(defc.get("risk", 10)),
		"reserve_faith": reserve,
		"faith_reward": 0,
		"deadline_days": dd,
		"params": params.duplicate(true),
	}
	var quest: Dictionary = {
		"quest_instance_id": qiid,
		"quest_id": "player_%s_%s" % [quest_type, qiid],
		"world_id": world.world_id,
		"host_id": host.character_id,
		"source": SOURCE_PLAYER,
		"state": STATE_OFFERED,
		"progress": 0,
		"created_world_time": int(world.world_time),
		"offered_day": int(world.world_time),
		"accepted_day": -1,
		"completed_world_time": 0,
		"deadline_world_day": int(world.world_time) + dd,
		"settlement_id": "",
		"reservation_id": "preserve:%s:%s" % [world.world_id, qiid],
		"reserved_faith": reserve,
		"faith_cost": reserve,
		"reservation_state": "reserved",
		"reservation_refunded": false,
		"refunded_faith": 0,
		"title": str(custom_def["name"]),
		"description": str(custom_def["description"]),
		"objective": str(custom_def["description"]),
		"completion_condition": str(custom_def["completion_type"]),
		"custom_def": custom_def,
		"base_breakthrough_count": int(host.breakthrough_count),
	}
	_quests[qiid] = quest
	_quest_instance_order.append(qiid)
	quests_changed.emit()
	return quest

func get_quest_title(quest: Dictionary) -> String:
	if typeof(quest.get("custom_def", null)) == TYPE_DICTIONARY:
		return str(quest["custom_def"].get("name", quest.get("quest_id", "")))
	return get_quest_name(str(quest.get("quest_id", "")))

func get_quest_source(quest: Dictionary) -> String:
	return str(quest.get("source", SOURCE_SYSTEM_AUTO))

func _host_style_key(host: CharacterInstance) -> String:
	if host == null or host.system_id == "" or system_manager == null:
		return ""
	var system: SystemInstance = system_manager.get_system(host.system_id)
	return str(system.personality) if system != null else ""

func _style_cfg(style_key: String) -> Dictionary:
	var styles: Dictionary = get_player_config().get("system_styles", {}) if typeof(get_player_config().get("system_styles", {})) == TYPE_DICTIONARY else {}
	var sc = styles.get(style_key, styles.get("温和引导型", {}))
	return sc if typeof(sc) == TYPE_DICTIONARY else {}

func _append_comm(world: WorldInstance, speaker: String, text: String, kind: String, extra: Dictionary = {}) -> Dictionary:
	if world == null:
		return {}
	var entry: Dictionary = {"day": int(world.world_time), "speaker": speaker, "text": text, "kind": kind}
	entry.merge(extra, true)
	world.system_communications.append(entry)
	while world.system_communications.size() > 300:
		world.system_communications.pop_front()
	return entry

func _reward_value(host_reward: Dictionary) -> float:
	var acc_cfg: Dictionary = get_player_config().get("acceptance", {}) if typeof(get_player_config().get("acceptance", {})) == TYPE_DICTIONARY else {}
	var val: float = float(host_reward.get("cultivation", 0)) * float(acc_cfg.get("reward_cultivation_weight", 0.5))
	var items = host_reward.get("items", {})
	if typeof(items) == TYPE_DICTIONARY:
		for iid in items:
			val += float(int(items[iid])) * float(acc_cfg.get("reward_item_weight", 2.0))
	return val

## 宿主自主决定是否接受玩家任务（按信任/风险/奖励/性格/系统人格风格/健康）。
func host_decide_player_offer(world: WorldInstance, host: CharacterInstance, quest: Dictionary) -> Dictionary:
	if world == null or host == null or quest.is_empty():
		return {"ok": false, "reason": "无效任务"}
	if str(quest.get("source", "")) != SOURCE_PLAYER:
		return {"ok": false, "reason": "不是玩家任务"}
	if str(quest.get("state", "")) != STATE_OFFERED:
		return {"ok": false, "reason": "任务不在待决定状态"}
	var acc_cfg: Dictionary = get_player_config().get("acceptance", {}) if typeof(get_player_config().get("acceptance", {})) == TYPE_DICTIONARY else {}
	var custom: Dictionary = quest.get("custom_def", {}) if typeof(quest.get("custom_def", {})) == TYPE_DICTIONARY else {}
	var host_reward: Dictionary = custom.get("host_reward", {}) if typeof(custom.get("host_reward", {})) == TYPE_DICTIONARY else {}
	var risk: int = int(custom.get("risk", 10))
	var reward_val: float = _reward_value(host_reward)
	var style_key := _host_style_key(host)
	var style_bonus: float = 0.0
	var style_bonuses = acc_cfg.get("style_bonuses", {})
	if typeof(style_bonuses) == TYPE_DICTIONARY and style_bonuses.has(style_key):
		style_bonus = float(style_bonuses[style_key])
	var trait_bonus: float = float(host.personality_traits.get("discipline", 0)) * float(acc_cfg.get("trait_discipline_weight", 3.0)) / 100.0 + float(host.personality_traits.get("ambition", 0)) * float(acc_cfg.get("trait_ambition_weight", 2.0)) / 100.0
	var score: float = float(acc_cfg.get("base", 30.0)) + float(host.system_trust) * float(acc_cfg.get("trust_weight", 1.0)) + reward_val * float(acc_cfg.get("reward_weight", 1.0)) - float(risk) * float(acc_cfg.get("risk_weight", 1.0)) + style_bonus + trait_bonus
	var hard_refuse: bool = risk >= int(acc_cfg.get("hard_risk_threshold", 20)) and int(host.system_trust) < int(acc_cfg.get("hard_min_trust", 10))
	if int(host.health) < int(acc_cfg.get("low_health_threshold", 25)):
		score -= float(acc_cfg.get("low_health_penalty", 25.0))
	var accepted: bool = (not hard_refuse) and score >= float(acc_cfg.get("threshold", 28.0))
	var sc := _style_cfg(style_key)
	quest["acceptance_score"] = score
	quest["host_style"] = style_key
	var title := str(custom.get("name", quest.get("title", "任务")))
	var template: WorldDefinition = world_manager.get_world_definition(world)
	if accepted:
		quest["state"] = STATE_ACTIVE
		quest["accepted_day"] = int(world.world_time)
		quest["offer_reason"] = "接受"
		var reply := str(sc.get("quest_accept", "我接下这个任务。"))
		_append_comm(world, "host", reply, "quest_accept", {"host_id": host.character_id, "quest_instance_id": quest.get("quest_instance_id", "")})
		_record_player_quest_event(world, host, "player_quest_accepted", quest, {"acceptance_score": score}, template)
		quests_changed.emit()
		return {"ok": true, "accepted": true, "score": score, "reason": "接受", "reply": reply}
	# 拒绝：保留绑定，不解除系统；按配置退回预留奖励
	var refusal_reason := str(sc.get("refuse_hint", "眼下不愿执行此任务。"))
	if hard_refuse:
		refusal_reason = "风险过高，而信任尚浅：" + refusal_reason
	quest["state"] = STATE_DECLINED
	quest["refusal_reason"] = refusal_reason
	quest["offer_reason"] = "拒绝"
	var penalties = acc_cfg.get("refuse_trust_penalty", 1)
	host.system_trust = maxi(0, int(host.system_trust) - int(penalties))
	var reply2 := str(sc.get("quest_refuse", "这件事恕难从命。"))
	_append_comm(world, "host", reply2 + "（" + refusal_reason + "）", "quest_refuse", {"host_id": host.character_id, "quest_instance_id": quest.get("quest_instance_id", "")})
	_refund_reservation_if_any(quest, "宿主拒绝")
	_record_player_quest_event(world, host, "player_quest_refused", quest, {"acceptance_score": score, "reason": refusal_reason}, template)
	quest_failed.emit(quest)
	quests_changed.emit()
	return {"ok": true, "accepted": false, "score": score, "reason": refusal_reason, "reply": reply2}

func _compute_player_progress(custom: Dictionary, world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var ctype := str(custom.get("completion_type", ""))
	var params: Dictionary = custom.get("params", {}) if typeof(custom.get("params", {})) == TYPE_DICTIONARY else {}
	match ctype:
		"visited_region":
			var rid := str(params.get("target_region_id", ""))
			return {"progress": 1 if (rid != "" and host.location_id == rid) else 0, "target": 1}
		"item_at_least":
			var item_id := str(params.get("item_id", ""))
			var amount: int = maxi(1, int(params.get("amount", 1)))
			return {"progress": mini(amount, host.get_item_count(item_id)), "target": amount}
		"action_count":
			var need: int = maxi(1, int(params.get("count", 1)))
			return {"progress": mini(need, int(host.action_counters.get("cultivate", 0))), "target": need}
		"helped_character":
			var tid := str(params.get("target_id", ""))
			var need2 := 1
			return {"progress": mini(need2, int(host.action_counters.get("help:help:%s" % tid, 0))), "target": need2}
		"affection_at_least":
			var tid2 := str(params.get("target_id", ""))
			var min_aff: int = int(params.get("min_affection", 25))
			var rec: Dictionary = RelationshipManager.get_record(world, host.character_id, tid2)
			var val: int = int(rec.get("affection", 0)) if not rec.is_empty() else int(host.relationships.get(tid2, 0))
			return {"progress": clampi(val, 0, min_aff), "target": maxi(1, min_aff)}
		"breakthrough_count":
			var base_count: int = int(host.breakthrough_count) - int(int(custom.get("base_breakthrough_count", 0)))
			return {"progress": mini(1, maxi(0, base_count)), "target": 1}
	return {"progress": 0, "target": 1}

func _record_player_quest_event(world: WorldInstance, host: CharacterInstance, event_type: String, quest: Dictionary, extra: Dictionary, template: WorldDefinition) -> void:
	var title := get_quest_title(quest)
	var params: Dictionary = {"host_name": host.name, "quest_title": title, "quest_instance_id": str(quest.get("quest_instance_id", "")), "reason": str(extra.get("reason", "")), "amount": int(quest.get("refunded_faith", 0))}
	var state_changes: Dictionary = {"quest_instance_id": str(quest.get("quest_instance_id", "")), "quest_type": str(quest.get("custom_def", {}).get("quest_type", "")), "source": SOURCE_PLAYER, "state": str(quest.get("state", "")), "faith_reward": 0}
	state_changes.merge(extra, true)
	event_manager.record_event(world, event_type, [host.character_id] if host != null else [], host.location_id if host != null else "", state_changes, params, template)

func _settle_player_quest(world: WorldInstance, host: CharacterInstance, quest: Dictionary, template: WorldDefinition) -> bool:
	if host == null or not host.alive:
		return false
	# 0.7：宿主完全墮魔/失控期间暂停普通系统任务奖励结算（保留任务与绑定历史，可被救援恢复）
	if host.system_suspended or host.demon_fallen:
		return false
	if str(quest.get("source", "")) != SOURCE_PLAYER:
		return false
	if str(quest.get("state", "")) != STATE_COMPLETED:
		return false
	var settlement_id: String = "qreward:%s:%s:%s" % [world.world_id, host.character_id, str(quest.get("quest_instance_id", ""))]
	if _settled_reward_ids.has(settlement_id):
		quest["state"] = STATE_REWARDED
		quest["settlement_id"] = settlement_id
		return false
	_settled_reward_ids[settlement_id] = true
	quest["settlement_id"] = settlement_id
	var custom: Dictionary = quest.get("custom_def", {}) if typeof(quest.get("custom_def", {})) == TYPE_DICTIONARY else {}
	var host_reward: Dictionary = custom.get("host_reward", {}) if typeof(custom.get("host_reward", {})) == TYPE_DICTIONARY else {}
	var cult_gain: int = maxi(0, int(host_reward.get("cultivation", 0)))
	var items = host_reward.get("items", {})
	if typeof(items) == TYPE_DICTIONARY:
		for raw_item_id in items:
			var count: int = int(items[raw_item_id])
			if count > 0:
				host.add_item(str(raw_item_id), count)
	if cult_gain > 0:
		world_simulation.apply_cultivation(world, host, cult_gain, "player_quest_reward", true, template)
	host.system_trust = mini(100, int(host.system_trust) + 1)
	# 预留奖励被用于发放宿主奖励：不回流信仰，不增加信仰收益
	quest["reservation_state"] = "consumed"
	quest["reserved_faith_consumed"] = int(quest.get("reserved_faith", 0))
	quest["state"] = STATE_REWARDED
	quest["completed_world_time"] = int(world.world_time) if int(quest.get("completed_world_time", 0)) <= 0 else int(quest.get("completed_world_time", 0))
	quest_rewarded.emit(quest, settlement_id)
	var title := get_quest_title(quest)
	var params: Dictionary = {"host_name": host.name, "quest_title": title, "quest_instance_id": str(quest.get("quest_instance_id", ""))}
	var state_changes: Dictionary = {
		"quest_instance_id": str(quest.get("quest_instance_id", "")),
		"quest_type": str(custom.get("quest_type", "")),
		"source": SOURCE_PLAYER,
		"faith_reward": 0,
		"host_cultivation_reward": cult_gain,
		"host_items_reward": items.duplicate(true) if typeof(items) == TYPE_DICTIONARY else {},
		"reservation_consumed": int(quest.get("reserved_faith", 0)),
	}
	event_manager.record_event(world, "player_quest_completed", [host.character_id], host.location_id, state_changes, params, template)
	return true

## 预留奖励退回（幂等）：只返还玩家此前预付的预留信仰，不增加 total_faith_earned。
func apply_reservation_refund(quest: Dictionary, reason: String, world: WorldInstance = null) -> int:
	if quest.is_empty():
		return 0
	if bool(quest.get("reservation_refunded", false)):
		return 0
	var amount: int = int(quest.get("reserved_faith", 0))
	if amount <= 0:
		return 0
	quest["reservation_refunded"] = true
	quest["reservation_state"] = "refunded"
	quest["refunded_faith"] = amount
	quest["refund_reason"] = reason
	quest["refund_day"] = int(world.world_time) if world != null else 0
	if game_state != null:
		game_state.set_faith(int(game_state.faith) + amount)
	if world == null:
		world = world_manager.get_world(str(quest.get("world_id", ""))) if world_manager != null else null
	if world != null:
		var host: CharacterInstance = world.get_character(str(quest.get("host_id", "")))
		var title := get_quest_title(quest)
		var template: WorldDefinition = world_manager.get_world_definition(world)
		event_manager.record_event(world, "player_quest_refunded", [host.character_id] if host != null else [], host.location_id if host != null else "", {"quest_instance_id": str(quest.get("quest_instance_id", "")), "amount": amount, "reason": reason}, {"host_name": host.name if host != null else "未知", "quest_title": title, "amount": amount, "reason": reason}, template)
	return amount

## 根据宿主当前真实状态刷新进度，达标则标记 completed 并立即唯一结算。
func update_quests(world: WorldInstance, host: CharacterInstance) -> void:
	if world == null or host == null or not host.alive or _updating:
		return
	# 0.7：完全墮魔/系统暂停期间冻结正常任务推进与奖励（不删除任务/记忆/绑定）
	if host.system_suspended or host.demon_fallen:
		return
	_updating = true
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var guard: int = 0
	while guard < 12:
		guard += 1
		var any_changed: bool = false
		for q in get_quests_for_host(world.world_id, host.character_id):
			if str(q.get("source", SOURCE_SYSTEM_AUTO)) == SOURCE_PLAYER:
				if str(q.get("state", "")) != STATE_ACTIVE:
					continue
				if int(q.get("deadline_world_day", -1)) >= 0 and int(world.world_time) > int(q.get("deadline_world_day", -1)):
					q["state"] = STATE_FAILED
					q["failure_reason"] = "超过期限"
					any_changed = true
					_refund_reservation_if_any(q, "超过期限")
					_record_player_quest_event(world, host, "player_quest_failed", q, {"reason": "超过期限"}, template)
					quest_failed.emit(q)
					continue
				var custom: Dictionary = q.get("custom_def", {}) if typeof(q.get("custom_def", {})) == TYPE_DICTIONARY else {}
				var progress_res: Dictionary = _compute_player_progress(custom, world, host)
				var progress: int = int(progress_res.get("progress", 0))
				var target: int = maxi(1, int(progress_res.get("target", 1)))
				if progress != int(q.get("progress", 0)):
					q["progress"] = progress
					any_changed = true
				if progress >= target:
					q["progress"] = target
					q["state"] = STATE_COMPLETED
					q["completed_world_time"] = world.world_time
					any_changed = true
					quest_completed.emit(q)
					_settle_player_quest(world, host, q, template)
				continue
			if str(q.get("state", "")) != STATE_ACTIVE:
				continue
			var def: Dictionary = get_quest_definition(str(q.get("quest_id", "")))
			if def.is_empty() and typeof(q.get("custom_def", null)) == TYPE_DICTIONARY:
				def = q["custom_def"]
			if def.is_empty():
				continue
			var target2: int = maxi(1, int(def.get("target", 1)))
			var progress2: int = _compute_progress(def, world, host, template)
			if def.get("type") == "breakthrough_count":
				progress2 = maxi(0, progress2 - int(q.get("bind_breakthroughs",0)))
			elif def.get("type") == "action_count":
				progress2 = maxi(0, progress2 - int(q.get("bind_counter", 0)))
			if progress2 != int(q.get("progress", 0)):
				q["progress"] = progress2
			if progress2 >= target2:
				q["progress"] = target2
				q["state"] = STATE_COMPLETED
				q["completed_world_time"] = world.world_time
				any_changed = true
				quest_completed.emit(q)
				_settle_quest(world, host, q, template)
		if not any_changed:
			break
	_updating = false
	# 系统自动任务不会停：完成的越多，系统会继续发布新的循环任务补足 3 个进行中
	_maybe_issue_more_auto_quests(world, host, template)
	quests_changed.emit()

func _compute_progress(def: Dictionary, world: WorldInstance, host: CharacterInstance, template: WorldDefinition) -> int:
	var obj_type: String = str(def.get("type", ""))
	match obj_type:
		"journey":
			return host.visited_regions.size()
		"checkin_total":
			return host.checkin_total
		"breakthrough_count":
			return host.breakthrough_count
		"action_count":
			var action_id: String = str(def.get("action_id", ""))
			if action_id == "" or typeof(host.action_counters) != TYPE_DICTIONARY:
				return 0
			return int(host.action_counters.get(action_id, 0))
		"visit_region_type":
			var target_type: String = str(def.get("target_region_type", ""))
			var count: int = 0
			for region_id in host.visited_regions:
				var region: Dictionary = world.get_region(str(region_id))
				if region.is_empty() and template != null:
					region = template.get_region(str(region_id))
				if str(region.get("region_type", region.get("type", ""))) == target_type:
					count += 1
			return count
	return 0

## 结算任务：宿主奖励 + 主世界信仰回流；同一任务实例只结算一次。
func _settle_quest(world: WorldInstance, host: CharacterInstance, quest: Dictionary, template: WorldDefinition) -> bool:
	if host == null or not host.alive:
		return false
	# 0.7：宿主墮魔/失控时暂停普通系统任务奖励
	if host.system_suspended or host.demon_fallen:
		return false
	if str(quest.get("state", "")) != STATE_COMPLETED:
		return false
	if str(quest.get("source", SOURCE_SYSTEM_AUTO)) == SOURCE_PLAYER:
		return _settle_player_quest(world, host, quest, template)
	var settlement_id: String = "qreward:%s:%s:%s" % [world.world_id, host.character_id, str(quest.get("quest_id", ""))]
	if _settled_reward_ids.has(settlement_id):
		# 已结算过：只修正状态，不重复发奖
		quest["state"] = STATE_REWARDED
		quest["settlement_id"] = settlement_id
		return false
	_settled_reward_ids[settlement_id] = true
	quest["settlement_id"] = settlement_id
	var def: Dictionary = get_quest_definition(str(quest.get("quest_id", "")))
	if def.is_empty() and typeof(quest.get("custom_def", null)) == TYPE_DICTIONARY:
		def = quest["custom_def"]
	var host_reward: Dictionary = def.get("host_reward", {}) if typeof(def.get("host_reward", {})) == TYPE_DICTIONARY else {}
	var cult_gain: int = maxi(0, int(host_reward.get("cultivation", 0)))
	var items = host_reward.get("items", {})
	if typeof(items) == TYPE_DICTIONARY:
		for raw_item_id in items:
			var count: int = int(items[raw_item_id])
			if count > 0:
				host.add_item(str(raw_item_id), count)
	if cult_gain > 0:
		world_simulation.apply_cultivation(world, host, cult_gain, "quest_reward", true, template)
	host.system_trust += 2
	var faith_reward: int = maxi(0, int(def.get("faith_reward", 0)))
	if faith_reward > 0:
		# 首次信仰回流：先标记，再入账，确保同一结算内观测到完整状态
		if game_state.mark_first_faith_return():
			world.world_flags["first_return"] = {"name": host.name, "task": get_quest_title(quest), "faith": faith_reward}
		game_state.add_faith(faith_reward)
		world.faith_contribution += faith_reward
	quest["state"] = STATE_REWARDED
	quest["completed_world_time"] = world.world_time if int(quest.get("completed_world_time", 0)) <= 0 else int(quest.get("completed_world_time", 0))
	quest_rewarded.emit(quest, settlement_id)
	if faith_reward > 0:
		event_manager.record_event(world, "faith_return", [host.character_id], host.location_id, {
			"faith_amount": faith_reward,
			"quest_id": str(quest.get("quest_id", "")),
			"world_faith_contribution": world.faith_contribution,
		}, {
			"world_name": world.name,
			"faith_amount": faith_reward,
		}, template)
	event_manager.record_event(world, "quest_completed", [host.character_id], host.location_id, {
		"quest_id": str(quest.get("quest_id", "")),
		"quest_instance_id": str(quest.get("quest_instance_id", "")),
		"faith_reward": faith_reward,
		"host_cultivation_reward": cult_gain,
		"host_items_reward": items.duplicate(true) if typeof(items) == TYPE_DICTIONARY else {},
	}, {
		"host_name": host.name,
		"quest_name": str(def.get("name", str(quest.get("quest_id", "")))),
		"faith_reward": faith_reward,
	}, template)
	return true

## 外部（测试 / 未来事件）触发唯一结算入口：只对 completed 状态任务生效且幂等。
func try_settle_quest(quest_instance_id: String) -> bool:
	var quest: Dictionary = get_quest(str(quest_instance_id))
	if quest.is_empty():
		return false
	var world: WorldInstance = world_manager.get_world(str(quest.get("world_id", "")))
	if world == null:
		return false
	var host: CharacterInstance = world.get_character(str(quest.get("host_id", "")))
	if host == null:
		return false
	return _settle_quest(world, host, quest, world_manager.get_world_definition(world))

## 放弃/失败任务（供未来扩展；当前主线任务不会进入失败流程）。
func mark_quest_failed(quest_instance_id: String) -> bool:
	var quest: Dictionary = get_quest(quest_instance_id)
	if quest.is_empty():
		return false
	if [STATE_ACTIVE, STATE_COMPLETED].has(str(quest.get("state", ""))):
		quest["state"] = STATE_FAILED
		_refund_reservation_if_any(quest, "任务失败")
		quest_failed.emit(quest)
		quests_changed.emit()
		return true
	return false

## 世界崩溃：结束该世界未完成任务，回收/退回玩家预留信仰，不发放奖励；世界归档后任务记录保留。
## 返回 {failed, refunded, quest_instance_ids, world_id}。
func handle_world_collapse(world, ctx: Dictionary = {}) -> Dictionary:
	var w: WorldInstance = null
	var wid: String = ""
	if world is WorldInstance:
		w = world
		wid = w.world_id
	else:
		wid = str(world)
		if world_manager != null:
			w = world_manager.get_archived_world(wid)
			if w == null:
				w = world_manager.get_world(wid)
	if wid == "":
		return {"failed": 0, "refunded": 0, "quest_instance_ids": [], "world_id": ""}
	var failed_count: int = 0
	var refunded_total: int = 0
	var failed_ids: Array = []
	for q in _quests.values():
		if typeof(q) != TYPE_DICTIONARY:
			continue
		if str(q.get("world_id", "")) != wid:
			continue
		var st: String = str(q.get("state", ""))
		# 预留资源处理：无论任务状态，只要仍有未退预留即退回（幂等）
		if int(q.get("reserved_faith", 0)) > 0 and not bool(q.get("reservation_refunded", false)) and str(q.get("reservation_state", "")) != "consumed":
			refunded_total += apply_reservation_refund(q, "世界崩溃", w)
		if [STATE_ACTIVE, STATE_COMPLETED, STATE_AVAILABLE, "offered"].has(st):
			q["state"] = STATE_FAILED
			q["failure_reason"] = "世界崩溃"
			q["failed_world_time"] = int(w.world_time) if w != null else 0
			failed_count += 1
			failed_ids.append(str(q.get("quest_instance_id", "")))
			quest_failed.emit(q)
	if failed_count > 0 or refunded_total > 0:
		quests_changed.emit()
	return {"failed": failed_count, "refunded": refunded_total, "quest_instance_ids": failed_ids, "world_id": wid}

## 宿主飞升：停止其全部未结算任务，保留历史，回收/退回未消耗预留资源。
func handle_host_ascension(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var result: Dictionary = {"failed": 0, "refunded": 0, "quest_instance_ids": []}
	if world == null or host == null:
		return result
	var changed := false
	for q in get_quests_for_host(world.world_id, host.character_id):
		var st := str(q.get("state", ""))
		if int(q.get("reserved_faith", 0)) > 0 and not bool(q.get("reservation_refunded", false)) and str(q.get("reservation_state", "")) != "consumed":
			var amt: int = apply_reservation_refund(q, "宿主飞升", world)
			result["refunded"] = int(result["refunded"]) + amt
			changed = true
		if [STATE_ACTIVE, STATE_COMPLETED, STATE_AVAILABLE, "offered"].has(st):
			q["state"] = STATE_FAILED
			q["failure_reason"] = "宿主飞升"
			q["failed_world_time"] = int(world.world_time)
			result["failed"] = int(result["failed"]) + 1
			(result["quest_instance_ids"] as Array).append(str(q.get("quest_instance_id", "")))
			quest_failed.emit(q)
			changed = true
	if changed:
		quests_changed.emit()
	return result

## 宿主死亡：停止其全部未结算任务（不再发放奖励），玩家预留奖励按规则退回（见 InterventionManager）。
func on_host_death(world: WorldInstance, host: CharacterInstance) -> void:
	if world == null or host == null:
		return
	var changed := false
	for q in get_quests_for_host(world.world_id, host.character_id):
		var st := str(q.get("state", ""))
		if [STATE_ACTIVE, STATE_COMPLETED, STATE_AVAILABLE, "offered"].has(st):
			q["state"] = STATE_FAILED
			q["failure_reason"] = "宿主身故"
			_refund_reservation_if_any(q, "宿主身故")
			quest_failed.emit(q)
			changed = true
	if changed:
		quests_changed.emit()

## 预留奖励退回钩子：由 InterventionManager 在 0.5 中实现具体逻辑（避免测试环境缺少节点时报错）。
func _refund_reservation_if_any(quest: Dictionary, reason: String) -> void:
	if int(quest.get("reserved_faith", 0)) <= 0:
		return
	var im = get_node_or_null("../InterventionManager")
	if im != null and im.has_method("refund_quest_reservation"):
		im.refund_quest_reservation(quest, reason)
	else:
		apply_reservation_refund(quest, reason, world_manager.get_world(str(quest.get("world_id", ""))))


# ---------------------------------------------------------------------------
# 循环系统任务：系统自动推给宿主的任务会持续增加（保持约 3 个进行中）
# ---------------------------------------------------------------------------

const AUTO_ACTIVE_TARGET := 3

func _maybe_issue_more_auto_quests(world: WorldInstance, host: CharacterInstance, _template: WorldDefinition) -> void:
	if world == null or host == null or not host.alive or host.ascended or host.is_competitor:
		return
	if host.system_id == "":
		return
	var active_auto: Array = []
	var any_failed := false
	var kinds_active: Dictionary = {}
	for q in get_quests_for_host(world.world_id, host.character_id):
		if str(q.get("source", SOURCE_SYSTEM_AUTO)) != SOURCE_SYSTEM_AUTO:
			continue
		var st: String = str(q.get("state", ""))
		if st in [STATE_FAILED, "declined", "cancelled"]:
			any_failed = true
			continue
		if st == STATE_ACTIVE:
			active_auto.append(q)
			var cd: Dictionary = q.get("custom_def", {}) if typeof(q.get("custom_def", {})) == TYPE_DICTIONARY else {}
			if str(cd.get("kind", "")) != "":
				kinds_active[str(cd.get("kind", ""))] = true
	if any_failed:
		return
	if active_auto.size() >= AUTO_ACTIVE_TARGET:
		return
	# 若该宿主此前所有自动任务都已终止，不再无限补发；正常完成/结算会继续补足。
	var issue_count: int = AUTO_ACTIVE_TARGET - active_auto.size()
	while issue_count > 0 and active_auto.size() < AUTO_ACTIVE_TARGET:
		issue_count -= 1
		var seq: int = int(world.world_flags.get("auto_quest_round_" + host.character_id, 0)) + 1
		var kinds: Array = _auto_quest_kinds_for(world, host)
		if kinds.is_empty():
			break
		var start: int = absi(hash(host.character_id + "|" + str(world.world_time) + "|" + str(seq))) % kinds.size()
		var chosen := ""
		for i in range(kinds.size()):
			var k: String = str(kinds[(start + i) % kinds.size()])
			if not kinds_active.has(k):
				chosen = k
				break
		if chosen == "":
			# 所有类型都已有进行中任务，退而生成“勤修不辍”
			if not kinds_active.has("action_count"):
				chosen = "action_count"
			else:
				break
		var def: Dictionary = _build_auto_quest_def(world, host, chosen, seq)
		if def.is_empty():
			break
		world.world_flags["auto_quest_round_" + host.character_id] = seq
		var qiid: String = "q_%04d" % _next_quest_seq
		_next_quest_seq += 1
		var action_key: String = str(def.get("action_id", ""))
		var bind_counter := 0
		if action_key != "" and typeof(host.action_counters) == TYPE_DICTIONARY:
			bind_counter = int(host.action_counters.get(action_key, 0))
		var quest: Dictionary = {
			"quest_instance_id": qiid,
			"quest_id": "auto_%s_%s" % [chosen, qiid],
			"world_id": world.world_id,
			"host_id": host.character_id,
			"source": SOURCE_SYSTEM_AUTO,
			"bind_breakthroughs": host.breakthrough_count,
			"bind_counter": bind_counter,
			"state": STATE_ACTIVE,
			"progress": 0,
			"created_world_time": world.world_time,
			"completed_world_time": 0,
			"settlement_id": "",
			"custom_def": def,
		}
		_quests[qiid] = quest
		_quest_instance_order.append(qiid)
		active_auto.append(quest)
		kinds_active[chosen] = true
		_append_comm(world, "system", "系统发布了新的任务「%s」：%s" % [str(def.get("name", "任务")), str(def.get("description", ""))], "quest_issued", {"host_id": host.character_id, "quest_instance_id": qiid})
		quests_changed.emit()

func _auto_quest_kinds_for(world: WorldInstance, host: CharacterInstance) -> Array:
	var kinds: Array = ["action_count", "breakthrough", "checkin"]
	if world != null and host != null and host.visited_regions.size() < world.regions.size():
		kinds.append("journey")
	return kinds

func _build_auto_quest_def(world: WorldInstance, host: CharacterInstance, kind: String, seq: int) -> Dictionary:
	var scale: int = maxi(1, seq)
	match kind:
		"checkin":
			var target_n: int = maxi(2, int(host.checkin_total) + 5 + (scale % 3) * 2)
			return {"kind": "checkin", "name": "累计签到 %d 次" % target_n, "description": "系统循环任务：宿主累计完成 %d 次签到。" % target_n, "type": "checkin_total", "target": target_n, "host_reward": {"cultivation": 20 + target_n * 2, "items": {"spirit_stone": 2}}, "faith_reward": 3}
		"breakthrough":
			return {"kind": "breakthrough", "name": "再破一境", "description": "系统循环任务：宿主再次完成一次境界突破。", "type": "breakthrough_count", "target": 1, "host_reward": {"cultivation": 30 + scale * 5, "items": {"cultivation_pill": 1}}, "faith_reward": 5}
		"journey":
			var visited_n: int = host.visited_regions.size()
			var target_j: int = visited_n + 1
			var region_total: int = world.regions.size() if world != null else 5
			if target_j > region_total:
				return {}
			return {"kind": "journey", "name": "踏足新地（%d 处）" % target_j, "description": "系统循环任务：宿主亲自走过 %d 处不同的地方。" % target_j, "type": "journey", "target": target_j, "host_reward": {"cultivation": 15, "items": {"spirit_herb": 1}}, "faith_reward": 3}
		"action_count":
			var cur: int = int((host.action_counters as Dictionary).get("cultivate", 0)) if typeof(host.action_counters) == TYPE_DICTIONARY else 0
			var target_a: int = cur + 5
			return {"kind": "action_count", "name": "勤修不辍（修炼 %d 次）" % target_a, "description": "系统循环任务：累计完成 %d 次修炼（当前 %d 次）。" % [target_a, cur], "type": "action_count", "action_id": "cultivate", "target": target_a, "host_reward": {"cultivation": 18 + scale * 3, "items": {"cultivation_pill": 1}}, "faith_reward": 3}
	return {}
