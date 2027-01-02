extends Node
## SystemManager：系统研发与投放绑定。
## 负责系统模板加载、研究院校验、研发耗时（神庭智慧组合 -20%，按配置取整）、
## 词条抽取（数量复用研究院词条槽位）、投放校验与原子绑定。
## 挂在主场景 Main 下，节点名 SystemManager。

signal systems_changed
signal research_started(system: SystemInstance)
signal system_researched(system: SystemInstance)
signal system_deployed(system: SystemInstance, world_id: String, host_id: String)

const SYSTEMS_CONFIG_PATH := "res://data/systems.json"
const GAME_CONFIG_PATH := "res://data/game_config.json"

@onready var game_state: Node = get_node("../GameState")
@onready var building_manager: Node = get_node("../BuildingManager")
@onready var world_manager: Node = get_node("../WorldManager")
@onready var quest_manager: Node = get_node("../QuestManager")
@onready var event_manager: Node = get_node("../EventManager")

var _system_defs: Dictionary = {}     # system_type_id -> Dictionary
var _system_order: Array[String] = []
var _affix_defs: Dictionary = {}      # affix_id -> Dictionary
var _affix_order: Array[String] = []
var _reserved_affixes: Array = []
var _reserved_system_types: Array = []
var _personalities: Array[String] = []
var _systems: Dictionary = {}         # system_id -> SystemInstance
var _system_order_ids: Array[String] = []
var _next_system_seq: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _deploy_cost: int = 5
var _research_rounding: String = "ceil"
var _research_min_ticks: int = 1
var _rng_seed: int = 20261223

func _ready() -> void:
	_load_config()
	reset_state()

func _load_config() -> void:
	var game_cfg: Dictionary = _read_json(GAME_CONFIG_PATH)
	var sys_cfg: Dictionary = game_cfg.get("systems", {}) if typeof(game_cfg.get("systems", {})) == TYPE_DICTIONARY else {}
	var parsed: Dictionary = _read_json(SYSTEMS_CONFIG_PATH)
	var research_cfg: Dictionary = parsed.get("research", {}) if typeof(parsed.get("research", {})) == TYPE_DICTIONARY else {}
	_deploy_cost = int(sys_cfg.get("deploy_cost", parsed.get("deploy_cost", 5)))
	_research_rounding = str(sys_cfg.get("research_rounding", research_cfg.get("rounding", "ceil"))).to_lower()
	_research_min_ticks = maxi(1, int(sys_cfg.get("research_min_ticks", research_cfg.get("min_ticks", 1))))
	_rng_seed = int(sys_cfg.get("rng_seed", 20261223))
	_system_defs.clear()
	_system_order.clear()
	var raw_systems = parsed.get("systems", [])
	if typeof(raw_systems) == TYPE_ARRAY:
		for raw in raw_systems:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var def: Dictionary = raw.duplicate(true)
			var type_id: String = str(def.get("system_type_id", ""))
			if type_id == "" or _system_defs.has(type_id):
				continue
			def["system_type_id"] = type_id
			_system_defs[type_id] = def
			_system_order.append(type_id)
	# 预留系统类型：只做只读展示，不进入可研发列表
	_reserved_system_types.clear()
	var raw_reserved = parsed.get("reserved_system_types", [])
	if typeof(raw_reserved) == TYPE_ARRAY:
		for entry in raw_reserved:
			if typeof(entry) == TYPE_DICTIONARY:
				_reserved_system_types.append(entry.duplicate(true))
	_affix_defs.clear()
	_affix_order.clear()
	var raw_affixes = parsed.get("affixes", [])
	if typeof(raw_affixes) == TYPE_ARRAY:
		for raw in raw_affixes:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var affix_id: String = str(raw.get("id", ""))
			if affix_id == "" or _affix_defs.has(affix_id):
				continue
			_affix_defs[affix_id] = raw.duplicate(true)
			_affix_order.append(affix_id)
	_reserved_affixes.clear()
	var raw_res_affixes = parsed.get("reserved_affixes", [])
	if typeof(raw_res_affixes) == TYPE_ARRAY:
		for entry in raw_res_affixes:
			if typeof(entry) == TYPE_DICTIONARY:
				_reserved_affixes.append(entry.duplicate(true))
	_personalities.clear()
	var raw_pers = parsed.get("personalities", [])
	if typeof(raw_pers) == TYPE_ARRAY:
		for p in raw_pers:
			_personalities.append(str(p))

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

# ---------------------------------------------------------------------------
# 状态重置 / 存档
# ---------------------------------------------------------------------------

func reset_state() -> void:
	_systems.clear()
	_system_order_ids.clear()
	_next_system_seq = 1
	_rng = RandomNumberGenerator.new()
	_rng.seed = _rng_seed

## 正式开局赠送的第一个系统：已研发完成、待投放的签到系统（无词条，基础版）。
## 不会替代研究院研发——研究院仍可研发带词条的完整系统，并解锁更多系统类型。
func grant_starter_system(system_type_id: String = "checkin_system") -> SystemInstance:
	if not _systems.is_empty():
		return null
	var def: Dictionary = get_system_definition(system_type_id)
	if def.is_empty():
		return null
	var system := SystemInstance.new()
	system.system_id = "sys_%04d" % _next_system_seq
	_next_system_seq += 1
	system.system_type_id = system_type_id
	system.affixes = []
	_rng.randomize()
	if not _personalities.is_empty():
		system.personality = _personalities[_rng.randi_range(0, _personalities.size() - 1)]
	system.affix_seed = _rng.randi() & 0x7FFFFFFF
	system.research_slot_count = 0
	system.research_state = SystemInstance.RESEARCH_COMPLETED
	system.deployment_state = SystemInstance.DEPLOYMENT_IDLE
	system.paid_faith = 0
	system.research_total_ticks = 0
	system.research_ticks_remaining = 0
	system.bound_host_id = ""
	system.bound_world_id = ""
	_systems[system.system_id] = system
	_system_order_ids.append(system.system_id)
	systems_changed.emit()
	return system

func create_initial_save_state() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = _rng_seed
	return {
		"systems": [],
		"next_system_seq": 1,
		"rng_state": str(rng.state),
	}

func collect_save_state() -> Dictionary:
	var data: Array = []
	for sid in _system_order_ids:
		data.append((_systems[sid] as SystemInstance).to_dict())
	return {
		"systems": data,
		"next_system_seq": _next_system_seq,
		"rng_state": str(_rng.state),
	}

func restore_state(system_instances: Array, next_seq: int, rng_state: String) -> void:
	_systems.clear()
	_system_order_ids.clear()
	for system in system_instances:
		if system == null or system.system_id == "" or _systems.has(system.system_id):
			continue
		_systems[system.system_id] = system
		_system_order_ids.append(system.system_id)
	_next_system_seq = maxi(1, next_seq)
	if rng_state != "" and rng_state.is_valid_int():
		_rng.state = int(rng_state)
	else:
		_rng.seed = _rng_seed
	systems_changed.emit()

# ---------------------------------------------------------------------------
# 配置查询
# ---------------------------------------------------------------------------

func has_first_bond(world: WorldInstance) -> bool:
	return world != null and bool(world.world_flags.get("first_bond", false))

func get_deploy_cost(world: WorldInstance = null) -> int:
	if has_first_bond(world):
		return 0
	return _deploy_cost

func get_system_definition(system_type_id: String) -> Dictionary:
	return _system_defs.get(system_type_id, {})

func get_system_definitions_in_order() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for type_id in _system_order:
		result.append(_system_defs[type_id])
	return result

func get_system_name(system_type_id: String) -> String:
	var def: Dictionary = get_system_definition(system_type_id)
	return str(def.get("name", system_type_id))

func get_reserved_system_types() -> Array:
	return _reserved_system_types.duplicate(true)

func get_reserved_affixes() -> Array:
	return _reserved_affixes.duplicate(true)

func get_personalities() -> Array[String]:
	return _personalities.duplicate()

func get_affix_definition(affix_id: String) -> Dictionary:
	return _affix_defs.get(affix_id, {})

func get_all_affix_ids() -> Array[String]:
	return _affix_order.duplicate()

func get_affix_name(affix_id: String) -> String:
	return str(get_affix_definition(affix_id).get("name", affix_id))

func get_affix_description(affix_id: String) -> String:
	return str(get_affix_definition(affix_id).get("description", ""))

func get_available_affix_ids(system_type_id: String) -> Array[String]:
	var result: Array[String] = []
	var def: Dictionary = get_system_definition(system_type_id)
	var raw = def.get("available_affixes", [])
	if typeof(raw) == TYPE_ARRAY:
		for a in raw:
			if _affix_defs.has(str(a)):
				result.append(str(a))
	return result

func get_research_cost(system_type_id: String) -> int:
	return int(get_system_definition(system_type_id).get("research_cost", 10))

func get_base_research_ticks(system_type_id: String) -> int:
	return maxi(_research_min_ticks, int(get_system_definition(system_type_id).get("research_duration_ticks", 5)))

## 当前实际研发耗时：基础耗时 × 神庭智慧倍率，按配置取整且不小于最小耗时。
func get_effective_research_ticks(system_type_id: String) -> int:
	var base_ticks: int = get_base_research_ticks(system_type_id)
	var multiplier: float = building_manager.get_research_time_multiplier()
	var raw: float = float(base_ticks) * multiplier
	var rounded: int = 0
	match _research_rounding:
		"floor":
			rounded = int(floor(raw))
		"round":
			rounded = int(round(raw))
		_:
			rounded = int(ceil(raw))
	return maxi(_research_min_ticks, rounded)

# ---------------------------------------------------------------------------
# 系统实例查询
# ---------------------------------------------------------------------------

func get_all_systems() -> Array[SystemInstance]:
	var result: Array[SystemInstance] = []
	for sid in _system_order_ids:
		result.append(_systems[sid])
	return result

func get_system(system_id: String) -> SystemInstance:
	return _systems.get(system_id, null)

func get_deployed_systems() -> Array[SystemInstance]:
	var result: Array[SystemInstance] = []
	for sid in _system_order_ids:
		var system: SystemInstance = _systems[sid]
		if system.is_deployed():
			result.append(system)
	return result

func get_idle_researched_systems() -> Array[SystemInstance]:
	var result: Array[SystemInstance] = []
	for sid in _system_order_ids:
		var system: SystemInstance = _systems[sid]
		if system.is_available_for_deploy():
			result.append(system)
	return result

func has_researched_type(system_type_id: String) -> bool:
	for sid in _system_order_ids:
		var system: SystemInstance = _systems[sid]
		if system.system_type_id == system_type_id and system.is_researched():
			return true
	return false

func has_deployed_system() -> bool:
	for sid in _system_order_ids:
		if (_systems[sid] as SystemInstance).is_deployed():
			return true
	return false

func get_researching_system() -> SystemInstance:
	for sid in _system_order_ids:
		var system: SystemInstance = _systems[sid]
		if system.is_researching():
			return system
	return null

func get_research_progress(system_id: String) -> Dictionary:
	var system: SystemInstance = get_system(system_id)
	if system == null:
		return {"total": 0, "remaining": 0, "percent": 0.0}
	var total: int = maxi(1, system.research_total_ticks)
	return {
		"total": system.research_total_ticks,
		"remaining": system.research_ticks_remaining,
		"percent": clampf(float(total - system.research_ticks_remaining) / float(total), 0.0, 1.0),
	}

## 读取系统某类词条效果值（未拥有时返回 default_value）。
func get_system_effect_value(system: SystemInstance, effect_type: String, default_value: float = 0.0) -> float:
	if system == null:
		return default_value
	var found: bool = false
	var total: float = 0.0
	for raw_id in system.affixes:
		var affix_def: Dictionary = get_affix_definition(str(raw_id))
		var effect = affix_def.get("effect", {})
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("type", "")) == effect_type:
			total += float(effect.get("value", 0.0))
			found = true
	return total if found else default_value

## 读取系统某类词条效果的完整定义（days/value 等）；未拥有返回 {}。
func get_system_effect(system: SystemInstance, effect_type: String) -> Dictionary:
	if system == null:
		return {}
	for raw_id in system.affixes:
		var affix_def: Dictionary = get_affix_definition(str(raw_id))
		var effect = affix_def.get("effect", {})
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("type", "")) == effect_type:
			return effect
	return {}

# ---------------------------------------------------------------------------
# 研发
# ---------------------------------------------------------------------------

func get_research_block_reason(system_type_id: String) -> String:
	var def: Dictionary = get_system_definition(system_type_id)
	if def.is_empty():
		return "未知的系统类型"
	var lab: BuildingInstance = building_manager.get_instance_by_building_id("system_lab")
	if lab == null:
		return "需要先建造系统研究院"
	if building_manager.get_affix_capacity() <= 0:
		return "系统研究院未启用，无法研发"
	if get_researching_system() != null:
		return "已有系统正在研发中，请等待研发完成"
	var cost: int = get_research_cost(system_type_id)
	if game_state.faith < cost:
		return "信仰不足（需要 %d，当前 %d）" % [cost, game_state.faith]
	return ""

func can_start_research(system_type_id: String) -> bool:
	return get_research_block_reason(system_type_id) == ""

## 开始研发：扣除信仰，创建研发中的系统实例。失败不扣费。
func start_research(system_type_id: String) -> bool:
	if not can_start_research(system_type_id):
		return false
	var cost: int = get_research_cost(system_type_id)
	if not game_state.spend_faith(cost):
		return false
	var system := SystemInstance.new()
	system.system_id = "sys_%04d" % _next_system_seq
	_next_system_seq += 1
	system.system_type_id = system_type_id
	system.affixes = []
	if not _personalities.is_empty():
		system.personality = _personalities[_rng.randi_range(0, _personalities.size() - 1)]
	system.affix_seed = _rng.randi() & 0x7FFFFFFF
	# 词条槽位在研发开始时快照；研发中途升级研究院不影响本次结果
	system.research_slot_count = building_manager.get_affix_capacity()
	system.paid_faith = cost
	system.research_state = SystemInstance.RESEARCH_RESEARCHING
	system.deployment_state = SystemInstance.DEPLOYMENT_IDLE
	system.research_total_ticks = get_effective_research_ticks(system_type_id)
	system.research_ticks_remaining = system.research_total_ticks
	system.bound_host_id = ""
	system.bound_world_id = ""
	_systems[system.system_id] = system
	_system_order_ids.append(system.system_id)
	research_started.emit(system)
	systems_changed.emit()
	return true

## 主世界 tick 驱动研发进度（由 TickManager.tick 信号调用一次）。
func on_main_tick() -> void:
	var changed: bool = false
	for sid in _system_order_ids.duplicate():
		var system: SystemInstance = _systems.get(sid, null)
		if system == null or not system.is_researching():
			continue
		system.research_ticks_remaining = maxi(0, system.research_ticks_remaining - 1)
		changed = true
		if system.research_ticks_remaining <= 0:
			_complete_research(system)
	if changed:
		systems_changed.emit()

func _complete_research(system: SystemInstance) -> void:
	system.research_state = SystemInstance.RESEARCH_COMPLETED
	system.research_ticks_remaining = 0
	system.affixes = _roll_affixes(system)
	var def: Dictionary = get_system_definition(system.system_type_id)
	var template: WorldDefinition = world_manager.get_default_definition()
	event_manager.record_main_event("system_researched", [], {
		"system_id": system.system_id,
		"system_type_id": system.system_type_id,
		"affixes": system.affixes.duplicate(),
	}, {
		"system_name": str(def.get("name", system.system_type_id)),
		"affix_count": system.affixes.size(),
	}, template)
	system_researched.emit(system)

## 按研究院当前词条槽位数量与系统可用词条池，确定性抽取不重复词条。
func _roll_affixes(system: SystemInstance) -> Array:
	var available: Array[String] = get_available_affix_ids(system.system_type_id)
	var snapshot_slots: int = system.research_slot_count if system.research_slot_count >= 0 else building_manager.get_affix_capacity()
	var slot_count: int = clampi(snapshot_slots, 0, available.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = maxi(1, system.affix_seed)
	var pool: Array[String] = available.duplicate()
	var chosen: Array = []
	while chosen.size() < slot_count and not pool.is_empty():
		var index: int = rng.randi_range(0, pool.size() - 1)
		chosen.append(pool[index])
		pool.remove_at(index)
	return chosen

# ---------------------------------------------------------------------------
# 投放与绑定
# ---------------------------------------------------------------------------

const LOST_NOTICE := "宿主已故，系统失联。请将空闲系统投放到其他世界，若无空闲系统可前往研究院研发。"

func world_deploy_notice(world: WorldInstance, active_notice: String) -> String:
	var host := world.focus_host()
	if host != null and not host.alive:
		return LOST_NOTICE
	return active_notice if host != null or not world.deployed_system_ids.is_empty() else ""


func get_deploy_block_reason(system_id: String, world_id: String, host_id: String) -> String:
	var system: SystemInstance = get_system(system_id)
	if system == null:
		return "系统不存在"
	var world: WorldInstance = world_manager.get_world(world_id)
	if world == null:
		return "目标世界不存在"
	if not world.is_connected_world():
		return "目标世界尚未建立正式连接"
	if building_manager.get_world_capacity() <= 0:
		var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
		if gate == null:
			return "需要先建造诸天投射门"
		return "诸天投射门未启用，无法投放系统"
	if not system.is_researched():
		return "系统尚未研发完成"
	if system.is_lost_contact():
		return LOST_NOTICE
	if system.is_bound() or system.bound_host_id != "":
		return "该系统已绑定宿主，不能重复投放"
	if not system.is_available_for_deploy():
		return "系统当前不可投放"
	var host: CharacterInstance = world.get_character(host_id)
	if host == null:
		return "宿主不属于目标世界"
	if not host.alive:
		return "宿主已死亡，无法绑定系统"
	if host.system_id != "":
		return "该宿主已经绑定其他系统"
	var notice := world_deploy_notice(world, "该世界已经投放系统；需当前宿主飞升后方可重新投放")
	if notice != "":
		return notice
	var cost: int = get_deploy_cost(world)
	if game_state.faith < cost:
		return "信仰不足（需要 %d，当前 %d）" % [cost, game_state.faith]
	return ""

func can_deploy_system(system_id: String, world_id: String, host_id: String) -> bool:
	return get_deploy_block_reason(system_id, world_id, host_id) == ""

## 投放系统：校验全部通过后一次性扣费并完成绑定；任一校验失败不扣费、不产生半绑定。
func deploy_system(system_id: String, world_id: String, host_id: String) -> bool:
	if not can_deploy_system(system_id, world_id, host_id):
		return false
	var system: SystemInstance = get_system(system_id)
	var world: WorldInstance = world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id)
	if system == null or world == null or host == null:
		return false
	var cost: int = get_deploy_cost(world)
	if not game_state.spend_faith(cost):
		return false
	# 原子绑定（后续步骤不依赖外部校验，不会失败）
	system.bound_host_id = host_id
	system.bound_world_id = world_id
	system.deployment_state = SystemInstance.DEPLOYMENT_DEPLOYED
	host.system_id = system_id
	host.system_bind_day = int(world.world_time)
	world.world_flags.erase("first_bond")
	world.world_flags["focus_host"] = host_id
	host.visited_regions = [host.location_id]
	if not world.deployed_system_ids.has(system_id):
		world.deployed_system_ids.append(system_id)
	var def: Dictionary = get_system_definition(system.system_type_id)
	var template: WorldDefinition = world_manager.get_world_definition(world)
	event_manager.record_event(world, "system_bound", [host_id], host.location_id, {
		"system_id": system_id,
		"system_type_id": system.system_type_id,
		"deployment_state": "deployed",
	}, {
		"host_name": host.name,
		"system_name": str(def.get("name", system.system_type_id)),
	}, template)
	quest_manager.create_host_quests(world, host, system)
	CompetitionManager.on_system_deployed(world, host, system)
	system_deployed.emit(system, world_id, host_id)
	systems_changed.emit()
	return true

func recycle_value(system: SystemInstance) -> int:
	if system == null or not system.is_available_for_deploy() or system.is_competitor or system.research_total_ticks <= 0:
		return 0
	var paid := system.paid_faith if system.paid_faith >= 0 else get_research_cost(system.system_type_id)
	return floori(paid / 2.0)

func recycle_system(id: String) -> int:
	var refund := recycle_value(get_system(id))
	if refund <= 0:
		return 0
	_system_order_ids.erase(id)
	_systems.erase(id)
	game_state.add_faith(refund)
	systems_changed.emit()
	return refund

func host_pool(world: WorldInstance) -> Array[String]:
	var ids: Array[String] = []
	if world == null:
		return ids
	var order := world.candidate_host_ids.duplicate()
	for c in world.characters:
		if c.realm == 0 and c.age >= 16 and c.age <= 45 and not order.has(c.character_id):
			order.append(c.character_id)
	for raw in order:
		var c := world.get_character(str(raw))
		if c != null and c.alive and c.system_id == "" and not c.is_competitor and not c.ascended and not c.in_battle and not c.demon_fallen:
			ids.append(c.character_id)
		if ids.size() == 3:
			break
	return ids

func draw_host(world: WorldInstance, system_id: String) -> String:
	var ids := host_pool(world)
	if ids.is_empty():
		return ""
	# 同一世界与系统只有一次抽签结果，反复开关界面不能重抽。
	return ids[absi(hash(str(world.seed) + "|" + system_id)) % ids.size()]
