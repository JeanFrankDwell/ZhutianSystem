extends Node
## 建筑管理模块：加载建筑定义与邻接组合规则，管理建筑实例的创建 / 升级 / 移动 / 查询，
## 并负责邻接组合（星门共鸣 / 神庭智慧 / 神火供奉）的计算与加成查询接口。
## 所有建造与升级操作都经过本模块统一校验，失败时不扣除任何资源。
## 挂在主场景 Main 下，节点名 BuildingManager。

# 新建筑创建完成时发出，参数为实例 ID
signal building_created(instance_id: String)
# 建筑升级完成时发出，参数为实例 ID
signal building_upgraded(instance_id: String)
# 任意建筑状态变化（建造 / 升级 / 移动 / 启用停用 / 整批替换）时发出
signal building_changed
# 生效中的组合列表变化时发出，参数为生效组合 ID 数组（按配置顺序）
signal combos_changed(active_combo_ids: Array)

# 表示“由系统自动寻找空位”/“没有可用位置”的哨兵值
const NO_POSITION := Vector2i(-1, -1)

const DEFAULT_DEFINITIONS_PATH := "res://data/buildings.json"
const DEFAULT_COMBOS_PATH := "res://data/building_combos.json"
const DEFAULT_GAME_CONFIG_PATH := "res://data/game_config.json"

@export var definitions_path: String = DEFAULT_DEFINITIONS_PATH
@export var combos_path: String = DEFAULT_COMBOS_PATH
@export var game_config_path: String = DEFAULT_GAME_CONFIG_PATH

# 逻辑网格尺寸（来自 game_config.json，可扩展到 16x16 / 20x20）
var map_size: Vector2i = Vector2i(12, 12)

var _definitions: Dictionary = {}         # building_id -> BuildingDefinition
var _definition_order: Array[String] = [] # 保持配置顺序，供 UI 使用
var _combos: Array[Dictionary] = []       # 组合规则（配置顺序）
var _combo_by_id: Dictionary = {}         # combo_id -> Dictionary
var _instances: Dictionary = {}           # instance_id -> BuildingInstance
var _next_instance_seq: int = 1

# 邻接组合缓存
var _active_combos: Array[Dictionary] = []
var _active_combo_ids: Array[String] = []
var _last_emitted_combo_ids: Array[String] = []
var _combos_dirty: bool = true

@onready var game_state: Node = get_node("../GameState")

func _ready() -> void:
	_load_game_config()
	_load_definitions()
	_load_combos()
	create_initial_buildings()

# ---------------------------------------------------------------------------
# 配置加载
# ---------------------------------------------------------------------------

func _load_game_config() -> void:
	var data: Dictionary = _read_json_dictionary(game_config_path)
	if data.is_empty():
		GridUtils.configure(64.0, 32.0, Vector2i(12, 12))
		map_size = Vector2i(12, 12)
		return
	var map_cfg = data.get("map", {})
	if typeof(map_cfg) == TYPE_DICTIONARY:
		var grid_w: int = maxi(1, int(map_cfg.get("grid_width", 12)))
		var grid_h: int = maxi(1, int(map_cfg.get("grid_height", 12)))
		var tile_w: float = float(map_cfg.get("tile_width", 64))
		var tile_h: float = float(map_cfg.get("tile_height", 32))
		map_size = Vector2i(grid_w, grid_h)
		GridUtils.configure(tile_w, tile_h, map_size)
	else:
		GridUtils.configure(64.0, 32.0, Vector2i(12, 12))

func _load_definitions() -> void:
	_definitions.clear()
	_definition_order.clear()
	var parsed: Dictionary = _read_json_dictionary(definitions_path)
	if parsed.is_empty() or typeof(parsed.get("buildings", null)) != TYPE_ARRAY:
		push_error("[BuildingManager] 建筑定义文件缺失或格式错误：%s" % definitions_path)
		return
	for raw in parsed["buildings"]:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var def := BuildingDefinition.from_dict(raw)
		if def.id == "" or _definitions.has(def.id):
			push_warning("[BuildingManager] 跳过无效或重复的建筑定义：%s" % str(raw.get("id", "")))
			continue
		_definitions[def.id] = def
		_definition_order.append(def.id)

func _load_combos() -> void:
	_combos.clear()
	_combo_by_id.clear()
	var parsed: Dictionary = _read_json_dictionary(combos_path)
	if parsed.is_empty() or typeof(parsed.get("combos", null)) != TYPE_ARRAY:
		push_warning("[BuildingManager] 组合规则文件缺失或格式错误：%s" % combos_path)
		return
	for raw in parsed["combos"]:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var combo_id: String = str(raw.get("id", ""))
		var buildings_rule = raw.get("buildings", [])
		if combo_id == "" or typeof(buildings_rule) != TYPE_ARRAY or buildings_rule.size() < 2:
			continue
		if _combo_by_id.has(combo_id):
			continue
		var combo: Dictionary = raw.duplicate(true)
		_combos.append(combo)
		_combo_by_id[combo_id] = combo

func _read_json_dictionary(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed

# ---------------------------------------------------------------------------
# 定义查询
# ---------------------------------------------------------------------------

## 根据建筑类型 ID 取建筑定义；不存在返回 null。
func get_definition(building_id: String) -> BuildingDefinition:
	return _definitions.get(building_id, null)

## 所有建筑定义（按配置顺序）。
func get_all_definitions() -> Array[BuildingDefinition]:
	var result: Array[BuildingDefinition] = []
	for building_id in _definition_order:
		result.append(_definitions[building_id])
	return result

func get_map_size() -> Vector2i:
	return map_size

# ---------------------------------------------------------------------------
# 实例查询
# ---------------------------------------------------------------------------

## 根据实例 ID 取建筑实例；不存在返回 null。
func get_building(instance_id: String) -> BuildingInstance:
	return _instances.get(instance_id, null)

## 所有建筑实例。
func get_all_buildings() -> Array[BuildingInstance]:
	var result: Array[BuildingInstance] = []
	for instance_id in _instances:
		result.append(_instances[instance_id])
	return result

## 指定类型的全部实例（旧存档可能有多个同类型实例）。
func get_instances_by_building_id(building_id: String) -> Array[BuildingInstance]:
	var result: Array[BuildingInstance] = []
	for instance_id in _instances:
		var inst: BuildingInstance = _instances[instance_id]
		if inst.building_id == building_id:
			result.append(inst)
	return result

## 指定类型的第一个实例；没有则返回 null。
func get_instance_by_building_id(building_id: String) -> BuildingInstance:
	for instance_id in _instances:
		var inst: BuildingInstance = _instances[instance_id]
		if inst.building_id == building_id:
			return inst
	return null

## 建筑实例的占地尺寸（实例上缓存了定义里的尺寸）。
func get_building_size(instance_id: String) -> Vector2i:
	var inst := get_building(instance_id)
	if inst == null:
		return Vector2i.ZERO
	return inst.size

# ---------------------------------------------------------------------------
# 建造校验
# ---------------------------------------------------------------------------

## 自动寻找空位模式下的建造阻塞原因；可以建造时返回 ""。
func get_build_block_reason(building_id: String) -> String:
	var def := get_definition(building_id)
	if def == null:
		return "未知建筑 ID：%s" % building_id
	# 唯一建筑限制
	if def.unique and get_instance_by_building_id(building_id) != null:
		return "唯一建筑，已经建造过了"
	# 前置解锁条件
	var unlock_reason := _get_unlock_block_reason(def)
	if unlock_reason != "":
		return unlock_reason
	# 信仰是否足够
	if game_state.faith < def.base_cost:
		return "信仰不足（需要 %d，当前 %d）" % [def.base_cost, game_state.faith]
	# 是否有空地
	if _find_free_position(def.size) == NO_POSITION:
		return "没有足够的空地"
	return ""

## 是否可以自动寻找空位建造指定建筑。
func can_build(building_id: String) -> bool:
	return get_build_block_reason(building_id) == ""

## 在指定逻辑坐标建造时的阻塞原因（检查完整占地）；可以建造时返回 ""。
func get_build_block_reason_at(building_id: String, position: Vector2i) -> String:
	var def := get_definition(building_id)
	if def == null:
		return "未知建筑 ID：%s" % building_id
	if def.unique and get_instance_by_building_id(building_id) != null:
		return "唯一建筑，已经建造过了"
	var unlock_reason := _get_unlock_block_reason(def)
	if unlock_reason != "":
		return unlock_reason
	if game_state.faith < def.base_cost:
		return "信仰不足（需要 %d，当前 %d）" % [def.base_cost, game_state.faith]
	if not GridUtils.is_footprint_inside(position, def.size):
		return "超出地图边界"
	if not _is_area_free(position, def.size, ""):
		return "与其他建筑重叠"
	return ""

## 是否可以在指定逻辑坐标建造（完整占地合法）。
func can_build_at(building_id: String, position: Vector2i) -> bool:
	return get_build_block_reason_at(building_id, position) == ""

## 建造建筑。
## - 不传 position（或传 NO_POSITION）时保持旧行为：自动寻找空位；
## - 传入 position 时按指定逻辑坐标建造（建造模式 / 测试使用）。
## 成功扣除信仰、创建实例并返回 true；失败不改变任何状态。
func build(building_id: String, position: Vector2i = NO_POSITION) -> bool:
	var def := get_definition(building_id)
	if def == null:
		return false
	var target: Vector2i = position
	if target == NO_POSITION:
		if not can_build(building_id):
			return false
		target = _find_free_position(def.size)
		if target == NO_POSITION:
			return false
	else:
		if not can_build_at(building_id, target):
			return false
	# 先扣费；扣费失败则直接返回，不创建实例
	if not game_state.spend_faith(def.base_cost):
		return false
	var inst := _create_instance_internal(building_id, target)
	if inst == null:
		# 理论上不会发生；若发生，退还信仰保证失败不扣资源
		game_state.add_faith(def.base_cost)
		return false
	building_created.emit(inst.instance_id)
	_after_mutation()
	return true

# ---------------------------------------------------------------------------
# 升级校验
# ---------------------------------------------------------------------------

## 指定实例升到下一级的成本；实例无效返回 0。
func get_upgrade_cost(instance_id: String) -> int:
	var inst := get_building(instance_id)
	if inst == null:
		return 0
	var def := get_definition(inst.building_id)
	if def == null:
		return 0
	return def.get_upgrade_cost(inst.level)

## 建筑的实际上限等级 = min(定义 max_level, 主神殿等级限制)。
func get_effective_max_level(instance_id: String) -> int:
	var inst := get_building(instance_id)
	if inst == null:
		return 0
	var def := get_definition(inst.building_id)
	if def == null:
		return 0
	var cap: int = def.max_level
	if str(def.level_cap.get("type", "none")) == "temple_offset":
		cap = mini(cap, get_domain_level() + int(def.level_cap.get("offset", 0)))
	return maxi(0, cap)

## 升级校验不通过时的具体原因；可以升级时返回 ""。
func get_upgrade_block_reason(instance_id: String) -> String:
	var inst := get_building(instance_id)
	if inst == null:
		return "建筑不存在"
	var def := get_definition(inst.building_id)
	if def == null:
		return "建筑定义不存在"
	if inst.construction_state != BuildingInstance.STATE_COMPLETED:
		return "建筑尚未完工"
	if inst.level >= def.max_level:
		return "已达到最大等级 Lv.%d" % def.max_level
	# 主神殿等级限制：level_cap 规则由配置决定（例如熔炉 = 主神殿等级 + 1）
	if str(def.level_cap.get("type", "none")) == "temple_offset":
		var offset: int = int(def.level_cap.get("offset", 0))
		var domain_level: int = get_domain_level()
		if inst.level >= domain_level + offset:
			return "受主神殿限制：需要主神殿达到 Lv.%d" % (inst.level + 1 - offset)
	# 升级前置条件：由配置 upgrade_prerequisite 控制
	# （主神殿升 Lv.2 需要完成首次宿主信仰回流；已处于 Lv.2 及以上不受影响）
	if typeof(def.upgrade_prerequisite) == TYPE_DICTIONARY and bool(def.upgrade_prerequisite.get("enabled", false)):
		if bool(def.upgrade_prerequisite.get("requires_first_faith_return", false)) and not bool(game_state.first_faith_return_done):
			var min_level: int = int(def.upgrade_prerequisite.get("min_level", 2))
			if inst.level < min_level:
				return "需要先完成首次宿主信仰回流，方可升级主神殿"
	var cost := get_upgrade_cost(instance_id)
	if game_state.faith < cost:
		return "信仰不足（需要 %d，当前 %d）" % [cost, game_state.faith]
	return ""

## 是否可以升级指定实例。
func can_upgrade(instance_id: String) -> bool:
	return get_upgrade_block_reason(instance_id) == ""

## 升级建筑：成功扣除信仰、等级 +1 并返回 true；失败不改变任何状态。
func upgrade(instance_id: String) -> bool:
	if not can_upgrade(instance_id):
		return false
	var inst := get_building(instance_id)
	var cost := get_upgrade_cost(instance_id)
	if not game_state.spend_faith(cost):
		return false
	inst.level += 1
	building_upgraded.emit(instance_id)
	_after_mutation()
	return true

# ---------------------------------------------------------------------------
# 启用 / 停用
# ---------------------------------------------------------------------------

## 设置建筑是否启用；停用的建筑不计入产出、功能数值与邻接组合。
func set_building_enabled(instance_id: String, enabled: bool) -> bool:
	var inst := get_building(instance_id)
	if inst == null:
		return false
	if inst.enabled == enabled:
		return true
	inst.enabled = enabled
	_after_mutation()
	return true

# ---------------------------------------------------------------------------
# 移动
# ---------------------------------------------------------------------------

## 移动校验不通过时的具体原因；可以移动时返回 ""。
func get_move_block_reason(instance_id: String, new_position: Vector2i) -> String:
	var inst := get_building(instance_id)
	if inst == null:
		return "建筑不存在"
	var def := get_definition(inst.building_id)
	if def == null:
		return "建筑定义不存在"
	if not GridUtils.is_footprint_inside(new_position, def.size):
		return "超出地图边界"
	if not _is_area_free(new_position, def.size, instance_id):
		return "与其他建筑重叠"
	return ""

## 是否可以把建筑移动到指定逻辑网格坐标（越界或与其它建筑重叠则不行）。
func can_move_building(instance_id: String, new_position: Vector2i) -> bool:
	return get_move_block_reason(instance_id, new_position) == ""

## 移动建筑到新的逻辑网格坐标；失败不改变位置。不消耗信仰、不改等级与实例 ID。
func move_building(instance_id: String, new_position: Vector2i) -> bool:
	if not can_move_building(instance_id, new_position):
		return false
	var inst := get_building(instance_id)
	if inst.grid_position == new_position:
		return true
	inst.grid_position = new_position
	_after_mutation()
	return true

# ---------------------------------------------------------------------------
# 功能数值查询
# ---------------------------------------------------------------------------

## 所有启用且已完工建筑的每时辰 信仰产出总和。
func get_total_production() -> int:
	var total: int = 0
	for instance_id in _instances:
		var inst: BuildingInstance = _instances[instance_id]
		if not inst.enabled:
			continue
		if inst.construction_state != BuildingInstance.STATE_COMPLETED:
			continue
		var def := get_definition(inst.building_id)
		if def != null:
			total += def.get_faith_production(inst.level)
	return total

## 神域等级 = 主神殿等级（未建造为 0）。
func get_domain_level() -> int:
	return _get_effective_level("main_temple")

## 最高可发现的世界星级 = 诸天观测台等级（1 级 -> 1 星，5 级 -> 5 星）。
func get_max_world_star() -> int:
	return mini(5, _get_effective_level("observatory"))

## 同时投放系统的世界容量 = 诸天投射门等级（1 级 -> 1 个世界）。
func get_world_capacity() -> int:
	return _get_effective_level("projection_gate")

## 可锻造词条槽位数 = 系统研究院等级对应的槽位表（Lv1=1, Lv2=1, Lv3=2, Lv4=2, Lv5=3）。
func get_affix_capacity() -> int:
	var level: int = _get_effective_level("system_lab")
	if level <= 0:
		return 0
	var def := get_definition("system_lab")
	if def == null:
		return 0
	return def.get_affix_slots(level)

## 系统研发能力（预留接口：后续研发员系统接入后在此扩展）。
## 目前返回系统研究院的有效等级。
func get_research_capacity() -> int:
	return _get_effective_level("system_lab")

## 建筑当前级别效果描述（供 UI 显示）。
func get_effect_text(instance_id: String) -> String:
	var inst := get_building(instance_id)
	if inst == null:
		return ""
	return _effect_text_for(inst.building_id, inst.level)

## 建筑下一级的效果描述；已满级或实例无效时返回 ""。
func get_next_level_effect_text(instance_id: String) -> String:
	var inst := get_building(instance_id)
	if inst == null:
		return ""
	var def := get_definition(inst.building_id)
	if def == null or inst.level >= def.max_level:
		return ""
	return _effect_text_for(inst.building_id, inst.level + 1)

## 指定建筑在指定等级的效果描述（预览用）。
func get_effect_text_for_level(building_id: String, level: int) -> String:
	return _effect_text_for(building_id, level)

## 未建造时的预览功能描述（按 1 级计算）。
func get_preview_effect_text(building_id: String) -> String:
	return _effect_text_for(building_id, 1)

# ---------------------------------------------------------------------------
# 邻接组合（星门共鸣 / 神庭智慧 / 神火供奉）
# ---------------------------------------------------------------------------

## 当前生效的组合列表（每项含 id/name/buildings/effect/description/color/pairs）。
## 相同组合无论有多少对相邻建筑都只出现一次，效果不重复叠加。
func get_active_combos() -> Array[Dictionary]:
	_ensure_combos()
	var result: Array[Dictionary] = []
	for combo in _active_combos:
		result.append(combo.duplicate(true))
	return result

## 当前生效的组合 ID 列表。
func get_active_combo_ids() -> Array[String]:
	_ensure_combos()
	return _active_combo_ids.duplicate()

func has_combo(combo_id: String) -> bool:
	_ensure_combos()
	return _active_combo_ids.has(combo_id)

## 组合配置里的效果字典（不判断是否生效）；不存在返回 {}。
func get_combo_effect(combo_id: String) -> Dictionary:
	var combo: Dictionary = _combo_by_id.get(combo_id, {})
	if combo.is_empty():
		return {}
	var effect = combo.get("effect", {})
	return effect if typeof(effect) == TYPE_DICTIONARY else {}

## 组合配置定义（不判断是否生效）。
func get_combo_definition(combo_id: String) -> Dictionary:
	return _combo_by_id.get(combo_id, {}).duplicate(true)

## 所有组合配置（按配置顺序）。
func get_all_combo_definitions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for combo in _combos:
		result.append(combo.duplicate(true))
	return result

## 汇总当前生效组合中某一效果类型的数值（每个组合只计一次，不叠加重复）。
func get_active_effect_value(effect_type: String) -> float:
	_ensure_combos()
	var total: float = 0.0
	for combo in _active_combos:
		var effect = combo.get("effect", {})
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("type", "")) == effect_type:
			total += float(effect.get("value", 0.0))
	return total

## 加成查询接口：未来普通世界探索费用减少量（信仰）。未实现世界探索，仅提供查询。
func get_exploration_cost_reduction() -> int:
	return int(get_active_effect_value("exploration_cost_reduction"))

## 加成查询接口：未来系统研发时间的剩余倍率（1.0 = 无加成，0.8 = 减少 20%）。
func get_research_time_multiplier() -> float:
	return clampf(1.0 - get_active_effect_value("research_time_reduction"), 0.0, 1.0)

## 神火供奉规则（生效时返回 {"type":"bonus_faith","every_ticks":5,"value":1}；否则 {}）。
func get_bonus_faith_rule() -> Dictionary:
	if not has_combo("sacred_flame_offering"):
		return {}
	return get_combo_effect("sacred_flame_offering")

## 建筑更新后重新计算组合，并在生效组合列表变化时发出 combos_changed。
func _after_mutation() -> void:
	_combos_dirty = true
	_ensure_combos()
	building_changed.emit()
	if _active_combo_ids != _last_emitted_combo_ids:
		_last_emitted_combo_ids = _active_combo_ids.duplicate()
		combos_changed.emit(_last_emitted_combo_ids.duplicate())

func _ensure_combos() -> void:
	if not _combos_dirty:
		return
	_combos_dirty = false
	_active_combos.clear()
	_active_combo_ids.clear()
	for combo in _combos:
		var combo_id: String = str(combo.get("id", ""))
		var required: Array = combo.get("buildings", [])
		if required.size() < 2:
			continue
		var list_a: Array[BuildingInstance] = _get_effective_instances(str(required[0]))
		var list_b: Array[BuildingInstance] = _get_effective_instances(str(required[1]))
		var pairs: Array = []
		for a in list_a:
			for b in list_b:
				if a.instance_id == b.instance_id:
					continue
				if are_buildings_adjacent(a, b):
					pairs.append({"a": a.instance_id, "b": b.instance_id})
		if pairs.is_empty():
			continue
		var entry: Dictionary = combo.duplicate(true)
		entry["pairs"] = pairs
		_active_combos.append(entry)
		_active_combo_ids.append(combo_id)

## 两座建筑是否相邻：实际占地的任意一格与另一座占地的任意一格正交相邻（共享完整网格边）。
## 仅对角接触不算相邻。
func are_buildings_adjacent(a: BuildingInstance, b: BuildingInstance) -> bool:
	if a == null or b == null or a.instance_id == b.instance_id:
		return false
	var cells_a := _footprint_cell_set(a)
	var cells_b := _footprint_cell_set(b)
	var neighbor_offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell in cells_a:
		for offset in neighbor_offsets:
			if cells_b.has(cell + offset):
				return true
	return false

func _is_orthogonally_adjacent(a: BuildingInstance, b: BuildingInstance) -> bool:
	return are_buildings_adjacent(a, b)

func _footprint_cell_set(inst: BuildingInstance) -> Dictionary:
	var result: Dictionary = {}
	for cell in GridUtils.get_footprint_cells(inst.grid_position, inst.size):
		result[cell] = true
	return result

# ---------------------------------------------------------------------------
# 初始状态 / 存档整批替换 / 旧版布局修正
# ---------------------------------------------------------------------------

## 新游戏初始建筑（正式开局）：主神殿(3x3) + 诸天观测台(2x2) + 诸天投射门(2x2) + 系统研究院(3x2)，
## 均为 Lv.1，且彼此不相邻（不预激活组合）。
## 信仰熔炉不在开局赠送之列，需要玩家自己花信仰建造——开局不再白送产信仰建筑。
func create_initial_buildings() -> void:
	_instances.clear()
	_next_instance_seq = 1
	_create_instance_internal("main_temple", Vector2i(0, 0))
	_create_instance_internal("observatory", Vector2i(4, 0))
	_create_instance_internal("projection_gate", Vector2i(7, 0))
	_create_instance_internal("system_lab", Vector2i(4, 3))
	_after_mutation()

## 新游戏：恢复到初始建筑布局（主神殿 + 观测台 + 投射门 + 研究院，无信仰熔炉）。
func reset_to_initial() -> void:
	create_initial_buildings()

## 回归测试/旧流程兼容布局：主神殿(3x3, Lv.1) + 信仰熔炉(2x2, Lv.1)，两者不相邻。
func create_legacy_initial_buildings() -> void:
	_instances.clear()
	_next_instance_seq = 1
	_create_instance_internal("main_temple", Vector2i(0, 0))
	_create_instance_internal("faith_furnace", Vector2i(4, 0))
	_after_mutation()

## 回归测试/旧流程兼容：恢复旧版初始建筑布局。
func reset_to_initial_legacy() -> void:
	create_legacy_initial_buildings()

## 读档用：用存档里的实例整批替换当前实例（不触发建造/升级信号）。
func replace_buildings(instances: Array[BuildingInstance], next_instance_seq: int) -> void:
	_instances.clear()
	for inst in instances:
		# 飞升台现为单级档案库；旧存档中的高等级实例读档时统一规范化。
		if str(inst.building_id) == "ascension_platform":
			inst.level = 1
		_instances[inst.instance_id] = inst
	_next_instance_seq = max(1, next_instance_seq)
	_after_mutation()

## 当前实例 ID 序列号（存档用）。
func get_next_instance_seq() -> int:
	return _next_instance_seq

## 旧存档兼容：按新定义尺寸重新校验布局。
## 不删除任何实例（旧版重复的信仰熔炉作为“遗产实例”保留），只把越界或重叠的实例
## 依次挪到最近的可用空位；若地图已满则保留原位以免丢失资产。返回被挪动的数量。
func resolve_layout_for_instances(instances: Array[BuildingInstance]) -> int:
	var moved: int = 0
	var placed: Array[BuildingInstance] = []
	var ordered: Array[BuildingInstance] = []
	# 主神殿优先保留原位置
	for inst in instances:
		if inst.building_id == "main_temple":
			ordered.append(inst)
	for inst in instances:
		if inst.building_id != "main_temple":
			ordered.append(inst)
	for inst in ordered:
		var def := get_definition(inst.building_id)
		if def != null:
			inst.size = def.size
		if _is_position_free_against(inst.grid_position, inst.size, placed):
			placed.append(inst)
			continue
		var new_position: Vector2i = _find_free_position_against(inst.size, placed)
		if new_position != NO_POSITION:
			inst.grid_position = new_position
			inst.pending_placement = false
			moved += 1
		else:
			# 地图已满：保留实例与资产，标记为待安置（之后可通过 place_pending_instance 安置）
			inst.pending_placement = true
		placed.append(inst)
	return moved

## 旧存档迁移时因地图已满而被标记待安置的实例列表（资产完整保留）。
func get_pending_placements() -> Array[BuildingInstance]:
	var out: Array[BuildingInstance] = []
	for inst in _instances.values():
		if inst is BuildingInstance and inst.pending_placement:
			out.append(inst)
	return out

## 为待安置实例重新寻找空位（或指定空位），成功返回 true 并清除待安置标记；不删除任何资产。
func place_pending_instance(instance_id: String, preferred: Vector2i = NO_POSITION) -> bool:
	var inst: BuildingInstance = _instances.get(instance_id, null)
	if inst == null or not inst.pending_placement:
		return false
	var others: Array[BuildingInstance] = []
	for oid in _instances:
		var other: BuildingInstance = _instances[oid]
		if other.instance_id != instance_id:
			others.append(other)
	var target: Vector2i = preferred if preferred != NO_POSITION else _find_free_position_against(inst.size, others)
	if target == NO_POSITION or not _is_position_free_against(target, inst.size, others):
		return false
	inst.grid_position = target
	inst.pending_placement = false
	_after_mutation()
	return true

func _is_position_free_against(position: Vector2i, size: Vector2i, placed: Array[BuildingInstance]) -> bool:
	if not GridUtils.is_footprint_inside(position, size):
		return false
	for other in placed:
		var other_size: Vector2i = other.size if other.size != Vector2i.ZERO else Vector2i.ONE
		if _rects_overlap(position, size, other.grid_position, other_size):
			return false
	return true

func _find_free_position_against(size: Vector2i, placed: Array[BuildingInstance]) -> Vector2i:
	for y in range(map_size.y - size.y + 1):
		for x in range(map_size.x - size.x + 1):
			var position := Vector2i(x, y)
			if _is_position_free_against(position, size, placed):
				return position
	return NO_POSITION

# ---------------------------------------------------------------------------
# 内部实现
# ---------------------------------------------------------------------------

func _create_instance_internal(building_id: String, position: Vector2i, level: int = 1) -> BuildingInstance:
	var def := get_definition(building_id)
	if def == null:
		push_error("[BuildingManager] 未知建筑 ID：%s" % building_id)
		return null
	var inst := BuildingInstance.new()
	inst.instance_id = "inst_%04d" % _next_instance_seq
	_next_instance_seq += 1
	inst.building_id = building_id
	inst.level = level
	inst.grid_position = position
	inst.enabled = true
	inst.construction_state = BuildingInstance.STATE_COMPLETED
	inst.size = def.size
	inst.visual_ref = def.visual_ref
	_instances[inst.instance_id] = inst
	return inst

func _get_unlock_block_reason(def: BuildingDefinition) -> String:
	for raw_cond in def.unlock_condition:
		if typeof(raw_cond) != TYPE_DICTIONARY:
			continue
		var required_id: String = str(raw_cond.get("building_id", ""))
		var min_level: int = max(1, int(raw_cond.get("min_level", 1)))
		var required_def := get_definition(required_id)
		var required_name: String = required_def.display_name if required_def != null else required_id
		if _get_effective_level(required_id) < min_level:
			return "需要「%s」达到 Lv.%d" % [required_name, min_level]
	return ""

## 某类建筑中启用且已完工的实例列表。
func _get_effective_instances(building_id: String) -> Array[BuildingInstance]:
	var result: Array[BuildingInstance] = []
	for instance_id in _instances:
		var inst: BuildingInstance = _instances[instance_id]
		if inst.building_id != building_id:
			continue
		if not inst.enabled:
			continue
		if inst.construction_state != BuildingInstance.STATE_COMPLETED:
			continue
		result.append(inst)
	return result

## 某类建筑的有效等级：取第一个启用且已完工实例的等级，没有则为 0。
func _get_effective_level(building_id: String) -> int:
	var list := _get_effective_instances(building_id)
	if list.is_empty():
		return 0
	return list[0].level

func _effect_text_for(building_id: String, level: int) -> String:
	var def := get_definition(building_id)
	var level_cap: int = def.max_level if def != null else level
	var effective_level: int = mini(level, level_cap)
	match building_id:
		"main_temple":
			return "神域等级 Lv.%d（其他建筑等级上限 Lv.%d）" % [effective_level, effective_level + _get_temple_cap_offset()]
		"faith_furnace":
			var production: int = def.get_faith_production(effective_level) if def != null else effective_level
			return "每时辰 产出 %d 信仰" % production
		"observatory":
			return "最高可发现 %d 星世界" % mini(5, effective_level)
		"projection_gate":
			return "可同时投放 %d 个世界" % effective_level
		"system_lab":
			var slots: int = def.get_affix_slots(effective_level) if def != null else effective_level
			return "每个系统最多 %d 个词条" % slots
		"ascension_platform":
			return "飞升者档案库：不限飞升名额，保存评级、记忆、关系、装备与飞升纪事"
		"celestial_treasury":
			return "超品道具宝库 Lv.%d（可装备、卸下、查看来源与流转记录）" % effective_level
		"training_arena":
			return "神庭演武场 Lv.%d（3 人编队与只读模拟战）" % effective_level
		"divine_barrier":
			var icfg: Dictionary = _load_invasion_config()
			var bcfg: Dictionary = icfg.get("barrier", {}) if typeof(icfg.get("barrier", {})) == TYPE_DICTIONARY else {}
			var segments: int = maxi(1, int(bcfg.get("base_segments", 3)))
			var seg_hp: int = int(bcfg.get("segment_hp", 140)) + maxi(0, effective_level - 1) * int(bcfg.get("hp_per_building_level", 45))
			return "神域结界 %d 段 × %d 耐久（共 %d；每升一级提升每段耐久）" % [segments, seg_hp, segments * seg_hp]
	return "—"

func _load_invasion_config() -> Dictionary:
	var path: String = "res://data/invasion.json"
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

## 其他建筑相对主神殿等级的上限偏移（读取配置，默认 +1）。
func _get_temple_cap_offset() -> int:
	for building_id in _definitions:
		var def: BuildingDefinition = _definitions[building_id]
		if building_id != "main_temple" and str(def.level_cap.get("type", "none")) == "temple_offset":
			return int(def.level_cap.get("offset", 0))
	return 1

func _rects_overlap(a_pos: Vector2i, a_size: Vector2i, b_pos: Vector2i, b_size: Vector2i) -> bool:
	return (
		a_pos.x < b_pos.x + b_size.x
		and a_pos.x + a_size.x > b_pos.x
		and a_pos.y < b_pos.y + b_size.y
		and a_pos.y + a_size.y > b_pos.y
	)

func _is_area_free(position: Vector2i, size: Vector2i, ignore_instance_id: String) -> bool:
	if not GridUtils.is_footprint_inside(position, size):
		return false
	for instance_id in _instances:
		var other: BuildingInstance = _instances[instance_id]
		if other.instance_id == ignore_instance_id:
			continue
		var other_size: Vector2i = other.size
		if other_size == Vector2i.ZERO:
			other_size = Vector2i.ONE
		if _rects_overlap(position, size, other.grid_position, other_size):
			return false
	return true

## 自动寻找第一个能放下指定尺寸的空位；找不到返回 NO_POSITION。
func _find_free_position(size: Vector2i) -> Vector2i:
	for y in range(map_size.y - size.y + 1):
		for x in range(map_size.x - size.x + 1):
			var position := Vector2i(x, y)
			if _is_area_free(position, size, ""):
				return position
	return NO_POSITION
