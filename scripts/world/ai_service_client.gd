extends Node
## AIServiceClient：可选外部 AI 服务的异步非阻塞 HTTP 客户端（MVP 0.5 M5.5）。
## - 默认关闭/规则模式；可配置 provider/base_url/model/timeout/并发/队列/重试/预算。
## - 使用 HTTPRequest 异步请求，不阻塞主线程；最多 N 并发，队列有上限。
## - 仅用于重大决策、玩家主动对话、重大事件叙事、周期人生摘要；普通行动不调用。
## - 观察型世界默认只用规则；仅干预型世界可能使用 AI（可配置 allow_in_observation）。
## - 所有响应仅作为建议/文本；校验/执行由 DecisionManager 等完成，AI 不直接改存档。
## - 密钥仅以 Windows 当前账户保护的密文保存在本机设置中。
## - debug_handler 仅供自动化测试模拟超时/坏 JSON/宕机等传输结果。

signal ai_request_completed(request_id: String, response: Dictionary, meta: Dictionary)
signal ai_request_failed(request_id: String, reason: String, meta: Dictionary)
signal health_checked(ok: bool, info: Dictionary)
signal status_changed()

const Direct := preload("res://scripts/world/openai_direct.gd")
const KeyStore := preload("res://scripts/world/ai_key_store.gd")
const LOCAL_FIELDS := ["enabled", "provider", "base_url", "model", "timeout_sec", "max_concurrent_requests", "max_retries", "budget_limit", "show_ai_source"]
const CONFIG_PATH := "res://data/ai_service.json"
const USER_SETTINGS_PATH := "user://ai_settings.json"
const ENDPOINT_DECISION := "/decision"
const ENDPOINT_DIALOGUE := "/dialogue"
const ENDPOINT_NARRATIVE := "/narrative"
const ENDPOINT_SUMMARIZE := "/memory/summarize"
const ENDPOINT_FLAVOR := "/flavor"
const ENDPOINT_SCRIBE := "/scribe"
const DIALOGUE_ORDERS := ["none", "cultivate", "rest", "system_task", "pause_pursuit"]

var _cfg: Dictionary = {}
# 密钥和密文均不进入可公开的配置与运行状态。
var _protected_key := ""
var key_load_failed := false
var _api_key: String = ""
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
		"budget_limit": 0,
		"narrative_min_importance": 35,
		"allow_in_observation": true,
		"decision_kinds": ["master_injured", "last_ferry", "encounter", "conflict"],
		"show_ai_source": false,
	}
	if FileAccess.file_exists(CONFIG_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			for k in parsed:
				if k in ["note", "api_key", "protected_key"]:
					continue
				_cfg[str(k)] = parsed[k]
	if FileAccess.file_exists(USER_SETTINGS_PATH):
		var user = JSON.parse_string(FileAccess.get_file_as_string(USER_SETTINGS_PATH))
		if typeof(user) == TYPE_DICTIONARY:
			for k in LOCAL_FIELDS:
				if user.has(k):
					_cfg[k] = user[k]
			_protected_key = str(user.get("protected_key", ""))
			# 旧版把会话预算固定为 60 次，用完后 AI 会整局沉默；迁移为不限次数。
			if not bool(user.get("budget_v2", false)) and int(_cfg.get("budget_limit", 0)) == 60:
				_cfg["budget_limit"] = 0
				user["budget_limit"] = 0
				user["budget_v2"] = true
				var mf := FileAccess.open(USER_SETTINGS_PATH, FileAccess.WRITE)
				if mf != null:
					mf.store_string(JSON.stringify(user, "  "))
					mf.close()
			if _protected_key != "":
				var url := str(_cfg.base_url).rstrip("/")
				if accepts_session_key(url):
					_api_key = KeyStore.unprotect(url, _protected_key)
				key_load_failed = _api_key.is_empty()
				if key_load_failed:
					_cfg.enabled = false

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
	if _cfg.provider == "openai_direct":
		return is_enabled() and has_api_key() and str(_cfg.model) != "" and accepts_session_key(str(_cfg.base_url))
	return bool(_cfg.get("enabled", false)) and str(_cfg.get("provider", "rule")).to_lower() != "rule"

func is_enabled() -> bool:
	return bool(_cfg.get("enabled", false))

func set_enabled(value: bool) -> void:
	_cfg["enabled"] = value
	status_changed.emit()

func accepts_session_key(url: String) -> bool:
	return Direct.valid_url(url.rstrip("/"))

func _key_for(url: String, typed: String) -> String:
	if typed != "":
		return typed
	return _api_key if url == str(_cfg.base_url).rstrip("/") else ""

func fetch_models(url: String, typed: String) -> Dictionary:
	return await Direct.models(self, url, _key_for(url, typed))

func apply_settings(overrides: Dictionary) -> void:
	var old_url := str(_cfg.get("base_url", "")).rstrip("/")
	for k in ["enabled", "provider", "base_url", "model", "timeout_sec", "max_concurrent_requests", "max_retries", "budget_limit", "allow_in_observation", "narrative_min_importance", "show_ai_source"]:
		if overrides.has(k):
			_cfg[k] = overrides[k]
	if overrides.has("provider"):
		_cfg["provider"] = str(_cfg["provider"])
	# 更换地址或重新输入时，旧的加密副本失效。
	var url := str(_cfg.get("base_url", "")).rstrip("/")
	if url != old_url or overrides.has("api_key"):
		_protected_key = ""
		key_load_failed = false
		_api_key = ""
	if overrides.has("api_key"):
		var key := str(overrides["api_key"]).strip_edges()
		_api_key = key if accepts_session_key(url) and not ("\r" in key or "\n" in key) else ""
	if clampi(int(_cfg.get("max_concurrent_requests", 2)), 1, 4) != _http_pool.size():
		_build_pool()
	status_changed.emit()

## 是否已在本次会话设置 API Key（只反映有无，不返回密钥本身）。
func has_api_key() -> bool:
	return _api_key != ""

# 先把完整配置写到临时文件，写入成功后再替换设置、应用到运行中的游戏。
func save_profile(changes: Dictionary, typed: String = "", forget: bool = false) -> String:
	var safe := {}
	for k in LOCAL_FIELDS:
		safe[k] = changes.get(k, _cfg.get(k))
	var url := str(safe.base_url).strip_edges().rstrip("/")
	safe.base_url = url
	var key := "" if forget else _key_for(url, typed.strip_edges())
	if key_load_failed and not forget and key == "":
		return "原密钥无法解密，请重新输入或清除密钥。"
	if key != "":
		if not accepts_session_key(url) or "\n" in key or "\r" in key:
			return "密钥只能用于有效的本机接口地址。"
		var blob := _protected_key if key == _api_key and url == str(_cfg.base_url).rstrip("/") else ""
		if blob == "":
			blob = KeyStore.protect(url, key)
		if blob == "":
			return "Windows 加密失败，未保存。请检查当前账户权限。"
		safe["protected_key"] = blob
	if safe.enabled and safe.provider == "openai_direct" and (key == "" or str(safe.model).is_empty()):
		return "请先输入密钥，测试连接并选择模型。"
	var tmp := USER_SETTINGS_PATH + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return "无法写入本机设置。"
	var written := file.store_string(JSON.stringify(safe, "  "))
	file.flush()
	written = written and file.get_error() == OK
	file.close()
	if not written or DirAccess.rename_absolute(tmp, USER_SETTINGS_PATH) != OK:
		return "保存失败，请检查本机设置文件权限。"
	var runtime := safe.duplicate()
	runtime.erase("protected_key")
	runtime["api_key"] = key
	apply_settings(runtime)
	_protected_key = str(safe.get("protected_key", ""))
	return ""

func save_local_settings() -> bool:
	return save_profile({}) == ""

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
		"show_ai_source": bool(_cfg.get("show_ai_source", false)),
		"has_api_key": has_api_key(),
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

func character_context(world: WorldInstance, actor: CharacterInstance) -> Dictionary:
	var memories := []
	for m in MemoryManager.get_context_for_ai(actor, world, 5):
		memories.append(str(m.text).left(100))
	return {"姓名":actor.name, "性格":actor.personality, "性情":actor.personality_traits, "处境":actor.emotional_state, "健康":actor.health, "境界":world.get_realm_name(actor.realm), "心愿":actor.personal_goals, "经历":memories, "信任":actor.system_trust, "所在地":world.get_region_name(actor.location_id)}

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
		"人物": character_context(world, character), "事件": str(decision.get("description", "")),
		"state_revision": int(decision.get("state_revision", 0)),
		"personality": {"system": personality, "traits": character.personality_traits.duplicate(true)},
		"goals": _character_goals(character),
		"relevant_memories": MemoryManager.get_context_for_ai(character, world, 8),
		"relationships": _serialize_relationships(world, character),
		"legal_actions": (decision.get("legal_actions", []) as Array).duplicate(true) if typeof(decision.get("legal_actions", [])) == TYPE_ARRAY else [],
	}
	var meta: Dictionary = {"kind": "decision", "world_id": world.world_id, "decision_id": str(decision.get("decision_id", "")), "character_id": character.character_id}
	return _enqueue(ENDPOINT_DECISION, payload, meta)

## 该宿主最近的对话历史（按时间正序，最多 limit 条）。排除本轮刚写入的“玩家发言 + 规则兜底回复”。
func _dialogue_history(world: WorldInstance, host: CharacterInstance, limit: int = 8) -> Array:
	var out: Array = []
	var skip_tail := 0
	for index in range(world.system_communications.size() - 1, -1, -1):
		if out.size() >= limit:
			break
		var entry = world.system_communications[index]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if str(entry.get("host_id", "")) != host.character_id:
			continue
		var kind := str(entry.get("kind", ""))
		if skip_tail < 2 and kind in ["player_talk", "system_talk"]:
			skip_tail += 1
			continue
		if not kind in ["player_talk", "system_talk", "system_talk_ai"]:
			continue
		var who: String = "宿主" if str(entry.get("speaker", "")) == "host" else "玩家"
		out.push_front({"who": who, "text": str(entry.get("text", "")).left(120)})
	return out

func _has_capacity() -> bool:
	if _queue.size() + _inflight.size() >= int(_cfg.get("max_queue_size", 32)):
		return false
	var budget_limit: int = int(_cfg.get("budget_limit", 60))
	if budget_limit > 0 and int(_stats.get("budget_used", 0)) >= budget_limit:
		return false
	return true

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
		"message": message, "宿主": character_context(world, host),
		"personality": personality,
		"trust": int(host.system_trust),
		"goals": _character_goals(host),
		"relationships": _serialize_relationships(world, host),
		"history": _dialogue_history(world, host, 8),
		"relevant_memories": MemoryManager.get_context_for_ai(host, world, 6),
		"fallback_reply": fallback_reply,
	}
	var meta: Dictionary = {"kind": "dialogue", "world_id": world.world_id, "character_id": host.character_id, "fallback_reply": fallback_reply, "message": message}
	return _enqueue(ENDPOINT_DIALOGUE, payload, meta)

func request_narrative(world: WorldInstance, event: Dictionary, fallback_text: String = "") -> Dictionary:
	if world == null or event.is_empty() or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	# 只传展示用姓名/地名，避免模型把 char_0001 之类的内部编号写进给玩家看的叙事文本
	var participant_names: Array = []
	var raw_participants = event.get("participants", [])
	if typeof(raw_participants) == TYPE_ARRAY:
		for pid in raw_participants:
			var pc: CharacterInstance = world.get_character(str(pid))
			participant_names.append(pc.name if pc != null else "")
	var location_name: String = world.get_region_name(str(event.get("location_id", "")))
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"event_type": str(event.get("event_type", "")),
		"fallback_text": fallback_text if fallback_text != "" else str(event.get("narrative_text", "")),
		"facts": {
			"participants": participant_names,
			"location": location_name if location_name != str(event.get("location_id", "")) else "",
			"world_time": int(event.get("world_time", 0)),
		},
	}
	for cid in event.get("participants", []):
		var actor := world.get_character(str(cid))
		if actor != null and actor.system_id != "" and not actor.is_competitor:
			var context := character_context(world, actor)
			context["性别"] = "女" if actor.gender == "female" else "男"
			context["年龄"] = actor.get_age_years(world.world_time)
			context["天赋"] = actor.talent.get("name","凡骨")
			if event.event_type == "system_bound" and _cfg.provider == "openai_direct":
				# 离线对白只供等候与断线时显示，不能当成已经发生的情节让模型复述。
				context["经历"] = context["经历"].filter(func(m): return not str(m).contains("宿主，可愿与我同行"))
				payload.fallback_text = "宿主在此地初次与系统绑定，第一次听见系统说话。"
			payload.facts["宿主"] = context
			var sys = get_node("../SystemManager").get_system(actor.system_id)
			if sys != null:
				payload.facts["系统性格"] = sys.personality
				payload.facts["系统"] = get_node("../SystemManager").get_system_name(sys.system_type_id)
			break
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

## 年记自述：同一 /memory/summarize 端点的第一人称模式，低频调用。
func request_autobiography(world: WorldInstance, character: CharacterInstance) -> Dictionary:
	if world == null or character == null or not character.alive or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	if not _has_capacity():
		return {"queued": false, "reason": "no_capacity"}
	var memories := []
	for m in MemoryManager.get_context_for_ai(character, world, 10):
		memories.append({"world_time": int(m.get("world_time", 0)), "text": str(m.get("text", "")).left(140)})
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"character_id": character.character_id,
		"character_name": character.name,
		"mode": "autobiography",
		"age": character.get_age_years(world.world_time),
		"宿主": character_context(world, character),
		"memories": memories,
	}
	var meta: Dictionary = {"kind": "autobiography", "world_id": world.world_id, "character_id": character.character_id, "day": int(world.world_time)}
	return _enqueue(ENDPOINT_SUMMARIZE, payload, meta)

## AI 意图：让模型写“想去做什么、为了什么”，规则层负责执行与结算。
func request_intent(world: WorldInstance, host: CharacterInstance, options: Array, targets: Array) -> Dictionary:
	if world == null or host == null or not host.alive or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	if not _has_capacity():
		return {"queued": false, "reason": "no_capacity"}
	var option_ids: Array = []
	for entry in options:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("action_id", "")) != "":
			option_ids.append(str(entry.get("action_id", "")))
	if option_ids.is_empty():
		return {"queued": false, "reason": "no_options"}
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"character_id": host.character_id,
		"decision_id": "intent_%d" % int(world.world_time),
		"人物": character_context(world, host),
		"事件": "根据他此刻的处境与心愿，决定近期最想去做的一件事，并说明想怎么做。",
		"personality": host.personality_traits.duplicate(true),
		"goals": _character_goals(host),
		"relationships": _serialize_relationships(world, host),
		"relevant_memories": MemoryManager.get_context_for_ai(host, world, 5),
		"legal_actions": options.duplicate(true),
		"targets": targets.duplicate(true),
	}
	var meta: Dictionary = {"kind": "intent", "world_id": world.world_id, "character_id": host.character_id, "day": int(world.world_time), "location": host.location_id, "options": option_ids, "targets": targets.duplicate(true)}
	return _enqueue(ENDPOINT_DECISION, payload, meta)

## 短文案：地区风闻 / 人物关系评语（mode 区分）。
func request_flavor(world: WorldInstance, mode: String, subject: Dictionary) -> Dictionary:
	if world == null or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	if not _has_capacity():
		return {"queued": false, "reason": "no_capacity"}
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"day": int(world.world_time),
		"world_name": world.name,
		"mode": mode,
		"subject": subject.duplicate(true),
	}
	var meta: Dictionary = {"kind": "flavor_" + mode, "world_id": world.world_id, "day": int(world.world_time)}
	for key in ["region_id", "character_id", "other_id"]:
		if subject.has(key):
			meta[key] = str(subject[key])
	return _enqueue(ENDPOINT_FLAVOR, payload, meta)

## 对战开场对白：AI 写两句交锋台词（"对手台词|宿主台词"），只作叙事展示，不改战果。
func request_battle_banter(world: WorldInstance, host: CharacterInstance, other: CharacterInstance, kind_label: String, event_id: String, battle_id: String = "") -> Dictionary:
	if world == null or host == null or other == null or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	if not _has_capacity():
		return {"queued": false, "reason": "no_capacity"}
	var rel = host.relations.get(other.character_id, {})
	var subject: Dictionary = {
		"region": world.get_region_name(host.location_id),
		"battle_kind": kind_label,
		"host": {"name": host.name, "personality": host.personality, "realm": world.get_realm_name(host.realm), "traits": host.personality_traits.duplicate(true)},
		"opponent": {"name": other.name, "personality": other.personality, "realm": world.get_realm_name(other.realm), "traits": other.personality_traits.duplicate(true)},
		"relation": {
			"affection": int(rel.get("affection", 0)) if typeof(rel) == TYPE_DICTIONARY else 0,
			"hostility": int(rel.get("hostility", 0)) if typeof(rel) == TYPE_DICTIONARY else 0,
			"tags": (rel.get("relationship_tags", []) as Array).duplicate() if typeof(rel) == TYPE_DICTIONARY and typeof(rel.get("relationship_tags", [])) == TYPE_ARRAY else [],
		},
	}
	var payload: Dictionary = {"request_id": "", "world_id": world.world_id, "day": int(world.world_time), "world_name": world.name, "mode": "battle", "subject": subject}
	var meta: Dictionary = {"kind": "flavor_battle", "world_id": world.world_id, "event_id": event_id, "battle_id": battle_id, "host_id": host.character_id, "other_id": other.character_id, "kind_label": kind_label, "day": int(world.world_time)}
	return _enqueue(ENDPOINT_FLAVOR, payload, meta)

## 境界纪事：宿主每突破一个大境界，用小说笔法写一章专属日志（/narrative + mode=realm_log）。
func request_realm_log(world: WorldInstance, character: CharacterInstance, realm: int, realm_name: String) -> Dictionary:
	if world == null or character == null or not character.alive or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	if not _has_capacity():
		return {"queued": false, "reason": "no_capacity"}
	var ctx := character_context(world, character)
	ctx["性别"] = "女" if character.gender == "female" else "男"
	ctx["年龄"] = character.get_age_years(world.world_time)
	ctx["天赋"] = character.talent.get("name", "凡骨")
	ctx["旧境界"] = world.get_realm_name(maxi(0, realm - 1))
	var payload: Dictionary = {
		"request_id": "",
		"world_id": world.world_id,
		"character_id": character.character_id,
		"event_type": "realm_breakthrough",
		"mode": "realm_log",
		"realm": realm,
		"realm_name": realm_name,
		"fallback_text": "%s突破至%s。" % [character.name, realm_name],
		"facts": {
			"participants": [character.name],
			"location": world.get_region_name(character.location_id),
			"world_time": int(world.world_time),
			"宿主": ctx,
		},
	}
	var meta: Dictionary = {"kind": "realm_log", "world_id": world.world_id, "character_id": character.character_id, "realm": realm, "realm_name": realm_name, "day": int(world.world_time)}
	return _enqueue(ENDPOINT_NARRATIVE, payload, meta)

## 世界书记官：低频预生成近况与事件种子，减轻实时微决策压力。
func request_scribe(world: WorldInstance, context: Dictionary) -> Dictionary:
	if world == null or not is_ai_active() or not _world_allows_ai(world):
		return {"queued": false, "reason": "ai_not_allowed"}
	if not _has_capacity():
		return {"queued": false, "reason": "no_capacity"}
	var payload: Dictionary = context.duplicate(true)
	payload["world_id"] = world.world_id
	payload["day"] = int(world.world_time)
	payload["world_name"] = world.name
	var meta: Dictionary = {"kind": "scribe", "world_id": world.world_id, "day": int(world.world_time)}
	return _enqueue(ENDPOINT_SCRIBE, payload, meta)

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
	if not is_ai_active():
		call_deferred("_handle_outcome", slot, job, {"ok": false, "error": "disabled_or_rule", "retryable": false})
		return
	_stats["calls"] = int(_stats.get("calls", 0)) + 1
	if debug_handler.is_valid():
		var outcome: Dictionary = debug_handler.call(job.duplicate(true))
		call_deferred("_handle_outcome", slot, job, outcome)
		return
	var http: HTTPRequest = _http_pool[slot]
	var url: String = str(_cfg.get("base_url", "")).rstrip("/") + str(job.get("endpoint", ""))
	var body: String = JSON.stringify(job.get("payload", {}))
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json"])
	job["direct"] = _cfg.provider == "openai_direct"
	if job.direct:
		url = str(_cfg.base_url).rstrip("/") + "/chat/completions"
		body = Direct.request_body(job, str(_cfg.model))
		headers.append("Authorization: Bearer " + _api_key)
	var send_key: bool = has_api_key() and _cfg.get("provider") == "openai_compatible"
	http.max_redirects = 0 if send_key or job.direct else 8
	if send_key:
		headers.append("X-AI-Provider-Key: " + _api_key)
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
	if not _inflight.has(slot) or not is_same(_inflight[slot], job):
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
			if job.get("direct", false):
				parsed = Direct.response_data(job, parsed)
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
	# 禁止将嵌套对象、代码块或模型返回的整包字段写进人物对白和记忆。
	for key in ["reply", "text", "summary", "reason", "dialogue", "goal"]:
		if not d.has(key):
			continue
		if not d[key] is String:
			return {"ok":false,"reason":"bad_response"}
		var prose := str(d[key]).strip_edges()
		if WorldInstance.contains_payload(prose) or prose.begins_with("{") or prose.begins_with("[{") or prose.begins_with("```") or "action_id" in prose or "decision_id" in prose:
			return {"ok":false,"reason":"bad_response"}
	match endpoint:
		ENDPOINT_DECISION:
			if not d.has("decision_id") or str(d.get("decision_id", "")) == "":
				return {"ok": false, "reason": "bad_response"}
			if not d.has("action_id") or str(d.get("action_id", "")) == "":
				return {"ok": false, "reason": "bad_response"}
			return {"ok": true, "data": {
				"decision_id": str(d.get("decision_id", "")),
				"action_id": str(d.get("action_id", "")),
				"target_id": str(d.get("target_id", "")).substr(0, 64),
				"goal": str(d.get("goal", "")).strip_edges().substr(0, 60),
				"reason": str(d.get("reason", "")),
				"dialogue": str(d.get("dialogue", "")),
				"provider": str(d.get("provider", "")),
				"fallback": bool(d.get("fallback", false)),
			}}
		ENDPOINT_DIALOGUE:
			var reply := str(d.get("reply", "")).strip_edges()
			if reply == "":
				return {"ok": false, "reason": "bad_response"}
			var order := str(d.get("order", "none")).strip_edges().to_lower()
			if not DIALOGUE_ORDERS.has(order):
				order = "none"
			return {"ok": true, "data": {"reply": reply.substr(0, 500), "order": order, "provider": str(d.get("provider", "")), "fallback": bool(d.get("fallback", false))}}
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
		ENDPOINT_FLAVOR:
			var text := str(d.get("text", "")).strip_edges()
			if text == "":
				return {"ok": false, "reason": "bad_response"}
			return {"ok": true, "data": {"text": text.substr(0, 160), "provider": str(d.get("provider", "")), "fallback": bool(d.get("fallback", false))}}
		ENDPOINT_SCRIBE:
			var scribe_summary := str(d.get("summary", "")).strip_edges()
			if scribe_summary == "":
				return {"ok": false, "reason": "bad_response"}
			var seeds_out: Array = []
			var raw_seeds = d.get("seeds", [])
			if typeof(raw_seeds) == TYPE_ARRAY:
				for raw_seed in raw_seeds:
					if seeds_out.size() >= 3:
						break
					var seed := _validate_seed(raw_seed)
					if not seed.is_empty():
						seeds_out.append(seed)
			return {"ok": true, "data": {"summary": scribe_summary.substr(0, 200), "seeds": seeds_out, "provider": str(d.get("provider", "")), "fallback": bool(d.get("fallback", false))}}
	return {"ok": false, "reason": "unknown_endpoint"}

## 书记官事件种子只允许白名单效果与有界数值，防止模型改出超模奖励。
func _validate_seed(raw) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = raw
	var text := str(d.get("text", "")).strip_edges().replace("\r", " ").replace("\n", " ")
	if text == "" or text.begins_with("{") or text.begins_with("[{") or text.begins_with("```") or WorldInstance.contains_payload(text) or "action_id" in text or "decision_id" in text or "target_id" in text:
		return {}
	if text.length() > 120:
		text = text.substr(0, 120)
	var title := str(d.get("title", "")).strip_edges().replace("\r", " ").replace("\n", " ")
	if title.length() > 24:
		title = title.substr(0, 24)
	if title == "":
		title = "际遇"
	var kind := str(d.get("kind", "opportunity"))
	if not kind in ["opportunity", "peril", "windfall", "insight", "reunion"]:
		kind = "opportunity"
	var effect_out: Dictionary = {}
	var raw_effect = d.get("effect", {})
	if typeof(raw_effect) == TYPE_DICTIONARY:
		if raw_effect.has("cultivation"):
			effect_out["cultivation"] = clampi(int(raw_effect.get("cultivation", 0)), 0, 25)
		if raw_effect.has("health"):
			effect_out["health"] = clampi(int(raw_effect.get("health", 0)), -20, 20)
		if raw_effect.has("trust"):
			effect_out["trust"] = clampi(int(raw_effect.get("trust", 0)), -8, 8)
		var item := str(raw_effect.get("item", ""))
		if item in ["spirit_herb", "healing_pill", "cultivation_pill"]:
			effect_out["item"] = item
			effect_out["item_count"] = clampi(int(raw_effect.get("item_count", 1)), 1, 2)
	return {"kind": kind, "title": title, "text": text, "effect": effect_out}

## 测试/UI：健康检查（不占用决策队列与预算）。
func check_health(service_url: String = "") -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	var url := (service_url if service_url != "" else str(_cfg.get("base_url", ""))).rstrip("/") + "/health"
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
