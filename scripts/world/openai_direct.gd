extends RefCounted
## 直连 OpenAI 兼容接口。游戏逻辑继续使用原来的四类请求和校验规则。
const PROMPTS := {
	"/dialogue": '你是修仙世界中绑定系统的宿主。结合对话与记忆，简短地用中文回应玩家。只返回 JSON {"reply":"..."}。',
	"/decision": '你是角色扮演决策器。必须从 legal_actions 选一个已有的 action_id。只返回 JSON {"action_id":"...","reason":"中文理由","dialogue":"中文对白"}。',
	"/narrative": '写一段80至150字的中文仙侠系统流小说。紧贴本次事件，在动作、对白和内心取舍中体现宿主的性格与过往，避免套话。system_bound 是第一次绑定，从眼下的具体情景写起，让【系统】按自身性格与宿主一问一答，写出这位宿主独有的心愿或顾虑。只写已发生的事，不改变结果、数值或捏造奖励，不出现字段名和编号。只返回 JSON {"text":"..."}。',
	"/memory/summarize": '用不超过 300 字的中文概括人物经历，不虚构事实。只返回 JSON {"summary":"..."}。',
}

static func valid_url(url: String) -> bool:
	if url.length() > 360 or "\n" in url or "\r" in url:
		return false
	var pattern := "^https?://(127[.]0[.]0[.]1|localhost|\\[::1\\])(:[0-9]{1,5})?(/[a-zA-Z0-9._~-]+)*$"
	return RegEx.create_from_string(pattern).search(url.to_lower()) != null

static func models(node: Node, url: String, key: String) -> Dictionary:
	if not valid_url(url):
		return {"error": "请填写本机接口地址，例如 http://127.0.0.1:8788/v1"}
	if key.is_empty() or "\n" in key or "\r" in key:
		return {"error": "请输入有效的 API Key。"}
	var http := HTTPRequest.new()
	node.add_child(http)
	http.max_redirects = 0
	http.timeout = 12.0
	http.body_size_limit = 2097152
	var started := http.request(url + "/models", PackedStringArray(["Authorization: Bearer " + key]))
	if started != OK:
		http.queue_free()
		return {"error": "无法请求模型列表，请检查地址。"}
	var response: Array = await http.request_completed
	http.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "连接超时，请重试。" if response[0] == HTTPRequest.RESULT_TIMEOUT else "无法连接，请检查本机服务和端口。"}
	var code := int(response[1])
	if code in [401, 403]:
		return {"error": "密钥无效或没有权限，请检查 API Key。"}
	if code == 404:
		return {"error": "找不到模型列表，请检查地址是否包含 /v1。"}
	if code != 200:
		return {"error": "获取模型失败（HTTP %d），请稍后重试。" % code}
	var json := JSON.new()
	if json.parse(response[3].get_string_from_utf8()) != OK or not json.data is Dictionary or not json.data.get("data") is Array:
		return {"error": "服务未返回兼容的模型列表，请检查接口地址。"}
	var ids: Array[String] = []
	for entry in json.data.data:
		if not entry is Dictionary or not entry.get("id") is String:
			continue
		var id := str(entry.id).strip_edges()
		if id != "" and id.length() <= 256 and not key in id and not id in ids and not "\n" in id and not "\r" in id:
			ids.append(id)
	if ids.is_empty():
		return {"error": "连接成功，但没有可用模型。请检查密钥权限。"}
	return {"models": ids}

static func request_body(job: Dictionary, model: String) -> String:
	var context: Dictionary = job.payload.duplicate(true)
	for field in ["request_id", "world_id", "character_id", "state_revision", "decision_id", "fallback_reply"]:
		context.erase(field)
	return JSON.stringify({"model": model, "stream": false, "messages": [
		{"role": "system", "content": PROMPTS.get(job.endpoint, "")},
		{"role": "user", "content": JSON.stringify(context)},
	]})

static func response_data(job: Dictionary, envelope: Dictionary) -> Dictionary:
	var choices = envelope.get("choices")
	if not choices is Array or choices.is_empty() or not choices[0] is Dictionary:
		return {}
	var message = choices[0].get("message")
	if not message is Dictionary or not message.get("content") is String:
		return {}
	var content := str(message.content).strip_edges()
	var start := content.find("{")
	var end := content.rfind("}")
	var json := JSON.new()
	if start < 0 or end <= start or json.parse(content.substr(start, end - start + 1)) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	var required := str({"/dialogue":"reply", "/decision":"action_id", "/narrative":"text", "/memory/summarize":"summary"}.get(job.endpoint, ""))
	if not data.get(required) is String:
		return {}
	if job.endpoint == "/decision":
		var legal := false
		for candidate in job.payload.get("legal_actions", []):
			var id := str(candidate.get("action_id", "")) if candidate is Dictionary else str(candidate)
			if id == data.action_id:
				legal = true
				break
		if not legal:
			return {}
		data["decision_id"] = job.payload.get("decision_id", "")
	data["provider"] = "openai_direct"
	data["fallback"] = false
	return data
