extends Node
## 存档管理：user:// 路径的 JSON 存档（当前 save_version = 8）。
## 支持手动保存 / 读取 / 新游戏 / 存在判断 / 损坏存档处理 / 版本检查 / 安全写入与备份，
## 兼容 v1 / v2 / v3 / v4 旧存档（自动迁移保存、保留旧存档原始备份，不删除任何既有建筑资产）。
## v3：候选 / 已连接世界、世界时间与随机状态、人物与记忆、研发进度、系统实例与绑定、
## 任务状态与已结算奖励 ID、世界事件、主线进度、世界会话。
## v4（MVP 0.5）：人物扩展属性/关系/目标/人生阶段、方向关系、势力状态、动态事件/剧情/决策（含 pending）、
## 玩家任务与预留奖励、系统通讯与宿主请求、三层记忆（重要长期记忆与人生摘要）、系统失联状态、研发词条槽位快照。
## 读档后 pending 决策由规则重新校验结算，不自动重放旧 AI 请求。

## v5（MVP 0.6）：竞争世界与供应商/竞争宿主/独立系统、人物战斗流派/技能/装备/战斗词条次数、
## 机缘与唯一物品归属、竞争事件、战斗历史/只读回放、进行中的战斗完整状态（读档续战）、已结算战斗 ID。
## v6（MVP 0.7）：星级配置引用/飞升资格记录、世界与人物污染状态、污染源/区域/人物索引/净化/结局/归档、
## 神器拥有与获取历史、世界情报隔离层、诸天镜三候选轮次、候选与连接历史、污染 RNG 与事件结算 ID。
## v7（MVP 0.8）：宿主飞升/飞升者快照/接引剧情/编队/伤病、超品道具单一归属与获取历史、
## 神域结界与入侵战役状态机/进行中防守战斗与波次、归来的堕魔故人记录、新主线步骤。
## v8（0.9）：新手引导阶段、完成与跳过状态；旧档默认已完成引导，避免老玩家再次被教程打断。
## 兼容 v1–v7 旧存档：迁移时补齐 0.8/0.9 默认段，重新评估飞升资格但不自动飞升/邀请。
const SAVE_VERSION: int = 8
const REQUIRED_BUILDING_FIELDS := [
	"instance_id", "building_id", "building_level", "grid_position", "enabled"
]
const VALID_QUEST_STATES := ["available", "active", "completed", "rewarded", "failed"]
const VALID_QUEST_STATES_V4 := ["available", "offered", "active", "completed", "rewarded", "failed", "declined", "cancelled"]
const VALID_QUEST_SOURCES := ["system_auto", "player", "npc_goal", "faction_task"]
const VALID_RESEARCH_STATES := ["researching", "completed"]
const VALID_DEPLOYMENT_STATES := ["idle", "deployed", "lost_contact"]
const VALID_WORLD_STATES := ["normal", "contested", "corrupted", "collapsed"]
const VALID_DECISION_STATES := ["pending", "resolved", "expired"]

# 存档路径（测试时可改为临时路径，避免覆盖玩家存档）
@export var save_path: String = "user://savegame.json"

# 从备份恢复后，首次写回不能把坏档轮换为备份。
var _damaged_path: String = ""

@onready var game_state: Node = get_node("../GameState")
@onready var building_manager: Node = get_node("../BuildingManager")
@onready var tick_manager: Node = get_node("../TickManager")
@onready var world_manager: Node = get_node("../WorldManager")
@onready var system_manager: Node = get_node("../SystemManager")
@onready var quest_manager: Node = get_node("../QuestManager")
@onready var event_manager: Node = get_node("../EventManager")
@onready var main_line_manager: Node = get_node("../MainLineManager")
@onready var session_controller: Node = get_node("../WorldSessionController")

# ---------------------------------------------------------------------------
# 对外接口
# ---------------------------------------------------------------------------

## 是否存在可用存档（主存档或备份）。
func has_save() -> bool:
	return FileAccess.file_exists(save_path) or FileAccess.file_exists(_backup_path())

## 手动保存。先写临时文件并校验，再轮换备份，最后替换正式存档。
func save_game() -> bool:
	for connected: WorldInstance in world_manager.get_connected_worlds():
		if not _valid_pending_encounter(connected):
			return false
	# 1. 组装存档数据
	var payload: Dictionary = _collect_state()
	# 紧凑 JSON（不写缩进空白），减少存档体积与读写耗时；仍保持 JSON 格式与可读字段结构
	var text: String = JSON.stringify(payload)

	# 2. 写入临时文件
	var temp_path: String = _temp_path()
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_error("[SaveManager] 无法写入临时存档：%s" % temp_path)
		return false
	file.store_string(text)
	file.close()

	# 3. 校验临时文件确实能被解析，避免写入半截数据
	if JSON.parse_string(FileAccess.get_file_as_string(temp_path)) == null:
		push_error("[SaveManager] 临时存档校验失败")
		_remove_file(temp_path)
		return false

	# 4. 把旧存档轮换为备份
	if FileAccess.file_exists(save_path) and save_path != _damaged_path:
		var backup_err := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(save_path),
			ProjectSettings.globalize_path(_backup_path())
		)
		if backup_err != OK:
			push_warning("[SaveManager] 备份失败，保留主档（错误码 %d）" % backup_err)
			_remove_file(temp_path)
			return false

	# 5. 临时文件改名为正式存档
	var rename_err: int = DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temp_path),
		ProjectSettings.globalize_path(save_path)
	)
	if rename_err != OK:
		push_error("[SaveManager] 替换正式存档失败（错误码 %d），尝试回滚备份" % rename_err)
		# 回滚：如果备份存在且正式存档丢失，尝试恢复备份
		if FileAccess.file_exists(_backup_path()) and not FileAccess.file_exists(save_path):
			DirAccess.copy_absolute(
				ProjectSettings.globalize_path(_backup_path()),
				ProjectSettings.globalize_path(save_path)
			)
		return false
	_damaged_path = ""
	return true

## 手动读档。主存档损坏时自动尝试备份；都不可用则返回 false，当前状态不变。
## 读取 v1 / v2 旧存档时会先备份原文件，再迁移为 v3 并写回正式存档。
## 整份存档（含世界 / 系统 / 任务 / 事件）全部校验通过后才会替换当前状态。
func load_game() -> bool:
	var result: Dictionary = _read_state_with_version(save_path)
	var source_path: String = save_path
	if result.is_empty():
		result = _read_state_with_version(_backup_path())
		source_path = _backup_path()
		if result.is_empty():
			return false
		push_warning("[SaveManager] 主存档不可用，已从备份存档恢复")

	_damaged_path = save_path if source_path != save_path else ""
	var from_version: int = int(result["from_version"])
	var state: Dictionary = result["state"]
	if from_version < SAVE_VERSION:
		# 保留旧版存档原始文件备份，避免迁移后发现数据不可逆
		_backup_legacy_file(source_path, from_version)

	_apply_state(state)

	if from_version < SAVE_VERSION:
		# 迁移完成：把 v3 结果写回正式存档（原旧版文件已在上方单独备份）
		save_game()
		push_warning("[SaveManager] 已把 v%d 旧存档迁移为 v%d（旧存档备份：%s）" % [from_version, SAVE_VERSION, _legacy_backup_path(from_version)])
	return true

## 应用启动：所有节点就绪后按标题页动作继续存档或进入正式开局。
## 使用 deferred，避免早于 WorldManager / SystemManager 的 _ready 执行而被其 reset_state 清空。
func _ready() -> void:
	call_deferred("_startup_enter_game")

var _startup_done: bool = false

func _startup_enter_game() -> void:
	if _startup_done:
		return
	_startup_done = true
	var launch_action: String = str(get_tree().get_meta("launch_action", ""))
	if get_tree().has_meta("launch_action"):
		get_tree().remove_meta("launch_action")
	if launch_action == "continue" and has_save() and load_game():
		return
	if launch_action == "continue":
		push_warning("[SaveManager] 继续游戏失败，已回退为新游戏")
	new_game(true)

## 新游戏：恢复初始状态（tick 计时归零、1 倍速、清空世界/系统/任务运行态）。
## starter_pack=true（默认正式开局）：主神殿 + 观测台/投射门/研究院（Lv.1，无信仰熔炉）+ 初始信仰
## + 赠送 1 个已连接世界与 1 个已研发系统；
## starter_pack=false（回归测试兼容）：旧初始布局（主神殿 + 信仰熔炉）、信仰 0、无赠送内容。
func new_game(starter_pack: bool = false) -> void:
	tick_manager.reset()
	game_state.reset_new_game(starter_pack)
	world_manager.reset_state()
	ArtifactManager.reset_runtime_state()
	EquipmentManager.reset_runtime_state()
	var asc = get_node_or_null("../AscensionManager")
	if asc != null and asc.has_method("reset_runtime_state"):
		asc.reset_runtime_state()
	var inv = get_node_or_null("../InvasionManager")
	if inv != null and inv.has_method("reset_runtime_state"):
		inv.reset_runtime_state()
	system_manager.reset_state()
	quest_manager.reset_state()
	event_manager.reset_state()
	session_controller.reset_state()
	main_line_manager.reset_state()
	var im = get_node_or_null("../InterventionManager")
	if im != null and im.has_method("reset_runtime_state"):
		im.reset_runtime_state()
	var combat = get_node_or_null("../CombatManager")
	if combat != null and combat.has_method("reset_runtime_state"):
		combat.reset_runtime_state()
	# 新游戏：清空 AI 队列/统计（不自动重放旧请求）
	var ai = get_node_or_null("../AIServiceClient")
	if ai != null and ai.has_method("reset_runtime_state"):
		ai.reset_runtime_state()
	if starter_pack:
		world_manager.grant_starter_world()
		system_manager.grant_starter_system("checkin_system")
		main_line_manager.refresh()
	# 通知 UI 整体刷新（读档 / 新游戏共用同一信号）
	game_state.game_loaded.emit()

# ---------------------------------------------------------------------------
# 收集与恢复状态
# ---------------------------------------------------------------------------

func _collect_state() -> Dictionary:
	var buildings_data: Array = []
	for inst in building_manager.get_all_buildings() as Array[BuildingInstance]:
		buildings_data.append(inst.to_dict())
	return {
		"save_version": SAVE_VERSION,
		"faith": game_state.faith,
		"tick_count": tick_manager.get_tick_count(),
		"tick_remaining_time": tick_manager.get_remaining_time(),
		"time_speed": tick_manager.get_speed(),
		"is_paused": tick_manager.is_paused(),
		"combo_tick_progress": game_state.get_combo_tick_progress(),
		"next_instance_seq": building_manager.get_next_instance_seq(),
		"buildings": buildings_data,
		"total_faith_earned": game_state.total_faith_earned,
		"first_faith_return_done": game_state.first_faith_return_done,
		"onboarding": game_state.collect_onboarding_state(),
		"worlds": world_manager.collect_save_state(),
		"systems": system_manager.collect_save_state(),
		"quests": quest_manager.collect_save_state(),
		"events": event_manager.collect_save_state(),
		"main_line": main_line_manager.collect_save_state(),
		"session_world_id": session_controller.current_world_id,
		# ---- 0.7 ----
		"artifacts": ArtifactManager.collect_save_state(),
		# ---- 0.8 ----
		"ascension": (get_node("../AscensionManager") as Node).collect_save_state(),
		"equipment": EquipmentManager.collect_save_state(),
		"invasion": (get_node("../InvasionManager") as Node).collect_save_state(),
	}

func _apply_state(state: Dictionary) -> void:
	# 直接覆盖而不是叠加，因此重复读档不会重复发放资源、奖励或重复创建建筑/世界
	game_state.set_faith(state["faith"])
	game_state.set_combo_tick_progress(state["combo_tick_progress"])
	game_state.set_progress_state(int(state["total_faith_earned"]), bool(state["first_faith_return_done"]))
	game_state.restore_onboarding_state(state.get("onboarding_state", {}))
	building_manager.replace_buildings(state["buildings"], state["next_instance_seq"])

	# 0.7：先恢复神器与全局状态，再恢复世界（圣天眼拥有时同步深层情报）
	ArtifactManager.reset_runtime_state()
	var artifacts_state = state.get("artifacts_state", {})
	if typeof(artifacts_state) == TYPE_DICTIONARY and not (artifacts_state as Dictionary).is_empty():
		ArtifactManager.restore_save_state(artifacts_state)
	var worlds_state: Dictionary = state["worlds_state"]
	world_manager.restore_state(
		worlds_state["candidate_instances"],
		worlds_state["connected_instances"],
		int(worlds_state["next_world_seq"]),
		str(worlds_state["exploration_rng_state"]),
		int(worlds_state["discovered_world_count"]),
		worlds_state.get("archived_instances", []),
		worlds_state.get("candidate_round", {}),
		worlds_state.get("connection_history", [])
	)

	var systems_state: Dictionary = state["systems_state"]
	system_manager.restore_state(systems_state["instances"], int(systems_state["next_system_seq"]), str(systems_state["rng_state"]))

	var quests_state: Dictionary = state["quests_state"]
	quest_manager.restore_state(quests_state["quests"], quests_state["settled_reward_ids"], int(quests_state["next_quest_seq"]))

	# 0.8：超品道具先恢复；飞升者与入侵状态随后恢复（只读档，不重复发放/邀请/结算）
	EquipmentManager.reset_runtime_state()
	var equipment_state = state.get("equipment_state", {})
	if typeof(equipment_state) == TYPE_DICTIONARY and not (equipment_state as Dictionary).is_empty():
		EquipmentManager.restore_save_state(equipment_state)
	var asc_mgr = get_node_or_null("../AscensionManager")
	if asc_mgr != null and asc_mgr.has_method("restore_save_state"):
		asc_mgr.restore_save_state(state.get("ascension_state", {}))
	var inv_mgr = get_node_or_null("../InvasionManager")
	if inv_mgr != null and inv_mgr.has_method("restore_save_state"):
		inv_mgr.restore_save_state(state.get("invasion_state", {}))

	# 读档后恢复进行中的战斗（不重置 HP / 不重新生成对手；参战者重新锁定）
	var combat = get_node_or_null("../CombatManager")
	if combat != null and combat.has_method("reset_runtime_state"):
		combat.reset_runtime_state()
	if combat != null and combat.has_method("restore_active_battles"):
		combat.restore_active_battles()

	# 读档后 pending 决策按当前状态由规则重新校验结算；不自动重放旧 AI 请求
	var pending_resolved: int = 0
	var dm = get_node_or_null("../DecisionManager")
	if dm != null and dm.has_method("restore_pending_decisions"):
		for lw in world_manager.get_connected_worlds():
			pending_resolved += int(dm.restore_pending_decisions(lw, {}))
	var ai = get_node_or_null("../AIServiceClient")
	if ai != null and ai.has_method("reset_runtime_state"):
		ai.reset_runtime_state()

	var events_state: Dictionary = state["events_state"]
	event_manager.restore_state(int(events_state["next_event_seq"]), events_state["main_events"])

	var main_line_state: Dictionary = state["main_line_state"]
	main_line_manager.restore_state(main_line_state["completed"])

	session_controller.restore_session(str(state["session_world_id"]), false)

	tick_manager.set_tick_state(state["tick_count"], state["tick_remaining_time"])
	tick_manager.set_time_state(state["time_speed"], state["is_paused"])
	# 0.8：读档后重新评估飞升资格与入侵触发（只评估，不自动飞升、不自动邀请）
	if asc_mgr != null and asc_mgr.has_method("refresh_eligible_hosts"):
		asc_mgr.refresh_eligible_hosts()
	if inv_mgr != null and inv_mgr.has_method("refresh_campaign_triggers"):
		inv_mgr.refresh_campaign_triggers()
	# 通知 UI 自动刷新（信号只在 UI _ready 时连接一次，这里只负责 emit）
	game_state.game_loaded.emit()
	# 如读档时处理了 pending 决策，立即持久化结算结果，避免重复读档重复执行
	if pending_resolved > 0:
		save_game()

# ---------------------------------------------------------------------------
# 读取与版本分发
# ---------------------------------------------------------------------------

## 读取一个存档文件，返回 {"from_version": int, "state": Dictionary}；无效时返回 {}。
func _read_state_with_version(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		push_warning("[SaveManager] 存档为空：%s" % path)
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("[SaveManager] 存档 JSON 解析失败（%s）：%s" % [path, json.get_error_message()])
		return {}
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("[SaveManager] 存档根节点不是字典：%s" % path)
		return {}

	# 版本检查
	if not _is_number(data.get("save_version", null)):
		push_warning("[SaveManager] 存档缺少 save_version：%s" % path)
		return {}
	var version: int = int(data["save_version"])
	if version > SAVE_VERSION:
		push_warning("[SaveManager] 存档版本过新（%d），当前仅支持版本 %d" % [version, SAVE_VERSION])
		return {}
	if version < 1:
		push_warning("[SaveManager] 存档版本无效（%d）" % version)
		return {}

	var state = null
	if version == 8:
		state = _parse_state_v8(data)
	elif version == 7:
		state = _parse_state_v7(data)
	elif version == 6:
		state = _parse_state_v6(data)
	elif version == 5:
		state = _parse_state_v5(data)
	elif version == 4:
		state = _parse_state_v4(data)
	elif version == 3:
		state = _parse_state_v3(data)
	elif version == 2:
		var base_v2 = _parse_legacy_base(data)
		if base_v2 != null and not base_v2.is_empty():
			state = _enrich_migrated_state(base_v2)
	else:
		var base_v1 = _parse_state_v1(data)
		if base_v1 != null and not base_v1.is_empty():
			state = _enrich_migrated_state(base_v1)
	if state == null or not (state is Dictionary) or (state as Dictionary).is_empty():
		push_warning("[SaveManager] 存档内容校验失败（版本 %d）：%s" % [version, path])
		return {}
	return {"from_version": version, "state": state}

## v1 / v2 共用的基础字段校验与解析（返回字典；无效返回 {}）。
func _parse_legacy_base(data: Dictionary) -> Dictionary:
	if not _is_number(data.get("faith", null)):
		return {}
	if not _is_number(data.get("tick_count", null)):
		return {}
	if not _is_number(data.get("tick_remaining_time", null)):
		return {}
	if not _is_number(data.get("time_speed", null)):
		return {}
	if typeof(data.get("is_paused", null)) != TYPE_BOOL:
		return {}
	if not _is_number(data.get("combo_tick_progress", null)):
		return {}
	var raw_buildings = data.get("buildings", null)
	if typeof(raw_buildings) != TYPE_ARRAY:
		return {}
	var instances = _parse_buildings_array(raw_buildings, false)
	if instances == null:
		return {}
	var time_speed: int = int(data["time_speed"])
	if not [1, 2, 4].has(time_speed):
		return {}
	return {
		"faith": maxi(0, int(data["faith"])),
		"buildings": instances,
		"tick_count": maxi(0, int(data["tick_count"])),
		"tick_remaining_time": clampf(float(data["tick_remaining_time"]), 0.0, tick_manager.tick_interval),
		"time_speed": time_speed,
		"is_paused": bool(data["is_paused"]),
		"combo_tick_progress": maxi(0, int(data["combo_tick_progress"])),
		"next_instance_seq": _compute_next_seq(instances, data),
	}

## v5 存档：在 v4 基础上严格校验 0.6 竞争世界、战斗与回放字段。
func _parse_state_v5(data: Dictionary):
	return _parse_state_v5_internal(data, false)

func _parse_state_v5_internal(data: Dictionary, include_v6: bool):
	var base = _parse_state_v3(data, true, include_v6)
	if not (base is Dictionary) or (base as Dictionary).is_empty():
		return {}
	if not _validate_v5_world_entries(data, base):
		return {}
	if include_v6:
		return base
	return base

## 校验 v5 世界级 0.6 字段（v5 / v6 共用）；包含候选/已连接/归档世界。
func _validate_v5_world_entries(data: Dictionary, base: Dictionary) -> bool:
	var worlds_raw = data.get("worlds", null)
	if typeof(worlds_raw) != TYPE_DICTIONARY:
		return false
	var worlds_by_id: Dictionary = {}
	for w in base["worlds_state"]["candidate_instances"]:
		worlds_by_id[w.world_id] = w
	for w in base["worlds_state"]["connected_instances"]:
		worlds_by_id[w.world_id] = w
	for w in base["worlds_state"].get("archived_instances", []):
		worlds_by_id[w.world_id] = w
	for group_key in ["candidates", "connected", "archived"]:
		var is_connected: bool = group_key == "connected"
		var is_archived: bool = group_key == "archived"
		if is_archived and not worlds_raw.has("archived"):
			continue
		var raw_list = worlds_raw.get(group_key, [])
		if typeof(raw_list) != TYPE_ARRAY:
			return false
		for entry in raw_list:
			if typeof(entry) != TYPE_DICTIONARY:
				return false
			if not _validate_world_v5_raw(entry, is_connected, is_archived):
				return false
			var wid: String = str(entry.get("world_id", ""))
			if not worlds_by_id.has(wid):
				return false
			if not _validate_world_v5_extras(entry, worlds_by_id[wid]):
				return false
	return true

## v6 存档：严格校验 0.7 星级/污染/神器/情报/诸天镜候选/归档世界字段。
func _parse_state_v6(data: Dictionary):
	var base = _parse_state_v5_internal(data, true)
	if not (base is Dictionary) or (base as Dictionary).is_empty():
		return {}
	var worlds_raw: Dictionary = data.get("worlds", {})
	var worlds_by_id: Dictionary = {}
	for w in base["worlds_state"]["candidate_instances"]:
		worlds_by_id[w.world_id] = w
	for w in base["worlds_state"]["connected_instances"]:
		worlds_by_id[w.world_id] = w
	for w in base["worlds_state"].get("archived_instances", []):
		worlds_by_id[w.world_id] = w
	for group_key in ["candidates", "connected", "archived"]:
		var is_connected: bool = group_key == "connected"
		var is_archived: bool = group_key == "archived"
		var raw_list = worlds_raw.get(group_key, [])
		if typeof(raw_list) != TYPE_ARRAY:
			return {}
		for entry in raw_list:
			if typeof(entry) != TYPE_DICTIONARY:
				return {}
			var wid: String = str(entry.get("world_id", ""))
			if not worlds_by_id.has(wid):
				return {}
			var world: WorldInstance = worlds_by_id[wid]
			if not _validate_world_v6_raw(entry, world, is_connected, is_archived):
				return {}
	# 候选轮次 / 连接历史校验
	if not _validate_candidate_round_v6(base["worlds_state"], worlds_by_id):
		return {}
	# 神器状态校验
	var artifacts_state = _parse_artifacts_v6(data.get("artifacts", null))
	if artifacts_state == null:
		return {}
	base["artifacts_state"] = artifacts_state
	return base

## v7 存档：在 v6 基础上严格校验 0.8 飞升者、超品道具单一归属、入侵状态机与进行中防守战斗。
func _parse_state_v7(data: Dictionary):
	var base = _parse_state_v6(data)
	if not (base is Dictionary) or (base as Dictionary).is_empty():
		return {}
	var asc_state = _parse_ascension_section_v7(data.get("ascension", null))
	if asc_state == null:
		return {}
	var equip_state = _parse_equipment_section_v7(data.get("equipment", null))
	if equip_state == null:
		return {}
	var invasion_state = _parse_invasion_section_v7(data.get("invasion", null))
	if invasion_state == null:
		return {}
	base["ascension_state"] = asc_state
	base["equipment_state"] = equip_state
	base["invasion_state"] = invasion_state
	return base

## v8 存档：在 v7 基础上校验新手引导呈现状态。
func _parse_state_v8(data: Dictionary):
	var base = _parse_state_v7(data)
	if not (base is Dictionary) or (base as Dictionary).is_empty():
		return {}
	var onboarding_state = _parse_onboarding_section_v8(data.get("onboarding", null))
	if onboarding_state == null:
		return {}
	base["onboarding_state"] = onboarding_state
	return base

func _parse_onboarding_section_v8(raw) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	if typeof(raw.get("stage", null)) != TYPE_STRING:
		return null
	var stage: String = str(raw["stage"])
	if not game_state.ONBOARDING_STAGES.has(stage):
		return null
	if typeof(raw.get("completed", null)) != TYPE_BOOL or typeof(raw.get("skipped", null)) != TYPE_BOOL:
		return null
	var completed: bool = bool(raw["completed"])
	var skipped: bool = bool(raw["skipped"])
	if completed and skipped:
		return null
	if (completed or skipped) and stage != "complete":
		return null
	return {
		"stage": stage,
		"completed": completed,
		"skipped": skipped,
	}

func _default_onboarding_state() -> Dictionary:
	return {
		"stage": "complete",
		"completed": true,
		"skipped": false,
	}

func _parse_ascension_section_v7(raw) -> Variant:
	if raw == null:
		return _default_ascension_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	if not _is_number(raw.get("main_tick", null)) or int(raw["main_tick"]) < 0:
		return null
	var raw_asc = raw.get("ascended", null)
	if typeof(raw_asc) != TYPE_DICTIONARY:
		return null
	var ascended_clean: Dictionary = {}
	for aid in raw_asc:
		if typeof(raw_asc[aid]) != TYPE_DICTIONARY:
			return null
		var ad: Dictionary = raw_asc[aid]
		if str(ad.get("ascended_id", "")) == "" or str(ad.get("ascended_id", "")) != str(aid):
			return null
		if typeof(ad.get("name", null)) != TYPE_STRING:
			return null
		if typeof(ad.get("origin_world_id", null)) != TYPE_STRING or typeof(ad.get("origin_character_id", null)) != TYPE_STRING:
			return null
		if not _is_number(ad.get("rank_coefficient", null)):
			return null
		if typeof(ad.get("combat_skills", null)) != TYPE_ARRAY:
			return null
		if typeof(ad.get("combat_stats", null)) != TYPE_DICTIONARY:
			return null
		if typeof(ad.get("memories", null)) != TYPE_ARRAY or typeof(ad.get("important_memories", null)) != TYPE_ARRAY:
			return null
		if typeof(ad.get("relationship_snapshot", null)) != TYPE_DICTIONARY or typeof(ad.get("personal_goals", null)) != TYPE_ARRAY:
			return null
		if not _is_number(ad.get("life_guard_charges", null)) or int(ad["life_guard_charges"]) < 0:
			return null
		if typeof(ad.get("portrait_spec", null)) != TYPE_DICTIONARY:
			return null
		ascended_clean[str(aid)] = ad.duplicate(true)
	var order = raw.get("ascended_order", [])
	if typeof(order) != TYPE_ARRAY:
		return null
	for oid in order:
		if typeof(oid) != TYPE_STRING or not ascended_clean.has(str(oid)):
			return null
	for key in ["candidates", "notified_eligible", "settlement_ids", "pending_gift_claim"]:
		if typeof(raw.get(key, {})) != TYPE_DICTIONARY:
			return null
	for key in ["invitations", "story_log", "arena_reports"]:
		if typeof(raw.get(key, [])) != TYPE_ARRAY:
			return null
	var formation = raw.get("formation", null)
	if typeof(formation) != TYPE_DICTIONARY:
		return null
	if typeof(formation.get("preset", null)) != TYPE_STRING:
		return null
	var slots = formation.get("slots", null)
	if typeof(slots) != TYPE_DICTIONARY:
		return null
	var seen_ids: Dictionary = {}
	for slot_id in ["front", "mid", "rear"]:
		if typeof(slots.get(slot_id, "")) != TYPE_STRING:
			return null
		var member_id: String = str(slots.get(slot_id, ""))
		if member_id != "":
			if not ascended_clean.has(member_id) or seen_ids.has(member_id):
				return null
			seen_ids[member_id] = true
	if typeof(raw.get("first_ascension_done", null)) != TYPE_BOOL:
		return null
	if not _is_number(raw.get("next_story_seq", null)) or int(raw["next_story_seq"]) < 0:
		return null
	return raw.duplicate(true)

func _default_ascension_state() -> Dictionary:
	return {
		"main_tick": 0, "candidates": {}, "notified_eligible": {}, "ascended": {}, "ascended_order": [],
		"invitations": [], "story_log": [], "settlement_ids": {},
		"formation": {"preset": "balanced", "slots": {"front": "", "mid": "", "rear": ""}},
		"arena_reports": [], "next_story_seq": 0, "first_ascension_done": false, "pending_gift_claim": {},
	}

func _parse_equipment_section_v7(raw) -> Variant:
	if raw == null:
		return {"instances": {}, "claimed_keys": {}, "next_seq": 0}
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var raw_inst = raw.get("instances", null)
	if typeof(raw_inst) != TYPE_DICTIONARY:
		return null
	var instances_clean: Dictionary = {}
	var seen_event_ids: Dictionary = {}
	for iid in raw_inst:
		if typeof(raw_inst[iid]) != TYPE_DICTIONARY:
			return null
		var inst: Dictionary = raw_inst[iid]
		if str(inst.get("instance_id", "")) != str(iid) or str(iid) == "":
			return null
		var def_id: String = str(inst.get("definition_id", ""))
		if def_id == "" or EquipmentManager.get_definition(def_id).is_empty():
			return null
		var loc: String = str(inst.get("location", ""))
		if not ["treasury", "equipped", "barrier", "carried"].has(loc):
			return null
		if typeof(inst.get("equipped_by", null)) != TYPE_STRING or typeof(inst.get("current_owner_id", null)) != TYPE_STRING:
			return null
		if loc == "equipped" and str(inst.get("equipped_by", "")) == "":
			return null
		if loc == "barrier" and str(inst.get("equipped_by", "")) != "barrier":
			return null
		if typeof(inst.get("history", null)) != TYPE_ARRAY or typeof(inst.get("passive_effects", null)) != TYPE_DICTIONARY or typeof(inst.get("active_triggers", null)) != TYPE_ARRAY:
			return null
		if typeof(inst.get("acquisition_event_id", null)) != TYPE_STRING:
			return null
		var ev_key: String = str(inst.get("acquisition_event_id", ""))
		if ev_key != "" and seen_event_ids.has(ev_key):
			return null  # 同一获取事件不得产生多个实例（唯一奖励只结算一次）
		if ev_key != "":
			seen_event_ids[ev_key] = str(iid)
		instances_clean[str(iid)] = inst.duplicate(true)
	var raw_claimed = raw.get("claimed_keys", null)
	if typeof(raw_claimed) != TYPE_DICTIONARY:
		return null
	for ck in raw_claimed:
		if typeof(raw_claimed[ck]) != TYPE_STRING or not instances_clean.has(str(raw_claimed[ck])):
			return null
		if not seen_event_ids.has(str(ck)) or seen_event_ids[str(ck)] != str(raw_claimed[ck]):
			return null
	if not _is_number(raw.get("next_seq", null)) or int(raw["next_seq"]) < 0:
		return null
	var seq: int = int(raw["next_seq"])
	for iid2 in instances_clean:
		var suffix: String = str(iid2).trim_prefix("equip_")
		if suffix.is_valid_int():
			seq = maxi(seq, int(suffix))
	return {"instances": instances_clean, "claimed_keys": (raw_claimed as Dictionary).duplicate(true), "next_seq": seq}

func _parse_invasion_section_v7(raw) -> Variant:
	if raw == null:
		return {"main_tick": 0, "campaigns": {}, "barrier": {}, "active_sims": {}, "active_meta": {}, "settlement_ids": {}, "battle_seq": 0, "logs": [], "fallen": {"records": []}, "battle_records": {}}
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	if not _is_number(raw.get("main_tick", null)) or int(raw["main_tick"]) < 0:
		return null
	var raw_camps = raw.get("campaigns", null)
	if typeof(raw_camps) != TYPE_DICTIONARY:
		return null
	var valid_states := ["locked", "warning", "preparation", "in_progress", "victory", "defeat", "recovery"]
	var camps_clean: Dictionary = {}
	for cid in raw_camps:
		if typeof(raw_camps[cid]) != TYPE_DICTIONARY:
			return null
		var c: Dictionary = raw_camps[cid]
		if str(c.get("id", "")) != str(cid):
			return null
		if not valid_states.has(str(c.get("state", ""))):
			return null
		for nk in ["attempts", "victories", "defeats"]:
			if not _is_number(c.get(nk, null)) or int(c[nk]) < 0:
				return null
		if typeof(c.get("defense_results", null)) != TYPE_ARRAY:
			return null
		camps_clean[str(cid)] = c.duplicate(true)
	var barrier = raw.get("barrier", null)
	if typeof(barrier) != TYPE_DICTIONARY or not _is_number(barrier.get("damage_taken", null)) or int(barrier["damage_taken"]) < 0:
		return null
	var active_sims = raw.get("active_sims", null)
	if typeof(active_sims) != TYPE_DICTIONARY:
		return null
	for bid in active_sims:
		if typeof(active_sims[bid]) != TYPE_DICTIONARY:
			return null
		var asim: Dictionary = active_sims[bid]
		if str(asim.get("battle_id", "")) != str(bid):
			return null
		if typeof(asim.get("combatants", null)) != TYPE_ARRAY or typeof(asim.get("result", null)) != TYPE_DICTIONARY:
			return null
		if typeof(asim.get("waves", [])) != TYPE_ARRAY or typeof(asim.get("wave_state", {})) != TYPE_DICTIONARY:
			return null
		if typeof(asim.get("rng_seed", null)) != TYPE_INT and not _is_number(asim.get("rng_seed", null)):
			return null
	var active_meta = raw.get("active_meta", {})
	if typeof(active_meta) != TYPE_DICTIONARY:
		return null
	for bid2 in active_sims:
		if not active_meta.has(bid2) or typeof(active_meta[bid2]) != TYPE_DICTIONARY:
			return null
	for key in ["settlement_ids", "battle_records"]:
		if typeof(raw.get(key, {})) != TYPE_DICTIONARY:
			return null
	if not _is_number(raw.get("battle_seq", null)) or int(raw["battle_seq"]) < 0:
		return null
	if typeof(raw.get("logs", [])) != TYPE_ARRAY:
		return null
	var fallen = raw.get("fallen", {})
	if typeof(fallen) != TYPE_DICTIONARY or typeof(fallen.get("records", [])) != TYPE_ARRAY:
		return null
	return raw.duplicate(true)

func _validate_candidate_round_v6(worlds_state: Dictionary, worlds_by_id: Dictionary) -> bool:
	var round_raw = worlds_state.get("candidate_round", {})
	if typeof(round_raw) != TYPE_DICTIONARY:
		return false
	var cand_ids: Dictionary = {}
	for w in worlds_state["candidate_instances"]:
		cand_ids[w.world_id] = true
	if not round_raw.is_empty():
		if round_raw.has("active") and typeof(round_raw.get("active", null)) != TYPE_BOOL:
			return false
		var active: bool = bool(round_raw.get("active", false))
		var ids = round_raw.get("world_ids", [])
		if typeof(ids) != TYPE_ARRAY:
			return false
		if ids.size() > 3:
			return false
		var seen: Dictionary = {}
		for raw_id in ids:
			if typeof(raw_id) != TYPE_STRING:
				return false
			var wid: String = str(raw_id)
			if seen.has(wid) or not cand_ids.has(wid):
				return false
			seen[wid] = true
		if active:
			if ids.is_empty():
				return false
			if bool(round_raw.get("has_mirror", false)) and ids.size() != 3:
				return false
		if round_raw.has("has_mirror") and typeof(round_raw.get("has_mirror", null)) != TYPE_BOOL:
			return false
		if round_raw.has("cost") and not _is_number(round_raw.get("cost", null)):
			return false
	var hist_raw = worlds_state.get("connection_history", [])
	if typeof(hist_raw) != TYPE_ARRAY:
		return false
	for entry in hist_raw:
		if typeof(entry) != TYPE_DICTIONARY:
			return false
		if typeof(entry.get("world_id", null)) != TYPE_STRING or str(entry.get("world_id", "")) == "":
			return false
	return true

func _parse_artifacts_v6(raw) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	if typeof(raw.get("owned", null)) != TYPE_DICTIONARY:
		return null
	if typeof(raw.get("history", null)) != TYPE_ARRAY:
		return null
	if typeof(raw.get("claimed_rewards", null)) != TYPE_DICTIONARY:
		return null
	if typeof(raw.get("completed_ruins", null)) != TYPE_DICTIONARY:
		return null
	var owned_clean: Dictionary = {}
	var valid_ids: Array = []
	for d in ArtifactManager.get_definitions():
		if typeof(d) == TYPE_DICTIONARY:
			valid_ids.append(str(d.get("artifact_id", "")))
	for aid_raw in raw["owned"].keys():
		var aid: String = str(aid_raw)
		if aid == "" or not valid_ids.has(aid):
			return null
		var rec = raw["owned"][aid_raw]
		if typeof(rec) != TYPE_DICTIONARY:
			return null
		if str(rec.get("artifact_id", aid)) != aid or not bool(rec.get("owned", true)):
			return null
		if typeof(rec.get("acquired_at", null)) != TYPE_STRING or typeof(rec.get("acquired_from", null)) != TYPE_STRING:
			return null
		if typeof(rec.get("acquisition_event_id", "")) != TYPE_STRING:
			return null
		owned_clean[aid] = rec.duplicate(true)
		owned_clean[aid]["artifact_id"] = aid
		owned_clean[aid]["owned"] = true
	var claims_clean: Dictionary = {}
	var reward_to_artifact: Dictionary = {}
	for rid_raw in raw["claimed_rewards"].keys():
		var rid: String = str(rid_raw)
		if rid == "":
			return null
		var crec = raw["claimed_rewards"][rid_raw]
		if typeof(crec) != TYPE_DICTIONARY:
			return null
		var caid: String = str(crec.get("artifact_id", ""))
		if not owned_clean.has(caid):
			return null
		if reward_to_artifact.has(caid):
			return null
		reward_to_artifact[caid] = rid
		claims_clean[rid] = crec.duplicate(true)
	if claims_clean.size() != owned_clean.size():
		return null
	var hist_clean: Array = []
	var hist_seen: Dictionary = {}
	for h in raw["history"]:
		if typeof(h) != TYPE_DICTIONARY:
			return null
		var haid: String = str(h.get("artifact_id", ""))
		if not owned_clean.has(haid):
			return null
		if typeof(h.get("acquired_at", null)) != TYPE_STRING or typeof(h.get("acquired_from", null)) != TYPE_STRING:
			return null
		var hkey: String = haid + "|" + str(h.get("acquired_at", "")) + "|" + str(h.get("acquisition_event_id", ""))
		if hist_seen.has(hkey):
			return null
		hist_seen[hkey] = true
		hist_clean.append(h.duplicate(true))
	var ruins_clean: Dictionary = {}
	for qid_raw in raw["completed_ruins"].keys():
		var qid: String = str(qid_raw)
		var rrec = raw["completed_ruins"][qid_raw]
		if qid == "" or typeof(rrec) != TYPE_DICTIONARY:
			return null
		ruins_clean[qid] = rrec.duplicate(true)
	return {"owned": owned_clean, "history": hist_clean, "claimed_rewards": claims_clean, "completed_ruins": ruins_clean}

## v4 存档：在 v3 基础上严格校验 0.5 新增字段/段（人物扩展、关系、势力、动态事件/剧情/决策、
## 玩家任务与预留、通讯、宿主请求、三层记忆、研发槽位快照等）。
func _parse_state_v4(data: Dictionary):
	return _parse_state_v3(data, true)

## v3 存档：基础字段 + 全部子系统段严格校验；任一段失败返回 {}（整份不替换）。
## strict_v4=true 时额外校验 0.5 新字段；v3 旧档迁移时 strict_v4=false（缺失字段由运行时补全）。
func _parse_state_v3(data: Dictionary, strict_v4: bool = false, include_v6: bool = false):
	var base: Dictionary = _parse_legacy_base(data)
	if base.is_empty():
		return {}
	if typeof(data.get("total_faith_earned", null)) != TYPE_FLOAT and typeof(data.get("total_faith_earned", null)) != TYPE_INT:
		return {}
	if typeof(data.get("first_faith_return_done", null)) != TYPE_BOOL:
		return {}
	var worlds_state = _parse_worlds_section(data.get("worlds", null), strict_v4, include_v6)
	if worlds_state == null:
		return {}
	var systems_state = _parse_systems_section(data.get("systems", null), strict_v4)
	if systems_state == null:
		return {}
	var quests_state = _parse_quests_section(data.get("quests", null), strict_v4)
	if quests_state == null:
		return {}
	var events_state = _parse_events_section(data.get("events", null))
	if events_state == null:
		return {}
	var main_line_state = _parse_main_line_section(data.get("main_line", null))
	if main_line_state == null:
		return {}
	if typeof(data.get("session_world_id", null)) != TYPE_STRING:
		return {}
	if not _validate_runtime_consistency(worlds_state, systems_state, quests_state):
		return {}
	base["total_faith_earned"] = maxi(0, int(data["total_faith_earned"]))
	base["first_faith_return_done"] = bool(data["first_faith_return_done"])
	base["worlds_state"] = worlds_state
	base["systems_state"] = systems_state
	base["quests_state"] = quests_state
	base["events_state"] = events_state
	base["main_line_state"] = main_line_state
	base["session_world_id"] = str(data["session_world_id"])
	base["onboarding_state"] = _default_onboarding_state()
	return base

## 为 v1 / v2 迁移结果补齐 v3 默认段（无已连接世界 / 无系统 / 无任务）。
func _enrich_migrated_state(base: Dictionary) -> Dictionary:
	base["total_faith_earned"] = maxi(0, int(base["faith"]))
	base["first_faith_return_done"] = false
	base["worlds_state"] = {
		"candidate_instances": [],
		"connected_instances": [],
		"next_world_seq": 1,
		"exploration_rng_state": "",
		"discovered_world_count": 0,
	}
	base["systems_state"] = {"instances": [], "next_system_seq": 1, "rng_state": ""}
	base["quests_state"] = {"quests": [], "settled_reward_ids": [], "next_quest_seq": 1}
	base["events_state"] = {"next_event_seq": 1, "main_events": []}
	base["main_line_state"] = {"completed": []}
	base["session_world_id"] = ""
	base["onboarding_state"] = _default_onboarding_state()
	return base

## v1 旧存档：缺少时间速度 / 组合进度字段时补默认值；建筑按新定义尺寸重新校验布局，
## 越界或重叠的实例自动挪到空位（不删除任何建筑，重复的信仰熔炉作为遗产实例保留）。
func _parse_state_v1(data: Dictionary) -> Dictionary:
	if not _is_number(data.get("faith", null)):
		return {}
	if not _is_number(data.get("tick_count", null)):
		return {}
	if not _is_number(data.get("tick_remaining_time", null)):
		return {}
	var raw_buildings = data.get("buildings", null)
	if typeof(raw_buildings) != TYPE_ARRAY:
		return {}

	# 旧存档允许未知字段、允许同类型多实例（例如多个信仰熔炉）
	var instances = _parse_buildings_array(raw_buildings, true)
	if instances == null:
		return {}

	# 按新定义尺寸修正占地并解决重叠 / 越界（移动而非删除）
	building_manager.resolve_layout_for_instances(instances)

	return {
		"faith": maxi(0, int(data["faith"])),
		"buildings": instances,
		"tick_count": maxi(0, int(data["tick_count"])),
		"tick_remaining_time": clampf(float(data["tick_remaining_time"]), 0.0, tick_manager.tick_interval),
		"time_speed": 1,
		"is_paused": false,
		"combo_tick_progress": 0,
		"next_instance_seq": _compute_next_seq(instances, data),
	}

## 解析 buildings 数组。返回 Array[BuildingInstance]；数据不合法返回 null。
func _parse_buildings_array(raw_buildings: Array, _allow_legacy: bool):
	var instances: Array[BuildingInstance] = []
	var seen_ids: Dictionary = {}
	for entry in raw_buildings:
		if typeof(entry) != TYPE_DICTIONARY:
			return null
		for field in REQUIRED_BUILDING_FIELDS:
			if not entry.has(field):
				return null
		if typeof(entry["instance_id"]) != TYPE_STRING or str(entry["instance_id"]) == "":
			return null
		if typeof(entry["building_id"]) != TYPE_STRING:
			return null
		if not _is_number(entry["building_level"]):
			return null
		var raw_pos = entry["grid_position"]
		if typeof(raw_pos) != TYPE_DICTIONARY:
			return null
		if not _is_number(raw_pos.get("x", null)) or not _is_number(raw_pos.get("y", null)):
			return null
		if typeof(entry["enabled"]) != TYPE_BOOL:
			return null
		if entry.has("construction_state") and typeof(entry["construction_state"]) != TYPE_STRING:
			return null

		var inst := BuildingInstance.from_dict(entry)
		var def: BuildingDefinition = building_manager.get_definition(inst.building_id)
		if def == null:
			push_warning("[SaveManager] 存档包含未知建筑 ID：%s" % inst.building_id)
			return null
		if inst.level < 1:
			return null
		# 占地尺寸与视觉引用以当前定义为准
		inst.size = def.size
		if inst.visual_ref == "":
			inst.visual_ref = def.visual_ref
		if seen_ids.has(inst.instance_id):
			push_warning("[SaveManager] 存档存在重复实例 ID：%s" % inst.instance_id)
			return null
		seen_ids[inst.instance_id] = true
		instances.append(inst)
	return instances

# ---------------------------------------------------------------------------
# v3 子段解析（返回 Dictionary；校验失败返回 null）
# ---------------------------------------------------------------------------

func _parse_worlds_section(raw, strict_v4: bool = false, include_v6: bool = false) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var cand_raw = raw.get("candidates", null)
	var conn_raw = raw.get("connected", null)
	if typeof(cand_raw) != TYPE_ARRAY or typeof(conn_raw) != TYPE_ARRAY:
		return null
	if not _is_number(raw.get("next_world_seq", null)):
		return null
	if typeof(raw.get("exploration_rng_state", null)) != TYPE_STRING:
		return null
	if not _is_number(raw.get("discovered_world_count", null)):
		return null
	var candidate_instances: Array[WorldInstance] = []
	var connected_instances: Array[WorldInstance] = []
	var archived_instances: Array[WorldInstance] = []
	var seen_ids: Dictionary = {}
	for pair in [["candidates", cand_raw, false], ["connected", conn_raw, true]]:
		var is_connected: bool = bool(pair[2])
		for entry in pair[1]:
			var parsed = _parse_world_entry(entry, is_connected, strict_v4)
			if parsed == null:
				return null
			var world: WorldInstance = parsed
			if seen_ids.has(world.world_id):
				return null
			seen_ids[world.world_id] = true
			if is_connected:
				connected_instances.append(world)
			else:
				candidate_instances.append(world)
	var candidate_round: Dictionary = {}
	var connection_history: Array = []
	if include_v6:
		var archived_raw = raw.get("archived", null)
		if typeof(archived_raw) != TYPE_ARRAY:
			return null
		for entry_a in archived_raw:
			var parsed_a = _parse_world_entry(entry_a, false, strict_v4, true)
			if parsed_a == null:
				return null
			var aw: WorldInstance = parsed_a
			if seen_ids.has(aw.world_id):
				return null
			seen_ids[aw.world_id] = true
			archived_instances.append(aw)
		var round_raw = raw.get("candidate_round", null)
		if typeof(round_raw) != TYPE_DICTIONARY:
			return null
		candidate_round = (round_raw as Dictionary).duplicate(true)
		var hist_raw = raw.get("connection_history", null)
		if typeof(hist_raw) != TYPE_ARRAY:
			return null
		connection_history = (hist_raw as Array).duplicate(true)
	return {
		"candidate_instances": candidate_instances,
		"connected_instances": connected_instances,
		"archived_instances": archived_instances,
		"candidate_round": candidate_round,
		"connection_history": connection_history,
		"next_world_seq": maxi(1, int(raw["next_world_seq"])),
		"exploration_rng_state": str(raw["exploration_rng_state"]),
		"discovered_world_count": maxi(0, int(raw["discovered_world_count"])),
	}

func _valid_pending_encounter(world: WorldInstance) -> bool:
	if not world.world_flags.has("danger"):
		return true
	var p = world.world_flags.danger
	if not p is Dictionary:
		return false
	for key in ["id", "hero", "foe", "system"]:
		if not p.get(key) is String or p[key].is_empty():
			return false
	var hero := world.get_character(p.hero)
	var foe := world.get_character(p.foe)
	if hero == null or foe == null or hero == foe or not hero.alive or not foe.alive or hero.system_id != p.system:
		return false
	if world.settled_battle_ids.has("settle_" + p.id):
		return false
	if not p.has("finished"):
		return p.get("source") is Dictionary and p.source.get("type") == "death_encounter" and str(p.get("seed", "")).is_valid_int()
	var state = p.finished
	if not state is Dictionary or not p.get("info") is Dictionary or p.info.get("battle_id") != p.id:
		return false
	if state.get("battle_id") != p.id or state.get("world_id") != world.world_id or state.get("settled", true):
		return false
	if not state.get("source") is Dictionary or state.source.get("aid_host") != p.hero or state.source.get("type") != "death_encounter":
		return false
	if not state.get("result") is Dictionary or state.result.get("loser_id") != p.hero or state.result.get("winner_id") != p.foe:
		return false
	if not state.get("combatants") is Array or state.combatants.size() != 2:
		return false
	var ids := [p.hero, p.foe]
	for actor in state.combatants:
		if not actor is Dictionary or not ids.has(actor.get("character_id")):
			return false
		ids.erase(actor.character_id)
	return ids.is_empty()

func _parse_world_entry(entry, expect_connected: bool, strict_v4: bool = false, is_archived: bool = false) -> Variant:
	if typeof(entry) != TYPE_DICTIONARY:
		return null
	var world_id: String = str(entry.get("world_id", ""))
	if world_id == "":
		return null
	if strict_v4 and not _validate_world_v4_fields(entry):
		return null
	var template_id: String = str(entry.get("template_id", ""))
	if world_manager.get_definition(template_id) == null:
		push_warning("[SaveManager] 存档世界引用了未知模板：%s" % template_id)
		return null
	if typeof(entry.get("name", null)) != TYPE_STRING or str(entry.get("name", "")) == "":
		return null
	if not _is_number(entry.get("stars", null)) or int(entry["stars"]) < 1:
		return null
	if typeof(entry.get("world_flags", null)) != TYPE_DICTIONARY:
		return null
	var world_state: String = str(entry["world_flags"].get("world_state", "normal"))
	if not VALID_WORLD_STATES.has(world_state):
		return null
	if is_archived and world_state != "collapsed":
		return null
	if not _is_number(entry.get("world_time", null)) or int(entry["world_time"]) < 0:
		return null
	var connection_state: String = str(entry.get("connection_state", ""))
	if is_archived:
		if connection_state != "archived":
			return null
	elif expect_connected:
		if connection_state != "connected":
			return null
	else:
		if connection_state != "candidate":
			return null
	var interaction_mode: String = str(entry.get("interaction_mode", "observing"))
	if not ["observing", "interactive"].has(interaction_mode):
		return null
	if (is_archived or not expect_connected) and interaction_mode != "observing":
		return null
	if typeof(entry.get("regions", null)) != TYPE_ARRAY or (entry["regions"] as Array).is_empty():
		return null
	if typeof(entry.get("factions", null)) != TYPE_ARRAY:
		return null
	if typeof(entry.get("characters", null)) != TYPE_ARRAY:
		return null
	if typeof(entry.get("deployed_system_ids", null)) != TYPE_ARRAY:
		return null
	if typeof(entry.get("event_history", null)) != TYPE_ARRAY:
		return null
	if entry.has("corruption_state") and typeof(entry.get("corruption_state", null)) != TYPE_DICTIONARY:
		return null
	if typeof(entry.get("rng_state", null)) != TYPE_STRING:
		return null
	if typeof(entry.get("candidate_host_ids", null)) != TYPE_ARRAY:
		return null
	if not _is_number(entry.get("faith_contribution", null)) or int(entry["faith_contribution"]) < 0:
		return null
	var world := WorldInstance.from_dict(entry)
	if not _valid_pending_encounter(world):
		return null
	var pending: Dictionary = world.world_flags.get("danger", {})
	if not pending.is_empty():
		for cid in [pending.hero, pending.foe]:
			var participant := world.get_character(cid)
			participant.in_battle = true
			participant.in_battle_id = pending.id
	# 人物完整性：ID 唯一、位置有效、候选宿主真实存在
	var char_ids: Dictionary = {}
	var region_ids: Dictionary = {}
	for region in world.regions:
		if typeof(region) == TYPE_DICTIONARY:
			region_ids[str(region.get("region_id", ""))] = true
	for c in world.characters:
		if not (c is CharacterInstance) or c.character_id == "" or char_ids.has(c.character_id):
			return null
		if not region_ids.has(c.location_id):
			return null
		if c.health < 0 or c.health > 100 or c.realm < 0:
			return null
		char_ids[c.character_id] = true
	if char_ids.is_empty():
		return null
	for cid in world.candidate_host_ids:
		if not char_ids.has(str(cid)):
			return null
	if strict_v4 and not _validate_world_v4_extras(entry, world, char_ids):
		return null
	return world

## v4 世界级 0.5 新增字段类型校验。
func _validate_world_v4_fields(entry: Dictionary) -> bool:
	for key in ["faction_states", "dynamic_event_state", "story_state", "decisions"]:
		if typeof(entry.get(key, null)) != TYPE_DICTIONARY:
			return false
	for key in ["decision_order", "system_communications", "host_requests"]:
		if typeof(entry.get(key, null)) != TYPE_ARRAY:
			return false
	if not _is_number(entry.get("next_decision_seq", null)):
		return false
	var raw_chars = entry.get("characters", [])
	if typeof(raw_chars) != TYPE_ARRAY:
		return false
	for raw_c in raw_chars:
		if typeof(raw_c) != TYPE_DICTIONARY:
			return false
		if not _validate_v4_character_raw(raw_c):
			return false
	return true

func _validate_v4_character_raw(c: Dictionary) -> bool:
	var help = c.get("divine_help", {})
	if not help is Dictionary:
		return false
	for key in help:
		if not (help[key] is int or help[key] is float) or help[key] < 0 or help[key] != floor(help[key]):
			return false
		if key in ["attack", "defense", "health"] and help[key] > 10:
			return false
	if not _is_number(c.get("birth_world_day", null)) or not _is_number(c.get("lifespan", null)):
		return false
	if typeof(c.get("life_stage", null)) != TYPE_STRING:
		return false
	for key in ["personality_traits", "values", "emotional_state", "needs", "action_cooldowns", "relations"]:
		if typeof(c.get(key, null)) != TYPE_DICTIONARY:
			return false
	for key in ["short_term_goals", "long_term_goals", "known_characters", "relationship_ids", "personal_history", "memory_ids", "decision_history", "important_memories"]:
		if typeof(c.get(key, null)) != TYPE_ARRAY:
			return false
	if typeof(c.get("life_summary", null)) != TYPE_STRING:
		return false
	if not _is_number(c.get("reputation", null)) or typeof(c.get("social_status", null)) != TYPE_STRING:
		return false
	if typeof(c.get("current_action", null)) != TYPE_STRING or not _is_number(c.get("action_duration", null)):
		return false
	for imp in c.get("important_memories", []):
		if typeof(imp) != TYPE_DICTIONARY:
			return false
		if str(imp.get("event_id", "")) == "" or not _is_number(imp.get("importance", null)):
			return false
	for rid in c.get("relations", {}).keys():
		var rec = c["relations"][rid]
		if typeof(rec) != TYPE_DICTIONARY:
			return false
		if not _is_number(rec.get("affection", null)) or typeof(rec.get("relationship_tags", null)) != TYPE_ARRAY:
			return false
	return true

## v4 世界内 0.5 运行时数据校验：决策引用、通讯/请求结构、势力状态结构。
func _validate_world_v4_extras(entry: Dictionary, world: WorldInstance, char_ids: Dictionary) -> bool:
	var decisions: Dictionary = entry["decisions"]
	var order: Array = entry["decision_order"]
	var seen_dec: Dictionary = {}
	for did_raw in order:
		if typeof(did_raw) != TYPE_STRING:
			return false
		var did: String = str(did_raw)
		if seen_dec.has(did) or not decisions.has(did):
			return false
		seen_dec[did] = true
		var d = decisions[did]
		if typeof(d) != TYPE_DICTIONARY:
			return false
		if str(d.get("decision_id", "")) != did or str(d.get("world_id", "")) != world.world_id:
			return false
		if not VALID_DECISION_STATES.has(str(d.get("state", ""))):
			return false
		if not char_ids.has(str(d.get("character_id", ""))):
			return false
		if typeof(d.get("legal_actions", null)) != TYPE_ARRAY:
			return false
		if typeof(d.get("chosen_action", null)) != TYPE_STRING or typeof(d.get("source", null)) != TYPE_STRING:
			return false
		if not _is_number(d.get("state_revision", null)) or not _is_number(d.get("created_day", null)):
			return false
	for cid in decisions.keys():
		if not seen_dec.has(str(cid)):
			return false
	for raw_comm in entry["system_communications"]:
		if typeof(raw_comm) != TYPE_DICTIONARY:
			return false
		if not _is_number(raw_comm.get("day", null)) or typeof(raw_comm.get("speaker", null)) != TYPE_STRING or typeof(raw_comm.get("text", null)) != TYPE_STRING or typeof(raw_comm.get("kind", null)) != TYPE_STRING:
			return false
	var req_ids: Dictionary = {}
	for raw_req in entry["host_requests"]:
		if typeof(raw_req) != TYPE_DICTIONARY:
			return false
		var rid := str(raw_req.get("request_id", ""))
		if rid == "" or req_ids.has(rid):
			return false
		req_ids[rid] = true
		if not char_ids.has(str(raw_req.get("host_id", ""))) or typeof(raw_req.get("status", null)) != TYPE_STRING or typeof(raw_req.get("text", null)) != TYPE_STRING:
			return false
	for fid in entry["faction_states"].keys():
		if typeof(entry["faction_states"][fid]) != TYPE_DICTIONARY:
			return false
	return true

## v5 世界级 0.6 新字段类型与人物战斗字段校验。
func _validate_world_v5_raw(entry: Dictionary, is_connected: bool, is_archived: bool = false) -> bool:
	if typeof(entry.get("competition_tag", null)) != TYPE_STRING:
		return false
	for key in ["suppliers", "competitor_systems", "competitors", "competition_state", "active_battle"]:
		if typeof(entry.get(key, null)) != TYPE_DICTIONARY:
			return false
	for key in ["battle_history", "settled_battle_ids"]:
		if typeof(entry.get(key, null)) != TYPE_ARRAY:
			return false
	if not _is_number(entry.get("next_battle_seq", null)) or int(entry["next_battle_seq"]) < 0:
		return false
	for raw_c in entry.get("characters", []):
		if typeof(raw_c) != TYPE_DICTIONARY:
			return false
		if typeof(raw_c.get("combat_school", null)) != TYPE_STRING:
			return false
		for akey in ["combat_skills", "known_systems", "competitor_growth_history", "competitor_quests"]:
			if typeof(raw_c.get(akey, null)) != TYPE_ARRAY:
				return false
		for dkey in ["equipment", "combat_affix_charges"]:
			if typeof(raw_c.get(dkey, null)) != TYPE_DICTIONARY:
				return false
		if typeof(raw_c.get("is_competitor", null)) != TYPE_BOOL:
			return false
		if typeof(raw_c.get("supplier_id", null)) != TYPE_STRING:
			return false
	if not is_connected and not is_archived:
		# 候选世界允许存在竞争宿主（其独立系统随世界保存），但不允许玩家已投放系统
		if not (entry.get("deployed_system_ids", []) as Array).is_empty():
			return false
	return true

## v6 世界级 0.7 新增字段校验（星级/飞升/污染/情报/人物污染字段）。
func _validate_world_v6_raw(entry: Dictionary, world: WorldInstance, is_connected: bool, is_archived: bool) -> bool:
	var stars: int = int(entry.get("stars", 0))
	if stars < 1 or stars > 6:
		return false
	if typeof(entry.get("star_config_id", null)) != TYPE_STRING or str(entry.get("star_config_id", "")) != StarConfig.id_for(stars):
		return false
	var asc = entry.get("ascension_state", null)
	if typeof(asc) != TYPE_DICTIONARY:
		return false
	for akey in ["qualified_ids", "ranks"]:
		if typeof(asc.get(akey, null)) != TYPE_ARRAY and typeof(asc.get(akey, null)) != TYPE_DICTIONARY:
			return false
	if typeof(asc.get("qualified_ids", [])) != TYPE_ARRAY or typeof(asc.get("ranks", {})) != TYPE_DICTIONARY:
		return false
	if not _is_number(asc.get("updated_day", null)):
		return false
	var all_char_ids: Dictionary = {}
	for c in world.characters:
		all_char_ids[c.character_id] = true
	for qid in asc.get("qualified_ids", []):
		if typeof(qid) != TYPE_STRING or not all_char_ids.has(str(qid)):
			return false
	for rk in asc.get("ranks", {}).keys():
		if typeof(asc["ranks"][rk]) != TYPE_STRING:
			return false
	var intel = entry.get("intel_state", null)
	if typeof(intel) != TYPE_DICTIONARY:
		return false
	if typeof(intel.get("_v", null)) != TYPE_INT and not _is_number(intel.get("_v", null)):
		return false
	if typeof(intel.get("deep_unlocked", null)) != TYPE_BOOL:
		return false
	for ikey in ["basic", "major_factions", "faction_relations", "controlled_regions", "observed_strong", "identified_hosts", "world_corruption", "discovered_polluted_regions", "corrupted_strong_clues", "special_opportunities"]:
		if typeof(intel.get(ikey, null)) != TYPE_DICTIONARY:
			return false
	if typeof(intel.get("anomaly_signs", null)) != TYPE_ARRAY:
		return false
	# 深层情报隔离：未解锁时不得携带深层真实数据（防止读档绕过圣天眼）
	if not bool(intel.get("deep_unlocked", false)):
		for deep_key in ["major_factions", "faction_relations", "controlled_regions", "observed_strong", "identified_hosts", "discovered_polluted_regions", "corrupted_strong_clues", "special_opportunities"]:
			if not (intel.get(deep_key, {}) as Dictionary).is_empty():
				return false
		var wc_locked: Dictionary = intel.get("world_corruption", {})
		if bool(wc_locked.get("known", false)) and int(wc_locked.get("stage", 0)) > 0:
			return false
	# 人物污染字段
	for raw_c in entry.get("characters", []):
		if typeof(raw_c) != TYPE_DICTIONARY:
			return false
		if not _is_number(raw_c.get("corruption_value", null)) or float(raw_c["corruption_value"]) < 0.0 or float(raw_c["corruption_value"]) > 100.0:
			return false
		if not _is_number(raw_c.get("corruption_stage", null)) or int(raw_c["corruption_stage"]) < 0 or int(raw_c["corruption_stage"]) > 5:
			return false
		if typeof(raw_c.get("corruption_source_id", null)) != TYPE_STRING:
			return false
		for nkey in ["corruption_resistance", "consciousness"]:
			if not _is_number(raw_c.get(nkey, null)):
				return false
		for dkey2 in ["corrupted_traits"]:
			if typeof(raw_c.get(dkey2, null)) != TYPE_DICTIONARY:
				return false
		for akey2 in ["corrupted_skills", "corruption_history"]:
			if typeof(raw_c.get(akey2, null)) != TYPE_ARRAY:
				return false
		for skey in ["original_alignment", "purification_state", "ascension_rank"]:
			if typeof(raw_c.get(skey, null)) != TYPE_STRING:
				return false
		for bkey in ["ascension_eligible", "demon_fallen", "system_suspended", "host_corruption_refused_advice"]:
			if typeof(raw_c.get(bkey, null)) != TYPE_BOOL:
				return false
	# 世界污染状态结构、索引、结局与事件结算 ID
	if not _validate_corruption_state_v6(entry, world, all_char_ids):
		return false
	# 归档世界的污染结局必须为 collapsed 且世界状态已崩溃
	if is_archived:
		var cst: Dictionary = entry["corruption_state"]
		if str(cst.get("world_outcome", "")) != "collapsed":
			return false
	if not is_connected and not is_archived:
		if not (entry.get("deployed_system_ids", []) as Array).is_empty():
			return false
		if str(entry["world_flags"].get("world_state", "normal")) == "collapsed":
			return false
	return true

func _validate_corruption_state_v6(entry: Dictionary, world: WorldInstance, all_char_ids: Dictionary) -> bool:
	var cst = entry.get("corruption_state", null)
	if typeof(cst) != TYPE_DICTIONARY:
		return false
	if not _is_number(cst.get("corruption_value", null)) or float(cst["corruption_value"]) < 0.0 or float(cst["corruption_value"]) > 100.0:
		return false
	if not _is_number(cst.get("corruption_stage", null)) or int(cst["corruption_stage"]) < 0 or int(cst["corruption_stage"]) > 5:
		return false
	for akey in ["active_sources", "sealed_sources", "purification_arrays", "change_log", "response_log", "settled_event_ids", "endings_history"]:
		if typeof(cst.get(akey, null)) != TYPE_ARRAY:
			return false
	for dkey in ["corrupted_regions", "corrupted_characters", "discovered_sources", "endings", "purification_quest", "rescue_interface"]:
		if typeof(cst.get(dkey, null)) != TYPE_DICTIONARY:
			return false
	for nkey in ["purification_progress", "resistance_strength", "last_update_day"]:
		if not _is_number(cst.get(nkey, null)):
			return false
	for skey in ["crisis_state", "world_outcome", "host_outcome", "host_tracking_id", "rng_state"]:
		if typeof(cst.get(skey, null)) != TYPE_STRING:
			return false
	if typeof(cst.get("warning_issued", null)) != TYPE_BOOL:
		return false
	if typeof(cst.get("story", null)) != TYPE_DICTIONARY:
		return false
	var valid_world_endings: Array = CorruptionManager.get_config().get("world_endings", [])
	var valid_host_endings: Array = CorruptionManager.get_config().get("host_endings", [])
	var wo: String = str(cst.get("world_outcome", ""))
	if wo != "" and not valid_world_endings.has(wo):
		return false
	var ho: String = str(cst.get("host_outcome", ""))
	if ho != "" and not valid_host_endings.has(ho):
		return false
	# 污染源：ID 唯一、分离 active/sealed、区域真实存在
	var region_ids: Dictionary = {}
	for r in world.regions:
		if typeof(r) == TYPE_DICTIONARY:
			region_ids[str(r.get("region_id", ""))] = true
	var seen_src: Dictionary = {}
	for group in [cst["active_sources"], cst["sealed_sources"]]:
		for raw_s in group:
			if typeof(raw_s) != TYPE_DICTIONARY:
				return false
			var sid: String = str(raw_s.get("source_id", ""))
			if sid == "" or seen_src.has(sid):
				return false
			seen_src[sid] = true
			if typeof(raw_s.get("source_type", null)) != TYPE_STRING:
				return false
			if typeof(raw_s.get("region_id", null)) != TYPE_STRING or not region_ids.has(str(raw_s["region_id"])):
				return false
			if not _is_number(raw_s.get("strength", null)) or float(raw_s["strength"]) <= 0.0:
				return false
			if typeof(raw_s.get("active", null)) != TYPE_BOOL or typeof(raw_s.get("sealed", null)) != TYPE_BOOL:
				return false
			if not _is_number(raw_s.get("next_update_day", null)):
				return false
			if typeof(raw_s.get("purification_requirements", null)) != TYPE_DICTIONARY:
				return false
	# active 与 sealed 不能同时成立
	for raw_a in cst["active_sources"]:
		if not bool(raw_a.get("active", true)) or bool(raw_a.get("sealed", false)):
			return false
	for raw_z in cst["sealed_sources"]:
		if bool(raw_z.get("active", true)) or not bool(raw_z.get("sealed", false)):
			return false
	var regs: Dictionary = cst["corrupted_regions"]
	for rid in regs.keys():
		if not region_ids.has(str(rid)) or typeof(regs[rid]) != TYPE_DICTIONARY:
			return false
		var rc: Dictionary = regs[rid]
		if str(rc.get("region_id", rid)) != str(rid):
			return false
		if not _is_number(rc.get("value", null)) or float(rc["value"]) < 0.0 or float(rc["value"]) > 100.0:
			return false
		if typeof(rc.get("source_ids", null)) != TYPE_ARRAY:
			return false
		for rsid in rc.get("source_ids", []):
			if typeof(rsid) != TYPE_STRING:
				return false
	var cc: Dictionary = cst["corrupted_characters"]
	for cid in cc.keys():
		if not all_char_ids.has(str(cid)) or typeof(cc[cid]) != TYPE_DICTIONARY:
			return false
		var cchar: Dictionary = cc[cid]
		if not _is_number(cchar.get("value", null)) or float(cchar["value"]) < 0.0 or float(cchar["value"]) > 100.0:
			return false
		if not _is_number(cchar.get("stage", null)) or int(cchar["stage"]) < 0 or int(cchar["stage"]) > 5:
			return false
	# 事件结算 ID 去重、均为字符串
	var settled: Dictionary = {}
	for eid in cst["settled_event_ids"]:
		if typeof(eid) != TYPE_STRING or str(eid) == "" or settled.has(str(eid)):
			return false
		settled[str(eid)] = true
	# 污染任务结构
	var pq: Dictionary = cst["purification_quest"]
	if not pq.is_empty():
		if typeof(pq.get("quest_id", null)) != TYPE_STRING or str(pq.get("quest_id", "")) == "":
			return false
		if not _is_number(pq.get("target_value", null)) or not _is_number(pq.get("start_value", null)):
			return false
		if typeof(pq.get("status", null)) != TYPE_STRING or typeof(pq.get("host_id", null)) != TYPE_STRING:
			return false
		if str(pq["host_id"]) != "" and not all_char_ids.has(str(pq["host_id"])):
			return false
	# 结局记录
	for ekey in cst["endings"].keys():
		if typeof(cst["endings"][ekey]) != TYPE_STRING:
			return false
	# 改变日志对象数组
	for ch in cst["change_log"]:
		if typeof(ch) != TYPE_DICTIONARY or not _is_number(ch.get("day", null)) or not _is_number(ch.get("delta", null)):
			return false
		if typeof(ch.get("reason", null)) != TYPE_STRING:
			return false
	return true

## v5 世界运行时校验：供应商/竞争宿主/独立系统/机缘/唯一物品/进行中战斗/已结算 ID 全自洽。
func _validate_world_v5_extras(entry: Dictionary, world: WorldInstance) -> bool:
	var suppliers: Dictionary = entry["suppliers"]
	var csystems: Dictionary = entry["competitor_systems"]
	var competitors: Dictionary = entry["competitors"]
	var claim_ids: Dictionary = {}
	var cstate: Dictionary = entry["competition_state"]
	var unique_claims = cstate.get("unique_claims", {})
	if typeof(unique_claims) != TYPE_DICTIONARY:
		return false
	for iid in unique_claims:
		var claim = unique_claims[iid]
		if typeof(claim) != TYPE_DICTIONARY:
			return false
		if str(claim.get("unique_item_id", "")) == "":
			return false
		var holder_id: String = str(claim.get("claimed_by", ""))
		if holder_id != "" and world.get_character(holder_id) == null:
			return false
		if claim_ids.has(str(iid)):
			return false
		claim_ids[str(iid)] = true
	for sid in suppliers:
		var raw_sup = suppliers[sid]
		if typeof(raw_sup) != TYPE_DICTIONARY or str(raw_sup.get("supplier_id", "")) != str(sid):
			return false
		if typeof(raw_sup.get("deployed_system_ids", null)) != TYPE_ARRAY or typeof(raw_sup.get("known_world_ids", null)) != TYPE_ARRAY:
			return false
	for csid in csystems:
		var raw_sys = csystems[csid]
		if typeof(raw_sys) != TYPE_DICTIONARY:
			return false
		if str(raw_sys.get("system_id", "")) != str(csid):
			return false
		if not bool(raw_sys.get("is_competitor", false)):
			return false
		if system_manager.get_system_definition(str(raw_sys.get("system_type_id", ""))).is_empty():
			return false
		if str(raw_sys.get("owner_supplier_id", "")) == "":
			return false
		if not VALID_DEPLOYMENT_STATES.has(str(raw_sys.get("deployment_state", ""))):
			return false
		var sup = suppliers.get(str(raw_sys.get("owner_supplier_id", "")), null)
		if sup == null:
			return false
		# 竞争系统不得进入玩家全局系统管理器列表（只随世界保存）
	for cid in competitors:
		if not (competitors[cid] is Dictionary):
			return false
		if world.get_character(str(cid)) == null:
			return false
	for c in world.characters:
		if not (c is CharacterInstance):
			return false
		if c.is_competitor:
			if c.supplier_id == "" or not suppliers.has(c.supplier_id):
				return false
			if c.system_id == "" or not csystems.has(c.system_id):
				return false
			if not competitors.has(c.character_id):
				return false
			var raw_csys: Dictionary = csystems[c.system_id]
			if str(raw_csys.get("bound_host_id", "")) != c.character_id:
				return false
		else:
			if c.system_id != "" and csystems.has(c.system_id):
				return false
	# 战斗历史与结算 ID：ID 唯一、引用战斗存在、回放只读字段存在
	var hist_ids: Dictionary = {}
	for rec in world.battle_history:
		if typeof(rec) != TYPE_DICTIONARY:
			return false
		var bid: String = str(rec.get("battle_id", ""))
		if bid == "" or hist_ids.has(bid):
			return false
		hist_ids[bid] = true
		if typeof(rec.get("final_result", null)) != TYPE_DICTIONARY:
			return false
		if not bool(rec.get("read_only", false)) or not bool(rec.get("settled", false)):
			return false
		if str(rec.get("record_type", "full")) == "full":
			if typeof(rec.get("battle_log", null)) != TYPE_ARRAY or typeof(rec.get("actions", null)) != TYPE_ARRAY:
				return false
		elif typeof(rec.get("summary", null)) != TYPE_STRING:
			return false
	var settled_seen: Dictionary = {}
	for sid_raw in world.settled_battle_ids:
		var sid: String = str(sid_raw)
		if sid == "" or settled_seen.has(sid):
			return false
		settled_seen[sid] = true
	# 战报历史只保留最近记录，结算 ID 用于永久去重，允许早于历史窗口。
	# 反向要求每条仍在历史中的战斗都能找到结算 ID，避免携带未结算战报。
	for recorded_bid in hist_ids.keys():
		if not settled_seen.has("settle_" + str(recorded_bid)) and not settled_seen.has(str(recorded_bid)):
			return false
	# 进行中的战斗：必须含完整步进状态；参战者存在且未被提前结算
	if not world.active_battle.is_empty():
		var ab: Dictionary = world.active_battle
		var abid: String = str(ab.get("battle_id", ""))
		if abid == "" or hist_ids.has(abid) or settled_seen.has("settle_" + abid):
			return false
		if str(ab.get("state", "")) != "running":
			return false
		if typeof(ab.get("combatants", null)) != TYPE_ARRAY or (ab.get("combatants", []) as Array).size() < 2:
			return false
		if not _is_number(ab.get("timestep", null)) or float(ab["timestep"]) <= 0.0:
			return false
		if typeof(ab.get("projectiles", null)) != TYPE_DICTIONARY:
			return false
		if typeof(ab.get("zones", null)) != TYPE_ARRAY:
			return false
		for raw_cs in ab.get("combatants", []):
			if typeof(raw_cs) != TYPE_DICTIONARY:
				return false
			var cid2: String = str(raw_cs.get("character_id", ""))
			if world.get_character(cid2) == null:
				return false
			var raw_pos = raw_cs.get("position", {})
			if not _is_number(raw_cs.get("current_hp", null)) or typeof(raw_pos) != TYPE_DICTIONARY or not _is_number(raw_pos.get("x", null)):
				return false
	return true

func _parse_systems_section(raw, strict_v4: bool = false) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var raw_systems = raw.get("systems", null)
	if typeof(raw_systems) != TYPE_ARRAY:
		return null
	if not _is_number(raw.get("next_system_seq", null)):
		return null
	if typeof(raw.get("rng_state", null)) != TYPE_STRING:
		return null
	var instances: Array[SystemInstance] = []
	var seen_ids: Dictionary = {}
	for entry in raw_systems:
		if typeof(entry) != TYPE_DICTIONARY:
			return null
		var system := SystemInstance.from_dict(entry)
		if system.system_id == "" or seen_ids.has(system.system_id):
			return null
		if system_manager.get_system_definition(system.system_type_id).is_empty():
			push_warning("[SaveManager] 存档包含未知系统类型：%s" % system.system_type_id)
			return null
		if not VALID_RESEARCH_STATES.has(system.research_state):
			return null
		if not VALID_DEPLOYMENT_STATES.has(system.deployment_state):
			return null
		if system.research_total_ticks < 0 or system.research_ticks_remaining < 0:
			return null
		if system.research_ticks_remaining > system.research_total_ticks and system.is_researching():
			return null
		if system.is_researching() and system.is_bound():
			return null
		if system.is_bound() and (system.bound_host_id == "" or system.bound_world_id == ""):
			return null
		if not system.is_bound() and (system.bound_host_id != "" or system.bound_world_id != ""):
			return null
		# 词条去重且必须来自该系统的可用词条池
		var allowed_affixes = system_manager.get_available_affix_ids(system.system_type_id)
		var seen_affixes: Dictionary = {}
		for a in system.affixes:
			var aid: String = str(a)
			if seen_affixes.has(aid) or not allowed_affixes.has(aid):
				return null
			seen_affixes[aid] = true
		if strict_v4 and not _is_number(entry.get("research_slot_count", null)):
			return null
		if system.research_slot_count < -1:
			return null
		seen_ids[system.system_id] = true
		instances.append(system)
	return {
		"instances": instances,
		"next_system_seq": maxi(1, int(raw["next_system_seq"])),
		"rng_state": str(raw["rng_state"]),
	}

func _parse_quests_section(raw, strict_v4: bool = false) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var raw_quests = raw.get("quests", null)
	var raw_settled = raw.get("settled_reward_ids", null)
	if typeof(raw_quests) != TYPE_ARRAY or typeof(raw_settled) != TYPE_ARRAY:
		return null
	if not _is_number(raw.get("next_quest_seq", null)):
		return null
	var quests: Array = []
	var settled: Array = []
	var seen_ids: Dictionary = {}
	for raw_q in raw_quests:
		if typeof(raw_q) != TYPE_DICTIONARY:
			return null
		var qiid: String = str(raw_q.get("quest_instance_id", ""))
		if qiid == "" or seen_ids.has(qiid):
			return null
		var qid: String = str(raw_q.get("quest_id", ""))
		if qid == "":
			return null
		var source: String = str(raw_q.get("source", "system_auto"))
		if not VALID_QUEST_SOURCES.has(source):
			return null
		var qstate: String = str(raw_q.get("state", ""))
		if strict_v4:
			if not VALID_QUEST_STATES_V4.has(qstate):
				return null
		elif not VALID_QUEST_STATES.has(qstate):
			return null
		if source == "player":
			var cdef = raw_q.get("custom_def", {})
			if typeof(cdef) != TYPE_DICTIONARY or str(cdef.get("quest_type", "")) == "":
				return null
			if strict_v4:
				if str(cdef.get("completion_type", "")) == "":
					return null
				if not _is_number(raw_q.get("deadline_world_day", null)) or not _is_number(raw_q.get("reserved_faith", null)):
					return null
				if typeof(raw_q.get("reservation_refunded", null)) != TYPE_BOOL or typeof(raw_q.get("reservation_state", null)) != TYPE_STRING or typeof(raw_q.get("reservation_id", null)) != TYPE_STRING:
					return null
				if qstate in ["offered", "declined", "cancelled"] and source != "player":
					return null
		else:
			if quest_manager.get_quest_definition(qid).is_empty():
				# 循环系统任务没有静态 quests.json 定义，但必须带有完整的 custom_def 才能读档恢复。
				var auto_def = raw_q.get("custom_def", {})
				var valid_auto_def: bool = source == "system_auto" and qid.begins_with("auto_") and typeof(auto_def) == TYPE_DICTIONARY and str(auto_def.get("kind", "")) != "" and str(auto_def.get("name", "")) != "" and str(auto_def.get("type", "")) != "" and _is_number(auto_def.get("target", null))
				if not valid_auto_def:
					push_warning("[SaveManager] 存档包含未知任务定义：%s" % qid)
					return null
			if strict_v4 and qstate in ["offered", "declined", "cancelled"]:
				return null
		if str(raw_q.get("world_id", "")) == "" or str(raw_q.get("host_id", "")) == "":
			return null
		if not _is_number(raw_q.get("progress", null)):
			return null
		if typeof(raw_q.get("settlement_id", "")) != TYPE_STRING:
			return null
		seen_ids[qiid] = true
		# v4：保留全部扩展字段（来源/期限/预留/自定义定义/结算等），避免读档丢字段
		var q: Dictionary = raw_q.duplicate(true)
		q["quest_instance_id"] = qiid
		q["quest_id"] = qid
		q["source"] = source
		q["world_id"] = str(raw_q.get("world_id", ""))
		q["host_id"] = str(raw_q.get("host_id", ""))
		q["state"] = qstate
		q["progress"] = maxi(0, int(raw_q["progress"]))
		q["created_world_time"] = maxi(0, int(raw_q.get("created_world_time", 0)))
		q["completed_world_time"] = maxi(0, int(raw_q.get("completed_world_time", 0)))
		q["settlement_id"] = str(raw_q.get("settlement_id", ""))
		quests.append(q)
	for sid in raw_settled:
		if typeof(sid) != TYPE_STRING or str(sid) == "":
			return null
		settled.append(str(sid))
	return {
		"quests": quests,
		"settled_reward_ids": settled,
		"next_quest_seq": maxi(1, int(raw["next_quest_seq"])),
	}

func _parse_events_section(raw) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	if not _is_number(raw.get("next_event_seq", null)):
		return null
	var main_events = raw.get("main_events", null)
	if typeof(main_events) != TYPE_ARRAY:
		return null
	for ev in main_events:
		if typeof(ev) != TYPE_DICTIONARY:
			return null
		if str(ev.get("event_id", "")) == "" or str(ev.get("event_type", "")) == "":
			return null
	return {
		"next_event_seq": maxi(1, int(raw["next_event_seq"])),
		"main_events": (main_events as Array).duplicate(true),
	}

func _parse_main_line_section(raw) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var completed = raw.get("completed", null)
	if typeof(completed) != TYPE_ARRAY:
		return null
	var result: Array = []
	for step_id in completed:
		if typeof(step_id) != TYPE_STRING:
			return null
		result.append(str(step_id))
	return {"completed": result}

## 跨段一致性校验：世界、系统绑定、宿主、任务、事件引用必须自洽。
func _validate_runtime_consistency(worlds_state: Dictionary, systems_state: Dictionary, quests_state: Dictionary) -> bool:
	var worlds_by_id: Dictionary = {}
	for world in worlds_state["candidate_instances"]:
		worlds_by_id[world.world_id] = world
	for world in worlds_state["connected_instances"]:
		worlds_by_id[world.world_id] = world
	var archived_ids: Dictionary = {}
	if typeof(worlds_state.get("archived_instances", null)) == TYPE_ARRAY:
		for world in worlds_state.get("archived_instances", []):
			worlds_by_id[world.world_id] = world
			archived_ids[world.world_id] = true
	var systems_by_id: Dictionary = {}
	for system in systems_state["instances"]:
		systems_by_id[system.system_id] = system

	# 候选世界不得带有已投放玩家系统或已绑定玩家宿主；竞争宿主的独立系统随世界保存，不在此列
	for world in worlds_state["candidate_instances"]:
		if not world.deployed_system_ids.is_empty():
			return false
		for c in world.characters:
			if c.system_id != "" and not c.is_competitor:
				return false
			if c.is_competitor and not world.competitor_systems.has(c.system_id):
				return false

	# 系统绑定与世界的已投放列表、宿主 system_id 双向一致（失联系统保持绑定）
	for world in worlds_state["connected_instances"]:
		for sid_raw in world.deployed_system_ids:
			var sid: String = str(sid_raw)
			if not systems_by_id.has(sid):
				return false
			var system: SystemInstance = systems_by_id[sid]
			if not system.is_bound() or system.bound_world_id != world.world_id:
				return false
			var host: CharacterInstance = world.get_character(system.bound_host_id)
			if host == null or host.system_id != sid:
				return false
			if system.deployment_state == SystemInstance.DEPLOYMENT_LOST_CONTACT and host.alive:
				return false
			if system.deployment_state == SystemInstance.DEPLOYMENT_DEPLOYED and not host.alive:
				return false
		for c in world.characters:
			if c.system_id == "":
				continue
			if c.is_competitor:
				if not world.competitor_systems.has(c.system_id):
					return false
				continue
			if not systems_by_id.has(c.system_id):
				return false
			var csys: SystemInstance = systems_by_id[c.system_id]
			if not csys.is_bound() or csys.bound_world_id != world.world_id or csys.bound_host_id != c.character_id:
				return false
			if not world.deployed_system_ids.has(c.system_id):
				return false
	for system in systems_state["instances"]:
		if not system.is_bound():
			continue
		if system.deployment_state == SystemInstance.DEPLOYMENT_DEPLOYED and not worlds_by_id.has(system.bound_world_id):
			return false
		# 必须在已连接世界集合中（或属于已归档的崩溃世界，保留系统绑定历史）
		var connected_found: bool = false
		for world in worlds_state["connected_instances"]:
			if world.world_id == system.bound_world_id:
				connected_found = true
				break
		var archived_found: bool = archived_ids.has(system.bound_world_id)
		if not connected_found and not archived_found:
			return false
		var bound_world: WorldInstance = worlds_by_id[system.bound_world_id]
		var bound_host: CharacterInstance = bound_world.get_character(system.bound_host_id)
		if bound_host == null or bound_host.system_id != system.system_id:
			return false
		if archived_found:
			# 归档世界：系统历史绑定保留但不再推进；允许宿主已死亡/已墮魔/失联
			continue
		if system.deployment_state == SystemInstance.DEPLOYMENT_LOST_CONTACT and bound_host.alive and not bound_host.system_suspended:
			return false
		if system.deployment_state == SystemInstance.DEPLOYMENT_DEPLOYED and not bound_host.alive:
			return false

	# 任务引用的世界与宿主必须存在
	for quest in quests_state["quests"]:
		if not worlds_by_id.has(str(quest.get("world_id", ""))):
			return false
		var qworld: WorldInstance = worlds_by_id[str(quest["world_id"])]
		var qhost: CharacterInstance = qworld.get_character(str(quest.get("host_id", "")))
		if qhost == null:
			return false
		if str(quest.get("state", "")) in ["rewarded", "completed"] and qhost.system_id == "" and not qhost.ascended:
			return false
	return true

func _compute_next_seq(instances: Array[BuildingInstance], data: Dictionary) -> int:
	var max_suffix: int = 0
	for inst in instances:
		max_suffix = maxi(max_suffix, _instance_suffix(inst.instance_id))
	var next_seq: int = max_suffix + 1
	if _is_number(data.get("next_instance_seq", null)):
		next_seq = maxi(next_seq, int(data["next_instance_seq"]))
	return next_seq

# ---------------------------------------------------------------------------
# 旧版存档备份
# ---------------------------------------------------------------------------

## 把旧版本存档原始文件复制一份保留（例如 user://savegame.v1.bak.json / .v2.bak.json）。
func _backup_legacy_file(source_path: String, version: int) -> void:
	var dest_path: String = _legacy_backup_path(version)
	if not FileAccess.file_exists(source_path):
		return
	if FileAccess.file_exists(dest_path):
		_remove_file(dest_path)
	var err: int = DirAccess.copy_absolute(
		ProjectSettings.globalize_path(source_path),
		ProjectSettings.globalize_path(dest_path)
	)
	if err != OK:
		push_warning("[SaveManager] 备份旧版存档失败（错误码 %d）" % err)

func _legacy_backup_path(version: int) -> String:
	return "%s.v%d.bak.json" % [save_path.get_basename(), version]

# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

func _is_number(value) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

func _instance_suffix(instance_id: String) -> int:
	var suffix: String = instance_id.trim_prefix("inst_")
	if suffix.is_valid_int():
		return int(suffix)
	return 0

func _backup_path() -> String:
	return save_path + ".bak"

func _temp_path() -> String:
	return save_path + ".tmp"

func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
