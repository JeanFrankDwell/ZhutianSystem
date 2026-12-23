class_name BuildingInstance
extends RefCounted
## 建筑实例：保存一座已建成建筑的实际游戏状态。
## 逻辑上只用 instance_id / building_id 等英文标识，显示名称从定义里取。

const STATE_CONSTRUCTING := "constructing"
const STATE_COMPLETED := "completed"

# 全局唯一实例 ID，例如 "inst_0001"
var instance_id: String = ""
# 对应的建筑定义 ID，例如 "faith_furnace"
var building_id: String = ""
var level: int = 1
# 逻辑网格坐标（与视觉坐标分离，见 GridUtils）
var grid_position: Vector2i = Vector2i.ZERO
# 建筑是否启用（停用的建筑不产出）
var enabled: bool = true
# 建造状态："completed" 已完工 / "constructing" 建造中（本阶段建造即完工）
var construction_state: String = STATE_COMPLETED
# 占地尺寸，创建/读档时从建筑定义同步
var size: Vector2i = Vector2i.ONE
# 建筑视觉资源引用（下一阶段地图使用）
var visual_ref: String = ""
# 旧存档迁移时地图已满无处安置：保留资产并标记待安置（不删除、不丢失）
var pending_placement: bool = false

func to_dict() -> Dictionary:
	return {
		"instance_id": instance_id,
		"building_id": building_id,
		"building_level": level,
		"grid_position": {"x": grid_position.x, "y": grid_position.y},
		"enabled": enabled,
		"construction_state": construction_state,
		"visual_ref": visual_ref,
		"pending_placement": pending_placement,
	}

static func from_dict(data: Dictionary) -> BuildingInstance:
	var inst := BuildingInstance.new()
	inst.instance_id = str(data.get("instance_id", ""))
	inst.building_id = str(data.get("building_id", ""))
	inst.level = int(data.get("building_level", 1))
	var raw_pos = data.get("grid_position", {})
	if typeof(raw_pos) == TYPE_DICTIONARY:
		inst.grid_position = Vector2i(
			int(raw_pos.get("x", 0)),
			int(raw_pos.get("y", 0))
		)
	inst.enabled = bool(data.get("enabled", true))
	inst.construction_state = str(data.get("construction_state", STATE_COMPLETED))
	inst.visual_ref = str(data.get("visual_ref", ""))
	inst.pending_placement = bool(data.get("pending_placement", false))
	return inst
