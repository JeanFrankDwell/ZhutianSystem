class_name SystemInstance
extends RefCounted
## 系统实例：一次研发产出的独立系统，只能绑定一名宿主。

const RESEARCH_RESEARCHING := "researching"
const RESEARCH_COMPLETED := "completed"

const DEPLOYMENT_IDLE := "idle"
const DEPLOYMENT_DEPLOYED := "deployed"
# 宿主死亡后系统进入失联状态：保留绑定、档案与历史，暂不支持回收再投放
const DEPLOYMENT_LOST_CONTACT := "lost_contact"

var system_id: String = ""
var system_type_id: String = ""
var affixes: Array = []
var personality: String = ""
# 研发状态：researching / completed
var research_state: String = RESEARCH_RESEARCHING
var bound_host_id: String = ""
var bound_world_id: String = ""
# 投放状态：idle（已研发待投放）/ deployed（已投放绑定）
var deployment_state: String = DEPLOYMENT_IDLE

# 研发进度（tick）
var research_ticks_remaining: int = 0
var research_total_ticks: int = 0
# 词条抽取种子（deterministic）
var affix_seed: int = 0
# 研发开始时的词条槽位快照（-1 表示旧存档未记录，回退为完成时读取；避免研发中途升级研究院改变结果）
var paid_faith: int = -1
var research_slot_count: int = -1
# MVP 0.6：竞争对手系统标记与所属供应商（玩家系统为空/false）
var is_competitor: bool = false
var owner_supplier_id: String = ""
# MVP 0.8：绑定历史（飞升解绑等），保留原宿主/世界信息
var bind_history: Array = []

func to_dict() -> Dictionary:
	return {
		"system_id": system_id,
		"system_type_id": system_type_id,
		"affixes": affixes.duplicate(),
		"personality": personality,
		"research_state": research_state,
		"bound_host_id": bound_host_id,
		"bound_world_id": bound_world_id,
		"deployment_state": deployment_state,
		"research_ticks_remaining": research_ticks_remaining,
		"research_total_ticks": research_total_ticks,
		"affix_seed": affix_seed,
		"research_slot_count": research_slot_count,
		"paid_faith": paid_faith,
		"is_competitor": is_competitor,
		"owner_supplier_id": owner_supplier_id,
		"bind_history": bind_history.duplicate(true),
	}

static func from_dict(data: Dictionary) -> SystemInstance:
	var s := SystemInstance.new()
	s.system_id = str(data.get("system_id", ""))
	s.system_type_id = str(data.get("system_type_id", ""))
	var raw_affixes = data.get("affixes", [])
	if typeof(raw_affixes) == TYPE_ARRAY:
		for a in raw_affixes:
			s.affixes.append(str(a))
	s.personality = str(data.get("personality", ""))
	s.research_state = str(data.get("research_state", RESEARCH_RESEARCHING))
	s.bound_host_id = str(data.get("bound_host_id", ""))
	s.bound_world_id = str(data.get("bound_world_id", ""))
	s.deployment_state = str(data.get("deployment_state", DEPLOYMENT_IDLE))
	s.research_ticks_remaining = int(data.get("research_ticks_remaining", 0))
	s.research_total_ticks = int(data.get("research_total_ticks", 0))
	s.affix_seed = int(data.get("affix_seed", 0))
	s.paid_faith = int(data.get("paid_faith", -1))
	s.research_slot_count = int(data.get("research_slot_count", -1))
	s.is_competitor = bool(data.get("is_competitor", false))
	s.owner_supplier_id = str(data.get("owner_supplier_id", ""))
	var raw_bh = data.get("bind_history", [])
	if typeof(raw_bh) == TYPE_ARRAY:
		s.bind_history = raw_bh.duplicate(true)
	return s

func is_researching() -> bool:
	return research_state == RESEARCH_RESEARCHING

func is_researched() -> bool:
	return research_state == RESEARCH_COMPLETED

func is_deployed() -> bool:
	return deployment_state == DEPLOYMENT_DEPLOYED

func is_lost_contact() -> bool:
	return deployment_state == DEPLOYMENT_LOST_CONTACT

## 已绑定（含正常投放与宿主死亡后的失联状态）。
func is_bound() -> bool:
	return deployment_state == DEPLOYMENT_DEPLOYED or deployment_state == DEPLOYMENT_LOST_CONTACT

func is_available_for_deploy() -> bool:
	return research_state == RESEARCH_COMPLETED and deployment_state == DEPLOYMENT_IDLE and bound_host_id == ""
