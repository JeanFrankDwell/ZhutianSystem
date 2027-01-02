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

## 每个宿主独立计算绑定月份，只保留当前月份的机会。
const TRAINING := {"attack": "攻击", "defense": "防御", "health": "气血上限", "cultivate": "修为", "heal": "疗伤", "life": "延寿", "purify": "净化", "skill": "领悟", "explore": "探索", "spar": "切磋"}

func training_options(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var month := floori((world.world_time - host.system_bind_day) / 30.0)
	var tier := 3 if month % 12 == 0 else (2 if month % 3 == 0 else 1)
	var result := {}
	if month <= int(host.divine_help.get("month", 0)):
		return result
	for key in TRAINING:
		var amount := mini(tier, 10 - int(host.divine_help.get(key, 0)))
		var cost := 20 * amount
		var unit := ""
		match key:
			"health":
				amount *= 10
			"cultivate":
				var template: WorldDefinition = world_manager.get_world_definition(world)
				var required := template.get_realm_required_progress(host.realm)
				amount = ceili(required * 0.15 * tier)
				cost = 15 * tier
				if host.realm >= world.get_realm_limit() or template.is_last_realm(host.realm):
					var remaining := required - host.cultivation_progress
					if remaining <= 0:
						continue
					cost = mini(cost, ceili(100.0 * remaining / required))
					amount = mini(amount, remaining)
			"heal":
				amount = mini(100 - host.health, 35 * tier)
				cost = 10
			"spar":
				if host.health >= 45:
					var gap := INF
					var power := CombatPowerCalculator.get_total(host)
					for peer: CharacterInstance in world.get_alive_characters_in_region(host.location_id):
						if peer == host or peer.in_battle or peer.ascended or peer.demon_fallen or peer.system_id != "":
							continue
						var delta := absi(CombatPowerCalculator.get_total(peer) - power)
						if delta < gap:
							gap = delta
							result[key] = {"target": peer.character_id, "cost": 10, "month": month, "label": "邀人切磋"}
				continue
			"explore":
				if host.health > 20:
					result[key] = {"cost": 8, "month": month, "label": "耗体力探索"}
				continue
			"purify":
				if tier < 2:
					continue
				amount = mini(30, floori(host.corruption_value))
				cost = 30
			"skill":
				if tier >= 2:
					for sid in SkillDefinition.get_school_skill_pool(host.combat_school):
						if not host.combat_skills.has(sid):
							result[key] = {"skill": sid, "cost": 45, "month": month, "label": "领悟" + str(SkillDefinition.get_skill(sid).name)}
							break
				continue
			"life":
				if tier != 3 or int(host.divine_help.get("years", 0)) >= 3:
					continue
				amount = 360
				unit = "天"
				cost = 60
		if amount > 0:
			result[key] = {"amount": amount, "cost": cost, "month": month, "label": "%s +%d%s" % [TRAINING[key], amount, unit]}
	return result

func bless_host(world_id: String, host_id: String, key: String) -> Dictionary:
	var v := _validate_host(world_id, host_id)
	if not v.ok:
		return v
	var host: CharacterInstance = v.host
	var option: Dictionary = training_options(v.world, host).get(key, {})
	if option.is_empty() or host.in_battle or host.ascended or host.demon_fallen or v.world.world_flags.has("danger"):
		return {"ok": false, "reason": "本月无法进行这项培养。"}
	if not game_state.spend_faith(option.cost):
		return {"ok": false, "reason": "信仰不足。"}
	host.divine_help.month = option.month
	match key:
		"spar":
			var source := {"type": "spar", "encounter": "training", "label": "同地切磋"}
			var battle: Dictionary = get_node("../CombatManager").start_battle(v.world, [host_id], [option.target], {"source": source})
			option.label = "切磋取胜" if battle.get("winner_id") == host_id else "切磋未胜"
			option.label += "，健康余 %d" % host.health
		"explore":
			var herbs := host.get_item_count("spirit_herb")
			var stones := host.get_item_count("spirit_stone")
			var hp := host.health
			get_node("../WorldSimulation").perform_host_action(v.world, host, "explore")
			var gain := "有所感悟" if herbs == host.get_item_count("spirit_herb") else "灵草 +1"
			if stones < host.get_item_count("spirit_stone"):
				gain = "灵石 +1"
			option.label = "探索所得%s，健康 %d → %d" % [gain, hp, host.health]
		"purify":
			CharacterCorruption.purify(v.world, host, option.amount)
		"skill":
			host.combat_skills.append(option.skill)
		"heal":
			host.health += option.amount
		"life":
			host.lifespan += option.amount
			host.divine_help.years = int(host.divine_help.get("years", 0)) + 1
		"cultivate":
			get_node("../WorldSimulation").apply_cultivation(v.world, host, option.amount, "系统点拨")
			option.label += "，现为%s，修为 %d" % [v.template.get_realm_name(host.realm), host.cultivation_progress]
		_:
			host.divine_help[key] = int(host.divine_help.get(key, 0)) + (int(option.amount / 10) if key == "health" else int(option.amount))
	var line := "%s 经你点拨，%s。消耗 %d 信仰。" % [host.name, option.label, option.cost]
	_append_comm(v.world, "system", line, "training", {"host_id": host_id})
	return {"ok": true, "text": line}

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
	return _post_request(world, host, template, request_text, request_type)

# 世界主动来信不要求玩家正观察该界。回复仍须进入该界并验证绑定。
func check_host_needs(world: WorldInstance) -> void:
	var host := world.focus_host()
	if host == null or not host.alive or host.ascended or host.demon_fallen:
		return
	var age := int(world.world_time) - int(host.system_bind_day)
	var day := int(world.world_time)
	var last := -100
	var seen := {}
	var busy := false
	for req in world.host_requests:
		if not req is Dictionary or req.get("host_id") != host.character_id or not req.has("item_id"):
			continue
		last = maxi(last, int(req.day))
		if req.request_type != "breakthrough" or int(req.get("realm", -1)) == host.realm:
			seen[req.request_type] = true
		if req.status == "open":
			if day - int(req.day) >= 24:
				req.status = "expired"
			else:
				busy = true
		elif req.has("resolved_day") and not req.has("outcome") and day >= int(req.resolved_day) + 4:
			req.outcome = "%s · 四日后，健康 %d → %d，境界 %s，修为 %d。" % [host.name, int(req.get("health_before", host.health)), host.health, world_manager.get_world_definition(world).get_realm_name(host.realm), host.cultivation_progress]
			req.outcome_day = day
			_append_comm(world, "host", req.outcome, "request_outcome", {"host_id": host.character_id})
	if busy or day - last < 12:
		return
	var template: WorldDefinition = world_manager.get_world_definition(world)
	if template == null:
		return
	var rival_id := ""
	if host.faction_id != "" and not seen.has("rival"):
		for id in host.relations:
			var peer := world.get_character(str(id))
			if peer != null and peer.alive and peer.faction_id == host.faction_id and int(host.relations[id].get("affection", 0)) <= -40:
				rival_id = peer.character_id
				break
	var kind := "supplies"
	var item := "cultivation_pill"
	var text := "前辈，我想再进一步，能否赐我一枚聚气丹？"
	if host.health < 45:
		kind = "injury"
		item = "healing_pill"
		text = "前辈，我伤势未愈，能否赐药疗伤？"
	elif rival_id != "":
		kind = "rival"
		text = "我与同门积怨已深。请赐丹助我练功自保，还是先放下成见？"
	elif not seen.has("supplies") and age >= 12:
		pass
	elif not host.ascension_eligible and not seen.has("breakthrough") and host.cultivation_progress >= template.get_realm_required_progress(host.realm) * 0.75 and not template.is_last_realm(host.realm):
		kind = "breakthrough"
		text = "修为将满，我想借丹力冲关。前辈，可要先稳住根基？"
	elif age >= 32 and not seen.has("journey"):
		kind = "journey"
		item = "spirit_herb"
		text = "当地或有机缘。是趁现在耗些体力去探索，还是先备些灵草？"
	elif age >= 50 and not seen.has("doubt") and host.system_trust < LOW_TRUST_THRESHOLD:
		kind = "doubt"
		text = "前辈，您真愿助我修行？我想再求一枚聚气丹。"
	else:
		return
	var gift := get_gift_item_def(item)
	if gift.is_empty() or template == null or template.get_resource_definition(item).is_empty():
		return
	var posted := _post_request(world, host, template, text, kind, item)
	if kind == "breakthrough":
		posted.request.realm = host.realm
	if kind == "rival":
		posted.request.rival_id = rival_id

func encourage_exploration(world_id: String, request_id: String) -> Dictionary:
	for req in get_host_requests(world_id, true):
		if req.get("request_id") != request_id or req.get("request_type") != "journey":
			continue
		var valid := _validate_host(world_id, req.host_id)
		if not valid.ok:
			return valid
		var world: WorldInstance = valid.world
		var host: CharacterInstance = valid.host
		var before := host.health
		var reply := "我还没准备好，暂且留在此地。"
		req.status = "refused"
		if host.system_trust >= LOW_TRUST_THRESHOLD or host.personality in ["好奇", "勇敢", "好胜"]:
			if not get_node("../WorldSimulation").perform_host_action(world, host, "explore"):
				req.status = "open"
				return {"ok": false, "reason": "宿主暂时无法出行。"}
			req.status = "explored"
			reply = "已探索%s，健康 %d → %d。收获已记入人生时间线。" % [world.get_region_name(host.location_id), before, host.health]
		req.resolved_day = world.world_time
		req.health_before = before
		req.response = reply
		host.add_memory(world.world_time, "host_request", reply, 30, "")
		_append_comm(world, "host", reply, "request_response", {"host_id": host.character_id, "request_id": request_id})
		return {"ok": true, "reply": reply}
	return {"ok": false, "reason": "请求已失效。"}

func advise_request(world_id: String, request_id: String) -> Dictionary:
	for req in get_host_requests(world_id, true):
		if req.request_id != request_id or not req.has("item_id"):
			continue
		var advice := "rest" if req.request_type in ["injury", "breakthrough"] else "cultivate"
		var target_world: WorldInstance = world_manager.get_connected_world(world_id)
		var actor := target_world.get_character(req.host_id)
		if req.request_type == "rival":
			var peer := target_world.get_character(str(req.get("rival_id", "")))
			if actor == null or peer == null or not peer.alive or peer.faction_id != actor.faction_id:
				return {"ok": false, "reason": "同门已离去。"}
		var result := give_advice(world_id, req.host_id, advice)
		if result.ok:
			var world: WorldInstance = world_manager.get_connected_world(world_id)
			if req.request_type == "rival":
				RelationshipManager.apply_directed_delta(world, actor.character_id, req.rival_id, {"affection": 8, "hostility": -5})
				result.reply = "恩怨稍缓，先专心修行。"
			actor.add_memory(world.world_time, "host_request", req.text + str(result.reply), 30, "")
			req.status = "advised"
			req.resolved_day = world.world_time
			req.response = result.reply
			req.health_before = world.get_character(req.host_id).health
		return result
	return {"ok": false, "reason": "请求已失效。"}


func _post_request(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, request_text: String, request_type: String, item: String = "") -> Dictionary:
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
	if item != "":
		req["item_id"] = item
		req["urgent"] = host.health <= 20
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
			var item := str(raw.get("item_id", ""))
			if item != "":
				var hid := str(raw.get("host_id", ""))
				var valid := _validate_host(world_id, hid)
				if not valid.ok:
					return valid
				raw["health_before"] = valid.host.health
				if accept:
					var gift := get_gift_item_def(item)
					var buildings := get_node("../BuildingManager")
					if buildings.get_instance_by_building_id("faith_furnace") == null and game_state.faith - int(gift.get("faith_cost", 0)) < buildings.get_definition("faith_furnace").base_cost:
						return {"ok": false, "reason": "先留出 30 信仰建造熔炉，或给宿主建议。"}
					raw["status"] = "sending"
					var result := gift_item(world_id, hid, item)
					if not result.ok:
						raw["status"] = "open"
						return result
					response_text = "已赐%s，消耗 %d 信仰。由你择机使用。" % [gift.name, result.faith_cost]
				else:
					response_text = "这一次，由你自己决定。"
			raw["status"] = "accepted" if accept else "declined"
			raw["response"] = response_text
			raw["resolved_day"] = int(world.world_time)
			var host: CharacterInstance = world.get_character(str(raw.get("host_id", "")))
			if host != null and host.alive:
				host.system_trust = clampi(int(host.system_trust) + (2 if accept else -1), 0, 100)
				if item != "":
					host.add_memory(int(world.world_time), "host_request", str(raw.text) + response_text, 30, "")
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
