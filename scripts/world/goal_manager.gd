class_name GoalManager
extends RefCounted
## 人物目标管理器（长期 / 短期）。
## 目标拥有明确的可由程序校验的完成条件；完成、失败、放弃、替换均由真实状态判定。
## LLM / 叙事文本不能直接判定目标完成。

const CONFIG_PATH := "res://data/goals.json"
const MAX_ACTIVE_SHORT_GOALS := 3

static var _config_cache: Dictionary = {}

static func get_config() -> Dictionary:
	if _config_cache.is_empty():
		_config_cache = _load_json(CONFIG_PATH, {})
	return _config_cache

static func reload_config() -> void:
	_config_cache = _load_json(CONFIG_PATH, {})

static func _load_json(path: String, fallback) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed != null else fallback

static func _finalize_goal_id(character, goal: Dictionary, layer: String) -> void:
	if str(goal.get("goal_id", "")) != "":
		return
	var base := ("l_" if layer == "long" else "s_") + str(character.character_id) + "_" + str(goal.get("type", "goal"))
	var arr: Array = character.long_term_goals if layer == "long" else character.short_term_goals
	var n := 0
	for g in arr:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("goal_id", "")).begins_with(base + "_"):
			n += 1
	goal["goal_id"] = base + "_" + str(n + 1)

static func _find_def(layer: String, type: String) -> Dictionary:
	var cfg := get_config()
	var section: Dictionary = cfg.get("short_term_goals" if layer == "short" else "long_term_goals", {})
	for key in section:
		if str(section[key].get("type", key)) == type:
			return section[key]
	return {}

static func make_goal(layer: String, type: String, world_time: int, params: Dictionary = {}, character_id: String = "") -> Dictionary:
	var def := _find_def(layer, type)
	if def.is_empty():
		return {}
	var merged_params: Dictionary = {}
	var defaults = def.get("default_params", {})
	if typeof(defaults) == TYPE_DICTIONARY:
		merged_params.merge(defaults, false)
	merged_params.merge(params, true)
	var goal := {
		"goal_id": "",
		"layer": layer,
		"type": type,
		"text": str(def.get("text", type)),
		"description": str(def.get("description", "")),
		"state": "active",
		"created_day": world_time,
		"completed_day": -1,
		"deadline_day": -1,
		"reason": "",
		"params": merged_params,
		"progress": 0,
	}
	var duration_days: int = int(def.get("duration_days", 0))
	if layer == "short" and duration_days > 0:
		goal["deadline_day"] = world_time + duration_days
	if type == "breakthrough_once" or type == "breakthrough_higher":
		goal["target_realm"] = int(merged_params.get("target_realm", 1))
	if type == "visit_region":
		goal["target_region_id"] = str(merged_params.get("target_region_id", ""))
		if goal["target_region_id"] == "":
			# 选择第一个尚未到访的常规区域
			goal["target_region_id"] = "cultivation_area"
		if str(goal["text"]).find("{target_region") >= 0 or str(goal["description"]).find("{target_region") >= 0:
			goal["text"] = "前往指定区域"
			goal["description"] = "前往目标区域。"
	if type == "improve_relation":
		goal["target_id"] = str(merged_params.get("target_id", ""))
		goal["text"] = "与指定人物改善关系"
		goal["description"] = "通过互动提升与对方的好感。"
	if type == "obtain_pill":
		goal["text"] = "获得修炼丹药"
		goal["description"] = "获得至少 %d 枚聚气丹。" % int(merged_params.get("amount", 1))
	if type == "gather_herb":
		goal["text"] = "采集灵草"
		goal["description"] = "获得至少 2 份灵草。"
	if type == "earn_stones":
		goal["text"] = "积攒灵石"
		goal["description"] = "获得至少 3 枚灵石。"
	return goal

static func initialize_goals(character, world_time: int) -> void:
	if character == null:
		return
	# 长期目标：从模板 personal_goals 文本按关键词映射到结构化目标
	if character.long_term_goals.is_empty():
		var mapping: Array = get_config().get("goal_text_mapping", [])
		var used_types: Array = []
		for goal_text in character.personal_goals:
			var mapped_type := ""
			for rule in mapping:
				for kw in rule.get("keywords", []):
					if str(goal_text).find(str(kw)) >= 0:
						mapped_type = str(rule.get("goal", ""))
						break
				if mapped_type != "":
					break
			if mapped_type == "":
				mapped_type = "breakthrough_higher"
			if used_types.has(mapped_type):
				continue
			used_types.append(mapped_type)
			var params := _default_long_params(mapped_type, character)
			var goal := make_goal("long", mapped_type, world_time, params, character.character_id)
			if not goal.is_empty():
				goal["text"] = _display_long_text(mapped_type, str(goal_text))
				character.long_term_goals.append(goal)
				_finalize_goal_id(character, goal, "long")
	if character.short_term_goals.is_empty():
		var active_count := 0
		# 物品类短期目标
		if character.get_item_count("cultivation_pill") >= 1:
			if character.get_item_count("spirit_stone") < 3:
				add_short_goal(null, character, "earn_stones", {}, world_time)
		else:
			add_short_goal(null, character, "obtain_pill", {"item_id": "cultivation_pill", "amount": 1}, world_time)
		active_count = _active_short_count(character)
		# 势力或探索目标
		if active_count < MAX_ACTIVE_SHORT_GOALS:
			if character.faction_id == "qingyun_sect":
				add_short_goal(null, character, "faction_task", {}, world_time)
			else:
				var region_target := "cultivation_area" if character.location_id != "cultivation_area" else "town"
				var vgoal := make_goal("short", "visit_region", world_time, {"target_region_id": region_target}, character.character_id)
				if not vgoal.is_empty():
					character.short_term_goals.append(vgoal)
					_finalize_goal_id(character, vgoal, "short")
				add_short_goal(null, character, "faction_task", {}, world_time)
		# 突破类短期目标
		if _active_short_count(character) < MAX_ACTIVE_SHORT_GOALS:
			add_short_goal(null, character, "breakthrough_once", _default_short_params("breakthrough_once", character), world_time)
	# 补齐目标字段
	for g in character.long_term_goals:
		_ensure_goal_fields(g, "long", character, world_time)

static func _default_long_params(type: String, character) -> Dictionary:
	match type:
		"breakthrough_higher":
			return {"target_realm": mini(3, int(character.realm) + 1)}
		"become_elder":
			return {"target_faction": "qingyun_sect"}
		"repay_master", "find_kin", "family_secret", "freedom", "wealth", "protect_peace":
			return {}
	return {}

static func _default_short_params(type: String, character) -> Dictionary:
	match type:
		"breakthrough_once":
			return {"target_realm": mini(3, int(character.realm) + 1)}
		"visit_region":
			return {"target_region_id": "cultivation_area"}
		"obtain_pill":
			return {"item_id": "cultivation_pill", "amount": 1}
	return {}

static func _display_long_text(type: String, original_text: String) -> String:
	match type:
		"breakthrough_higher":
			return "突破更高境界"
		"become_elder":
			return "成为宗门长老"
		"family_secret":
			return "查明家族秘密"
		"protect_peace":
			return "守护一方安宁"
		"find_kin":
			return "寻找失散亲人"
	return original_text

static func _ensure_goal_fields(goal: Dictionary, layer: String, character, world_time: int) -> void:
	if not goal.has("layer"):
		goal["layer"] = layer
	if not goal.has("state"):
		goal["state"] = "active"
	if not goal.has("created_day"):
		goal["created_day"] = world_time
	if not goal.has("deadline_day"):
		goal["deadline_day"] = -1
	if not goal.has("params"):
		goal["params"] = {}
	if not goal.has("progress"):
		goal["progress"] = 0
	if not goal.has("goal_id"):
		goal["goal_id"] = ""
		_finalize_goal_id(character, goal, layer)
	if layer == "short" and goal["type"] == "breakthrough_once" and not goal.has("target_realm"):
		goal["target_realm"] = int(goal.get("params", {}).get("target_realm", mini(3, int(character.realm) + 1)))
	if layer == "short" and goal["type"] == "visit_region" and not goal.has("target_region_id"):
		goal["target_region_id"] = str(goal.get("params", {}).get("target_region_id", "cultivation_area"))
	if layer == "short" and goal["type"] == "improve_relation" and not goal.has("target_id"):
		goal["target_id"] = str(goal.get("params", {}).get("target_id", ""))
	if layer == "long" and goal["type"] == "breakthrough_higher" and not goal.has("target_realm"):
		goal["target_realm"] = int(goal.get("params", {}).get("target_realm", mini(3, int(character.realm) + 1)))

static func _active_short_count(character) -> int:
	var n := 0
	for g in character.short_term_goals:
		if str(g.get("state", "active")) == "active":
			n += 1
	return n

static func add_short_goal(world, character, type: String, params: Dictionary = {}, day: int = -1) -> Dictionary:
	if character == null:
		return {}
	var world_time := day if day >= 0 else (int(world.world_time) if world != null else 0)
	# 同类短期目标不重复
	for g in character.short_term_goals:
		if str(g.get("type", "")) == type and str(g.get("state", "active")) == "active":
			return g
	# 若超过上限，放弃最早的活跃短期目标（规则驱动）
	if _active_short_count(character) >= MAX_ACTIVE_SHORT_GOALS:
		for g in character.short_term_goals:
			if str(g.get("state", "active")) == "active":
				g["state"] = "abandoned"
				g["reason"] = "被新的目标取代"
				break
	var goal := make_goal("short", type, world_time, params, character.character_id)
	if goal.is_empty():
		return {}
	character.short_term_goals.append(goal)
	_finalize_goal_id(character, goal, "short")
	return goal

static func add_long_goal(world, character, type: String, params: Dictionary = {}, day: int = -1) -> Dictionary:
	if character == null:
		return {}
	var world_time := day if day >= 0 else (int(world.world_time) if world != null else 0)
	for g in character.long_term_goals:
		if str(g.get("type", "")) == type and str(g.get("state", "active")) == "active":
			return g
	if params.is_empty():
		params = _default_long_params(type, character)
	var goal := make_goal("long", type, world_time, params, character.character_id)
	if goal.is_empty():
		return {}
	character.long_term_goals.append(goal)
	_finalize_goal_id(character, goal, "long")
	return goal

static func set_history_flag(character, flag: String, day: int, text: String = "") -> void:
	if character == null or flag == "":
		return
	for h in character.personal_history:
		if typeof(h) == TYPE_DICTIONARY and str(h.get("flag", "")) == flag:
			return
	character.personal_history.append({"world_day": day, "type": "flag", "flag": flag, "text": text})

static func has_history_flag(character, flag: String) -> bool:
	for h in character.personal_history:
		if typeof(h) == TYPE_DICTIONARY and str(h.get("flag", "")) == flag:
			return true
	return false

static func _resolve_relation_target(character, goal: Dictionary) -> String:
	if goal.has("target_id") and str(goal["target_id"]) != "":
		return str(goal["target_id"])
	var cond: Dictionary = {}
	var def := _find_def("short" if goal.get("layer", "long") == "short" else "long", str(goal.get("type", "")))
	if def.has("completion"):
		cond = def["completion"]
	if def.has("completion") and typeof(cond) == TYPE_DICTIONARY and str(cond.get("target", "")) == "master":
		return str(character.master_id)
	return str(goal.get("params", {}).get("target_id", ""))

static func check_condition(world, character, cond: Dictionary, goal: Dictionary = {}) -> bool:
	if character == null:
		return false
	var ctype := str(cond.get("type", ""))
	match ctype:
		"realm_at_least_target":
			var target_realm: int = int(goal.get("target_realm", goal.get("params", {}).get("target_realm", 1)))
			return int(character.realm) >= target_realm
		"social_status_in":
			var values = cond.get("values", [])
			return values.has(str(character.social_status))
		"all":
			for sub in cond.get("conditions", []):
				if typeof(sub) == TYPE_DICTIONARY and not check_condition(world, character, sub, goal):
					return false
			return true
		"any":
			for sub in cond.get("conditions", []):
				if typeof(sub) == TYPE_DICTIONARY and check_condition(world, character, sub, goal):
					return true
			return false
		"has_master":
			return str(character.master_id) != ""
		"relation_trust_at_least":
			return _relation_value(world, character, cond, goal, "trust") >= int(cond.get("value", 0))
		"relation_respect_at_least":
			return _relation_value(world, character, cond, goal, "respect") >= int(cond.get("value", 0))
		"relation_affection_at_least":
			return _relation_value(world, character, cond, goal, "affection") >= int(cond.get("value", 0))
		"history_flag":
			return has_history_flag(character, str(cond.get("value", "")))
		"visited_region":
			var rid := str(cond.get("region_id", ""))
			if rid == "":
				rid = str(goal.get("target_region_id", ""))
			return rid != "" and character.visited_regions.has(rid)
		"visited_regions_at_least":
			return character.visited_regions.size() >= int(cond.get("value", 0))
		"item_at_least":
			return character.get_item_count(str(cond.get("item_id", ""))) >= int(cond.get("value", 0))
		"known_characters_at_least":
			return character.known_characters.size() >= int(cond.get("value", 0))
		"faction_contribution_at_least":
			return int(character.faction_contribution) >= int(cond.get("value", 0))
		"faction_task_count_at_least":
			return int(character.faction_task_count) >= int(cond.get("value", 0))
		"reputation_at_least":
			return int(character.reputation) >= int(cond.get("value", 0))
		"no_faction":
			return str(character.faction_id) == ""
	return false

static func _relation_value(world, character, cond: Dictionary, goal: Dictionary, field: String) -> int:
	var tid := str(cond.get("target", ""))
	if tid == "":
		tid = str(goal.get("target_id", ""))
	elif tid == "master":
		tid = str(character.master_id)
	if tid == "":
		return -100
	if world != null:
		var rec := RelationshipManager.get_record(world, character.character_id, tid)
		if not rec.is_empty():
			return int(rec.get(field, 0))
	return int(character.relationships.get(tid, 0)) if field == "affection" else 0

static func _goal_completion_condition(world, character, goal: Dictionary) -> Dictionary:
	var def := _find_def(str(goal.get("layer", "short")), str(goal.get("type", "")))
	if def.is_empty():
		return {}
	var comp = def.get("completion", {})
	if typeof(comp) != TYPE_DICTIONARY:
		return {}
	# 为带占位参数的短期目标定制条件
	if str(goal.get("type", "")) == "improve_relation":
		return {"type": "relation_affection_at_least", "target": str(goal.get("target_id", "")), "value": int(goal.get("params", {}).get("min_affection", 25))}
	return comp

static func goal_progress(world, character, goal: Dictionary) -> int:
	if character == null or goal == null:
		return 0
	if str(goal.get("state", "active")) == "completed":
		return 100
	var comp := _goal_completion_condition(world, character, goal)
	if comp.is_empty():
		return int(goal.get("progress", 0))
	var ctype := str(comp.get("type", ""))
	match ctype:
		"item_at_least":
			var need: int = maxi(1, int(comp.get("value", 1)))
			return clampi(int(character.get_item_count(str(comp.get("item_id", ""))) * 100 / need), 0, 100)
		"relation_trust_at_least", "relation_respect_at_least", "relation_affection_at_least":
			var tid := str(comp.get("target", ""))
			if tid == "":
				tid = str(goal.get("target_id", ""))
			elif tid == "master":
				tid = str(character.master_id)
			if tid == "":
				return 0
			var field := "trust" if ctype == "relation_trust_at_least" else ("respect" if ctype == "relation_respect_at_least" else "affection")
			var val := _relation_value(world, character, comp, goal, field)
			var target: int = maxi(1, int(comp.get("value", 1)))
			return clampi(int(float(val) * 100.0 / float(target)), 0, 100)
		"realm_at_least_target":
			var tr: int = int(goal.get("target_realm", 1))
			var base_realm: int = int(goal.get("params", {}).get("base_realm", int(character.realm)))
			if tr <= base_realm:
				return 100 if int(character.realm) >= tr else 0
			var total := float(tr - base_realm)
			return clampi(int(float(int(character.realm) - base_realm) * 100.0 / total), 0, 100)
		"all":
			var total_parts := 0.0
			var done_parts := 0.0
			for sub in comp.get("conditions", []):
				total_parts += 1.0
				if check_condition(world, character, sub, goal):
					done_parts += 1.0
			return int(done_parts * 100.0 / maxf(1.0, total_parts))
		"visited_region", "visited_regions_at_least", "known_characters_at_least", "faction_contribution_at_least", "faction_task_count_at_least", "reputation_at_least":
			return 100 if check_condition(world, character, comp, goal) else 0
	return 100 if check_condition(world, character, comp, goal) else 0

static func is_goal_complete(world, character, goal: Dictionary) -> bool:
	var comp := _goal_completion_condition(world, character, goal)
	if comp.is_empty():
		return false
	return check_condition(world, character, comp, goal)

static func _complete_goal(world, character, goal: Dictionary, day: int, ctx: Dictionary = {}) -> void:
	goal["state"] = "completed"
	goal["completed_day"] = day
	goal["progress"] = 100
	goal["reason"] = "条件达成"
	if not character.personal_history.has(goal.get("goal_id", "")):
		character.personal_history.append({"world_day": day, "type": "goal_completed", "goal_id": goal.get("goal_id", ""), "text": "完成目标：%s" % str(goal.get("text", ""))})
	var em = ctx.get("event_manager", null)
	if em != null:
		em.record_event(world, "personal_goal_completed", [character.character_id], character.location_id, {"goal_id": goal.get("goal_id", ""), "goal_text": goal.get("text", ""), "goal_type": goal.get("type", ""), "layer": goal.get("layer", "")}, {"character_name": character.name, "goal_text": str(goal.get("text", ""))})

## 放弃目标（玩家/事件规则可调用）。
static func abandon_goal(world, character, goal_id: String, reason: String = "主动放弃", ctx: Dictionary = {}) -> bool:
	if character == null:
		return false
	for arr in [character.short_term_goals, character.long_term_goals]:
		for g in arr:
			if str(g.get("goal_id", "")) == goal_id and str(g.get("state", "active")) == "active":
				g["state"] = "abandoned"
				g["reason"] = reason
				return true
	return false

## 规则驱动的目标替换：旧目标标记 replaced，新目标加入同层。
static func replace_goal(world, character, old_goal_id: String, new_type: String, layer: String, params: Dictionary = {}, day: int = -1, ctx: Dictionary = {}) -> Dictionary:
	var world_time := day if day >= 0 else (int(world.world_time) if world != null else 0)
	if character == null:
		return {}
	var old_goal: Dictionary = {}
	for g in character.short_term_goals + character.long_term_goals:
		if str(g.get("goal_id", "")) == old_goal_id:
			old_goal = g
			break
	var new_goal: Dictionary
	if layer == "long":
		new_goal = add_long_goal(world, character, new_type, params, world_time)
	else:
		if params.is_empty():
			params = _default_short_params(new_type, character)
		new_goal = add_short_goal(world, character, new_type, params, world_time)
	if old_goal.is_empty():
		return new_goal
	old_goal["state"] = "replaced"
	old_goal["reason"] = "被新目标 %s 替换" % new_type
	if not new_goal.is_empty():
		new_goal["replaces"] = str(old_goal.get("goal_id", ""))
	return new_goal

## 重大事件后按规则重新评估目标：master_injured / apprenticeship / system_bound / breakthrough / enemy_made 等。
static func rebalance_after_event(world, character, trigger_event: String, day: int = -1, ctx: Dictionary = {}) -> Array:
	var changes: Array = []
	if character == null:
		return changes
	var world_time := day if day >= 0 else (int(world.world_time) if world != null else 0)
	var rules: Array = get_config().get("rebalance_rules", [])
	for rule in rules:
		if str(rule.get("trigger", "")) != trigger_event:
			continue
		if rule.has("replace_long_to"):
			var new_type := str(rule["replace_long_to"])
			var params := _default_long_params(new_type, character)
			var already_active := false
			for g in character.long_term_goals:
				if str(g.get("type", "")) == new_type and str(g.get("state", "active")) == "active":
					already_active = true
					break
			if not already_active:
				var replaced_any := false
				for g in character.long_term_goals:
					if str(g.get("state", "active")) == "active" and str(g.get("type", "")) != new_type:
						var new_goal := replace_goal(world, character, str(g.get("goal_id", "")), new_type, "long", params, world_time, ctx)
						changes.append({"action": "replace_long", "old_goal_id": g.get("goal_id", ""), "new_goal": new_goal})
						replaced_any = true
						break
				if not replaced_any:
					var ng := add_long_goal(world, character, new_type, params, world_time)
					changes.append({"action": "add_long", "new_goal": ng})
		if rule.has("add_short"):
			var short_type := str(rule["add_short"])
			var short_params: Dictionary = {}
			if short_type == "breakthrough_once" or short_type == "rescue_master" or short_type == "find_master":
				short_params = _default_short_params(short_type, character)
			elif short_type == "improve_relation":
				var target_id := ""
				if str(rule.get("prefer_relation_target", "")) == "enemy":
					target_id = _find_relation_target(world, character, "仇敌")
				if target_id == "":
					target_id = _find_relation_target(world, character, "竞争者")
				if target_id == "":
					continue
				short_params = {"target_id": target_id, "min_affection": 25}
			elif short_type == "repay_master_short":
				short_type = "find_master"
				short_params = {}
			var existing_active := false
			for g in character.short_term_goals:
				if str(g.get("type", "")) == short_type and str(g.get("state", "active")) == "active":
					existing_active = true
					break
			if not existing_active:
				var added := add_short_goal(world, character, short_type, short_params, world_time)
				if not added.is_empty():
					changes.append({"action": "add_short", "new_goal": added})
		if rule.has("complete_short_type"):
			for g in character.short_term_goals:
				if str(g.get("type", "")) == str(rule["complete_short_type"]) and str(g.get("state", "active")) == "active":
					_complete_goal(world, character, g, world_time, ctx)
					changes.append({"action": "complete_short", "goal": g})
		if rule.has("long_flag"):
			set_history_flag(character, str(rule["long_flag"]), world_time, "重大事件：%s" % trigger_event)
			changes.append({"action": "set_flag", "flag": str(rule["long_flag"])})
	return changes

static func _find_relation_target(world, character, tag: String) -> String:
	var best_id := ""
	var best_score := -999
	for tid in character.relations.keys():
		var rec: Dictionary = character.relations[tid]
		if rec.get("relationship_tags", []).has(tag) or (tag == "竞争者" and int(rec.get("hostility", 0)) >= 15):
			var score := int(rec.get("hostility", 0)) + int(rec.get("familiarity", 0))
			if score > best_score:
				best_score = score
				best_id = str(tid)
	return best_id

## 每日评估：完成/失败/进度更新。返回 {completed: [], failed: [], progress: {}}。
static func evaluate_character(world, character, day: int = -1, ctx: Dictionary = {}) -> Dictionary:
	var result := {"completed": [], "failed": [], "progress": {}}
	if world == null or character == null or not character.alive:
		return result
	var world_time := day if day >= 0 else int(world.world_time)
	for layer_arr in [character.short_term_goals, character.long_term_goals]:
		for g in layer_arr:
			if str(g.get("state", "active")) != "active":
				continue
			_ensure_goal_fields(g, str(g.get("layer", "short")), character, world_time)
			g["progress"] = goal_progress(world, character, g)
			if is_goal_complete(world, character, g):
				_complete_goal(world, character, g, world_time, ctx)
				result["completed"].append(g)
			elif int(g.get("deadline_day", -1)) >= 0 and world_time > int(g.get("deadline_day", -1)):
				g["state"] = "failed"
				g["reason"] = "超过期限未完成"
				character.personal_history.append({"world_day": world_time, "type": "goal_failed", "goal_id": g.get("goal_id", ""), "text": "目标失败：%s（逾期）" % str(g.get("text", ""))})
				result["failed"].append(g)
			result["progress"][str(g.get("goal_id", ""))] = int(g.get("progress", 0))
	return result
