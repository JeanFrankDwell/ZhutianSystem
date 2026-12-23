class_name StoryManager
extends RefCounted
## 《最后一渡》章节剧情的触发、分支结果程序化执行与后续事件。
## 不绑定任何特定宿主：任意存活人物（优先柳溪村/清平镇）都可成为主角；其余存活人物作为受困者参与。
## 所有数值与关系变化均由 DecisionManager 校验后程序化执行；AI 仅可参与表达/建议/旁白。

const CONFIG_PATH := "res://data/story_events.json"
static var _cfg_cache: Dictionary = {}

static func get_config() -> Dictionary:
	if _cfg_cache.is_empty():
		_cfg_cache = _load_json(CONFIG_PATH, {})
	return _cfg_cache

static func reload_config() -> void:
	_cfg_cache = _load_json(CONFIG_PATH, {})

static func _load_json(path: String, fallback) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed != null else fallback

static func get_story_cfg(story_id: String = "last_ferry") -> Dictionary:
	var stories = get_config().get("stories", {})
	if typeof(stories) != TYPE_DICTIONARY:
		return {}
	var s = stories.get(story_id, {})
	return s if typeof(s) == TYPE_DICTIONARY else {}

static func get_last_ferry_state(world) -> Dictionary:
	if world == null or typeof(world.story_state) != TYPE_DICTIONARY:
		return {}
	var st = world.story_state.get("last_ferry", {})
	return st if typeof(st) == TYPE_DICTIONARY else {}

static func can_trigger_last_ferry(world) -> String:
	if world == null:
		return "无效世界"
	var cfg := get_story_cfg("last_ferry")
	if cfg.is_empty():
		return "剧情配置缺失"
	var cond: Dictionary = cfg.get("trigger_conditions", {}) if typeof(cfg.get("trigger_conditions", {})) == TYPE_DICTIONARY else {}
	var min_day: int = int(cond.get("min_world_day", 2))
	if int(world.world_time) < min_day:
		return "世界日不足"
	var alive_count := 0
	for c in world.characters:
		if c is CharacterInstance and c.alive:
			alive_count += 1
	if alive_count < int(cond.get("min_alive", 2)):
		return "存活人物不足两人"
	var prev := get_last_ferry_state(world)
	if not prev.is_empty():
		var cooldown: int = int(cfg.get("cooldown_days", cond.get("cooldown_days", 120)))
		if int(world.world_time) - int(prev.get("last_day", 0)) < cooldown:
			return "剧情冷却中"
	return ""

static func _select_actor_and_beneficiary(world) -> Array:
	var village_chars: Array = []
	var town_chars: Array = []
	var all_alive: Array = []
	for c in world.characters:
		if not (c is CharacterInstance) or not c.alive:
			continue
		all_alive.append(c)
		if world.is_region_type(c.location_id, "village"):
			village_chars.append(c)
		elif world.is_region_type(c.location_id, "town"):
			town_chars.append(c)
	var pool: Array = village_chars if not village_chars.is_empty() else (town_chars if not town_chars.is_empty() else all_alive)
	if pool.is_empty():
		return []
	# 确定性：优先修行境界低/高？不绑定宿主：按 ID 排序取首位
	pool.sort_custom(func(a, b): return a.character_id < b.character_id)
	var actor: CharacterInstance = pool[0]
	var beneficiary: CharacterInstance = null
	for c in all_alive:
		if c.character_id != actor.character_id:
			beneficiary = c
			break
	if beneficiary == null:
		return []
	# 让受困者位于同一渡口区域，便于事件叙事与位置条件（程序设置，参与者真实存在）
	beneficiary.location_id = actor.location_id
	return [actor, beneficiary]

## 强制/尝试触发《最后一渡》（forced=true 时跳过概率，但必须满足世界条件与冷却）。
static func try_trigger_last_ferry(world, ctx: Dictionary = {}, forced: bool = false, rng: RandomNumberGenerator = null) -> Dictionary:
	var reason := can_trigger_last_ferry(world)
	if reason != "":
		return {"ok": false, "reason": reason}
	var cfg := get_story_cfg("last_ferry")
	if not forced:
		var prob: float = float(cfg.get("probability", 0.35))
		if rng == null:
			rng = world.make_rng()
		if rng.randf() > prob:
			return {"ok": false, "reason": "未触发概率"}
	var pair := _select_actor_and_beneficiary(world)
	if pair.size() < 2:
		return {"ok": false, "reason": "缺少参与者"}
	var actor: CharacterInstance = pair[0]
	var beneficiary: CharacterInstance = pair[1]
	var dm = ctx.get("decision_manager", null)
	if dm == null:
		return {"ok": false, "reason": "缺少决策管理器"}
	var prev := get_last_ferry_state(world)
	var run_index: int = int(prev.get("count", 0)) + 1
	var context := {
		"story_id": "last_ferry",
		"beneficiary_id": beneficiary.character_id,
		"run_index": run_index,
		"location_id": actor.location_id,
		"narrative_template": str(cfg.get("narrative_template", "")),
	}
	var decision: Dictionary = dm.create_decision(world, actor, "last_ferry", context, ctx)
	if decision.is_empty():
		return {"ok": false, "reason": "无法创建剧情决策"}
	return {"ok": true, "reason": "", "decision_id": str(decision.get("decision_id", "")), "actor_id": actor.character_id, "beneficiary_id": beneficiary.character_id, "decision": decision}

## 每日：结算已到期的后续事件，并在满足条件时尝试触发可重复体验的《最后一渡》。
static func on_world_day(world, template, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> Array:
	var results: Array = []
	if world == null:
		return results
	var follow_ups = world.story_state.get("last_ferry_followups", []) if typeof(world.story_state) == TYPE_DICTIONARY else []
	if typeof(follow_ups) == TYPE_ARRAY:
		for fu in follow_ups:
			if typeof(fu) != TYPE_DICTIONARY or bool(fu.get("resolved", false)):
				continue
			if int(world.world_time) < int(fu.get("day", 0)):
				continue
			_resolve_follow_up(world, fu, template, ctx)
			fu["resolved"] = true
			results.append({"type": "follow_up", "outcome": str(fu.get("outcome", ""))})
	var trig := try_trigger_last_ferry(world, ctx, false, rng)
	if bool(trig.get("ok", false)):
		results.append({"type": "last_ferry_triggered", "decision_id": str(trig.get("decision_id", ""))})
	return results

static func _resolve_follow_up(world, fu: Dictionary, template, ctx: Dictionary) -> void:
	var actor: CharacterInstance = world.get_character(str(fu.get("actor_id", "")))
	var beneficiary: CharacterInstance = world.get_character(str(fu.get("beneficiary_id", "")))
	var outcome := str(fu.get("outcome", "left"))
	var state_changes: Dictionary = {"outcome": outcome, "run_index": int(fu.get("run_index", 0)), "follow_up_day": int(world.world_time)}
	var suffix := ""
	var participants: Array = []
	if actor != null:
		participants.append(actor.character_id)
	if beneficiary != null:
		participants.append(beneficiary.character_id)
	match outcome:
		"saved":
			if actor != null and actor.alive:
				actor.add_item("ferry_seal", 1)
				state_changes["item_gained"] = "ferry_seal"
				if beneficiary != null and beneficiary.alive:
					RelationshipManager.apply_directed_delta(world, beneficiary.character_id, actor.character_id, {"trust": 4, "affection": 4, "respect": 3}, "", [], [])
			suffix = "受困者感念救命之恩，将渡印机缘郑重相赠"
		"resource":
			if actor != null and actor.alive:
				actor.add_item("ferry_seal", 1)
				state_changes["item_gained"] = "ferry_seal"
				if beneficiary != null and beneficiary.alive:
					RelationshipManager.apply_directed_delta(world, beneficiary.character_id, actor.character_id, {"trust": 3, "respect": 3}, "", [], [])
			suffix = "受助者渡过难关，与恩人分享渡印机缘"
		"seal":
			if actor != null and actor.alive:
				actor.reputation = maxi(0, int(actor.reputation) - 5)
				state_changes["reputation_change"] = -5
			if beneficiary != null and beneficiary.alive and actor != null:
				RelationshipManager.apply_directed_delta(world, beneficiary.character_id, actor.character_id, {"hostility": 5, "affection": -3, "trust": -2}, "", [], [])
			suffix = "渡口争执传开，争夺渡印的代价开始显现"
		_:
			suffix = "渡口风浪渐息，机缘各自散去"
	var em = ctx.get("event_manager", null)
	if em != null and not participants.is_empty():
		em.record_event(world, "last_ferry_followup", participants, str(fu.get("location_id", "")), state_changes, {
			"character_name": actor.name if actor != null else "无名",
			"other_name": beneficiary.name if beneficiary != null else "无名",
			"narrative_suffix": suffix,
		}, template if template is WorldDefinition else null)
