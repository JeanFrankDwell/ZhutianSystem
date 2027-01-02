extends Node
## MainLineManager：MVP 0.4 十步主线进度（由真实游戏状态推导，不做按钮点击计数）。
## 每一步的完成条件均可从存档数据重新计算；已完成记录单调保存，不因后续状态变化回退。
## 挂在主场景 Main 下，节点名 MainLineManager。

signal main_line_updated

const STEP_IDS: Array[String] = [
	"accumulate_faith",
	"upgrade_furnace",
	"build_observatory",
	"discover_world",
	"build_projection_gate",
	"build_system_lab",
	"research_checkin_system",
	"deploy_system",
	"complete_first_host_quest",
	"first_faith_return",
	# ---- MVP 0.8：飞升、神庭与天外之魔 ----
	"raise_first_ascended_host",
	"build_ascension_platform",
	"first_ascension_invite",
	"first_ascension_complete",
	"meet_first_ascended",
	"build_celestial_treasury",
	"first_equipment_obtained",
	"build_training_arena",
	"first_defense_formation",
	"build_divine_barrier",
	"repel_void_scout",
	"complete_second_defense",
	"defeat_demon_overlord",
]

const STEP_TITLES := {
	"accumulate_faith": "积累 10 点信仰",
	"upgrade_furnace": "升级信仰熔炉至 2 级",
	"build_observatory": "拥有诸天观测台",
	"discover_world": "发现第一个世界",
	"build_projection_gate": "拥有诸天投射门",
	"build_system_lab": "拥有系统研究院",
	"research_checkin_system": "拥有签到系统",
	"deploy_system": "投放系统，与宿主结缘",
	"complete_first_host_quest": "完成首次宿主任务",
	"first_faith_return": "首次宿主信仰回流",
	"raise_first_ascended_host": "培养首位满足飞升条件的宿主",
	"build_ascension_platform": "建造飞升台",
	"first_ascension_invite": "发出首次飞升邀请",
	"first_ascension_complete": "完成首次飞升接引",
	"meet_first_ascended": "与首位飞升者正式相见",
	"build_celestial_treasury": "建造神庭宝库",
	"first_equipment_obtained": "获得第一件超品道具",
	"build_training_arena": "建造神庭演武场",
	"first_defense_formation": "完成首次神庭编队",
	"build_divine_barrier": "建造神域结界",
	"repel_void_scout": "击退虚空斥候",
	"complete_second_defense": "完成第二次神域防守",
	"defeat_demon_overlord": "击退天魔统领",
}

const STEP_DESCRIPTIONS := {
	"accumulate_faith": "让神域产出并累计获得 10 点信仰（开局赠送的信仰不计入累计）。",
	"upgrade_furnace": "在左侧建造列表中选中信仰熔炉并升级到 2 级。",
	"build_observatory": "开局赠送基础观测台（2×2）；若尚未拥有可花费信仰建造，提升可探索的世界星级。",
	"discover_world": "开局赠送的初始世界已计入发现；之后可在观测台花费信仰探索新的候选世界。",
	"build_projection_gate": "开局赠送基础投射门（2×2），用于与世界建立正式连接；升级可增加同时投放世界的名额。",
	"build_system_lab": "开局赠送基础研究院（3×2），解锁系统研发与词条锻造；升级可增加词条槽位。",
	"research_checkin_system": "开局赠送 1 个已研发的签到系统；后续可在研究院研发更多系统。",
	"deploy_system": "在投射门选择已连接的世界，投放系统。初次结缘可免费挑选宿主，之后需三生司命盘。",
	"complete_first_host_quest": "进入世界观察面板，等待宿主自主完成第一个宿主任务。",
	"first_faith_return": "宿主完成任务后，信仰回流主世界；主神殿升级限制解除。",
	"raise_first_ascended_host": "让任一世界中的玩家宿主达到本世界最高境界圆满，并完成重要人生目标或合法替代目标，满足飞升条件。",
	"build_ascension_platform": "在主神殿 Lv.2 后建造飞升台（2×2），解锁飞升邀请、接引与不限名额的飞升者档案库。",
	"first_ascension_invite": "在飞升台向满足条件的宿主发出接引邀请；不同性格、关系、目标与记忆会导向不同回应。",
	"first_ascension_complete": "在宿主接受后举行飞升接引。原世界宿主冻结行动、系统解绑并保留历史，未结算任务安全处理。",
	"meet_first_ascended": "完成登神长阶、初见主神与系统起源剧情后，与首位飞升者正式相见。",
	"build_celestial_treasury": "建造神庭宝库（2×2），用于存放、装备与查看超品道具。",
	"first_equipment_obtained": "通过顶级秘境、世界净化、特殊事件、宿主赠礼或飞升携带等渠道获得第一件超品道具。",
	"build_training_arena": "建造神庭演武场（3×3），用于飞升者编队、阵型与模拟战。",
	"first_defense_formation": "在演武场把飞升者编入前卫/中卫/后卫编队，并选择阵型与组合效果。",
	"build_divine_barrier": "在演武场之后建造神域结界（2×2），提升结界耐久并解锁正式防守。",
	"repel_void_scout": "完成首次飞升后，天外斥候来袭。备战并观看神域防守，击退虚空斥候。",
	"complete_second_defense": "击退虚空斥候后推进主线，备战并守住黑潮来袭。",
	"defeat_demon_overlord": "发现至少 2 个世界并完成第二次防守后，迎战天魔统领（或归来的堕魔故人）。",
}

@onready var game_state: Node = get_node("../GameState")
@onready var building_manager: Node = get_node("../BuildingManager")
@onready var world_manager: Node = get_node("../WorldManager")
@onready var system_manager: Node = get_node("../SystemManager")
@onready var quest_manager: Node = get_node("../QuestManager")

var _completed: Dictionary = {}   # step_id -> true（持久化）
var _steps: Array[Dictionary] = []
var _last_state_signature: String = ""

func _ready() -> void:
	_connect_signals()
	reset_state()

func _connect_signals() -> void:
	game_state.resource_changed.connect(refresh)
	game_state.main_progress_changed.connect(refresh)
	game_state.game_loaded.connect(refresh)
	building_manager.building_changed.connect(refresh)
	building_manager.combos_changed.connect(func(_active_ids: Array): refresh())
	world_manager.worlds_changed.connect(refresh)
	system_manager.systems_changed.connect(refresh)
	quest_manager.quests_changed.connect(refresh)

func reset_state() -> void:
	_completed.clear()
	_last_state_signature = ""
	refresh()

func collect_save_state() -> Dictionary:
	return {"completed": _completed.keys()}

func restore_state(completed_ids: Array) -> void:
	_completed.clear()
	for raw in completed_ids:
		var id: String = str(raw)
		if STEP_IDS.has(id):
			_completed[id] = true
	_last_state_signature = ""
	refresh()

# ---------------------------------------------------------------------------
# 真实状态推导
# ---------------------------------------------------------------------------

func _evaluate_real_state() -> Dictionary:
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	var observatory: BuildingInstance = building_manager.get_instance_by_building_id("observatory")
	var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
	var lab: BuildingInstance = building_manager.get_instance_by_building_id("system_lab")
	var asc_mgr: Node = get_node_or_null("../AscensionManager")
	var inv_mgr: Node = get_node_or_null("../InvasionManager")
	var asc_platform: BuildingInstance = building_manager.get_instance_by_building_id("ascension_platform")
	var treasury: BuildingInstance = building_manager.get_instance_by_building_id("celestial_treasury")
	var arena: BuildingInstance = building_manager.get_instance_by_building_id("training_arena")
	var barrier: BuildingInstance = building_manager.get_instance_by_building_id("divine_barrier")
	var qualified_any: bool = false
	var world_list: Array = []
	world_list.append_array(world_manager.get_connected_worlds())
	world_list.append_array(world_manager.get_archived_worlds())
	for w in world_list:
		if typeof(w.ascension_state) == TYPE_DICTIONARY and typeof(w.ascension_state.get("qualified_ids", [])) == TYPE_ARRAY and not (w.ascension_state.get("qualified_ids", []) as Array).is_empty():
			qualified_any = true
			break
	var ascended_count: int = asc_mgr.get_all_ascended().size() if asc_mgr != null and asc_mgr.has_method("get_all_ascended") else 0
	var invite_count: int = asc_mgr.get_invitations().size() if asc_mgr != null and asc_mgr.has_method("get_invitations") else 0
	var formation_count: int = asc_mgr.get_formation_members().size() if asc_mgr != null and asc_mgr.has_method("get_formation_members") else 0
	var meet_done: bool = ascended_count > 0
	if asc_mgr != null and asc_mgr.has_method("get_story_log"):
		for st in asc_mgr.get_story_log():
			if typeof(st) == TYPE_DICTIONARY and str(st.get("stage", "")) == "first_meeting":
				meet_done = true
				break
	return {
		"accumulate_faith": int(game_state.total_faith_earned) >= 10,
		"upgrade_furnace": furnace != null and furnace.level >= 2,
		"build_observatory": observatory != null,
		"discover_world": world_manager.get_discovered_world_count() >= 1,
		"build_projection_gate": gate != null,
		"build_system_lab": lab != null,
		"research_checkin_system": system_manager.has_researched_type("checkin_system"),
		"deploy_system": system_manager.has_deployed_system(),
		"complete_first_host_quest": quest_manager.has_rewarded_quest(),
		"first_faith_return": bool(game_state.first_faith_return_done),
		"raise_first_ascended_host": qualified_any or ascended_count > 0,
		"build_ascension_platform": asc_platform != null,
		"first_ascension_invite": invite_count > 0,
		"first_ascension_complete": ascended_count >= 1,
		"meet_first_ascended": meet_done,
		"build_celestial_treasury": treasury != null,
		"first_equipment_obtained": EquipmentManager.has_any_owned(),
		"build_training_arena": arena != null,
		"first_defense_formation": formation_count >= 1,
		"build_divine_barrier": barrier != null,
		"repel_void_scout": inv_mgr != null and inv_mgr.has_method("get_campaign_state") and str(inv_mgr.get_campaign_state("void_scout")) == "victory",
		"complete_second_defense": inv_mgr != null and inv_mgr.has_method("get_campaign_state") and str(inv_mgr.get_campaign_state("black_tide")) == "victory",
		"defeat_demon_overlord": inv_mgr != null and inv_mgr.has_method("get_campaign_state") and str(inv_mgr.get_campaign_state("demon_overlord")) == "victory",
	}

func refresh() -> void:
	if not is_node_ready():
		return
	var real: Dictionary = _evaluate_real_state()
	var changed: bool = false
	for step_id in STEP_IDS:
		if bool(real.get(step_id, false)) and not _completed.has(step_id):
			_completed[step_id] = true
			changed = true
	_build_steps(real)
	var signature: String = _make_signature()
	if changed or signature != _last_state_signature:
		_last_state_signature = signature
		main_line_updated.emit()

func _build_steps(real: Dictionary) -> void:
	_steps.clear()
	var current_assigned: bool = false
	for i in range(STEP_IDS.size()):
		var step_id: String = STEP_IDS[i]
		var done: bool = _completed.has(step_id)
		var is_current: bool = (not done) and (not current_assigned)
		if is_current:
			current_assigned = true
		_steps.append({
			"step_index": i + 1,
			"step_id": step_id,
			"title": str(STEP_TITLES.get(step_id, step_id)),
			"description": str(STEP_DESCRIPTIONS.get(step_id, "")),
			"completed": done,
			"is_current": is_current,
			"derived_now": bool(real.get(step_id, false)),
		})

func _make_signature() -> String:
	var parts: Array[String] = []
	for step in _steps:
		parts.append("%s:%s:%s" % [str(step["step_id"]), str(step["completed"]), str(step["is_current"])])
	return "|".join(parts)

## 返回当前十步状态（供 UI 展示与测试）。
func get_steps() -> Array[Dictionary]:
	return _steps

func get_completed_count() -> int:
	return _completed.size()

func is_step_completed(step_id: String) -> bool:
	return _completed.has(step_id)

func get_current_step() -> Dictionary:
	for step in _steps:
		if bool(step.get("is_current", false)):
			return step
	return {}

func get_current_step_id() -> String:
	var step: Dictionary = get_current_step()
	return str(step.get("step_id", ""))

func get_step_title(step_id: String) -> String:
	return str(STEP_TITLES.get(step_id, step_id))
