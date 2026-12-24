extends Node
## WorldSimulation：已连接世界的后台推进与宿主行动执行。
## 由 TickManager.tick 信号驱动（每次主世界 tick 推进 days_per_main_tick 个世界日），
## 同时提供 advance_world_days 批量推进接口供测试与未来离线模拟使用。
## 候选世界不推进、不结算；所有已连接世界（无论玩家当前在哪个世界）都按世界时间持续成长。
## 所有随机均来自 world.rng_state，可复现。

signal world_advanced(world_id: String, days: int)
signal host_action_performed(world_id: String, host_id: String, action_id: String)

const GAME_CONFIG_PATH := "res://data/game_config.json"

@onready var game_state: Node = get_node("../GameState")
@onready var building_manager: Node = get_node("../BuildingManager")
@onready var world_manager: Node = get_node("../WorldManager")
@onready var system_manager: Node = get_node("../SystemManager")
@onready var quest_manager: Node = get_node("../QuestManager")
@onready var event_manager: Node = get_node("../EventManager")
@onready var decision_manager: Node = get_node("../DecisionManager")
@onready var combat_manager: Node = get_node_or_null("../CombatManager")

var _world_cfg: Dictionary = {}
var _ai_cfg: Dictionary = {}
var _char_cfg: Dictionary = {}
var _life_cfg: Dictionary = {}
# 性能分析开关（默认关闭；tests/profile_runner.gd 打开）
var profile_enabled: bool = false
var profile_stats: Dictionary = {}
var profile_counts: Dictionary = {}

func _prof_add(key: String, usec: int) -> void:
	if not profile_enabled:
		return
	profile_stats[key] = int(profile_stats.get(key, 0)) + usec

func _prof_inc(key: String, amount: int = 1) -> void:
	if profile_enabled:
		profile_counts[key] = int(profile_counts.get(key, 0)) + amount

func reset_profile() -> void:
	profile_stats.clear()
	profile_counts.clear()

func _ready() -> void:
	var parsed: Dictionary = _read_json(GAME_CONFIG_PATH)
	_world_cfg = _dict_or_empty(parsed.get("world", {}))
	_ai_cfg = _dict_or_empty(parsed.get("ai", {}))
	_char_cfg = _dict_or_empty(parsed.get("character_behavior", {}))
	_life_cfg = _dict_or_empty(LifeSimulation.get_config())

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _dict_or_empty(value) -> Dictionary:
	return value.duplicate(true) if typeof(value) == TYPE_DICTIONARY else {}

# ---------------------------------------------------------------------------
# 主循环推进
# ---------------------------------------------------------------------------

## 每次主世界 tick 调用一次：推进所有已连接世界。
func on_main_tick() -> void:
	var days: int = maxi(0, int(_world_cfg.get("days_per_main_tick", 1)))
	if days <= 0:
		return
	for world in world_manager.get_connected_worlds():
		advance_world_days(world.world_id, days)

## 批量推进接口（测试 / 未来离线结算）：只对已连接世界生效；候选世界冻结。
func advance_world_days(world_id: String, days: int) -> int:
	var world: WorldInstance = world_manager.get_connected_world(world_id)
	if world == null or days <= 0:
		return 0
	var max_days: int = maxi(days, int(_world_cfg.get("max_world_time_days", 999999)))
	var simulated: int = 0
	for i in range(mini(days, max_days)):
		_simulate_day(world)
		simulated += 1
	if simulated > 0:
		world_advanced.emit(world_id, simulated)
	return simulated

func _sim_ctx() -> Dictionary:
	return {
		"event_manager": event_manager,
		"system_manager": system_manager,
		"quest_manager": quest_manager,
		"world_manager": world_manager,
		"world_simulation": self,
		"decision_manager": decision_manager,
		"combat_manager": combat_manager,
		"game_state": game_state,
	}

## 按世界日而非宿主行动计时，参战或暂停行动也会过期。只遍历已投放的系统。
func _expire_host_advice(world: WorldInstance) -> void:
	for system_id in world.deployed_system_ids:
		var system: SystemInstance = system_manager.get_system(system_id)
		if system == null:
			continue
		var host := world.get_character(system.bound_host_id)
		if host == null or host.pending_advice.is_empty():
			continue
		if world.world_time > int(host.pending_advice.get("expires_day", -1)):
			host.pending_advice.clear()

func _simulate_day(world: WorldInstance) -> void:
	var t_day: int = Time.get_ticks_usec() if profile_enabled else 0
	world.world_time += 1
	var template: WorldDefinition = world_manager.get_world_definition(world)
	if template == null:
		return
	_expire_host_advice(world)
	var t0: int = Time.get_ticks_usec() if profile_enabled else 0
	var rng: RandomNumberGenerator = world.make_rng()
	var ctx: Dictionary = _sim_ctx()
	_prof_add("01_rng_and_ctx", Time.get_ticks_usec() - t0)
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	FactionManager.initialize_world_factions(world)
	_prof_add("02_faction_init", Time.get_ticks_usec() - t0)
	# 年龄/寿元/自然死亡
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	LifeSimulation.on_world_day(world, ctx)
	_prof_add("03_life", Time.get_ticks_usec() - t0)
	# 势力日推进（资源、晋升、离宗）
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	FactionManager.on_world_day(world, ctx)
	_prof_add("04_faction_day", Time.get_ticks_usec() - t0)
	# 人物行动（核心人物每日；普通 NPC 分批低频；大世界背景人物聚合计算）
	var tiered: bool = _tiering_enabled(world)
	if tiered:
		_mark_pending_decision_core(world)
		t0 = Time.get_ticks_usec() if profile_enabled else 0
		_simulate_characters_tiered(world, template, rng, ctx)
		_prof_add("05_06_tiered_actions", Time.get_ticks_usec() - t0)
	else:
		var npc_interval: int = maxi(1, int(_char_cfg.get("npc_interval_days", _world_cfg.get("npc_simulation_interval_days", 3))))
		var npc_index := 0
		for character in world.characters:
			if not (character is CharacterInstance):
				continue
			npc_index += 1
			if not character.alive:
				continue
			if character.ascended:
				continue
			if character.in_battle:
				continue
			if character.system_id != "":
				t0 = Time.get_ticks_usec() if profile_enabled else 0
				if character.is_competitor:
					CompetitionManager.simulate_competitor_day(world, template, character, rng, ctx)
				else:
					_simulate_host(world, template, character, rng)
				_prof_add("05_host_actions", Time.get_ticks_usec() - t0)
				_prof_inc("host_action_days")
			else:
				# 非宿主普通 NPC 低频：按世界日轮转，避免每日全量模拟
				if (npc_index - 1) % npc_interval != (world.world_time - 1) % npc_interval:
					continue
				t0 = Time.get_ticks_usec() if profile_enabled else 0
				_simulate_npc(world, template, character, rng)
				_prof_add("06_npc_actions", Time.get_ticks_usec() - t0)
				_prof_inc("npc_actions")
	# 剧情事件后续、《最后一渡》与动态事件（仅由真实条件/概率/冷却驱动）
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	StoryManager.on_world_day(world, template, rng, ctx)
	_prof_add("07_story", Time.get_ticks_usec() - t0)
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	DynamicEventManager.on_world_day(world, template, rng, ctx)
	_prof_add("08_dynamic_events", Time.get_ticks_usec() - t0)
	if world.is_competition_world():
		t0 = Time.get_ticks_usec() if profile_enabled else 0
		CompetitionManager.on_world_day(world, template, rng, ctx)
		_prof_add("08b_competition", Time.get_ticks_usec() - t0)
	# MVP 0.7：天魔污染结算（每 10 世界日；普通世界不自动污染）
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	CorruptionManager.run_pollution_tick(world, template, rng, ctx)
	_prof_add("08c_corruption", Time.get_ticks_usec() - t0)
	if not tiered:
		# 每个世界日结束时统一刷新已绑定宿主任务（兜底覆盖被动变化）
		t0 = Time.get_ticks_usec() if profile_enabled else 0
		for character in world.characters:
			if character is CharacterInstance and character.alive and character.system_id != "" and not character.is_competitor and not character.ascended:
				quest_manager.update_quests(world, character)
		_prof_add("09_quests", Time.get_ticks_usec() - t0)
		# 需求自然变化 + 目标完成/失败评估（规则判定）
		t0 = Time.get_ticks_usec() if profile_enabled else 0
		_decay_needs(world)
		_prof_add("10_needs", Time.get_ticks_usec() - t0)
		t0 = Time.get_ticks_usec() if profile_enabled else 0
		for character in world.characters:
			if character is CharacterInstance and character.alive and not character.ascended:
				GoalManager.evaluate_character(world, character, int(world.world_time), ctx)
		_prof_add("11_goals", Time.get_ticks_usec() - t0)
	# 周期人生摘要（规则；重要事件与事件历史保持不变）
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	MemoryManager.summarize_all(world)
	var summary_interval: int = MemoryManager.summary_interval_days()
	if summary_interval > 0 and int(world.world_time) % summary_interval == 0:
		var ai := get_node_or_null("../AIServiceClient")
		if ai != null and ai.has_method("can_use_ai_in_world") and bool(ai.can_use_ai_in_world(world)):
			var ai_req_count: int = 0
			for c in world.characters:
				if c is CharacterInstance and c.alive:
					var ar: Dictionary = ai.request_memory_summary(world, c)
					if bool(ar.get("queued", false)):
						ai_req_count += 1
					if ai_req_count >= 2:
						break
	_prof_add("12_memory_summary", Time.get_ticks_usec() - t0)
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	world.set_rng_state_from(rng)
	_prof_add("13_rng_save", Time.get_ticks_usec() - t0)
	_prof_add("00_total_day", Time.get_ticks_usec() - t_day)
	_prof_inc("world_days")

func _simulate_host(world: WorldInstance, template: WorldDefinition, host: CharacterInstance, rng: RandomNumberGenerator) -> void:
	if host.ascended:
		host.action_state = "ascended"
		host.current_action = "ascended"
		return
	var system: SystemInstance = system_manager.get_system(host.system_id)
	if system == null or not system.is_deployed() or not host.alive:
		host.action_state = "idle"
		return
	# 0.7：完全墮魔/失控状态暂停正常系统行动（由污染救援/净化事件推进）
	if host.system_suspended or host.demon_fallen:
		host.action_state = "corrupted_idle"
		host.current_action = "corrupted_idle"
		return
	var system_def: Dictionary = system_manager.get_system_definition(system.system_type_id)
	var quest_info: Dictionary = _build_quest_info(world, host)
	var choice: Dictionary = HostBehavior.choose_action(world, host, template, system, system_def, _ai_cfg, rng, quest_info)
	var action_id: String = str(choice.get("action", "idle"))
	perform_host_action(world, host, action_id, choice, rng)

func _simulate_npc(world: WorldInstance, template: WorldDefinition, npc: CharacterInstance, rng: RandomNumberGenerator) -> void:
	if npc.ascended:
		npc.action_state = "ascended"
		return
	# 普通 NPC 独立人生模拟：与宿主共用基础行动规则与执行器（不依赖系统）
	var t_choose: int = Time.get_ticks_usec() if profile_enabled else 0
	var choice: Dictionary = CharacterBehavior.choose_action(world, npc, template, _char_cfg, rng)
	if profile_enabled:
		_prof_add("06a_npc_choose", Time.get_ticks_usec() - t_choose)
	var action_id: String = str(choice.get("action", "idle"))
	if action_id == "idle":
		npc.action_state = "idle"
		npc.current_action = "idle"
		return
	var t_perform: int = Time.get_ticks_usec() if profile_enabled else 0
	perform_host_action(world, npc, action_id, choice, rng)
	if profile_enabled:
		_prof_add("06b_npc_perform", Time.get_ticks_usec() - t_perform)

# ---------------------------------------------------------------------------
# MVP 0.5.1 分层世界模拟（核心每日 / 普通分批 / 背景低频聚合）
# ---------------------------------------------------------------------------

func _tiering_enabled(world: WorldInstance) -> bool:
	var threshold: int = maxi(1, int(_world_cfg.get("tiering_threshold", 40)))
	return world.characters.size() > threshold

func _is_core_character(world: WorldInstance, c: CharacterInstance) -> bool:
	if c.system_id != "":
		return true
	# 仅实际势力首领为核心（避免克隆/旧数据中多人带 leader 社会身份时全部升格为核心）
	if c.social_status == "leader" and c.faction_id != "":
		var fstate = world.faction_states.get(c.faction_id, {})
		if typeof(fstate) == TYPE_DICTIONARY and str(fstate.get("leader_id", "")) == c.character_id:
			return true
	return world._core_ids.has(c.character_id)

func _is_active_npc(world: WorldInstance, c: CharacterInstance) -> bool:
	if world.candidate_host_ids.has(c.character_id):
		return true
	if int(c.reputation) >= 20:
		return true
	if c.social_status == "elder" or c.social_status == "inner_disciple":
		return true
	if c.master_id != "" or not c.apprentices.is_empty():
		return true
	return false

func _mark_pending_decision_core(world: WorldInstance) -> void:
	world._core_ids.clear()
	var pending_count: int = 0
	for did in world.decisions:
		var d = world.decisions[did]
		if typeof(d) != TYPE_DICTIONARY or str(d.get("state", "")) != "pending":
			continue
		pending_count += 1
		for key in ["character_id", "actor_id", "target_id"]:
			var cid: String = str(d.get(key, ""))
			if cid != "":
				world._core_ids[cid] = true
		var ctx = d.get("context", {})
		if typeof(ctx) == TYPE_DICTIONARY:
			for key in ["beneficiary_id", "master_id", "target_id", "other_id"]:
				var cid2: String = str(ctx.get(key, ""))
				if cid2 != "":
					world._core_ids[cid2] = true
	_prof_inc("pending_decisions_seen", pending_count)
	_prof_inc("core_ids_from_decisions", world._core_ids.size())
	# 重大剧情/进行中的《最后一渡》参与者视为核心人物
	if world.has_method("get_active_story_core_ids"):
		for cid3 in world.get_active_story_core_ids():
			world._core_ids[str(cid3)] = true

func _simulate_characters_tiered(world: WorldInstance, template: WorldDefinition, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var world_day: int = int(world.world_time)
	var normal_interval: int = maxi(1, int(_world_cfg.get("normal_interval_days", _char_cfg.get("npc_interval_days", 3))))
	var background_interval: int = maxi(1, int(_world_cfg.get("background_interval_days", 30)))
	for character in world.characters:
		if not (character is CharacterInstance) or not character.alive:
			continue
		if character.ascended:
			continue
		if character.in_battle:
			continue
		var c: CharacterInstance = character
		var order: int = int(world._char_order.get(c.character_id, 0))
		if _is_core_character(world, c):
			c._sim_tier = "core"
			if c.system_id != "":
				_prof_inc("tier_core_host")
			elif c.social_status == "leader":
				_prof_inc("tier_core_leader")
			else:
				_prof_inc("tier_core_decision")
			var t0: int = Time.get_ticks_usec() if profile_enabled else 0
			if c.system_id != "":
				if c.is_competitor:
					CompetitionManager.simulate_competitor_day(world, template, c, rng, ctx)
					_prof_add("05c_competitor_actions", Time.get_ticks_usec() - t0)
				else:
					_simulate_host(world, template, c, rng)
					quest_manager.update_quests(world, c)
					_prof_add("05_host_actions", Time.get_ticks_usec() - t0)
					_prof_inc("host_action_days")
			else:
				_simulate_npc(world, template, c, rng)
				_prof_add("06_npc_actions", Time.get_ticks_usec() - t0)
				_prof_inc("npc_actions")
			_prof_inc("tier_core_updates")
			_decay_needs_for(c, 1)
			if c.alive:
				GoalManager.evaluate_character(world, c, world_day, ctx)
			c._last_sim_day = world_day
		elif _is_active_npc(world, c):
			c._sim_tier = "normal"
			if (world_day - 1) % normal_interval != order % normal_interval:
				continue
			var elapsed: int = maxi(1, world_day - (int(c._last_sim_day) if int(c._last_sim_day) >= 0 else 0))
			c._last_sim_day = world_day
			var t1: int = Time.get_ticks_usec() if profile_enabled else 0
			_simulate_npc(world, template, c, rng)
			_prof_add("06_npc_actions", Time.get_ticks_usec() - t1)
			_prof_inc("npc_actions")
			_prof_inc("tier_normal_updates")
			_decay_needs_for(c, elapsed)
			if c.alive:
				GoalManager.evaluate_character(world, c, world_day, ctx)
		else:
			c._sim_tier = "background"
			if (world_day - 1) % background_interval != order % background_interval:
				continue
			var elapsed_bg: int = maxi(1, world_day - (int(c._last_sim_day) if int(c._last_sim_day) >= 0 else 0))
			c._last_sim_day = world_day
			var t2: int = Time.get_ticks_usec() if profile_enabled else 0
			_simulate_npc_background(world, template, c, rng, elapsed_bg, ctx)
			_prof_add("06b_background_actions", Time.get_ticks_usec() - t2)
			_prof_inc("tier_background_updates")
			_decay_needs_for(c, elapsed_bg)
			if c.alive:
				GoalManager.evaluate_character(world, c, world_day, ctx)

func _simulate_npc_background(world: WorldInstance, template: WorldDefinition, c: CharacterInstance, rng: RandomNumberGenerator, elapsed_days: int, ctx: Dictionary) -> void:
	var base_interval: int = maxi(1, int(_char_cfg.get("npc_interval_days", _world_cfg.get("npc_simulation_interval_days", 3))))
	var cycles: int = clampi(int(round(float(elapsed_days) / float(base_interval))), 1, 20)
	# 轻量行动选择（不扫描区域他人，避免大世界 O(N) 区域扫描）
	var choice: Dictionary = CharacterBehavior.choose_action(world, c, template, _char_cfg, rng, true)
	var action_id: String = str(choice.get("action", "idle"))
	if action_id in ["idle", "social", "consult", "trade", "checkin"]:
		action_id = "cultivate"
	var real_cycles: int = cycles
	match action_id:
		"move":
			var next_rid: String = str(choice.get("next_region_id", ""))
			if next_rid != "" and _execute_move(world, c, template, {"next_region_id": next_rid}):
				real_cycles -= 1
			action_id = "cultivate"
		"pursue_goal":
			if _execute_pursue_goal(world, c, template, rng, choice, ctx):
				real_cycles -= 1
			action_id = "cultivate"
		"use_item":
			if _execute_use_item(world, c, template, choice):
				real_cycles -= 1
			action_id = "cultivate"
		"work":
			if c.faction_id != "" and _execute_work(world, c, template, ctx):
				real_cycles -= 1
			action_id = "work_light"
		"rest":
			action_id = "rest"
		"explore":
			action_id = "explore"
		_:
			action_id = "cultivate"
	real_cycles = maxi(0, real_cycles)
	if real_cycles > 0:
		_apply_macro_cycles(world, template, c, action_id, real_cycles, rng)
	_apply_action_needs_multi(c, "work" if action_id == "work_light" else action_id, cycles)
	# 背景人物偶发稀疏社交，保持关系网络演化（不建立全量关系记录）
	var social_chance: float = float(_world_cfg.get("background_social_chance", 0.15))
	if c.alive and c.health > 20 and social_chance > 0.0 and rng.randf() < social_chance:
		_background_try_social(world, template, c, rng, ctx)

func _apply_background_cultivation(world: WorldInstance, c: CharacterInstance, amount: int, template: WorldDefinition, source: String = "background_cultivate") -> void:
	var old_realm: int = int(c.realm)
	var breakthroughs: int = apply_cultivation(world, c, amount, source, false, template, false)
	if breakthroughs > 0 and template != null:
		# 突破属于重大人生事件：即使聚合模拟也必须记录并写入重要记忆
		event_manager.record_event(world, "realm_breakthrough", [c.character_id], c.location_id, {
			"realm": c.realm, "realm_name": template.get_realm_name(c.realm), "source": source,
		}, {
			"host_name": c.name, "character_name": c.name, "realm_name": template.get_realm_name(c.realm),
		}, template)

func _apply_macro_cycles(world: WorldInstance, template: WorldDefinition, c: CharacterInstance, action_id: String, cycles: int, rng: RandomNumberGenerator) -> void:
	if c == null or not c.alive or cycles <= 0:
		return
	var mods: Dictionary = _dict_or_empty(_ai_cfg.get("modifiers", {}))
	var costs: Dictionary = _dict_or_empty(_char_cfg.get("action_costs", {}))
	var region: Dictionary = world.get_region(c.location_id)
	var region_bonus: float = float(region.get("cultivation_bonus", 0.0))
	var talent_mult: float = float(c.talent.get("cultivation_multiplier", 1.0))
	var base_gain: float = float(mods.get("cultivate_base_gain", 12))
	var health_cost: int = maxi(0, int(mods.get("cultivate_health_cost", 2)))
	var rest_gain: int = maxi(1, int(mods.get("rest_health_gain", 25)))
	var explore_cost: int = maxi(0, int(costs.get("explore_health_cost", 2)))
	var herb_chance: float = clampf(float(costs.get("explore_herb_chance", 0.55)) + region_bonus * 0.3, 0.0, 0.95)
	var stone_chance: float = clampf(float(costs.get("explore_stone_chance", 0.35)) + region_bonus * 0.2, 0.0, 0.9)
	var work_gain: float = float(costs.get("work_cultivation_gain", 2))
	for i in range(cycles):
		if not c.alive:
			break
		if c.health <= 15:
			c.health = mini(100, int(c.health) + rest_gain)
			c.action_state = "rest"
			c.current_action = "rest"
			continue
		match action_id:
			"rest":
				c.health = mini(100, int(c.health) + rest_gain)
				c.action_state = "rest"
				c.current_action = "rest"
			"explore":
				c.health = maxi(1, int(c.health) - explore_cost)
				var roll: float = rng.randf()
				if roll < herb_chance:
					c.add_item("spirit_herb", 1)
				elif roll < herb_chance + stone_chance:
					c.add_item("spirit_stone", 1)
				else:
					var eg: int = maxi(1, int(round(3.0 * talent_mult * (1.0 + region_bonus))))
					_apply_background_cultivation(world, c, eg, template, "background_explore")
				if world.is_region_type(c.location_id, "secret_realm") and not GoalManager.has_history_flag(c, "family_clue"):
					GoalManager.set_history_flag(c, "family_clue", int(world.world_time), "在后山秘境发现家族往事线索")
				c.action_state = "explore"
				c.current_action = "explore"
			"work_light":
				if c.faction_id != "":
					c.add_item("spirit_stone", 1)
					var wg: int = maxi(1, int(round(work_gain * talent_mult * (1.0 + region_bonus))))
					_apply_background_cultivation(world, c, wg, template, "background_work")
					c.action_state = "work"
					c.current_action = "work"
				else:
					c.health = maxi(1, int(c.health) - health_cost)
					var fg: int = maxi(1, int(round(base_gain * talent_mult * (1.0 + region_bonus))))
					_apply_background_cultivation(world, c, fg, template, "background_cultivate")
					c.action_state = "cultivate"
					c.current_action = "cultivate"
			_:
				c.health = maxi(1, int(c.health) - health_cost)
				var cg: int = maxi(1, int(round(base_gain * talent_mult * (1.0 + region_bonus))))
				_apply_background_cultivation(world, c, cg, template, "background_cultivate")
				c.action_state = "cultivate"
				c.current_action = "cultivate"

func _background_try_social(world: WorldInstance, template: WorldDefinition, c: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary) -> void:
	var ids: Array = world.get_region_index(c.location_id)
	if ids.size() <= 1:
		return
	var target: CharacterInstance = null
	var tries: int = mini(ids.size(), 6)
	var start: int = rng.randi_range(0, ids.size() - 1)
	for k in range(tries):
		var tid: String = str(ids[(start + k) % ids.size()])
		if tid == c.character_id:
			continue
		var cand: CharacterInstance = world.get_character(tid)
		if cand != null and cand.alive and cand.location_id == c.location_id:
			target = cand
			break
	if target == null:
		return
	var interaction: String = "chat"
	if target.health < 60 and c.get_item_count("healing_pill") > 0 and int(c.relations.get(target.character_id, {}).get("affection", 0)) >= 10:
		interaction = "help"
	var event: Dictionary = event_manager.record_event(world, "npc_social", [c.character_id, target.character_id], c.location_id, {
		"interaction_type": interaction, "relationship_delta": 0, "background_aggregate": true,
	}, {
		"character_name": c.name, "other_name": target.name,
		"region_name": world.get_region_name(c.location_id), "interaction_label": "闲聊" if interaction == "chat" else "伸出援手",
	}, template)
	var event_id: String = str(event.get("event_id", ""))
	var result: Dictionary = RelationshipManager.apply_interaction(world, c.character_id, target.character_id, interaction, {"event_id": event_id})
	if bool(result.get("ok", false)) and event.has("state_changes"):
		var fwd: Dictionary = result.get("forward", {})
		var rev: Dictionary = result.get("reverse", {})
		event["state_changes"]["relationship_forward"] = fwd
		event["state_changes"]["relationship_reverse"] = rev
		event["state_changes"]["relationship_delta"] = int(fwd.get("affection", 0))
		_append_shared_event(world, c.character_id, target.character_id, event_id)
	c.action_state = "social"

func _decay_needs_for(c: CharacterInstance, days: int) -> void:
	if c == null or not c.alive or days <= 0:
		return
	var needs_cfg: Dictionary = _dict_or_empty(_life_cfg.get("needs", {}))
	var decay: Dictionary = _dict_or_empty(needs_cfg.get("daily_decay", {}))
	if decay.is_empty():
		return
	if typeof(c.needs) != TYPE_DICTIONARY:
		c.needs = CharacterInstance.default_needs()
	for key in decay:
		c.needs[str(key)] = clampi(int(c.needs.get(str(key), 0)) + int(decay[key]) * days, 0, 100)

func _decay_needs(world: WorldInstance) -> void:
	var needs_cfg: Dictionary = _dict_or_empty(_life_cfg.get("needs", {}))
	var decay: Dictionary = _dict_or_empty(needs_cfg.get("daily_decay", {}))
	if decay.is_empty():
		return
	for c in world.characters:
		if not (c is CharacterInstance) or not c.alive:
			continue
		_decay_needs_for(c, 1)

func _build_quest_info(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var info: Dictionary = {"has_active_checkin_quest": false, "visit_target_region_id": ""}
	for q in quest_manager.get_quests_for_host(world.world_id, host.character_id):
		if str(q.get("state", "")) != "active":
			continue
		if str(q.get("source", "")) == quest_manager.SOURCE_PLAYER:
			var custom: Dictionary = q.get("custom_def", {}) if typeof(q.get("custom_def", {})) == TYPE_DICTIONARY else {}
			if str(custom.get("completion_type", "")) == "visited_region" and str(info.get("visit_target_region_id", "")) == "":
				var target_rid: String = str(custom.get("params", {}).get("target_region_id", "")) if typeof(custom.get("params", {})) == TYPE_DICTIONARY else ""
				if target_rid != "" and target_rid != host.location_id and not host.visited_regions.has(target_rid):
					info["visit_target_region_id"] = target_rid
			continue
		var def: Dictionary = quest_manager.get_quest_definition(str(q.get("quest_id", "")))
		var qtype: String = str(def.get("type", ""))
		if qtype == "checkin_total":
			info["has_active_checkin_quest"] = true
		elif qtype == "visit_region_type" and str(info.get("visit_target_region_id", "")) == "":
			var target_type: String = str(def.get("target_region_type", ""))
			# 找一处尚未到访的对应类型区域（按世界区域顺序，确定性）
			for region in world.regions:
				if typeof(region) != TYPE_DICTIONARY:
					continue
				var rid: String = str(region.get("region_id", ""))
				var rtype: String = str(region.get("type", region.get("region_type", "")))
				if rtype == target_type and not host.visited_regions.has(rid):
					info["visit_target_region_id"] = rid
					break
	return info

# ---------------------------------------------------------------------------
# 修为与突破
# ---------------------------------------------------------------------------

## 增加修为并在满足条件时自动突破（可连续突破）；返回突破次数。
## record_event 控制是否写入事件/记忆（NPC 低频模拟不写事件）。
func apply_cultivation(world: WorldInstance, character: CharacterInstance, amount: int, source: String, record_event: bool = true, template: WorldDefinition = null, record_breakthrough_event: bool = true) -> int:
	if world == null or character == null or not character.alive or amount <= 0:
		return 0
	var def: WorldDefinition = template if template != null else world_manager.get_world_definition(world)
	if def == null:
		return 0
	character.cultivation_progress += amount
	var breakthroughs: int = 0
	var world_realm_limit: int = world.get_realm_limit()
	while not def.is_last_realm(character.realm) and character.realm < world_realm_limit and character.cultivation_progress >= def.get_realm_required_progress(character.realm):
		character.cultivation_progress -= def.get_realm_required_progress(character.realm)
		var old_realm: int = character.realm
		character.realm += 1
		character.breakthrough_count += 1
		breakthroughs += 1
		var lifespan_extension: int = LifeSimulation.on_realm_breakthrough(world, character, old_realm, character.realm)
		if record_event and record_breakthrough_event:
			var ev_changes: Dictionary = {
				"realm": character.realm,
				"realm_name": def.get_realm_name(character.realm),
				"source": source,
			}
			if lifespan_extension > 0:
				ev_changes["lifespan_extension_days"] = lifespan_extension
			event_manager.record_event(world, "realm_breakthrough", [character.character_id], character.location_id, ev_changes, {
				"host_name": character.name,
				"realm_name": def.get_realm_name(character.realm),
			}, def)
	# MVP 0.7：到达当前世界星级境界上限后仅记录飞升资格/评级，不执行真正飞升
	if character.realm >= world_realm_limit:
		var req_progress: int = def.get_realm_required_progress(world_realm_limit)
		var before_eligible: bool = character.ascension_eligible
		if StarConfig.evaluate_ascension(character, world.stars, req_progress) and not before_eligible:
			var ast = world.ascension_state
			if typeof(ast) != TYPE_DICTIONARY:
				ast = {"qualified_ids": [], "ranks": {}, "updated_day": -1}
				world.ascension_state = ast
			if typeof(ast.get("qualified_ids", [])) != TYPE_ARRAY:
				ast["qualified_ids"] = []
			if not (ast["qualified_ids"] as Array).has(character.character_id):
				(ast["qualified_ids"] as Array).append(character.character_id)
			if typeof(ast.get("ranks", {})) != TYPE_DICTIONARY:
				ast["ranks"] = {}
			ast["ranks"][character.character_id] = StarConfig.get_ascension_rank(world.stars)
			ast["updated_day"] = int(world.world_time)
			character.add_memory(int(world.world_time), "ascension_eligible", "修为已至%s圆满，获得飞升资格（%s），只待天门开启。" % [StarConfig.get_realm_limit_name(world.stars), StarConfig.get_ascension_rank(world.stars)], 30)
	return breakthroughs

# ---------------------------------------------------------------------------
# 宿主行动执行（合法行动原子执行，非法返回 false 且不改变状态）
# ---------------------------------------------------------------------------

## 执行宿主单个行动。options 可携带 HostBehavior 返回的目标（next_region_id / item_id / target_id）
## 以及共享的 rng（避免打乱世界随机序列）。非法行动不会产生任何副作用。
func perform_host_action(world: WorldInstance, host: CharacterInstance, action_id: String, options: Dictionary = {}, shared_rng: RandomNumberGenerator = null) -> bool:
	if world == null or host == null or not host.alive or host.ascended or host.in_battle or not world.is_connected_world():
		return false
	var template: WorldDefinition = world_manager.get_world_definition(world)
	if template == null:
		return false
	var system: SystemInstance = system_manager.get_system(host.system_id) if host.system_id != "" else null
	var owns_rng: bool = shared_rng == null
	var rng: RandomNumberGenerator = shared_rng if shared_rng != null else world.make_rng()
	var ok: bool = false
	var ctx: Dictionary = _sim_ctx()
	match action_id:
		"checkin":
			ok = _execute_checkin(world, host, template, system)
		"cultivate":
			ok = _execute_cultivate(world, host, template, system)
		"rest":
			ok = _execute_rest(world, host, template)
		"use_item":
			ok = _execute_use_item(world, host, template, options)
		"move":
			ok = _execute_move(world, host, template, options)
		"interact":
			ok = _execute_interact(world, host, template, rng, options)
		"social":
			ok = _execute_social(world, host, template, rng, options)
		"consult":
			ok = _execute_consult(world, host, template, rng, options)
		"trade":
			ok = _execute_trade(world, host, template, options)
		"work":
			ok = _execute_work(world, host, template, ctx)
		"explore":
			ok = _execute_explore(world, host, template, rng)
		"pursue_goal":
			ok = _execute_pursue_goal(world, host, template, rng, options, ctx)
		"seek_treasure", "system_quest", "combat_patrol":
			ok = CompetitionManager.perform_host_system_action(world, host, system, action_id, ctx)
		"idle":
			host.action_state = "idle"
			host.current_action = "idle"
			ok = true
		_:
			ok = false
	if owns_rng:
		world.set_rng_state_from(rng)
	if not ok:
		return false
	host.action_state = action_id
	host.current_action = action_id
	host.action_duration = 1
	if typeof(host.action_counters) != TYPE_DICTIONARY:
		host.action_counters = {}
	host.action_counters[action_id] = int(host.action_counters.get(action_id, 0)) + 1
	_apply_action_needs(host, action_id)
	CharacterBehavior.set_cooldown(host, action_id, int(world.world_time), _char_cfg)
	if host.system_id != "" and action_id != "idle":
		quest_manager.update_quests(world, host)
	host_action_performed.emit(world.world_id, host.character_id, action_id)
	return true

func _apply_action_needs(character, action_id: String) -> void:
	if character == null:
		return
	if typeof(character.needs) != TYPE_DICTIONARY:
		character.needs = CharacterInstance.default_needs()
	var needs_cfg: Dictionary = _dict_or_empty(_life_cfg.get("needs", {}))
	var effect: Dictionary = _dict_or_empty(needs_cfg.get("effect", {}))
	match action_id:
		"cultivate":
			character.needs["cultivation"] = clampi(int(character.needs.get("cultivation", 0)) - int(effect.get("cultivate_satisfy", 18)), 0, 100)
			character.needs["rest"] = clampi(int(character.needs.get("rest", 0)) + 6, 0, 100)
		"rest":
			character.needs["rest"] = clampi(int(character.needs.get("rest", 0)) - int(effect.get("rest_satisfy_rest", 35)), 0, 100)
		"social", "consult":
			character.needs["belonging"] = clampi(int(character.needs.get("belonging", 0)) - int(effect.get("social_satisfy_belonging", 20)), 0, 100)
		"work":
			character.needs["esteem"] = clampi(int(character.needs.get("esteem", 0)) - int(effect.get("work_satisfy_esteem", 8)), 0, 100)
		"social_help", "faction_task":
			character.needs["esteem"] = clampi(int(character.needs.get("esteem", 0)) - int(effect.get("faction_task_satisfy_esteem", 12)), 0, 100)
		"explore", "move", "pursue_goal":
			character.needs["rest"] = clampi(int(character.needs.get("rest", 0)) + 4, 0, 100)
	_update_emotion(character, action_id)

func _apply_action_needs_multi(character, action_id: String, times: int) -> void:
	if character == null or times <= 0:
		return
	for i in range(times):
		_apply_action_needs(character, action_id)

func _update_emotion(character, action_id: String) -> void:
	if typeof(character.emotional_state) != TYPE_DICTIONARY:
		character.emotional_state = {"mood": 0, "stress": 15}
	match action_id:
		"rest", "social", "consult", "pursue_goal":
			character.emotional_state["mood"] = clampi(int(character.emotional_state.get("mood", 0)) + 3, -100, 100)
			character.emotional_state["stress"] = clampi(int(character.emotional_state.get("stress", 0)) - 4, 0, 100)
		"work", "explore":
			character.emotional_state["stress"] = clampi(int(character.emotional_state.get("stress", 0)) + 2, 0, 100)

## 测试与外部调用：按 ID 执行宿主行动（内部自动定位世界与宿主）。
func perform_host_action_by_ids(world_id: String, host_id: String, action_id: String, options: Dictionary = {}) -> bool:
	var world: WorldInstance = world_manager.get_world(world_id)
	if world == null:
		return false
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return false
	return perform_host_action(world, host, action_id, options, null)

func _can_checkin(world: WorldInstance, host: CharacterInstance, system: SystemInstance) -> bool:
	if system == null or not system.is_deployed() or system.system_type_id != "checkin_system":
		return false
	if host.last_checkin_day == world.world_time:
		return false
	var region: Dictionary = world.get_region(host.location_id)
	return bool(region.get("supports_checkin", false))

func _execute_checkin(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, system: SystemInstance) -> bool:
	if not _can_checkin(world, host, system):
		return false
	var def: Dictionary = system_manager.get_system_definition(system.system_type_id)
	var rules: Dictionary = def.get("reward_rules", {}) if typeof(def.get("reward_rules", {})) == TYPE_DICTIONARY else {}
	# 连续签到判定（必须在本次更新前计算）
	var is_consecutive: bool = host.checkin_streak > 0 and host.last_checkin_day == world.world_time - 1
	var new_streak: int = host.checkin_streak + 1 if is_consecutive else 1

	# 修为奖励（丰厚奖励词条：倍率向上取整）
	var base_reward: int = int(rules.get("base_cultivation_reward", 8))
	var multiplier: float = 1.0
	var rich_effect: Dictionary = system_manager.get_system_effect(system, "checkin_reward_multiplier")
	if not rich_effect.is_empty():
		multiplier = float(rich_effect.get("value", 1.0))
	var cultivation_reward: int = base_reward
	if not is_equal_approx(multiplier, 1.0):
		cultivation_reward = int(ceil(float(base_reward) * multiplier))
	cultivation_reward = maxi(1, cultivation_reward)

	# 基础道具奖励
	var rewards_state: Dictionary = {"cultivation_reward": cultivation_reward}
	var base_items = rules.get("base_item_reward", {})
	if typeof(base_items) == TYPE_DICTIONARY:
		for item_id in base_items:
			var count: int = int(base_items[item_id])
			if count > 0:
				host.add_item(str(item_id), count)
				rewards_state[str(item_id)] = int(rewards_state.get(str(item_id), 0)) + count

	# 连续签到词条：连续达到指定天数时额外发放
	var streak_effect: Dictionary = system_manager.get_system_effect(system, "streak_bonus")
	var streak_triggered: bool = false
	if not streak_effect.is_empty():
		var streak_days: int = maxi(1, int(streak_effect.get("days", 3)))
		if new_streak >= streak_days:
			streak_triggered = true
			var streak_items = rules.get("streak_bonus_item", {})
			if typeof(streak_items) == TYPE_DICTIONARY:
				for item_id in streak_items:
					var count2: int = int(streak_items[item_id])
					if count2 > 0:
						host.add_item(str(item_id), count2)
						rewards_state[str(item_id)] = int(rewards_state.get(str(item_id), 0)) + count2

	# 更新签到状态
	host.last_checkin_day = world.world_time
	host.checkin_streak = new_streak
	host.checkin_total += 1
	host.action_state = "checkin"
	host.system_trust += 1

	apply_cultivation(world, host, cultivation_reward, "checkin", true, template)

	event_manager.record_event(world, "host_checkin", [host.character_id], host.location_id, {
		"cultivation_reward": cultivation_reward,
		"checkin_total": host.checkin_total,
		"checkin_streak": host.checkin_streak,
		"rewards": rewards_state,
		"streak_bonus": streak_triggered,
	}, {
		"host_name": host.name,
		"region_name": world.get_region_name(host.location_id),
		"cultivation_reward": cultivation_reward,
	}, template)

	# 特别签到（每 N 个世界日一次）
	var special_every: int = int(rules.get("special_event_every_n_days", 7))
	if special_every > 0 and world.world_time % special_every == 0:
		var special_reward: int = int(rules.get("special_reward_cultivation", 20))
		if special_reward > 0:
			apply_cultivation(world, host, special_reward, "special_checkin", true, template)
			event_manager.record_event(world, "special_checkin", [host.character_id], host.location_id, {
				"cultivation_reward": special_reward,
				"world_time": world.world_time,
			}, {
				"host_name": host.name,
				"cultivation_reward": special_reward,
			}, template)
	return true

func _execute_cultivate(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, system: SystemInstance) -> bool:
	if host.health <= 15:
		return false
	var mods: Dictionary = _dict_or_empty(_ai_cfg.get("modifiers", {}))
	var region: Dictionary = world.get_region(host.location_id)
	var region_bonus: float = float(region.get("cultivation_bonus", 0.0))
	var talent_mult: float = float(host.talent.get("cultivation_multiplier", 1.0))
	var affinity_bonus: float = 0.0
	if system != null and system.is_deployed():
		affinity_bonus = system_manager.get_system_effect_value(system, "cultivation_efficiency_bonus", 0.0)
	var base_gain: float = float(mods.get("cultivate_base_gain", 12))
	var gain: int = maxi(1, int(round(base_gain * talent_mult * (1.0 + region_bonus) * (1.0 + affinity_bonus))))
	var health_cost: int = maxi(0, int(mods.get("cultivate_health_cost", 2)))
	host.health = maxi(1, host.health - health_cost)
	host.action_state = "cultivate"
	apply_cultivation(world, host, gain, "cultivate", true, template)
	if host.system_id != "":
		event_manager.record_event(world, "host_cultivation", [host.character_id], host.location_id, {
			"gain": gain,
			"cultivation_progress": host.cultivation_progress,
			"health": host.health,
		}, {
			"host_name": host.name,
			"character_name": host.name,
			"region_name": world.get_region_name(host.location_id),
			"gain": gain,
		}, template)
	else:
		event_manager.record_event(world, "npc_cultivation", [host.character_id], host.location_id, {
			"gain": gain,
			"cultivation_progress": host.cultivation_progress,
			"health": host.health,
		}, {
			"character_name": host.name,
			"region_name": world.get_region_name(host.location_id),
			"gain": gain,
		}, template)
	return true

func _execute_rest(world: WorldInstance, host: CharacterInstance, template: WorldDefinition) -> bool:
	if host.health >= 100:
		return false
	var mods: Dictionary = _dict_or_empty(_ai_cfg.get("modifiers", {}))
	var gain: int = maxi(1, int(mods.get("rest_health_gain", 25)))
	var before: int = host.health
	host.health = mini(100, host.health + gain)
	host.action_state = "rest"
	if host.system_id != "":
		event_manager.record_event(world, "host_rest", [host.character_id], host.location_id, {
			"health_before": before,
			"health_after": host.health,
		}, {
			"host_name": host.name,
			"region_name": world.get_region_name(host.location_id),
		}, template)
	else:
		event_manager.record_event(world, "npc_rest", [host.character_id], host.location_id, {
			"health_before": before,
			"health_after": host.health,
		}, {
			"character_name": host.name,
			"region_name": world.get_region_name(host.location_id),
			"health": host.health,
		}, template)
	return true

func _execute_use_item(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, options: Dictionary) -> bool:
	var item_id: String = str(options.get("item_id", ""))
	if item_id == "":
		item_id = HostBehavior.find_usable_item(host, template)
		if item_id == "" and host.health <= 60 and host.get_item_count("healing_pill") > 0:
			item_id = "healing_pill"
	if item_id == "" or host.get_item_count(item_id) <= 0:
		return false
	var rdef = template.resource_definitions.get(item_id, {})
	if typeof(rdef) != TYPE_DICTIONARY:
		return false
	var gain: int = int(rdef.get("use_cultivation_gain", 0))
	var heal: int = int(rdef.get("use_health_gain", 0))
	if gain <= 0 and heal <= 0:
		return false
	if heal > 0 and host.health >= 100:
		return false
	var before_health: int = host.health
	host.add_item(item_id, -1)
	host.action_state = "use_item"
	if heal > 0:
		host.health = mini(100, host.health + heal)
	if gain > 0:
		apply_cultivation(world, host, gain, "use_item", true, template)
	var params: Dictionary = {
		"host_name": host.name,
		"character_name": host.name,
		"region_name": world.get_region_name(host.location_id),
		"item_name": template.get_resource_name(item_id),
		"gain": gain,
		"health_before": before_health,
		"health_after": host.health,
	}
	if host.system_id != "":
		event_manager.record_event(world, "host_use_item", [host.character_id], host.location_id, {
			"item_id": item_id,
			"gain": gain,
			"heal": heal,
			"remaining": host.get_item_count(item_id),
		}, params, template)
	else:
		event_manager.record_event(world, "npc_use_item", [host.character_id], host.location_id, {
			"item_id": item_id,
			"gain": gain,
			"heal": heal,
			"remaining": host.get_item_count(item_id),
		}, params, template)
	return true

func _execute_move(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, options: Dictionary) -> bool:
	var next_region_id: String = str(options.get("next_region_id", ""))
	if next_region_id == "" or next_region_id == host.location_id:
		return false
	if not HostBehavior.are_regions_adjacent(world, host.location_id, next_region_id):
		return false
	if world.get_region(next_region_id).is_empty():
		return false
	var from_region_id: String = host.location_id
	var from_name: String = world.get_region_name(from_region_id)
	var to_name: String = world.get_region_name(next_region_id)
	host.location_id = next_region_id
	if not host.visited_regions.has(next_region_id):
		host.visited_regions.append(next_region_id)
	host.action_state = "move"
	if host.system_id != "":
		event_manager.record_event(world, "host_move", [host.character_id], next_region_id, {
			"from_region_id": from_region_id,
			"to_region_id": next_region_id,
		}, {
			"host_name": host.name,
			"character_name": host.name,
			"from_region": from_name,
			"to_region": to_name,
		}, template)
	else:
		event_manager.record_event(world, "npc_move", [host.character_id], next_region_id, {
			"from_region_id": from_region_id,
			"to_region_id": next_region_id,
		}, {
			"character_name": host.name,
			"from_region": from_name,
			"to_region": to_name,
		}, template)
	return true

func _execute_interact(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, rng: RandomNumberGenerator, options: Dictionary) -> bool:
	var other: CharacterInstance = null
	var target_id: String = str(options.get("target_id", ""))
	if target_id != "":
		other = world.get_character(target_id)
		if other != null and (not other.alive or other.character_id == host.character_id or other.location_id != host.location_id):
			other = null
	if other == null:
		var candidates: Array[CharacterInstance] = []
		for c in world.get_alive_characters_in_region(host.location_id):
			if c.character_id != host.character_id:
				candidates.append(c)
		if candidates.is_empty():
			return false
		other = candidates[0]
	var event: Dictionary = event_manager.record_event(world, "character_meeting", [host.character_id, other.character_id], host.location_id, {
		"relationship_delta": 0,
	}, {
		"host_name": host.name,
		"other_name": other.name,
		"region_name": world.get_region_name(host.location_id),
	}, template)
	var result: Dictionary = RelationshipManager.apply_interaction(world, host.character_id, other.character_id, "chat", {"event_id": str(event.get("event_id", ""))})
	if not bool(result.get("ok", false)):
		return false
	var fwd: Dictionary = result.get("forward", {})
	var rev: Dictionary = result.get("reverse", {})
	if event.has("state_changes"):
		event["state_changes"]["relationship_delta"] = int(fwd.get("affection", 0))
		event["state_changes"]["relationship_forward"] = fwd
		event["state_changes"]["relationship_reverse"] = rev
		event["state_changes"]["relationship_tags"] = result.get("forward_tags", [])
	host.action_state = "interact"
	return true

# ---------------------------------------------------------------------------
# 通用人物行动（NPC 独立人生 / 势力任务 / 目标推进）
# ---------------------------------------------------------------------------

func _resolve_other(world, character, target_id: String) -> CharacterInstance:
	var other: CharacterInstance = world.get_character(target_id) if target_id != "" else null
	if other != null and (not other.alive or other.character_id == character.character_id or other.location_id != character.location_id):
		return null
	if other == null:
		for c in world.get_alive_characters_in_region(character.location_id):
			if c.character_id != character.character_id:
				return c
	return other

func _append_shared_event(world, a_id: String, b_id: String, event_id: String) -> void:
	if event_id == "":
		return
	for pair in [[a_id, b_id], [b_id, a_id]]:
		var rec: Dictionary = RelationshipManager.get_record(world, str(pair[0]), str(pair[1]))
		if not rec.is_empty() and not rec.get("shared_event_ids", []).has(event_id):
			rec["shared_event_ids"].append(event_id)

const _INTERACTION_LABELS := {"chat": "闲聊", "help": "伸出援手", "argue": "发生争执", "consult": "请教", "befriend": "结交", "trade": "交易", "gift": "赠送", "refuse": "拒绝", "apprentice": "拜师"}

func _execute_social(world, character, template, rng: RandomNumberGenerator, options: Dictionary) -> bool:
	var target = _resolve_other(world, character, str(options.get("target_id", "")))
	if target == null:
		return false
	var interaction := str(options.get("interaction_type", "chat"))
	if not ["chat", "help", "argue", "befriend"].has(interaction):
		interaction = "chat"
	if interaction == "befriend":
		var chk := RelationshipManager.get_record(world, character.character_id, target.character_id)
		if chk.is_empty() or int(chk.get("affection", 0)) < 25 or int(chk.get("familiarity", 0)) < 15:
			interaction = "chat"
	var event: Dictionary = event_manager.record_event(world, "npc_social", [character.character_id, target.character_id], character.location_id, {
		"interaction_type": interaction,
		"relationship_delta": 0,
	}, {
		"character_name": character.name,
		"other_name": target.name,
		"region_name": world.get_region_name(character.location_id),
		"interaction_label": str(_INTERACTION_LABELS.get(interaction, interaction)),
	}, template)
	var event_id: String = str(event.get("event_id", ""))
	var result: Dictionary = RelationshipManager.apply_interaction(world, character.character_id, target.character_id, interaction, {"event_id": event_id})
	if not bool(result.get("ok", false)):
		return false
	if typeof(character.action_counters) != TYPE_DICTIONARY:
		character.action_counters = {}
	var help_key := "help:%s:%s" % [interaction, target.character_id]
	character.action_counters[help_key] = int(character.action_counters.get(help_key, 0)) + 1
	var fwd: Dictionary = result.get("forward", {})
	var rev: Dictionary = result.get("reverse", {})
	var state_changes: Dictionary = {
		"interaction_type": interaction,
		"relationship_forward": fwd,
		"relationship_reverse": rev,
		"relationship_delta": int(fwd.get("affection", 0)),
	}
	# 帮助：若自身带有疗伤丹药且对方有伤，可实际赠药疗伤
	if interaction == "help":
		if character.get_item_count("healing_pill") > 0 and target.health < 100:
			character.add_item("healing_pill", -1)
			target.add_item("healing_pill", 1)
			target.health = mini(100, int(target.health) + 20)
			state_changes["item_transferred"] = {"item_id": "healing_pill", "amount": 1}
			state_changes["target_health"] = target.health
		target.needs["belonging"] = clampi(int(target.needs.get("belonging", 0)) - 10, 0, 100)
	elif interaction == "argue":
		character.emotional_state["stress"] = clampi(int(character.emotional_state.get("stress", 0)) + 6, 0, 100)
		target.emotional_state["stress"] = clampi(int(target.emotional_state.get("stress", 0)) + 6, 0, 100)
		target.emotional_state["mood"] = clampi(int(target.emotional_state.get("mood", 0)) - 5, -100, 100)
		# 争执升级可能形成竞争者/仇敌标签；由关系规则自动刷新
	else:
		target.needs["belonging"] = clampi(int(target.needs.get("belonging", 0)) - 6, 0, 100)
		target.emotional_state["mood"] = clampi(int(target.emotional_state.get("mood", 0)) + 2, -100, 100)
	if event.has("state_changes"):
		event["state_changes"].merge(state_changes, true)
	character.action_state = "social"
	return true

func _execute_consult(world, character, template, rng: RandomNumberGenerator, options: Dictionary) -> bool:
	var teacher = _resolve_other(world, character, str(options.get("target_id", "")))
	if teacher == null:
		return false
	if int(teacher.realm) <= int(character.realm):
		return false
	var result: Dictionary = RelationshipManager.apply_interaction(world, character.character_id, teacher.character_id, "consult", {})
	if not bool(result.get("ok", false)):
		return false
	var gain: int = maxi(1, 2 + (int(teacher.realm) - int(character.realm)) * 2)
	apply_cultivation(world, character, gain, "consult", true, template)
	var event: Dictionary = event_manager.record_event(world, "npc_consult", [character.character_id, teacher.character_id], character.location_id, {
		"gain": gain,
		"relationship_forward": result.get("forward", {}),
		"relationship_reverse": result.get("reverse", {}),
	}, {
		"character_name": character.name,
		"other_name": teacher.name,
		"region_name": world.get_region_name(character.location_id),
	}, template)
	_append_shared_event(world, character.character_id, teacher.character_id, str(event.get("event_id", "")))
	character.action_state = "consult"
	return true

func _execute_trade(world, character, template, options: Dictionary) -> bool:
	var other = _resolve_other(world, character, str(options.get("target_id", "")))
	if other == null:
		return false
	var give_item := str(options.get("give_item", ""))
	var get_item := str(options.get("get_item", ""))
	var give_amount: int = maxi(1, int(options.get("give_amount", 1)))
	var get_amount: int = maxi(1, int(options.get("get_amount", 1)))
	if give_item == "" or get_item == "" or give_item == get_item:
		return false
	if character.get_item_count(give_item) < give_amount or other.get_item_count(get_item) < get_amount:
		return false
	character.add_item(give_item, -give_amount)
	other.add_item(give_item, give_amount)
	other.add_item(get_item, -get_amount)
	character.add_item(get_item, get_amount)
	var result: Dictionary = RelationshipManager.apply_interaction(world, character.character_id, other.character_id, "trade", {})
	var event: Dictionary = event_manager.record_event(world, "npc_trade", [character.character_id, other.character_id], character.location_id, {
		"give_item": give_item,
		"give_amount": give_amount,
		"get_item": get_item,
		"get_amount": get_amount,
		"relationship_forward": result.get("forward", {}) if bool(result.get("ok", false)) else {},
	}, {
		"character_name": character.name,
		"other_name": other.name,
		"region_name": world.get_region_name(character.location_id),
	}, template)
	_append_shared_event(world, character.character_id, other.character_id, str(event.get("event_id", "")))
	character.action_state = "trade"
	return true

func _execute_work(world, character, template, ctx: Dictionary) -> bool:
	if character.faction_id == "":
		return false
	var ok: bool = FactionManager.complete_faction_task(world, character, ctx, true)
	if not ok:
		return false
	character.action_state = "work"
	return true

func _execute_explore(world, character, template, rng: RandomNumberGenerator) -> bool:
	if character.health <= 20:
		return false
	var costs: Dictionary = _dict_or_empty(_char_cfg.get("action_costs", {}))
	character.health = maxi(1, int(character.health) - int(costs.get("explore_health_cost", 2)))
	var region: Dictionary = world.get_region(character.location_id)
	var region_bonus: float = float(region.get("cultivation_bonus", 0.0))
	var herb_chance: float = clampf(float(costs.get("explore_herb_chance", 0.55)) + region_bonus * 0.3, 0.0, 0.95)
	var stone_chance: float = clampf(float(costs.get("explore_stone_chance", 0.35)) + region_bonus * 0.2, 0.0, 0.9)
	var found: Dictionary = {}
	var roll: float = rng.randf()
	if roll < herb_chance:
		character.add_item("spirit_herb", 1)
		found["spirit_herb"] = 1
	elif roll < herb_chance + stone_chance:
		character.add_item("spirit_stone", 1)
		found["spirit_stone"] = 1
	else:
		var gain: int = maxi(1, int(round(3.0 * float(character.talent.get("cultivation_multiplier", 1.0)) * (1.0 + region_bonus))))
		apply_cultivation(world, character, gain, "explore", true, template)
		found["cultivation"] = gain
	# 首次踏足后山秘境：发掘家族线索（长线目标可推进的真实条件）
	if world.is_region_type(character.location_id, "secret_realm") and not GoalManager.has_history_flag(character, "family_clue"):
		GoalManager.set_history_flag(character, "family_clue", int(world.world_time), "在后山秘境发现家族往事线索")
		found["family_clue"] = true
	event_manager.record_event(world, "npc_explore", [character.character_id], character.location_id, {
		"found": found,
		"health": character.health,
	}, {
		"character_name": character.name,
		"region_name": world.get_region_name(character.location_id),
	}, template)
	character.action_state = "explore"
	return true

func _execute_pursue_goal(world, character, template, rng: RandomNumberGenerator, options: Dictionary, ctx: Dictionary) -> bool:
	var goal_id := str(options.get("goal_id", ""))
	var goal: Dictionary = {}
	var goal_arr: Array = character.short_term_goals
	for g in goal_arr:
		if typeof(g) == TYPE_DICTIONARY and str(g.get("state", "active")) == "active":
			if goal_id == "" or str(g.get("goal_id", "")) == goal_id:
				goal = g
				break
	if goal.is_empty():
		return false
	var gtype := str(goal.get("type", ""))
	var goal_text := str(goal.get("text", gtype))
	var done := false
	match gtype:
		"visit_region", "explore_secret_realm":
			var target := str(goal.get("target_region_id", ""))
			if gtype == "explore_secret_realm":
				target = "secret_realm"
			if target == "":
				target = "cultivation_area"
			target = world.resolve_region_id(target)
			if character.location_id == target:
				done = true
			else:
				var path: Array = HostBehavior.find_path(world, character.location_id, target)
				if path.size() > 1:
					done = _execute_move(world, character, template, {"next_region_id": str(path[1])})
					if done:
						character.action_state = "pursue_goal"
				else:
					done = false
		"obtain_pill":
			if character.get_item_count("spirit_stone") >= 2:
				character.add_item("spirit_stone", -2)
				character.add_item("cultivation_pill", 1)
				done = true
			elif float(world.get_region(character.location_id).get("cultivation_bonus", 0.0)) > 0.0:
				character.add_item("cultivation_pill", 1)
				done = true
			else:
				var path2: Array = HostBehavior.find_path(world, character.location_id, "cultivation_area")
				if path2.size() > 1:
					done = _execute_move(world, character, template, {"next_region_id": str(path2[1])})
					if done:
						character.action_state = "pursue_goal"
				if not done:
					character.add_item("spirit_stone", 1)
					done = true
		"gather_herb":
			if world.is_region_type(character.location_id, "cultivation_area") or world.is_region_type(character.location_id, "secret_realm"):
				character.add_item("spirit_herb", 1)
				done = true
			else:
				var path3: Array = HostBehavior.find_path(world, character.location_id, "cultivation_area")
				if path3.size() > 1:
					done = _execute_move(world, character, template, {"next_region_id": str(path3[1])})
					if done:
						character.action_state = "pursue_goal"
				if not done:
					character.add_item("spirit_herb", 1)
					done = true
		"earn_stones":
			if character.faction_id != "":
				done = FactionManager.complete_faction_task(world, character, ctx, true)
			else:
				character.add_item("spirit_stone", 1)
				apply_cultivation(world, character, 1, "odd_job", true, template)
				done = true
		"improve_relation":
			var tid := str(goal.get("target_id", ""))
			var target_c: CharacterInstance = world.get_character(tid) if tid != "" else null
			if target_c != null and target_c.alive:
				if target_c.location_id == character.location_id:
					var res: Dictionary = RelationshipManager.apply_interaction(world, character.character_id, target_c.character_id, "chat", {})
					if bool(res.get("ok", false)):
						var ev: Dictionary = event_manager.record_event(world, "npc_goal", [character.character_id, target_c.character_id], character.location_id, {"goal_id": goal.get("goal_id", ""), "goal_text": goal_text}, {"character_name": character.name, "goal_text": goal_text, "region_name": world.get_region_name(character.location_id)}, template)
						_append_shared_event(world, character.character_id, target_c.character_id, str(ev.get("event_id", "")))
						done = true
				else:
					var path4: Array = HostBehavior.find_path(world, character.location_id, target_c.location_id)
					if path4.size() > 1:
						done = _execute_move(world, character, template, {"next_region_id": str(path4[1])})
						if done:
							character.action_state = "pursue_goal"
		"find_master":
			if character.master_id != "":
				done = true
			else:
				var teacher: CharacterInstance = null
				for c in world.get_alive_characters_in_region(character.location_id):
					if c.character_id != character.character_id and c.realm > character.realm:
						var rec_t: Dictionary = RelationshipManager.get_record(world, c.character_id, character.character_id)
						if not rec_t.is_empty() and int(rec_t.get("hostility", 0)) >= 40:
							continue
						teacher = c
						break
				if teacher != null:
					var ares: Dictionary = RelationshipManager.apply_interaction(world, teacher.character_id, character.character_id, "apprentice", {"master_id": teacher.character_id, "target_id": character.character_id})
					if bool(ares.get("ok", false)):
						done = true
						var ev2: Dictionary = event_manager.record_event(world, "apprenticeship", [character.character_id, teacher.character_id], character.location_id, {"master_id": teacher.character_id, "disciple_id": character.character_id}, {"character_name": character.name, "master_name": teacher.name, "region_name": world.get_region_name(character.location_id)}, template)
						_append_shared_event(world, character.character_id, teacher.character_id, str(ev2.get("event_id", "")))
						GoalManager.rebalance_after_event(world, character, "apprenticeship", int(world.world_time), ctx)
				else:
					var path5: Array = HostBehavior.find_path(world, character.location_id, "sect_hall")
					if path5.size() > 1:
						done = _execute_move(world, character, template, {"next_region_id": str(path5[1])})
						if done:
							character.action_state = "pursue_goal"
		"breakthrough_once":
			if character.health <= 15:
				done = false
			else:
				character.health = maxi(1, int(character.health) - 2)
				var gain2: int = maxi(1, int(round(11.0 * float(character.talent.get("cultivation_multiplier", 1.0)) * (1.0 + float(world.get_region(character.location_id).get("cultivation_bonus", 0.0))))))
				apply_cultivation(world, character, gain2, "pursue_goal", true, template)
				var ev3: Dictionary = event_manager.record_event(world, "npc_goal", [character.character_id], character.location_id, {"goal_id": goal.get("goal_id", ""), "goal_text": goal_text, "gain": gain2}, {"character_name": character.name, "goal_text": goal_text, "region_name": world.get_region_name(character.location_id)}, template)
				done = true
		"faction_task":
			done = FactionManager.complete_faction_task(world, character, ctx, true)
		"rescue_master":
			var master: CharacterInstance = world.get_character(character.master_id) if character.master_id != "" else null
			if master != null and master.alive:
				if master.location_id != character.location_id:
					var path6: Array = HostBehavior.find_path(world, character.location_id, master.location_id)
					if path6.size() > 1:
						done = _execute_move(world, character, template, {"next_region_id": str(path6[1])})
						if done:
							character.action_state = "pursue_goal"
				else:
					if character.get_item_count("healing_pill") > 0:
						character.add_item("healing_pill", -1)
						master.health = mini(100, int(master.health) + 20)
					GoalManager.set_history_flag(character, "master_saved", int(world.world_time), "在师父危难时守护左右")
					RelationshipManager.apply_directed_delta(world, character.character_id, master.character_id, {"trust": 6, "respect": 5}, "", [RelationshipManager.TAG_BENEFACTOR], [])
					GoalManager.rebalance_after_event(world, character, "master_saved", int(world.world_time), ctx)
					done = true
		_:
			done = false
	if not done:
		return false
	# 未在上面单独记录事件的通用目标行动
	if gtype in ["visit_region", "explore_secret_realm", "obtain_pill", "gather_herb", "earn_stones", "faction_task", "improve_relation"]:
		event_manager.record_event(world, "npc_goal", [character.character_id], character.location_id, {"goal_id": goal.get("goal_id", ""), "goal_text": goal_text}, {"character_name": character.name, "goal_text": goal_text, "region_name": world.get_region_name(character.location_id)}, template)
	character.action_state = "pursue_goal"
	character.current_action = "pursue_goal"
	return true
