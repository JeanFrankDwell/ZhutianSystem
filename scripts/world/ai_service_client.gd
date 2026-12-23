extends Node
## AIServiceClient：可选外部 AI 服务的异步非阻塞 HTTP 客户端（MVP 0.5 M5.5）。
## - 默认关闭/规则模式；可配置 provider/base_url/model/timeout/并发/队列/重试/预算。
## - 使用 HTTPRequest 异步请求，不阻塞主线程；最多 N 并发，队列有上限。
## - 仅用于重大决策、玩家主动对话、重大事件叙事、周期人生摘要；普通行动不调用。
## - 观察型世界默认只用规则；仅干预型世界可能使用 AI（可配置 allow_in_observation）。
## - 所有响应仅作为建议/文本；校验/执行由 DecisionManager 等完成，AI 不直接改存档。
## - API 密钥绝不写入配置、日志、存档或网络响应；密钥只属于本地 Python 服务的环境变量。
## - debug_handler 仅供自动化测试模拟超时/坏 JSON/宕机等传输结果。

signal ai_request_completed(request_id: String, response: Dictionary, meta: Dictionary)
signal ai_request_failed(request_id: String, reason: String, meta: Dictionary)
signal health_checked(ok: bool, info: Dictionary)
signal status_changed()

const CONFIG_PATH := "res://data/ai_service.json"
const USER_SETTINGS_PATH := "user://ai_settings.json"
const ENDPOINT_DECISION := "/decision"
const ENDPOINT_DIALOGUE := "/dialogue"
const ENDPOINT_NARRATIVE := "/narrative"
const ENDPOINT_SUMMARIZE := "/memory/summarize"

var _cfg: Dictionary = {}
var _queue: Array = []
var _inflight: Dictionary = {}  # slot -> job
var _http_pool: Array = []
var _next_seq: int = 1
var _stats: Dictionary = {}

# 测试钩子：Callable(job:Dictionary) -> Dictionary{ok:bool, code:int, body:String|Dictionary, error:String, retryable:bool}
var debug_handler: Callable = Callable()

func _ready() -> void:
	_load_config()
	_build_pool()
	reset_stats()

func _load_config() -> void:
	_cfg = {
		"enabled": false,
		"provider": "rule",
		"base_url": "http://127.0.0.1:8765",
		"model": "",
		"timeout_sec": 4.0,
		"max_concurrent_requests": 2,
		"max_queue_size": 32,
		"max_context_tokens": 1200,
		"max_retries": 1,
		"budget_limit": 60,
		"narrative_min_importance": 70,
		"allow_in_observation": false,
		"decision_kinds": ["master_injured", "last_ferry"],
	}
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			for k in parsed:
				if k == "note":
					continue
				_cfg[str(k)] = parsed[k]
	if FileAccess.file_exists(USER_SETTINGS_PATH):
		var user = JSON.parse_string(FileAccess.get_file_as_string(USER_SETTINGS_PATH))
		if typeof(user) == TYPE_DICTIONARY:
			for k in ["enabled", "provider", "base_url", "model", "timeout_sec", "max_concurrent_requests", "max_retries", "budget_limit"]:
				if user.has(k):
					_cfg[k] = user[k]

func get_config() -> Dictionary:
	return _cfg.duplicate(true)

func _build_pool() -> void:
	for h in _http_pool:
		if is_instance_valid(h):
			h.queue_free()
	_http_pool.clear()
	_inflight.clear()
	var n: int = clampi(int(_cfg.get("max_concurrent_requests", 2)), 1, 4)
	_cfg["max_concurrent_requests"] = n
	for i in range(n):
		var req := HTTPRequest.new()
		req.name = "AIHttp_%d" % i
		add_child(req)
		req.request_completed.connect(_on_http_completed.bind(i))
		_http_pool.append(req)

func reset_stats() -> void:
	_stats = {
		"total_requests": 0,
		"calls": 0,
		"succeeded": 0,
		"failed": 0,
		"timeouts": 0,
		"bad_responses": 0,
		"retries": 0,
		"rejected": 0,
		"fallbacks": 0,
		"canceled": 0,
		"last_error": "",
		"last_provider": "",
		"budget_used": 0,
	}

## 清空队列与在途请求（新游戏/读档时调用；读档后不自动重放旧 AI 请求）。
func reset_runtime_state() -> void:
	for slot in _inflight.keys():
		var job: Dictionary = _inflight[slot]
		var h = _http_pool[int(slot)] if int(slot) < _http_pool.size() else null
		if h != null and is_instance_valid(h):
			h.cancel_request()
		_stats["canceled"] = int(_stats.get("canceled", 0)) + 1
	_inflight.clear()
	_queue.clear()
	_next_seq = 1
	reset_stats()
	status_changed.emit()

func is_ai_active() -> bool:
	return bool(_cfg.get("enabled", false)) and str(_cfg.get("provider", "rule")).to_lower() != "rule"

func is_enabled() -> bool:
	return bool(_cfg.get("enabled", false))

func set_enabled(value: bool) -> void:
	_cfg["enabled"] = value
	status_changed.emit()

func apply_settings(overrides: Dictionary) -> void:
	for k in ["enabled", "provider", "base_url", "model", "timeout_sec", "max_concurrent_requests", "max_retries", "budget_limit", "allow_in_observation", "narrative_min_importance"]:
		if overrides.has(k):
			_cfg[k] = overrides[k]
	if overrides.has("provider"):
		_cfg["provider"] = str(_cfg["provider"])
	_build_pool()
	status_changed.emit()

## 仅保存非敏感设置到 user://；密钥字段一律不读取、不保存。
func save_local_settings() -> void:
	var safe: Dictionary = {}
	for k in ["enabled", "provider", "base_url", "model", "timeout_sec", "max_concurrent_requests", "max_retries", "budget_limit"]:
		safe[k] = _cfg.get(k)
	var f := FileAccess.open(USER_SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(safe, "  "))
		f.close()

func get_status() -> Dictionary:
	var provider := str(_cfg.get("provider", "rule"))
	return {
		"enabled": is_enabled(),
		"active": is_ai_active(),
		"provider": provider,
		"base_url": str(_cfg.get("base_url", "")),
		"model": str(_cfg.get("model", "")),
		"timeout_sec": float(_cfg.get("timeout_sec", 4.0)),
		"max_concurrent_requests": int(_cfg.get("max_concurrent_requests", 2)),
		"max_queue_size": int(_cfg.get("max_queue_size", 32)),
		"max_retries": int(_cfg.get("max_retries", 1)),
		"budget_limit": int(_cfg.get("budget_limit", 60)),
		"budget_used": int(_stats.get("budget_used", 0)),
		"queue_size": _queue.size(),
		"inflight": _inflight.size(),
		"stats": _stats.duplicate(true),
	}

# ---------------------------------------------------------------------------
# 调用资格：频率控制（哪些场景允许 AI）
# ---------------------------------------------------------------------------

func _world_allows_ai(world: WorldInstance) -> bool:
	if world == null or not world.is_connected_world():
		return false
	if world.interaction_mode == WorldInstance.INTERACTION_INTERACTIVE:
		return true
	return bool(_cfg.get("allow_in_observation", false))

## 该世界当前是否允许使用 AI（干预型世界；观察型默认仅规则）。
func can_use_ai_in_world(world: WorldInstance) -> bool:
	return is_ai_active() and _world_allows_ai(world)

## 重大事件叙事是否允许调用 AI（仅高重要度事件；普通行动/普通事件不调用）。
func should_use_ai_for_event(world: WorldInstance, _event_type: String, importance: int) -> bool:
	if not is_ai_active() or not _world_allows_ai(world):
		return false
	if importance < int(_cfg.get("narrative_min_importance", 70)):
		return false
	if _queue.size() + _inflight.size() >= int(_cfg.get("max_queue_size", 32)):
		return false
	var budget_limit: int = int(_cfg.get("budget_limit", 60))
	if budget_limit > 0 and int(_stats.get("budget_used", 0)) >= budget_limit:
		return false
	return true

func should_use_ai_for_decision(world: WorldInstance, decision: Dictionary) -> bool:
	if not is_ai_active() or not _world_allows_ai(world):
		return false
	var kind := str(decision.get("kind", ""))
	var kinds = _cfg.get("decision_kinds", [])
	if typeof(kinds) == TYPE_ARRAY and not kinds.has(kind):
		return false
	if _queue.size() + _inflight.size() >= int(_cfg.get("max_queue_size", 32)):
		return false
	if int(_cfg.get("budget_limit", 60)) > 0 and int(_stats.get("budget_used", 0)) >= int(_cfg.get("budget_limit", 60)):
		return false
	return true

# ---------------------------------------------------------------------------
# 高层请求
# ---------------------------------------------------------------------------

func _serialize_relationships(world: WorldInstance, character: CharacterInstance) -> Array:
	var out: Array = []
	for tid_raw in character.relations.keys():
		var tid := str(tid_raw)
		var rec = character.relations[tid]
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var other: CharacterInstance = world.get_character(tid)
		out.append({
			"target_id": tid,
			"target_name": other.name if other != null else "",
			"tags": (rec.get("relationship_tags", []) as Array).duplicate() if typeof(rec.get("relationship_tags", [])) == TYPE_ARRAY else [],
			"affection": int(rec.get("affection", 0)),
			"trust": int(rec.get("trust", 0)),
			"hostility": int(rec.get("hostility", 0)),
		})
		if out.size() >= 12:
			break
	return out

func _character_goals(character: CharacterInstance) -> Dictionary:
	var out: Dictionary = {"long_term": [], "short_term": [], "personal": []}
	var lt = character.long_term_goals
	if typeof(lt) == TYPE_ARRAY:
		for g in lt:
			if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "")) == "active":
				out["long_term"].append(str(g.get("text", g.get("type", ""))))
	var st = character.short_term_goals
	if typeof(st) == TYPE_ARRAY:
		for g in st:
			if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "")) == "active":
				out["short_term"].append(str(g.get("text", g.get("type", ""))))
	return out

func request_decision(world: WorldInstance, decision: Dictionary, _ctx: Dictionary = {}) -> Dictionary:
	if world == null or decision.is_empty():
		return {"queued": false, "reason": "invalid_request"}
	if not should_use_ai_for_decision(world, decision):
		return {"queued": false, "reason": "ai_not_allowed"}
	var character: CharacterInstance = world.get_character(str(decision.get("character_id", "")))
	if character == null or not character.alive:
		return {"queued": false, "reason": "character_dead"}
	var personality := ""
	var sysm = get_node_or_null("../SystemManager")
	if sysm != null and character.system_id != "":
		var sys: SystemInstance = sysm.get_system(character.system_id)
		if sys != null:
			personality = str(sys.personality)
	if personality == "":
		personality = character.personality
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"character_id": character.character_id,
		"decision_id": str(decision.get("decision_id", "")),
		"state_revision": int(decision.get("state_revision", 0)),
		"personality": {"system": personality, "traits": character.personality_traits.duplicate(true)},
		"goals": _character_goals(character),
		"relevant_memories": MemoryManager.get_context_for_ai(character, world, 8),
		"relationships": _serialize_relationships(world, character),
		"legal_actions": (decision.get("legal_actions", []) as Array).duplicate(true) if typeof(decision.get("legal_actions", [])) == TYPE_ARRAY else [],
	}
	var meta: Dictionary = {"kind": "decision", "world_id": world.world_id, "decision_id": str(decision.get("decision_id", "")), "character_id": character.character_id}
	return _enqueue(ENDPOINT_DECISION, payload, meta)

func request_dialogue(world: WorldInstance, host: CharacterInstance, message: String, fallback_reply: String = "") -> Dictionary:
	if world == null or host == null or not host.alive or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	var personality := ""
	var sysm = get_node_or_null("../SystemManager")
	if sysm != null and host.system_id != "":
		var sys: SystemInstance = sysm.get_system(host.system_id)
		if sys != null:
			personality = str(sys.personality)
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"character_id": host.character_id,
		"message": message,
		"personality": personality,
		"trust": int(host.system_trust),
		"relevant_memories": MemoryManager.get_context_for_ai(host, world, 6),
		"fallback_reply": fallback_reply,
	}
	var meta: Dictionary = {"kind": "dialogue", "world_id": world.world_id, "character_id": host.character_id, "fallback_reply": fallback_reply}
	return _enqueue(ENDPOINT_DIALOGUE, payload, meta)

func request_narrative(world: WorldInstance, event: Dictionary, fallback_text: String = "") -> Dictionary:
	if world == null or event.is_empty() or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"event_type": str(event.get("event_type", "")),
		"fallback_text": fallback_text if fallback_text != "" else str(event.get("narrative_text", "")),
		"facts": {"event_id": str(event.get("event_id", "")), "participants": event.get("participants", []), "location_id": str(event.get("location_id", ""))},
	}
	var meta: Dictionary = {"kind": "narrative", "world_id": world.world_id, "event_id": str(event.get("event_id", "")), "character_id": str((event.get("participants", []) as Array)[0]) if typeof(event.get("participants", [])) == TYPE_ARRAY and (event.get("participants", []) as Array).size() > 0 else ""}
	return _enqueue(ENDPOINT_NARRATIVE, payload, meta)

func request_memory_summary(world: WorldInstance, character: CharacterInstance) -> Dictionary:
	if world == null or character == null or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"character_id": character.character_id,
		"character_name": character.name,
		"memories": MemoryManager.get_context_for_ai(character, world, 12),
	}
	var meta: Dictionary = {"kind": "memory_summarize", "world_id": world.world_id, "character_id": character.character_id}
	return _enqueue(ENDPOINT_SUMMARIZE, payload, meta)

# ---------------------------------------------------------------------------
# 队列、并发池与响应处理
# ---------------------------------------------------------------------------

func _enqueue(endpoint: String, payload: Dictionary, meta: Dictionary) -> Dictionary:
	if not is_ai_active():
		_stats["rejected"] = int(_stats.get("rejected", 0)) + 1
		_stats["fallbacks"] = int(_stats.get("fallbacks", 0)) + 1
		return {"queued": false, "reason": "disabled_or_rule"}
	if _queue.size() + _inflight.size() >= int(_cfg.get("max_queue_size", 32)):
		_stats["rejected"] = int(_stats.get("rejected", 0)) + 1
		_stats["fallbacks"] = int(_stats.get("fallbacks", 0)) + 1
		return {"queued": false, "reason": "queue_full"}
	var budget_limit: int = int(_cfg.get("budget_limit", 60))
	if budget_limit > 0 and int(_stats.get("budget_used", 0)) >= budget_limit:
		_stats["rejected"] = int(_stats.get("rejected", 0)) + 1
		_stats["fallbacks"] = int(_stats.get("fallbacks", 0)) + 1
		return {"queued": false, "reason": "budget_exhausted"}
	var rid: String = "ai_%05d" % _next_seq
	_next_seq += 1
	var body_payload: Dictionary = payload.duplicate(true)
	body_payload["request_id"] = rid
	_stats["total_requests"] = int(_stats.get("total_requests", 0)) + 1
	_stats["budget_used"] = int(_stats.get("budget_used", 0)) + 1
	_queue.append({"request_id": rid, "endpoint": endpoint, "payload": body_payload, "meta": meta, "retries": 0})
	_dispatch_available()
	status_changed.emit()
	return {"queued": true, "request_id": rid}

func _dispatch_available() -> void:
	while not _queue.is_empty():
		var free_slot: int = -1
		for i in range(_http_pool.size()):
			if not _inflight.has(i):
				free_slot = i
				break
		if free_slot < 0:
			return
		var job: Dictionary = _queue.pop_front()
		_inflight[free_slot] = job
		_send_job(free_slot, job)

func _send_job(slot: int, job: Dictionary) -> void:
	_stats["calls"] = int(_stats.get("calls", 0)) + 1
	if debug_handler.is_valid():
		var outcome: Dictionary = debug_handler.call(job.duplicate(true))
		call_deferred("_handle_outcome", slot, job, outcome)
		return
	var http: HTTPRequest = _http_pool[slot]
	var url: String = str(_cfg.get("base_url", "")).rstrip("/") + str(job.get("endpoint", ""))
	var body: String = JSON.stringify(job.get("payload", {}))
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json"])
	var timeout: float = maxf(0.1, float(_cfg.get("timeout_sec", 4.0)))
	http.timeout = timeout
	var err: int = http.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		call_deferred("_handle_outcome", slot, job, {"ok": false, "error": "request_start_failed", "retryable": false})

func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray, slot: int) -> void:
	if not _inflight.has(slot):
		return
	var job: Dictionary = _inflight[slot]
	var outcome: Dictionary = {}
	if result == HTTPRequest.RESULT_SUCCESS:
		outcome = {"ok": response_code >= 200 and response_code < 300, "code": response_code, "body": body.get_string_from_utf8(), "error": "" if response_code >= 200 and response_code < 300 else "http_%d" % response_code, "retryable": response_code >= 500}
	elif result == HTTPRequest.RESULT_TIMEOUT:
		outcome = {"ok": false, "error": "timeout", "retryable": true}
	else:
		outcome = {"ok": false, "error": "connection_failed", "retryable": true}
	_handle_outcome(slot, job, outcome)

func _handle_outcome(slot: int, job: Dictionary, outcome: Dictionary) -> void:
	if not _inflight.has(slot):
		return
	var meta: Dictionary = job.get("meta", {})
	var rid: String = str(job.get("request_id", ""))
	var ok: bool = bool(outcome.get("ok", false))
	var error: String = str(outcome.get("error", ""))
	var retryable: bool = bool(outcome.get("retryable", false))
	if ok:
		var parsed = outcome.get("body", "")
		if typeof(parsed) == TYPE_STRING:
			var txt: String = str(parsed)
			var json = JSON.new()
			var jerr: int = json.parse(txt)
			if jerr != OK or typeof(json.data) != TYPE_DICTIONARY:
				ok = false
				error = "bad_json"
				_stats["bad_responses"] = int(_stats.get("bad_responses", 0)) + 1
			else:
				parsed = json.data
		if ok and typeof(parsed) != TYPE_DICTIONARY:
			ok = false
			error = "bad_response"
		if ok:
			var vres: Dictionary = _validate_response(str(job.get("endpoint", "")), parsed)
			if not bool(vres.get("ok", false)):
				ok = false
				error = str(vres.get("reason", "bad_response"))
				_stats["bad_responses"] = int(_stats.get("bad_responses", 0)) + 1
			else:
				parsed = vres["data"]
		if ok:
			_inflight.erase(slot)
			_stats["succeeded"] = int(_stats.get("succeeded", 0)) + 1
			_stats["last_provider"] = str(parsed.get("provider", "")) if typeof(parsed) == TYPE_DICTIONARY else ""
			_stats["last_error"] = ""
			ai_request_completed.emit(rid, parsed, meta)
			_dispatch_available()
			status_changed.emit()
			return
	# failure path
	if error == "timeout":
		_stats["timeouts"] = int(_stats.get("timeouts", 0)) + 1
	var max_retries: int = maxi(0, int(_cfg.get("max_retries", 1)))
	if retryable and int(job.get("retries", 0)) < max_retries:
		job["retries"] = int(job.get("retries", 0)) + 1
		_stats["retries"] = int(_stats.get("retries", 0)) + 1
		_inflight.erase(slot)
		_queue.push_front(job)
		_dispatch_available()
		status_changed.emit()
		return
	_inflight.erase(slot)
	_stats["failed"] = int(_stats.get("failed", 0)) + 1
	_stats["fallbacks"] = int(_stats.get("fallbacks", 0)) + 1
	_stats["last_error"] = error
	ai_request_failed.emit(rid, error, meta)
	_dispatch_available()
	status_changed.emit()

func _validate_response(endpoint: String, parsed) -> Dictionary:
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "bad_response"}
	var d: Dictionary = parsed
	match endpoint:
		ENDPOINT_DECISION:
			if not d.has("decision_id") or str(d.get("decision_id", "")) == "":
				return {"ok": false, "reason": "bad_response"}
			if not d.has("action_id") or str(d.get("action_id", "")) == "":
				return {"ok": false, "reason": "bad_response"}
			return {"ok": true, "data": {
				"decision_id": str(d.get("decision_id", "")),
				"action_id": str(d.get("action_id", "")),
				"reason": str(d.get("reason", "")),
				"dialogue": str(d.get("dialogue", "")),
				"provider": str(d.get("provider", "")),
				"fallback": bool(d.get("fallback", false)),
			}}
		ENDPOINT_DIALOGUE:
			var reply := str(d.get("reply", "")).strip_edges()
			if reply == "":
				return {"ok": false, "reason": "bad_response"}
			return {"ok": true, "data": {"reply": reply.substr(0, 500), "provider": str(d.get("provider", "")), "fallback": bool(d.get("fallback", false))}}
		ENDPOINT_NARRATIVE:
			var text := str(d.get("text", "")).strip_edges()
			if text == "":
				return {"ok": false, "reason": "bad_response"}
			return {"ok": true, "data": {"text": text.substr(0, 600), "provider": str(d.get("provider", "")), "fallback": bool(d.get("fallback", false))}}
		ENDPOINT_SUMMARIZE:
			var summary := str(d.get("summary", "")).strip_edges()
			if summary == "":
				return {"ok": false, "reason": "bad_response"}
			return {"ok": true, "data": {"summary": summary.substr(0, 800), "provider": str(d.get("provider", "")), "fallback": bool(d.get("fallback", false))}}
	return {"ok": false, "reason": "unknown_endpoint"}

## 测试/UI：健康检查（不占用决策队列与预算）。
func check_health() -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	var url: String = str(_cfg.get("base_url", "")).rstrip("/") + "/health"
	http.timeout = maxf(0.2, float(_cfg.get("timeout_sec", 4.0)))
	var err: int = http.request(url, PackedStringArray(), HTTPClient.METHOD_GET, "")
	if err != OK:
		http.queue_free()
		health_checked.emit(false, {"error": "request_start_failed"})
		return {"ok": false, "error": "request_start_failed"}
	var result: Array = await http.request_completed
	http.queue_free()
	var ok: bool = int(result[0]) == HTTPRequest.RESULT_SUCCESS and int(result[1]) >= 200 and int(result[1]) < 300
	var info: Dictionary = {}
	if ok:
		var parsed = JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())
		if typeof(parsed) == TYPE_DICTIONARY:
			info = parsed
		else:
			ok = false
			info = {"error": "bad_json"}
	else:
		info = {"error": "http_%d" % int(result[1]) if int(result[0]) == HTTPRequest.RESULT_SUCCESS else "connection_failed"}
	health_checked.emit(ok, info)
	return {"ok": ok, "info": info}
