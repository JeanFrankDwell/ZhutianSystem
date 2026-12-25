class_name BuildingDefinition
extends RefCounted
## 建筑定义：一类建筑的静态配置（从 data/buildings.json 读取）。
## 与建筑实例 BuildingInstance 分离；这里只放“模板”，不放实际游戏状态。

# 唯一类型标识，例如 "faith_furnace"（内部逻辑只用这个）
var id: String = ""
# 显示名称（仅用于界面展示）
var display_name: String = ""
var description: String = ""
# 建造菜单分类，例如 "core" / "production" / "divine" / "research"
var category: String = ""
var max_level: int = 1
var base_cost: int = 0
# 升级成本规则，例如 {"type": "level_multiplier", "factor": 10}
var upgrade_cost: Dictionary = {}
# 信仰生产规则，例如 {"type": "per_level", "value": 1}
var faith_production: Dictionary = {}
# 占地尺寸（格）
var size: Vector2i = Vector2i.ONE
# 是否唯一建筑（全局只能存在一个实例；旧存档的重复实例会作为遗产实例保留）
var unique: bool = false
# 升级等级上限规则，例如 {"type": "temple_offset", "offset": 1}
#   none          -> 仅受 max_level 限制（主神殿）
#   temple_offset -> min(max_level, 主神殿等级 + offset)
var level_cap: Dictionary = {"type": "none"}
# 解锁/前置条件，数组元素形如 {"building_id": "main_temple", "min_level": 2}
var unlock_condition: Array = []
# 升级前置条件（占位配置；enabled=false 时不生效，宿主任务等尚未实现的功能不得阻塞升级）
var upgrade_prerequisite: Dictionary = {}
# 可锻造词条槽位表：下标为等级，例如 [0,1,1,2,2,3] 表示 Lv1=1,Lv2=1,Lv3=2,Lv4=2,Lv5=3
var affix_slots: Array = []
# 建筑视觉资源引用（下一阶段可替换为正式贴图/场景路径）
var visual_ref: String = ""

static func from_dict(data: Dictionary) -> BuildingDefinition:
	var def := BuildingDefinition.new()
	def.id = str(data.get("id", ""))
	def.display_name = str(data.get("name", def.id))
	def.description = str(data.get("description", ""))
	def.category = str(data.get("category", "all"))
	def.max_level = max(1, int(data.get("max_level", 1)))
	def.base_cost = max(0, int(data.get("base_cost", 0)))

	var raw_upgrade = data.get("upgrade_cost", {})
	if typeof(raw_upgrade) == TYPE_DICTIONARY:
		def.upgrade_cost = raw_upgrade
	var raw_production = data.get("faith_production", {})
	if typeof(raw_production) == TYPE_DICTIONARY:
		def.faith_production = raw_production

	var raw_size = data.get("size", {})
	if typeof(raw_size) == TYPE_DICTIONARY:
		def.size = Vector2i(
			max(1, int(raw_size.get("x", 1))),
			max(1, int(raw_size.get("y", 1)))
		)
	def.unique = bool(data.get("unique", false))

	var raw_cap = data.get("level_cap", {})
	if typeof(raw_cap) == TYPE_DICTIONARY and raw_cap.has("type"):
		def.level_cap = raw_cap
	else:
		def.level_cap = {"type": "none"}

	var raw_unlock = data.get("unlock_condition", [])
	if typeof(raw_unlock) == TYPE_ARRAY:
		def.unlock_condition = raw_unlock

	var raw_prereq = data.get("upgrade_prerequisite", {})
	if typeof(raw_prereq) == TYPE_DICTIONARY:
		def.upgrade_prerequisite = raw_prereq

	var raw_slots = data.get("affix_slots", [])
	if typeof(raw_slots) == TYPE_ARRAY:
		def.affix_slots = raw_slots

	def.visual_ref = str(data.get("visual_ref", ""))
	return def

## 当前等级升到下一级需要的信仰。
## level_multiplier：当前等级 * factor（信仰熔炉沿用原公式 等级 * 10）。
func get_upgrade_cost(level: int) -> int:
	var rule_type: String = str(upgrade_cost.get("type", "level_multiplier"))
	match rule_type:
		"level_multiplier":
			var factor: float = float(upgrade_cost.get("factor", 10))
			var base_cost_value: float = float(maxi(0, level)) * factor
			var late_growth: float = maxf(0.0, float(upgrade_cost.get("late_growth", 0.0)))
			if late_growth > 0.0:
				var late_start: int = maxi(2, int(upgrade_cost.get("late_start_level", 3)))
				var extra_level: int = maxi(0, int(level) - (late_start - 1))
				base_cost_value += float(extra_level * extra_level) * factor * late_growth
			return maxi(0, int(round(base_cost_value)))
		"flat":
			return int(upgrade_cost.get("value", 0))
	return int(level) * 10

## 指定等级每 tick 的信仰产出。
func get_faith_production(level: int) -> int:
	if faith_production.is_empty():
		return 0
	var rule_type: String = str(faith_production.get("type", "none"))
	var value: int = int(faith_production.get("value", 0))
	match rule_type:
		"per_level":
			return value * int(level)
		"flat":
			return value
	return 0

## 指定等级的可锻造词条槽位数（无配置时返回 0）。
func get_affix_slots(level: int) -> int:
	if affix_slots.is_empty():
		return 0
	var index: int = clampi(level, 0, affix_slots.size() - 1)
	return int(affix_slots[index])

## 给定主神殿等级时，该建筑的等级上限（尚未叠加 def.max_level）。
func get_level_cap_for_domain(domain_level: int) -> int:
	var rule_type: String = str(level_cap.get("type", "none"))
	if rule_type == "temple_offset":
		return domain_level + int(level_cap.get("offset", 0))
	# "none"：不受主神殿限制，只受 max_level 限制
	return max_level
