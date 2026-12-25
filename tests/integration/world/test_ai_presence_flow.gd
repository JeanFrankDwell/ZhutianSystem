extends "res://tests/fixtures/bound_host.gd"

const AIPresence := preload("res://scripts/world/ai_presence.gd")

var ai: Node
var _dialogue_payloads: Array = []
var _intent_chosen_target: String = ""

func before_each() -> void:
	await super.before_each()
	ai = main.get_node("AIServiceClient")
	ai.debug_handler = Callable(self, "_transport")
	ai.apply_settings({
		"enabled": true, "provider": "mock", "base_url": "http://127.0.0.1:8799", "timeout_sec": 1.0,
		"max_concurrent_requests": 2, "max_queue_size": 32, "max_retries": 0, "budget_limit": 0,
		"allow_in_observation": true, "narrative_min_importance": 99999, "show_ai_source": false,
	})
	ai.reset_runtime_state()
	_dialogue_payloads = []
	_intent_chosen_target = ""

func _first_legal(payload: Dictionary) -> String:
	for entry in payload.get("legal_actions", []):
		if typeof(entry) == TYPE_DICTIONARY:
			return str(entry.get("action_id", ""))
	return ""

func _transport(job: Dictionary) -> Dictionary:
	var endpoint := str(job.get("endpoint", ""))
	var payload: Dictionary = job.get("payload", {})
	if endpoint == "/decision":
		if str(payload.get("decision_id", "")).begins_with("intent_"):
			var target := ""
			for entry in payload.get("targets", []):
				if typeof(entry) == TYPE_DICTIONARY and str(entry.get("kind", "")) == "region":
					target = str(entry.get("target_id", ""))
					break
			_intent_chosen_target = target
			return {"ok": true, "code": 200, "body": {"decision_id": str(payload.get("decision_id", "")), "action_id": "seek_herb", "target_id": target, "goal": "想去山野寻一味灵草", "reason": "想把这份心意落到实处", "dialogue": "我这就动身。"}}
		return {"ok": true, "code": 200, "body": {"decision_id": str(payload.get("decision_id", "")), "action_id": _first_legal(payload), "reason": "debug", "dialogue": "debug"}}
	if endpoint == "/dialogue":
		_dialogue_payloads.append(payload.duplicate(true))
		var order := "pause_pursuit" if str(payload.get("message", "")).contains("先别去") else "none"
		return {"ok": true, "code": 200, "body": {"reply": "【DEBUG对话】" + str(payload.get("message", "")), "order": order}}
	if endpoint == "/flavor":
		var mode := str(payload.get("mode", "region"))
		return {"ok": true, "code": 200, "body": {"text": "【DEBUG风闻】" + ("此地对头人总在夜里磨刀。" if mode == "relationship" else "山雨初歇，栈道上有人说见过白鹿。")}}
	if endpoint == "/scribe":
		return {"ok": true, "code": 200, "body": {"summary": "【DEBUG书记官】近日山门无事，暗流潜行。", "seeds": [{"kind": "insight", "title": "夜雨听松", "text": "夜雨打在松针上，他忽然想通了一层心法。", "effect": {"cultivation": 6}}]}}
	if endpoint == "/memory/summarize":
		var text := "【DEBUG自述】这些年我一路走到今天，仍记得最初想守护的人。" if str(payload.get("mode", "")) == "autobiography" else "【DEBUG摘要】" + str(payload.get("character_name", ""))
		return {"ok": true, "code": 200, "body": {"summary": text}}
	if endpoint == "/narrative":
		return {"ok": true, "code": 200, "body": {"text": "【DEBUG叙事】" + str(payload.get("event_type", ""))}}
	return {"ok": false, "error": "unknown_endpoint", "retryable": false}

func _await_idle(max_frames: int = 60) -> void:
	for i in range(max_frames):
		await tree.process_frame
		var st: Dictionary = ai.get_status()
		if int(st.get("queue_size", 0)) == 0 and int(st.get("inflight", 0)) == 0:
			await tree.process_frame
			await tree.process_frame
			return

func test_ai_intent_moves_host_and_resolves_with_bounded_effect() -> void:
	world.world_flags["intent_next_day_" + host.character_id] = 1
	var before_herb: int = host.get_item_count("spirit_herb")
	simulation.advance_world_days(WORLD_ID, 1)
	await _await_idle()
	var intent_raw = world.world_flags.get("intent_" + host.character_id, null)
	assert_true(typeof(intent_raw) == TYPE_DICTIONARY, "AI 意图写入 world_flags")
	if typeof(intent_raw) != TYPE_DICTIONARY:
		return
	assert_eq(str(intent_raw.get("action", "")), "seek_herb")
	assert_true(str(intent_raw.get("target_region", "")) != "", "意图带可达目标区域")
	if _intent_chosen_target != "":
		assert_eq(str(intent_raw.get("target_id", "")), _intent_chosen_target, "AI 选中的 target_id 被规则层采用")
	var thought := AIPresence.get_thought(world, host.character_id)
	assert_true(bool(thought.get("visible", false)), "意图同时沉淀为此刻所想")
	assert_true(str(thought.get("text", "")).contains("寻一味灵草"))
	world.world_flags["intent_next_day_" + host.character_id] = 99999
	var resolved := false
	for i in range(20):
		simulation.advance_world_days(WORLD_ID, 1)
		await _await_idle()
		if not world.world_flags.has("intent_" + host.character_id):
			resolved = true
			break
	assert_true(resolved, "意图在规则层执行完毕")
	assert_true(host.get_item_count("spirit_herb") >= before_herb + 1, "寻草意图的规则结算：灵草 +1")
	var found := false
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("state_changes", {}).get("ai_intent", "")) == "seek_herb":
			found = true
			assert_true(str(ev.get("narrative_text", "")).contains("寻一味灵草"), "事件文本记下 AI 心愿")
			break
	assert_true(found, "意图结算写入世界事件")

func test_dialogue_memory_history_order_and_pause_confirmation() -> void:
	var before_mem: int = host.memories.size()
	var talk1: Dictionary = intervention.talk_to_host(WORLD_ID, host.character_id, "今日修行如何？")
	assert_true(bool(talk1.get("ok", false)))
	await _await_idle()
	var found_memory := false
	for m in host.memories:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("event_type", "")) == "system_dialogue":
			found_memory = true
	assert_true(found_memory, "对话沉淀为宿主近期记忆")
	assert_true(host.memories.size() >= before_mem, "不删除既有记忆")
	var talk2: Dictionary = intervention.talk_to_host(WORLD_ID, host.character_id, "先别去冒险了")
	assert_true(bool(talk2.get("ok", false)))
	await _await_idle()
	assert_true(_dialogue_payloads.size() >= 2, "第二次对话同样发出 AI 请求")
	if _dialogue_payloads.size() >= 2:
		var history = _dialogue_payloads[1].get("history", [])
		assert_true(typeof(history) == TYPE_ARRAY and not (history as Array).is_empty(), "多轮对话携带历史")
	var pending := AIPresence.get_pending_order(world, host.character_id)
	assert_eq(str(pending.get("order", "")), "pause_pursuit", "AI 从发言里读出意旨，等待确认")
	assert_false(AIPresence.is_pause_pursuit(world, host.character_id), "未确认前不改变行为")
	var confirm: Dictionary = intervention.confirm_order(WORLD_ID, host.character_id, true)
	assert_true(bool(confirm.get("ok", false)) and bool(confirm.get("accepted", false)))
	assert_true(AIPresence.is_pause_pursuit(world, host.character_id), "确认后进入暂缓远行")
	assert_true(AIPresence.get_pending_order(world, host.character_id).is_empty())
	world.world_flags["intent_" + host.character_id] = {"action": "seek_herb", "target_region": "", "target_id": "", "target_kind": "region", "goal": "测试意图", "reason": "", "day": int(world.world_time)}
	simulation.advance_world_days(WORLD_ID, 1)
	await _await_idle()
	assert_true(world.world_flags.has("intent_" + host.character_id), "暂缓期内不推进意图")
	# 婉拒分支：同样不改变行为
	world.world_flags.erase("intent_" + host.character_id)
	world.world_flags.erase("pause_pursuit_" + host.character_id)
	intervention.talk_to_host(WORLD_ID, host.character_id, "先别去冒险")
	await _await_idle()
	var decline: Dictionary = intervention.confirm_order(WORLD_ID, host.character_id, false)
	assert_true(bool(decline.get("ok", false)) and not bool(decline.get("accepted", true)), "婉拒返回未采纳")
	assert_false(AIPresence.is_pause_pursuit(world, host.character_id), "婉拒不改变行为")
	assert_true(AIPresence.get_pending_order(world, host.character_id).is_empty())

func test_flavor_autobiography_and_scribe_land_in_world_flags() -> void:
	simulation.advance_world_days(WORLD_ID, 1)
	await _await_idle()
	var auto := AIPresence.get_autobiography(world, host.character_id)
	assert_true(bool(auto.get("visible", false)), "首次调度自动请求年记自述")
	assert_true(str(auto.get("text", "")).contains("【DEBUG自述】"))
	simulation.advance_world_days(WORLD_ID, 4)
	await _await_idle()
	var rumor := AIPresence.get_region_rumor(world, host.location_id)
	assert_true(bool(rumor.get("visible", false)), "第 5 天补齐地区风闻")
	assert_true(str(rumor.get("text", "")).contains("【DEBUG风闻】"))
	world.world_flags["intent_next_day_" + host.character_id] = 99999
	simulation.advance_world_days(WORLD_ID, 5)
	await _await_idle()
	var scribe := AIPresence.get_scribe_summary(world)
	assert_true(bool(scribe.get("visible", false)), "第 10 天写入世界书记官近况")
	var seeds_raw = world.world_flags.get("scribe_seeds", [])
	assert_true(typeof(seeds_raw) == TYPE_ARRAY and not (seeds_raw as Array).is_empty(), "书记官预生成事件种子")
	world.world_flags["intent_next_day_" + host.character_id] = 99999
	var events_before: int = world.event_history.size()
	simulation.advance_world_days(WORLD_ID, 2)
	await _await_idle()
	var found_seed := false
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and bool(ev.get("state_changes", {}).get("ai_seed", false)):
			found_seed = true
			assert_eq(str(ev.get("state_changes", {}).get("seed_title", "")), "夜雨听松")
			break
	assert_true(found_seed, "事件种子由规则落地并写入事件")
	assert_true(world.event_history.size() > events_before)