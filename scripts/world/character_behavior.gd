class_name CharacterBehavior
extends RefCounted
## 通用人物行为选择（普通 NPC 与宿主共享的基础行动规则）。
## 行动需经过前置条件、冷却、评分（性格维度、需求、关系、目标、风险、环境）后选出。
## 结果由 WorldSimulation 执行器校验并原子执行；本类只做候选生成与评分，不直接修改世界状态。

const ACTION_LABEL := {
	"cultivate": "修炼",
	"rest": "休息",
	"use_item": "使用道具",
	"move": "区域移动",
	"explore": "探索",
	"work": "工作/势力任务",
	"social": "社交",
	"consult": "请教",
	"trade": "交易",
	"pursue_goal": "推进个人目标",
	"idle": "闲居",
}

static func get_action_label(action_id: String) -> String:
	return str(ACTION_LABEL.get(action_id, action_id))

static func _cfg_value(cfg: Dictionary, section: String, key: String, default_value):
	var sec = cfg.get(section, {})
	if typeof(sec) == TYPE_DICTIONARY and sec.has(key):
		return sec[key]
	return default_value

static func _trait_norm(character, dim: String) -> float:
	if character == null or typeof(character.personality_traits) != TYPE_DICTIONARY:
		return 0.0
	return clampf(float(character.personality_traits.get(dim, 0)) / 100.0, -1.0, 1.0)

static func _trait_bonus(character, action_id: String, cfg: Dictionary, weight_key: String) -> float:
	var mods: Dictionary = cfg.get("modifiers", {}) if typeof(cfg.get("modifiers", {})) == TYPE_DICTIONARY else {}
	var weights_map: Dictionary = cfg.get("trait_action_weights", {}) if typeof(cfg.get("trait_action_weights", {})) == TYPE_DICTIONARY else {}
	var weights: Dictionary = weights_map.get(action_id, {}) if typeof(weights_map.get(action_id, {})) == TYPE_DICTIONARY else {}
	var scale: float = float(mods.get(weight_key, 0.12))
	var total := 0.0
	for dim in weights:
		total += float(weights[dim]) * _trait_norm(character, str(dim))
	return total * 100.0 * scale

static func _need_value(character, need_key: String) -> float:
	if character == null or typeof(character.needs) != TYPE_DICTIONARY:
		return 0.0
	return clampf(float(character.needs.get(need_key, 0)) / 100.0, 0.0, 1.0)

static func _needs_bonus(character, need_key: String, cfg: Dictionary) -> float:
	var mods: Dictionary = cfg.get("modifiers", {}) if typeof(cfg.get("modifiers", {})) == TYPE_DICTIONARY else {}
	return _need_value(character, need_key) * float(mods.get("needs_weight", 0.16)) * 100.0

static func _has_active_short_goal(character, goal_type: String = "") -> bool:
	for g in character.short_term_goals:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "active")) == "active":
			if goal_type == "" or str(g.get("type", "")) == goal_type:
				return true
	return false

static func get_active_short_goal(character) -> Dictionary:
	for g in character.short_term_goals:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "active")) == "active":
			return g
	return {}

static func _goal_bonus(character, action_id: String, cfg: Dictionary) -> float:
	var mods: Dictionary = cfg.get("modifiers", {}) if typeof(cfg.get("modifiers", {})) == TYPE_DICTIONARY else {}
	var hints: Dictionary = cfg.get("goal_action_hints", {}) if typeof(cfg.get("goal_action_hints", {})) == TYPE_DICTIONARY else {}
	var bonus := 0.0
	for g in character.short_term_goals:
		if typeof(g) != TYPE_DICTIONARY or str(g.get("state", "active")) != "active":
			continue
		var actions: Array = hints.get(str(g.get("type", "")), [])
		if actions.has(action_id):
			bonus += float(mods.get("goal_bonus", 22))
	return bonus

static func _long_goal_bonus(character, action_id: String, region_id: String) -> float:
	var bonus := 0.0
	var target_map := {
		"breakthrough_higher": ["cultivate", "pursue_goal"],
		"become_elder": ["work", "cultivate"],
		"repay_master": ["consult", "social"],
		"family_secret": ["explore", "move", "pursue_goal"],
		"freedom": ["move", "explore"],
		"wealth": ["work", "trade", "explore", "pursue_goal"],
		"find_kin": ["social", "move", "explore"],
		"protect_peace": ["work", "social"],
	}
	for g in character.long_term_goals:
		if typeof(g) != TYPE_DICTIONARY or str(g.get("state", "active")) != "active":
			continue
		if target_map.get(str(g.get("type", "")), []).has(action_id):
			bonus += 6.0
	return bonus

static func _is_on_cooldown(character, action_id: String, day: int) -> bool:
	if typeof(character.action_cooldowns) != TYPE_DICTIONARY:
		return false
	return day < int(character.action_cooldowns.get(action_id, 0))

static func _others_in_region(world, character) -> Array:
	var result: Array = []
	var all: Array = world.get_alive_characters_in_region(character.location_id)
	# 大区域候选采样：小世界保持完整遍历；超大区域限制每次评估的候选数量，避免 O(N²)
	if all.size() > 41:
		var start: int = absi(hash(str(character.character_id) + "|" + str(world.world_time))) % all.size()
		var step: int = maxi(1, int(floor(float(all.size()) / 40.0)))
		for i in range(40):
			var c = all[(start + i * step) % all.size()]
			if c.character_id != character.character_id:
				result.append(c)
		return result
	for c in all:
		if c.character_id != character.character_id:
			result.append(c)
	return result

static func _relation_to(character, target_id: String) -> Dictionary:
	if character != null and typeof(character.relations) == TYPE_DICTIONARY and character.relations.has(target_id):
		var rec = character.relations[target_id]
		if typeof(rec) == TYPE_DICTIONARY:
			return rec
	return {}

static func _goal_target_region(world, character) -> String:
	for g in character.short_term_goals:
		if typeof(g) != TYPE_DICTIONARY or str(g.get("state", "active")) != "active":
			continue
		var gtype := str(g.get("type", ""))
		if gtype == "visit_region" or gtype == "explore_secret_realm":
			var target := str(g.get("target_region_id", ""))
			if gtype == "explore_secret_realm":
				target = "secret_realm"
			target = world.resolve_region_id(target)
			if target != "" and target != character.location_id and not character.visited_regions.has(target):
				if not world.get_region(target).is_empty():
					return target
			elif target != "" and target == character.location_id:
				return ""
		elif gtype == "find_master" and character.master_id == "":
			# 前往有更高境界人物的区域（优先山门）
			for rid_raw in ["sect_hall", "town", "village"]:
				var rid: String = world.resolve_region_id(rid_raw)
				if rid == "" or world.get_region(rid).is_empty() or rid == character.location_id:
					continue
				for c in world.get_alive_characters_in_region(rid):
					if c.realm > character.realm and c.character_id != character.character_id:
						return rid
		elif gtype == "rescue_master" and character.master_id != "":
			var master: CharacterInstance = world.get_character(character.master_id)
			if master != null and master.alive and master.location_id != character.location_id:
				return master.location_id
		elif gtype == "improve_relation":
			var tid := str(g.get("target_id", ""))
			var target_c: CharacterInstance = world.get_character(tid) if tid != "" else null
			if target_c != null and target_c.alive and target_c.location_id != character.location_id:
				return target_c.location_id
	for g in character.long_term_goals:
		if typeof(g) != TYPE_DICTIONARY or str(g.get("state", "active")) != "active":
			continue
		if str(g.get("type", "")) == "family_secret":
			var secret_rid: String = world.resolve_region_id("secret_realm")
			if secret_rid != "" and not character.visited_regions.has(secret_rid) and character.location_id != secret_rid:
				if not world.get_region(secret_rid).is_empty():
					return secret_rid
	return ""

static func _best_social_target(world, character, others: Array) -> Dictionary:
	var best: CharacterInstance = null
	var best_score := -999.0
	for other in others:
		var rec := _relation_to(character, other.character_id)
		var tags: Array = rec.get("relationship_tags", [])
		if tags.has(RelationshipManager.TAG_ENEMY):
			continue
		var score := float(rec.get("affection", 0)) * 0.25 + float(rec.get("familiarity", 0)) * 0.1
		if tags.has(RelationshipManager.TAG_FRIEND) or tags.has(RelationshipManager.TAG_SAME_SECT):
			score += 10.0
		if other.health < 60:
			score += 6.0
		if _trait_norm(character, "warmth") > 0.3:
			score += float(rec.get("respect", 0)) * 0.1
		# 目标人物也影响：对方更容易接受友善者
		if score > best_score:
			best_score = score
			best = other
	return {"target": best, "score": best_score}

static func choose_action(world, character, template, cfg: Dictionary, rng: RandomNumberGenerator, lightweight: bool = false) -> Dictionary:
	if world == null or character == null or not character.alive:
		return {"action": "idle", "score": 0.0}
	if typeof(cfg) != TYPE_DICTIONARY or cfg.is_empty():
		cfg = {}
	var day: int = int(world.world_time)
	var region: Dictionary = world.get_region(character.location_id)
	var region_bonus: float = float(region.get("cultivation_bonus", 0.0))
	var base_scores: Dictionary = cfg.get("base_scores", {}) if typeof(cfg.get("base_scores", {})) == TYPE_DICTIONARY else {}
	var mods: Dictionary = cfg.get("modifiers", {}) if typeof(cfg.get("modifiers", {})) == TYPE_DICTIONARY else {}
	var tie_random: float = float(mods.get("tie_break_random", 4.0))
	var low_health: int = int(mods.get("low_health_threshold", 55))
	var candidates: Array = []
	# 聚合模拟（背景人物）不扫描同区域其他人物，跳过社交/请教/交易候选，避免 O(N) 区域扫描
	var others: Array = [] if lightweight else _others_in_region(world, character)

	# 1. 修炼
	if character.health > 15:
		var score := float(base_scores.get("cultivate", 42))
		score += _trait_bonus(character, "cultivate", cfg, "trait_cultivate_weight")
		score += _needs_bonus(character, "cultivation", cfg)
		score += _goal_bonus(character, "cultivate", cfg) * 0.7
		score += _long_goal_bonus(character, "cultivate", character.location_id)
		score += region_bonus * float(mods.get("cultivation_area_bonus", 12))
		if character.health < low_health:
			score -= 12.0
		candidates.append({"action": "cultivate", "score": score})

	# 2. 休息
	if character.health < 100 and not _is_on_cooldown(character, "rest", day):
		var score := float(base_scores.get("rest", 26))
		score += _needs_bonus(character, "rest", cfg)
		score += float(100 - character.health) * 0.35
		if character.health < low_health:
			score += float(mods.get("low_health_rest_bonus", 38))
		if _trait_norm(character, "bravery") < -0.2:
			score += 4.0
		candidates.append({"action": "rest", "score": score})

	# 3. 使用道具
	var usable := find_usable_item(character, template, cfg)
	if usable != "":
		var score := float(base_scores.get("use_item", 34))
		score += _needs_bonus(character, "cultivation", cfg) * 0.6
		if character.health < low_health and usable == "healing_pill":
			score += 26.0
		candidates.append({"action": "use_item", "item_id": usable, "score": score})

	# 4. 推进个人目标
	var active_goal := get_active_short_goal(character)
	if not active_goal.is_empty() and not _is_on_cooldown(character, "pursue_goal", day):
		var score := float(base_scores.get("pursue_goal", 36))
		score += _trait_bonus(character, "pursue_goal", cfg, "trait_goal_weight")
		score += _needs_bonus(character, "cultivation", cfg) * 0.5 + _needs_bonus(character, "esteem", cfg) * 0.4
		score += _goal_bonus(character, "pursue_goal", cfg)
		score += _long_goal_bonus(character, "pursue_goal", character.location_id)
		score += 10.0
		candidates.append({"action": "pursue_goal", "goal_id": str(active_goal.get("goal_id", "")), "goal_type": str(active_goal.get("type", "")), "score": score})

	# 5. 工作 / 势力任务
	if character.faction_id != "" and not _is_on_cooldown(character, "work", day):
		var score := float(base_scores.get("work", 30))
		score += _trait_bonus(character, "work", cfg, "trait_work_weight")
		score += _needs_bonus(character, "esteem", cfg)
		score += _goal_bonus(character, "work", cfg) * 0.8
		score += _long_goal_bonus(character, "work", character.location_id)
		if FactionManager.get_open_task(world, character).is_empty():
			score -= 4.0
		candidates.append({"action": "work", "score": score})

	# 6. 社交（聊天/帮助/结交/争执）
	if not others.is_empty() and not _is_on_cooldown(character, "social", day) and character.health > 20:
		var pick := _best_social_target(world, character, others)
		var target: CharacterInstance = pick.get("target", null)
		if target != null:
			var rec := _relation_to(character, target.character_id)
			var tags: Array = rec.get("relationship_tags", [])
			var interaction := "chat"
			var tags_bonus := 0.0
			if target.health < 60 and int(rec.get("affection", 0)) >= 10:
				interaction = "help"
				tags_bonus += 8.0
			elif tags.has(RelationshipManager.TAG_COMPETITOR) and int(rec.get("hostility", 0)) >= 20 and _trait_norm(character, "discipline") < -0.2:
				interaction = "argue"
				tags_bonus += 12.0
			if tags.has(RelationshipManager.TAG_FRIEND):
				tags_bonus += float(mods.get("friend_social_bonus", 8))
			var score := float(base_scores.get("social", 28))
			score += _trait_bonus(character, "social", cfg, "trait_social_weight")
			score += _needs_bonus(character, "belonging", cfg)
			score += _goal_bonus(character, "social", cfg) * 0.7
			score += _long_goal_bonus(character, "social", character.location_id)
			score += tags_bonus
			if int(rec.get("hostility", 0)) >= 40:
				score -= float(mods.get("enemy_social_penalty", 30)) * 0.5
			if interaction == "chat" and _trait_norm(character, "warmth") < -0.2:
				score -= 8.0
			candidates.append({"action": "social", "target_id": target.character_id, "interaction_type": interaction, "score": score})

	# 7. 请教（向同区域更高境界者）
	if not others.is_empty() and not _is_on_cooldown(character, "consult", day):
		var teacher: CharacterInstance = null
		var best_t := -1
		for other in others:
			if int(other.realm) > int(character.realm) and int(other.realm) > best_t:
				teacher = other
				best_t = int(other.realm)
		if teacher != null:
			var score := float(base_scores.get("consult", 22))
			score += _trait_bonus(character, "consult", cfg, "trait_social_weight") * 0.7
			score += _goal_bonus(character, "consult", cfg) * 0.9
			# 师父/高境界者优先
			var rec_t := _relation_to(character, teacher.character_id)
			score += float(rec_t.get("respect", 0)) * 0.12
			if character.master_id == teacher.character_id:
				score += 8.0
			candidates.append({"action": "consult", "target_id": teacher.character_id, "interaction_type": "consult", "score": score})

	# 8. 交易（灵石换丹药或反向）
	if not others.is_empty() and not _is_on_cooldown(character, "trade", day):
		for other in others:
			var give := ""
			var get := ""
			if character.get_item_count("spirit_stone") >= 2 and other.get_item_count("cultivation_pill") >= 1:
				give = "spirit_stone"
				get = "cultivation_pill"
			elif character.get_item_count("cultivation_pill") >= 1 and other.get_item_count("spirit_stone") >= 2:
				give = "cultivation_pill"
				get = "spirit_stone"
			if give != "" and get != "":
				var score := float(base_scores.get("trade", 18))
				score += _trait_bonus(character, "trade", cfg, "trait_trade_weight")
				score += _goal_bonus(character, "trade", cfg) * 0.5
				var rec_o := _relation_to(character, other.character_id)
				if int(rec_o.get("hostility", 0)) >= 30:
					continue
				score += float(rec_o.get("trust", 0)) * 0.08
				candidates.append({"action": "trade", "target_id": other.character_id, "give_item": give, "get_item": get, "give_amount": 2 if give == "spirit_stone" else 1, "get_amount": 1 if get == "cultivation_pill" else 2, "score": score})
				break

	# 9. 区域移动（目标区域或游历）
	if character.health > 15:
		var goal_region := _goal_target_region(world, character)
		if goal_region != "" and goal_region != character.location_id:
			var path: Array = HostBehavior.find_path(world, character.location_id, goal_region)
			if path.size() > 1:
				var score := float(base_scores.get("move_goal", 54))
				score += _trait_bonus(character, "explore", cfg, "trait_explore_weight") * 0.5
				score += 8.0
				candidates.append({"action": "move", "next_region_id": str(path[1]), "goal_target": goal_region, "move_reason": "goal", "score": score})
		# 游历：随机相邻区域（低频）
		var adj: Array = HostBehavior.build_adjacency(world).get(character.location_id, [])
		if not adj.is_empty():
			var wander_target: String = str(adj[rng.randi_range(0, adj.size() - 1)])
			var unvisited_bonus := 6.0 if not character.visited_regions.has(wander_target) else 0.0
			var score := float(base_scores.get("explore", 24)) * 0.5 + unvisited_bonus
			score += _trait_bonus(character, "explore", cfg, "trait_explore_weight") * 0.5
			score += _long_goal_bonus(character, "move", character.location_id)
			if character.health < low_health:
				score += float(mods.get("low_health_explore_penalty", 25)) * -1.0
			candidates.append({"action": "move", "next_region_id": wander_target, "move_reason": "wander", "score": score})

	# 10. 探索（当前区域：搜寻资源/机缘）
	if character.health > 20 and not _is_on_cooldown(character, "explore", day):
		var score := float(base_scores.get("explore", 24))
		score += _trait_bonus(character, "explore", cfg, "trait_explore_weight")
		score += _goal_bonus(character, "explore", cfg) * 0.7
		score += _long_goal_bonus(character, "explore", character.location_id)
		score += region_bonus * 8.0
		if str(region.get("type", "")) == "secret_realm":
			score += 8.0
		if character.health < low_health:
			score -= float(mods.get("low_health_explore_penalty", 25))
		candidates.append({"action": "explore", "score": score})

	if candidates.is_empty():
		return {"action": "idle", "score": 0.0}
	# 随机扰动（可复现）
	for cand in candidates:
		cand["score"] = float(cand.get("score", 0.0)) + rng.randf_range(0.0, tie_random)
	candidates.sort_custom(func(a, b):
		if is_equal_approx(float(a["score"]), float(b["score"])):
			return str(a.get("action", "")) < str(b.get("action", ""))
		return float(a["score"]) > float(b["score"])
	)
	return candidates[0]

static func find_usable_item(character, template: WorldDefinition, cfg: Dictionary) -> String:
	if character == null or template == null:
		return ""
	var mods: Dictionary = cfg.get("modifiers", {}) if typeof(cfg.get("modifiers", {})) == TYPE_DICTIONARY else {}
	var heal_threshold: int = int(mods.get("heal_item_health_threshold", 55))
	if character.health <= heal_threshold and character.get_item_count("healing_pill") > 0:
		return "healing_pill"
	for item_id in character.inventory:
		if character.get_item_count(str(item_id)) <= 0:
			continue
		var rdef: Dictionary = template.get_resource_definition(str(item_id))
		if not rdef.is_empty() and int(rdef.get("use_cultivation_gain", 0)) > 0:
			return str(item_id)
	return ""

## 冷却设置（由执行器在成功执行后调用）。
static func set_cooldown(character, action_id: String, day: int, cfg: Dictionary) -> void:
	var cooldowns: Dictionary = cfg.get("cooldowns", {}) if typeof(cfg.get("cooldowns", {})) == TYPE_DICTIONARY else {}
	var cd: int = int(cooldowns.get(action_id, 0))
	if cd <= 0:
		return
	if typeof(character.action_cooldowns) != TYPE_DICTIONARY:
		character.action_cooldowns = {}
	character.action_cooldowns[action_id] = day + cd
