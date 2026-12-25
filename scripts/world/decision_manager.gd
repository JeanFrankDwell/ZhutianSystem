extends Node
## DecisionManager：重大人生决策管理（候选生成、规则 AI、LLM 决策校验与执行）。
## 记录 decision_id、合法候选、最终行动、决策来源与实际结果；
## 程序校验后原子执行，未注册行动/不合法候选/状态过期/重复响应都会被拒绝。
## 负责 kinds: master_injured（师父重伤）与 last_ferry（《最后一渡》）。
## 挂在主场景 Main 下，节点名 DecisionManager。

signal decision_created(decision: Dictionary)
signal decision_resolved(decision: Dictionary)

const CONFIG_PATH := "res://data/decisions.json"
const AIPresence := preload("res://scripts/world/ai_presence.gd")
const RESOURCE_PREFERENCE := ["healing_pill", "spirit_herb", "cultivation_pill", "spirit_stone"]

@onready var world_manager: Node = get_node("../WorldManager")
@onready var event_manager: Node = get_node("../EventManager")
@onready var world_simulation: Node = get_node("../WorldSimulation")
@onready var system_manager: Node = get_node_or_null("../SystemManager")
@onready var game_state: Node = get_node_or_null("../GameState")

var _cfg: Dictionary = {}

func _ready() -> void:
	load_config()
	var ai := _ai()
	if ai != null:
		if ai.has_signal("ai_request_completed") and not ai.ai_request_completed.is_connected(_on_ai_request_completed):
			ai.ai_request_completed.connect(_on_ai_request_completed)
		if ai.has_signal("ai_request_failed") and not ai.ai_request_failed.is_connected(_on_ai_request_failed):
			ai.ai_request_failed.connect(_on_ai_request_failed)

func _ai() -> Node:
	return get_node_or_null("../AIServiceClient")

func _on_ai_request_completed(request_id: String, response: Dictionary, meta: Dictionary) -> void:
	if str(meta.get("kind", "")) != "decision":
		return
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var did := str(meta.get("decision_id", ""))
	var decision: Dictionary = world.decisions.get(did, {})
	if decision.is_empty() or str(decision.get("state", "")) != "pending":
		return
	if str(response.get("decision_id", "")) != did:
		decision["ai_rejected_reason"] = "decision_id_mismatch"
		var fb := resolve_with_rule(world, did, _default_ctx())
		if bool(fb.get("ok", false)):
			decision["source"] = "fallback_rule"
			decision["reason"] = "AI 响应 decision_id 不匹配，按规则兜底"
		return
	var res: Dictionary = handle_ai_response(world, did, response, _default_ctx())
	if not bool(res.get("ok", false)) and str(res.get("rejected", "")) == "character_dead":
		return

func _on_ai_request_failed(_request_id: String, reason: String, meta: Dictionary) -> void:
	if str(meta.get("kind", "")) != "decision":
		return
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var did := str(meta.get("decision_id", ""))
	var decision: Dictionary = world.decisions.get(did, {})
	if decision.is_empty() or str(decision.get("state", "")) != "pending":
		return
	decision["ai_rejected_reason"] = "ai_" + reason
	var fb := resolve_with_rule(world, did, _default_ctx())
	if bool(fb.get("ok", false)):
		decision["source"] = "fallback_rule"
		decision["reason"] = "AI 请求失败（%s），按规则兜底" % reason

func load_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		_cfg = {}
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	_cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func reload_config() -> void:
	load_config()

func get_config() -> Dictionary:
	if _cfg.is_empty():
		load_config()
	return _cfg

func get_kind_config(kind: String) -> Dictionary:
	var kinds: Dictionary = get_config().get("kinds", {}) if typeof(get_config().get("kinds", {})) == TYPE_DICTIONARY else {}
	return kinds.get(kind, {}) if typeof(kinds.get(kind, {})) == TYPE_DICTIONARY else {}

func get_action_def(kind: String, action_id: String) -> Dictionary:
	var kc := get_kind_config(kind)
	for a in kc.get("actions", []):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("action_id", "")) == action_id:
			return a
	return {}

## 状态版本：用于检测 AI 响应返回时世界/人物状态是否已变化。
func compute_state_revision(world: WorldInstance, character: CharacterInstance) -> int:
	if world == null or character == null:
		return 0
	var payload: Array = [
		int(world.world_time),
		str(world.world_id),
		character.character_id, bool(character.alive), int(character.health), int(character.realm),
		int(character.cultivation_progress), str(character.location_id), str(character.master_id), int(character.system_trust),
		character.inventory.duplicate(true), character.relationships.duplicate(true),
	]
	return hash(JSON.stringify(payload))

func _next_decision_id(world: WorldInstance) -> String:
	world.next_decision_seq = int(world.next_decision_seq) + 1
	return "dec_%04d" % int(world.next_decision_seq)

func _get_master(world: WorldInstance, character: CharacterInstance) -> CharacterInstance:
	if world == null or character == null or character.master_id == "":
		return null
	var m: CharacterInstance = world.get_character(character.master_id)
	if m != null and m.alive:
		return m
	return null

func _get_beneficiary(world: WorldInstance, context: Dictionary) -> CharacterInstance:
	var bid := str(context.get("beneficiary_id", ""))
	if bid == "":
		return null
	var b: CharacterInstance = world.get_character(bid)
	if b != null and b.alive:
		return b
	return null

func _find_helper(world: WorldInstance, actor: CharacterInstance, exclude_ids: Array, items: Array) -> CharacterInstance:
	if world == null or actor == null:
		return null
	var best: CharacterInstance = null
	var best_score := -999.0
	for c in world.characters:
		if not (c is CharacterInstance) or not c.alive or c.character_id == actor.character_id:
			continue
		if exclude_ids.has(c.character_id):
			continue
		var has_item := false
		for item_id in items:
			if c.get_item_count(str(item_id)) > 0:
				has_item = true
				break
		if not has_item:
			continue
		var rec: Dictionary = RelationshipManager.get_record(world, actor.character_id, c.character_id)
		var score := float(rec.get("affection", 0)) * 0.3 + float(rec.get("trust", 0)) * 0.2
		if c.location_id == actor.location_id:
			score += 10.0
		if c.faction_id == actor.faction_id and c.faction_id != "":
			score += 5.0
		if score > best_score:
			best_score = score
			best = c
	return best

func _preferred_item(character: CharacterInstance, action_def: Dictionary) -> String:
	var req = action_def.get("requires_resource", [])
	if typeof(req) != TYPE_ARRAY or req.is_empty():
		return ""
	for item_id in RESOURCE_PREFERENCE:
		if req.has(item_id) and character.get_item_count(str(item_id)) > 0:
			return str(item_id)
	for item_id in req:
		if character.get_item_count(str(item_id)) > 0:
			return str(item_id)
	return ""

func _action_legal(world: WorldInstance, character: CharacterInstance, kind: String, action_id: String, context: Dictionary) -> Dictionary:
	if world == null or character == null or not character.alive:
		return {"ok": false, "reason": "人物不存在或已死亡"}
	var adef := get_action_def(kind, action_id)
	if adef.is_empty():
		return {"ok": false, "reason": "未注册的决策行动"}
	var actor := character
	match kind:
		"master_injured":
			var master := _get_master(world, actor)
			if master == null:
				return {"ok": false, "reason": "师父不存在或已离世"}
			var req = adef.get("requires_resource", [])
			if typeof(req) == TYPE_ARRAY and not req.is_empty():
				var item := _preferred_item(actor, adef)
				if item == "":
					return {"ok": false, "reason": "缺少可消耗的资源"}
				return {"ok": true, "reason": "", "item_id": item}
			if adef.has("requires_other_helper"):
				var helper := _find_helper(world, actor, [master.character_id], adef.get("requires_other_helper", []))
				if helper == null:
					return {"ok": false, "reason": "没有可求助的同道"}
				return {"ok": true, "reason": "", "helper_id": helper.character_id}
			if action_id == "prioritize_breakthrough":
				if actor.health <= 15:
					return {"ok": false, "reason": "健康过低无法突破"}
				return {"ok": true, "reason": ""}
			return {"ok": true, "reason": ""}
		"last_ferry":
			var beneficiary := _get_beneficiary(world, context)
			if beneficiary == null:
				return {"ok": false, "reason": "受困者不存在或已死亡"}
			var req2 = adef.get("requires_resource", [])
			if typeof(req2) == TYPE_ARRAY and not req2.is_empty():
				var item2 := _preferred_item(actor, adef)
				if item2 == "":
					return {"ok": false, "reason": "缺少可提供的资源"}
				return {"ok": true, "reason": "", "item_id": item2}
			return {"ok": true, "reason": ""}
		"competition_encounter":
			if character.in_battle:
				return {"ok": false, "reason": "人物正在战斗中"}
			var other_id := str(context.get("other_host_id", context.get("other_id", "")))
			var other: CharacterInstance = world.get_character(other_id) if other_id != "" else null
			if other == null or not other.alive:
				return {"ok": false, "reason": "竞争对象不存在或已死亡"}
			if other.character_id == character.character_id:
				return {"ok": false, "reason": "不能与自己竞争"}
			if other.in_battle:
				return {"ok": false, "reason": "竞争对象正在战斗中"}
			var allowed = context.get("allowed_actions", [])
			if typeof(allowed) == TYPE_ARRAY and not allowed.is_empty() and not allowed.has(action_id):
				return {"ok": false, "reason": "该竞争事件不允许此行动"}
			if action_id == "trade":
				var actor_can: bool = actor.get_item_count("spirit_stone") > 0 or actor.get_item_count("cultivation_pill") > 0 or actor.get_item_count("spirit_herb") > 0
				var other_can: bool = other.get_item_count("spirit_stone") > 0 or other.get_item_count("cultivation_pill") > 0 or other.get_item_count("spirit_herb") > 0
				if not actor_can or not other_can:
					return {"ok": false, "reason": "双方缺少可交易资源"}
			return {"ok": true, "reason": ""}
	return {"ok": true, "reason": ""}

func _build_legal_actions(world: WorldInstance, character: CharacterInstance, kind: String, context: Dictionary) -> Array:
	var kc := get_kind_config(kind)
	var result: Array = []
	for a in kc.get("actions", []):
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var action_id := str(a.get("action_id", ""))
		if action_id == "":
			continue
		var chk := _action_legal(world, character, kind, action_id, context)
		if bool(chk.get("ok", false)):
			var entry: Dictionary = {
				"action_id": action_id,
				"label": str(a.get("label", action_id)),
				"description": str(a.get("description", "")),
			}
			if str(chk.get("item_id", "")) != "":
				entry["preferred_item"] = str(chk["item_id"])
			if str(chk.get("helper_id", "")) != "":
				entry["helper_id"] = str(chk["helper_id"])
			result.append(entry)
	return result

## 创建重大决策。默认立即用规则 AI 结算；allow_defer=true 时保留 pending 供 AI 异步应答/测试。
func create_decision(world: WorldInstance, character: CharacterInstance, kind: String, context: Dictionary = {}, ctx: Dictionary = {}, allow_defer: bool = false) -> Dictionary:
	if world == null or character == null or not character.alive:
		return {}
	var kc := get_kind_config(kind)
	if kc.is_empty():
		return {}
	# 同一人物同一类决策已有 pending 时不重复创建
	for did in world.decision_order:
		var existing: Dictionary = world.decisions.get(str(did), {})
		if not existing.is_empty() and str(existing.get("state", "")) == "pending" and str(existing.get("character_id", "")) == character.character_id and str(existing.get("kind", "")) == kind:
			return existing
	var decision_id := _next_decision_id(world)
	var legal_actions := _build_legal_actions(world, character, kind, context)
	if legal_actions.is_empty():
		return {}
	var decision: Dictionary = {
		"decision_id": decision_id,
		"world_id": world.world_id,
		"character_id": character.character_id,
		"kind": kind,
		"event_type": kind,
		"title": str(kc.get("title", kind)),
		"description": str(kc.get("description", "")),
		"legal_actions": legal_actions,
		"context": context.duplicate(true),
		"created_day": int(world.world_time),
		"state_revision": compute_state_revision(world, character),
		"state": "pending",
		"chosen_action": "",
		"action_label": "",
		"source": "",
		"reason": "",
		"dialogue": "",
		"result": {},
		"resolved_day": -1,
		"ai_rejected_reason": "",
		"ai_attempts": 0,
	}
	world.decisions[decision_id] = decision
	world.decision_order.append(decision_id)
	decision_created.emit(decision)
	var sim_ctx: Dictionary = ctx if not ctx.is_empty() else _default_ctx()
	if not allow_defer:
		var ai := _ai()
		if ai != null and ai.has_method("should_use_ai_for_decision") and bool(ai.should_use_ai_for_decision(world, decision)):
			var queued_res: Dictionary = ai.request_decision(world, decision, sim_ctx)
			if bool(queued_res.get("queued", false)):
				decision["ai_request_id"] = str(queued_res.get("request_id", ""))
				decision["ai_state"] = "pending_response"
				return decision
		resolve_with_rule(world, decision_id, sim_ctx)
	return decision

func _default_ctx() -> Dictionary:
	return {"event_manager": event_manager, "world_simulation": world_simulation, "decision_manager": self, "system_manager": system_manager, "world_manager": world_manager, "combat_manager": get_node_or_null("../CombatManager")}

func _trait_norm(character: CharacterInstance, dim: String) -> float:
	if typeof(character.personality_traits) != TYPE_DICTIONARY:
		return 0.0
	return clampf(float(character.personality_traits.get(dim, 0)) / 100.0, -1.0, 1.0)

func _relation_target_for(world: WorldInstance, character: CharacterInstance, decision: Dictionary, key: String) -> String:
	if key == "master":
		return str(character.master_id)
	if key == "beneficiary":
		return str(decision.get("context", {}).get("beneficiary_id", ""))
	return str(decision.get("context", {}).get(key + "_id", ""))

func score_action(world: WorldInstance, character: CharacterInstance, decision: Dictionary, action_def: Dictionary, ctx: Dictionary = {}) -> float:
	var cfg := get_config()
	var trait_scale: float = float(cfg.get("trait_scale", 40.0))
	var relation_scale: float = float(cfg.get("relation_scale", 30.0))
	var goal_bonus: float = float(cfg.get("goal_bonus", 8.0))
	var memory_bonus: float = float(cfg.get("memory_bonus", 2.0))
	var system_bonus: float = float(cfg.get("system_suggestion_bonus", 5.0))
	var score: float = float(action_def.get("base", 0.0))
	# 六维性格
	var trait_weights = action_def.get("trait_weights", {})
	if typeof(trait_weights) == TYPE_DICTIONARY:
		for dim in trait_weights:
			score += _trait_norm(character, str(dim)) * float(trait_weights[dim]) * trait_scale
	# 关系
	var relation_weights = action_def.get("relation_weights", {})
	if typeof(relation_weights) == TYPE_DICTIONARY and world != null:
		for rel_key in relation_weights:
			var tid := _relation_target_for(world, character, decision, str(rel_key))
			if tid == "":
				continue
			var rec: Dictionary = RelationshipManager.get_record(world, character.character_id, tid)
			var fields = relation_weights[rel_key]
			if typeof(fields) == TYPE_DICTIONARY:
				for field in fields:
					score += clampf(float(rec.get(str(field), 0)) / 100.0, -1.0, 1.0) * float(fields[field]) * relation_scale
	# 个人目标
	var hints = action_def.get("goal_hints", [])
	if typeof(hints) == TYPE_ARRAY:
		for g in character.short_term_goals + character.long_term_goals:
			if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "active")) == "active" and hints.has(str(g.get("type", ""))):
				score += goal_bonus
				break
	# 重要记忆（长期记忆影响决策）
	var action_id := str(action_def.get("action_id", ""))
	for mem in character.important_memories:
		if typeof(mem) != TYPE_DICTIONARY:
			continue
		var mt := str(mem.get("event_type", ""))
		if (action_id == "save_master_with_resource" or action_id == "seek_help_from_others") and (mt == "apprenticeship" or mt == "master_injured"):
			score += memory_bonus
		elif action_id == "save_person" and mt == "last_ferry":
			score += memory_bonus
	# 竞争事件：历史仇恨/合作记忆影响选择（长期记忆驱动）
	if str(decision.get("kind", "")) == "competition_encounter":
		var ev_type_mem := str(decision.get("context", {}).get("competition_event", ""))
		for mem2 in character.important_memories:
			if typeof(mem2) != TYPE_DICTIONARY:
				continue
			var mt2 := str(mem2.get("event_type", ""))
			if mt2.find("battle") >= 0 or mt2.find("threaten") >= 0 or mt2.find("grudge") >= 0 or mt2.find("flee") >= 0:
				if action_id == "fight" or action_id == "threaten":
					score += memory_bonus * 2.0
			if mt2.find("cooperation") >= 0 and (action_id == "cooperate" or action_id == "negotiate"):
				score += memory_bonus * 1.5
		if ev_type_mem == "reunion_revenge" and action_id == "fight":
			score += memory_bonus * 4.0
	# 系统建议 / 玩家建议
	var suggestion := str(decision.get("context", {}).get("system_suggestion", ""))
	if suggestion != "" and suggestion == action_id:
		score += system_bonus
	if typeof(character.pending_advice) == TYPE_DICTIONARY:
		var advice := str(character.pending_advice.get("advice", ""))
		if advice != "" and (advice == action_id or action_def.get("goal_hints", []).has(advice)):
			score += system_bonus * 0.8
	# 情绪/需求轻微影响
	if typeof(character.emotional_state) == TYPE_DICTIONARY and action_id == "leave":
		score += float(character.emotional_state.get("stress", 0)) * 0.03
	return score

func resolve_with_rule(world: WorldInstance, decision_id: String, ctx: Dictionary = {}) -> Dictionary:
	var decision: Dictionary = world.decisions.get(decision_id, {}) if world != null else {}
	if decision.is_empty():
		return {"ok": false, "reason": "决策不存在"}
	if str(decision.get("state", "")) != "pending":
		return {"ok": false, "reason": "决策已结算"}
	var character: CharacterInstance = world.get_character(str(decision.get("character_id", "")))
	if character == null or not character.alive:
		decision["state"] = "expired"
		decision["reason"] = "人物已死亡"
		return {"ok": false, "reason": "人物已死亡"}
	var best_action := ""
	var best_score := -INF
	var scored: Array = []
	for entry in decision.get("legal_actions", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var aid := str(entry.get("action_id", ""))
		var adef := get_action_def(str(decision.get("kind", "")), aid)
		if adef.is_empty():
			continue
		var sc := score_action(world, character, decision, adef, ctx)
		scored.append({"action_id": aid, "score": sc})
		if sc > best_score:
			best_score = sc
			best_action = aid
	if best_action == "":
		return {"ok": false, "reason": "没有合法候选"}
	var adef_best := get_action_def(str(decision.get("kind", "")), best_action)
	var reason := "规则AI：综合性格/关系/目标/资源评估，选择「%s」" % str(adef_best.get("label", best_action))
	return resolve_decision(world, decision_id, best_action, "rule", reason, "", ctx)

## 严格执行一个决策候选（供规则、玩家确认与 AI 响应共用）。非法时返回失败且无副作用。
func resolve_decision(world: WorldInstance, decision_id: String, action_id: String, source: String = "rule", reason: String = "", dialogue: String = "", ctx: Dictionary = {}) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "无效世界"}
	var decision: Dictionary = world.decisions.get(decision_id, {})
	if decision.is_empty():
		return {"ok": false, "reason": "决策不存在"}
	if str(decision.get("state", "")) != "pending":
		return {"ok": false, "reason": "决策已结算或过期，不能重复执行"}
	var character: CharacterInstance = world.get_character(str(decision.get("character_id", "")))
	if character == null or not character.alive:
		decision["state"] = "expired"
		return {"ok": false, "reason": "人物不存在或已死亡"}
	var legal_ids: Array = []
	for entry in decision.get("legal_actions", []):
		if typeof(entry) == TYPE_DICTIONARY:
			legal_ids.append(str(entry.get("action_id", "")))
	if not legal_ids.has(action_id):
		return {"ok": false, "reason": "候选行动不在合法列表中"}
	var chk := _action_legal(world, character, str(decision.get("kind", "")), action_id, decision.get("context", {}))
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": str(chk.get("reason", "行动条件已不满足"))}
	var sim_ctx: Dictionary = ctx if not ctx.is_empty() else _default_ctx()
	var result: Dictionary = _execute_decision(world, character, decision, action_id, source, reason, dialogue, sim_ctx)
	if not bool(result.get("ok", false)):
		return result
	decision["state"] = "resolved"
	decision["chosen_action"] = action_id
	decision["action_label"] = str(result.get("action_label", action_id))
	decision["source"] = source
	decision["reason"] = reason
	decision["dialogue"] = dialogue
	decision["resolved_day"] = int(world.world_time)
	decision["result"] = result.get("result", {}).duplicate(true)
	decision["outcome"] = str(result.get("outcome", ""))
	if source == "ai" and reason.strip_edges() != "":
		var thought := AIPresence.clean_text(reason, 80)
		if thought != "":
			AIPresence.set_thought(world, character.character_id, thought, int(world.world_time))
	character.decision_history.append({
		"decision_id": decision_id, "world_day": int(world.world_time), "kind": str(decision.get("kind", "")),
		"chosen_action": action_id, "action_label": str(result.get("action_label", action_id)),
		"source": source, "reason": reason, "outcome": str(result.get("outcome", "")),
		"result": decision["result"].duplicate(true),
	})
	decision_resolved.emit(decision)
	return {"ok": true, "reason": "", "decision": decision, "result": decision["result"], "outcome": decision["outcome"]}

## AI 响应入口：校验合法性/状态版本/是否重复；失败丢弃并按规则重选。
func handle_ai_response(world: WorldInstance, decision_id: String, response: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	if world == null:
		return {"ok": false, "rejected": "invalid_world"}
	var decision: Dictionary = world.decisions.get(decision_id, {})
	if decision.is_empty():
		return {"ok": false, "rejected": "missing_decision"}
	if str(decision.get("state", "")) != "pending":
		return {"ok": false, "rejected": "duplicate_or_expired", "reason": "该决策已结算，不会重复执行"}
	var character: CharacterInstance = world.get_character(str(decision.get("character_id", "")))
	if character == null or not character.alive:
		decision["state"] = "expired"
		decision["ai_rejected_reason"] = "character_dead"
		return {"ok": false, "rejected": "character_dead", "fallback": {}}
	decision["ai_attempts"] = int(decision.get("ai_attempts", 0)) + 1
	var action_id := str(response.get("action_id", "")) if typeof(response) == TYPE_DICTIONARY else ""
	if typeof(response) == TYPE_DICTIONARY and response.has("decision_id") and str(response.get("decision_id", "")) != decision_id:
		decision["ai_rejected_reason"] = "decision_id_mismatch"
		var fb0 := resolve_with_rule(world, decision_id, ctx)
		return {"ok": false, "rejected": "decision_id_mismatch", "fallback": fb0}
	var legal_ids: Array = []
	for entry in decision.get("legal_actions", []):
		if typeof(entry) == TYPE_DICTIONARY:
			legal_ids.append(str(entry.get("action_id", "")))
	if action_id == "" or not legal_ids.has(action_id):
		decision["ai_rejected_reason"] = "illegal_action"
		var fb := resolve_with_rule(world, decision_id, ctx)
		return {"ok": false, "rejected": "illegal_action", "fallback": fb}
	var revision: int = int(decision.get("state_revision", 0))
	if compute_state_revision(world, character) != revision:
		decision["ai_rejected_reason"] = "state_revision_changed"
		var fb2 := resolve_with_rule(world, decision_id, ctx)
		return {"ok": false, "rejected": "state_revision_changed", "fallback": fb2}
	var chk := _action_legal(world, character, str(decision.get("kind", "")), action_id, decision.get("context", {}))
	if not bool(chk.get("ok", false)):
		decision["ai_rejected_reason"] = "action_no_longer_legal"
		var fb3 := resolve_with_rule(world, decision_id, ctx)
		return {"ok": false, "rejected": "action_no_longer_legal", "fallback": fb3}
	var reason := str(response.get("reason", "")) if typeof(response) == TYPE_DICTIONARY else ""
	var dialogue := str(response.get("dialogue", "")) if typeof(response) == TYPE_DICTIONARY else ""
	var res := resolve_decision(world, decision_id, action_id, "ai", reason, dialogue, ctx)
	return {"ok": bool(res.get("ok", false)), "rejected": "" if bool(res.get("ok", false)) else str(res.get("reason", "")), "result": res}

func _execute_decision(world: WorldInstance, character: CharacterInstance, decision: Dictionary, action_id: String, source: String, reason: String, dialogue: String, ctx: Dictionary) -> Dictionary:
	var kind := str(decision.get("kind", ""))
	var adef := get_action_def(kind, action_id)
	var action_label := str(adef.get("label", action_id))
	var context: Dictionary = decision.get("context", {}) if typeof(decision.get("context", {})) == TYPE_DICTIONARY else {}
	var template = ctx.get("world_manager").get_world_definition(world) if ctx.get("world_manager", null) != null and ctx.get("world_manager").has_method("get_world_definition") else null
	var em = ctx.get("event_manager", null)
	match kind:
		"master_injured":
			var master := _get_master(world, character)
			if master == null:
				return {"ok": false, "reason": "师父不存在"}
			var outcome := ""
			var result: Dictionary = {}
			var participants: Array = [character.character_id, master.character_id]
			match action_id:
				"save_master_with_resource":
					var item := _preferred_item(character, adef)
					if item == "":
						return {"ok": false, "reason": "缺少资源"}
					character.add_item(item, -1)
					master.health = mini(100, int(master.health) + 25)
					GoalManager.set_history_flag(character, "master_saved", int(world.world_time), "以自身资源救治师父")
					GoalManager.rebalance_after_event(world, character, "master_saved", int(world.world_time), ctx)
					RelationshipManager.apply_directed_delta(world, character.character_id, master.character_id, {"trust": 5, "respect": 5, "affection": 4}, "")
					RelationshipManager.apply_directed_delta(world, master.character_id, character.character_id, {"trust": 4, "affection": 6, "respect": 4}, "")
					outcome = "saved"
					result = {"item_spent": item, "master_health": master.health, "master_saved": true}
				"seek_help_from_others":
					var helper := _find_helper(world, character, [master.character_id], adef.get("requires_other_helper", ["healing_pill", "spirit_herb", "cultivation_pill"]))
					if helper == null:
						return {"ok": false, "reason": "没有可求助的同道"}
					var hitem := ""
					for it in adef.get("requires_other_helper", ["healing_pill", "spirit_herb", "cultivation_pill"]):
						if helper.get_item_count(str(it)) > 0:
							hitem = str(it)
							break
					if hitem == "":
						return {"ok": false, "reason": "同道已无可用资源"}
					helper.add_item(hitem, -1)
					master.health = mini(100, int(master.health) + 20)
					GoalManager.set_history_flag(character, "master_saved", int(world.world_time), "求助同道救治师父")
					GoalManager.rebalance_after_event(world, character, "master_saved", int(world.world_time), ctx)
					RelationshipManager.add_tag(world, master.character_id, helper.character_id, RelationshipManager.TAG_BENEFACTOR)
					RelationshipManager.apply_directed_delta(world, character.character_id, helper.character_id, {"trust": 5, "respect": 4, "affection": 3}, "")
					RelationshipManager.apply_directed_delta(world, helper.character_id, character.character_id, {"affection": 3, "trust": 2}, "")
					RelationshipManager.apply_directed_delta(world, master.character_id, character.character_id, {"trust": 4, "affection": 3}, "")
					participants.append(helper.character_id)
					outcome = "saved_by_other"
					result = {"helper_id": helper.character_id, "item_spent": hitem, "master_health": master.health, "master_saved": true}
				"prioritize_breakthrough":
					var def = ctx.get("world_manager").get_world_definition(world) if ctx.get("world_manager", null) != null else null
					var gain := 30
					if def != null:
						gain = maxi(10, int(def.get_realm_required_progress(int(character.realm)) * 0.3))
					var sim_node = ctx.get("world_simulation", null)
					if sim_node != null and sim_node.has_method("apply_cultivation"):
						sim_node.apply_cultivation(world, character, gain, "prioritize_breakthrough", true, def)
					else:
						character.cultivation_progress += gain
					character.health = maxi(1, int(character.health) - 5)
					master.health = maxi(1, int(master.health) - 12)
					RelationshipManager.apply_directed_delta(world, character.character_id, master.character_id, {"trust": -6, "respect": -3, "affection": -3}, "")
					RelationshipManager.apply_directed_delta(world, master.character_id, character.character_id, {"affection": -6, "trust": -4}, "")
					outcome = "breakthrough"
					result = {"cultivation_gain": gain, "master_health": master.health, "master_saved": false}
				"leave_for_resources":
					master.health = maxi(1, int(master.health) - 10)
					character.add_item("spirit_herb", 1)
					RelationshipManager.apply_directed_delta(world, character.character_id, master.character_id, {"trust": -2, "respect": -1}, "")
					RelationshipManager.apply_directed_delta(world, master.character_id, character.character_id, {"trust": -2}, "")
					outcome = "leave"
					result = {"gained_item": "spirit_herb", "master_health": master.health, "master_saved": false}
				_:
					return {"ok": false, "reason": "未注册行动"}
			var state_changes: Dictionary = {
				"decision_id": str(decision.get("decision_id", "")), "kind": kind, "chosen_action": action_id,
				"action_label": action_label, "source": source, "reason": reason, "dialogue": dialogue, "outcome": outcome,
			}
			state_changes.merge(result, true)
			if em != null:
				em.record_event(world, "master_injured", participants, character.location_id, state_changes, {
					"character_name": character.name, "master_name": master.name,
					"region_name": world.get_region_name(character.location_id), "action_label": action_label,
				}, template)
			return {"ok": true, "result": result, "outcome": outcome, "action_label": action_label}
		"competition_encounter":
			var other_id := str(context.get("other_host_id", context.get("other_id", "")))
			var other: CharacterInstance = world.get_character(other_id) if other_id != "" else null
			if other == null or not other.alive:
				return {"ok": false, "reason": "竞争对象不存在或已死亡"}
			var comp_ctx: Dictionary = ctx.duplicate()
			if not comp_ctx.has("decision_manager"):
				comp_ctx["decision_manager"] = self
			var cres: Dictionary = CompetitionManager.resolve_encounter_choice(world, character, other, str(context.get("competition_event", "simultaneous_discovery")), context, action_id, comp_ctx, template if template is WorldDefinition else null)
			if not bool(cres.get("ok", false)):
				return {"ok": false, "reason": str(cres.get("reason", "竞争行动无法执行"))}
			var comp_result: Dictionary = cres.get("result", {}) if typeof(cres.get("result", {})) == TYPE_DICTIONARY else {}
			comp_result["competition_event"] = str(context.get("competition_event", ""))
			comp_result["chosen_action"] = action_id
			comp_result["outcome"] = str(cres.get("outcome", ""))
			if str(cres.get("event_id", "")) != "":
				comp_result["event_id"] = str(cres.get("event_id", ""))
			return {"ok": true, "result": comp_result, "outcome": str(cres.get("outcome", "")), "action_label": str(cres.get("action_label", action_label))}
		"last_ferry":
			var beneficiary := _get_beneficiary(world, context)
			if beneficiary == null:
				return {"ok": false, "reason": "受困者不存在"}
			var outcome2 := ""
			var result2: Dictionary = {}
			var participants2: Array = [character.character_id, beneficiary.character_id]
			var rel_fwd := {}
			var rel_rev := {}
			var tags_to_add: Array = []
			match action_id:
				"save_person":
					rel_rev = RelationshipManager.apply_directed_delta(world, beneficiary.character_id, character.character_id, {"trust": 14, "affection": 12, "respect": 10, "familiarity": 8, "hostility": -10}, "", [RelationshipManager.TAG_BENEFACTOR], [])
					rel_fwd = RelationshipManager.apply_directed_delta(world, character.character_id, beneficiary.character_id, {"affection": 6, "trust": 5, "familiarity": 4}, "")
					character.health = maxi(1, int(character.health) - 8)
					character.reputation = mini(100, int(character.reputation) + 5)
					beneficiary.personal_history.append({"world_day": int(world.world_time), "type": "last_ferry_saved", "by": character.character_id, "text": "渡口遇险，被 %s 所救" % character.name})
					outcome2 = "saved"
					result2 = {"rescued": true, "health_cost": 8, "reputation_gain": 5}
				"provide_resource":
					var item2 := _preferred_item(character, adef)
					if item2 == "":
						return {"ok": false, "reason": "缺少资源"}
					character.add_item(item2, -1)
					beneficiary.health = mini(100, int(beneficiary.health) + 15)
					rel_rev = RelationshipManager.apply_directed_delta(world, beneficiary.character_id, character.character_id, {"trust": 10, "respect": 8, "affection": 6}, "", [RelationshipManager.TAG_BENEFACTOR], [])
					rel_fwd = RelationshipManager.apply_directed_delta(world, character.character_id, beneficiary.character_id, {"trust": 3, "affection": 2}, "")
					character.reputation = mini(100, int(character.reputation) + 3)
					outcome2 = "resource"
					result2 = {"item_spent": item2, "beneficiary_health": beneficiary.health, "reputation_gain": 3}
				"contest_seal":
					character.add_item("ferry_seal", 1)
					rel_rev = RelationshipManager.apply_directed_delta(world, beneficiary.character_id, character.character_id, {"hostility": 25, "affection": -15, "trust": -10, "respect": -5, "familiarity": 5}, "")
					rel_fwd = RelationshipManager.apply_directed_delta(world, character.character_id, beneficiary.character_id, {"hostility": 5, "affection": -3}, "")
					character.reputation = maxi(0, int(character.reputation) - 4)
					outcome2 = "seal"
					result2 = {"item_gained": "ferry_seal", "reputation_change": -4}
				"leave":
					character.personal_history.append({"world_day": int(world.world_time), "type": "last_ferry_left", "text": "在柳溪渡口选择离开"})
					outcome2 = "left"
					result2 = {}
				_:
					return {"ok": false, "reason": "未注册行动"}
			# 记录剧情状态与后续事件计划（可重复体验：记录次数/日期/分支）
			var story_cfg := _load_story_cfg()
			var prev: Dictionary = world.story_state.get("last_ferry", {}) if typeof(world.story_state.get("last_ferry", {})) == TYPE_DICTIONARY else {}
			var run_index: int = int(prev.get("count", 0)) + 1
			world.story_state["last_ferry"] = {
				"count": run_index, "last_day": int(world.world_time), "outcome": outcome2,
				"actor_id": character.character_id, "beneficiary_id": beneficiary.character_id,
			}
			var delay: int = int(story_cfg.get("follow_up_delay_days", 3))
			if not world.story_state.has("last_ferry_followups") or typeof(world.story_state["last_ferry_followups"]) != TYPE_ARRAY:
				world.story_state["last_ferry_followups"] = []
			world.story_state["last_ferry_followups"].append({
				"day": int(world.world_time) + delay, "outcome": outcome2, "actor_id": character.character_id,
				"beneficiary_id": beneficiary.character_id, "run_index": run_index, "resolved": false,
			})
			var outcome_labels := {"saved": "舍身救人", "resource": "以资源相助", "seal": "争夺渡印", "left": "离开渡口"}
			var state_changes2: Dictionary = {
				"decision_id": str(decision.get("decision_id", "")), "kind": kind, "chosen_action": action_id,
				"action_label": action_label, "source": source, "reason": reason, "dialogue": dialogue,
				"outcome": outcome2, "outcome_label": str(outcome_labels.get(outcome2, outcome2)),
				"relationship_forward": rel_fwd, "relationship_reverse": rel_rev, "run_index": run_index,
			}
			state_changes2.merge(result2, true)
			if em != null:
				var ferry_loc: String = world.resolve_region_id("village")
				if ferry_loc == "":
					ferry_loc = world.resolve_region_id("town")
				if ferry_loc == "" and character != null:
					ferry_loc = character.location_id
				em.record_event(world, "last_ferry", participants2, ferry_loc, state_changes2, {
					"character_name": character.name, "other_name": beneficiary.name,
					"region_name": world.get_region_name(ferry_loc), "action_label": action_label,
					"outcome_label": str(outcome_labels.get(outcome2, outcome2)),
				}, template)
			return {"ok": true, "result": result2, "outcome": outcome2, "action_label": action_label}
	return {"ok": false, "reason": "未知决策类型"}

func _load_story_cfg() -> Dictionary:
	if not FileAccess.file_exists("res://data/story_events.json"):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/story_events.json"))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var stories: Dictionary = parsed.get("stories", {}) if typeof(parsed.get("stories", {})) == TYPE_DICTIONARY else {}
	var lf = stories.get("last_ferry", {})
	return lf if typeof(lf) == TYPE_DICTIONARY else {}

## 读档/新游戏后处理：pending 决策按当前状态重新校验，由规则兜底结算（不自动重放已完成/AI 请求）。
## 返回本次处理的 pending 数量；SaveManager 会在处理后立即持久化，确保重复读档不会重复执行。
func restore_pending_decisions(world: WorldInstance, ctx: Dictionary = {}) -> int:
	var resolved_count: int = 0
	if world == null:
		return 0
	for did in world.decision_order:
		var decision: Dictionary = world.decisions.get(str(did), {})
		if decision.is_empty() or str(decision.get("state", "")) != "pending":
			continue
		var character: CharacterInstance = world.get_character(str(decision.get("character_id", "")))
		if character == null or not character.alive:
			decision["state"] = "expired"
			decision["reason"] = "读档后人物已死亡"
			decision["ai_rejected_reason"] = "character_dead_after_load"
			resolved_count += 1
			continue
		if int(decision.get("state_revision", 0)) != compute_state_revision(world, character):
			decision["ai_rejected_reason"] = "state_revision_changed_after_load"
		var res := resolve_with_rule(world, str(did), ctx if not ctx.is_empty() else _default_ctx())
		if bool(res.get("ok", false)):
			decision["source"] = "fallback_rule_after_load"
			decision["reason"] = "读档后重新校验，按规则结算（不重放旧 AI 请求）"
			resolved_count += 1
		else:
			decision["state"] = "expired"
			decision["reason"] = "读档后重新校验失败：%s" % str(res.get("reason", ""))
			resolved_count += 1
	return resolved_count

func get_decisions_for_world(world: WorldInstance) -> Array:
	var result: Array = []
	if world == null:
		return result
	for did in world.decision_order:
		if world.decisions.has(did):
			result.append(world.decisions[did])
	return result

func get_pending_decision(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	for did in world.decision_order:
		var d: Dictionary = world.decisions.get(str(did), {})
		if not d.is_empty() and str(d.get("state", "")) == "pending":
			return d
	return {}

func get_major_event_types() -> Array:
	return ["master_injured", "last_ferry", "last_ferry_followup", "natural_death", "character_death", "realm_breakthrough", "faction_succession", "apprenticeship"]
