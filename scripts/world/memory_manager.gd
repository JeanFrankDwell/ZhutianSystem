class_name MemoryManager
extends RefCounted
## MemoryManager：三层记忆（MVP 0.5 M5.5）。
## 第一层 近期记忆：CharacterInstance.memories（保留上限 30，兼容旧行为）
## 第二层 重要长期记忆：CharacterInstance.important_memories（结构化：event_id/importance/tags/participants/location_id）
## 第三层 人生摘要：CharacterInstance.life_summary（规则或经校验的 AI 摘要，不替代世界事件与重要记忆）
## 所有记忆均引用真实事件 event_id；事件历史本身独立保存，不被摘要覆盖。

const CONFIG_PATH := "res://data/memory.json"

static var _cfg: Dictionary = {}

static func get_config() -> Dictionary:
	if _cfg.is_empty():
		_cfg = _load_json(CONFIG_PATH)
	return _cfg

static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

static func recent_limit() -> int:
	return maxi(1, int(get_config().get("recent_limit", 30)))

static func important_limit() -> int:
	return maxi(1, int(get_config().get("important_limit", 120)))

static func summary_interval_days() -> int:
	return maxi(0, int(get_config().get("summary_interval_days", 30)))

static func _importance_for(event_type: String) -> int:
	var table = get_config().get("event_importance", {})
	if typeof(table) == TYPE_DICTIONARY and table.has(event_type):
		return int(table[event_type])
	return int(get_config().get("default_importance", 10))

static func _tags_for(event: Dictionary) -> Array:
	var etype := str(event.get("event_type", ""))
	var tags: Array = []
	var table = get_config().get("event_tags", {})
	if typeof(table) == TYPE_DICTIONARY and table.has(etype):
		var raw = table[etype]
		if typeof(raw) == TYPE_ARRAY:
			for t in raw:
				if not tags.has(str(t)):
					tags.append(str(t))
	var sc = event.get("state_changes", {})
	if typeof(sc) == TYPE_DICTIONARY:
		if sc.has("decision_id") or sc.has("chosen_action") or sc.has("outcome"):
			if not tags.has("major_decision"):
				tags.append("major_decision")
		if sc.has("death_day") or sc.has("death_cause"):
			if not tags.has("death"):
				tags.append("death")
		var hostil: int = int(sc.get("hostility", 0))
		if hostil >= 40 and not tags.has("grudge"):
			tags.append("grudge")
		if sc.has("realm"):
			if not tags.has("breakthrough"):
				tags.append("breakthrough")
	if etype.find("death") >= 0 and not tags.has("death"):
		tags.append("death")
	if tags.is_empty():
		tags.append("recent")
	return tags

static func should_store_important(event: Dictionary, importance: int, tags: Array) -> bool:
	var cfg := get_config()
	if importance >= int(cfg.get("important_threshold", 55)):
		return true
	var imp_types = cfg.get("important_event_types", [])
	if typeof(imp_types) == TYPE_ARRAY and imp_types.has(str(event.get("event_type", ""))):
		return true
	var core = cfg.get("ruling_tags_core", [])
	if typeof(core) == TYPE_ARRAY:
		for t in core:
			if tags.has(str(t)):
				return true
	return false

## 记录事件到参与人物的三层记忆。由 EventManager.record_event 调用。
static func record_event_memories(world: WorldInstance, event: Dictionary, _def: WorldDefinition = null) -> void:
	if world == null or event.is_empty():
		return
	var etype := str(event.get("event_type", ""))
	var text := str(event.get("narrative_text", ""))
	var event_id := str(event.get("event_id", ""))
	var importance := _importance_for(etype)
	var tags := _tags_for(event)
	var participants = event.get("participants", [])
	if typeof(participants) != TYPE_ARRAY:
		return
	var important := should_store_important(event, importance, tags)
	for pid_raw in participants:
		var pid := str(pid_raw)
		var c: CharacterInstance = world.get_character(pid)
		if c == null:
			continue
		# 近期记忆：所有参与事件都进入，按 recent_limit 滚动淘汰
		c.add_memory(int(event.get("world_time", world.world_time)), etype, text, recent_limit(), event_id)
		if not important:
			continue
		_add_important(c, event, importance, tags)

static func _add_important(c: CharacterInstance, event: Dictionary, importance: int, tags: Array) -> void:
	var event_id := str(event.get("event_id", ""))
	var new_text := str(event.get("narrative_text", ""))
	var new_type := str(event.get("event_type", ""))
	var new_time := int(event.get("world_time", 0))
	for existing in c.important_memories:
		if typeof(existing) == TYPE_DICTIONARY and str(existing.get("event_id", "")) == event_id and event_id != "":
			return
		if typeof(existing) == TYPE_DICTIONARY and new_text != "" and str(existing.get("text", "")) == new_text and str(existing.get("event_type", "")) == new_type and absi(new_time - int(existing.get("world_time", 0))) <= 30:
			# 同文本同类型重要记忆在 30 天内合并为一条计数，避免同一句话刷满记忆栏
			existing["repeat_count"] = int(existing.get("repeat_count", 1)) + 1
			existing["last_world_time"] = new_time
			existing["importance"] = maxi(int(existing.get("importance", 0)), importance)
			c.mark_memory_id(event_id)
			return
	var entry: Dictionary = {
		"memory_id": "mem_%s_%s" % [c.character_id, event_id if event_id != "" else str(event.get("world_time", 0))],
		"character_id": c.character_id,
		"world_id": str(event.get("world_id", "")),
		"event_id": event_id,
		"world_time": int(event.get("world_time", 0)),
		"event_type": str(event.get("event_type", "")),
		"text": str(event.get("narrative_text", "")),
		"importance": importance,
		"tags": tags.duplicate(),
		"participants": (event.get("participants", []) as Array).duplicate() if typeof(event.get("participants", [])) == TYPE_ARRAY else [],
		"location_id": str(event.get("location_id", "")),
	}
	c.important_memories.append(entry)
	c.mark_memory_id(event_id)
	_trim_important(c)

static func _entry_priority(entry: Dictionary) -> int:
	var cfg := get_config()
	var core = cfg.get("ruling_tags_core", [])
	var core_bonus := 0
	var tags = entry.get("tags", [])
	if typeof(core) == TYPE_ARRAY and typeof(tags) == TYPE_ARRAY:
		for t in tags:
			if core.has(str(t)):
				core_bonus = 100
				break
	return int(entry.get("importance", 0)) + core_bonus

static func _trim_important(c: CharacterInstance) -> void:
	var limit := important_limit()
	while c.important_memories.size() > limit:
		var worst_idx: int = 0
		var worst_prio: int = 2147483647
		var worst_time: int = 2147483647
		for i in range(c.important_memories.size()):
			var e = c.important_memories[i]
			if typeof(e) != TYPE_DICTIONARY:
				worst_idx = i
				break
			var prio := _entry_priority(e)
			var t := int(e.get("world_time", 0))
			if prio < worst_prio or (prio == worst_prio and t < worst_time):
				worst_prio = prio
				worst_time = t
				worst_idx = i
		c.important_memories.remove_at(worst_idx)

## 结构化检索：按人物/地点/事件类型/时间范围/重要度/标签/关键词/event_id 过滤并按相关度排序。
static func retrieve(character: CharacterInstance, query: Dictionary = {}, world: WorldInstance = null) -> Array:
	if character == null:
		return []
	var cfg := get_config()
	var rcfg = cfg.get("retrieval", {})
	if typeof(rcfg) != TYPE_DICTIONARY:
		rcfg = {}
	var default_limit := int(rcfg.get("default_limit", 8))
	var limit := maxi(1, int(query.get("limit", default_limit)))
	var include_important: bool = bool(query.get("include_important", true))
	var include_recent: bool = bool(query.get("include_recent", true))
	var target_event_id := str(query.get("event_id", ""))
	var q_event_type := str(query.get("event_type", ""))
	var q_event_types = query.get("event_types", [])
	var q_location := str(query.get("location_id", ""))
	var q_participant := str(query.get("participant_id", query.get("character_id", "")))
	var q_tag := str(query.get("tag", ""))
	var q_tags = query.get("tags", [])
	var q_keyword := str(query.get("keyword", ""))
	var time_from := int(query.get("time_from", -2147483648))
	var time_to := int(query.get("time_to", 2147483647))
	var min_imp := int(query.get("min_importance", -2147483648))
	var scored: Array = []
	var seen_event_ids: Dictionary = {}
	var now_day: int = int(query.get("world_time", world.world_time if world != null else 0))

	if include_important:
		for raw in character.important_memories:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var e: Dictionary = raw
			if not _match_structured(e, target_event_id, q_event_type, q_event_types, q_location, q_participant, q_tag, q_tags, q_keyword, time_from, time_to, min_imp):
				continue
			var eid := str(e.get("event_id", ""))
			if eid != "":
				seen_event_ids[eid] = true
			var sc: float = float(e.get("importance", 0)) * float(rcfg.get("importance_weight", 1.0))
			sc += float(now_day - int(e.get("world_time", 0))) * float(rcfg.get("recency_weight", 0.02)) * -1.0
			if q_event_type != "" and str(e.get("event_type", "")) == q_event_type:
				sc += float(rcfg.get("event_type_bonus", 8.0))
			if q_tag != "" and typeof(e.get("tags", [])) == TYPE_ARRAY and (e.get("tags", []) as Array).has(q_tag):
				sc += float(rcfg.get("tag_bonus", 10.0))
			var copy: Dictionary = e.duplicate(true)
			copy["layer"] = "important"
			copy["score"] = sc
			scored.append(copy)

	if include_recent:
		for raw in character.memories:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var r: Dictionary = raw
			var eid := str(r.get("event_id", ""))
			if eid != "" and seen_event_ids.has(eid):
				continue
			# 近期层结构基础字段：从真实事件补全地点/参与者/重要度用于过滤
			var ev: Dictionary = {}
			if world != null and eid != "":
				ev = _find_event_by_id(world, eid)
			var r_event_type := str(r.get("event_type", ""))
			var r_time := int(r.get("world_time", 0))
			var r_text := str(r.get("text", ""))
			var r_location := str(ev.get("location_id", "")) if not ev.is_empty() else ""
			var r_participants = ev.get("participants", []) if not ev.is_empty() else []
			var r_imp := _importance_for(r_event_type)
			if target_event_id != "" and eid != target_event_id:
				continue
			if q_event_type != "" and r_event_type != q_event_type:
				continue
			if typeof(q_event_types) == TYPE_ARRAY and q_event_types.size() > 0 and not q_event_types.has(r_event_type):
				continue
			if q_location != "" and r_location != q_location:
				continue
			if q_participant != "" and typeof(r_participants) == TYPE_ARRAY and not r_participants.has(q_participant):
				continue
			if q_keyword != "" and r_text.find(q_keyword) < 0:
				continue
			if r_time < time_from or r_time > time_to or r_imp < min_imp:
				continue
			if q_tag != "":
				var tags := _tags_for({"event_type": r_event_type, "state_changes": ev.get("state_changes", {}) if not ev.is_empty() else {}})
				if not tags.has(q_tag):
					continue
			var sc2: float = float(r_imp) * float(rcfg.get("importance_weight", 1.0)) - float(now_day - r_time) * float(rcfg.get("recency_weight", 0.02)) - 2.0
			scored.append({
				"memory_id": "recent_%s_%s" % [character.character_id, eid if eid != "" else str(r_time)],
				"character_id": character.character_id,
				"event_id": eid,
				"world_time": r_time,
				"event_type": r_event_type,
				"text": r_text,
				"importance": r_imp,
				"tags": _tags_for({"event_type": r_event_type, "state_changes": ev.get("state_changes", {}) if not ev.is_empty() else {}}),
				"participants": r_participants.duplicate() if typeof(r_participants) == TYPE_ARRAY else [],
				"location_id": r_location,
				"layer": "recent",
				"score": sc2,
			})

	scored.sort_custom(func(a, b):
		if float(a.get("score", 0.0)) == float(b.get("score", 0.0)):
			if int(a.get("world_time", 0)) == int(b.get("world_time", 0)):
				return str(a.get("memory_id", "")) < str(b.get("memory_id", ""))
			return int(a.get("world_time", 0)) > int(b.get("world_time", 0))
		return float(a.get("score", 0.0)) > float(b.get("score", 0.0))
	)
	if scored.size() > limit:
		scored.resize(limit)
	return scored

static func _match_structured(e: Dictionary, ev_id: String, qtype: String, qtypes, loc: String, participant: String, tag: String, tags, keyword: String, t_from: int, t_to: int, min_imp: int) -> bool:
	if ev_id != "" and str(e.get("event_id", "")) != ev_id:
		return false
	if qtype != "" and str(e.get("event_type", "")) != qtype:
		return false
	if typeof(qtypes) == TYPE_ARRAY and qtypes.size() > 0 and not qtypes.has(str(e.get("event_type", ""))):
		return false
	if loc != "" and str(e.get("location_id", "")) != loc:
		return false
	if participant != "":
		var parts = e.get("participants", [])
		if typeof(parts) != TYPE_ARRAY or not parts.has(participant):
			return false
	if keyword != "" and str(e.get("text", "")).find(keyword) < 0:
		return false
	if int(e.get("world_time", 0)) < t_from or int(e.get("world_time", 0)) > t_to:
		return false
	if int(e.get("importance", 0)) < min_imp:
		return false
	if tag != "":
		var etags = e.get("tags", [])
		if typeof(etags) != TYPE_ARRAY or not etags.has(tag):
			return false
	if typeof(tags) == TYPE_ARRAY and tags.size() > 0:
		var etags2 = e.get("tags", [])
		if typeof(etags2) != TYPE_ARRAY:
			return false
		for t in tags:
			if not etags2.has(str(t)):
				return false
	return true

static func _find_event_by_id(world: WorldInstance, event_id: String) -> Dictionary:
	for i in range(world.event_history.size() - 1, -1, -1):
		var ev = world.event_history[i]
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_id", "")) == event_id:
			return ev
	return {}

## 供 AI 决策/对话 prompt 使用的结构化记忆上下文。
static func get_context_for_ai(character: CharacterInstance, world: WorldInstance, limit: int = 8) -> Array:
	var retrieved := retrieve(character, {"limit": limit, "world_time": world.world_time if world != null else 0}, world)
	var out: Array = []
	for m in retrieved:
		out.append({
			"event_id": str(m.get("event_id", "")),
			"event_type": str(m.get("event_type", "")),
			"world_time": int(m.get("world_time", 0)),
			"importance": int(m.get("importance", 0)),
			"tags": (m.get("tags", []) as Array).duplicate() if typeof(m.get("tags", [])) == TYPE_ARRAY else [],
			"location_id": str(m.get("location_id", "")),
			"text": str(m.get("text", "")),
			"layer": str(m.get("layer", "")),
		})
	return out

## 生成/更新人生摘要（规则或经校验的 AI 摘要），不删除或替代事件/重要记忆。
static func summarize_character(world: WorldInstance, character: CharacterInstance, force: bool = false, ai_text: String = "") -> String:
	if world == null or character == null:
		return ""
	var day := int(world.world_time)
	var interval := summary_interval_days()
	if not force and ai_text == "" and interval > 0 and character.life_summary_day >= 0 and day - character.life_summary_day < interval:
		return character.life_summary
	var max_chars := maxi(80, int(get_config().get("summary_max_chars", 600)))
	var summary := ""
	if ai_text.strip_edges() != "":
		summary = ai_text.strip_edges().substr(0, max_chars)
	else:
		var items: Array = []
		for raw in character.important_memories:
			if typeof(raw) == TYPE_DICTIONARY:
				items.append(raw)
		items.sort_custom(func(a, b):
			if int(a.get("importance", 0)) == int(b.get("importance", 0)):
				return int(a.get("world_time", 0)) > int(b.get("world_time", 0))
			return int(a.get("importance", 0)) > int(b.get("importance", 0))
		)
		var highlights: Array = []
		for i in range(mini(4, items.size())):
			var text := str(items[i].get("text", ""))
			if text.length() > 42:
				text = text.substr(0, 42) + "…"
			highlights.append(text)
		var recent_texts: Array = []
		for i in range(maxi(0, character.memories.size() - 2), character.memories.size()):
			var m = character.memories[i]
			if typeof(m) == TYPE_DICTIONARY:
				var t := str(m.get("text", ""))
				if t.length() > 30:
					t = t.substr(0, 30) + "…"
				recent_texts.append(t)
		summary = "【%s·第%d日】%s（%s）重要记忆 %d 条" % [world.name if world != null else "世界", day, character.name, LifeSimulation.get_life_stage_label(character), items.size()]
		if highlights.size() > 0:
			summary += "；要事：" + "；".join(highlights)
		if recent_texts.size() > 0:
			summary += "。近况：" + "；".join(recent_texts)
		if summary.length() > max_chars:
			summary = summary.substr(0, max_chars - 1) + "…"
	character.life_summary = summary
	character.life_summary_day = day
	return summary

## 周期摘要（世界日推进时按间隔调用）。
static func summarize_all(world: WorldInstance, force: bool = false) -> int:
	if world == null:
		return 0
	var count := 0
	var day := int(world.world_time)
	var interval := summary_interval_days()
	if not force and interval > 0 and day % interval != 0:
		return 0
	for c in world.characters:
		if c is CharacterInstance:
			var before: int = int(c.life_summary_day)
			summarize_character(world, c, force)
			if int(c.life_summary_day) != before:
				count += 1
	return count
