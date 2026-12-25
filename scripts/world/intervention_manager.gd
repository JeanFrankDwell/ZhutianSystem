extends Node
## InterventionManager：玩家干预与系统通讯（MVP 0.5 M5.4）。
## 规则：
## - 仅进入目标已连接世界（interactive 模式）后可干预；观察型世界只能查看。
## - 所有操作先校验：世界已连接、处于干预模式、宿主存活、系统绑定有效、配置合法、资源足够。
## - 失败操作原子回滚/不产生副作用；成功才扣除信仰、写入库存、事件与通讯记录。
## - 系统人格影响对话/建议/任务措辞；宿主信任 0-100 影响接受/拒绝与质疑，拒绝不会解除绑定。
## - 玩家任务预留奖励在取消/拒绝/失败/宿主死亡时幂等退回，且不增加 total_faith_earned（防刷信仰）。
## 挂在主场景 Main 下，节点名 InterventionManager。

signal communication_added(world_id: String, entry: Dictionary)
signal quest_published(world_id: String, quest: Dictionary)
signal item_gifted(world_id: String, host_id: String, item_id: String)

const LOW_TRUST_THRESHOLD := 20
const AIPresence := preload("res://scripts/world/ai_presence.gd")
const ORDER_LABELS := {"cultivate": "专心修炼", "rest": "调养休整", "system_task": "优先完成系统任务", "pause_pursuit": "暂缓远行与冒险"}

@onready var world_manager: Node = get_node("../WorldManager")
@onready var system_manager: Node = get_node("../SystemManager")
@onready var quest_manager: Node = get_node("../QuestManager")
@onready var event_manager: Node = get_node("../EventManager")
@onready var game_state: Node = get_node("../GameState")
@onready var world_session_controller: Node = get_node("../WorldSessionController")

func _ready() -> void:
	var ai := get_node_or_null("../AIServiceClient")
	if ai != null:
		if ai.has_signal("ai_request_completed") and not ai.ai_request_completed.is_connected(_on_ai_request_completed):
			ai.ai_request_completed.connect(_on_ai_request_completed)
		if ai.has_signal("ai_request_failed") and not ai.ai_request_failed.is_connected(_on_ai_request_failed):
			ai.ai_request_failed.connect(_on_ai_request_failed)

func _on_ai_request_completed(_request_id: String, response: Dictionary, meta: Dictionary) -> void:
	var kind := str(meta.get("kind", ""))
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	match kind:
		"dialogue":
			var reply := str(response.get("reply", "")).strip_edges()
			if reply != "":
				var hid := str(meta.get("character_id", ""))
				# 追加展示型通讯文本，不修改信任/关系/资源等核心状态
				_append_comm(world, "host", reply, "system_talk_ai", {"host_id": hid, "ai_generated": true})
				# 对话沉淀为宿主近期记忆，让之后的计划/对话能记起这次交谈
				var talker: CharacterInstance = world.get_character(hid)
				if talker != null:
					var said := AIPresence.clean_text(str(meta.get("message", "")), 80)
					var answer := AIPresence.clean_text(reply, 90)
					var mem_text := ("与系统交谈：“%s” 我答：“%s”" % [said, answer]) if said != "" else ("与系统交谈：我答：“%s”" % answer)
					talker.add_memory(int(world.world_time), "system_dialogue", mem_text, MemoryManager.recent_limit(), "")
					var order := str(response.get("order", "none"))
					if order != "none":
						AIPresence.set_pending_order(world, hid, order, reply, str(meta.get("message", "")))
		"narrative":
			var eid := str(meta.get("event_id", ""))
			var text := str(response.get("text", "")).strip_edges()
			var em := get_node("../EventManager")
			if text.is_empty() or response.get("fallback", false):
				return
			for collection in [world.event_history, world.system_communications]:
				for ev in collection:
					if ev.get("event_id", "") == eid:
						if ev.has("event_type"):
							ev["ai_narrative"] = text
						else:
							ev["text"] = text
			for key in world.world_flags:
				if str(key).begins_with("journey_"):
					for ev in world.world_flags[key]:
						if ev.event_id == eid:
							ev["ai_narrative"] = text
			em.story_updated.emit()
		"memory_summarize":
			var c: CharacterInstance = world.get_character(str(meta.get("character_id", "")))
			if c != null:
				MemoryManager.summarize_character(world, c, true, str(response.get("summary", "")))

func _on_ai_request_failed(_request_id: String, _reason: String, _meta: Dictionary) -> void:
	# 失败时保持规则兜底结果（通讯/摘要/叙事已由规则路径生成），无需修改核心状态
	pass

# ---------------------------------------------------------------------------
# 模式与合法性校验
# ---------------------------------------------------------------------------

func get_observation_block_text() -> String:
	return str(quest_manager.get_player_config().get("observation_block", "当前为观察型，不能干预。"))

## 返回不可干预原因；空字符串表示允许干预。
func get_intervention_block_reason(world_id: String) -> String:
	if world_id == "":
		return "未指定世界。"
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null:
		return "该世界尚未连接，无法干预。"
	if world_session_controller == null or str(world_session_controller.current_world_id) != world_id:
		return get_observation_block_text()
	if world.interaction_mode != WorldInstance.INTERACTION_INTERACTIVE:
		return get_observation_block_text()
	return ""

func is_intervention_available(world_id: String) -> bool:
	return get_intervention_block_reason(world_id) == ""

## 校验世界/会话/宿主/绑定；返回结构化结果。
func _validate_host(world_id: String, host_id: String) -> Dictionary:
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null:
		return {"ok": false, "reason": "该世界尚未连接，无法干预。"}
	var block: String = get_intervention_block_reason(world_id)
	if block != "":
		return {"ok": false, "reason": block}
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return {"ok": false, "reason": "宿主不存在。"}
	if not host.alive:
		return {"ok": false, "reason": "宿主已身故，无法沟通或干预。"}
	if host.system_id == "":
		return {"ok": false, "reason": "该人物未绑定系统。"}
	var system: SystemInstance = system_manager.get_system(host.system_id)
	if system == null or not system.is_bound() or system.bound_host_id != host.character_id:
		return {"ok": false, "reason": "系统绑定无效或已失联。"}
	if world.interaction_mode != WorldInstance.INTERACTION_INTERACTIVE:
		return {"ok": false, "reason": get_observation_block_text()}
	return {"ok": true, "world": world, "host": host, "system": system, "template": world_manager.get_world_definition(world)}

func _style_key(host: CharacterInstance, system: SystemInstance) -> String:
	if system != null:
		return str(system.personality)
	return ""

func _style_cfg(style_key: String) -> Dictionary:
	var styles = quest_manager.get_player_config().get("system_styles", {})
	if typeof(styles) != TYPE_DICTIONARY:
		return {}
	var sc = styles.get(style_key, styles.get("温和引导型", {}))
	return sc if typeof(sc) == TYPE_DICTIONARY else {}

func _append_comm(world: WorldInstance, speaker: String, text: String, kind: String, extra: Dictionary = {}) -> Dictionary:
	var entry: Dictionary = {"day": int(world.world_time), "speaker": speaker, "text": text, "kind": kind}
	entry.merge(extra, true)
	world.system_communications.append(entry)
	while world.system_communications.size() > 300:
		world.system_communications.pop_front()
	communication_added.emit(world.world_id, entry)
	return entry

# ---------------------------------------------------------------------------
# 系统通讯：对话与建议
# ---------------------------------------------------------------------------

## 与宿主对话（规则生成，受系统人格与宿主信任影响）。
func talk_to_host(world_id: String, host_id: String, player_message: String = "") -> Dictionary:
	var v: Dictionary = _validate_host(world_id, host_id)
	if not bool(v.get("ok", false)):
		return {"ok": false, "reason": str(v.get("reason", "不可干预"))}
	var world: WorldInstance = v["world"]
	var host: CharacterInstance = v["host"]
	var system: SystemInstance = v["system"]
	var style_key := _style_key(host, system)
	var sc := _style_cfg(style_key)
	var trust: int = int(host.system_trust)
	_append_comm(world, "player", player_message if player_message != "" else "（发起通讯）", "player_talk", {"host_id": host.character_id})
	var reply: String = ""
	var questioned: bool = false
	if trust < LOW_TRUST_THRESHOLD:
		questioned = true
		reply = str(sc.get("question", "你的指令依据不足，请说明。"))
	else:
		var prefix: String = str(sc.get("greeting", "系统在线。"))
		if trust >= 70:
			reply = prefix + "我会认真考虑你的意见。"
		elif trust >= 40:
			reply = prefix + "请说。"
		else:
			reply = prefix + "我会自行判断。"
	_append_comm(world, "system", reply, "system_talk", {"host_id": host.character_id, "style": style_key, "trust": trust})
	var ai_res: Dictionary = {"queued": false}
	var ai := get_node_or_null("../AIServiceClient")
	if ai != null and ai.has_method("request_dialogue"):
		ai_res = ai.request_dialogue(world, host, player_message, reply)
	return {"ok": true, "reply": reply, "style": style_key, "trust": trust, "questioned": questioned, "ai_requested": bool(ai_res.get("queued", false)), "ai_request_id": str(ai_res.get("request_id", ""))}

## 给予建议：写入宿主待处理建议，宿主行为/重大抉择按自身规则参考。
func give_advice(world_id: String, host_id: String, advice_type: String) -> Dictionary:
	var v: Dictionary = _validate_host(world_id, host_id)
	if not bool(v.get("ok", false)):
		return {"ok": false, "reason": str(v.get("reason", "不可干预"))}
	var advice_types = quest_manager.get_player_config().get("advice_types", {})
	if typeof(advice_types) != TYPE_DICTIONARY or not advice_types.has(advice_type):
		return {"ok": false, "reason": "未知建议类型。"}
	var adv = advice_types[advice_type]
	if typeof(adv) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "建议配置无效。"}
	var world: WorldInstance = v["world"]
	var host: CharacterInstance = v["host"]
	var system: SystemInstance = v["system"]
	var template: WorldDefinition = v["template"]
	var style_key := _style_key(host, system)
	var sc := _style_cfg(style_key)
	var hint: String = str(adv.get("hint", ""))
	var label: String = str(adv.get("label", advice_type))
	var prefix: String = str(sc.get("advice_prefix", "建议："))
	host.pending_advice = {
		"advice_type": advice_type,
		"action": str(adv.get("action", "")),
		"hint": hint,
		"label": label,
		"day": int(world.world_time),
		"expires_day": int(world.world_time) + 3,
		"style": style_key,
	}
	_append_comm(world, "system", prefix + hint, "advice", {"host_id": host.character_id, "advice_type": advice_type})
	event_manager.record_event(world, "advice_given", [host.character_id], host.location_id, {
		"advice_type": advice_type,
		"advice_label": label,
		"pending_days": 3,
	}, {"host_name": host.name, "advice_label": label, "hint": hint}, template)
	return {"ok": true, "advice_type": advice_type, "advice": adv, "reply": prefix + hint, "style": style_key}

## 玩家自由发言被 AI 解析出的“意旨”：需玩家确认后才真的改变宿主行为。
func confirm_order(world_id: String, host_id: String, accept: bool) -> Dictionary:
	var v: Dictionary = _validate_host(world_id, host_id)
	if not bool(v.get("ok", false)):
		return {"ok": false, "reason": str(v.get("reason", "不可干预"))}
	var world: WorldInstance = v["world"]
	var host: CharacterInstance = v["host"]
	var template: WorldDefinition = v["template"]
	var pending := AIPresence.get_pending_order(world, host.character_id)
	if pending.is_empty():
		return {"ok": false, "reason": "没有待确认的意旨"}
	var order := str(pending.get("order", "none"))
	var label := str(ORDER_LABELS.get(order, order))
	AIPresence.clear_pending_order(world, host.character_id)
	if not accept:
		_append_comm(world, "system", "宿主收回请求，仍按原计划行事。", "order_declined", {"host_id": host.character_id, "order": order})
		return {"ok": true, "accepted": false, "order": order, "label": label}
	if order in ["cultivate", "rest", "system_task"]:
		var advice_res: Dictionary = give_advice(world_id, host_id, order)
		if not bool(advice_res.get("ok", false)):
			return {"ok": false, "reason": str(advice_res.get("reason", "建议失败"))}
		_append_comm(world, "system", "宿主应下了你的话：%s。" % label, "order_accepted", {"host_id": host.character_id, "order": order})
		return {"ok": true, "accepted": true, "order": order, "label": label, "advice": advice_res}
	if order == "pause_pursuit":
		var until_day: int = int(world.world_time) + AIPresence.PAUSE_DEFAULT_DAYS
		AIPresence.set_pause_pursuit(world, host.character_id, until_day)
		world.world_flags.erase("intent_" + host.character_id)
		_append_comm(world, "system", "宿主放缓了脚步，暂缓远行与冒险（至第 %d 天）。" % until_day, "order_accepted", {"host_id": host.character_id, "order": order})
		event_manager.record_event(world, "order_accepted", [host.character_id], host.location_id, {"order": order, "until_day": until_day}, {"_narrative": "%s听从了系统的劝告，决定暂缓远行与冒险。" % host.name}, template)
		return {"ok": true, "accepted": true, "order": order, "label": label, "until_day": until_day}
	return {"ok": false, "reason": "未知意旨"}

# ---------------------------------------------------------------------------
# 玩家任务：发布、取消、预留奖励
# ---------------------------------------------------------------------------

func _validate_quest_spec(world: WorldInstance, template: WorldDefinition, quest_type: String, params: Dictionary) -> String:
	var defc: Dictionary = quest_manager.get_player_quest_type_def(quest_type)
	if defc.is_empty():
		return "未知任务类型。"
	var requires = defc.get("requires", [])
	if typeof(requires) == TYPE_ARRAY:
		for raw_key in requires:
			var key: String = str(raw_key)
			if not params.has(key):
				return "缺少任务参数：%s" % key
			var val = params[key]
			if typeof(val) == TYPE_STRING and str(val) == "":
				return "请先随宿主发现另一处地点。" if key == "target_region_id" else "请先选择任务目标。"
			if typeof(val) in [TYPE_INT, TYPE_FLOAT] and int(val) <= 0:
				return "目标数量须大于零。"
	match str(defc.get("completion_type", "")):
		"visited_region":
			var rid: String = str(params.get("target_region_id", ""))
			if world.get_region(rid).is_empty() and (template == null or template.get_region(rid).is_empty()):
				return "目标区域不存在。"
		"item_at_least":
			var iid: String = str(params.get("item_id", ""))
			if template == null or template.get_resource_definition(iid).is_empty():
				return "目标物品不存在。"
		"helped_character", "affection_at_least":
			var tid: String = str(params.get("target_id", ""))
			var target: CharacterInstance = world.get_character(tid)
			if target == null or not target.alive or tid == str(params.get("actor_id", "")):
				return "目标人物不存在或已身故。"
	return ""

## 发布玩家任务：校验 → 原子扣除/预留信仰 → 创建任务 → 宿主自主决定接受/拒绝。
func publish_player_quest(world_id: String, host_id: String, quest_type: String, params: Dictionary = {}, title: String = "", description: String = "", deadline_days: int = -1, auto_decide: bool = true) -> Dictionary:
	var v: Dictionary = _validate_host(world_id, host_id)
	if not bool(v.get("ok", false)):
		return {"ok": false, "reason": str(v.get("reason", "不可干预"))}
	var world: WorldInstance = v["world"]
	var host: CharacterInstance = v["host"]
	var template: WorldDefinition = v["template"]
	var defc: Dictionary = quest_manager.get_player_quest_type_def(quest_type)
	if defc.is_empty():
		return {"ok": false, "reason": "未知任务类型。"}
	var qparams: Dictionary = params.duplicate(true)
	qparams["actor_id"] = host.character_id
	var invalid: String = _validate_quest_spec(world, template, quest_type, qparams)
	if invalid != "":
		return {"ok": false, "reason": invalid}
	if quest_type == "help_character" or quest_type == "improve_relationship":
		if str(qparams.get("target_id", "")) == host.character_id:
			return {"ok": false, "reason": "目标人物不能是宿主本人。"}
	if quest_type == "acquire_item" and str(qparams.get("item_id", "")) == "ferry_seal":
		return {"ok": false, "reason": "该物品不可作为玩家任务目标。"}
	var reserve: int = maxi(0, int(defc.get("reserve_faith", 0)))
	if int(game_state.faith) < reserve:
		return {"ok": false, "reason": "信仰不足（需要预留 %d）。" % reserve}
	# 原子：扣除预留（不经过 add_faith，不改变 total_faith_earned）
	game_state.set_faith(int(game_state.faith) - reserve)
	var quest: Dictionary = quest_manager.create_player_quest(world, host, quest_type, qparams, title, description, deadline_days)
	if quest.is_empty():
		game_state.set_faith(int(game_state.faith) + reserve)
		return {"ok": false, "reason": "目标任务创建失败。"}
	var qtitle: String = quest_manager.get_quest_title(quest)
	var style_key := _style_key(host, v["system"])
	var sc := _style_cfg(style_key)
	_append_comm(world, "system", str(sc.get("quest_prefix", "任务：")) + qtitle, "quest_publish", {"host_id": host.character_id, "quest_instance_id": str(quest.get("quest_instance_id", ""))})
	event_manager.record_event(world, "player_quest_offered", [host.character_id], host.location_id, {
		"quest_instance_id": str(quest.get("quest_instance_id", "")),
		"quest_type": quest_type,
		"source": "player",
		"reserved_faith": reserve,
	}, {"host_name": host.name, "quest_title": qtitle}, template)
	quest_published.emit(world.world_id, quest)
	var decision: Dictionary = {}
	if auto_decide:
		decision = quest_manager.host_decide_player_offer(world, host, quest)
	return {"ok": true, "quest": quest, "decision": decision, "reserved_faith": reserve}

## 玩家取消任务：仅 offered/active 可取消；幂等退回预留奖励。
func cancel_player_quest(quest_instance_id: String) -> Dictionary:
	var quest: Dictionary = quest_manager.get_quest(quest_instance_id)
	if quest.is_empty():
		return {"ok": false, "reason": "任务不存在。"}
	if str(quest.get("source", "")) != quest_manager.SOURCE_PLAYER:
		return {"ok": false, "reason": "只能取消玩家任务。"}
	var world_id: String = str(quest.get("world_id", ""))
	var block: String = get_intervention_block_reason(world_id)
	if block != "":
		return {"ok": false, "reason": block}
	var st := str(quest.get("state", ""))
	if not [quest_manager.STATE_OFFERED, quest_manager.STATE_ACTIVE, quest_manager.STATE_COMPLETED].has(st):
		return {"ok": false, "reason": "任务不在可取消状态。"}
	quest["state"] = quest_manager.STATE_CANCELLED
	quest["failure_reason"] = "玩家取消"
	var refunded: int = refund_quest_reservation(quest, "玩家取消")
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	var host: CharacterInstance = world.get_character(str(quest.get("host_id", ""))) if world != null else null
	var template: WorldDefinition = world_manager.get_world_definition(world) if world != null else null
	if world != null:
		event_manager.record_event(world, "player_quest_cancelled", [host.character_id] if host != null else [], host.location_id if host != null else "", {
			"quest_instance_id": quest_instance_id,
			"refunded_faith": refunded,
		}, {"quest_title": quest_manager.get_quest_title(quest)}, template)
		_append_comm(world, "system", "已取消任务「%s」。" % quest_manager.get_quest_title(quest), "quest_cancel", {"host_id": str(quest.get("host_id", "")), "quest_instance_id": quest_instance_id})
	quest_manager.quest_failed.emit(quest)
	quest_manager.quests_changed.emit()
	return {"ok": true, "quest": quest, "refunded": refunded}

## 退回预留奖励（幂等）；供 QuestManager 拒绝/失败/死亡钩子与取消调用。
func refund_quest_reservation(quest: Dictionary, reason: String) -> int:
	if quest.is_empty():
		return 0
	var world: WorldInstance = world_manager.get_world(str(quest.get("world_id", "")))
	return quest_manager.apply_reservation_refund(quest, reason, world)

# ---------------------------------------------------------------------------
# 道具赐予
# ---------------------------------------------------------------------------

func get_gift_item_def(item_id: String) -> Dictionary:
	var gifts = quest_manager.get_player_config().get("gift_items", [])
	if typeof(gifts) == TYPE_ARRAY:
		for raw in gifts:
			if typeof(raw) == TYPE_DICTIONARY and str(raw.get("item_id", "")) == item_id:
				return raw
	return {}

func get_gift_items() -> Array:
	var gifts = quest_manager.get_player_config().get("gift_items", [])
	return gifts.duplicate(true) if typeof(gifts) == TYPE_ARRAY else []

## 赐予道具：主世界信仰兑换基础道具，进入宿主库存，由宿主自行决定是否使用。
func gift_item(world_id: String, host_id: String, item_id: String) -> Dictionary:
	var v: Dictionary = _validate_host(world_id, host_id)
	if not bool(v.get("ok", false)):
		return {"ok": false, "reason": str(v.get("reason", "不可干预"))}
	var def := get_gift_item_def(item_id)
	if def.is_empty():
		return {"ok": false, "reason": "该道具不在可赐予列表中。"}
	var world: WorldInstance = v["world"]
	var host: CharacterInstance = v["host"]
	var system: SystemInstance = v["system"]
	var template: WorldDefinition = v["template"]
	if template == null or template.get_resource_definition(item_id).is_empty():
		return {"ok": false, "reason": "世界资源定义缺少该道具。"}
	var cost: int = maxi(0, int(def.get("faith_cost", 0)))
	if int(game_state.faith) < cost:
		return {"ok": false, "reason": "信仰不足（需要 %d）。" % cost}
	# 原子：扣信仰（不增加 total_faith_earned）并入宿主背包
	game_state.set_faith(int(game_state.faith) - cost)
	host.add_item(item_id, 1)
	var style_key := _style_key(host, system)
	var sc := _style_cfg(style_key)
	var item_name: String = str(def.get("name", item_id))
	if str(sc.get("grant", "")) != "":
		_append_comm(world, "system", str(sc.get("grant", "")), "gift", {"host_id": host.character_id, "item_id": item_id})
	var ev: Dictionary = event_manager.record_event(world, "item_gifted", [host.character_id], host.location_id, {
		"item_id": item_id,
		"faith_cost": cost,
		"host_item_count": host.get_item_count(item_id),
		"host_auto_used": false,
	}, {"host_name": host.name, "item_name": item_name, "faith_cost": cost}, template)
	host.add_memory(int(world.world_time), "item_gifted", str(ev.get("narrative_text", "")), 30, str(ev.get("event_id", "")))
	item_gifted.emit(world.world_id, host.character_id, item_id)
	return {"ok": true, "item_id": item_id, "faith_cost": cost, "host_item_count": host.get_item_count(item_id), "event_id": str(ev.get("event_id", "")), "host_auto_used": false}

# ---------------------------------------------------------------------------
# 宿主请求
# ---------------------------------------------------------------------------

func raise_host_request(world_id: String, host_id: String, request_text: String, request_type: String = "help") -> Dictionary:
	var v: Dictionary = _validate_host(world_id, host_id)
	if not bool(v.get("ok", false)):
		return {"ok": false, "reason": str(v.get("reason", "不可干预"))}
	if request_text.strip_edges() == "":
		return {"ok": false, "reason": "请求内容为空。"}
	var world: WorldInstance = v["world"]
	var host: CharacterInstance = v["host"]
	var template: WorldDefinition = v["template"]
	var rid: String = "req_%04d" % int(world.next_decision_seq)
	world.next_decision_seq += 1
	var req: Dictionary = {
		"request_id": rid,
		"world_id": world.world_id,
		"host_id": host.character_id,
		"request_type": request_type,
		"text": request_text,
		"day": int(world.world_time),
		"status": "open",
		"response": "",
	}
	world.host_requests.append(req)
	_append_comm(world, "host", request_text, "host_request", {"host_id": host.character_id, "request_id": rid})
	event_manager.record_event(world, "host_request", [host.character_id], host.location_id, {"request_id": rid, "request_type": request_type}, {"host_name": host.name, "request_text": request_text}, template)
	return {"ok": true, "request": req}

func get_host_requests(world_id: String = "", only_open: bool = false) -> Array:
	var result: Array = []
	var worlds: Array = []
	if world_id != "":
		var w: WorldInstance = world_manager.get_connected_world(world_id)
		if w != null:
			worlds.append(w)
	else:
		worlds = world_manager.get_connected_worlds()
	for world in worlds:
		for raw in world.host_requests:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			if only_open and str(raw.get("status", "")) != "open":
				continue
			result.append(raw)
	return result

func respond_host_request(world_id: String, request_id: String, accept: bool, response_text: String = "") -> Dictionary:
	var block: String = get_intervention_block_reason(world_id)
	if block != "":
		return {"ok": false, "reason": block}
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null:
		return {"ok": false, "reason": "世界未连接。"}
	for raw in world.host_requests:
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("request_id", "")) == request_id:
			if str(raw.get("status", "")) != "open":
				return {"ok": false, "reason": "请求已处理。"}
			raw["status"] = "accepted" if accept else "declined"
			raw["response"] = response_text
			raw["resolved_day"] = int(world.world_time)
			var host: CharacterInstance = world.get_character(str(raw.get("host_id", "")))
			if host != null and host.alive:
				host.system_trust = clampi(int(host.system_trust) + (2 if accept else -1), 0, 100)
				_append_comm(world, "system", response_text if response_text != "" else ("已收到你的请求。" if accept else "暂时无法回应。"), "request_response", {"host_id": host.character_id, "request_id": request_id})
			return {"ok": true, "request": raw}
	return {"ok": false, "reason": "请求不存在。"}

func get_communications(world_id: String, limit: int = 50) -> Array:
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null:
		return []
	var total: int = world.system_communications.size()
	var start: int = maxi(0, total - maxi(1, limit))
	var out: Array = []
	for i in range(start, total):
		out.append(world.system_communications[i])
	return out
