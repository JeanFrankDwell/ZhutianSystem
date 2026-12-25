extends RefCounted
## AI 在场感的数据层：统一把 AI 产出的“心声、风闻、自述、关系评语、书记官种子”写入 world_flags。
## 只做净化、截断与时效读取；world_flags 随世界存档自动保存，不改存档版本。

const THOUGHT_MAX_AGE := 12
const RUMOR_MAX_AGE := 30
const NOTE_MAX_AGE := 45
const PAUSE_DEFAULT_DAYS := 5

static func clean_text(text: String, limit: int) -> String:
	var t := str(text).strip_edges().replace("\r", " ").replace("\n", " ")
	if t == "":
		return ""
	if t.begins_with("{") or t.begins_with("[{") or t.begins_with("```") or "action_id" in t or "decision_id" in t or "target_id" in t or "event_type" in t:
		return ""
	if WorldInstance.contains_payload(t):
		return ""
	if t.length() > limit:
		t = t.substr(0, limit)
	return t.strip_edges()

static func set_thought(world: WorldInstance, character_id: String, text: String, day: int, goal: String = "") -> void:
	if world == null or character_id == "":
		return
	var clean := clean_text(text, 80)
	if clean == "":
		return
	world.world_flags["thought_" + character_id] = {"text": clean, "goal": clean_text(goal, 40), "day": int(day)}

static func get_thought(world: WorldInstance, character_id: String) -> Dictionary:
	if world == null or character_id == "":
		return {"visible": false}
	var entry = world.world_flags.get("thought_" + character_id, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return {"visible": false}
	var day := int(entry.get("day", -9999))
	var age := int(world.world_time) - day
	if age < 0 or age > THOUGHT_MAX_AGE:
		return {"visible": false}
	var text := str(entry.get("text", ""))
	if text == "":
		return {"visible": false}
	return {"visible": true, "text": text, "goal": str(entry.get("goal", "")), "day": day}

static func set_region_rumor(world: WorldInstance, region_id: String, text: String, day: int) -> void:
	if world == null or region_id == "":
		return
	var clean := clean_text(text, 120)
	if clean == "":
		return
	world.world_flags["rumor_" + region_id] = {"text": clean, "day": int(day)}

static func get_region_rumor(world: WorldInstance, region_id: String) -> Dictionary:
	if world == null or region_id == "":
		return {"visible": false}
	var entry = world.world_flags.get("rumor_" + region_id, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return {"visible": false}
	var day := int(entry.get("day", -9999))
	var age := int(world.world_time) - day
	if age < 0 or age > RUMOR_MAX_AGE:
		return {"visible": false}
	var text := str(entry.get("text", ""))
	if text == "":
		return {"visible": false}
	return {"visible": true, "text": text, "day": day}

static func set_autobiography(world: WorldInstance, character_id: String, text: String, day: int) -> void:
	if world == null or character_id == "":
		return
	var clean := clean_text(text, 320)
	if clean == "":
		return
	world.world_flags["autobiography_" + character_id] = {"text": clean, "day": int(day)}

static func get_autobiography(world: WorldInstance, character_id: String) -> Dictionary:
	if world == null or character_id == "":
		return {"visible": false}
	var entry = world.world_flags.get("autobiography_" + character_id, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return {"visible": false}
	var text := str(entry.get("text", ""))
	if text == "":
		return {"visible": false}
	return {"visible": true, "text": text, "day": int(entry.get("day", 0))}

static func set_relationship_note(world: WorldInstance, character_id: String, other_id: String, text: String, day: int) -> void:
	if world == null or character_id == "" or other_id == "" or character_id == other_id:
		return
	var clean := clean_text(text, 100)
	if clean == "":
		return
	world.world_flags["relation_note_%s_%s" % [character_id, other_id]] = {"text": clean, "day": int(day)}

static func get_relationship_note(world: WorldInstance, character_id: String, other_id: String) -> Dictionary:
	if world == null or character_id == "" or other_id == "":
		return {"visible": false}
	var entry = world.world_flags.get("relation_note_%s_%s" % [character_id, other_id], null)
	if typeof(entry) != TYPE_DICTIONARY:
		return {"visible": false}
	var day := int(entry.get("day", -9999))
	var age := int(world.world_time) - day
	if age < 0 or age > NOTE_MAX_AGE:
		return {"visible": false}
	var text := str(entry.get("text", ""))
	if text == "":
		return {"visible": false}
	return {"visible": true, "text": text, "day": day}

## 宿主对玩家自由发言解析出的待确认“意旨”。
static func set_pending_order(world: WorldInstance, character_id: String, order: String, reply: String, message: String) -> void:
	if world == null or character_id == "" or order == "" or order == "none":
		return
	world.world_flags["order_pending_" + character_id] = {"order": order, "day": int(world.world_time), "reply": clean_text(reply, 120), "message": clean_text(message, 120)}

static func get_pending_order(world: WorldInstance, character_id: String) -> Dictionary:
	if world == null or character_id == "":
		return {}
	var entry = world.world_flags.get("order_pending_" + character_id, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return {}
	if int(world.world_time) - int(entry.get("day", -9999)) > 3:
		world.world_flags.erase("order_pending_" + character_id)
		return {}
	return entry

static func clear_pending_order(world: WorldInstance, character_id: String) -> void:
	if world != null:
		world.world_flags.erase("order_pending_" + character_id)

static func set_pause_pursuit(world: WorldInstance, character_id: String, until_day: int) -> void:
	if world != null and character_id != "":
		world.world_flags["pause_pursuit_" + character_id] = {"until_day": int(until_day), "day": int(world.world_time)}

static func is_pause_pursuit(world: WorldInstance, character_id: String) -> bool:
	if world == null:
		return false
	var entry = world.world_flags.get("pause_pursuit_" + character_id, null)
	return typeof(entry) == TYPE_DICTIONARY and int(world.world_time) <= int(entry.get("until_day", -1))

## 世界书记官：低频预生成的世界近况与后续事件种子（最多积压 4 个）。
static func set_scribe(world: WorldInstance, summary: String, seeds: Array, day: int) -> void:
	if world == null:
		return
	var clean := clean_text(summary, 140)
	if clean != "":
		world.world_flags["scribe_summary"] = {"text": clean, "day": int(day)}
	var existing: Array = []
	var raw_existing = world.world_flags.get("scribe_seeds", [])
	if typeof(raw_existing) == TYPE_ARRAY:
		existing = raw_existing
	for seed in seeds:
		if typeof(seed) == TYPE_DICTIONARY and existing.size() < 4:
			existing.append(seed.duplicate(true))
	world.world_flags["scribe_seeds"] = existing

static func get_scribe_summary(world: WorldInstance) -> Dictionary:
	if world == null:
		return {"visible": false}
	var entry = world.world_flags.get("scribe_summary", null)
	if typeof(entry) != TYPE_DICTIONARY or str(entry.get("text", "")) == "":
		return {"visible": false}
	return {"visible": true, "text": str(entry.get("text", "")), "day": int(entry.get("day", 0))}

static func pop_scribe_seed(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var raw = world.world_flags.get("scribe_seeds", [])
	if typeof(raw) != TYPE_ARRAY or raw.is_empty():
		return {}
	var head = raw.pop_front()
	world.world_flags["scribe_seeds"] = raw
	return head if typeof(head) == TYPE_DICTIONARY else {}

## 境界纪事：宿主每突破一个大境界，追加一条 AI 小说体日志（按境界去重，最多保留最近 8 条）。
static func add_realm_log(world: WorldInstance, character_id: String, entry: Dictionary) -> void:
	if world == null or character_id == "":
		return
	var text := clean_text(str(entry.get("text", "")), 420)
	if text == "":
		return
	var logs: Array = []
	var raw = world.world_flags.get("realm_logs_" + character_id, [])
	if typeof(raw) == TYPE_ARRAY:
		logs = raw
	var item := {"realm": int(entry.get("realm", 0)), "realm_name": str(entry.get("realm_name", "")), "day": int(entry.get("day", 0)), "text": text}
	for existing in logs:
		if typeof(existing) == TYPE_DICTIONARY and int(existing.get("realm", -1)) == int(item.realm):
			existing["realm_name"] = item.realm_name
			existing["day"] = item.day
			existing["text"] = item.text
			world.world_flags["realm_logs_" + character_id] = logs
			return
	logs.append(item)
	while logs.size() > 8:
		logs.pop_front()
	world.world_flags["realm_logs_" + character_id] = logs

static func get_realm_logs(world: WorldInstance, character_id: String) -> Array:
	if world == null or character_id == "":
		return []
	var raw = world.world_flags.get("realm_logs_" + character_id, [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	var out: Array = []
	for entry in raw:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("text", "")) != "":
			out.append(entry)
	return out

static func latest_decision(character: CharacterInstance) -> Dictionary:
	if character == null or character.decision_history.is_empty():
		return {}
	var entry = character.decision_history[character.decision_history.size() - 1]
	if typeof(entry) != TYPE_DICTIONARY:
		return {}
	return {
		"label": str(entry.get("action_label", "")),
		"reason": clean_text(str(entry.get("reason", "")), 80),
		"day": int(entry.get("world_day", 0)),
		"source": str(entry.get("source", "")),
	}
