extends Node
## WorldManager：世界模板加载、探索发现（候选世界）、正式连接世界、容量校验。
## 挂在主场景 Main 下，节点名 WorldManager。

signal worlds_changed
signal world_candidate_created(world: WorldInstance)
signal world_candidate_abandoned(world_id: String)
signal world_connected(world: WorldInstance)

const WORLDS_CONFIG_PATH := "res://data/worlds.json"
const GAME_CONFIG_PATH := "res://data/game_config.json"

@onready var game_state: Node = get_node("../GameState")
@onready var building_manager: Node = get_node("../BuildingManager")
@onready var event_manager: Node = get_node("../EventManager")

var _definitions: Dictionary = {}        # template_id -> WorldDefinition
var _definition_order: Array[String] = []
var _runtime_definition_cache: Dictionary = {}  # template_id|path_id -> WorldDefinition
var _candidate_worlds: Dictionary = {}   # world_id -> WorldInstance
var _connected_worlds: Dictionary = {}   # world_id -> WorldInstance
var _archived_worlds: Dictionary = {}    # world_id -> WorldInstance（崩溃归档，保留最终存档与救援接口）
var _next_world_seq: int = 1
var _discovered_world_count: int = 0
var _exploration_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _explore_cfg: Dictionary = {}
var _system_cfg: Dictionary = {}
var _economy_cfg: Dictionary = {}
# MVP 0.6 开发/测试强制世界状态：-1 按配置概率；0 强制普通世界；1 强制竞争世界
var debug_force_competition: int = -1
# MVP 0.7 测试强制污染：-1 按配置概率；0 不污染；1 强制污染
var debug_force_corruption: int = -1
var _last_world_was_competition: bool = false
var _world_competition_history: Array = []
# 诸天镜候选轮次：3 个候选固定保存，关闭界面/重载不刷新，选一或放弃整轮后结束
var _candidate_round: Dictionary = {}
var _connection_history: Array = []

func _ready() -> void:
	_load_config()
	_load_definitions()
	reset_state()

func _load_config() -> void:
	var parsed: Dictionary = _read_json(GAME_CONFIG_PATH)
	_explore_cfg = parsed.get("exploration", {}) if typeof(parsed.get("exploration", {})) == TYPE_DICTIONARY else {}
	_system_cfg = parsed.get("systems", {}) if typeof(parsed.get("systems", {})) == TYPE_DICTIONARY else {}
	_economy_cfg = parsed.get("economy", {}) if typeof(parsed.get("economy", {})) == TYPE_DICTIONARY else {}

func _load_definitions() -> void:
	_definitions.clear()
	_definition_order.clear()
	_runtime_definition_cache.clear()
	var parsed: Dictionary = _read_json(WORLDS_CONFIG_PATH)
	var templates = parsed.get("templates", [])
	if typeof(templates) != TYPE_ARRAY:
		push_error("[WorldManager] 世界模板配置缺失或格式错误：%s" % WORLDS_CONFIG_PATH)
		return
	for raw in templates:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var def := WorldDefinition.from_dict(raw)
		if def.template_id == "" or _definitions.has(def.template_id):
			continue
		_definitions[def.template_id] = def
		_definition_order.append(def.template_id)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

# ---------------------------------------------------------------------------
# 状态重置 / 存档
# ---------------------------------------------------------------------------

func reset_state() -> void:
	_candidate_worlds.clear()
	_connected_worlds.clear()
	_archived_worlds.clear()
	_next_world_seq = 1
	_discovered_world_count = 0
	_last_world_was_competition = false
	_world_competition_history.clear()
	_candidate_round = {}
	_connection_history.clear()
	debug_force_competition = -1
	debug_force_corruption = -1
	var seed_value: int = int(_explore_cfg.get("rng_seed", 20261222))
	_exploration_rng = RandomNumberGenerator.new()
	_exploration_rng.seed = seed_value

## 迁移旧存档时的空世界状态（不修改当前状态）。
func create_initial_save_state() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_explore_cfg.get("rng_seed", 20261222))
	return {
		"candidates": [],
		"connected": [],
		"archived": [],
		"candidate_round": {},
		"connection_history": [],
		"next_world_seq": 1,
		"exploration_rng_state": str(rng.state),
		"discovered_world_count": 0,
	}

func collect_save_state() -> Dictionary:
	var candidates_data: Array = []
	for world in _candidate_worlds.values():
		candidates_data.append(world.to_dict())
	var connected_data: Array = []
	for world in _connected_worlds.values():
		connected_data.append(world.to_dict())
	var archived_data: Array = []
	for world in _archived_worlds.values():
		archived_data.append(world.to_dict())
	return {
		"candidates": candidates_data,
		"connected": connected_data,
		"archived": archived_data,
		"candidate_round": _candidate_round.duplicate(true),
		"connection_history": _connection_history.duplicate(true),
		"next_world_seq": _next_world_seq,
		"exploration_rng_state": str(_exploration_rng.state),
		"discovered_world_count": _discovered_world_count,
	}

func restore_state(candidate_worlds: Array, connected_worlds: Array, next_world_seq: int, rng_state: String, discovered_count: int, archived_worlds: Array = [], candidate_round: Dictionary = {}, connection_history: Array = []) -> void:
	_candidate_worlds.clear()
	_connected_worlds.clear()
	_archived_worlds.clear()
	for world in candidate_worlds:
		_candidate_worlds[world.world_id] = world
		world.connection_state = WorldInstance.CONNECTION_CANDIDATE
		_initialize_world_runtime(world)
	for world in connected_worlds:
		_connected_worlds[world.world_id] = world
		world.connection_state = WorldInstance.CONNECTION_CONNECTED
		_initialize_world_runtime(world)
	for world in archived_worlds:
		_archived_worlds[world.world_id] = world
		if world.connection_state != "archived":
			world.connection_state = "archived"
		_initialize_world_runtime(world)
	_next_world_seq = maxi(1, next_world_seq)
	_discovered_world_count = maxi(0, discovered_count)
	if rng_state != "" and rng_state.is_valid_int():
		_exploration_rng.state = int(rng_state)
	else:
		_exploration_rng.seed = int(_explore_cfg.get("rng_seed", 20261222))
	if typeof(candidate_round) == TYPE_DICTIONARY and not candidate_round.is_empty():
		_candidate_round = candidate_round.duplicate(true)
	else:
		_candidate_round = {}
	# 旧存档没有候选轮次字段：若已有候选世界则补一个单候选轮次（不刷新候选）
	if _candidate_round.is_empty() and not _candidate_worlds.is_empty():
		var ids: Array = []
		for wid in _candidate_worlds.keys():
			ids.append(str(wid))
		_candidate_round = {"active": true, "world_ids": ids, "round_id": "legacy_round", "cost": 0, "has_mirror": false, "star_cap": 1}
	_connection_history = connection_history.duplicate(true) if typeof(connection_history) == TYPE_ARRAY else []
	worlds_changed.emit()

## 正式开局赠送的第一个世界：1 星普通世界，直接处于已连接状态（不占后续探索候选轮次）。
## 玩家仍可照常通过观测台探索、连接更多世界；初始世界让玩家开局即可进入世界观察与投放系统。
func grant_starter_world() -> WorldInstance:
	if not _connected_worlds.is_empty():
		return get_connected_worlds()[0]
	if not _candidate_worlds.is_empty():
		return null
	var templates: Array = get_all_definitions()
	if templates.is_empty():
		return null
	_exploration_rng.randomize()
	var template: WorldDefinition = templates[_exploration_rng.randi_range(0, templates.size() - 1)]
	var world_id: String = "world_%04d" % _next_world_seq
	var seed_value: int = _exploration_rng.randi_range(1, 2147483646)
	var world: WorldInstance = WorldGenerator.generate(template, seed_value, world_id, 1, {"competition": false, "corruption": false, "corruption_roll": true})
	world.connection_state = WorldInstance.CONNECTION_CONNECTED
	world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	world.world_flags["starter_world"] = true
	world.world_flags["first_bond"] = true
	_initialize_world_runtime(world)
	_connected_worlds[world_id] = world
	_next_world_seq += 1
	_discovered_world_count = maxi(1, _discovered_world_count)
	var already_history: bool = false
	for entry in _connection_history:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("world_id", "")) == world_id:
			already_history = true
			break
	if not already_history:
		_connection_history.append({
			"world_id": world_id, "world_name": world.name, "template_id": world.template_id,
			"stars": world.stars, "world_day": 0, "connected_at": Time.get_datetime_string_from_system(),
			"starter": true,
		})
	if event_manager != null:
		event_manager.record_event(world, "world_discovered", [], "", {"stars": world.stars, "competition": false, "starter": true}, {"world_name": world.name, "stars": world.stars}, template)
	worlds_changed.emit()
	return world

# ---------------------------------------------------------------------------
# 模板定义查询
# ---------------------------------------------------------------------------

## 为新生成/读档世界补齐 0.5 运行时默认数据（不重建世界、不替换人物身份、不丢弃旧关系）。
func _initialize_world_runtime(world: WorldInstance) -> void:
	if world == null:
		return
	if world.star_config_id == "":
		world.star_config_id = StarConfig.id_for(world.stars)
	if typeof(world.world_flags) != TYPE_DICTIONARY:
		world.world_flags = {}
	if world.cultivation_path_id == "" or StarConfig.get_cultivation_system(world.cultivation_path_id).is_empty():
		world.cultivation_path_id = str(world.world_flags.get("cultivation_path_id", StarConfig.get_default_cultivation_system_id()))
		if StarConfig.get_cultivation_system(world.cultivation_path_id).is_empty():
			world.cultivation_path_id = StarConfig.get_default_cultivation_system_id()
	var path_def: Dictionary = world.get_cultivation_system()
	world.world_flags["cultivation_path_id"] = world.get_cultivation_path_id()
	world.world_flags["cultivation_system_name"] = str(path_def.get("name", "灵脉修真"))
	world.world_flags["cultivation_system_description"] = str(path_def.get("description", ""))
	if world.is_competition_world():
		world.world_flags["system_competition"] = true
	world.rebuild_indices()
	for c in world.characters:
		if c is CharacterInstance:
			c.ensure_extended_defaults(world.world_time)
			c.birth_was_unset = false
	# 旧存档迁移：只规范化污染状态，不强制污染普通世界、不重建世界、不改人物 ID/系统绑定/关系
	CorruptionManager.ensure_state(world)
	IntelManager.ensure_world_intel(world)
	if ArtifactManager.owns("heavenly_eye"):
		IntelManager.refresh_world_intel(world, game_state, "圣天眼同步")
	RelationshipManager.initialize_world_relations(world)
	FactionManager.initialize_world_factions(world)
	if world.is_competition_world():
		CompetitionManager.ensure_competition_state(world)

func get_definition(template_id: String) -> WorldDefinition:
	return _definitions.get(template_id, null)

func get_all_definitions() -> Array[WorldDefinition]:
	var result: Array[WorldDefinition] = []
	for tid in _definition_order:
		result.append(_definitions[tid])
	return result

func get_default_definition() -> WorldDefinition:
	if _definition_order.is_empty():
		return null
	return _definitions[_definition_order[0]]

func get_world_definition(world: WorldInstance) -> WorldDefinition:
	if world == null:
		return null
	var base: WorldDefinition = get_definition(world.template_id)
	if base == null:
		return null
	var path_id: String = world.get_cultivation_path_id()
	var key: String = "%s|%s" % [world.template_id, path_id]
	if not _runtime_definition_cache.has(key):
		_runtime_definition_cache[key] = base.with_cultivation_path(path_id)
	return _runtime_definition_cache[key]

# ---------------------------------------------------------------------------
# 探索
# ---------------------------------------------------------------------------

## 当前可探索的世界星级上限（由诸天观测台决定；未建造或停用时为 0）。
func get_max_explorable_star() -> int:
	return building_manager.get_max_world_star()

func get_observatory_block_reason() -> String:
	var obs: BuildingInstance = building_manager.get_instance_by_building_id("observatory")
	if obs == null:
		return "需要先建造诸天观测台"
	if building_manager.get_max_world_star() <= 0:
		return "诸天观测台未启用，无法探索"
	return ""

## 当前探索费用（基础费用 - 已激活组合减免）。
func get_exploration_cost() -> int:
	var base_cost: int = int(_explore_cfg.get("base_cost", 10))
	var reduction: int = get_exploration_discount()
	return maxi(0, base_cost - reduction)

## 当前组合带来的探索费用减免。
func get_exploration_discount() -> int:
	var combo_id: String = str(_explore_cfg.get("discount_combo_id", "stargate_resonance"))
	if not building_manager.has_combo(combo_id):
		return 0
	var effect_type: String = str(_explore_cfg.get("discount_effect_type", "exploration_cost_reduction"))
	return int(building_manager.get_active_effect_value(effect_type))

func get_exploration_base_cost() -> int:
	return int(_explore_cfg.get("base_cost", 10))

## 探索校验失败原因；可探索时返回 ""。
func get_exploration_block_reason() -> String:
	var obs_reason: String = get_observatory_block_reason()
	if obs_reason != "":
		return obs_reason
	if not _candidate_worlds.is_empty() or bool(_candidate_round.get("active", false)):
		return "已有候选世界，请先接受或放弃整轮候选"
	if _resolve_explorable_star() <= 0:
		return "当前观测台等级不足以探索任何世界"
	var cost: int = get_exploration_cost()
	if game_state.faith < cost:
		return "信仰不足（需要 %d，当前 %d）" % [cost, game_state.faith]
	if _pick_template(_resolve_explorable_star()) == null:
		return "没有符合当前星级的世界模板"
	return ""

func can_explore() -> bool:
	return get_exploration_block_reason() == ""

## 本轮一次探索产生的候选数量：拥有诸天镜为 3，否则按配置（默认 1）。
func get_exploration_candidate_count() -> int:
	if ArtifactManager.owns("heavenly_mirror"):
		return 3
	return maxi(1, int(_explore_cfg.get("candidates_per_exploration", 1)))

func _supported_stars_for(max_star: int) -> Array:
	var cfg_supported: Array = _explore_cfg.get("supported_stars", [1, 2, 3, 4, 5])
	var cfg_ints: Array = []
	for raw_c in cfg_supported:
		cfg_ints.append(int(float(raw_c)))
	var out: Array = []
	for raw in StarConfig.get_supported_stars():
		var sv: int = int(raw)
		if sv <= max_star and (cfg_ints.has(sv) or cfg_ints.is_empty()):
			out.append(sv)
	out.sort()
	return out

## 探索世界：成功扣除一次信仰并生成候选世界（拥有诸天镜时一次生成 3 个，作为固定候选轮次保存）；失败不扣费。
func explore_world() -> Dictionary:
	var reason: String = get_exploration_block_reason()
	if reason != "":
		return {"ok": false, "reason": reason, "world": null, "worlds": [], "cost": 0}
	var cost: int = get_exploration_cost()
	if not game_state.spend_faith(cost):
		return {"ok": false, "reason": "信仰不足", "world": null, "worlds": [], "cost": 0}
	var stars_cap: int = _resolve_explorable_star()
	var max_star: int = get_max_explorable_star()
	var mirror: bool = ArtifactManager.owns("heavenly_mirror")
	var candidate_count: int = get_exploration_candidate_count()
	var templates: Array = get_all_definitions()
	# 随机选择首个模板，避免和最近连接的世界重复；诸天镜 3 候选来自不同模板
	var order: Array = []
	if not templates.is_empty():
		var start_idx: int = _exploration_rng.randi_range(0, templates.size() - 1) if _discovered_world_count > 0 else 0
		var recent := get_connected_worlds()
		if templates.size() > 1 and not recent.is_empty() and templates[start_idx].template_id == recent.back().template_id:
			start_idx = (start_idx + _exploration_rng.randi_range(1, templates.size() - 1)) % templates.size()
		for i in range(templates.size()):
			order.append((start_idx + i) % templates.size())
	var supported: Array = _supported_stars_for(max_star)
	var generated_worlds: Array = []
	var generated_ids: Array = []
	var generated_flags: Array = []
	for i in range(candidate_count):
		var world_id: String = "world_%04d" % _next_world_seq
		_next_world_seq += 1
		var seed_value: int = int(_exploration_rng.randi()) & 0x7FFFFFFF
		if seed_value == 0:
			seed_value = 1
		var template: WorldDefinition = null
		if not order.is_empty():
			var def_index: int = int(order[i % order.size()])
			if def_index >= 0 and def_index < templates.size():
				template = templates[def_index]
		if template == null:
			template = _pick_template(stars_cap)
		var stars_i: int = stars_cap
		if mirror and supported.size() > 0:
			stars_i = int(supported[_exploration_rng.randi_range(0, supported.size() - 1)])
			if i == 0:
				stars_i = stars_cap
		var is_comp: bool = false
		if debug_force_competition == 1:
			is_comp = true
		elif debug_force_competition == 0:
			is_comp = false
		else:
			is_comp = WorldGenerator.roll_competition_world(_exploration_rng)
		# 污染独立判定（与竞争不互斥），正常概率 20%
		var is_corr: bool = false
		if debug_force_corruption == 1:
			is_corr = true
		elif debug_force_corruption == 0:
			is_corr = false
		else:
			is_corr = WorldGenerator.roll_corruption_world(_exploration_rng)
		var world: WorldInstance = WorldGenerator.generate(template, seed_value, world_id, stars_i, {"competition": is_comp, "corruption": is_corr, "corruption_roll": true})
		_last_world_was_competition = is_comp
		_world_competition_history.append(is_comp)
		world.connection_state = WorldInstance.CONNECTION_CANDIDATE
		world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
		_initialize_world_runtime(world)
		event_manager.record_event(world, "world_discovered", [], "", {"stars": stars_i, "competition": is_comp}, {"world_name": world.name, "stars": stars_i}, template)
		_candidate_worlds[world_id] = world
		_discovered_world_count += 1
		generated_worlds.append(world)
		generated_ids.append(world_id)
		generated_flags.append({"competition": is_comp, "corruption": is_corr})
		world_candidate_created.emit(world)
	_candidate_round = {
		"active": true, "world_ids": generated_ids, "round_id": "round_" + str(generated_ids[0]) if not generated_ids.is_empty() else "",
		"created_seq": _next_world_seq, "cost": cost, "has_mirror": mirror, "star_cap": max_star,
		"candidate_count": candidate_count, "flags": generated_flags.duplicate(true),
	}
	worlds_changed.emit()
	return {"ok": true, "reason": "", "world": generated_worlds[0] if not generated_worlds.is_empty() else null, "worlds": generated_worlds, "cost": cost, "candidate_count": candidate_count, "round": _candidate_round.duplicate(true)}

## 选择不超过观测台上限的最高可用星级。
func _resolve_explorable_star() -> int:
	var max_star: int = mini(5, get_max_explorable_star())
	if max_star <= 0:
		return 0
	var supported_stars: Array = _supported_stars_for(max_star)
	var best: int = 0
	for sv in supported_stars:
		if int(sv) <= max_star and int(sv) > best:
			best = int(sv)
	return best

## 世界模板与星级独立：所有 1-5 星模板均可使用（rng 非空时随机选择，空时返回首个用于校验）。
func _pick_template(stars: int, rng: RandomNumberGenerator = null) -> WorldDefinition:
	var defs: Array = get_all_definitions()
	if defs.is_empty():
		return null
	if rng == null:
		return defs[0]
	return defs[rng.randi_range(0, defs.size() - 1)]

func get_candidate_round() -> Dictionary:
	return _candidate_round.duplicate(true)

func is_candidate_round_active() -> bool:
	return bool(_candidate_round.get("active", false))

# ---------------------------------------------------------------------------
# 候选世界 / 已连接世界
# ---------------------------------------------------------------------------

func get_candidate_worlds() -> Array[WorldInstance]:
	var result: Array[WorldInstance] = []
	for world in _candidate_worlds.values():
		result.append(world)
	return result

func get_candidate_world() -> WorldInstance:
	for world in _candidate_worlds.values():
		return world
	return null

func get_candidate_count() -> int:
	return _candidate_worlds.size()

func get_connected_worlds() -> Array[WorldInstance]:
	var result: Array[WorldInstance] = []
	for world in _connected_worlds.values():
		result.append(world)
	return result

func get_connected_world(world_id: String) -> WorldInstance:
	return _connected_worlds.get(world_id, null)

func get_connected_count() -> int:
	return _connected_worlds.size()

func get_world(world_id: String) -> WorldInstance:
	if _candidate_worlds.has(world_id):
		return _candidate_worlds[world_id]
	if _connected_worlds.has(world_id):
		return _connected_worlds[world_id]
	if _archived_worlds.has(world_id):
		return _archived_worlds[world_id]
	return null

func get_archived_worlds() -> Array[WorldInstance]:
	var result: Array[WorldInstance] = []
	for world in _archived_worlds.values():
		result.append(world)
	return result

func get_archived_world(world_id: String) -> WorldInstance:
	return _archived_worlds.get(world_id, null)

func get_discovered_world_count() -> int:
	return _discovered_world_count

## 历史成功连接过的不同世界 ID 列表（用于诸天镜解锁条件；世界崩溃归档后仍保留历史）。
func get_distinct_connected_world_ids() -> Array:
	var ids: Array = []
	for entry in _connection_history:
		if typeof(entry) == TYPE_DICTIONARY:
			var wid: String = str(entry.get("world_id", ""))
			if wid != "" and not ids.has(wid):
				ids.append(wid)
	for wid2 in _connected_worlds.keys():
		if not ids.has(str(wid2)):
			ids.append(str(wid2))
	return ids

func get_distinct_connected_world_count() -> int:
	return get_distinct_connected_world_ids().size()

func get_connection_history() -> Array:
	return _connection_history.duplicate(true)

## 归档崩溃/结局世界：移出已连接列表（释放投射门名额），保留最终存档。
func archive_world(world_id: String, reason: String = "collapsed", detail: String = "") -> bool:
	var world: WorldInstance = null
	if _connected_worlds.has(world_id):
		world = _connected_worlds[world_id]
		_connected_worlds.erase(world_id)
	elif _candidate_worlds.has(world_id):
		world = _candidate_worlds[world_id]
		_candidate_worlds.erase(world_id)
		_remove_from_round(world_id)
	elif _archived_worlds.has(world_id):
		return true
	else:
		return false
	if world == null:
		return false
	world.connection_state = "archived"
	world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	if typeof(world.world_flags) != TYPE_DICTIONARY:
		world.world_flags = {}
	world.world_flags["world_state"] = WorldInstance.WORLD_STATE_COLLAPSED
	world.world_flags["archive_reason"] = reason
	_archived_worlds[world_id] = world
	worlds_changed.emit()
	return true

func _remove_from_round(world_id: String) -> void:
	if not typeof(_candidate_round) == TYPE_DICTIONARY or not bool(_candidate_round.get("active", false)):
		return
	var ids: Array = _candidate_round.get("world_ids", [])
	ids.erase(world_id)
	_candidate_round["world_ids"] = ids
	if ids.is_empty():
		_candidate_round = {}

# ---------------------------------------------------------------------------
# 世界连接
# ---------------------------------------------------------------------------

## 世界连接校验失败原因；可连接时返回 ""。
func get_connect_block_reason(world_id: String) -> String:
	var world: WorldInstance = get_world(world_id)
	if world == null:
		return "世界不存在"
	if world.is_connected_world():
		return "该世界已经连接，不能重复连接同一世界"
	if not world.is_playable():
		return "该世界当前状态不支持连接"
	var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
	if gate == null:
		return "需要先建造诸天投射门"
	var capacity: int = building_manager.get_world_capacity()
	if capacity <= 0:
		return "诸天投射门未启用，无法建立连接"
	if get_connected_count() >= capacity:
		return "连接名额已满（容量 %d，请升级诸天投射门）" % capacity
	return ""

func can_connect(world_id: String) -> bool:
	return get_connect_block_reason(world_id) == ""

## 建立正式连接：候选 -> 已连接，占用一个投射门名额；若处于多候选轮次，其余候选关闭。
func connect_world(world_id: String) -> bool:
	if not can_connect(world_id):
		return false
	var world: WorldInstance = get_world(world_id)
	if world == null:
		return false
	if not _candidate_worlds.has(world_id):
		return false
	# 记录并关闭本轮其它候选（诸天镜 3 选 1）
	var others: Array = []
	for cid in _candidate_worlds.keys():
		if str(cid) != world_id:
			others.append(str(cid))
	_candidate_worlds.erase(world_id)
	_candidate_round = {}
	for oid in others:
		_candidate_worlds.erase(oid)
		world_candidate_abandoned.emit(oid)
	world.connection_state = WorldInstance.CONNECTION_CONNECTED
	world.interaction_mode = WorldInstance.INTERACTION_OBSERVING
	world.world_time = 0
	_connected_worlds[world_id] = world
	var already_history: bool = false
	for entry in _connection_history:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("world_id", "")) == world_id:
			already_history = true
			break
	if not already_history:
		_connection_history.append({
			"world_id": world_id, "world_name": world.name, "template_id": world.template_id,
			"stars": world.stars, "world_day": int(world.world_time), "connected_at": Time.get_datetime_string_from_system(),
		})
	var template: WorldDefinition = get_world_definition(world)
	event_manager.record_event(world, "world_connected", [], "", {"connection_state": "connected"}, {"world_name": world.name}, template)
	# 诸天镜解锁条件：成功连接 2 个不同世界后刷新所有世界深层情报（若已拥有圣天眼）
	if ArtifactManager.owns("heavenly_eye"):
		IntelManager.refresh_all_worlds(self, game_state, "新世界连接")
	world_connected.emit(world)
	worlds_changed.emit()
	return true

## 接受候选世界（即建立正式连接；需要投射门容量）。
func accept_candidate(world_id: String) -> bool:
	return connect_world(world_id)

## 放弃候选世界：诸天镜多候选轮次中放弃任一候选即关闭整轮；单候选则移除该候选。
func abandon_candidate(world_id: String) -> bool:
	if not _candidate_worlds.has(world_id):
		return false
	var round_active: bool = bool(_candidate_round.get("active", false))
	var round_ids: Array = _candidate_round.get("world_ids", []) if typeof(_candidate_round.get("world_ids", [])) == TYPE_ARRAY else []
	if round_active and round_ids.size() > 1:
		return abandon_candidate_round()
	_candidate_worlds.erase(world_id)
	_candidate_round = {}
	world_candidate_abandoned.emit(world_id)
	worlds_changed.emit()
	return true

## 放弃整轮候选（关闭全部候选，下一轮才可重新探索）。
func abandon_candidate_round() -> bool:
	if _candidate_worlds.is_empty() and not bool(_candidate_round.get("active", false)):
		return false
	var ids: Array = _candidate_worlds.keys().duplicate()
	_candidate_worlds.clear()
	_candidate_round = {}
	for wid in ids:
		world_candidate_abandoned.emit(str(wid))
	worlds_changed.emit()
	return true
