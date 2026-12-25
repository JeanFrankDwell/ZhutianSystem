extends "res://tests/helpers/test_case.gd"

const Direct := preload("res://scripts/world/openai_direct.gd")

func test_dialogue_history_turns_into_multi_turn_messages() -> void:
	var job := {"endpoint": "/dialogue", "payload": {
		"request_id": "ai_00001", "world_id": "w", "character_id": "c",
		"message": "先别去冒险", "history": [
			{"who": "玩家", "text": "近来如何？"}, {"who": "宿主", "text": "尚可，正在闭关。"},
		],
		"fallback_reply": "系统：我在听",
	}}
	var body: Dictionary = JSON.parse_string(Direct.request_body(job, "test-model"))
	assert_eq(int(body.get("max_tokens", 0)), 500, "对话属于轻量档并给思考模型留余量")
	var messages: Array = body.get("messages", [])
	assert_eq(messages.size(), 4, "system + 2 条历史 + 当前 user")
	assert_eq(str(messages[1].get("role", "")), "user")
	assert_eq(str(messages[1].get("content", "")), "近来如何？")
	assert_eq(str(messages[2].get("role", "")), "assistant")
	assert_eq(str(messages[2].get("content", "")), "尚可，正在闭关。")
	assert_true(str(messages[0].get("content", "")).contains("order"), "提示词要求返回可执行意旨")
	assert_true(str(messages[3].get("content", "")).contains("先别去冒险"), "当前发言在最后的 user 消息里")
	assert_false(str(messages[3].get("content", "")).contains("history"), "历史不重复塞进 user JSON")

func test_single_model_uses_two_budget_tiers() -> void:
	assert_eq(Direct.max_tokens_for("/flavor", {}), 400)
	assert_eq(Direct.max_tokens_for("/decision", {}), 700)
	assert_eq(Direct.max_tokens_for("/dialogue", {}), 500)
	assert_eq(Direct.max_tokens_for("/narrative", {}), 900)
	assert_eq(Direct.max_tokens_for("/scribe", {}), 1200)
	assert_eq(Direct.max_tokens_for("/memory/summarize", {}), 600)
	assert_eq(Direct.max_tokens_for("/memory/summarize", {"mode": "autobiography"}), 900)
	assert_true(Direct.max_tokens_for("/scribe", {}) > Direct.max_tokens_for("/decision", {}), "里程碑请求给足输出预算")

func test_prompts_switch_by_mode() -> void:
	assert_true(Direct.prompt_for("/memory/summarize", {"mode": "autobiography"}).contains("第一人称"))
	assert_true(Direct.prompt_for("/memory/summarize", {}).contains("概括"))
	assert_true(Direct.prompt_for("/flavor", {"mode": "region"}).contains("风闻"))
	assert_true(Direct.prompt_for("/flavor", {"mode": "relationship"}).contains("评语"))
	assert_true(Direct.prompt_for("/scribe", {}).contains("seeds"))

func test_response_data_accepts_intent_extras_and_new_endpoints() -> void:
	var decision_job := {"endpoint": "/decision", "payload": {"decision_id": "intent_5", "legal_actions": [{"action_id": "seek_herb"}]}}
	var envelope := {"choices": [{"message": {"content": "{\"action_id\":\"seek_herb\",\"target_id\":\"region_b\",\"goal\":\"去寻灵草\",\"reason\":\"为师父\",\"dialogue\":\"我去了\"}"}}]}
	var d: Dictionary = Direct.response_data(decision_job, envelope)
	assert_eq(str(d.get("action_id", "")), "seek_herb")
	assert_eq(str(d.get("target_id", "")), "region_b")
	assert_eq(str(d.get("goal", "")), "去寻灵草")
	var bad := {"choices": [{"message": {"content": "{\"action_id\":\"fly\",\"reason\":\"x\"}"}}]}
	assert_true(Direct.response_data(decision_job, bad).is_empty(), "非法 action_id 丢弃")
	var flavor := Direct.response_data({"endpoint": "/flavor", "payload": {}}, {"choices": [{"message": {"content": "{\"text\":\"山雨欲来\"}"}}]})
	assert_eq(str(flavor.get("text", "")), "山雨欲来")
	var scribe := Direct.response_data({"endpoint": "/scribe", "payload": {}}, {"choices": [{"message": {"content": "{\"summary\":\"近况\",\"seeds\":[{\"title\":\"t\"}]}"}}]})
	assert_eq(str(scribe.get("summary", "")), "近况")
	assert_eq((scribe.get("seeds", []) as Array).size(), 1)

func test_plain_text_fallback_keeps_real_models_usable() -> void:
	var env := {"choices": [{"message": {"content": "好，那就先缓一缓，养好精神再出发。"}}]}
	var d: Dictionary = Direct.response_data({"endpoint": "/dialogue", "payload": {"message": "先休整"}}, env)
	assert_eq(str(d.get("reply", "")), "好，那就先缓一缓，养好精神再出发。", "纯文本回复也能被接受")
	var n: Dictionary = Direct.response_data({"endpoint": "/narrative", "payload": {}}, {"choices": [{"message": {"content": "山雾散开，他睁开了眼。"}}]})
	assert_eq(str(n.get("text", "")), "山雾散开，他睁开了眼。")
	var f: Dictionary = Direct.response_data({"endpoint": "/flavor", "payload": {}}, {"choices": [{"message": {"content": "后山晨雾未散，药香随风。"}}]})
	assert_eq(str(f.get("text", "")), "后山晨雾未散，药香随风。")
	var truncated: Dictionary = Direct.response_data({"endpoint": "/decision", "payload": {"decision_id": "intent_1", "legal_actions": [{"action_id": "rest"}]}}, {"choices": [{"message": {"content": "{\"action_id\":\"rest\",\"reason\":\"被截断"}}]})
	assert_true(truncated.is_empty(), "决策 JSON 截断时必须丢弃并回退规则")
