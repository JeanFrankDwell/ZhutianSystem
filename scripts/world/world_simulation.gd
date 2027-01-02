extends Node
## WorldSimulation：已连接世界的后台推进与宿主行动执行。
## 由 TickManager.tick 信号驱动（每次主世界 tick 推进 days_per_main_tick 个世界日），
## 同时提供 advance_world_days 批量推进接口供测试与未来离线模拟使用。
## 候选世界不推进、不结算；所有已连接世界（无论玩家当前在哪个世界）都按世界时间持续成长。
## 所有随机均来自 world.rng_state，可复现。

signal world_advanced(world_id: String, days: int)
signal host_action_performed(world_id: String, host_id: String, action_id: String)

const GAME_CONFIG_PATH := "res://data/game_config.json"
const AIPresence := preload("res://scripts/world/ai_presence.gd")
## AI 意图方法白名单：模型只写“想做什么 + 想去哪/见谁”，执行与结算全在规则层。
const INTENT_ACTIONS := [
	{"action_id": "seek_healing", "label": "寻药疗伤", "needs_target": false},
	{"action_id": "seek_herb", "label": "寻访灵草", "needs_target": false},
	{"action_id": "visit_ally", "label": "拜访故人", "needs_target": true},
	{"action_id": "seek_insight", "label": "游历悟道", "needs_target": false},
	{"action_id": "seek_breakthrough", "label": "闭关冲境", "needs_target": false},
	{"action_id": "seek_fortune", "label": "寻宝探秘", "needs_target": false},
	{"action_id": "rest", "label": "静养调息", "needs_target": false},
]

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
	get_node("../AIServiceClient").ai_request_completed.connect(_receive_plan)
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
		if world.world_flags.has("danger"):
			break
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
	get_node("../InterventionManager").check_host_needs(world)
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
				if c is CharacterInstance and c.alive and c.system_id != "" and not c.is_competitor:
					var ar: Dictionary = ai.request_memory_summary(world, c)
					if bool(ar.get("queued", false)):
						ai_req_count += 1
					if ai_req_count >= 2:
						break
	_prof_add("12_memory_summary", Time.get_ticks_usec() - t0)
	t0 = Time.get_ticks_usec() if profile_enabled else 0
	# AI 在场感：低频调度（仅 AI 激活的世界；默认规则模式零开销）
	_schedule_ai_presence(world, template)
	_prof_add("12b_ai_presence", Time.get_ticks_usec() - t0)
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
	# 清理已过期的宿主建议（过期后不再显示，也不会继续影响行为）
	if typeof(host.pending_advice) == TYPE_DICTIONARY and not host.pending_advice.is_empty():
		if int(host.pending_advice.get("expires_day", -1)) < int(world.world_time):
			var expired_type: String = str(host.pending_advice.get("advice_type", ""))
			host.pending_advice = {}
			world.system_communications.append({"day": int(world.world_time), "speaker": "system", "text": "此前的建议已过期，宿主将按自己的判断行事。", "kind": "advice_expired", "host_id": host.character_id, "advice_type": expired_type})
			while world.system_communications.size() > 300:
				world.system_communications.pop_front()
	var system_def: Dictionary = system_manager.get_system_definition(system.system_type_id)
	var quest_info: Dictionary = _build_quest_info(world, host)
	var choice: Dictionary = HostBehavior.choose_action(world, host, template, system, system_def, _ai_cfg, rng, quest_info)
	choice = _journey_choice(world, host, choice)
	choice = _intent_choice(world, host, choice)
	var action_id: String = str(choice.get("action", "idle"))
	perform_host_action(world, host, action_id, choice, rng)
	# 签到只占“上午”：签完到后当天还会自主做一件别的事（修炼/休整/交流等），
	# 避免签到系统宿主 100% 天数只有“签到”一种动作。
	if action_id == "checkin" and host.alive and not host.system_suspended and not host.demon_fallen and not host.ascended:
		var choice2: Dictionary = HostBehavior.choose_action(world, host, template, system, system_def, _ai_cfg, rng, _build_quest_info(world, host))
		var action2: String = str(choice2.get("action", "idle"))
		if action2 != "idle" and action2 != "checkin":
			perform_host_action(world, host, action2, choice2, rng)
	if host.alive and not host.in_battle:
		Encounters.quiet_day(world,host)
		_maybe_host_encounter(world, host)
		_maybe_peak_hunt(world, host, int(world.world_time))
		_maybe_romance(world, host, int(world.world_time))

	if host.alive and (world.world_time - host.system_bind_day) % 4 == 2:
		_request_plan(world,host)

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
	if npc.alive and not npc.in_battle and rng.randf() < float(_dict_or_empty(_ai_cfg.get("modifiers", {})).get("npc_feud_chance", 0.02)):
		_npc_feud(world, npc)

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
		if def.is_empty() and typeof(q.get("custom_def", null)) == TYPE_DICTIONARY:
			def = q["custom_def"]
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
	var mods: Dictionary = _dict_or_empty(_ai_cfg.get("modifiers", {}))
	var is_npc: bool = character.system_id == "" and not character.is_competitor
	var npc_blocked: bool = false
	if is_npc:
		amount = maxi(1, int(round(float(amount) * float(mods.get("npc_growth_multiplier", 0.2)))))
		character.cultivation_progress += amount
		var cap: int = mini(npc_realm_cap(character), world.get_realm_limit())
		var required_now: int = def.get_realm_required_progress(character.realm)
		if character.realm >= cap:
			character.cultivation_progress = mini(character.cultivation_progress, required_now)
			npc_blocked = true
		elif character.cultivation_progress < required_now:
			npc_blocked = true
		else:
			# 瓶颈：进度满了也要看机缘，天赋越高越容易破关
			var roll: float = float(absi(hash(character.character_id + "|" + str(world.world_time) + "|" + str(character.cultivation_progress))) % 100) / 100.0
			if roll > float(mods.get("npc_breakthrough_chance", 0.35)) * float(character.talent.get("cultivation_multiplier", 1.0)):
				character.cultivation_progress = required_now
				npc_blocked = true
	else:
		character.cultivation_progress += amount
	var breakthroughs: int = 0
	var world_realm_limit: int = world.get_realm_limit()
	while not npc_blocked and not def.is_last_realm(character.realm) and character.realm < world_realm_limit and character.cultivation_progress >= def.get_realm_required_progress(character.realm):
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
			# 宿主每突破一个大境界：追加一条 AI 小说体《境界纪事》日志
			if character.system_id != "" and not character.is_competitor and not character.ascended:
				var ai_realm := get_node_or_null("../AIServiceClient")
				if ai_realm != null and ai_realm.has_method("request_realm_log"):
					ai_realm.request_realm_log(world, character, int(character.realm), def.get_realm_name(character.realm))
	# 宿主到达本界最高境界：即使尚未圆满/未完成心愿，也提示玩家飞升路线
	if character.realm >= world_realm_limit and character.system_id != "" and not character.is_competitor and not world.world_flags.has("peak_" + character.character_id):
		world.world_flags["peak_" + character.character_id] = true
		event_manager.record_event(world, "host_peak_realm", [character.character_id], character.location_id, {"realm": character.realm}, {"_narrative": "%s已踏入%s，站在了%s之巅。圆满之后，便可由飞升台接引。" % [character.name, def.get_realm_name(character.realm), world.name]}, def)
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
			character.add_memory(int(world.world_time), "ascension_eligible", "修为已至%s圆满，获得飞升资格（%s），只待天门开启。" % [def.get_realm_name(world_realm_limit), StarConfig.get_ascension_rank(world.stars)], 30)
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
	var rdef: Dictionary = template.get_resource_definition(item_id)
	if rdef.is_empty():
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
		if host.system_id != "" and not host.is_competitor and world.get_region(next_region_id).has("atlas_cell"):
			event_manager.record_event(world, "trail_discovered", [host.character_id], next_region_id, {}, {
				"_narrative":"%s从%s循路而行，初次发现了%s。%s" % [host.name,from_name,to_name,world.get_region(next_region_id).description]}, template)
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
	# 额外发现道具/丹药/符箓/法宝：独立确定性随机，不改变世界主随机序列。
	var bonus_item: String = _roll_explore_item(world, character, region_bonus)
	if bonus_item != "":
		character.add_item(bonus_item, 1)
		found[bonus_item] = int(found.get(bonus_item, 0)) + 1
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

func _roll_explore_item(world: WorldInstance, character: CharacterInstance, region_bonus: float) -> String:
	var seed_i: int = int(hash("%s|%s|%d|%s|explore_item" % [world.world_id, character.character_id, int(world.world_time), character.location_id])) & 0x7FFFFFFF
	if seed_i == 0:
		seed_i = 1
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var chance: float = clampf(0.18 + region_bonus * 0.12 + float(character.talent.get("luck", 0.0)), 0.0, 0.46)
	if rng.randf() > chance:
		return ""
	var pool: String = "explore_rare" if rng.randf() < clampf(0.10 + region_bonus * 0.05, 0.0, 0.28) else "explore_common"
	return ItemCatalog.roll_drop(pool, rng.randi() & 0x7FFFFFFF)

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

# 让模型在合法选项中给出短期打算。回复到达后，下一次行动前重新校验地点、时效和身体状况。
func _request_plan(world: WorldInstance, actor: CharacterInstance) -> void:
	var ai := get_node("../AIServiceClient")
	if ai.can_use_ai_in_world(world) and ai.get_config().provider == "openai_direct":
		var acts := [{"action_id":"cultivate","label":"闭关修行"},{"action_id":"rest","label":"休养理气"}]
		if not world.get_region(actor.location_id).get("connections",[]).is_empty():
			acts.append({"action_id":"move","label":"动身游历"})
		if world.get_characters_in_region(actor.location_id).size() > 1:
			acts.append({"action_id":"interact","label":"与当地人结交"})
		var options := []
		for a in acts:
			options.append(a.action_id)
		ai._enqueue("/decision", {"decision_id":"journey","legal_actions":acts,"人物":ai.character_context(world,actor),"问题":"根据经历和心愿，决定接下来最想做的事。reason 用第一人称说出真实动机，不要透露选项代号。"}, {"kind":"host_plan","character_id":actor.character_id,"system_id":actor.system_id,"world_id":world.world_id,"day":world.world_time,"location":actor.location_id,"options":options})

func _receive_plan(_rid: String, response: Dictionary, meta: Dictionary) -> void:
	var kind := str(meta.get("kind", ""))
	if kind == "scene_plan":
		_accept_scene(response,meta)
		return
	if kind == "host_encounter":
		_receive_encounter(response, meta)
		return
	if kind == "intent":
		_receive_intent(response, meta)
		return
	if kind == "flavor_region":
		_receive_region_rumor(response, meta)
		return
	if kind == "flavor_relationship":
		_receive_relationship_note(response, meta)
		return
	if kind == "autobiography":
		_receive_autobiography(response, meta)
		return
	if kind == "scribe":
		_receive_scribe(response, meta)
		return
	if kind == "flavor_battle":
		_receive_battle_banter(response, meta)
		return
	if kind == "realm_log":
		_receive_realm_log(response, meta)
		return
	if kind == "peak_hunt":
		_receive_peak_hunt(response, meta)
		return
	if kind != "host_plan" or response.get("decision_id") != "journey" or response.get("fallback", false):
		return
	var world: WorldInstance = world_manager.get_connected_world(meta.world_id)
	if world == null or not get_node("../AIServiceClient").can_use_ai_in_world(world):
		return
	var actor := world.get_character(meta.character_id)
	var action := str(response.get("action_id", ""))
	if actor == null or not actor.alive or actor.system_id != meta.system_id or world.world_time > meta.day + 8 or actor.location_id != meta.location or not action in meta.options:
		return
	var plan_reason := str(response.get("reason", "")).left(100)
	world.world_flags["plan_" + actor.character_id] = {"action":action, "day":meta.day, "location":meta.location, "reason":plan_reason, "line":str(response.get("dialogue","")).left(90)}
	AIPresence.set_thought(world, actor.character_id, plan_reason, int(meta.day))

func _journey_choice(world: WorldInstance, actor: CharacterInstance, normal: Dictionary) -> Dictionary:
	var ai := get_node("../AIServiceClient")
	var age := world.world_time - actor.system_bind_day
	var near: Array = world.get_region(actor.location_id).get("connections", [])
	var unknown := []
	for id in near:
		if not id in actor.visited_regions:
			unknown.append(id)
	var local := []
	for c in world.characters:
		if c != actor and c.alive and not c.in_battle and not c.ascended and c.location_id == actor.location_id:
			local.append(c.character_id)
	var key := "plan_" + actor.character_id
	var connected: bool = ai.can_use_ai_in_world(world) and ai.get_config().provider == "openai_direct"
	var plan: Dictionary = world.world_flags.get(key, {})
	world.world_flags.erase(key)
	if actor.health < 40 or not actor.pending_advice.is_empty() or AIPresence.is_pause_pursuit(world, actor.character_id):
		return normal
	# 跨区游历要走完剩余路程，避免一到中转村就被日常签到拉回原地。
	var route_key := "destination_" + actor.character_id
	var destination := str(world.world_flags.get(route_key,""))
	world.world_flags.erase(route_key)
	var action := ""
	# 优先走完在途路线。新路按世界日生成，多宿主共享地形，各自记录足迹。
	if destination == "" and age >= 12 and world.world_time - int(world.world_flags.get("last_trail_day", -12)) >= 18:
		destination = world.grow_frontier(actor)
	if destination != "" and destination not in actor.visited_regions:
		var path := HostBehavior.find_path(world, actor.location_id, destination)
		if path.size() > 1:
			if path.size() > 2:
				world.world_flags[route_key] = destination
			return {"action":"move", "next_region_id":path[1]}
	if connected and not plan.is_empty() and plan.location == actor.location_id and world.world_time <= int(plan.day)+6:
		action = str(plan.action)
	elif age > 0 and age % 6 == 0:
		action = "move"
	elif age > 0 and age % 6 == 1 and age > 1:
		action = "interact"
	else:
		return normal
	var result := {"action":action}
	match action:
		"move":
			if unknown.is_empty() and actor.visited_regions.size() < world.regions.size():
				var shortest := 999
				for r in world.regions:
					if r.region_id in actor.visited_regions:
						continue
					var path := HostBehavior.find_path(world,actor.location_id,r.region_id)
					if path.size() > 1 and path.size() < shortest:
						shortest = path.size()
						unknown = [path[1]]
						world.world_flags[route_key] = r.region_id
			var places: Array = unknown if not unknown.is_empty() else near
			if places.is_empty():
				return normal
			result.next_region_id = places[absi(hash(actor.character_id + str(age) + str(world.seed))) % places.size()]
		"interact":
			if local.is_empty():
				return normal
			result.target_id = local[absi(hash(actor.character_id + str(age))) % local.size()]
		"cultivate","rest":
			pass
		_:
			return normal
	if plan.get("action", "") == action and plan.get("reason","") != "":
		event_manager.record_event(world, "host_intent", [actor.character_id], actor.location_id, {}, {"_narrative": "%s心想：“%s”" % [actor.name,plan.reason]})
	return result

# ---------------------------------------------------------------------------
# 际遇：AI 依据宿主性格与经历编排当天小事；规则模式按节奏兜底。切磋不致死。
# ---------------------------------------------------------------------------

const ENCOUNTER_ACTIONS := [
	{"action_id": "dao_discussion", "label": "参研论道"},
	{"action_id": "herb_gathering", "label": "上山采药"},
	{"action_id": "market_deal", "label": "坊市交易"},
	{"action_id": "reunion", "label": "旧友重逢"},
	{"action_id": "ruin_explore", "label": "秘境探幽"},
	{"action_id": "heal_villager", "label": "施药救人"},
	{"action_id": "treasure", "label": "寻宝探秘"},
	{"action_id": "help", "label": "相助乡邻"},
	{"action_id": "sect_task", "label": "宗门差事"},
	{"action_id": "duel", "label": "同门切磋"},
	{"action_id": "rival", "label": "宿敌死战"},
]

## 关系值可能是旧格式的整数或带敌意/好感字段的字典。
static func _hostility_toward(character: CharacterInstance, other: CharacterInstance) -> int:
	var rec = character.relationships.get(other.character_id, null)
	if typeof(rec) == TYPE_DICTIONARY:
		return int(rec.get("hostility", 0)) - int(int(rec.get("affection", 0)) / 2)
	return 0 if rec == null else -int(int(rec) / 10)

## 普通人物（无系统）的境界上限由天赋决定：凡骨难成金丹，天才才有望元婴。
static func npc_realm_cap(character: CharacterInstance) -> int:
	var mult: float = float(character.talent.get("cultivation_multiplier", 1.0))
	return 1 + int(floor((mult - 1.0) * 10.0 + 0.25))

const Encounters = preload("res://scripts/world/encounter_scenes.gd")

func _story_opponent(w:WorldInstance,h:CharacterInstance,serial:int) -> CharacterInstance:
	var best: CharacterInstance
	var score := -INF
	var last := str(w.world_flags.get("last_foe_"+h.character_id,""))
	for c in w.characters:
		if c==h or not c.alive or c.in_battle or c.ascended or c.demon_fallen or c.is_competitor or c.system_id!="" or c.health<30 or c.age<16:
			continue
		var hostility := maxi(_hostility_toward(c,h),_hostility_toward(h,c))
		var value := float(absi(hash([w.seed,serial,c.character_id]))%35)
		value += 13 if c.location_id==h.location_id else 0
		value -= absi(c.realm-h.realm)*12
		if serial%3==1:
			value += 100+clampi(hostility,0,90) if hostility>0 else 0
		if c.character_id==last:
			value -= 50
		if value>score:
			best=c
			score=value
	return best

func _story_clock(w:WorldInstance,h:CharacterInstance) -> bool:
	if h.is_competitor or h.ascended or combat_manager==null:
		return false
	var id := h.character_id
	var flags := w.world_flags
	# 触发过战斗后 90 个世界日内不再安排新的对战事件
	if w.world_time - int(flags.get("last_battle_day", -999)) < 90:
		return false
	var due := int(flags.get("drama_due_"+id,h.system_bind_day+3))
	var seq := int(flags.get("drama_seq_"+id,0))
	if w.world_time < due-2:
		return false
	var foe := _story_opponent(w,h,seq)
	if foe==null:
		return false
	var anger := maxi(_hostility_toward(foe,h),_hostility_toward(h,foe))
	var group := 0 if seq%3==0 else (6 if anger>0 and seq%3==1 else 12)
	var pick := group+((int(seq/3)+absi(hash([w.seed,id,group]))+(3 if seq%3==2 else 0))%6)
	var prior:=int(flags.get("last_chapter_"+id,-1))
	if pick==prior: pick=group+(pick+1)%6
	if seq==0:
		pick=0
	elif group==6 and not flags.has("feud_seen_"+id):
		pick=6
	var ai := get_node("../AIServiceClient")
	var key := "drama_plan_"+id
	if w.world_time<due:
		if w.world_time==due-2 and ai.can_use_ai_in_world(w):
			var legal := []
			var choices := []
			for shift in 3:
				var idx := group+(pick+shift)%6
				choices.append(str(idx))
				legal.append({"action_id":str(idx),"label":Encounters.rows()[idx][0],"缘起":Encounters.rows()[idx][1]})
			var prompt := {"decision_id":key,"legal_actions":legal,"宿主":ai.character_context(w,h),"来客":ai.character_context(w,foe),"积怨":anger,"state_revision":0,"personality":{"system":"","traits":h.personality_traits.duplicate(true)},"goals":{},"relevant_memories":[],"relationships":[],"问题":"任选一场符合两人经历、恩怨与性情的相遇。dialogue 写两句各三十字内的中文对白，用一个竖线分隔，来客先说，宿主回答。不要加姓名、代号、旁白，不预判胜负或杜撰奖励。"}
			ai._enqueue("/decision",prompt,{"kind":"scene_plan","world_id":w.world_id,"seed":w.seed,"due":due,"seq":seq,"host":id,"opponent":foe.character_id,"choices":choices})
		return false
	if h.health<28 or not w.active_battle.is_empty():
		return false
	var plan:Dictionary = flags.get(key,{})
	if plan.get("opponent")==foe.character_id and plan.get("seq")==seq and ai.can_use_ai_in_world(w):
		pick = int(plan.index)
	else:
		plan={}
	flags.erase(key)
	if pick>=6 and pick<12 and anger<=0:
		pick=12+pick%6
	var scene := Encounters.compose(w,h,foe,pick,plan)
	# 来客赴约，不永久改变生活地点。只记录宿主现场可见的见闻。
	# 前六章为点到为止的切磋（禁止逃跑）；积怨后的章节（6-11）为死战（可逃、战后有处置）
	var is_death: bool = pick >= 6 and pick < 12
	var source := {"type": "death_encounter" if is_death else "spar", "label": scene.title, "encounter": "story", "scene": scene}
	var res:Dictionary = combat_manager.start_battle(w,[id],[foe.character_id],{"source":source})
	if not res.get("ok",false):
		return false
	if is_death:
		flags["feud_seen_"+id]=true
	flags["drama_due_"+id]=w.world_time+9+absi(hash([w.seed,id,seq]))%4
	flags["drama_seq_"+id]=seq+1
	flags["last_chapter_"+id]=pick
	flags["last_foe_"+id]=foe.character_id
	flags["next_encounter_"+id]=w.world_time+3
	var sentence := "「%s」%s赴约来到%s，与%s%s。" % [scene.title,foe.name,scene.place,h.name, "死战" if is_death else "切磋"]
	var ev: Dictionary = event_manager.record_event(w,"host_encounter",[id,foe.character_id],h.location_id,{"battle_id":res.battle_id,"encounter":"story","battle_kind":"death" if is_death else "spar"},{"_narrative":sentence})
	if ai != null and ai.has_method("request_battle_banter"):
		ai.request_battle_banter(w, h, foe, "死战" if is_death else "切磋", str(ev.get("event_id", "")), str(res.get("battle_id", "")))
	return true

func _accept_scene(response:Dictionary,meta:Dictionary) -> void:
	var w:WorldInstance = world_manager.get_connected_world(meta.world_id)
	if w==null or w.seed!=meta.seed or w.world_time>meta.due or not get_node("../AIServiceClient").can_use_ai_in_world(w):
		return
	var key:String="drama_plan_"+str(meta.host)
	var choice:=str(response.get("action_id",""))
	var talk:=str(response.get("dialogue",""))
	if response.get("fallback",false) or response.get("decision_id")!=key or not choice in meta.choices:
		return
	if WorldInstance.contains_payload(talk) or RegEx.create_from_string(r"[a-zA-Z_{}\[\]]").search(talk)!=null:
		talk=""
	w.world_flags[key]={"index":int(choice),"opponent":meta.opponent,"dialogue":talk.left(100),"seq":meta.seq}

func _encounter_opponents(world: WorldInstance, host: CharacterInstance) -> Array[CharacterInstance]:
	var out: Array[CharacterInstance] = []
	for c in world.get_alive_characters_in_region(host.location_id):
		if c.character_id != host.character_id and not c.in_battle and not c.ascended and absi(c.realm - host.realm) <= 1:
			out.append(c)
	return out

func _maybe_host_encounter(world: WorldInstance, host: CharacterInstance) -> void:
	if host == null or not host.alive or host.in_battle or host.system_suspended or host.demon_fallen:
		return
	if _story_clock(world,host):
		return
	var key := "next_encounter_" + host.character_id
	if world.world_time < int(world.world_flags.get(key, host.system_bind_day + 3)):
		return
	world.world_flags[key] = world.world_time + 3 + absi(hash(host.character_id + "|" + str(world.seed))) % 4
	var ai := get_node("../AIServiceClient")
	if ai.can_use_ai_in_world(world) and ai.get_config().provider == "openai_direct":
		var acts: Array = ENCOUNTER_ACTIONS.duplicate(true)
		var battle_cooling: bool = world.world_time - int(world.world_flags.get("last_battle_day", -999)) < 90
		if _encounter_opponents(world, host).is_empty() or battle_cooling:
			acts = acts.filter(func(a): return not str(a.action_id) in ["duel", "rival"])
		if acts.is_empty():
			return
		var ids: Array = []
		for a in acts:
			ids.append(a.action_id)
		var ask := {"decision_id": "encounter_" + str(world.world_time), "legal_actions": acts, "人物": ai.character_context(world, host), "问题": "根据宿主的性格、心愿、近期经历与身边人物，编排今天发生的一件小事。尽量在论道、采药、坊市、旧友、探幽、施药、寻宝、助人、宗门差事之间变化；只有结怨已深、好斗或被逼无奈才选 duel（切磋）或 rival（死战）。reason 用第一人称说出动机，不要透露选项代号。"}
		if ai._enqueue("/decision", ask, {"kind": "host_encounter", "character_id": host.character_id, "world_id": world.world_id, "day": world.world_time, "location": host.location_id, "options": ids}).get("queued", false):
			return
	_execute_encounter(world, host, str(ENCOUNTER_ACTIONS[absi(hash(host.character_id + str(world.world_time))) % ENCOUNTER_ACTIONS.size()].action_id))

func _receive_encounter(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(meta.world_id)
	if world == null or response.get("fallback", false) or response.get("decision_id") != "encounter_" + str(meta.day):
		return
	var host := world.get_character(meta.character_id)
	if host == null or not host.alive or host.in_battle or host.location_id != meta.location or world.world_time > int(meta.day) + 3 or not response.get("action_id") in meta.options:
		return
	if str(response.get("reason", "")) != "":
		var enc_reason := str(response.get("reason", "")).left(100)
		event_manager.record_event(world, "host_intent", [host.character_id], host.location_id, {}, {"_narrative": "%s心想：“%s”" % [host.name, enc_reason]})
		AIPresence.set_thought(world, host.character_id, enc_reason, int(meta.get("day", world.world_time)))
	_execute_encounter(world, host, str(response.action_id))

func _execute_encounter(world: WorldInstance, host: CharacterInstance, action_id: String) -> void:
	if host == null or not host.alive or host.in_battle:
		return
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var region_name: String = world.get_region_name(host.location_id)
	var opponents := _encounter_opponents(world, host)
	if action_id in ["duel", "rival"] and (opponents.is_empty() or world.world_time - int(world.world_flags.get("last_battle_day", -999)) < 90):
		action_id = "dao_discussion"
	var ai := get_node_or_null("../AIServiceClient")
	match action_id:
		"duel", "rival":
			var other: CharacterInstance = opponents[0]
			if action_id == "rival":
				for c in opponents:
					if _hostility_toward(c, host) > _hostility_toward(other, host):
						other = c
			var spar: bool = action_id == "duel"
			var label: String = "切磋" if spar else "死战"
			var source_type: String = "spar" if spar else "death_encounter"
			var ev: Dictionary = event_manager.record_event(world, "host_encounter", [host.character_id, other.character_id], host.location_id, {"encounter": action_id, "other_id": other.character_id, "battle_kind": "spar" if spar else "death"}, {"_narrative": "%s与%s在%s约战，%s。" % [host.name, other.name, region_name, "点到为止" if spar else "生死自负"]}, template)
			var battle_scene := _build_encounter_battle_scene(world, host, other, label, spar)
			var res: Dictionary = combat_manager.start_battle(world, [host.character_id], [other.character_id], {"source": {"type": source_type, "label": label, "encounter": action_id, "scene": battle_scene}})
			if not bool(res.get("ok", false)):
				host.add_memory(int(world.world_time), "encounter_failed", "想与%s%s，却未能成行。" % [other.name, label], 10)
			elif ai != null and ai.has_method("request_battle_banter"):
				ai.request_battle_banter(world, host, other, label, str(ev.get("event_id", "")), str(res.get("battle_id", "")))
		"dao_discussion":
			var other_d: CharacterInstance = _encounter_local_peer(world, host)
			var gain_d: int = _encounter_cultivation_gain(world, host, template, 6)
			var ids_d: Array = [host.character_id]
			var text_d := "%s在%s静坐参研，心有所悟，修为 +%d。" % [host.name, region_name, gain_d]
			if other_d != null:
				RelationshipManager.apply_directed_delta(world, host.character_id, other_d.character_id, {"trust": 4, "affection": 3, "respect": 3, "familiarity": 4}, "")
				RelationshipManager.apply_directed_delta(world, other_d.character_id, host.character_id, {"trust": 3, "affection": 2, "respect": 4, "familiarity": 4}, "")
				ids_d.append(other_d.character_id)
				text_d = "%s在%s与%s论道半日，心有所得，修为 +%d。" % [host.name, region_name, other_d.name, gain_d]
			event_manager.record_event(world, "host_encounter", ids_d, host.location_id, {"encounter": "dao_discussion", "gain": gain_d}, {"_narrative": text_d}, template)
		"herb_gathering":
			var gain_h: int = _encounter_cultivation_gain(world, host, template, 3)
			host.add_item("spirit_herb", 1)
			host.health = maxi(1, int(host.health) - 2)
			event_manager.record_event(world, "host_encounter", [host.character_id], host.location_id, {"encounter": "herb_gathering", "item": "spirit_herb", "gain": gain_h}, {"_narrative": "%s在%s崖畔细心采药，得灵草一株，修为 +%d。" % [host.name, region_name, gain_h]}, template)
		"market_deal":
			var item_bought := "spirit_herb"
			if host.get_item_count("spirit_stone") > 0:
				host.add_item("spirit_stone", -1)
				item_bought = "cultivation_pill"
			host.add_item(item_bought, 1)
			event_manager.record_event(world, "host_encounter", [host.character_id], host.location_id, {"encounter": "market_deal", "item": item_bought}, {"_narrative": "%s在%s坊市转了一圈，%s。" % [host.name, region_name, "以一枚灵石换得修炼丹" if item_bought == "cultivation_pill" else "淘得一株灵草"]}, template)
		"reunion":
			var friend: CharacterInstance = _encounter_best_relation(world, host)
			if friend != null:
				RelationshipManager.apply_directed_delta(world, host.character_id, friend.character_id, {"affection": 6, "trust": 4, "familiarity": 6}, "")
				RelationshipManager.apply_directed_delta(world, friend.character_id, host.character_id, {"affection": 5, "trust": 3, "familiarity": 6}, "")
				event_manager.record_event(world, "host_encounter", [host.character_id, friend.character_id], host.location_id, {"encounter": "reunion", "target_id": friend.character_id}, {"_narrative": "%s在%s偶遇旧识%s，两人煮茶叙旧，说起别后种种。" % [host.name, region_name, friend.name]}, template)
			else:
				_encounter_help_or_sect(world, host, "help", region_name, template)
		"ruin_explore":
			var gain_r: int = _encounter_cultivation_gain(world, host, template, 9)
			host.health = maxi(1, int(host.health) - 7)
			if absi(hash(host.character_id + "|ruin|" + str(world.world_time))) % 2 == 0:
				host.add_item("healing_pill", 1)
			event_manager.record_event(world, "host_encounter", [host.character_id], host.location_id, {"encounter": "ruin_explore", "gain": gain_r}, {"_narrative": "%s在%s探入一处荒废秘境，险中寻得机缘，修为 +%d，也添了几分风霜。" % [host.name, region_name, gain_r]}, template)
		"heal_villager":
			var patient: CharacterInstance = _encounter_local_peer(world, host)
			host.health = maxi(1, int(host.health) - 3)
			host.reputation += 3
			var ids_h: Array = [host.character_id]
			var text_v := "%s在%s为乡邻施药诊脉，声望 +3。" % [host.name, region_name]
			if patient != null:
				RelationshipManager.apply_directed_delta(world, host.character_id, patient.character_id, {"affection": 5, "trust": 6, "respect": 4}, "")
				RelationshipManager.apply_directed_delta(world, patient.character_id, host.character_id, {"affection": 4, "trust": 5, "respect": 4}, "")
				ids_h.append(patient.character_id)
				text_v = "%s在%s为%s施药诊脉，声望 +3。" % [host.name, region_name, patient.name]
			event_manager.record_event(world, "host_encounter", ids_h, host.location_id, {"encounter": "heal_villager", "reputation": 3}, {"_narrative": text_v}, template)
		"treasure":
			var gain: int = maxi(3, int(round(6 * float(host.talent.get("cultivation_multiplier", 1.0)))))
			apply_cultivation(world, host, gain, "encounter_treasure", true, template)
			host.add_item("spirit_stone", 1)
			host.health = maxi(1, host.health - 3)
			event_manager.record_event(world, "host_encounter", [host.character_id], host.location_id, {"encounter": "treasure", "gain": gain}, {"_narrative": "%s在%s寻得一处遗落洞府，得灵石一枚，修为 +%d。" % [host.name, region_name, gain]}, template)
		_:
			_encounter_help_or_sect(world, host, action_id, region_name, template)
	quest_manager.update_quests(world, host)

## 同门切磋 / 宿敌死战的开场 galgame 场景（固定兜底台词；AI 对白到达后会替换中间两句）。
func _build_encounter_battle_scene(world: WorldInstance, host: CharacterInstance, other: CharacterInstance, label: String, spar: bool) -> Dictionary:
	var region_name := world.get_region_name(host.location_id)
	var lines: Array = []
	if spar:
		lines = [
			[-1, "%s，%s与%s在%s相对而立，围观的人渐渐围拢过来。" % [label, host.name, other.name, region_name]],
			[1, "点到为止，请多指教。"],
			[0, "请赐教。"],
		]
	else:
		lines = [
			[-1, "%s，%s与%s在%s狭路相逢，杀气渐起。" % [label, host.name, other.name, region_name]],
			[1, "今日既分高下，也决生死。"],
			[0, "正合我意。"],
		]
	return {
		"title": label, "cast": [host.character_id, other.character_id], "names": [host.name, other.name],
		"day": int(world.world_time), "place": region_name, "lines": lines, "ends": ["", ""], "index": 0,
		"image": "encounters/duel.png" if spar else "encounters/rival.png",
	}

func _encounter_local_peer(world: WorldInstance, host: CharacterInstance) -> CharacterInstance:
	var best: CharacterInstance = null
	var best_score := -INF
	for c in world.get_alive_characters_in_region(host.location_id):
		if c == host or c.in_battle or c.ascended or c.demon_fallen:
			continue
		var rec = host.relations.get(c.character_id, {})
		var score := 0.0
		if typeof(rec) == TYPE_DICTIONARY:
			score = float(rec.get("affection", 0)) + float(rec.get("trust", 0))
		if score > best_score:
			best_score = score
			best = c
	return best

func _encounter_best_relation(world: WorldInstance, host: CharacterInstance) -> CharacterInstance:
	var best: CharacterInstance = null
	var best_score := -INF
	for tid in host.relations.keys():
		var c: CharacterInstance = world.get_character(str(tid))
		if c == null or c == host or not c.alive or c.ascended:
			continue
		var rec = host.relations[tid]
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var score := float(rec.get("affection", 0)) + float(rec.get("trust", 0)) - float(rec.get("hostility", 0))
		if score > best_score:
			best_score = score
			best = c
	return best

func _encounter_cultivation_gain(world: WorldInstance, host: CharacterInstance, template: WorldDefinition, percent: int) -> int:
	var required: int = template.get_realm_required_progress(host.realm) if template != null else 100
	var gain: int = maxi(2, int(round(float(required) * float(percent) / 100.0)))
	apply_cultivation(world, host, gain, "encounter_percent", true, template)
	return gain

func _encounter_help_or_sect(world: WorldInstance, host: CharacterInstance, action_id: String, region_name: String, template: WorldDefinition) -> void:
	var target: CharacterInstance = _encounter_local_peer(world, host)
	host.reputation += 2
	host.health = maxi(1, int(host.health) - 2)
	var text: String = "%s在%s替宗门办了一桩差事，声望 +2。" % [host.name, region_name]
	var ids: Array = [host.character_id]
	if target != null:
		RelationshipManager.apply_interaction(world, host.character_id, target.character_id, "help", {})
		text = "%s在%s帮%s跑了一趟腿，彼此多了几分好感。" % [host.name, region_name, target.name]
		ids.append(target.character_id)
	event_manager.record_event(world, "host_encounter", ids, host.location_id, {"encounter": action_id, "target_id": target.character_id if target != null else ""}, {"_narrative": text}, template)

## 普通人物之间的私斗：让世界自然产生战斗，偶尔也会波及宿主身边的人。
func _npc_feud(world: WorldInstance, npc: CharacterInstance) -> void:
	var foe: CharacterInstance = null
	for c in world.get_alive_characters_in_region(npc.location_id):
		if c.character_id == npc.character_id or c.in_battle or c.ascended:
			continue
		if _hostility_toward(c, npc) >= 10 or (c.faction_id != "" and c.faction_id != npc.faction_id and npc.faction_id != ""):
			if foe == null or _hostility_toward(c, npc) > _hostility_toward(foe, npc):
				foe = c
	if foe == null:
		return
	combat_manager.start_battle(world, [npc.character_id], [foe.character_id], {"source": {"type": "npc_feud", "label": "私斗"}})
# ---------------------------------------------------------------------------
# AI 在场感：心声 / 风闻 / 关系评语 / 年记自述 / 意图 / 世界书记官
# 所有调度只在 AI 激活且世界允许时发生；默认规则模式零开销、零随机数消耗。
# ---------------------------------------------------------------------------

func _schedule_ai_presence(world: WorldInstance, template: WorldDefinition) -> void:
	var ai := get_node_or_null("../AIServiceClient")
	if ai == null or not ai.has_method("can_use_ai_in_world") or not bool(ai.can_use_ai_in_world(world)):
		return
	var day := int(world.world_time)
	var hosts: Array = []
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.system_id != "" and not c.is_competitor and not c.ascended:
			hosts.append(c)
	if hosts.is_empty():
		return
	var host: CharacterInstance = world.focus_host()
	if host == null or not hosts.has(host):
		host = hosts[0]
	_maybe_request_intent(ai, world, host, day)
	if day % 5 == 0:
		_maybe_request_region_rumor(ai, world, host, day)
	if day % 15 == 0:
		_maybe_request_relationship_note(ai, world, host, day)
	_maybe_request_autobiography(ai, world, hosts, day)
	if day % 10 == 0:
		_maybe_request_scribe(ai, world, hosts, day)
	if day % 4 == 0:
		_apply_scribe_seed(world, host, template)

func _intent_action_spec(action_id: String) -> Dictionary:
	for entry in INTENT_ACTIONS:
		if str(entry.get("action_id", "")) == action_id:
			return entry
	return {}

func _build_intent_targets(world: WorldInstance, host: CharacterInstance) -> Array:
	var out: Array = []
	var seen := {}
	# 关系中的熟人（拜访对象）
	for tid in host.relations.keys():
		if out.size() >= 4:
			break
		var c: CharacterInstance = world.get_character(str(tid))
		if c == null or c == host or not c.alive or c.is_competitor or c.ascended:
			continue
		if seen.has(c.character_id):
			continue
		seen[c.character_id] = true
		var rec = host.relations[tid]
		var rel_tag := ""
		var aff := 0
		var tru := 0
		if typeof(rec) == TYPE_DICTIONARY:
			aff = int(rec.get("affection", 0))
			tru = int(rec.get("trust", 0))
			var tags = rec.get("relationship_tags", [])
			if typeof(tags) == TYPE_ARRAY and not tags.is_empty():
				rel_tag = str(tags[0])
		out.append({"target_id": c.character_id, "kind": "character", "name": c.name, "location": c.location_id, "note": "关系：%s（好感 %d 信任 %d）" % [rel_tag if rel_tag != "" else "相识", aff, tru]})
	# 可以去的地方（已知道路可达的其它区域）
	for region in world.regions:
		if out.size() >= 8:
			break
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid := str(region.get("region_id", ""))
		if rid == "" or rid == host.location_id or seen.has(rid):
			continue
		if HostBehavior.find_path(world, host.location_id, rid).size() <= 1:
			continue
		seen[rid] = true
		out.append({"target_id": rid, "kind": "region", "name": str(region.get("name", "")), "location": rid, "note": "尚未踏足" if not world.seen_region(rid) else "已到访"})
	return out

func _fallback_intent_target(world: WorldInstance, host: CharacterInstance, action: String) -> Dictionary:
	if action == "visit_ally":
		var best: CharacterInstance = null
		var best_score := -INF
		for tid in host.relations.keys():
			var c: CharacterInstance = world.get_character(str(tid))
			if c == null or c == host or not c.alive or c.is_competitor or c.ascended:
				continue
			var rec = host.relations[tid]
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			var score := float(rec.get("affection", 0)) + float(rec.get("trust", 0)) - float(rec.get("hostility", 0)) * 1.5
			if score > best_score:
				best_score = score
				best = c
		if best != null:
			return {"target_id": best.character_id, "kind": "character", "name": best.name, "location": best.location_id}
		return {}
	if action in ["seek_herb", "seek_insight", "seek_fortune"]:
		for region in world.regions:
			if typeof(region) != TYPE_DICTIONARY:
				continue
			var rid := str(region.get("region_id", ""))
			if rid == "" or rid == host.location_id:
				continue
			if world.seen_region(rid):
				continue
			if HostBehavior.find_path(world, host.location_id, rid).size() > 1:
				return {"target_id": rid, "kind": "region", "name": str(region.get("name", "")), "location": rid}
		for region in world.regions:
			if typeof(region) != TYPE_DICTIONARY:
				continue
			var rid2 := str(region.get("region_id", ""))
			if rid2 == "" or rid2 == host.location_id:
				continue
			if HostBehavior.find_path(world, host.location_id, rid2).size() > 1:
				return {"target_id": rid2, "kind": "region", "name": str(region.get("name", "")), "location": rid2}
	return {}

func _maybe_request_intent(ai: Node, world: WorldInstance, host: CharacterInstance, day: int) -> void:
	if host == null or not host.alive or host.in_battle or host.system_suspended or host.demon_fallen or host.ascended:
		return
	if AIPresence.is_pause_pursuit(world, host.character_id):
		return
	var next_day := int(world.world_flags.get("intent_next_day_" + host.character_id, host.system_bind_day + 6))
	if day < next_day:
		return
	world.world_flags["intent_next_day_" + host.character_id] = day + 12
	var existing = world.world_flags.get("intent_" + host.character_id, null)
	if typeof(existing) == TYPE_DICTIONARY and day - int(existing.get("day", -999)) <= 20:
		return
	var targets := _build_intent_targets(world, host)
	var options: Array = []
	for entry in INTENT_ACTIONS:
		if bool(entry.get("needs_target", false)) and targets.is_empty():
			continue
		options.append(entry.duplicate(true))
	ai.request_intent(world, host, options, targets)

func _receive_intent(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var host: CharacterInstance = world.get_character(str(meta.get("character_id", "")))
	if host == null or not host.alive or host.is_competitor or host.ascended:
		return
	var ai := get_node_or_null("../AIServiceClient")
	if ai == null or not ai.can_use_ai_in_world(world):
		return
	var action := str(response.get("action_id", ""))
	var options = meta.get("options", [])
	if typeof(options) != TYPE_ARRAY or not action in options:
		return
	var day := int(meta.get("day", world.world_time))
	if int(world.world_time) > day + 3:
		return
	var spec := _intent_action_spec(action)
	if spec.is_empty():
		return
	var target: Dictionary = {}
	var raw_targets = meta.get("targets", [])
	var target_id := str(response.get("target_id", ""))
	if target_id != "" and typeof(raw_targets) == TYPE_ARRAY:
		for entry in raw_targets:
			if typeof(entry) == TYPE_DICTIONARY and str(entry.get("target_id", "")) == target_id:
				target = entry
				break
	if target.is_empty() and (bool(spec.get("needs_target", false)) or action in ["seek_herb", "seek_insight", "seek_fortune"]):
		target = _fallback_intent_target(world, host, action)
	if bool(spec.get("needs_target", false)) and target.is_empty():
		return
	var goal := AIPresence.clean_text(str(response.get("goal", "")), 40)
	var reason := AIPresence.clean_text(str(response.get("reason", "")), 80)
	if goal == "":
		goal = reason if reason != "" else "%s想%s" % [host.name, str(spec.get("label", "静养"))]
	var target_region := str(target.get("location", ""))
	if target_region == "" and str(target.get("kind", "")) == "region":
		target_region = str(target.get("target_id", ""))
	world.world_flags["intent_" + host.character_id] = {
		"action": action, "target_id": str(target.get("target_id", "")), "target_kind": str(target.get("kind", "")),
		"target_region": target_region, "goal": goal, "reason": reason, "day": day, "location": host.location_id,
	}
	AIPresence.set_thought(world, host.character_id, goal, day, goal)
	event_manager.record_event(world, "host_intent", [host.character_id], host.location_id, {"ai_intent": action, "goal": goal}, {"_narrative": "%s心想：“%s”" % [host.name, goal]})

func _intent_choice(world: WorldInstance, actor: CharacterInstance, normal: Dictionary) -> Dictionary:
	if actor == null or not actor.alive or actor.in_battle or int(actor.health) < 30:
		return normal
	if typeof(actor.pending_advice) == TYPE_DICTIONARY and not actor.pending_advice.is_empty():
		return normal
	if actor.system_suspended or actor.demon_fallen or actor.ascended:
		return normal
	if AIPresence.is_pause_pursuit(world, actor.character_id):
		return normal
	var ai := get_node_or_null("../AIServiceClient")
	if ai == null or not ai.can_use_ai_in_world(world):
		return normal
	var key := "intent_" + actor.character_id
	var raw = world.world_flags.get(key, null)
	if typeof(raw) != TYPE_DICTIONARY:
		return normal
	var intent: Dictionary = raw
	var day := int(intent.get("day", -999))
	if int(world.world_time) - day > 24:
		world.world_flags.erase(key)
		return normal
	var action := str(intent.get("action", ""))
	if _intent_action_spec(action).is_empty():
		world.world_flags.erase(key)
		return normal
	var target_id := str(intent.get("target_id", ""))
	var target_region := str(intent.get("target_region", ""))
	if target_region != "" and actor.location_id != target_region:
		var path := HostBehavior.find_path(world, actor.location_id, target_region)
		if path.size() > 1:
			return {"action": "move", "next_region_id": path[1]}
	if action == "visit_ally" and target_id != "":
		var other: CharacterInstance = world.get_character(target_id)
		if other != null and other.alive and other.location_id != actor.location_id:
			var path2 := HostBehavior.find_path(world, actor.location_id, other.location_id)
			if path2.size() > 1:
				return {"action": "move", "next_region_id": path2[1]}
	_resolve_intent(world, actor, intent)
	world.world_flags.erase(key)
	return normal

func _small_cultivation_gain(world: WorldInstance, actor: CharacterInstance, template: WorldDefinition, percent: int) -> int:
	var required: int = template.get_realm_required_progress(actor.realm) if template != null else 100
	var gain: int = maxi(2, int(round(float(required) * float(percent) / 100.0)))
	apply_cultivation(world, actor, gain, "ai_intent", false, template)
	return gain

func _resolve_intent(world: WorldInstance, actor: CharacterInstance, intent: Dictionary) -> void:
	var action := str(intent.get("action", ""))
	var goal := str(intent.get("goal", ""))
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var outcome := ""
	var changes: Dictionary = {"ai_intent": action, "goal": goal}
	match action:
		"seek_healing":
			var before := int(actor.health)
			actor.health = mini(100, before + 18)
			changes["health"] = int(actor.health) - before
			outcome = "循着念头寻药调息，面色渐渐好转。"
		"seek_herb":
			actor.add_item("spirit_herb", 1)
			changes["item"] = "spirit_herb"
			outcome = "在崖畔石缝间寻得一株灵草。"
		"visit_ally":
			var other: CharacterInstance = world.get_character(str(intent.get("target_id", "")))
			if other != null and other.alive and other.location_id == actor.location_id:
				RelationshipManager.apply_directed_delta(world, actor.character_id, other.character_id, {"affection": 5, "trust": 4, "familiarity": 4}, "")
				RelationshipManager.apply_directed_delta(world, other.character_id, actor.character_id, {"affection": 4, "trust": 3, "familiarity": 4}, "")
				changes["target_id"] = other.character_id
				outcome = "与%s把酒叙旧，情谊更深了一分。" % other.name
			else:
				changes["cultivation"] = _small_cultivation_gain(world, actor, template, 6)
				outcome = "虽未见到故人，一路上倒也想通了几分道理。"
		"seek_insight":
			changes["cultivation"] = _small_cultivation_gain(world, actor, template, 8)
			outcome = "见山川流转，心有所悟，修为更进一步。"
		"seek_breakthrough":
			changes["cultivation"] = _small_cultivation_gain(world, actor, template, 12)
			actor.health = maxi(1, int(actor.health) - 5)
			changes["health"] = -5
			outcome = "闭关吐纳数日，耗尽心力，修为却更凝实了。"
		"seek_fortune":
			var pool := ["spirit_herb", "healing_pill", "cultivation_pill"]
			var item_id := str(pool[absi(hash(actor.character_id + "|" + str(int(intent.get("day", 0))))) % pool.size()])
			actor.add_item(item_id, 1)
			changes["item"] = item_id
			outcome = "循着山势探到一处旧洞府，拾得遗落之物。"
		"rest":
			var before_h := int(actor.health)
			actor.health = mini(100, before_h + 12)
			changes["health"] = int(actor.health) - before_h
			outcome = "静养数日，气息渐平。"
		_:
			return
	var narrative := "「%s」%s" % [goal, outcome]
	event_manager.record_event(world, "host_encounter", [actor.character_id], actor.location_id, changes, {"_narrative": "%s%s" % [actor.name, narrative]}, template)

func _maybe_request_region_rumor(ai: Node, world: WorldInstance, host: CharacterInstance, day: int) -> void:
	var ordered: Array = [host.location_id]
	for rid in host.visited_regions:
		if not rid in ordered:
			ordered.append(str(rid))
	for raw_rid in ordered:
		var rid := str(raw_rid)
		if rid == "" or not world.seen_region(rid):
			continue
		var cur := AIPresence.get_region_rumor(world, rid)
		if bool(cur.get("visible", false)) and day - int(cur.get("day", -99)) < 10:
			continue
		if day - int(world.world_flags.get("rumor_req_" + rid, -99)) < 10:
			continue
		world.world_flags["rumor_req_" + rid] = day
		var region: Dictionary = world.get_region(rid)
		var subject: Dictionary = {
			"region_id": rid, "name": str(region.get("name", "")),
			"description": str(region.get("description", "")),
			"host_name": host.name, "host_realm": world.get_realm_name(host.realm),
			"day": day,
		}
		ai.request_flavor(world, "region", subject)
		return

func _receive_region_rumor(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var rid := str(meta.get("region_id", ""))
	if rid == "":
		return
	var day := int(meta.get("day", world.world_time))
	if int(world.world_time) > day + 8:
		return
	var text := AIPresence.clean_text(str(response.get("text", "")), 120)
	if text == "":
		return
	AIPresence.set_region_rumor(world, rid, text, int(world.world_time))
func _maybe_request_relationship_note(ai: Node, world: WorldInstance, host: CharacterInstance, day: int) -> void:
	var best: CharacterInstance = null
	var best_score := -INF
	for tid in host.relations.keys():
		var other: CharacterInstance = world.get_character(str(tid))
		if other == null or other == host or not other.alive:
			continue
		var rec = host.relations[tid]
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		if day - int(world.world_flags.get("relnote_req_" + other.character_id, -99)) < 15:
			continue
		var cur := AIPresence.get_relationship_note(world, host.character_id, other.character_id)
		if bool(cur.get("visible", false)) and day - int(cur.get("day", -99)) < 20:
			continue
		var score := float(rec.get("affection", 0)) + float(rec.get("trust", 0)) + float(rec.get("familiarity", 0)) * 0.5 - float(rec.get("hostility", 0))
		if score > best_score:
			best_score = score
			best = other
	if best == null:
		return
	var rec2 = host.relations.get(best.character_id, {})
	world.world_flags["relnote_req_" + best.character_id] = day
	var thought := AIPresence.get_thought(world, host.character_id)
	var subject: Dictionary = {
		"character_id": host.character_id, "other_id": best.character_id,
		"视角人物": host.name, "对象": best.name,
		"关系": {
			"好感": int(rec2.get("affection", 0)) if typeof(rec2) == TYPE_DICTIONARY else 0,
			"信任": int(rec2.get("trust", 0)) if typeof(rec2) == TYPE_DICTIONARY else 0,
			"敌意": int(rec2.get("hostility", 0)) if typeof(rec2) == TYPE_DICTIONARY else 0,
			"标签": (rec2.get("relationship_tags", []) as Array).duplicate() if typeof(rec2) == TYPE_DICTIONARY and typeof(rec2.get("relationship_tags", [])) == TYPE_ARRAY else [],
		},
		"视角人物近况": str(thought.get("text", "")) if bool(thought.get("visible", false)) else "",
	}
	ai.request_flavor(world, "relationship", subject)

func _receive_relationship_note(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var cid := str(meta.get("character_id", ""))
	var oid := str(meta.get("other_id", ""))
	if cid == "" or oid == "":
		return
	var day := int(meta.get("day", world.world_time))
	if int(world.world_time) > day + 10:
		return
	var text := AIPresence.clean_text(str(response.get("text", "")), 100)
	if text == "":
		return
	AIPresence.set_relationship_note(world, cid, oid, text, int(world.world_time))

func _maybe_request_autobiography(ai: Node, world: WorldInstance, hosts: Array, day: int) -> void:
	for c in hosts:
		if not (c is CharacterInstance):
			continue
		var cid: String = c.character_id
		if day - int(world.world_flags.get("autobiography_req_day_" + cid, -9999)) < 90:
			continue
		world.world_flags["autobiography_req_day_" + cid] = day
		ai.request_autobiography(world, c)
		return

func _receive_autobiography(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var cid := str(meta.get("character_id", ""))
	if cid == "":
		return
	var text := AIPresence.clean_text(str(response.get("summary", "")), 320)
	if text == "":
		return
	AIPresence.set_autobiography(world, cid, text, int(world.world_time))

func _maybe_request_scribe(ai: Node, world: WorldInstance, hosts: Array, day: int) -> void:
	if day < int(world.world_flags.get("scribe_next_day", 10)):
		return
	world.world_flags["scribe_next_day"] = day + 10
	var pending_raw = world.world_flags.get("scribe_seeds", [])
	if typeof(pending_raw) == TYPE_ARRAY and pending_raw.size() >= 2:
		return
	var host_summaries: Array = []
	for c in hosts:
		if host_summaries.size() >= 3:
			break
		var thought := AIPresence.get_thought(world, c.character_id)
		host_summaries.append({
			"姓名": c.name, "所在地": world.get_region_name(c.location_id), "境界": world.get_realm_name(c.realm),
			"健康": int(c.health), "心愿": (c.personal_goals as Array).slice(0, 2),
			"近期所想": str(thought.get("text", "")) if bool(thought.get("visible", false)) else "",
		})
	var events_out: Array = []
	for index in range(world.event_history.size() - 1, -1, -1):
		if events_out.size() >= 6:
			break
		var ev = world.event_history[index]
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var etype := str(ev.get("event_type", ""))
		if etype in ["host_cultivation", "host_rest", "host_checkin", "host_move"]:
			continue
		events_out.append({"day": int(ev.get("world_time", 0)), "type": etype, "text": world.story_text(ev).left(90)})
	var regions_out: Array = []
	if not hosts.is_empty():
		for rid in hosts[0].visited_regions:
			if regions_out.size() >= 6:
				break
			regions_out.append(world.get_region_name(str(rid)))
	ai.request_scribe(world, {"hosts": host_summaries, "recent_events": events_out, "regions": regions_out})

func _receive_scribe(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var day := int(meta.get("day", world.world_time))
	if int(world.world_time) > day + 10:
		return
	var raw_seeds = response.get("seeds", [])
	var seeds: Array = []
	if typeof(raw_seeds) == TYPE_ARRAY:
		for entry in raw_seeds:
			if typeof(entry) == TYPE_DICTIONARY:
				seeds.append(entry)
	AIPresence.set_scribe(world, str(response.get("summary", "")), seeds, int(world.world_time))

func _apply_scribe_seed(world: WorldInstance, host: CharacterInstance, template: WorldDefinition) -> void:
	if host == null or not host.alive or host.in_battle or host.ascended or host.system_suspended or host.demon_fallen:
		return
	var seed := AIPresence.pop_scribe_seed(world)
	if seed.is_empty():
		return
	var text := AIPresence.clean_text(str(seed.get("text", "")), 120)
	if text == "":
		return
	var title := AIPresence.clean_text(str(seed.get("title", "际遇")), 24)
	if title == "":
		title = "际遇"
	var effect: Dictionary = {}
	if typeof(seed.get("effect", {})) == TYPE_DICTIONARY:
		effect = seed.get("effect", {})
	var changes: Dictionary = {"ai_seed": true, "seed_kind": str(seed.get("kind", "opportunity")), "seed_title": title}
	var gain := clampi(int(effect.get("cultivation", 0)), 0, 25)
	if gain > 0:
		apply_cultivation(world, host, gain, "ai_seed", false, template)
		changes["cultivation"] = gain
	var dhealth := clampi(int(effect.get("health", 0)), -20, 20)
	if dhealth != 0:
		var before_h := int(host.health)
		host.health = clampi(before_h + dhealth, 1, 100)
		changes["health"] = int(host.health) - before_h
	var dtrust := clampi(int(effect.get("trust", 0)), -8, 8)
	if dtrust != 0:
		var before_t := int(host.system_trust)
		host.system_trust = clampi(before_t + dtrust, 0, 100)
		changes["trust"] = int(host.system_trust) - before_t
	var item := str(effect.get("item", ""))
	if item in ["spirit_herb", "healing_pill", "cultivation_pill"]:
		var cnt := clampi(int(effect.get("item_count", 1)), 1, 2)
		host.add_item(item, cnt)
		changes["item"] = item
		changes["item_count"] = cnt
	var narrative := "『%s』%s" % [title, text]
	event_manager.record_event(world, "host_encounter", [host.character_id], host.location_id, changes, {"_narrative": "%s%s" % [host.name, narrative]}, template)


## 对战开场对白的结果：写入事件叙事，并把两句台词嵌进剧情战场景（供查看剧情/回放阅读）。
func _receive_battle_banter(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var text := AIPresence.clean_text(str(response.get("text", "")), 100)
	if text == "":
		return
	var parts: PackedStringArray = text.split("|", false)
	if parts.is_empty():
		return
	var opp_line := AIPresence.clean_text(str(parts[0]), 40)
	var host_line := AIPresence.clean_text(str(parts[1]), 40) if parts.size() >= 2 else ""
	if host_line == "":
		var trimmed := text
		var cut: int = trimmed.length() / 2
		opp_line = AIPresence.clean_text(trimmed.substr(0, cut), 40)
		host_line = AIPresence.clean_text(trimmed.substr(cut), 40)
	if opp_line == "" or host_line == "":
		return
	var host: CharacterInstance = world.get_character(str(meta.get("host_id", "")))
	var other: CharacterInstance = world.get_character(str(meta.get("other_id", "")))
	var kind_label := str(meta.get("kind_label", "对战"))
	var region_name := world.get_region_name(host.location_id) if host != null else ""
	var host_name := host.name if host != null else "宿主"
	var other_name := other.name if other != null else "对手"
	var narrative := "%s与%s在%s%s。%s：“%s” %s：“%s”" % [host_name, other_name, region_name, kind_label, other_name, opp_line, host_name, host_line]
	var event_id := str(meta.get("event_id", ""))
	if event_id != "":
		for ev in world.event_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_id", "")) == event_id:
				ev["ai_narrative"] = narrative
				break
	var battle_id := str(meta.get("battle_id", ""))
	if battle_id != "":
		for rec in world.battle_history:
			if typeof(rec) != TYPE_DICTIONARY or str(rec.get("battle_id", "")) != battle_id:
				continue
			var src = rec.get("source", {})
			if typeof(src) == TYPE_DICTIONARY and typeof(src.get("scene", {})) == TYPE_DICTIONARY and not (src.get("scene", {}) as Dictionary).is_empty():
				var scene: Dictionary = src.get("scene", {})
				var old_lines = scene.get("lines", [])
				var merged: Array = []
				if typeof(old_lines) == TYPE_ARRAY and not (old_lines as Array).is_empty():
					merged.append((old_lines as Array)[0])
				else:
					merged.append([-1, "%s，%s将启。" % [str(scene.get("place", "")), kind_label]])
				merged.append([1, opp_line])
				merged.append([0, host_line])
				if typeof(old_lines) == TYPE_ARRAY and (old_lines as Array).size() > 3:
					merged.append((old_lines as Array)[old_lines.size() - 1])
				scene["lines"] = merged
				rec["source"]["scene"] = scene
			break
	if event_manager != null and event_manager.has_signal("story_updated"):
		event_manager.story_updated.emit()

## 境界纪事：把 AI 写的小说体日志存入 world_flags（随世界存档保存）。
func _receive_realm_log(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var cid := str(meta.get("character_id", ""))
	if cid == "":
		return
	var text := AIPresence.clean_text(str(response.get("text", "")), 420)
	if text == "":
		return
	AIPresence.add_realm_log(world, cid, {
		"realm": int(meta.get("realm", 0)),
		"realm_name": str(meta.get("realm_name", "")),
		"day": int(meta.get("day", world.world_time)),
		"text": text,
	})


# ---------------------------------------------------------------------------
# 巅峰猎杀：宿主达到最高境界后猎杀其他最高境界修行者（暗杀/下毒/用计/正面对决）
# 成功：斩杀目标、系统吞噬其修为（永久战力）、夺取法宝丹药；败露：招致其交好者仇恨
# ---------------------------------------------------------------------------

const PEAK_HUNT_METHODS := ["assassinate", "poison", "scheme", "duel"]
const PEAK_HUNT_METHOD_LABELS := {
	"assassinate": "暗杀",
	"poison": "下毒",
	"scheme": "用计",
	"duel": "正面对决",
}

func get_peak_hunt_order(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	if world == null or host == null:
		return {}
	var raw = world.world_flags.get("peak_hunt_order_" + host.character_id, {})
	if typeof(raw) == TYPE_DICTIONARY:
		var target_id: String = str(raw.get("target_id", ""))
		if target_id != "":
			return raw
	elif typeof(raw) == TYPE_STRING and str(raw) != "":
		return {"target_id": str(raw), "method": "", "method_label": "由宿主自行判断", "issued_day": 0}
	return {}

## 玩家在“飞升击杀名单”中指定目标并发布击杀令。
## 令状持久化在 world_flags，下一次宿主行动日优先执行；目标仍由真实存活/境界校验。
func assign_peak_hunt_target(world: WorldInstance, host: CharacterInstance, target_id: String, method: String = "") -> Dictionary:
	if world == null or host == null or not host.alive or host.ascended or host.is_competitor:
		return {"ok": false, "reason": "当前宿主无法接受击杀令"}
	if host.system_id == "" or host.system_suspended or host.demon_fallen:
		return {"ok": false, "reason": "宿主系统未处于可发布状态"}
	if host.in_battle:
		return {"ok": false, "reason": "宿主正在战斗中，无法发布击杀令"}
	if not world.is_connected_world():
		return {"ok": false, "reason": "世界尚未连接"}
	var limit: int = world.get_realm_limit()
	if int(host.realm) < limit:
		return {"ok": false, "reason": "宿主尚未达到本界最高境界"}
	var target: CharacterInstance = world.get_character(target_id)
	if target == null or not target.alive or target.ascended or target.character_id == host.character_id:
		return {"ok": false, "reason": "目标不存在、已故或不可猎杀"}
	if int(target.realm) < limit:
		return {"ok": false, "reason": "目标已不再是本界最高境界修行者"}
	if method != "" and not PEAK_HUNT_METHODS.has(method):
		return {"ok": false, "reason": "不支持的猎杀手法"}
	var previous: Dictionary = get_peak_hunt_order(world, host)
	var same_order: bool = str(previous.get("target_id", "")) == target.character_id and str(previous.get("method", "")) == method and int(previous.get("issued_day", -1)) == int(world.world_time)
	var method_label: String = "由宿主自行判断" if method == "" else str(PEAK_HUNT_METHOD_LABELS.get(method, method))
	var order: Dictionary = {
		"target_id": target.character_id,
		"target_name": target.name,
		"method": method,
		"method_label": method_label,
		"issued_day": int(world.world_time),
	}
	world.world_flags["peak_hunt_order_" + host.character_id] = order
	# 发布当刻解除旧冷却，让宿主在下一个行动日立即出手。
	world.world_flags["peak_hunt_next_" + host.character_id] = int(world.world_time)
	if same_order:
		return {"ok": true, "order": order.duplicate(true), "message": "击杀令已生效：目标 %s（%s）" % [target.name, method_label]}
	var text: String = "系统已向%s发布击杀令：目标「%s」（%s，战力 %d），手法：%s。宿主将在下一个行动日择机出手；若行动败露，目标交好者会记恨宿主。" % [
		host.name, target.name, world.get_realm_name(target.realm), CombatPowerCalculator.get_total(target), method_label,
	]
	world.system_communications.append({
		"day": int(world.world_time), "speaker": "system", "text": text, "kind": "peak_hunt_order",
		"host_id": host.character_id, "target_id": target.character_id, "method": method,
	})
	while world.system_communications.size() > 300:
		world.system_communications.pop_front()
	host.add_memory(int(world.world_time), "peak_hunt_order", text, MemoryManager.recent_limit())
	return {"ok": true, "order": order.duplicate(true), "message": "击杀令已发布：%s（%s）" % [target.name, method_label]}

func _maybe_peak_hunt(world: WorldInstance, host: CharacterInstance, day: int) -> void:
	if host == null or not host.alive or host.ascended or host.is_competitor or host.in_battle or host.system_suspended or host.demon_fallen:
		return
	if host.system_id == "" or int(host.health) < 30:
		return
	var limit: int = world.get_realm_limit()
	if int(host.realm) < limit:
		return
	var next_day: int = int(world.world_flags.get("peak_hunt_next_" + host.character_id, 0))
	if day < next_day:
		return
	var order: Dictionary = get_peak_hunt_order(world, host)
	var ordered_id: String = str(order.get("target_id", ""))
	var targets: Array = []
	var ordered_target: CharacterInstance = null
	for c in world.characters:
		if not (c is CharacterInstance) or c.character_id == host.character_id or not c.alive or c.ascended or int(c.realm) < limit:
			continue
		targets.append(c)
		if ordered_id != "" and c.character_id == ordered_id:
			ordered_target = c
	if targets.is_empty():
		if ordered_id != "":
			world.world_flags.erase("peak_hunt_order_" + host.character_id)
		return
	if ordered_id != "":
		if ordered_target == null:
			# 令状目标已死亡或不再是巅峰修士，撤销旧令后回到常规推演。
			world.world_flags.erase("peak_hunt_order_" + host.character_id)
			order = {}
			ordered_id = ""
		elif ordered_target.in_battle:
			return
	var available: Array = []
	for t in targets:
		if not t.in_battle:
			available.append(t)
	if available.is_empty():
		return
	available.sort_custom(func(a, b):
		var pa: int = CombatPowerCalculator.get_total(a)
		var pb: int = CombatPowerCalculator.get_total(b)
		if pa == pb:
			return str(a.character_id) < str(b.character_id)
		return pa < pb
	)
	world.world_flags["peak_hunt_next_" + host.character_id] = day + 30
	var target: CharacterInstance = ordered_target if ordered_target != null else available[0]
	var forced_method: String = str(order.get("method", ""))
	if not PEAK_HUNT_METHODS.has(forced_method):
		forced_method = ""
	if forced_method != "":
		var forced_label: String = str(PEAK_HUNT_METHOD_LABELS.get(forced_method, "暗杀"))
		_resolve_peak_hunt(world, host, target, forced_method, "奉系统击杀令，以%s除掉%s" % [forced_label, target.name])
		return
	var ai := get_node_or_null("../AIServiceClient")
	if ai != null and ai.has_method("can_use_ai_in_world") and bool(ai.can_use_ai_in_world(world)):
		var options: Array = [
			{"action_id": "assassinate", "label": "暗杀", "说明": "潜入行刺，成败看实力与谨慎，暴露风险中等"},
			{"action_id": "poison", "label": "下毒", "说明": "在饮食丹药中做手脚，目标越虚弱越易得手，暴露风险较低"},
			{"action_id": "scheme", "label": "用计谋", "说明": "设局借刀杀人，成败看心智与实力，暴露风险中等"},
			{"action_id": "duel", "label": "正面对决", "说明": "光明正大以死战定生死，成败看战力，必然人尽皆知"},
		]
		var target_list: Array = []
		for t in available:
			target_list.append({"target_id": t.character_id, "name": t.name, "realm": world.get_realm_name(t.realm), "health": int(t.health), "power": CombatPowerCalculator.get_total(t)})
		var prompt: String = "宿主已至本界最高境界。为独享飞升，需要除掉另一位最高境界修行者。请从合法手法中选择一种，并可填 target_id 指定目标；reason 用第一人称简述打算，不要透露选项代号。"
		if ordered_id != "":
			prompt = "系统已发布击杀令，目标锁定为%s。请从合法手法中选择一种并说明打算；target_id 必须保持为%s。" % [target.name, target.character_id]
		var ask: Dictionary = {
			"decision_id": "peak_hunt_" + str(day),
			"legal_actions": options,
			"state_revision": 0,
			"personality": {"system": "", "traits": host.personality_traits.duplicate(true)},
			"goals": {},
			"relevant_memories": MemoryManager.get_context_for_ai(host, world, 4),
			"relationships": [],
			"人物": ai.character_context(world, host),
			"目标": target_list,
			"问题": prompt,
		}
		var meta: Dictionary = {
			"kind": "peak_hunt", "world_id": world.world_id, "character_id": host.character_id, "day": day,
			"options": ["assassinate", "poison", "scheme", "duel"], "target_default": target.character_id,
			"forced_target_id": ordered_id,
		}
		if ai.has_method("_enqueue") and bool(ai._enqueue("/decision", ask, meta).get("queued", false)):
			return
	var methods: Array = PEAK_HUNT_METHODS
	var method: String = str(methods[absi(hash(host.character_id + "|" + str(day) + "|" + target.character_id)) % methods.size()])
	_resolve_peak_hunt(world, host, target, method, "规则推演")

func _receive_peak_hunt(response: Dictionary, meta: Dictionary) -> void:
	var world: WorldInstance = world_manager.get_connected_world(str(meta.get("world_id", "")))
	if world == null:
		return
	var host: CharacterInstance = world.get_character(str(meta.get("character_id", "")))
	if host == null or not host.alive or host.ascended:
		return
	if int(world.world_time) > int(meta.get("day", world.world_time)) + 3:
		return
	var method := str(response.get("action_id", ""))
	var options = meta.get("options", [])
	if typeof(options) != TYPE_ARRAY or not method in options:
		method = "assassinate"
	var target: CharacterInstance = null
	var forced_id: String = str(meta.get("forced_target_id", ""))
	if forced_id != "":
		var forced: CharacterInstance = world.get_character(forced_id)
		if forced != null and forced.alive and forced.character_id != host.character_id and int(forced.realm) >= world.get_realm_limit() and not forced.ascended:
			target = forced
	if target == null:
		var tid := str(response.get("target_id", ""))
		target = world.get_character(tid) if tid != "" else null
	if target == null or not target.alive or target.character_id == host.character_id or int(target.realm) < world.get_realm_limit() or target.ascended:
		target = world.get_character(str(meta.get("target_default", "")))
	if target == null or not target.alive:
		return
	var reason := AIPresence.clean_text(str(response.get("reason", "")), 60)
	_resolve_peak_hunt(world, host, target, method, reason)

func _resolve_peak_hunt(world: WorldInstance, host: CharacterInstance, target: CharacterInstance, method: String, reason: String = "", roll_override: float = -1.0, disc_override: float = -1.0) -> void:
	if world == null or host == null or target == null or not host.alive or not target.alive:
		return
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var day := int(world.world_time)
	var host_power: int = CombatPowerCalculator.get_total(host)
	var target_power: int = CombatPowerCalculator.get_total(target)
	var ratio: float = float(host_power) / maxf(1.0, float(host_power + target_power))
	var traits: Dictionary = host.personality_traits if typeof(host.personality_traits) == TYPE_DICTIONARY else {}
	var method_label := "暗杀"
	var success := 0.0
	var discovery := 0.3
	var cause := "遭人暗杀身亡"
	match method:
		"poison":
			method_label = "下毒"
			cause = "中毒身亡"
			success = 0.38 + ratio * 0.35 + (1.0 - clampf(float(target.health) / 100.0, 0.0, 1.0)) * 0.2
			discovery = 0.25
		"scheme":
			method_label = "用计"
			cause = "中计身亡"
			success = 0.28 + ratio * 0.40 + clampf(float(traits.get("ambition", 0)) / 200.0, -0.1, 0.1)
			discovery = 0.35
		"duel":
			method_label = "正面对决"
			cause = "死战落败，被%s斩杀"
			success = 0.05 + ratio * 0.75
			discovery = 1.0
		_:
			method = "assassinate"
			method_label = "暗杀"
			cause = "遭人暗杀身亡"
			success = 0.30 + ratio * 0.45 + clampf(float(traits.get("discipline", 0)) / 200.0, -0.08, 0.08)
			discovery = 0.30
	success = clampf(success, 0.12, 0.92)
	var roll: float = roll_override
	if roll < 0.0:
		roll = float(absi(hash(str(world.seed) + "|hunt|" + str(day) + "|" + host.character_id + "|" + target.character_id + "|" + method)) % 100) / 100.0
	var ok: bool = roll <= success
	var disc_roll: float = disc_override
	if disc_roll < 0.0:
		disc_roll = float(absi(hash(str(world.seed) + "|hunt_disc|" + str(day) + "|" + host.character_id + "|" + target.character_id + "|" + method)) % 100) / 100.0
	var discovered: bool = (method == "duel") or disc_roll <= discovery
	var absorbed := 0
	var loot: Dictionary = {}
	var witness_ids: Array = []
	var witness_names: Array = []
	var changes: Dictionary = {"method": method, "method_label": method_label, "target_id": target.character_id, "target_name": target.name, "success": ok, "discovered": discovered}
	var narrative := ""
	if ok:
		var real_cause: String = cause % host.name if cause.find("%s") >= 0 else cause
		LifeSimulation.kill_character(world, target, real_cause, _sim_ctx())
		absorbed = maxi(10, int(round(float(target_power) * 0.15)))
		host.absorbed_power = int(host.absorbed_power) + absorbed
		world.world_flags["peak_absorbed_count_" + host.character_id] = int(world.world_flags.get("peak_absorbed_count_" + host.character_id, 0)) + 1
		var current_order: Dictionary = get_peak_hunt_order(world, host)
		if str(current_order.get("target_id", "")) == target.character_id:
			world.world_flags.erase("peak_hunt_order_" + host.character_id)
		for iid_raw in target.inventory.keys():
			var iid := str(iid_raw)
			var cnt: int = int(target.get_item_count(iid))
			if cnt <= 0:
				continue
			host.add_item(iid, cnt)
			target.add_item(iid, -cnt)
			loot[iid] = cnt
		changes["absorbed"] = absorbed
		changes["loot"] = loot
		if discovered:
			for c in world.characters:
				if not (c is CharacterInstance) or c == host or c == target or not c.alive:
					continue
				if _is_friendly_to(c, target):
					RelationshipManager.apply_directed_delta(world, c.character_id, host.character_id, {"hostility": 24, "affection": -12, "trust": -10}, "")
					witness_ids.append(c.character_id)
					witness_names.append(c.name)
					c.add_memory(day, "peak_hunt_revenge", "得知%s死于%s之手，心中埋下了仇恨。" % [target.name, host.name], MemoryManager.recent_limit())
		changes["witnesses"] = witness_ids
		if discovered:
			narrative = "%s以%s除掉了同为最高境界的%s。系统吞噬其修为，战力永久 +%d，并获得其遗物%s。此事败露，%s因此对%s心生仇恨。" % [host.name, method_label, target.name, absorbed, _loot_text(loot), "、".join(witness_names) if not witness_names.is_empty() else "虽无人", host.name]
		else:
			narrative = "%s神不知鬼不觉地以%s除掉了同为最高境界的%s。系统吞噬其修为，战力永久 +%d，并获得其遗物%s。无人知晓此事。" % [host.name, method_label, target.name, absorbed, _loot_text(loot)]
	else:
		host.health = maxi(1, int(host.health) - 18)
		changes["failed_damage"] = 18
		if discovered:
			for c in world.characters:
				if not (c is CharacterInstance) or c == host or c == target or not c.alive:
					continue
				if _is_friendly_to(c, target):
					RelationshipManager.apply_directed_delta(world, c.character_id, host.character_id, {"hostility": 16, "affection": -8}, "")
					witness_ids.append(c.character_id)
					witness_names.append(c.name)
			changes["witnesses"] = witness_ids
			narrative = "%s对%s的%s之计失手，反被识破，受伤不轻。%s因此对%s心生芥蒂。" % [host.name, target.name, method_label, "、".join(witness_names) if not witness_names.is_empty() else "对方", host.name]
		else:
			narrative = "%s对%s的%s之计未能得手，只得暂且罢手，另寻机会。" % [host.name, target.name, method_label]
	if reason != "":
		changes["reason"] = reason
	event_manager.record_event(world, "peak_hunt", [host.character_id, target.character_id] + witness_ids, host.location_id, changes, {"_narrative": narrative}, template)

func _loot_text(loot: Dictionary) -> String:
	if loot.is_empty():
		return "（无）"
	var parts: Array = []
	for iid in loot.keys():
		parts.append("%s×%d" % [str(ItemCatalog.get_definition(str(iid)).get("name", str(iid))), int(loot[iid])])
	return "、".join(parts)

func _is_friendly_to(other: CharacterInstance, target: CharacterInstance) -> bool:
	if other == null or target == null:
		return false
	for rec in [other.relations.get(target.character_id, null), target.relations.get(other.character_id, null)]:
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		if int(rec.get("affection", 0)) >= 10 or int(rec.get("trust", 0)) >= 10:
			return true
		var tags = rec.get("relationship_tags", [])
		if typeof(tags) == TYPE_ARRAY:
			for t in ["朋友", "同门", "师徒", "恋人", "家人", "恩人"]:
				if tags.has(t):
					return true
	return false

# ---------------------------------------------------------------------------
# 恋爱剧情：心动 → 表白结为恋人 → 同游定情 → 结为道侣
# 由关系数值与相处时间推进；事件带 galgame 对话场景，AI 负责每章叙事
# ---------------------------------------------------------------------------

func _maybe_romance(world: WorldInstance, host: CharacterInstance, day: int) -> void:
	if host == null or not host.alive or host.ascended or host.is_competitor or host.in_battle or host.system_suspended or host.demon_fallen:
		return
	var key := "romance_" + host.character_id
	var raw = world.world_flags.get(key, {})
	var st: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	var partner: CharacterInstance = world.get_character(str(st.get("partner_id", ""))) if not st.is_empty() else null
	if not st.is_empty() and (not RelationshipManager.can_romance(host, partner) or not partner.alive):
		world.world_flags.erase(key)
		return
	if st.is_empty():
		var best: CharacterInstance = null
		var best_score := -INF
		for c in world.characters:
			if not (c is CharacterInstance) or c == host or not c.alive or c.ascended or c.is_competitor:
				continue
			if not RelationshipManager.can_romance(host, c):
				continue
			var rec = host.relations.get(c.character_id, {})
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			var aff := int(rec.get("affection", 0))
			var tru := int(rec.get("trust", 0))
			var fam := int(rec.get("familiarity", 0))
			var hos := int(rec.get("hostility", 0))
			if fam < 18 or aff < 22 or hos > 12 or aff + tru < 40:
				continue
			var score := float(aff) + float(tru) * 0.6 + float(fam) * 0.5
			if score > best_score:
				best_score = score
				best = c
		if best == null:
			return
		world.world_flags[key] = {"stage": 1, "partner_id": best.character_id, "day": day}
		RelationshipManager.apply_directed_delta(world, host.character_id, best.character_id, {"affection": 8, "trust": 4, "familiarity": 6}, "")
		RelationshipManager.apply_directed_delta(world, best.character_id, host.character_id, {"affection": 8, "trust": 4, "familiarity": 6}, "")
		_record_romance_event(world, host, best, 1, day)
		return
	var stage := int(st.get("stage", 1))
	if stage >= 4:
		return
	var since := day - int(st.get("day", day))
	var rec_h = host.relations.get(partner.character_id, {})
	var rec_p = partner.relations.get(host.character_id, {})
	var aff_h := int(rec_h.get("affection", 0)) if typeof(rec_h) == TYPE_DICTIONARY else 0
	var tru_h := int(rec_h.get("trust", 0)) if typeof(rec_h) == TYPE_DICTIONARY else 0
	var aff_p := int(rec_p.get("affection", 0)) if typeof(rec_p) == TYPE_DICTIONARY else 0
	match stage:
		1:
			if since < 10 or aff_h < 45 or tru_h < 30 or aff_p < 35:
				return
			# 表白成功 → 正式结为恋人（数值跨过 恋人 标签阈值 75/55/50）
			RelationshipManager.apply_directed_delta(world, host.character_id, partner.character_id, {"affection": 35, "trust": 28, "familiarity": 18}, "")
			RelationshipManager.apply_directed_delta(world, partner.character_id, host.character_id, {"affection": 35, "trust": 28, "familiarity": 18}, "")
			RelationshipManager.add_tag(world, host.character_id, partner.character_id, "恋人")
			RelationshipManager.add_tag(world, partner.character_id, host.character_id, "恋人")
			st["stage"] = 2
			st["day"] = day
			world.world_flags[key] = st
			_record_romance_event(world, host, partner, 2, day)
		2:
			if since < 12:
				return
			RelationshipManager.apply_directed_delta(world, host.character_id, partner.character_id, {"affection": 12, "trust": 8, "familiarity": 12}, "")
			RelationshipManager.apply_directed_delta(world, partner.character_id, host.character_id, {"affection": 12, "trust": 8, "familiarity": 12}, "")
			st["stage"] = 3
			st["day"] = day
			world.world_flags[key] = st
			_record_romance_event(world, host, partner, 3, day)
		3:
			if since < 18 or aff_h < 75 or tru_h < 58 or aff_p < 68:
				return
			RelationshipManager.apply_directed_delta(world, host.character_id, partner.character_id, {"affection": 10, "trust": 10, "familiarity": 10}, "")
			RelationshipManager.apply_directed_delta(world, partner.character_id, host.character_id, {"affection": 10, "trust": 10, "familiarity": 10}, "")
			st["stage"] = 4
			st["day"] = day
			world.world_flags[key] = st
			_record_romance_event(world, host, partner, 4, day)

func _record_romance_event(world: WorldInstance, host: CharacterInstance, partner: CharacterInstance, stage: int, day: int) -> void:
	var stage_label := "心动"
	var variants: Array = []
	var host_line := ""
	var partner_line := ""
	var ending := ""
	match stage:
		1:
			stage_label = "心动"
			variants = [
				"%s与%s并肩走过%s，风里有种说不清的心绪。" % [host.name, partner.name, world.get_region_name(host.location_id)],
				"%s在%s多看了%s一眼，忽然觉得今天的日光格外柔和。" % [host.name, world.get_region_name(host.location_id), partner.name],
			]
			host_line = "今日的风，好像比往常柔和些。"
			partner_line = "……你也有这种感觉吗？"
			ending = "两人相视一笑，有些东西悄悄变了。"
		2:
			stage_label = "表白·结为恋人"
			variants = [
				"月色落在%s，%s终于把藏在心底的话说了出来。" % [world.get_region_name(host.location_id), host.name],
				"%s深吸一口气，在%s向%s说出了那句酝酿许久的话。" % [host.name, world.get_region_name(host.location_id), partner.name],
			]
			host_line = "我……想与你共度此后的岁岁年年。"
			partner_line = "我等这句话，已经等了很久了。"
			ending = "自此，%s与%s结为恋人。" % [host.name, partner.name]
		3:
			stage_label = "同游·定情"
			variants = [
				"%s与%s携手同游%s，把修行路上的风景一一看遍。" % [host.name, partner.name, world.get_region_name(host.location_id)],
			]
			host_line = "从前只顾赶路，如今才觉得风景值得停下来看。"
			partner_line = "那我便陪你慢慢走。"
			ending = "两人约定，往后余生彼此照应。"
		4:
			stage_label = "结为道侣"
			variants = [
				"%s之巅，%s与%s并肩而立，许下长生之约。" % [world.get_region_name(host.location_id), host.name, partner.name],
			]
			host_line = "大道漫漫，愿与你同修同行。"
			partner_line = "生死相随，永不相负。"
			ending = "自此，两人结为道侣，成为彼此道途上最坚实的依靠。"
	var variant: String = str(variants[absi(hash(host.character_id + "|romance|" + str(stage) + "|" + str(day))) % variants.size()])
	var scene: Dictionary = {
		"title": "情缘 · " + stage_label, "cast": [host.character_id, partner.character_id],
		"names": [host.name, partner.name], "day": day, "place": world.get_region_name(host.location_id),
		"lines": [[-1, variant], [0, host_line], [1, partner_line], [-1, ending]],
		"ends": ["", ""], "index": 0, "image": "encounters/reunion.png",
	}
	event_manager.record_event(world, "romance", [host.character_id, partner.character_id], host.location_id, {
		"stage": stage, "stage_label": stage_label, "partner_id": partner.character_id, "partner_name": partner.name, "scene": scene,
	}, {"_narrative": variant + " " + ending}, null)
