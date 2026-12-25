class_name FactionManager
extends RefCounted
## 势力管理：成员、首领、资源、声望、控制区域、势力目标、势力间关系、成员贡献。
## 支持招募、发布/完成势力任务、发放修炼资源、晋升、离宗、势力交易、关系变化与首领死亡继任。
## 不做大规模宗门战争。配置来源：data/factions.json。

const CONFIG_PATH := "res://data/factions.json"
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

static func initialize_world_factions(world) -> void:
	if world == null:
		return
	# 已初始化且无人物归属变化：直接返回，避免每日全量补齐
	if world._factions_initialized and world.faction_states.size() >= world.factions.size() and not world.factions.is_empty():
		return
	var cfg := get_config()
	var initial: Dictionary = cfg.get("initial", {})
	var default_relations: Dictionary = cfg.get("default_relations", {})
	var goals_map: Dictionary = cfg.get("faction_goals", {})
	for raw in world.factions:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var fid: String = str(raw.get("faction_id", ""))
		if fid == "":
			continue
		var state: Dictionary = world.faction_states.get(fid, {}) if typeof(world.faction_states.get(fid, {})) == TYPE_DICTIONARY else {}
		var is_new: bool = state.is_empty()
		if is_new:
			state = {
				"faction_id": fid,
				"leader_id": str(raw.get("leader_character_id", "")),
				"members": [],
				"former_members": [],
				"resources": {},
				"reputation": int(initial.get("base_reputation", 10)),
				"controlled_regions": [],
				"goals": goals_map.get(fid, ["立足当前疆域，守护门下"]).duplicate(),
				"relations": {},
				"contributions": {},
				"tasks": [],
				"task_seq": 0,
				"history": [],
				"last_income_day": 0,
				"base_resources_seeded": false,
			}
			# 初始资源（按世界星级资源倍率缩放；势力强度随星级提升）
			var base_res = initial.get("base_resources", {})
			var res_mult: float = world.get_resource_multiplier() if world.has_method("get_resource_multiplier") else 1.0
			if typeof(base_res) == TYPE_DICTIONARY:
				for rid in base_res:
					state["resources"][str(rid)] = int(round(float(base_res[rid]) * res_mult))
			var home: String = str(raw.get("home_region_id", ""))
			if home != "":
				state["controlled_regions"] = [home]
		# 成员与贡献补齐
		if not state.has("members") or typeof(state["members"]) != TYPE_ARRAY:
			state["members"] = []
		if not state.has("contributions") or typeof(state["contributions"]) != TYPE_DICTIONARY:
			state["contributions"] = {}
		for c in world.get_faction_members(fid, true):
			if not state["members"].has(c.character_id):
				state["members"].append(c.character_id)
			if not state["contributions"].has(c.character_id):
				state["contributions"][c.character_id] = int(c.faction_contribution)
			world.profile_inc("faction_initialize_members_scanned")
		# 初始资源按成员数量补充（仅新初始化时发放一次，读档/重复初始化幂等）
		if not bool(state.get("base_resources_seeded", false)):
			var per_member = initial.get("base_resources_per_member", {})
			if is_new and typeof(per_member) == TYPE_DICTIONARY and int(state.get("last_income_day", 0)) == 0 and state.get("history", []).is_empty():
				if not state.has("resources") or typeof(state["resources"]) != TYPE_DICTIONARY:
					state["resources"] = {}
				for rid in per_member:
					state["resources"][str(rid)] = int(state["resources"].get(str(rid), 0)) + int(per_member[rid]) * state["members"].size()
			state["base_resources_seeded"] = true
		# 势力间关系
		var rel_map: Dictionary = default_relations.get(fid, {})
		for other in world.factions:
			if typeof(other) != TYPE_DICTIONARY:
				continue
			var oid: String = str(other.get("faction_id", ""))
			if oid == "" or oid == fid:
				continue
			if not state["relations"].has(oid):
				state["relations"][oid] = int(rel_map.get(oid, 0))
		# leader 同步
		if state.get("leader_id", "") == "":
			state["leader_id"] = str(raw.get("leader_character_id", ""))
		raw["leader_character_id"] = state.get("leader_id", raw.get("leader_character_id", ""))
		world.faction_states[fid] = state
	world._factions_initialized = true

static func get_faction_state(world, faction_id: String) -> Dictionary:
	if world == null or faction_id == "":
		return {}
	if not world.faction_states.has(faction_id):
		initialize_world_factions(world)
	return world.faction_states.get(faction_id, {})

static func get_faction_definition(world, faction_id: String) -> Dictionary:
	if world == null:
		return {}
	for f in world.factions:
		if typeof(f) == TYPE_DICTIONARY and str(f.get("faction_id", "")) == faction_id:
			return f
	return {}

static func get_faction_type(world, faction_id: String) -> String:
	return str(get_faction_definition(world, faction_id).get("type", ""))

static func get_members(world, faction_id: String, alive_only: bool = true) -> Array:
	var result: Array = []
	var state := get_faction_state(world, faction_id)
	for cid in state.get("members", []):
		var c: CharacterInstance = world.get_character(str(cid))
		if c != null and (not alive_only or c.alive) and c.faction_id == faction_id:
			result.append(c)
	return result

static func get_relation(world, faction_a: String, faction_b: String) -> int:
	if faction_a == faction_b:
		return 100
	var state := get_faction_state(world, faction_a)
	var rels = state.get("relations", {})
	return int(rels.get(faction_b, 0)) if typeof(rels) == TYPE_DICTIONARY else 0

static func change_relation(world, faction_a: String, faction_b: String, delta: int) -> void:
	if faction_a == "" or faction_b == "" or faction_a == faction_b:
		return
	var a := get_faction_state(world, faction_a)
	var b := get_faction_state(world, faction_b)
	if a.is_empty() or b.is_empty():
		return
	if not a.has("relations"):
		a["relations"] = {}
	if not b.has("relations"):
		b["relations"] = {}
	a["relations"][faction_b] = clampi(int(a["relations"].get(faction_b, 0)) + delta, -100, 100)
	b["relations"][faction_a] = clampi(int(b["relations"].get(faction_a, 0)) + delta, -100, 100)

static func get_controlled_regions(world, faction_id: String) -> Array:
	var state := get_faction_state(world, faction_id)
	var r = state.get("controlled_regions", [])
	return r.duplicate() if typeof(r) == TYPE_ARRAY else []

static func get_region_owner(world, region_id: String) -> String:
	if world == null:
		return ""
	for fid in world.faction_states:
		var state = world.faction_states[fid]
		if typeof(state) == TYPE_DICTIONARY and state.get("controlled_regions", []).has(region_id):
			return str(fid)
	# 兼容尚未初始化状态的世界
	for f in world.factions:
		if typeof(f) == TYPE_DICTIONARY and str(f.get("home_region_id", "")) == region_id:
			return str(f.get("faction_id", ""))
	return ""

static func set_region_control(world, faction_id: String, region_id: String, controlled: bool = true) -> void:
	var state := get_faction_state(world, faction_id)
	if state.is_empty():
		return
	if controlled:
		for fid in world.faction_states:
			var st = world.faction_states[fid]
			if typeof(st) == TYPE_DICTIONARY and fid != faction_id:
				st["controlled_regions"].erase(region_id)
		if not state["controlled_regions"].has(region_id):
			state["controlled_regions"].append(region_id)
	else:
		state["controlled_regions"].erase(region_id)

static func get_contribution(world, faction_id: String, character_id: String) -> int:
	var state := get_faction_state(world, faction_id)
	var contribs = state.get("contributions", {})
	return int(contribs.get(character_id, 0)) if typeof(contribs) == TYPE_DICTIONARY else 0

static func add_contribution(world, character, amount: int) -> void:
	if world == null or character == null or character.faction_id == "" or amount == 0:
		return
	var state := get_faction_state(world, character.faction_id)
	if state.is_empty():
		return
	if not state.has("contributions"):
		state["contributions"] = {}
	state["contributions"][character.character_id] = maxi(0, int(state["contributions"].get(character.character_id, 0)) + amount)
	character.faction_contribution = maxi(0, int(character.faction_contribution) + amount)

static func _ctx_apply_cultivation(world, character, amount: int, source: String, ctx: Dictionary) -> int:
	if amount <= 0:
		return 0
	var sim = ctx.get("world_simulation", null)
	if sim != null and sim.has_method("apply_cultivation"):
		return int(sim.apply_cultivation(world, character, amount, source, true, null, true))
	character.cultivation_progress += amount
	return amount

static func _emit(world, ctx: Dictionary, event_type: String, participants: Array, location_id: String, state_changes: Dictionary, params: Dictionary) -> Dictionary:
	var em = ctx.get("event_manager", null)
	if em != null:
		return em.record_event(world, event_type, participants, location_id, state_changes, params)
	return {}

# ---------------------------------------------------------------------------
# 每日势力推进
# ---------------------------------------------------------------------------

static func on_world_day(world, ctx: Dictionary = {}) -> Array:
	var changes: Array = []
	if world == null:
		return changes
	var cfg := get_config()
	var day: int = int(world.world_time)
	var income: Dictionary = cfg.get("income", {})
	var interval: int = maxi(1, int(income.get("interval_days", 7)))
	var member_check_interval: int = maxi(1, int(cfg.get("member_check_interval_days", 3)))
	for fid in world.faction_states.keys():
		var state: Dictionary = world.faction_states[fid]
		if typeof(state) != TYPE_DICTIONARY:
			continue
		if day - int(state.get("last_income_day", 0)) >= interval:
			state["last_income_day"] = day
			var regions: Array = state.get("controlled_regions", [])
			var per_region: Dictionary = income.get("per_controlled_region", {})
			var res_mult_day: float = world.get_resource_multiplier() if world.has_method("get_resource_multiplier") else 1.0
			for rid in per_region:
				if not state.has("resources"):
					state["resources"] = {}
				state["resources"][str(rid)] = int(state["resources"].get(str(rid), 0)) + maxi(1, int(round(float(per_region[rid]) * res_mult_day))) * maxi(1, regions.size())
		# 成员状态：晋升检查 / 离宗检查（分批低频，避免每个世界日遍历全部成员）
		if day > 0 and day - int(state.get("last_member_check_day", 0)) >= member_check_interval:
			state["last_member_check_day"] = day
			var members_copy: Array = state.get("members", []).duplicate()
			for cid in members_copy:
				var c: CharacterInstance = world.get_character(str(cid))
				if c == null or not c.alive or c.faction_id != str(fid):
					state["members"].erase(cid)
					continue
				var promoted := try_promote(world, c, ctx)
				if promoted != "":
					changes.append({"type": "promotion", "faction_id": fid, "character_id": c.character_id, "status": promoted})
		# 离宗检查（低频率、规则驱动）
		var leave_cfg: Dictionary = cfg.get("leave", {})
		var check_interval: int = maxi(1, int(leave_cfg.get("check_interval_days", 10)))
		if day % check_interval == 0 and day > 0:
			for c in get_members(world, str(fid), true):
				if _should_leave(world, c, str(fid)):
					if member_leave(world, c, "与首领矛盾激化，选择离开", ctx):
						changes.append({"type": "leave", "faction_id": fid, "character_id": c.character_id})
	return changes

static func _should_leave(world, character, faction_id: String) -> bool:
	var state := get_faction_state(world, faction_id)
	var leader_id: String = str(state.get("leader_id", ""))
	if leader_id == "" or leader_id == character.character_id:
		return false
	var leave_cfg: Dictionary = get_config().get("leave", {})
	var threshold: int = int(leave_cfg.get("leader_hostility_threshold", 40))
	var rec: Dictionary = RelationshipManager.get_record(world, character.character_id, leader_id)
	if rec.is_empty():
		return false
	return int(rec.get("hostility", 0)) >= threshold and int(rec.get("affection", 0)) < 0

# ---------------------------------------------------------------------------
# 招募 / 离宗
# ---------------------------------------------------------------------------

static func can_recruit(world, faction_id: String, target_id: String, recruiter_id: String = "") -> String:
	if world == null:
		return "无效世界"
	var state := get_faction_state(world, faction_id)
	if state.is_empty():
		return "势力不存在"
	var target: CharacterInstance = world.get_character(target_id)
	if target == null:
		return "目标人物不存在"
	if not target.alive:
		return "目标人物已死亡"
	if target.faction_id != "":
		return "目标已有归属势力"
	var cfg: Dictionary = get_config().get("recruit", {})
	var leader_id: String = str(state.get("leader_id", ""))
	var recruiter: CharacterInstance = world.get_character(recruiter_id) if recruiter_id != "" else world.get_character(leader_id)
	if bool(cfg.get("allow_home_region", true)):
		var regions := get_controlled_regions(world, faction_id)
		if regions.has(target.location_id):
			return ""
	if recruiter != null:
		var rec := RelationshipManager.get_record(world, target.character_id, recruiter.character_id)
		if not rec.is_empty() and int(rec.get("affection", 0)) >= int(cfg.get("min_leader_affection", 10)):
			return ""
		if target.character_id == recruiter.character_id:
			return "不能招募自己"
	return "目标不在势力控制区域或与招募者关系不足"

static func recruit(world, faction_id: String, target_id: String, recruiter_id: String = "", ctx: Dictionary = {}) -> Dictionary:
	var reason := can_recruit(world, faction_id, target_id, recruiter_id)
	if reason != "":
		return {"ok": false, "reason": reason}
	var target: CharacterInstance = world.get_character(target_id)
	var state := get_faction_state(world, faction_id)
	var cfg: Dictionary = get_config().get("recruit", {})
	var ftype := get_faction_type(world, faction_id)
	var status_map: Dictionary = cfg.get("status_by_faction_type", {})
	var status := str(status_map.get(ftype, "outer_disciple"))
	target.faction_id = faction_id
	target.social_status = status
	if not state["members"].has(target_id):
		state["members"].append(target_id)
	if not state.get("contributions", {}).has(target_id):
		state["contributions"][target_id] = 0
	target.faction_contribution = 0
	var leader_id: String = str(state.get("leader_id", ""))
	var bonus: Dictionary = cfg.get("relation_bonus", {})
	if leader_id != "" and leader_id != target_id:
		RelationshipManager.ensure_record(world, target_id, leader_id)
		RelationshipManager.ensure_record(world, leader_id, target_id)
		var deltas: Dictionary = bonus.duplicate()
		if not deltas.is_empty():
			RelationshipManager.apply_directed_delta(world, target_id, leader_id, deltas)
			RelationshipManager.apply_directed_delta(world, leader_id, target_id, deltas)
		RelationshipManager.add_tag(world, target_id, leader_id, RelationshipManager.TAG_SAME_SECT)
		RelationshipManager.add_tag(world, leader_id, target_id, RelationshipManager.TAG_SAME_SECT)
	var ev := _emit(world, ctx, "faction_recruited", [target_id], target.location_id, {"faction_id": faction_id, "status": status}, {"character_name": target.name, "faction_name": world.get_faction_name(faction_id)})
	state["history"].append({"day": world.world_time, "type": "recruit", "character_id": target_id})
	return {"ok": true, "reason": "", "status": status, "event_id": str(ev.get("event_id", ""))}

static func member_leave(world, character, reason: String = "主动离开", ctx: Dictionary = {}) -> bool:
	if world == null or character == null or not character.alive or character.faction_id == "":
		return false
	var fid: String = str(character.faction_id)
	var state := get_faction_state(world, fid)
	if state.is_empty():
		return false
	var leave_cfg: Dictionary = get_config().get("leave", {})
	state["members"].erase(character.character_id)
	if not state.has("former_members") or typeof(state["former_members"]) != TYPE_ARRAY:
		state["former_members"] = []
	if not state["former_members"].has(character.character_id):
		state["former_members"].append(character.character_id)
	state["history"].append({"day": world.world_time, "type": "leave", "character_id": character.character_id, "reason": reason})
	var leader_id: String = str(state.get("leader_id", ""))
	if leader_id != "" and leader_id != character.character_id:
		RelationshipManager.apply_directed_delta(world, character.character_id, leader_id, {"familiarity": -3, "affection": -6, "trust": -5, "hostility": 5})
		RelationshipManager.remove_tag(world, character.character_id, leader_id, RelationshipManager.TAG_SAME_SECT)
		RelationshipManager.remove_tag(world, leader_id, character.character_id, RelationshipManager.TAG_SAME_SECT)
	character.faction_id = ""
	character.social_status = "resident"
	state["reputation"] = maxi(0, int(state.get("reputation", 0)) - int(leave_cfg.get("reputation_penalty", 2)))
	_emit(world, ctx, "faction_left", [character.character_id], character.location_id, {"faction_id": fid, "reason": reason}, {"character_name": character.name, "faction_name": world.get_faction_name(fid), "reason": reason})
	GoalManager.rebalance_after_event(world, character, "freedom_chosen", int(world.world_time), ctx)
	return true

# ---------------------------------------------------------------------------
# 势力任务
# ---------------------------------------------------------------------------

static func issue_task(world, faction_id: String, member_id: String, ctx: Dictionary = {}) -> Dictionary:
	var state := get_faction_state(world, faction_id)
	if state.is_empty():
		return {"ok": false, "reason": "势力不存在"}
	var member: CharacterInstance = world.get_character(member_id)
	if member == null or not member.alive or member.faction_id != faction_id:
		return {"ok": false, "reason": "成员不属于该势力"}
	# 同一成员仅保留一个开放委托
	for t in state.get("tasks", []):
		if typeof(t) == TYPE_DICTIONARY and str(t.get("member_id", "")) == member_id and str(t.get("state", "")) == "open":
			return {"ok": true, "reason": "", "task": t}
	state["task_seq"] = int(state.get("task_seq", 0)) + 1
	var task := {"task_id": "ftask_%s_%d" % [faction_id, int(state["task_seq"])], "member_id": member_id, "faction_id": faction_id, "state": "open", "created_day": int(world.world_time), "completed_day": -1}
	state["tasks"].append(task)
	return {"ok": true, "reason": "", "task": task}

## 只保留开放委托与最近 keep 条已完成委托，避免长期模拟中任务数组无限增长导致查询退化。
## 完成数量仍由人物 faction_task_count 与事件/历史记录保存。
static func _prune_completed_tasks(state: Dictionary, keep: int = 50) -> void:
	var tasks = state.get("tasks", [])
	if typeof(tasks) != TYPE_ARRAY:
		return
	var non_open_indices: Array = []
	for i in range(tasks.size()):
		var t = tasks[i]
		if typeof(t) != TYPE_DICTIONARY or str(t.get("state", "")) != "open":
			non_open_indices.append(i)
	if non_open_indices.size() <= keep:
		return
	var remove_count: int = non_open_indices.size() - keep
	var remove_set: Dictionary = {}
	for j in range(remove_count):
		remove_set[int(non_open_indices[j])] = true
	var kept: Array = []
	for i2 in range(tasks.size()):
		if not remove_set.has(i2):
			kept.append(tasks[i2])
	state["tasks"] = kept

static func get_open_task(world, character) -> Dictionary:
	if world == null or character == null or character.faction_id == "":
		return {}
	var state := get_faction_state(world, character.faction_id)
	for t in state.get("tasks", []):
		if typeof(t) == TYPE_DICTIONARY and str(t.get("member_id", "")) == character.character_id and str(t.get("state", "")) == "open":
			return t
	return {}

static func complete_faction_task(world, character, ctx: Dictionary = {}, from_issued_task: bool = true) -> bool:
	if world == null or character == null or not character.alive or character.faction_id == "":
		return false
	var fid: String = str(character.faction_id)
	var state := get_faction_state(world, fid)
	if state.is_empty():
		return false
	if from_issued_task:
		var task := get_open_task(world, character)
		if task.is_empty():
			task = issue_task(world, fid, character.character_id, ctx).get("task", {})
		if task.is_empty():
			return false
		task["state"] = "completed"
		task["completed_day"] = int(world.world_time)
		_prune_completed_tasks(state, 50)
	var cfg: Dictionary = get_config().get("tasks", {})
	var contribution: int = int(cfg.get("contribution_per_task", 1))
	add_contribution(world, character, contribution)
	character.faction_task_count = int(character.faction_task_count) + 1
	var cultivation_reward: int = int(cfg.get("reward_cultivation", 0))
	if cultivation_reward > 0:
		_ctx_apply_cultivation(world, character, cultivation_reward, "faction_task", ctx)
	var reward_items: Dictionary = cfg.get("reward_items", {})
	for rid in reward_items:
		character.add_item(str(rid), int(reward_items[rid]))
	var bonus_item: String = ""
	var drop_pool = cfg.get("special_drop_pool", [])
	var drop_chance: float = clampf(float(cfg.get("special_drop_chance", 0.0)), 0.0, 1.0)
	if typeof(drop_pool) == TYPE_ARRAY and not drop_pool.is_empty() and drop_chance > 0.0:
		var dseed: int = int(hash("%s|%s|%d|faction_drop" % [world.world_id, character.character_id, int(world.world_time)])) & 0x7FFFFFFF
		var drng := RandomNumberGenerator.new()
		drng.seed = dseed if dseed != 0 else 1
		if drng.randf() < drop_chance:
			bonus_item = str(drop_pool[drng.randi_range(0, drop_pool.size() - 1)])
			if bonus_item != "":
				character.add_item(bonus_item, 1)
	if not state.has("resources"):
		state["resources"] = {}
	var gain: Dictionary = cfg.get("faction_resource_gain", {})
	for rid in gain:
		state["resources"][str(rid)] = int(state["resources"].get(str(rid), 0)) + int(gain[rid])
	# 任务带来的需求满足
	if character.needs.has("esteem"):
		character.needs["esteem"] = clampi(int(character.needs["esteem"]) - 12, 0, 100)
	_emit(world, ctx, "faction_task_completed", [character.character_id], character.location_id, {"faction_id": fid, "contribution": contribution, "cultivation_reward": cultivation_reward, "bonus_item": bonus_item}, {"character_name": character.name, "faction_name": world.get_faction_name(fid)})
	try_promote(world, character, ctx)
	return true

# ---------------------------------------------------------------------------
# 晋升 / 资源发放
# ---------------------------------------------------------------------------

static func try_promote(world, character, ctx: Dictionary = {}) -> String:
	if world == null or character == null or not character.alive or character.faction_id == "":
		return ""
	var ftype := get_faction_type(world, character.faction_id)
	var state := get_faction_state(world, character.faction_id)
	var leader_id: String = str(state.get("leader_id", ""))
	if character.character_id == leader_id:
		return ""
	for rule in get_config().get("promotion", []):
		if typeof(rule) != TYPE_DICTIONARY:
			continue
		if str(rule.get("faction_type", "")) != ftype:
			continue
		if str(rule.get("from", "")) != character.social_status:
			continue
		var contribution: int = maxi(int(character.faction_contribution), get_contribution(world, character.faction_id, character.character_id))
		if contribution < int(rule.get("min_contribution", 0)):
			continue
		if int(character.realm) < int(rule.get("min_realm", 0)):
			continue
		var old_status: String = str(character.social_status)
		character.social_status = str(rule.get("to", old_status))
		character.reputation = mini(100, int(character.reputation) + 6)
		character.personal_history.append({"world_day": int(world.world_time), "type": "promotion", "from": old_status, "to": character.social_status, "text": "晋升为 %s" % character.social_status})
		state["history"].append({"day": world.world_time, "type": "promotion", "character_id": character.character_id, "to": character.social_status})
		_emit(world, ctx, "faction_promotion", [character.character_id], character.location_id, {"faction_id": character.faction_id, "from": old_status, "to": character.social_status}, {"character_name": character.name, "faction_name": world.get_faction_name(character.faction_id), "status": character.social_status})
		return character.social_status
	return ""

static func provide_cultivation_resource(world, faction_id: String, member_id: String, resource_id: String = "", ctx: Dictionary = {}) -> Dictionary:
	var state := get_faction_state(world, faction_id)
	if state.is_empty():
		return {"ok": false, "reason": "势力不存在"}
	var member: CharacterInstance = world.get_character(member_id)
	if member == null or not member.alive or member.faction_id != faction_id:
		return {"ok": false, "reason": "成员不属于该势力"}
	var cfg: Dictionary = get_config().get("provide_resource", {})
	if resource_id == "":
		resource_id = str(cfg.get("default_item", "cultivation_pill"))
	var resources: Dictionary = state.get("resources", {})
	if int(resources.get(resource_id, 0)) < 1:
		return {"ok": false, "reason": "势力资源不足"}
	resources[resource_id] = int(resources[resource_id]) - 1
	member.add_item(resource_id, 1)
	add_contribution(world, member, int(cfg.get("contribution_gain", 1)))
	var leader_id: String = str(state.get("leader_id", ""))
	if leader_id != "" and leader_id != member_id:
		var bonus: Dictionary = cfg.get("relation_bonus", {})
		if not bonus.is_empty():
			RelationshipManager.apply_directed_delta(world, member_id, leader_id, bonus)
		RelationshipManager.add_tag(world, member_id, leader_id, str(cfg.get("tag_receiver_owes", RelationshipManager.TAG_BENEFACTOR)))
	_emit(world, ctx, "faction_resource_granted", [member_id], member.location_id, {"faction_id": faction_id, "resource_id": resource_id, "amount": 1}, {"character_name": member.name, "faction_name": world.get_faction_name(faction_id), "resource_name": resource_id})
	return {"ok": true, "reason": "", "resource_id": resource_id}

# ---------------------------------------------------------------------------
# 势力交易 / 首领继任
# ---------------------------------------------------------------------------

static func faction_trade(world, faction_a: String, faction_b: String, give_resource: String, amount: int, ctx: Dictionary = {}) -> Dictionary:
	if faction_a == faction_b or faction_a == "" or faction_b == "":
		return {"ok": false, "reason": "势力交易对象无效"}
	var cfg: Dictionary = get_config().get("trade", {})
	if amount <= 0 or amount > int(cfg.get("max_amount", 5)):
		return {"ok": false, "reason": "交易数量不合法"}
	var rel_now := get_relation(world, faction_a, faction_b)
	if rel_now < int(cfg.get("min_relation", -20)):
		return {"ok": false, "reason": "双方关系过差"}
	var a := get_faction_state(world, faction_a)
	var b := get_faction_state(world, faction_b)
	if a.is_empty() or b.is_empty():
		return {"ok": false, "reason": "势力不存在"}
	if int(a.get("resources", {}).get(give_resource, 0)) < amount:
		return {"ok": false, "reason": "势力资源不足"}
	a["resources"][give_resource] = int(a["resources"][give_resource]) - amount
	b["resources"][give_resource] = int(b["resources"].get(give_resource, 0)) + amount
	change_relation(world, faction_a, faction_b, int(cfg.get("relation_gain", 3)))
	_emit(world, ctx, "faction_trade", [], "", {"faction_a": faction_a, "faction_b": faction_b, "resource_id": give_resource, "amount": amount}, {"faction_a": world.get_faction_name(faction_a), "faction_b": world.get_faction_name(faction_b), "resource_name": give_resource, "amount": amount})
	return {"ok": true, "reason": "", "amount": amount}

static func handle_leader_death(world, character, ctx: Dictionary = {}) -> Dictionary:
	if world == null or character == null:
		return {}
	var was_leader_of: String = ""
	for fid in world.faction_states.keys():
		var state = world.faction_states[fid]
		if typeof(state) != TYPE_DICTIONARY:
			continue
		if state.get("members", []).has(character.character_id):
			state["members"].erase(character.character_id)
		if str(state.get("leader_id", "")) == character.character_id:
			was_leader_of = str(fid)
			break
	if was_leader_of == "":
		# 也可能角色是首领但不在 member 列表
		for fid in world.faction_states.keys():
			var state2 = world.faction_states[fid]
			if typeof(state2) == TYPE_DICTIONARY and str(state2.get("leader_id", "")) == character.character_id:
				was_leader_of = str(fid)
				state2["members"].erase(character.character_id)
				break
	if was_leader_of == "":
		return {}
	var state := get_faction_state(world, was_leader_of)
	if not state.has("former_members") or typeof(state["former_members"]) != TYPE_ARRAY:
		state["former_members"] = []
	if not state["former_members"].has(character.character_id):
		state["former_members"].append(character.character_id)
	var cfg: Dictionary = get_config().get("succession", {})
	var best_id := ""
	var best_score := -INF
	for c in get_members(world, was_leader_of, true):
		if c.character_id == character.character_id:
			continue
		var level: int = int(get_config().get("status_levels", {}).get(c.social_status, 0))
		var score: float = float(c.realm) * float(cfg.get("realm_weight", 10.0)) + float(maxi(c.faction_contribution, get_contribution(world, was_leader_of, c.character_id))) * float(cfg.get("contribution_weight", 3.0)) + float(c.reputation) * float(cfg.get("reputation_weight", 0.2)) + float(level) * float(cfg.get("social_level_weight", 2.0))
		if score > best_score or (is_equal_approx(score, best_score) and c.character_id < best_id):
			best_score = score
			best_id = c.character_id
	state["leader_id"] = best_id
	state["history"].append({"day": int(world.world_time), "type": "succession", "old_leader": character.character_id, "new_leader": best_id})
	for raw in world.factions:
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("faction_id", "")) == was_leader_of:
			raw["leader_character_id"] = best_id
			break
	if best_id != "":
		var new_leader: CharacterInstance = world.get_character(best_id)
		if new_leader != null:
			new_leader.social_status = "leader"
			new_leader.reputation = mini(100, int(new_leader.reputation) + 10)
			new_leader.personal_history.append({"world_day": int(world.world_time), "type": "faction_succession", "faction_id": was_leader_of, "text": "继任 %s 首领" % world.get_faction_name(was_leader_of)})
	_emit(world, ctx, "faction_succession", [character.character_id, best_id] if best_id != "" else [character.character_id], character.location_id, {"faction_id": was_leader_of, "old_leader_id": character.character_id, "new_leader_id": best_id}, {"faction_name": world.get_faction_name(was_leader_of), "old_leader": character.name, "new_leader": (world.get_character(best_id).name if best_id != "" else "无人继任")})
	return {"faction_id": was_leader_of, "old_leader_id": character.character_id, "new_leader_id": best_id}

