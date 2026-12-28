class_name RelationshipManager
extends RefCounted
## 人物关系管理器：有方向的关系记录、合法变化规则、标签判定。
## 关系只由真实互动、共同事件、师承/阵营等程序化来源改变；叙事文本不直接修改关系数值。
## 配置来源：data/social.json（可在运行时重载）。

const CONFIG_PATH := "res://data/social.json"
const MIN_VALUE := -100
const MAX_VALUE := 100
const MIN_FAMILIARITY := 0
const MAX_FAMILIARITY := 100
const TAG_FRIEND := "朋友"
const TAG_LOVER := "恋人"
const TAG_COMPETITOR := "竞争者"
const TAG_ENEMY := "仇敌"
const TAG_BENEFACTOR := "恩人"
const TAG_MASTER_DISCIPLE := "师徒"
const TAG_SAME_SECT := "同门"
const TAG_FAMILY := "家人"
const TAG_STRANGER := "陌生人"
const INTERACTION_TYPES := ["chat", "consult", "gift", "help", "trade", "refuse", "argue", "apprentice", "befriend"]

static var _config_cache: Dictionary = {}

static func get_config() -> Dictionary:
	if _config_cache.is_empty():
		_config_cache = load_json(CONFIG_PATH, {})
	return _config_cache

static func reload_config() -> void:
	_config_cache = load_json(CONFIG_PATH, {})

static func load_json(path: String, fallback) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed != null else fallback

static func rel_cfg() -> Dictionary:
	var cfg := get_config()
	var r = cfg.get("relationship", {})
	return r if typeof(r) == TYPE_DICTIONARY else {}

static func make_record(source_id: String, target_id: String, familiarity: int = 0, affection: int = 0, trust: int = 0, respect: int = 0, hostility: int = 0, tags: Array = [], shared: Array = [], last_day: int = 0) -> Dictionary:
	var record := {
		"source_character_id": source_id,
		"target_character_id": target_id,
		"familiarity": clampi(familiarity, MIN_FAMILIARITY, MAX_FAMILIARITY),
		"affection": clampi(affection, MIN_VALUE, MAX_VALUE),
		"trust": clampi(trust, MIN_VALUE, MAX_VALUE),
		"respect": clampi(respect, MIN_VALUE, MAX_VALUE),
		"hostility": clampi(hostility, MIN_VALUE, MAX_VALUE),
		"relationship_tags": [],
		"shared_event_ids": [],
		"last_interaction_day": last_day,
	}
	for t in tags:
		record["relationship_tags"].append(str(t))
	for e in shared:
		record["shared_event_ids"].append(str(e))
	if record["relationship_tags"].is_empty() and not _record_has_bond(record):
		record["relationship_tags"].append(TAG_STRANGER)
	return record

static func _record_has_bond(record: Dictionary) -> bool:
	if record.is_empty():
		return false
	if int(record.get("familiarity", 0)) > 0:
		return true
	for key in ["affection", "trust", "respect", "hostility"]:
		if absi(int(record.get(key, 0))) > 0:
			return true
	if typeof(record.get("shared_event_ids", [])) == TYPE_ARRAY and not (record.get("shared_event_ids", []) as Array).is_empty():
		return true
	return int(record.get("last_interaction_day", 0)) > 0

static func ensure_record(world, source_id: String, target_id: String) -> Dictionary:
	if world == null or source_id == target_id or target_id == "":
		return {}
	var source = world.get_character(source_id)
	if source == null:
		return {}
	if source.relations.has(target_id) and typeof(source.relations[target_id]) == TYPE_DICTIONARY:
		return source.relations[target_id]
	var legacy_aff: int = int(source.relationships.get(target_id, 0))
	var record := make_record(source_id, target_id, mini(30, absi(legacy_aff)), legacy_aff, maxi(0, legacy_aff), maxi(0, legacy_aff / 2), maxi(0, -legacy_aff))
	source.relations[target_id] = record
	if not source.relationship_ids.has(target_id):
		source.relationship_ids.append(target_id)
	if not source.known_characters.has(target_id):
		source.known_characters.append(target_id)
	if not source.relationships.has(target_id):
		source.relationships[target_id] = legacy_aff
	return record

static func get_record(world, source_id: String, target_id: String) -> Dictionary:
	var source = world.get_character(source_id) if world != null else null
	if source == null:
		return {}
	if source.relations.has(target_id) and typeof(source.relations[target_id]) == TYPE_DICTIONARY:
		return source.relations[target_id]
	return {}

static func has_tag(world, source_id: String, target_id: String, tag: String) -> bool:
	var rec := get_record(world, source_id, target_id)
	return not rec.is_empty() and rec.get("relationship_tags", []).has(tag)

static func _sync_mirror(character, target_id: String) -> void:
	if character == null:
		return
	var rec: Dictionary = character.relations.get(target_id, {})
	if rec.is_empty():
		return
	character.relationships[target_id] = int(rec.get("affection", 0))
	if not character.relationship_ids.has(target_id):
		character.relationship_ids.append(target_id)
	if not character.known_characters.has(target_id):
		character.known_characters.append(target_id)

static func can_romance(a: CharacterInstance, b: CharacterInstance) -> bool:
	return a != null and b != null and a != b and a.resolved_gender() != b.resolved_gender()

# 加载旧世界时仅移除不符合配对条件的当前情缘与恋人标签，保留好感、共同经历和其他关系。
static func repair_romances(world: WorldInstance) -> void:
	for person in world.characters:
		if not person is CharacterInstance:
			continue
		var key: String = "romance_" + person.character_id
		var state = world.world_flags.get(key)
		if state is Dictionary and not can_romance(person, world.get_character(str(state.get("partner_id", "")))):
			world.world_flags.erase(key)
		for target_id in person.relations:
			var rec = person.relations[target_id]
			if not rec is Dictionary:
				continue
			var tags = rec.get("relationship_tags")
			if tags is Array and TAG_LOVER in tags and not can_romance(person, world.get_character(str(target_id))):
				while TAG_LOVER in tags:
					tags.erase(TAG_LOVER)

static func add_tag(world, source_id: String, target_id: String, tag: String) -> bool:
	if tag == TAG_LOVER and not can_romance(world.get_character(source_id), world.get_character(target_id)):
		return false
	var rec := ensure_record(world, source_id, target_id)
	if rec.is_empty():
		return false
	var tags: Array = rec["relationship_tags"]
	if not tags.has(tag):
		tags.append(tag)
	if tag != TAG_STRANGER:
		tags.erase(TAG_STRANGER)
	var source = world.get_character(source_id)
	_sync_mirror(source, target_id)
	return true

static func remove_tag(world, source_id: String, target_id: String, tag: String) -> bool:
	var rec := get_record(world, source_id, target_id)
	if rec.is_empty():
		return false
	var tags: Array = rec["relationship_tags"]
	tags.erase(tag)
	if tags.is_empty() and not _record_has_bond(rec):
		tags.append(TAG_STRANGER)
	var source = world.get_character(source_id)
	_sync_mirror(source, target_id)
	return true

## 依据当前数值刷新自动标签（朋友/恋人/竞争者/仇敌/陌生人/同门）。
static func refresh_tags(world, source_id: String, target_id: String) -> Dictionary:
	var rec := ensure_record(world, source_id, target_id)
	if rec.is_empty():
		return {}
	var thresholds: Dictionary = rel_cfg().get("tag_thresholds", {})
	var tags: Array = rec["relationship_tags"]
	var auto_remove := [TAG_FRIEND, TAG_LOVER, TAG_COMPETITOR, TAG_ENEMY, TAG_STRANGER, TAG_SAME_SECT]
	for t in auto_remove:
		if tags.has(t):
			tags.erase(t)
	var f_th: Dictionary = thresholds.get(TAG_FRIEND, {"affection": 35, "trust": 20, "familiarity": 20})
	if int(rec.get("affection", 0)) >= int(f_th.get("affection", 35)) and int(rec.get("trust", 0)) >= int(f_th.get("trust", 20)) and int(rec.get("familiarity", 0)) >= int(f_th.get("familiarity", 20)):
		tags.append(TAG_FRIEND)
	var l_th: Dictionary = thresholds.get(TAG_LOVER, {"affection": 75, "trust": 55, "familiarity": 50})
	if int(rec.get("affection", 0)) >= int(l_th.get("affection", 75)) and int(rec.get("trust", 0)) >= int(l_th.get("trust", 55)) and int(rec.get("familiarity", 0)) >= int(l_th.get("familiarity", 50)):
		if can_romance(world.get_character(source_id), world.get_character(target_id)):
			tags.append(TAG_LOVER)
	if int(rec.get("hostility", 0)) >= 45:
		tags.append(TAG_ENEMY)
	elif int(rec.get("hostility", 0)) >= 20 and int(rec.get("respect", 0)) >= 15:
		tags.append(TAG_COMPETITOR)
	# 同门：同阵营自动标签
	var source = world.get_character(source_id)
	var target = world.get_character(target_id)
	if source != null and target != null and source.faction_id != "" and source.faction_id == target.faction_id:
		tags.append(TAG_SAME_SECT)
	# “陌生人”只用于确实没有任何关系记录的空白记录；已有关系数值、共同事件或任何标签时不再混入。
	if tags.is_empty() and not _record_has_bond(rec):
		tags.append(TAG_STRANGER)
	_sync_mirror(source, target_id)
	return rec

static func _clamp_value(value: int, min_value: int) -> int:
	return clampi(value, min_value, MAX_VALUE)

## 执行一次合法互动，返回 {ok, reason, interaction, forward, reverse, event_id}。
## 调用方负责实际资源/物品转移、事件记录等；这里只处理关系变化及其标签。
static func apply_interaction(world, source_id: String, target_id: String, interaction_type: String, context: Dictionary = {}) -> Dictionary:
	if world != null:
		world.profile_inc("relationship_apply_interaction_calls")
	var result := {"ok": false, "reason": "", "interaction": interaction_type, "source_id": source_id, "target_id": target_id, "forward": {}, "reverse": {}}
	if world == null:
		result["reason"] = "无效世界"
		return result
	var source = world.get_character(source_id)
	var target = world.get_character(target_id)
	if source == null or target == null:
		result["reason"] = "人物不存在"
		return result
	if not source.alive or not target.alive:
		result["reason"] = "人物已死亡"
		return result
	if source_id == target_id:
		result["reason"] = "不能与自己互动"
		return result
	var interactions: Dictionary = rel_cfg().get("interactions", {})
	if not interactions.has(interaction_type):
		result["reason"] = "未注册的互动类型"
		return result
	var rule: Dictionary = interactions[interaction_type]
	# 互动前置条件
	if rule.has("requires"):
		var req: Dictionary = rule["requires"]
		var fwd := ensure_record(world, source_id, target_id)
		if int(fwd.get("affection", 0)) < int(req.get("min_affection", -100)) or int(fwd.get("familiarity", 0)) < int(req.get("min_familiarity", 0)):
			result["reason"] = "关系条件未满足"
			return result
	if interaction_type == "apprentice":
		# 传道者（source）应比学习者（target）境界更高，或 context 指定 source 为师父、target 为弟子
		var master_id := source_id
		var disciple_id := target_id
		if context.get("master_id", "") != "":
			master_id = str(context["master_id"])
			disciple_id = str(context["target_id"] if context.has("target_id") else target_id)
			if master_id == source_id:
				disciple_id = target_id
		var master = world.get_character(master_id)
		var disciple = world.get_character(disciple_id)
		if master == null or disciple == null or master == disciple:
			result["reason"] = "拜师对象无效"
			return result
		if master.realm <= disciple.realm:
			result["reason"] = "师父境界必须高于弟子"
			return result
		if disciple.master_id != "":
			result["reason"] = "对方已有师父"
			return result
		if master.apprentices.has(disciple_id):
			result["reason"] = "已是师徒关系"
			return result
		# 归一为 弟子->师父 的 forward 计算
		source_id = disciple_id
		target_id = master_id
		source = disciple
		target = master
		result["source_id"] = source_id
		result["target_id"] = target_id
	var forward := ensure_record(world, source_id, target_id)
	var reverse := ensure_record(world, target_id, source_id)
	var scale_f := 1.0
	var scale_r: float = float(rule.get("reverse_scale", 0.7))
	if not context.has("ignore_personality"):
		var traits_src: Dictionary = source.personality_traits if typeof(source.personality_traits) == TYPE_DICTIONARY else {}
		var traits_tgt: Dictionary = target.personality_traits if typeof(target.personality_traits) == TYPE_DICTIONARY else {}
		# 重情者更容易产生好感/信任变化，冷漠者较难
		scale_f *= 1.0 + float(traits_src.get("warmth", 0)) / 400.0
		scale_r *= 1.0 + float(traits_tgt.get("warmth", 0)) / 400.0
	var keys := ["familiarity", "affection", "trust", "respect", "hostility"]
	var fwd_changes := {}
	var rev_changes := {}
	for key in keys:
		if not rule.has(key):
			continue
		var raw: int = int(rule[key])
		var f_delta: int = int(round(float(raw) * scale_f))
		if raw != 0 and f_delta == 0:
			f_delta = 1 if raw > 0 else -1
		if f_delta != 0:
			if key == "familiarity":
				forward[key] = clampi(int(forward.get(key, 0)) + f_delta, MIN_FAMILIARITY, MAX_FAMILIARITY)
			else:
				forward[key] = _clamp_value(int(forward.get(key, 0)) + f_delta, MIN_VALUE)
			fwd_changes[key] = f_delta
		var r_delta: int = int(round(float(raw) * scale_r * 0.7))
		if raw != 0 and r_delta == 0:
			r_delta = 1 if raw > 0 else -1
		if r_delta != 0:
			if key == "familiarity":
				reverse[key] = clampi(int(reverse.get(key, 0)) + r_delta, MIN_FAMILIARITY, MAX_FAMILIARITY)
			else:
				reverse[key] = _clamp_value(int(reverse.get(key, 0)) + r_delta, MIN_VALUE)
			rev_changes[key] = r_delta
	forward["last_interaction_day"] = int(world.world_time)
	reverse["last_interaction_day"] = int(world.world_time)
	var event_id := str(context.get("event_id", ""))
	if event_id != "":
		if not forward["shared_event_ids"].has(event_id):
			forward["shared_event_ids"].append(event_id)
		if not reverse["shared_event_ids"].has(event_id):
			reverse["shared_event_ids"].append(event_id)
	# 先按数值刷新自动标签，再应用本次互动的显式标签（避免显式标签被自动刷新移除）
	refresh_tags(world, source_id, target_id)
	refresh_tags(world, target_id, source_id)
	if rule.has("set_tag"):
		add_tag(world, source_id, target_id, str(rule["set_tag"]))
		add_tag(world, target_id, source_id, str(rule["set_tag"]))
	if rule.has("tag_receiver_owes"):
		# target 接受 source 的恩惠，因此 target -> source 带“恩人”标签
		add_tag(world, target_id, source_id, str(rule["tag_receiver_owes"]))
	if interaction_type == "apprentice":
		source.master_id = target_id
		if not target.apprentices.has(source_id):
			target.apprentices.append(source_id)
		add_tag(world, source_id, target_id, TAG_MASTER_DISCIPLE)
		add_tag(world, target_id, source_id, TAG_MASTER_DISCIPLE)
	_sync_mirror(source, target_id)
	_sync_mirror(target, source_id)
	result["ok"] = true
	result["forward"] = fwd_changes
	result["reverse"] = rev_changes
	result["event_id"] = event_id
	result["forward_tags"] = forward["relationship_tags"].duplicate()
	result["reverse_tags"] = reverse["relationship_tags"].duplicate()
	if interaction_type == "apprentice":
		result["master_id"] = target_id
		result["disciple_id"] = source_id
	return result

## 事件产生的直接关系变化（仍需经由程序规则和范围限制）。
static func apply_directed_delta(world, source_id: String, target_id: String, deltas: Dictionary, event_id: String = "", tags_add: Array = [], tags_remove: Array = []) -> Dictionary:
	var rec := ensure_record(world, source_id, target_id)
	if rec.is_empty():
		return {}
	var applied := {}
	for key in ["familiarity", "affection", "trust", "respect", "hostility"]:
		if not deltas.has(key):
			continue
		var delta: int = int(deltas[key])
		if delta == 0:
			continue
		var new_value: int
		if key == "familiarity":
			new_value = clampi(int(rec.get(key, 0)) + delta, MIN_FAMILIARITY, MAX_FAMILIARITY)
		else:
			new_value = clampi(int(rec.get(key, 0)) + delta, MIN_VALUE, MAX_VALUE)
		applied[key] = new_value - int(rec.get(key, 0))
		rec[key] = new_value
	if event_id != "" and not rec["shared_event_ids"].has(event_id):
		rec["shared_event_ids"].append(event_id)
	for t in tags_add:
		if not rec["relationship_tags"].has(str(t)):
			rec["relationship_tags"].append(str(t))
	for t in tags_remove:
		rec["relationship_tags"].erase(str(t))
	rec["last_interaction_day"] = int(world.world_time)
	refresh_tags(world, source_id, target_id)
	var source = world.get_character(source_id)
	_sync_mirror(source, target_id)
	return applied

static func relative_label(record: Dictionary) -> String:
	if record.is_empty():
		return "陌生"
	var tags: Array = record.get("relationship_tags", [])
	var priority := [TAG_LOVER, TAG_FAMILY, TAG_MASTER_DISCIPLE, TAG_BENEFACTOR, TAG_FRIEND, TAG_ENEMY, TAG_COMPETITOR, TAG_SAME_SECT, TAG_STRANGER]
	for t in priority:
		if tags.has(t):
			return t
	if _record_has_bond(record):
		return "相识"
	return "陌生"

static func pair_summary(world, source_id: String, target_id: String) -> Dictionary:
	var rec := get_record(world, source_id, target_id)
	if rec.is_empty():
		return {}
	return {
		"target_id": target_id,
		"familiarity": int(rec.get("familiarity", 0)),
		"affection": int(rec.get("affection", 0)),
		"trust": int(rec.get("trust", 0)),
		"respect": int(rec.get("respect", 0)),
		"hostility": int(rec.get("hostility", 0)),
		"tags": rec.get("relationship_tags", []).duplicate(),
		"label": relative_label(rec),
		"last_interaction_day": int(rec.get("last_interaction_day", 0)),
		"shared_event_ids": rec.get("shared_event_ids", []).duplicate(),
	}

## 为已生成/迁移的人物补齐关系记录（只依据各自已有的真实关系字段，不捏造反向数值）。
static func initialize_world_relations(world) -> void:
	if world == null:
		return
	for c in world.characters:
		if not c.alive:
			continue
		# 旧存档仅有人物 relationships 时，转换为该人物对外的单向关系记录
		for tid in c.relationships.keys():
			ensure_record(world, c.character_id, str(tid))
		for tid in c.relations.keys():
			refresh_tags(world, c.character_id, str(tid))
		for tid in c.relations.keys():
			_sync_mirror(c, str(tid))
