extends Control
## 诸天系统供应商功能面板集合（固定窗口壳层来自 ui/world_panels.tscn，统一蓝金主题）：
## 观测台（探索 / 候选世界）、研究院（系统研发）、投射门（连接世界 / 选择宿主）、
## 宿主选择、世界观察（区域地图 / 宿主状态 / 系统任务 / 事件时间线 / 信仰贡献）。
## 只读模块数据并调用 GameState.request_* 提交操作，不直接修改核心状态。
## 挂在 UI/MainUI 下，节点名 WorldPanels，铺满屏幕；由 MainUI 的入口按钮或 special 按钮调用打开。

signal world_view_opened(opened: bool)

const PANEL_WIDTH := 820.0
const PANEL_HEIGHT := 620.0
const WORLD_VIEW_WIDTH := 1140.0
const WORLD_VIEW_HEIGHT := 680.0

@onready var parent_ui: Control = get_parent()
@onready var game_state: Node = get_node("../../../GameState")
@onready var building_manager: Node = get_node("../../../BuildingManager")
@onready var world_manager: Node = get_node("../../../WorldManager")
@onready var system_manager: Node = get_node("../../../SystemManager")
@onready var quest_manager: Node = get_node("../../../QuestManager")
@onready var event_manager: Node = get_node("../../../EventManager")
@onready var session: Node = get_node("../../../WorldSessionController")
@onready var main_line_manager: Node = get_node("../../../MainLineManager")
@onready var ascension_manager: Node = get_node("../../../AscensionManager")
@onready var world_simulation: Node = get_node("../../../WorldSimulation")
@onready var invasion_manager: Node = get_node("../../../InvasionManager")
@onready var equipment_panel_ref: Node = null

@onready var _backdrop: ColorRect = %Backdrop
@onready var _panel: PanelContainer = %Window
@onready var _header_icon: TextureRect = %HeaderIcon
@onready var _title_label: Label = %TitleLabel
@onready var _subtitle_label: Label = %SubtitleLabel
@onready var _status_label: Label = %StatusLabel
@onready var _close_button: Button = %CloseButton
@onready var _scroll: ScrollContainer = %Scroll
@onready var _content: VBoxContainer = %Content

# 当前面板："observatory" / "lab" / "gate" / "host_select" / "world_view" /
# "character_profile" / "relationship_graph" / "event_timeline" / "system_communication" / "quest_editor" / "ai_settings" / ""
var _current_panel: String = ""
var _host_select_world_id: String = ""
var _host_select_system_id: String = ""
var _view_world_id: String = ""
var _selected_region_id: String = ""
var _selected_character_id: String = ""
var _selected_host_id: String = ""
var _timeline_filter: String = "all"
var _quest_editor_result: String = ""
var _world_view_panel: WorldViewPanel = null
var map_motion := {}
var friend_pages := {}
var _recycle_pending := ""
var _status_token: int = 0
var _first_return_announced: bool = false
var _closing_all_from_session: bool = false
# ---- MVP 0.8 面板状态 ----
var _selected_ascended_id: String = ""
var _ascended_filter: String = "all"
var _ascended_sort: String = "rank"
var _story_filter_ascended_id: String = ""
var _equipment_target_id: String = ""
var _formation_option_slots: Dictionary = {}
var _equipment_item_rows: Dictionary = {}

@onready var _journey_slot: Control = %JourneySlot
@onready var _journey_notice: Label = %JourneyNotice
var _notice_motion: Tween
var _journey_key := ""
var _latest_id := ""
var rewards_expanded := false

func _reset_journey() -> void:
	if _notice_motion != null:
		_notice_motion.kill()
		_notice_motion = null
	_journey_slot.hide()
	_journey_key = ""
	_latest_id = ""
	rewards_expanded = false

func toggle_rewards() -> void:
	rewards_expanded = not rewards_expanded
	_refresh_content()

static func journey_worthy(ev:Dictionary) -> bool:
	if ev.get("event_type","") in ["host_cultivation","npc_cultivation","host_checkin","special_checkin","faith_return"]:
		return false
	var line := (str(ev.get("narrative_text",""))+str(ev.get("ai_narrative",""))).replace(" ","").replace("＋","+")
	return not ("修为+" in line and not ev.get("event_type","") in ["quest_completed","realm_breakthrough","host_peak_realm"])

func sync_journey(world: WorldInstance, hero: CharacterInstance, latest: Dictionary) -> void:
	var key := world.world_id + "/" + (hero.character_id if hero != null else "")
	var id := str(latest.get("event_id", ""))
	# 首次进入或切换宿主只建立基准，避免把历史事件误报为新消息。
	if key != _journey_key:
		_reset_journey()
		_journey_key = key
		_latest_id = id
		return
	if id == _latest_id:
		return
	_latest_id = id
	if id.is_empty() or not journey_worthy(latest):
		return
	if _notice_motion != null:
		_notice_motion.kill()
	_journey_notice.text = "新动态  ·  第 %d 天    %s" % [maxi(1, int(latest.world_time)), world.story_text(latest).replace("\n", " ")]
	_journey_slot.show()
	_journey_notice.modulate.a = 0
	_journey_notice.position.y = -12
	_notice_motion = create_tween()
	_notice_motion.tween_property(_journey_notice, "position:y", 0.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_notice_motion.parallel().tween_property(_journey_notice, "modulate:a", 1.0, 0.16)
	_notice_motion.tween_interval(2.6)
	_notice_motion.tween_property(_journey_notice, "modulate:a", 0.0, 0.36)
	_notice_motion.tween_callback(_journey_slot.hide)

func journey_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("103338")
	style.border_color = Color("398779")
	style.set_border_width_all(1)
	style.border_width_left = 4
	style.set_corner_radius_all(PixelTheme.RADIUS_SMALL)
	style.set_content_margin_all(10)
	return style

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)
	_build_shell()
	visibility_changed.connect(_reset_journey)
	_connect_signals()
	visible = false

func _build_shell() -> void:
	# 固定壳层由 ui/world_panels.tscn 提供；这里只应用主题和一次性接线。
	_journey_slot.hide()
	var style := journey_style()
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	_journey_notice.add_theme_stylebox_override("normal", style)
	_journey_notice.add_theme_color_override("font_color", PixelTheme.JADE)
	_close_button.pressed.connect(_on_close_pressed)
	UIMotion.bind_button(_close_button)
	UIMotion.set_click_sfx(_close_button, "")

func _apply_panel_size(world_view: bool, compact: bool = false) -> void:
	var w: float = WORLD_VIEW_WIDTH if world_view else PANEL_WIDTH
	var h: float = WORLD_VIEW_HEIGHT if world_view else PANEL_HEIGHT
	if compact:
		h = 480.0
	_panel.offset_left = -w * 0.5
	_panel.offset_right = w * 0.5
	_panel.offset_top = -h * 0.5
	_panel.offset_bottom = h * 0.5

func _connect_signals() -> void:
	world_manager.worlds_changed.connect(_request_refresh)
	system_manager.systems_changed.connect(_request_refresh)
	quest_manager.quests_changed.connect(_request_refresh)
	quest_manager.quest_rewarded.connect(_on_quest_rewarded)
	event_manager.event_recorded.connect(_on_event_recorded)
	event_manager.story_updated.connect(_request_refresh)
	session.session_changed.connect(_on_session_changed)
	game_state.game_loaded.connect(_on_game_loaded)
	building_manager.building_changed.connect(_request_refresh)
	game_state.resource_changed.connect(_request_refresh)
	world_manager.world_candidate_created.connect(_on_world_candidate_created)
	world_manager.world_connected.connect(_on_world_connected)

# ---------------------------------------------------------------------------
# 打开 / 关闭
# ---------------------------------------------------------------------------

func is_open() -> bool:
	return visible

func get_current_panel() -> String:
	return _current_panel

func get_current_page() -> Control:
	if _content == null or _content.get_child_count() == 0:
		return null
	return _content.get_child(0) as Control

## 修行体系一行：体系名、灵气/修为叫法、境界阶梯与本界上限。
func _cultivation_line(template: WorldDefinition, stars: int = 0) -> String:
	var cs := template.cultivation_system
	var ladder: Array[String] = []
	var limit := StarConfig.get_realm_limit(stars if stars > 0 else template.stars)
	for i in range(limit + 1):
		ladder.append(template.get_realm_name(i))
	return "修行体系：%s（%s / %s） ｜ %s  ·  本界上限 %s" % [cs.get("name", template.display_name), cs.get("energy_name", "灵气"), cs.get("resource_name", "修为"), " → ".join(ladder), ladder.back()]

func open_for_building(building_id: String) -> void:
	match building_id:
		"observatory":
			open_observatory()
		"projection_gate":
			open_gate()
		"system_lab":
			open_lab()
		"ascension_platform":
			open_ascension_platform()
		"celestial_treasury":
			open_celestial_treasury()
		"training_arena":
			open_training_arena()
		"divine_barrier":
			open_divine_barrier()

func open_observatory() -> void:
	_open_panel("observatory")

func open_lab() -> void:
	_open_panel("lab")

func open_gate() -> void:
	_open_panel("gate")

func open_host_select(world_id: String) -> void:
	_host_select_world_id = world_id
	_host_select_system_id = ""
	var idle: Array[SystemInstance] = system_manager.get_idle_researched_systems()
	if not idle.is_empty():
		_host_select_system_id = idle[0].system_id
	_open_panel("host_select")

func open_atlas() -> void:
	_open_panel("atlas")

func open_world_view(world_id: String) -> void:
	var was_visible: bool = visible
	if session.current_world_id != world_id:
		if not game_state.request_enter_world(world_id):
			_set_status("无法进入该世界：世界未连接或不存在", true)
			return
	# request_enter_world 会触发 session_changed -> _on_session_changed 打开世界观察面板
	_view_world_id = world_id
	_selected_region_id = ""
	_current_panel = "world_view"
	if not was_visible:
		AudioManager.play_sfx("ui_open")
	visible = true
	_apply_panel_size(true)
	_refresh_content()
	_scroll.scroll_vertical = 0
	_show_shell_motion(was_visible)

func _default_world_id() -> String:
	if _view_world_id != "" and world_manager.get_world(_view_world_id) != null:
		return _view_world_id
	if session.current_world_id != "":
		return session.current_world_id
	var connected: Array = world_manager.get_connected_worlds()
	if connected.size() > 0:
		return connected[0].world_id
	var candidate: WorldInstance = world_manager.get_candidate_world()
	if candidate != null:
		return candidate.world_id
	return ""

func current_display_world() -> WorldInstance:
	var world_id: String = _view_world_id
	if world_id == "":
		world_id = _default_world_id()
	return world_manager.get_world(world_id) if world_id != "" else null

func open_host_status(world_id: String) -> void:
	_view_world_id = world_id
	_open_panel("host_status")

func open_character_profile(world_id: String = "", character_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	if character_id != "":
		_selected_character_id = character_id
	_open_panel("character_profile")

func open_relationship_graph(world_id: String = "", character_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	if character_id != "":
		_selected_character_id = character_id
	_open_panel("relationship_graph")

func open_event_timeline(world_id: String = "", filter: String = "all") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	_timeline_filter = filter
	_open_panel("event_timeline")

func open_system_communication(world_id: String = "", host_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	if host_id != "":
		_selected_host_id = host_id
	_open_panel("system_communication")

func open_quest_editor(world_id: String = "", host_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	if host_id != "":
		_selected_host_id = host_id
	_quest_editor_result = ""
	_open_panel("quest_editor")

func open_ai_settings() -> void:
	_open_panel("ai_settings")

# ---- MVP 0.7：神器收藏 / 世界情报 / 污染面板 / 世界终局 ----

func open_artifact_collection() -> void:
	_open_panel("artifact_collection")

func open_world_intel(world_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	_open_panel("world_intel")

func open_world_pollution(world_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	_open_panel("world_pollution")

func open_world_ending(world_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	_open_panel("world_ending")

func open_peak_kill_list(world_id: String = "", host_id: String = "") -> void:
	if world_id != "":
		_view_world_id = world_id
	elif _view_world_id == "":
		_view_world_id = _default_world_id()
	if host_id != "":
		_selected_host_id = host_id
	_open_panel("peak_kill_list")

func publish_peak_hunt_order(world_id: String, target_id: String, method: String = "") -> Dictionary:
	var world: WorldInstance = world_manager.get_world(world_id)
	var host: CharacterInstance = world.focus_host() if world != null else null
	if world_simulation == null or not world_simulation.has_method("assign_peak_hunt_target"):
		return {"ok": false, "reason": "世界模拟管理器不可用"}
	return world_simulation.assign_peak_hunt_target(world, host, target_id, method)

func open_ascension_platform() -> void:
	_open_panel("ascension_platform")

func open_ascended_list() -> void:
	_open_panel("ascended_list")

func open_ascended_profile(ascended_id: String = "") -> void:
	if ascended_id != "":
		_selected_ascended_id = ascended_id
	_open_panel("ascended_profile")

func open_celestial_treasury() -> void:
	_open_panel("celestial_treasury")

func open_training_arena() -> void:
	_open_panel("training_arena")

func open_divine_barrier() -> void:
	_open_panel("divine_barrier")

func open_ascension_story(filter_ascended_or_char_id: String = "") -> void:
	_story_filter_ascended_id = filter_ascended_or_char_id
	_open_panel("ascension_story")

func open_chapters() -> void:
	_open_panel("chapters")

func _open_panel(panel_name: String) -> void:
	var was_visible: bool = visible
	if not was_visible:
		AudioManager.play_sfx("ui_open")
	_recycle_pending = ""
	_current_panel = panel_name
	visible = true
	_apply_panel_size(panel_name in ["world_view", "atlas"], panel_name == "ai_settings")
	_refresh_content()
	_scroll.scroll_vertical = 0
	_show_shell_motion(was_visible)

func _show_shell_motion(was_visible: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not was_visible or UIMotion.is_dismissing(_panel):
		UIMotion.fade_in(_backdrop, 0.0, 0.14)
		UIMotion.pop_in(_panel, 0.0, 0.96, 0.16)
	UIMotion.fade_in(_content, 0.01, 0.1)

func _close_shell_motion() -> void:
	if DisplayServer.get_name() == "headless":
		visible = false
		return
	UIMotion.fade_out(_backdrop, 0.0, 0.13)
	UIMotion.fade_out(_content, 0.0, 0.1)
	UIMotion.dismiss(_panel, _finish_shell_close, 0.0, 0.98, 0.13)

func _finish_shell_close() -> void:
	if _current_panel != "":
		return
	visible = false

func _close_all() -> void:
	# 会话切换同步触发 _on_session_changed；显式关闭时由这里统一通知，避免重复发 world_view_opened(false)。
	var was_in_world: bool = session.is_in_world()
	if was_in_world:
		_closing_all_from_session = true
		game_state.request_return_to_main_world()
		_closing_all_from_session = false
	_current_panel = ""
	_close_shell_motion()
	if was_in_world:
		world_view_opened.emit(false)

func _on_close_pressed() -> void:
	AudioManager.play_sfx("ui_back")
	if _current_panel == "world_view":
		_close_all()
	elif session.is_in_world():
		# 在世界内打开的功能面板：关闭后返回世界观察，而不是留下隐藏状态
		open_world_view(session.current_world_id)
	else:
		_current_panel = ""
		_close_shell_motion()

func _on_session_changed(world_id: String, in_world: bool) -> void:
	var was_visible: bool = visible
	if in_world:
		_view_world_id = world_id
		_selected_region_id = ""
		_current_panel = "world_view"
		visible = true
		_apply_panel_size(true)
		_request_opening_current()
		world_view_opened.emit(true)
		_refresh_content()
		_scroll.scroll_vertical = 0
		_show_shell_motion(was_visible)
	else:
		var was_open: bool = visible or _current_panel != ""
		_reset_journey()
		_view_world_id = ""
		_selected_region_id = ""
		_selected_host_id = ""
		_selected_character_id = ""
		if _current_panel in ["world_view", "atlas", "host_status", "character_profile", "relationship_graph", "event_timeline", "system_communication", "quest_editor", "peak_kill_list"]:
			_current_panel = ""
			_close_shell_motion()
			if was_open and not _closing_all_from_session:
				world_view_opened.emit(false)

func _reset_gameplay_state() -> void:
	_reset_journey()
	_host_select_world_id = ""
	_host_select_system_id = ""
	_view_world_id = ""
	_selected_region_id = ""
	_selected_character_id = ""
	_selected_host_id = ""
	_timeline_filter = "all"
	_quest_editor_result = ""
	_selected_ascended_id = ""
	_ascended_filter = "all"
	_ascended_sort = "rank"
	_story_filter_ascended_id = ""
	_equipment_target_id = ""
	_formation_option_slots.clear()
	_equipment_item_rows.clear()
	map_motion.clear()
	friend_pages.clear()
	_recycle_pending = ""
	_world_view_panel = null

func _on_game_loaded() -> void:
	_reset_gameplay_state()
	_status_token += 1
	_status_label.text = ""
	if _content != null:
		for child in _content.get_children():
			_content.remove_child(child)
			child.queue_free()
	# 读档 / 新游戏：关闭普通面板；若存档恢复了世界内会话则只在此处打开一次世界观察。
	_first_return_announced = bool(game_state.first_faith_return_done)
	if session.is_in_world():
		var was_visible: bool = visible
		_view_world_id = session.current_world_id
		_current_panel = "world_view"
		visible = true
		_apply_panel_size(true)
		world_view_opened.emit(true)
		_refresh_content()
		_scroll.scroll_vertical = 0
		_show_shell_motion(was_visible)
		return
	var was_open: bool = visible or _current_panel != ""
	_current_panel = ""
	if was_open:
		_close_shell_motion()
	if was_open:
		world_view_opened.emit(false)

func close_panels_for_new_game() -> void:
	_reset_gameplay_state()
	_current_panel = ""
	_close_shell_motion()

# ---------------------------------------------------------------------------
# 事件与刷新
# ---------------------------------------------------------------------------

# 后台信号只安排一次刷新。切页和玩家主动操作仍可同步更新。
func _request_refresh() -> void:
	if visible and _current_panel != "" and _current_panel != "ai_settings" and not UIMotion.is_dismissing(_panel):
		set_process(true)

func _process(_delta: float) -> void:
	if not visible or _current_panel == "" or _current_panel == "ai_settings" or UIMotion.is_dismissing(_panel):
		set_process(false)
		return
	# 按下与释放必须送到同一个控件，滚动拖动和弹出菜单也不能被打断。
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_action_pressed("ui_accept") or get_viewport().gui_is_dragging():
		return
	for picker in _content.find_children("*", "OptionButton", true, false):
		if picker.get_popup().visible:
			return
	set_process(false)
	var panel := _content.get_child(0) if _content.get_child_count() > 0 else null
	# 编辑器只更新状态和列表，保留输入、光标和任务参数。
	if panel is PlayerQuestEditorPanel or panel is SystemCommunicationPanel:
		panel.refresh_live_data()
		_selected_host_id = panel.host_id
		return
	# 子面板在本地切换人物、筛选条件，下一次刷新沿用玩家的选择。
	if panel is CharacterProfilePanel or panel is RelationshipGraphPanel:
		_selected_character_id = panel.character_id
	elif panel is EventTimelinePanel:
		_timeline_filter = panel.filter_mode
	if panel != null and panel.has_method("handles_live_refresh") and bool(panel.call("handles_live_refresh")):
		panel.call("refresh_live_data")
		return
	_refresh_content()

func _on_world_candidate_created(world: WorldInstance) -> void:
	if world == null:
		return
	_set_status("发现新世界：%s（%d 星）" % [world.name, world.stars], false)

func _request_opening_current() -> void:
	if _view_world_id == "":
		return
	var world: WorldInstance = world_manager.get_connected_world(_view_world_id)
	if world != null and world.focus_host() != null:
		event_manager.request_opening(world, world.focus_host())

func _on_world_connected(world: WorldInstance) -> void:
	if world == null:
		return
	_set_status("世界连接成功：%s" % world.name, false)

func _on_quest_rewarded(quest: Dictionary, _settlement_id: String) -> void:
	if not visible:
		return
	var host: String = str(quest.get("host_id", ""))
	var host_name: String = "宿主"
	var world: WorldInstance = world_manager.get_world(str(quest.get("world_id", "")))
	if world == null or world.world_id != session.current_world_id or world.focus_host() != world.get_character(host):
		return
	if world != null:
		var c: CharacterInstance = world.get_character(host)
		if c != null:
			host_name = c.name
	var quest_name: String = quest_manager.get_quest_title(quest)
	_set_status("%s 完成「%s」" % [host_name, quest_name], false)

func _on_event_recorded(event: Dictionary) -> void:
	# 主世界只接受主世界事件；投射世界事件仅刷新当前所在世界，避免旧事件继续驱动界面。
	var event_world_id: String = str(event.get("world_id", ""))
	var relevant: bool = event_world_id == session.current_world_id if session.is_in_world() else event_world_id == "main"
	if not relevant:
		return
	if str(event.get("event_type", "")) == "faith_return" and visible and session.is_in_world() and event_world_id == session.current_world_id:
		var amount: int = int(event.get("state_changes", {}).get("faith_amount", 0))
		var is_first: bool = not _first_return_announced
		if is_first:
			_first_return_announced = true
		var prefix: String = "信仰 +%d · 可领取三生司命盘" % amount if is_first else "信仰回流 +%d" % amount
		_set_status(prefix, false)
	if visible and _current_panel != "":
		_request_refresh()

# ---------------------------------------------------------------------------
# 状态提示
# ---------------------------------------------------------------------------

func _set_status(message: String, is_error: bool = false) -> void:
	_status_token += 1
	var token: int = _status_token
	_status_label.text = WorldInstance.clean_ui(message) if _current_panel!="ai_settings" else message
	_status_label.tooltip_text = message
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.58, 0.50) if is_error else Color(0.70, 0.92, 0.82))
	UIMotion.pop_in(_status_label, 0.0, 0.96, 0.1)
	if parent_ui != null and parent_ui.has_method("_toast") and _current_panel != "world_view":
		parent_ui.call("_toast", message, is_error)
	if is_inside_tree():
		get_tree().create_timer(3.2).timeout.connect(func():
			if token == _status_token and is_instance_valid(_status_label):
				UIMotion.pop_out(_status_label, 0.0, 0.96, 0.1)
		)

# ---------------------------------------------------------------------------
# 内容分派
# ---------------------------------------------------------------------------

func _refresh_content() -> void:
	if _current_panel != "world_view" and not _journey_key.is_empty():
		_reset_journey()
	set_process(false)
	if not visible or _content == null:
		return
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	var emblems := {"observatory":"observatory","gate":"projection_gate","host_select":"projection_gate","lab":"system_lab","ascension_platform":"ascension_platform","training_arena":"training_arena","celestial_treasury":"celestial_treasury","divine_barrier":"divine_barrier"}
	_header_icon.texture = BuildingView.get_building_texture(emblems[_current_panel]) if emblems.has(_current_panel) else null
	_header_icon.visible = _header_icon.texture != null
	match _current_panel:
		"chapters":
			_mount_inline_page("chapters")
		"observatory":
			_title_label.text = "诸天观测台"
			_mount_inline_page("observatory")
		"lab":
			_title_label.text = "系统研究院"
			_mount_inline_page("lab")
		"gate":
			_title_label.text = "诸天投射门"
			_mount_inline_page("gate")
		"host_select":
			_title_label.text = "投放系统"
			_mount_inline_page("host_select")
		"world_view", "atlas":
			_build_world_view_content()
		"host_status":
			_title_label.text = "宿主状态"
			_subtitle_label.text = ""
			_mount_inline_page("host_status")
		"character_profile":
			var cp: CharacterProfilePanel = load("res://ui/panels/character_profile_panel.tscn").instantiate()
			_content.add_child(cp)
			cp.setup(self)
			cp.refresh(_view_world_id, _selected_character_id)
			_selected_character_id = cp.character_id
		"relationship_graph":
			var rg: RelationshipGraphPanel = load("res://ui/panels/relationship_graph_panel.tscn").instantiate()
			_content.add_child(rg)
			rg.setup(self)
			rg.refresh(_view_world_id, _selected_character_id)
			_selected_character_id = rg.character_id
		"event_timeline":
			var et: EventTimelinePanel = load("res://ui/panels/event_timeline_panel.tscn").instantiate()
			_content.add_child(et)
			et.setup(self)
			et.refresh(_view_world_id, _timeline_filter)
			_timeline_filter = et.filter_mode
		"system_communication":
			var sc: SystemCommunicationPanel = load("res://ui/panels/system_communication_panel.tscn").instantiate()
			_content.add_child(sc)
			sc.setup(self)
			sc.refresh(_view_world_id, _selected_host_id)
			_selected_host_id = sc.host_id
		"quest_editor":
			var qe: PlayerQuestEditorPanel = load("res://ui/panels/player_quest_editor_panel.tscn").instantiate()
			_content.add_child(qe)
			qe.setup(self)
			qe.refresh(_view_world_id, _selected_host_id)
			_selected_host_id = qe.host_id
		"ai_settings":
			var aip: AISettingsPanel = load("res://ui/panels/ai_settings_panel.tscn").instantiate()
			_content.add_child(aip)
			aip.setup(self)
			aip.refresh()
		"artifact_collection":
			_title_label.text = "神器收藏"
			_subtitle_label.text = "获得后永久生效；固定能力，不升级、不升星、无随机词条、不可复制/分解/强化/觉醒。"
			_mount_inline_page("artifact_collection")
		"world_intel":
			_title_label.text = "世界情报"
			_subtitle_label.text = "圣天眼能看见更深处的隐情。"
			_mount_inline_page("world_intel")
		"world_pollution":
			_title_label.text = "世界污染面板"
			_subtitle_label.text = "污染数值、来源与净化进度仅在获得相应情报后可见。"
			_mount_inline_page("world_pollution")
		"world_ending":
			_title_label.text = "世界终局"
			_subtitle_label.text = "世界结局与宿主结局分别记录；崩溃世界已归档并释放投射门名额。"
			_mount_inline_page("world_ending")
		"peak_kill_list":
			_title_label.text = "飞升击杀名单"
			_subtitle_label.text = "宿主已达本界最高境界。清除其他最高境界修行者后方可独享飞升；查看情报并指定目标、发布击杀令。"
			_mount_inline_page("peak_kill_list")
		"ascension_platform":
			_title_label.text = "飞升台"
			_subtitle_label.text = "接引满足真实条件的宿主并保存其完整档案；不限制飞升名额。宿主会依据性格、记忆、关系与经历自主决定，飞升后原世界行动冻结，系统解绑但保留绑定历史。"
			_mount_inline_page("ascension_platform")
		"ascended_list":
			_title_label.text = "飞升者名录"
			_subtitle_label.text = "飞升台保存的飞升者完整档案名录，可查看来源世界、评级、记忆、关系、装备、伤情与编队位置。"
			_mount_inline_page("ascended_list")
		"ascended_profile":
			_title_label.text = "飞升者档案"
			_subtitle_label.text = "保留原世界身份、记忆、关系、目标、战斗与污染历史；不重新生成人物、不删除历史。"
			_mount_inline_page("ascended_profile")
		"celestial_treasury":
			_title_label.text = "神庭宝库"
			_subtitle_label.text = "超品道具只归属一个位置（宝库 / 已装备 / 结界 / 携带）；获取来源与流转历史可追溯，同一事件只结算一次。"
			_mount_inline_page("celestial_treasury")
		"training_arena":
			_title_label.text = "神庭演武场"
			_subtitle_label.text = "前卫 / 中卫 / 后卫三席编队与阵型组合；模拟战，不消耗生命、护具或护命次数。"
			_mount_inline_page("training_arena")
		"divine_barrier":
			_title_label.text = "神域结界"
			_subtitle_label.text = "结界耐久受建筑等级与嵌槽道具影响；天外之魔入侵警告与战役状态均来自真实进度。"
			_mount_inline_page("divine_barrier")
		"ascension_story":
			_title_label.text = "飞升纪事"
			_subtitle_label.text = "剧情由宿主真实人生、记忆、关系、系统与污染历史条件生成；选择不会改写结算事实。"
			_mount_inline_page("ascension_story")
		_:
			_title_label.text = ""
	_subtitle_label.visible = _subtitle_label.text != ""
	UIMotion.bind_buttons(_content)

func _mount_inline_page(panel_name: String) -> void:
	var path: String = "res://ui/panels/%s_panel.tscn" % panel_name
	var scene := load(path) as PackedScene
	if scene == null:
		_content.add_child(UiElements.label("页面场景缺失：%s" % panel_name, 14,
			Color(0.96, 0.60, 0.52), true, false, current_display_world()))
		return
	var page: WorldPageView = scene.instantiate()
	_content.add_child(page)
	page.setup(self)
	page.build_page()

func _make_rich_label(text: String, font_size: int = 13) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.selection_enabled = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("normal_font_size", font_size)
	label.add_theme_font_size_override("bold_font_size", font_size)
	label.add_theme_color_override("default_color", PixelTheme.PAPER)
	label.text = text
	return label

func _on_deploy_pressed(world_id: String, host_id: String) -> void:
	if _host_select_system_id == "":
		_set_status("没有可投放的系统", true)
		return
	var world: WorldInstance = world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	var paid: int = system_manager.get_deploy_cost(world)
	if game_state.request_deploy_system(_host_select_system_id, world_id, host_id):
		host = world.get_character(system_manager.get_system(_host_select_system_id).bound_host_id)
		var host_name: String = host.name if host != null else host_id
		_set_status("投放成功：%s 已绑定系统，花费 %d 信仰" % [host_name, paid], false)
		_host_select_system_id = ""
		_selected_host_id = host.character_id
		_selected_character_id = host.character_id
		var stays_in_current_world: bool = session.current_world_id == world_id
		open_world_view(world_id)
		if stays_in_current_world:
			event_manager.request_opening(world, host)
		return
	var reason: String = system_manager.get_deploy_block_reason(_host_select_system_id, world_id, host_id)
	_set_status("投放失败：%s" % (reason if reason != "" else "条件不满足"), true)
	_refresh_content()

# ---------------------------------------------------------------------------
# 世界观察
# ---------------------------------------------------------------------------

func _build_world_view_content() -> void:
	var current: WorldInstance = world_manager.get_world(_view_world_id)
	_world_view_panel = load("res://ui/panels/world_view_panel.tscn").instantiate()
	_content.add_child(_world_view_panel)
	_world_view_panel.setup(self, _view_world_id, _selected_region_id)
	if _current_panel == "atlas":
		_world_view_panel.show_atlas()
	else:
		_world_view_panel.refresh()

func _on_region_clicked(region_id: String) -> void:
	_selected_region_id = region_id
	_refresh_content()

func _on_return_main_pressed() -> void:
	game_state.request_return_to_main_world()

func _on_world_view_deploy_pressed(world_id: String) -> void:
	# 在世界观察中未投放时：返回主世界并打开该世界的宿主选择
	game_state.request_return_to_main_world()
	open_host_select(world_id)

# ---------------------------------------------------------------------------
# MVP 0.7：神器收藏 / 世界情报 / 世界污染 / 世界终局
# ---------------------------------------------------------------------------

const ARTIFACT_ABILITY_DESC := {
	"choose_host": "在投射门查看三位候选人的立绘与身世，并自主选择。",
	"world_deep_intel": "解锁世界深层情报：主要势力、势力关系、控制区域、观测到的强者、已识别其他宿主、世界污染等级、已发现污染区域、被侵蚀强者线索与特殊机缘线索。",
	"triple_candidate_exploration": "每次探索世界显现 3 个固定候选世界（均满足观测台星级上限）；仅可择一连接，关闭界面/切换/读档均不刷新候选；放弃整轮后方可重新探索。",
}

func _get_battle_panel() -> Node:
	return get_node_or_null("../../../BattleLayer/BattlePanel")

func _get_ritual() -> Node:
	return get_node_or_null("../../AscensionRitual")

func _skill_name_list(skill_ids: Array) -> Array[String]:
	var out: Array[String] = []
	for raw in skill_ids:
		var sid: String = str(raw)
		var sk: Dictionary = SkillDefinition.get_skill(sid)
		out.append(str(sk.get("name", "秘术")))
	return out
