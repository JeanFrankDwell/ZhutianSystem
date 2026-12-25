extends RefCounted
## 直连 OpenAI 兼容接口。游戏逻辑继续使用原来的请求类型与校验规则。
## 单模型双档：同一模型、同一 base_url，按请求类型控制 max_tokens（微决策精简、里程碑完整）。
## 注意：带思考（reasoning）的模型会先消耗 completion tokens 思考；max_tokens 只是上限，
## 调高上限不会让普通模型多花钱，但能避免思考模型把 JSON 截断。
const PROMPTS := {
	"/dialogue": '只输出一个合法 JSON 对象，不要输出 JSON 以外的任何文字或 Markdown 代码块。你是修仙世界中绑定系统的宿主本人（用宿主的口吻说话，不要以“系统：”开头，也不要替系统发言）。结合对话历史、记忆与处境，用中文简短回应玩家/系统（1 至 2 句，不超过 70 字）。JSON 格式：{"reply":"...","order":"none"}。order 仅在玩家明确要求你去做或不做某事时填写：要求专心修炼填 cultivate；要求休整/休息填 rest；要求优先完成任务填 system_task；要求暂缓远行、别去冒险、别乱跑填 pause_pursuit；只是闲聊或询问近况填 none。',
	"/decision": '只输出一个合法 JSON 对象，不要输出 JSON 以外的任何文字或 Markdown 代码块。你是角色扮演决策器。必须从 legal_actions 选一个已有的 action_id。JSON 格式：{"action_id":"...","reason":"中文理由","dialogue":"中文对白"}。若载荷给出 targets，可补 target_id（必须取自 targets 的 target_id）和 goal（不超过 20 字的第一人称心愿）；reason 用第一人称说出真实动机，不要透露选项代号。',
	"/narrative": '只输出一个合法 JSON 对象 {"text":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。写一段80至150字的中文仙侠系统流小说。紧贴本次事件，在动作、对白和内心取舍中体现宿主的性格与过往，避免套话。system_bound 是第一次绑定，从眼下的具体情景写起，让【系统】按自身性格与宿主一问一答，写出这位宿主独有的心愿或顾虑。只写已发生的事，不改变结果、数值或捏造奖励，不出现字段名和编号。',
	"/memory/summarize": '只输出一个合法 JSON 对象 {"summary":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。用不超过 300 字的中文概括人物经历，不虚构事实。',
	"/flavor": '只输出一个合法 JSON 对象 {"text":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。',
	"/scribe": '只输出一个合法 JSON 对象，不要输出 JSON 以外的任何文字或 Markdown 代码块。你是这个修仙世界的书记官，只记录可能发生的小事，不改变世界格局、不虚构已发生的事实。JSON 格式：{"summary":"...","seeds":[{"kind":"opportunity|peril|windfall|insight|reunion","title":"4至8字","text":"20至50字的小事件描述","effect":{"cultivation":0,"health":0,"item":"","item_count":1,"trust":0}}]}。summary 写 40 至 80 字世界近况；seeds 给 1 至 3 个接下来几天可能发生的小事件种子。effect 只允许：cultivation 0–25、health -20–20、item 取 spirit_herb/healing_pill/cultivation_pill 或空串、item_count 1–2、trust -8–8。',
}
const REALM_LOG_PROMPT := '只输出一个合法 JSON 对象 {"text":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。用小说笔法写一章 180 至 260 字的《境界纪事》：写这个人物突破到新境界当天的场景、心境与变化，紧扣其性格、旧日经历与所在之地，可有一两句对白或心理；不要预判之后的事、不出现字段名与编号、不要写具体数值。'
const AUTOBIOGRAPHY_PROMPT := '只输出一个合法 JSON 对象 {"summary":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。用第一人称“我”，以这个修仙人物的口吻写一段 120 至 220 字的年记自述：回望心境、在意的人、未了的心愿，语气克制而不浮夸，不虚构未给出的事实。'
const FLAVOR_PROMPTS := {
	"region": '只输出一个合法 JSON 对象 {"text":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。写一句 30 至 60 字的当地风闻或风貌，带有仙侠烟火气，紧贴给定地名与处境，不出现字段名和编号。',
	"relationship": '只输出一个合法 JSON 对象 {"text":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。写一句 20 至 50 字的人物评语，从「视角人物」的立场评价「对象」，贴合二人关系标签与数值，不出现字段名和编号。',
	"battle": '只输出一个合法 JSON 对象 {"text":"..."}，不要输出 JSON 以外的任何文字或 Markdown 代码块。写一场对战开始前的两句交锋对白：第一句是对手说的，第二句是宿主说的，每句 12 至 28 字，用 | 分隔（只用一个竖线），符合两人性格与恩怨，不带姓名、引号、旁白或动作描写。',
}

static func prompt_for(endpoint: String, payload: Dictionary) -> String:
	if endpoint == "/narrative" and str(payload.get("mode", "")) == "realm_log":
		return REALM_LOG_PROMPT
	if endpoint == "/memory/summarize" and str(payload.get("mode", "")) == "autobiography":
		return AUTOBIOGRAPHY_PROMPT
	if endpoint == "/flavor":
		var mode := str(payload.get("mode", "region"))
		if FLAVOR_PROMPTS.has(mode):
			return str(FLAVOR_PROMPTS[mode])
	return str(PROMPTS.get(endpoint, ""))

## 单模型双档：微决策短输出，里程碑叙事与书记官给足输出预算。
## 带思考过程的模型会先消耗 completion tokens 思考，因此上限需留出余量（上限不是实际花费）。
static func max_tokens_for(endpoint: String, payload: Dictionary) -> int:
	match endpoint:
		"/flavor":
			return 400
		"/dialogue":
			return 500
		"/decision":
			return 700
		"/narrative":
			return 900
		"/memory/summarize":
			return 900 if str(payload.get("mode", "")) == "autobiography" else 600
		"/scribe":
			return 1200
	return 600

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
	http.timeout = 20.0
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
	var endpoint := str(job.get("endpoint", ""))
	var payload: Dictionary = job.payload if typeof(job.payload) == TYPE_DICTIONARY else {}
	var context: Dictionary = payload.duplicate(true)
	for field in ["request_id", "world_id", "character_id", "state_revision", "decision_id", "fallback_reply"]:
		context.erase(field)
	var messages: Array = [{"role": "system", "content": prompt_for(endpoint, payload)}]
	if endpoint == "/dialogue":
		var history = context.get("history", [])
		context.erase("history")
		if typeof(history) == TYPE_ARRAY:
			for item in history:
				if typeof(item) != TYPE_DICTIONARY:
					continue
				var text := str(item.get("text", ""))
				if text == "":
					continue
				messages.append({"role": "assistant" if str(item.get("who", "")) == "宿主" else "user", "content": text.substr(0, 160)})
	messages.append({"role": "user", "content": JSON.stringify(context)})
	return JSON.stringify({
		"model": model,
		"stream": false,
		"max_tokens": max_tokens_for(endpoint, payload),
		"messages": messages,
	})

static func _strip_fence(text: String) -> String:
	var t := text.strip_edges()
	if t.begins_with("```"):
		var nl := t.find("\n")
		if nl >= 0:
			t = t.substr(nl + 1)
		if t.ends_with("```"):
			t = t.substr(0, t.length() - 3)
	return t.strip_edges()

static func response_data(job: Dictionary, envelope: Dictionary) -> Dictionary:
	var choices = envelope.get("choices")
	if not choices is Array or choices.is_empty() or not choices[0] is Dictionary:
		return {}
	var message = choices[0].get("message")
	if not message is Dictionary or not message.get("content") is String:
		return {}
	var endpoint := str(job.get("endpoint", ""))
	var fenced := _strip_fence(str(message.content))
	var data: Dictionary = {}
	var start := fenced.find("{")
	var last := fenced.rfind("}")
	var json := JSON.new()
	if start >= 0 and last > start and json.parse(fenced.substr(start, last - start + 1)) == OK and json.data is Dictionary:
		data = json.data
	# 兼容：部分模型（尤其是带思考的模型）不严格遵守 JSON，只给出纯文本正文。
	if data.is_empty():
		if endpoint in ["/decision", "/scribe"]:
			return {}
		if fenced == "" or fenced.begins_with("{") or fenced.begins_with("[") or "```" in fenced:
			return {}
		if "action_id" in fenced or "decision_id" in fenced or "state_revision" in fenced:
			return {}
		var field := str({"/dialogue": "reply", "/narrative": "text", "/memory/summarize": "summary", "/flavor": "text"}.get(endpoint, ""))
		if field == "":
			return {}
		data[field] = fenced.left(600)
	var required := str({"/dialogue":"reply", "/decision":"action_id", "/narrative":"text", "/memory/summarize":"summary", "/flavor":"text", "/scribe":"summary"}.get(endpoint, ""))
	if required == "" or not data.get(required) is String or str(data[required]).strip_edges() == "":
		return {}
	if endpoint == "/decision":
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
