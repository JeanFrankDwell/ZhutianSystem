class_name HostBehavior
extends RefCounted
## HostBehavior：宿主自主行动的效用评分选择器（工具型 AI 的决策部分）。
## 只做「合法候选生成 → 评分 → 选择一个」，不直接修改世界状态；
## 具体执行由 WorldSimulation.perform_host_action 完成，便于测试与回放。

const ACTION_NAME_MAP := {
	"checkin": "签到",
	"cultivate": "修炼",
	"rest": "休整",
	"use_item": "使用丹药",
	"move": "移动",
	"interact": "交流",
	"idle": "静观",
	"wander": "游历",
	"seek_treasure": "寻宝探查",
	"system_quest": "执行系统任务",
	"combat_patrol": "战备巡逻",
}

static func get_action_name(action_id: String) -> String:
	if ACTION_NAME_MAP.has(action_id):
		return ACTION_NAME_MAP[action_id]
	return str(CharacterBehavior.ACTION_LABEL.get(action_id,{"corrupted_idle":"抵御魔气","ascended":"已飞升","dead":"已故","battle":"交锋","in_battle":"交锋","breakthrough":"冲关"}.get(action_id, "静观")))

## 主决策入口。返回 {"action": ..., "score": ...}，移动附带 next_region_id/target_region_id，
## 使用道具附带 item_id，交流附带 target_id；无合法候选时返回 idle。
static func choose_action(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, system: SystemInstance, system_def: Dictionary, ai_cfg: Dictionary, rng: RandomNumberGenerator, quest_info: Dictionary) -> Dictionary:
	if world == null or host == null or not host.alive:
		return {"action": "idle", "score": 0.0}
	var base: Dictionary = _as_dict(ai_cfg.get("base_scores", {}))
	var mods: Dictionary = _as_dict(ai_cfg.get("modifiers", {}))
	var pmods: Dictionary = _as_dict(ai_cfg.get("personality_modifiers", {}))
	var pmod: Dictionary = _as_dict(pmods.get(host.personality, {}))
	var goal_bonuses: Dictionary = _as_dict(ai_cfg.get("goal_bonuses", {}))
	var tie_random: float = float(mods.get("tie_break_random", 4.0))
	var low_health_threshold: float = float(mods.get("low_health_threshold", 55))
	var current_region: Dictionary = world.get_region(host.location_id)
	var region_supports_checkin: bool = bool(current_region.get("supports_checkin", false))
	var checked_in_today: bool = host.last_checkin_day == world.world_time
	var is_checkin_system: bool = system != null and system.system_type_id == "checkin_system"
	var has_checkin_quest: bool = bool(quest_info.get("has_active_checkin_quest", false))
	var visit_target: String = str(quest_info.get("visit_target_region_id", ""))
	var candidates: Array = []

	# 1) 签到：位于支持签到的区域、今日未签到、绑定的是签到系统
	if is_checkin_system and region_supports_checkin and not checked_in_today and host.health > 15:
		var checkin_score: float = float(base.get("checkin", 48)) + float(pmod.get("checkin", 0)) + _goal_bonus(host, "checkin", goal_bonuses)
		checkin_score += float(host.personality_traits.get("discipline", 0)) * 0.02 + float(host.personality_traits.get("system_reliance", 0)) * 0.04
		if has_checkin_quest:
			checkin_score += float(mods.get("checkin_active_quest_bonus", 35))
		# 连续签到惩罚封顶：保持“签到系统宿主每天会签到”，但不会把签到分扣到永远不签到
		checkin_score -= minf(float(host.checkin_streak) * float(mods.get("checkin_streak_penalty_per_day", 6)), 12.0)
		# 健康过低时不再把签到置于健康之上（避免系统任务无条件最高优先级）
		if float(host.health) < low_health_threshold:
			checkin_score -= 18.0
		candidates.append({"action": "checkin", "score": checkin_score + rng.randf_range(0.0, tie_random)})

	# 2) 移动：优先完成签到地点条件或任务地点目标；否则低分游历
	var move_candidate: Dictionary = {}
	if is_checkin_system and not checked_in_today and not region_supports_checkin:
		var checkin_region_id: String = HostBehavior.find_nearest_region_with_flag(world, host.location_id, "supports_checkin")
		if checkin_region_id != "" and checkin_region_id != host.location_id:
			var path_checkin: Array = HostBehavior.find_path(world, host.location_id, checkin_region_id)
			if path_checkin.size() >= 2:
				var move_score: float = float(base.get("move_to_checkin", 80)) + float(pmod.get("move_to_checkin", 0)) + _goal_bonus(host, "move_to_checkin", goal_bonuses)
				move_candidate = {
					"action": "move",
					"score": move_score + rng.randf_range(0.0, tie_random),
					"target_region_id": checkin_region_id,
					"next_region_id": str(path_checkin[1]),
				}
	elif visit_target != "" and visit_target != host.location_id and not has_checkin_quest:
		var path_quest: Array = HostBehavior.find_path(world, host.location_id, visit_target)
		if path_quest.size() >= 2:
			var quest_move_score: float = float(base.get("move_to_quest", 65)) + float(pmod.get("move_to_quest", 0)) + float(mods.get("quest_move_bonus", 20)) + _goal_bonus(host, "move_to_quest", goal_bonuses)
			move_candidate = {
				"action": "move",
				"score": quest_move_score + rng.randf_range(0.0, tie_random),
				"target_region_id": visit_target,
				"next_region_id": str(path_quest[1]),
			}
	if not move_candidate.is_empty():
		if float(host.health) < low_health_threshold:
			move_candidate["score"] = float(move_candidate.get("score", 0.0)) - 25.0
		candidates.append(move_candidate)
	else:
		var wander_score: float = float(base.get("wander", 15)) + float(pmod.get("wander", 0)) + _goal_bonus(host, "wander", goal_bonuses)
		var neighbors = current_region.get("connections", [])
		if typeof(neighbors) == TYPE_ARRAY and not neighbors.is_empty() and wander_score > 20.0:
			var next_region: String = str(neighbors[rng.randi_range(0, neighbors.size() - 1)])
			candidates.append({
				"action": "move",
				"score": wander_score + rng.randf_range(0.0, tie_random),
				"target_region_id": next_region,
				"next_region_id": next_region,
				"is_wander": true,
			})

	# 2.5) MVP 0.6 新系统类型专属行动：寻宝 / 任务 / 战斗辅助（真实条件驱动）
	if system != null and host.health > 15:
		var stype: String = system.system_type_id
		if stype == "treasure_system":
			var opp: Dictionary = CompetitionManager.find_open_opportunity_in_region(world, host.location_id, ["treasure", "secret_realm"])
			if not opp.is_empty():
				var seek_score: float = float(base.get("seek_treasure", 82)) * 0.78 + float(pmod.get("cultivate", 0)) + _goal_bonus(host, "seek_treasure", goal_bonuses)
				candidates.append({"action": "seek_treasure", "score": seek_score + rng.randf_range(0.0, tie_random)})
			else:
				var near: Dictionary = CompetitionManager.find_nearest_open_opportunity(world, host.location_id, ["treasure", "secret_realm"])
				if not near.is_empty() and str(near.get("region_id", "")) != host.location_id:
					var path_t: Array = HostBehavior.find_path(world, host.location_id, str(near.get("region_id", "")))
					if path_t.size() >= 2:
						candidates.append({"action": "move", "target_region_id": str(near.get("region_id", "")), "next_region_id": str(path_t[1]), "score": float(base.get("move_to_opportunity", 76)) * 0.72 + rng.randf_range(0.0, tie_random)})
				# 无目标时只做低权重日常探查，避免寻宝系统宿主 100% 只做 seek_treasure
				var search_score: float = float(base.get("seek_treasure", 82)) * 0.48 + rng.randf_range(0.0, tie_random)
				candidates.append({"action": "seek_treasure", "score": search_score})
		elif stype == "quest_system":
			var has_active := false
			for q in host.competitor_quests:
				if typeof(q) == TYPE_DICTIONARY and str(q.get("state", "")) == "active":
					has_active = true
					break
			var q_score: float = float(base.get("system_quest", 78 if has_active else 64)) * (0.72 if has_active else 0.56) + _goal_bonus(host, "system_quest", goal_bonuses)
			candidates.append({"action": "system_quest", "score": q_score + rng.randf_range(0.0, tie_random)})
		elif stype == "combat_aux_system":
			var rival_near := false
			for other in world.get_alive_characters_in_region(host.location_id):
				if other.character_id != host.character_id and (other.system_id != "" or other.is_competitor):
					rival_near = true
					break
			var patrol_score: float = float(base.get("combat_patrol", 72 if rival_near else 38)) * (0.72 if rival_near else 0.62) + _goal_bonus(host, "combat_patrol", goal_bonuses)
			candidates.append({"action": "combat_patrol", "score": patrol_score + rng.randf_range(0.0, tie_random)})

	# 3) 修炼：区域灵气加成提升意愿，低健康时降低意愿
	if host.health > 15:
		var cultivate_score: float = float(base.get("cultivate", 46)) + float(pmod.get("cultivate", 0)) + _goal_bonus(host, "cultivate", goal_bonuses)
		cultivate_score += float(host.personality_traits.get("discipline", 0)) * 0.05 + float(host.personality_traits.get("ambition", 0)) * 0.03
		if float(current_region.get("cultivation_bonus", 0.0)) > 0.0:
			cultivate_score += float(mods.get("cultivation_area_bonus", 15))
		if float(host.health) < low_health_threshold:
			cultivate_score -= 35.0
		candidates.append({"action": "cultivate", "score": cultivate_score + rng.randf_range(0.0, tie_random)})

	# 4) 休整：健康未满时可选
	if host.health < 100:
		var rest_score: float = float(base.get("rest", 30)) + float(pmod.get("rest", 0)) + _goal_bonus(host, "rest", goal_bonuses)
		rest_score += float(-host.personality_traits.get("bravery", 0)) * 0.03
		if float(host.health) < low_health_threshold:
			rest_score += float(mods.get("rest_low_health_bonus", 45))
		candidates.append({"action": "rest", "score": rest_score + rng.randf_range(0.0, tie_random)})

	# 5) 使用可用的修炼道具（健康过低时优先考虑疗伤丹）
	var usable_item_id: String = find_usable_item(host, template)
	if usable_item_id != "":
		var use_score: float = float(base.get("use_item", 45)) + float(pmod.get("use_item", 0)) + float(mods.get("use_item_bonus", 10)) + _goal_bonus(host, "use_item", goal_bonuses)
		candidates.append({"action": "use_item", "item_id": usable_item_id, "score": use_score + rng.randf_range(0.0, tie_random)})
	if float(host.health) < low_health_threshold and host.get_item_count("healing_pill") > 0:
		var heal_score: float = float(base.get("use_item", 45)) + float(pmod.get("use_item", 0)) + float(mods.get("use_item_bonus", 10))
		candidates.append({"action": "use_item", "item_id": "healing_pill", "score": heal_score + rng.randf_range(0.0, tie_random)})

	# 6) 与同区域其他人物交流（更倾向熟人）
	var others: Array[CharacterInstance] = []
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.character_id != host.character_id and c.location_id == host.location_id:
			others.append(c)
	if not others.is_empty() and host.health > 20:
		var interact_score: float = float(base.get("interact", 25)) + float(pmod.get("interact", 0)) + _goal_bonus(host, "interact", goal_bonuses)
		interact_score += float(host.personality_traits.get("warmth", 0)) * 0.08
		others.sort_custom(func(a, b):
			var ra: int = int(host.relationships.get(a.character_id, 0))
			var rb: int = int(host.relationships.get(b.character_id, 0))
			if ra == rb:
				return a.character_id < b.character_id
			return ra > rb
		)
		var target_other: CharacterInstance = others[0]
		if int(host.relationships.get(target_other.character_id, 0)) >= 15:
			interact_score += float(mods.get("interact_friend_bonus", 15))
		if interact_score > 0.0:
			candidates.append({"action": "interact", "target_id": target_other.character_id, "score": interact_score + rng.randf_range(0.0, tie_random)})

	# 行为多样性：连续重复同一动作时降低权重，避免单一动作占满全部天数
	var last_action: String = str(host.current_action) if typeof(host.current_action) == TYPE_STRING else ""
	if last_action != "" and last_action != "idle":
		for cand2 in candidates:
			if str(cand2.get("action", "")) == last_action:
				cand2["score"] = float(cand2.get("score", 0.0)) - 16.0

	# 系统建议修正：有效期内显著加权；宿主信任越高越愿意遵循，低信任时仅轻微参考
	var advice: Dictionary = host.pending_advice if typeof(host.pending_advice) == TYPE_DICTIONARY else {}
	var advice_action: String = str(advice.get("action", ""))
	var advice_active: bool = advice_action != "" and int(advice.get("expires_day", -1)) >= int(world.world_time) and not bool(advice.get("refused", false))
	if advice_active:
		var advice_bonus: float = 60.0 if int(host.system_trust) >= 20 else 22.0
		for cand in candidates:
			if str(cand.get("action", "")) == advice_action:
				cand["score"] = float(cand.get("score", 0.0)) + advice_bonus
		# 建议的“休整”在满血时没有候选：生成一个带建议加权的候选，保证建议真的能被采纳
		if advice_action == "rest" and host.health < 100 and not _has_candidate(candidates, "rest"):
			candidates.append({"action": "rest", "score": 30.0 + advice_bonus})

	# 取最高分（平分时取更靠前的候选，空候选 = 静观）
	var best: Dictionary = {"action": "idle", "score": -INF}
	for cand in candidates:
		if float(cand.get("score", -INF)) > float(best.get("score", -INF)):
			best = cand
	if candidates.is_empty():
		best["score"] = 0.0
	return best

static func _as_dict(value) -> Dictionary:
	return value if typeof(value) == TYPE_DICTIONARY else {}

static func _has_candidate(candidates: Array, action_id: String) -> bool:
	for cand in candidates:
		if str(cand.get("action", "")) == action_id:
			return true
	return false

## 个人目标加成：目标文本包含关键词即累加对应行动修正。
static func _goal_bonus(host: CharacterInstance, action_key: String, goal_bonuses: Dictionary) -> float:
	var bonus: float = 0.0
	for goal in host.personal_goals:
		for keyword in goal_bonuses:
			if str(goal).find(str(keyword)) >= 0:
				var entry = goal_bonuses[keyword]
				if typeof(entry) == TYPE_DICTIONARY:
					bonus += float(entry.get(action_key, 0.0))
	return bonus

## 背包中可用修炼道具（按模板资源定义顺序，确定性）。
static func find_usable_item(host: CharacterInstance, template: WorldDefinition) -> String:
	if host == null or template == null:
		return ""
	var ordered: Array = template.resource_definitions.keys()
	for inv_id in host.inventory:
		if not ordered.has(str(inv_id)):
			ordered.append(str(inv_id))
	for resource_id in ordered:
		var rdef: Dictionary = template.get_resource_definition(str(resource_id))
		if rdef.is_empty():
			continue
		var gain: float = float(rdef.get("use_cultivation_gain", 0))
		if gain > 0.0 and host.get_item_count(str(resource_id)) > 0:
			return str(resource_id)
	return ""

## 区域邻接表（按连接双向处理）。
static func build_adjacency(world: WorldInstance) -> Dictionary:
	var adjacency: Dictionary = {}
	if world == null:
		return adjacency
	if not world._adjacency_cache.is_empty():
		return world._adjacency_cache
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid: String = str(region.get("region_id", ""))
		if rid == "":
			continue
		if not adjacency.has(rid):
			adjacency[rid] = []
		var conns = region.get("connections", [])
		if typeof(conns) == TYPE_ARRAY:
			for target in conns:
				var tid: String = str(target)
				if not adjacency[rid].has(tid):
					adjacency[rid].append(tid)
				if not adjacency.has(tid):
					adjacency[tid] = []
				if not adjacency[tid].has(rid):
					adjacency[tid].append(rid)
	world._adjacency_cache = adjacency
	return adjacency

static func are_regions_adjacent(world: WorldInstance, from_region_id: String, to_region_id: String) -> bool:
	var adjacency: Dictionary = build_adjacency(world)
	var neighbors: Array = adjacency.get(from_region_id, [])
	return neighbors.has(to_region_id)

## BFS 最短路径，返回 [from, ..., to]；不可达返回 []。
static func find_path(world: WorldInstance, from_region_id: String, to_region_id: String) -> Array:
	if world != null:
		from_region_id = world.resolve_region_id(from_region_id)
		to_region_id = world.resolve_region_id(to_region_id)
	if from_region_id == to_region_id:
		return [from_region_id]
	if world == null or from_region_id == "" or to_region_id == "":
		return []
	var adjacency: Dictionary = build_adjacency(world)
	if not adjacency.has(from_region_id) or not adjacency.has(to_region_id):
		return []
	var queue: Array = [from_region_id]
	var came_from: Dictionary = {from_region_id: ""}
	var head: int = 0
	while head < queue.size():
		var current: String = str(queue[head])
		head += 1
		if current == to_region_id:
			break
		for neighbor_raw in adjacency.get(current, []):
			var neighbor: String = str(neighbor_raw)
			if came_from.has(neighbor):
				continue
			came_from[neighbor] = current
			queue.append(neighbor)
	if not came_from.has(to_region_id):
		return []
	var path: Array = []
	var cursor: String = to_region_id
	while cursor != "":
		path.push_front(cursor)
		cursor = str(came_from.get(cursor, ""))
	return path

## BFS 找到离 from_region_id 最近的、满足 flag 为 true 的区域（不含出发点）。
static func find_nearest_region_with_flag(world: WorldInstance, from_region_id: String, flag_name: String) -> String:
	if world == null:
		return ""
	from_region_id = world.resolve_region_id(from_region_id)
	var adjacency: Dictionary = build_adjacency(world)
	if not adjacency.has(from_region_id):
		return ""
	var visited: Dictionary = {from_region_id: true}
	var queue: Array = []
	for neighbor_raw in adjacency.get(from_region_id, []):
		var neighbor: String = str(neighbor_raw)
		if not visited.has(neighbor):
			visited[neighbor] = true
			queue.append(neighbor)
	var head: int = 0
	while head < queue.size():
		var current: String = str(queue[head])
		head += 1
		var region: Dictionary = world.get_region(current)
		if bool(region.get(flag_name, false)):
			return current
		for next_raw in adjacency.get(current, []):
			var next_id: String = str(next_raw)
			if not visited.has(next_id):
				visited[next_id] = true
				queue.append(next_id)
	return ""
