extends SceneTree
## 真实本地 AI 服务联调脚本（可选，手动运行）：
##   1) python ai_service/server_stdlib.py --port 8792 --provider mock
##   2) Godot ... --headless --path <game> --script res://tests/ai_integration_runner.gd --fixed-fps 60 --quit-after 3000
## 验证 Godot 异步 HTTPRequest 客户端与本机 Python 服务的真实通信（health/dialogue/decision/narrative/summary）。

var _received: Array = []
var _failed: Array = []
var _client: Node

func _initialize() -> void:
	_client = load("res://scripts/world/ai_service_client.gd").new()
	root.add_child(_client)
	await process_frame
	_client.ai_request_completed.connect(func(rid, resp, meta): _received.append({"rid": rid, "resp": resp, "meta": meta}))
	_client.ai_request_failed.connect(func(rid, reason, meta): _failed.append({"rid": rid, "reason": reason, "meta": meta}))
	_client.apply_settings({
		"enabled": true, "provider": "mock", "base_url": "http://127.0.0.1:8792",
		"timeout_sec": 300.0, "max_concurrent_requests": 2, "max_retries": 1,
		"budget_limit": 20, "narrative_min_importance": 999, "allow_in_observation": true,
	})
	_client.debug_handler = Callable()
	var health: Dictionary = await _client.check_health()
	print("[AI-INT] health=", JSON.stringify(health))
	var ok_all: bool = bool(health.get("ok", false))
	_client._enqueue("/dialogue", {"request_id": "", "world_id": "w_int", "character_id": "c1", "message": "你好，系统", "personality": "温和引导型", "trust": 50}, {"kind": "dialogue"})
	_client._enqueue("/decision", {
		"request_id": "", "world_id": "w_int", "character_id": "c1", "decision_id": "dec_int_1",
		"state_revision": 1, "personality": "温和引导型", "goals": {"long_term": ["守护同门"]},
		"relevant_memories": [], "relationships": [],
		"legal_actions": [{"action_id": "save_person", "label": "救人"}, {"action_id": "leave", "label": "离开"}],
	}, {"kind": "decision", "world_id": "w_int", "decision_id": "dec_int_1"})
	_client._enqueue("/narrative", {"request_id": "", "world_id": "w_int", "event_type": "realm_breakthrough", "fallback_text": "突破至练气。"}, {"kind": "narrative"})
	_client._enqueue("/memory/summarize", {"request_id": "", "world_id": "w_int", "character_id": "c1", "character_name": "测试宿主", "memories": [{"text": "与系统绑定"}]}, {"kind": "memory_summarize", "character_id": "c1"})
	_client._enqueue("/flavor", {"request_id": "", "world_id": "w_int", "mode": "region", "subject": {"region_id": "r1", "name": "后山"}}, {"kind": "flavor_region", "world_id": "w_int", "region_id": "r1"})
	_client._enqueue("/scribe", {"request_id": "", "world_id": "w_int", "world_name": "青云界", "hosts": [{"姓名": "测试宿主"}], "recent_events": [], "regions": ["后山"]}, {"kind": "scribe", "world_id": "w_int"})
	var guard: int = 0
	while _received.size() + _failed.size() < 6 and guard < 600:
		await process_frame
		OS.delay_msec(10)
		guard += 1
	print("[AI-INT] received=", _received.size(), " failed=", _failed.size(), " calls=", _client.get_status().get("stats", {}).get("calls", 0))
	for r in _received:
		print("[AI-INT] OK ", r["meta"].get("kind", ""), " ", JSON.stringify(r["resp"]))
	for f in _failed:
		print("[AI-INT] FAIL ", JSON.stringify(f))
	ok_all = ok_all and _received.size() == 6 and _failed.size() == 0
	var decision_ok: bool = false
	var flavor_ok: bool = false
	var scribe_ok: bool = false
	for r in _received:
		var kind := str(r["meta"].get("kind", ""))
		if kind == "decision":
			var aid := str(r["resp"].get("action_id", ""))
			decision_ok = aid == "save_person" or aid == "leave"
		elif kind == "flavor_region":
			flavor_ok = str(r["resp"].get("text", "")) != ""
		elif kind == "scribe":
			scribe_ok = str(r["resp"].get("summary", "")) != "" and typeof(r["resp"].get("seeds", null)) == TYPE_ARRAY
	var passed: bool = ok_all and decision_ok and flavor_ok and scribe_ok
	print("[AI-INT] RESULT=", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)
