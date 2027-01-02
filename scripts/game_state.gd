extends Node
## 全局游戏状态协调：拥有信仰点数，负责 tick 结算（含组合额外信仰）和向 UI 转发游戏级事件。
## 建筑相关逻辑全部委托给 BuildingManager；世界 / 系统 / 任务等逻辑委托给对应模块。
## 本脚本不直接改建筑等级、世界或系统状态。
## 挂在主场景 Main 下，节点名 GameState。

# 信仰点数发生变化时发出，UI 靠这个信号刷新
signal resource_changed
# 读档 / 新游戏完成后发出，UI 收到后整体刷新
signal game_loaded
# 主线关键进度（首次信仰回流等）变化时发出
signal main_progress_changed
# 新手引导阶段、完成或跳过状态变化时发出
signal onboarding_changed

const ONBOARDING_STAGES: Array[String] = [
	"welcome",
	"choose_host",
	"build_furnace",
	"upgrade_furnace",
	"deploy_system",
	"watch_host",
	"return_build",
	"return_upgrade",
	"complete",
]

# 信仰点数（int，当前唯一通用货币）
var faith: int = 0

# 神火供奉组合的“有效生产 tick”进度计数（存档用）
var combo_tick_progress: int = 0

# 累计获得信仰总量（只增不减，用于主线第 1 步与统计）
var total_faith_earned: int = 0

# 是否已经历首次宿主信仰回流（主神殿升级前置条件，存档持久化）
var first_faith_return_done: bool = false

# 新手引导是独立于主线步骤的呈现状态；不参与建筑、世界或经济结算。
var onboarding_stage: String = "welcome"
var onboarding_completed: bool = false
var onboarding_skipped: bool = false

# 正式开局赠送的初始信仰（来自 game_config.json economy.starting_faith）
var starting_faith: int = 30

@onready var building_manager: Node = get_node("../BuildingManager")

func _ready() -> void:
	_load_economy_config()

func _load_economy_config() -> void:
	var path: String = "res://data/game_config.json"
	if not FileAccess.file_exists(path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var eco = parsed.get("economy", {})
	if typeof(eco) == TYPE_DICTIONARY:
		starting_faith = maxi(0, int(eco.get("starting_faith", 30)))

## 每次 tick 时由 TickManager.tick 触发：结算所有建筑的产出，并处理组合额外信仰。
## 有效生产 tick：本次 tick 的总产出 > 0。
func on_tick() -> void:
	var production: int = building_manager.get_total_production()
	if production <= 0:
		# 没有产出的 tick 不算有效生产 tick
		return
	var gain: int = production
	var bonus_rule: Dictionary = building_manager.get_bonus_faith_rule()
	if bonus_rule.is_empty():
		# 组合未生效时不保留进度
		combo_tick_progress = 0
	else:
		var every_ticks: int = max(1, int(bonus_rule.get("every_ticks", 5)))
		combo_tick_progress += 1
		if combo_tick_progress >= every_ticks:
			combo_tick_progress = 0
			gain += int(bonus_rule.get("value", 1))
	# 一次 tick 只结算并只发一次 resource_changed
	add_faith(gain)

## 增加（或减少）信仰点数；amount 为 0 时不发信号。
func add_faith(amount: int) -> void:
	if amount == 0:
		return
	faith += amount
	if amount > 0:
		total_faith_earned += amount
	resource_changed.emit()

## 尝试扣除信仰；扣费失败返回 false，不改变状态。
func spend_faith(amount: int) -> bool:
	if amount < 0:
		return false
	if amount == 0:
		return true
	if faith < amount:
		return false
	faith -= amount
	resource_changed.emit()
	return true

func can_afford(amount: int) -> bool:
	return faith >= amount

## 读档用：直接设置信仰点数（不叠加，避免重复发放）。
func set_faith(value: int) -> void:
	faith = max(0, value)
	resource_changed.emit()

## 读档用：恢复累计信仰与首次回流标记（不触发重复奖励）。
func set_progress_state(total_earned: int, first_return_done: bool) -> void:
	total_faith_earned = maxi(0, total_earned)
	var changed: bool = first_faith_return_done != first_return_done
	first_faith_return_done = first_return_done
	if changed:
		main_progress_changed.emit()

## 标记首次宿主信仰回流完成（幂等）。返回是否为首次标记。
func mark_first_faith_return() -> bool:
	if first_faith_return_done:
		return false
	first_faith_return_done = true
	main_progress_changed.emit()
	return true

func get_combo_tick_progress() -> int:
	return combo_tick_progress

## 读档用：恢复组合进度计数。
func set_combo_tick_progress(value: int) -> void:
	combo_tick_progress = max(0, value)

## 每 tick 的信仰产出（统一由 BuildingManager 计算，不含组合奖励）。
func get_faith_per_tick() -> int:
	return building_manager.get_total_production()

## 当前神域等级 = 主神殿等级。
func get_domain_level() -> int:
	return building_manager.get_domain_level()

# ---------------------------------------------------------------------------
# UI 提交操作请求的统一入口（UI 不直接改信仰/建筑/世界/系统状态）
# ---------------------------------------------------------------------------

## 提交建造请求；position 省略时保持自动寻找空位的旧行为。
func request_build(building_id: String, position: Vector2i = Vector2i(-1, -1)) -> bool:
	return building_manager.build(building_id, position)

func request_upgrade(instance_id: String) -> bool:
	return building_manager.upgrade(instance_id)

func request_move(instance_id: String, new_position: Vector2i) -> bool:
	return building_manager.move_building(instance_id, new_position)

# ---- 观测台 / 世界 ----

func request_explore_world() -> Dictionary:
	var wm: Node = get_node("../WorldManager")
	return wm.explore_world()

func request_accept_candidate(world_id: String) -> bool:
	var wm: Node = get_node("../WorldManager")
	return wm.accept_candidate(world_id)

func request_abandon_candidate(world_id: String) -> bool:
	var wm: Node = get_node("../WorldManager")
	return wm.abandon_candidate(world_id)

# ---- 投射门 ----

func request_connect_world(world_id: String) -> bool:
	var wm: Node = get_node("../WorldManager")
	return wm.connect_world(world_id)

func can_receive_furnace_relief(world: WorldInstance) -> bool:
	if first_faith_return_done or world == null or not world.world_flags.get("starter_world", false):
		return false
	if world.world_flags.get("furnace_relief", false) or building_manager.get_total_production() > 0:
		return false
	var host := world.focus_host()
	return host != null and not host.alive and building_manager.get_instance_by_building_id("faith_furnace") == null and faith < building_manager.get_definition("faith_furnace").base_cost

func request_furnace_relief(world_id: String) -> bool:
	var world: WorldInstance = get_node("../WorldManager").get_connected_world(world_id)
	if not can_receive_furnace_relief(world):
		return false
	world.world_flags["furnace_relief"] = true
	set_faith(building_manager.get_definition("faith_furnace").base_cost)
	return true

func request_deploy_system(system_id: String, world_id: String, host_id: String) -> bool:
	var sm: Node = get_node("../SystemManager")
	var target: WorldInstance = sm.world_manager.get_connected_world(world_id)
	if target == null:
		return false
	if ArtifactManager.owns("fate_compass") or (sm.has_first_bond(target) and host_id != ""):
		if not sm.host_pool(target).has(host_id):
			return false
	else:
		host_id = sm.draw_host(target, system_id)
	return sm.deploy_system(system_id, world_id, host_id)

# ---- 研究院 / 系统 ----

func request_start_research(system_type_id: String) -> bool:
	var sm: Node = get_node("../SystemManager")
	return sm.start_research(system_type_id)

# ---- 世界会话 ----

func request_enter_world(world_id: String) -> bool:
	var session: Node = get_node("../WorldSessionController")
	return session.enter_world(world_id)

func request_return_to_main_world() -> void:
	var session: Node = get_node("../WorldSessionController")
	session.return_to_main_world()

## 新游戏：清空信仰、组合进度与主线进度并恢复初始建筑（世界相关模块由 SaveManager.new_game 统一重置）。
## starter_pack=true 为正式开局（主神殿 + 观测台 + 投射门 + 研究院 + 初始信仰，无信仰熔炉）；
## false 为回归测试沿用的旧初始布局。
func reset_new_game(starter_pack: bool = true) -> void:
	faith = starting_faith if starter_pack else 0
	combo_tick_progress = 0
	total_faith_earned = 0
	first_faith_return_done = false
	onboarding_stage = "welcome" if starter_pack else "complete"
	onboarding_completed = not starter_pack
	onboarding_skipped = false
	resource_changed.emit()
	main_progress_changed.emit()
	onboarding_changed.emit()
	if starter_pack:
		building_manager.reset_to_initial()
	else:
		building_manager.reset_to_initial_legacy()

# ---- 新手引导状态（只影响 UI 呈现，不影响玩法规则） ----

func is_onboarding_active() -> bool:
	return not onboarding_completed and not onboarding_skipped

func set_onboarding_stage(stage: String) -> void:
	if not is_onboarding_active():
		return
	if not ONBOARDING_STAGES.has(stage):
		return
	if ONBOARDING_STAGES.find(stage) <= ONBOARDING_STAGES.find(onboarding_stage):
		return
	onboarding_stage = stage
	onboarding_changed.emit()

func complete_onboarding() -> void:
	if onboarding_completed:
		return
	onboarding_stage = "complete"
	onboarding_completed = true
	onboarding_skipped = false
	onboarding_changed.emit()

func skip_onboarding() -> void:
	if not is_onboarding_active():
		return
	onboarding_stage = "complete"
	onboarding_skipped = true
	onboarding_changed.emit()

func collect_onboarding_state() -> Dictionary:
	return {
		"stage": onboarding_stage,
		"completed": onboarding_completed,
		"skipped": onboarding_skipped,
	}

func restore_onboarding_state(data: Dictionary, legacy_default_complete: bool = false) -> void:
	if data.is_empty():
		onboarding_stage = "complete"
		onboarding_completed = legacy_default_complete
		onboarding_skipped = false
		onboarding_changed.emit()
		return
	var saved_stage: String = str(data.get("stage", "complete"))
	if not ONBOARDING_STAGES.has(saved_stage):
		saved_stage = "complete"
	onboarding_stage = saved_stage
	onboarding_completed = bool(data.get("completed", false))
	onboarding_skipped = bool(data.get("skipped", false))
	if onboarding_completed or onboarding_skipped:
		onboarding_stage = "complete"
	onboarding_changed.emit()

# ---- MVP 0.7：神器 / 圣天眼 ----

func request_claim_artifact(artifact_id: String) -> Dictionary:
	var wm: Node = get_node_or_null("../WorldManager")
	var em: Node = get_node_or_null("../EventManager")
	return ArtifactManager.claim_artifact(artifact_id, self, wm, "", em)

func request_available_artifact_quests() -> Array:
	var wm: Node = get_node_or_null("../WorldManager")
	return ArtifactManager.get_available_ruin_quests(self, wm)
