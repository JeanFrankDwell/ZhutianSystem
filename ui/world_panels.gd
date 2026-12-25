extends Control
## 诸天系统供应商 0.4 功能面板集合（代码构建 UI，统一蓝金主题）：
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
@onready var invasion_manager: Node = get_node("../../../InvasionManager")
@onready var equipment_panel_ref: Node = null

var _backdrop: ColorRect
var _panel: PanelContainer
var _header_icon := TextureRect.new()
var _title_label: Label
var _subtitle_label: Label
var _status_label: Label
var _close_button: Button
var _scroll: ScrollContainer
var _content: VBoxContainer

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
# ---- MVP 0.8 面板状态 ----
var _selected_ascended_id: String = ""
var _ascended_filter: String = "all"
var _ascended_sort: String = "rank"
var _story_filter_ascended_id: String = ""
var _equipment_target_id: String = ""
var _formation_option_slots: Dictionary = {}
var _equipment_item_rows: Dictionary = {}

var _journey_slot := Control.new()
var _journey_notice := Label.new()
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
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0

	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.015, 0.025, 0.06, 0.62)
	_backdrop.anchor_left = 0.0
	_backdrop.anchor_top = 0.0
	_backdrop.anchor_right = 1.0
	_backdrop.anchor_bottom = 1.0
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	_apply_panel_size(false)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)

	_header_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_header_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_header_icon.custom_minimum_size = Vector2(34,34)
	_header_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_header_icon)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.add_theme_color_override("font_color", Color(0.96, 0.82, 0.46))
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	# 动画独立于每次刷新时重建的滚动区，留出右侧状态和关闭按钮。
	var slot := _journey_slot
	slot.hide()
	slot.custom_minimum_size = Vector2(422, 30)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(slot)
	slot.add_child(_journey_notice)
	_journey_notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_journey_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_journey_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_journey_notice.clip_text = true
	_journey_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_journey_notice.add_theme_font_size_override("font_size", 14)
	_journey_notice.add_theme_color_override("font_color", PixelTheme.JADE)
	var style := journey_style()
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	_journey_notice.add_theme_stylebox_override("normal", style)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.70, 0.92, 0.82))
	_status_label.visible = false
	_status_label.clip_text = true
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.custom_minimum_size.x = 336
	header.add_child(_status_label)

	_close_button = Button.new()
	_close_button.text = "关闭"
	_close_button.custom_minimum_size = Vector2(72, 30)
	_close_button.pressed.connect(_on_close_pressed)
	header.add_child(_close_button)
	UIMotion.bind_button(_close_button)

	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_size_override("font_size", 13)
	_subtitle_label.add_theme_color_override("font_color", Color(0.70, 0.84, 0.92))
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_subtitle_label)

	var sep := HSeparator.new()
	column.add_child(sep)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)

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

func _build_chapters() -> void:
	_title_label.text="浮生录"
	_subtitle_label.text="按时间倒序收录宿主的际遇。旧战报压缩后，仍可阅读前因与结局。"
	var w:WorldInstance=world_manager.get_world(_view_world_id)
	if w==null or w.focus_host()==null:
		_content.add_child(_make_label("尚未结缘。"))
		return
	var hero:=w.focus_host()
	var bp:=_get_battle_panel()
	var entries: Array=[]
	for rec in w.battle_history:
		var story:Dictionary=rec.get("source",{}).get("scene",{})
		if not story.is_empty() and story.cast[0]==hero.character_id:
			entries.append({"scene":story,"record":rec})
	for scene in w.world_flags.get("days_"+hero.character_id,[]):
		entries.append({"scene":scene,"record":{}})
	entries.sort_custom(func(a,b):return a.scene.day>b.scene.day)
	if entries.is_empty():
		_content.add_child(_make_label("初入江湖，故事尚未落笔。结缘数日后，留意第一张比武帖。"))
	for i in mini(40,entries.size()):
		var item:Dictionary=entries[i]
		var data:Dictionary=item.scene
		var row:=HBoxContainer.new()
		var words:=VBoxContainer.new()
		words.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var guest:=w.get_character(data.cast[1])
		if guest!=null:
			row.add_child(PortraitView.create_for_character(guest,w,Vector2(66,77)))
		row.add_child(words)
		words.add_child(_make_label("第 %d 天   ·   %s    %s" % [data.day,data.title,data.place],16,PixelTheme.GOLD))
		words.add_child(_make_label("%s  ×  %s" % [data.names[0],data.names[1]],13,PixelTheme.JADE))
		words.add_child(_make_label(str(data.lines[0][1]),13))
		var act:Button
		if item.record.is_empty():
			act=_make_button("阅读",bp.open_story.bind(w,data),108,36)
		else:
			act=_make_button("剧情与战斗" if item.record.get("record_type","")=="full" else "回顾剧情",bp.open_replay.bind(w.world_id,item.record.battle_id),108,36)
		act.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		row.add_child(act)
		_content.add_child(_make_card([row],6))

func _open_panel(panel_name: String) -> void:
	var was_visible: bool = visible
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
	if not was_visible:
		UIMotion.fade_in(_backdrop, 0.0, 0.14)
		UIMotion.pop_in(_panel, 0.0, 0.96, 0.16)
	UIMotion.fade_in(_content, 0.01, 0.1)

func _close_all() -> void:
	var was_world_view: bool = session.is_in_world()
	if was_world_view and session.is_in_world():
		game_state.request_return_to_main_world()
	_current_panel = ""
	visible = false
	if was_world_view:
		world_view_opened.emit(false)

func _on_close_pressed() -> void:
	if _current_panel == "world_view":
		_close_all()
	elif session.is_in_world():
		# 在世界内打开的功能面板：关闭后返回世界观察，而不是留下隐藏状态
		open_world_view(session.current_world_id)
	else:
		_current_panel = ""
		visible = false

func _on_session_changed(world_id: String, in_world: bool) -> void:
	var was_visible: bool = visible
	if in_world:
		_view_world_id = world_id
		_selected_region_id = ""
		_current_panel = "world_view"
		visible = true
		_apply_panel_size(true)
		world_view_opened.emit(true)
		_refresh_content()
		_scroll.scroll_vertical = 0
		_show_shell_motion(was_visible)
	else:
		_reset_journey()
		_view_world_id = ""
		_selected_region_id = ""
		_selected_host_id = ""
		_selected_character_id = ""
		if _current_panel in ["world_view","atlas","character_profile","relationship_graph","event_timeline","system_communication","quest_editor"]:
			_current_panel = ""
			visible = false
			world_view_opened.emit(false)

func _on_game_loaded() -> void:
	_reset_journey()
	map_motion.clear()
	_recycle_pending = ""
	# 读档 / 新游戏：关闭普通面板；若存档恢复了世界内会话则打开世界观察
	_first_return_announced = bool(game_state.first_faith_return_done)
	if session.is_in_world():
		var was_visible: bool = visible
		_view_world_id = session.current_world_id
		_current_panel = "world_view"
		visible = true
		_apply_panel_size(true)
		world_view_opened.emit(true)
		_refresh_content()
		_show_shell_motion(was_visible)
		return
	if _current_panel in ["world_view","atlas"]:
		_current_panel = ""
		visible = false
		world_view_opened.emit(false)
	elif _current_panel != "":
		_current_panel = ""
		visible = false

func close_panels_for_new_game() -> void:
	_current_panel = ""
	visible = false

# ---------------------------------------------------------------------------
# 事件与刷新
# ---------------------------------------------------------------------------

# 后台信号只安排一次刷新。切页和玩家主动操作仍可同步更新。
func _request_refresh() -> void:
	if visible and _current_panel != "ai_settings":
		set_process(true)

func _process(_delta: float) -> void:
	if not visible or _current_panel == "ai_settings":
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
	_refresh_content()

func _on_world_candidate_created(world: WorldInstance) -> void:
	if world == null:
		return
	_set_status("发现新世界：%s（%d 星）" % [world.name, world.stars], false)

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
	var quest_name: String = quest_manager.get_quest_title(quest) if str(quest.get("source", "")) == quest_manager.SOURCE_PLAYER else quest_manager.get_quest_name(str(quest.get("quest_id", "")))
	_set_status("%s 完成「%s」" % [host_name, quest_name], false)

func _on_event_recorded(event: Dictionary) -> void:
	# 主世界只接受主世界事件；投射世界事件仅在当前正停留在该世界时刷新对应面板，避免回主世界后仍被旧世界事件刷屏。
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
			_build_chapters()
		"observatory":
			_title_label.text = "诸天观测台"
			_build_observatory_content()
		"lab":
			_title_label.text = "系统研究院"
			_build_lab_content()
		"gate":
			_title_label.text = "诸天投射门"
			_build_gate_content()
		"host_select":
			_title_label.text = "投放系统"
			_build_host_select_content()
		"world_view", "atlas":
			_build_world_view_content()
		"character_profile":
			var cp := CharacterProfilePanel.new()
			_content.add_child(cp)
			cp.setup(self)
			cp.refresh(_view_world_id, _selected_character_id)
			_selected_character_id = cp.character_id
		"relationship_graph":
			var rg := RelationshipGraphPanel.new()
			_content.add_child(rg)
			rg.setup(self)
			rg.refresh(_view_world_id, _selected_character_id)
			_selected_character_id = rg.character_id
		"event_timeline":
			var et := EventTimelinePanel.new()
			_content.add_child(et)
			et.setup(self)
			et.refresh(_view_world_id, _timeline_filter)
			_timeline_filter = et.filter_mode
		"system_communication":
			var sc := SystemCommunicationPanel.new()
			_content.add_child(sc)
			sc.setup(self)
			sc.refresh(_view_world_id, _selected_host_id)
			_selected_host_id = sc.host_id
		"quest_editor":
			var qe := PlayerQuestEditorPanel.new()
			_content.add_child(qe)
			qe.setup(self)
			qe.refresh(_view_world_id, _selected_host_id)
			_selected_host_id = qe.host_id
		"ai_settings":
			var aip := AISettingsPanel.new()
			_content.add_child(aip)
			aip.setup(self)
			aip.refresh()
		"artifact_collection":
			_title_label.text = "神器收藏"
			_subtitle_label.text = "获得后永久生效；固定能力，不升级、不升星、无随机词条、不可复制/分解/强化/觉醒。"
			_build_artifact_collection_content()
		"world_intel":
			_title_label.text = "世界情报"
			_subtitle_label.text = "圣天眼能看见更深处的隐情。"
			_build_world_intel_content()
		"world_pollution":
			_title_label.text = "世界污染面板"
			_subtitle_label.text = "污染数值、来源与净化进度仅在获得相应情报后可见。"
			_build_world_pollution_content()
		"world_ending":
			_title_label.text = "世界终局"
			_subtitle_label.text = "世界结局与宿主结局分别记录；崩溃世界已归档并释放投射门名额。"
			_build_world_ending_content()
		"ascension_platform":
			_title_label.text = "飞升台"
			_subtitle_label.text = "接引满足真实条件的宿主并保存其完整档案；不限制飞升名额。宿主会依据性格、记忆、关系与经历自主决定，飞升后原世界行动冻结，系统解绑但保留绑定历史。"
			_build_ascension_platform_content()
		"ascended_list":
			_title_label.text = "飞升者名录"
			_subtitle_label.text = "飞升台保存的飞升者完整档案名录，可查看来源世界、评级、记忆、关系、装备、伤情与编队位置。"
			_build_ascended_list_content()
		"ascended_profile":
			_title_label.text = "飞升者档案"
			_subtitle_label.text = "保留原世界身份、记忆、关系、目标、战斗与污染历史；不重新生成人物、不删除历史。"
			_build_ascended_profile_content()
		"celestial_treasury":
			_title_label.text = "神庭宝库"
			_subtitle_label.text = "超品道具只归属一个位置（宝库 / 已装备 / 结界 / 携带）；获取来源与流转历史可追溯，同一事件只结算一次。"
			_build_celestial_treasury_content()
		"training_arena":
			_title_label.text = "神庭演武场"
			_subtitle_label.text = "前卫 / 中卫 / 后卫三席编队与阵型组合；模拟战，不消耗生命、护具或护命次数。"
			_build_training_arena_content()
		"divine_barrier":
			_title_label.text = "神域结界"
			_subtitle_label.text = "结界耐久受建筑等级与嵌槽道具影响；天外之魔入侵警告与战役状态均来自真实进度。"
			_build_divine_barrier_content()
		"ascension_story":
			_title_label.text = "飞升纪事"
			_subtitle_label.text = "剧情由宿主真实人生、记忆、关系、系统与污染历史条件生成；选择不会改写结算事实。"
			_build_ascension_story_content()
		_:
			_title_label.text = ""
	_subtitle_label.visible = _subtitle_label.text != ""
	UIMotion.bind_buttons(_content)

# ---------------------------------------------------------------------------
# 通用小部件
# ---------------------------------------------------------------------------

func _make_label(text: String, font_size: int = 14, color: Color = Color(0.93, 0.90, 0.80), wrap: bool = true, expand: bool = false) -> Label:
	var label := Label.new()
	if _current_panel!="ai_settings" and ("_" in text or "{" in text):
		var w:WorldInstance=world_manager.get_world(_view_world_id) if not _view_world_id.is_empty() else null
		text=w.display_text(text) if w!=null else WorldInstance.clean_ui(text)
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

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

func _make_section(title: String) -> Label:
	var label := _make_label(title, 16, Color(0.96, 0.82, 0.46), false)
	label.custom_minimum_size = Vector2(0, 26)
	var stripe := PixelTheme._flat(Color("23485066"), PixelTheme.GOLD_DIM, 0, 9, 2)
	stripe.border_width_left = 3
	label.add_theme_stylebox_override("normal", stripe)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func _make_separator() -> HSeparator:
	return HSeparator.new()

func _make_button(text: String, callback: Callable, min_width: float = 120.0, height: float = 32.0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(min_width, height)
	if callback.is_valid():
		button.pressed.connect(callback)
	UIMotion.bind_button(button)
	return button

func _make_card(children: Array, padding: int = 10) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", PixelTheme.card_box(float(padding + 4)))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	for child in children:
		if child is Node:
			box.add_child(child)
	card.add_child(box)
	return card

func _get_world_region_names(world: WorldInstance) -> String:
	var names: Array[String] = []
	for region in world.regions:
		if typeof(region) == TYPE_DICTIONARY:
			names.append(str(region.get("name", region.get("region_id", ""))))
	return "、".join(names)

func _get_world_faction_names(world: WorldInstance) -> String:
	var names: Array[String] = []
	for faction in world.factions:
		if typeof(faction) == TYPE_DICTIONARY:
			names.append(str(faction.get("name", faction.get("faction_id", ""))))
	return "、".join(names)

func _describe_character_brief(world: WorldInstance, template: WorldDefinition, character: CharacterInstance) -> String:
	var realm_name: String = template.get_realm_name(character.realm) if template != null else "未知"
	var talent_name: String = str(character.talent.get("name", "凡骨"))
	return "%s · %d 岁 · 性格%s · 天赋%s · 境界%s · %s" % [
		character.name, character.age, character.personality, talent_name, realm_name,
		world.get_faction_name(character.faction_id),
	]

func _host_action_label(host: CharacterInstance) -> String:
	return HostBehavior.get_action_name(str(host.action_state))

# ---------------------------------------------------------------------------
# 观测台
# ---------------------------------------------------------------------------

func _build_observatory_content() -> void:
	var obs: BuildingInstance = building_manager.get_instance_by_building_id("observatory")
	var wm_block: String = world_manager.get_observatory_block_reason()
	_subtitle_label.text = "观测诸天星辰，探索未知世界。探索消耗信仰，发现候选世界后需接受并连接才能投放系统。"
	if obs == null:
		_content.add_child(_make_card([
			_make_label("尚未建造「诸天观测台」", 15, Color(0.98, 0.88, 0.60)),
			_make_label("请先在主世界地图上建造诸天观测台（基础成本 20 信仰），建成后方可探索世界。", 13),
		]))
	else:
		var obs_def: BuildingDefinition = building_manager.get_definition("observatory")
		var max_star: int = world_manager.get_max_explorable_star()
		var base_cost: int = world_manager.get_exploration_base_cost()
		var discount: int = world_manager.get_exploration_discount()
		var cost: int = world_manager.get_exploration_cost()
		var combo_active: bool = building_manager.has_combo("stargate_resonance")
		var cost_line: String = "探索费用：%d 信仰" % cost
		if discount > 0:
			cost_line += "（基础 %d − 星门共鸣减免 %d）" % [base_cost, discount]
		else:
			cost_line += "（基础 %d；与诸天投射门相邻激活「星门共鸣」可减免 2）" % base_cost
		_content.add_child(_make_card([
			_make_label("观测台等级：Lv.%d / %d ｜ 状态：%s ｜ 可探索最高星级：%d 星" % [
				obs.level, obs_def.max_level if obs_def != null else obs.level,
				"启用中" if obs.enabled else "已停用", max_star,
			], 14, Color(0.96, 0.88, 0.68), true),
			_make_label(cost_line, 13, Color(0.75, 0.88, 0.94), true),
			_make_label("已发现世界总数：%d ｜ 当前候选世界：%d ｜ 星门共鸣：%s" % [
				world_manager.get_discovered_world_count(), world_manager.get_candidate_count(),
				"已激活" if combo_active else "未激活",
			], 13, Color(0.78, 0.84, 0.88), true),
			_make_label("诸天生态：新发现世界有 %d%% 概率为竞争世界、%d%% 概率存在天魔污染（独立判定）；污染可能演化为世界灾变。拥有诸天镜时一次探索显现 3 个候选世界，仅可择一连接。" % [
				int(round(CompetitionManager.get_competition_chance() * 100.0)),
				int(round(CorruptionManager.get_corruption_chance() * 100.0)),
			], 12, Color(0.76, 0.86, 0.92), true),
		]))
		var reason: String = world_manager.get_exploration_block_reason()
		if reason != "":
			_content.add_child(_make_label("当前无法探索：%s" % reason, 13, Color(0.96, 0.60, 0.52)))
		var explore_btn: Button = _make_button("探索新世界（%d 信仰）" % cost, _on_explore_pressed, 200, 36)
		explore_btn.disabled = reason != ""
		var explore_row := HBoxContainer.new()
		explore_row.add_theme_constant_override("separation", 10)
		explore_row.add_child(explore_btn)
		explore_row.add_child(_make_label("每次探索消耗 %d 信仰；失败不扣费；每次发现 %d 个候选世界（仅择一连接）。" % [cost, world_manager.get_exploration_candidate_count()], 12, Color(0.68, 0.74, 0.80), true, true))
		explore_row.add_child(_make_button("神器收藏", open_artifact_collection, 96, 32))
		_content.add_child(explore_row)

	_content.add_child(_make_separator())

	# 候选世界（诸天镜：固定 3 候选；仅可选择其一连接）
	var candidate_worlds: Array[WorldInstance] = world_manager.get_candidate_worlds()
	if not candidate_worlds.is_empty():
		var total: int = candidate_worlds.size()
		var round_title: String = "候选世界（%d 个 · 仅可择一连接）" % total if total > 1 else "候选世界"
		_content.add_child(_make_section(round_title))
		for idx in range(total):
			var candidate: WorldInstance = candidate_worlds[idx]
			var template: WorldDefinition = world_manager.get_world_definition(candidate)
			var lines: Array = []
			lines.append(_make_label("【候选 %d/%d】%s · %d 星世界 · %s" % [idx + 1, total, candidate.name, candidate.stars, str(template.display_name) if template != null else ""], 16, Color(0.98, 0.88, 0.60), false))
			lines.append(_make_label({"qingyun_world":"山川灵秀，仙门林立，求道者常在云中遇见同路人。","cangxuan_world":"灵泉散落荒原，城邦与部族争夺水脉。","chiyuan_world":"灰烬覆盖大地，长夜中仍有人守灯。"}.get(candidate.template_id,"天地未明，静待宿主探索。"), 13, Color(0.84, 0.86, 0.84), true))
			if template != null:
				lines.append(_make_label(_cultivation_line(template, candidate.stars), 12, Color(0.80, 0.90, 0.86), true))
			lines.append(_make_label("可见状态：%s ｜ 连接状态：候选（不占用投射门名额） ｜ 世界时间：第 %d 天" % [
				_state_tags_text(IntelManager.get_visible_state_tags(candidate)), maxi(1, candidate.world_time),
			], 12, Color(0.74, 0.86, 0.92), true))
			lines.append(_make_label("此界另有天选者，投放后方知敌友。" if candidate.is_competition_world() else "尚无其他系统的踪迹。", 13))
			var signs: Array = IntelManager.get_visible_anomaly_signs(candidate)
			if not signs.is_empty():
				var sign_texts: Array[String] = []
				for sg in signs:
					if typeof(sg) == TYPE_DICTIONARY:
						sign_texts.append("%s〔%s〕" % [str(sg.get("text", "")), _confidence_label(str(sg.get("confidence", "suspected")))])
				lines.append(_make_label("异常迹象：%s" % "；".join(sign_texts), 12, Color(0.86, 0.74, 0.90), true))
			if IntelManager.is_deep_unlocked(candidate):
				var dv: Dictionary = IntelManager.get_world_pollution_view(candidate)
				lines.append(_make_label("圣天眼观测：污染 %d（%s）｜ 已发现污染源 %d ｜ 净化进度 %.1f%%" % [
					int(round(float(dv.get("value", 0.0) if dv.get("value", null) != null else 0.0))),
					str(dv.get("stage_name", "未知")), (dv.get("discovered_sources", []) as Array).size(),
					float(dv.get("purification_progress", 0.0)),
				], 12, Color(0.84, 0.72, 0.94), true))
			var connect_reason: String = world_manager.get_connect_block_reason(candidate.world_id)
			if connect_reason != "":
				lines.append(_make_label("暂时无法连接：%s" % connect_reason, 13, Color(0.96, 0.60, 0.52)))
			var buttons := HBoxContainer.new()
			buttons.add_theme_constant_override("separation", 10)
			var accept_btn: Button = _make_button("接受并连接（占用 1 个投射门名额）", _on_accept_candidate_pressed.bind(candidate.world_id), 290, 34)
			accept_btn.disabled = connect_reason != ""
			buttons.add_child(accept_btn)
			if total == 1:
				buttons.add_child(_make_button("放弃候选", _on_abandon_candidate_pressed.bind(candidate.world_id), 120, 34))
			lines.append(buttons)
			_content.add_child(_make_card(lines))
		if total > 1:
			_content.add_child(_make_label("本轮候选世界在生成时已固定；关闭界面、切换或读档不会刷新候选。仅在选择一个世界后其余候选关闭；放弃整轮后方可重新探索。", 12, Color(0.72, 0.80, 0.86)))
			_content.add_child(_make_button("放弃整轮候选", _on_abandon_candidate_round_pressed, 150, 32))
	else:
		_content.add_child(_make_section("候选世界"))
		_content.add_child(_make_label("当前没有候选世界。点击上方「探索新世界」开始探索。", 13, Color(0.74, 0.78, 0.82)))

	# 已连接世界概览
	if world_manager.get_connected_count() > 0:
		_content.add_child(_make_separator())
		_content.add_child(_make_section("已连接世界（%d / 容量 %d）" % [world_manager.get_connected_count(), building_manager.get_world_capacity()]))
		for world in world_manager.get_connected_worlds():
			var host: CharacterInstance = world.focus_host()
			var host_text: String = "未投放系统" if host == null else "宿主 %s · %s" % [host.name, _host_action_label(host)]
			var row_card_children: Array = []
			var connected_template: WorldDefinition = world_manager.get_world_definition(world)
			if connected_template != null:
				row_card_children.append(_make_label(_cultivation_line(connected_template, world.stars), 12, PixelTheme.PAPER))
			row_card_children.append(_make_label("%s · %d 星 · 第 %d 天 · %s%s" % [world.name, world.stars, world.world_time, host_text, " ｜ 竞争世界（其他宿主 %d 名）" % world.get_competitor_host_ids().size() if world.is_competition_world() else ""], 14, Color(0.92, 0.90, 0.82), true))
			var row_btns := HBoxContainer.new()
			row_btns.add_theme_constant_override("separation", 10)
			row_btns.add_child(_make_button("查看世界", _on_open_world_view_pressed.bind(world.world_id), 110, 30))
			row_card_children.append(row_btns)
			_content.add_child(_make_card(row_card_children, 8))

func _world_state_label(state: String) -> String:
	match state:
		"normal":
			return "正常"
		"contested":
			return "争夺中"
		"corrupted":
			return "受污染"
		"collapsed":
			return "已崩溃"
	return state

func _state_tags_text(tags: Array) -> String:
	var out: Array[String] = []
	for t in tags:
		match str(t):
			"normal": out.append("正常")
			"system_competition": out.append("竞争")
			"demon_corruption": out.append("天魔污染")
			"world_disaster": out.append("世界灾变")
			"collapsed": out.append("已崩溃")
			_: out.append(str(t))
	return " / ".join(out) if not out.is_empty() else "正常"

func _confidence_label(c: String) -> String:
	match c:
		"confirmed": return "已确认"
		"suspected": return "疑似"
	return "未知"

func _on_abandon_candidate_round_pressed() -> void:
	if world_manager.abandon_candidate_round():
		_set_status("已放弃整轮候选世界，可重新探索", false)
	else:
		_set_status("放弃失败：当前没有候选轮次", true)
	_refresh_content()

func _on_explore_pressed() -> void:
	var result: Dictionary = game_state.request_explore_world()
	if bool(result.get("ok", false)):
		var world: WorldInstance = result.get("world", null)
		var cost: int = int(result.get("cost", 0))
		if world != null:
			_set_status("探索成功：发现 %s（%d 星%s），消耗 %d 信仰" % [world.name, world.stars, " · 竞争世界" if world.is_competition_world() else "", cost], false)
		else:
			_set_status("探索成功", false)
	else:
		_set_status("无法探索：%s" % str(result.get("reason", "未知原因")), true)
	_refresh_content()

func _on_accept_candidate_pressed(world_id: String) -> void:
	if game_state.request_accept_candidate(world_id):
		_set_status("已接受候选世界并建立正式连接", false)
	else:
		var reason: String = world_manager.get_connect_block_reason(world_id)
		_set_status("无法连接：%s" % (reason if reason != "" else "条件不满足"), true)
	_refresh_content()

func _on_abandon_candidate_pressed(world_id: String) -> void:
	if game_state.request_abandon_candidate(world_id):
		_set_status("已放弃候选世界", false)
	else:
		_set_status("放弃失败：候选世界不存在", true)
	_refresh_content()

func _on_open_world_view_pressed(world_id: String) -> void:
	open_world_view(world_id)

# ---------------------------------------------------------------------------
# 研究院
# ---------------------------------------------------------------------------

func _build_lab_content() -> void:
	_subtitle_label.text = "研发系统并抽取词条。研发消耗信仰，按神域时辰 推进；完成后可在诸天投射门投放给宿主。"
	var lab: BuildingInstance = building_manager.get_instance_by_building_id("system_lab")
	var multiplier: float = building_manager.get_research_time_multiplier()
	var multiplier_percent: int = int(round(multiplier * 100.0))
	var slots: int = building_manager.get_affix_capacity()
	var wisdom_active: bool = building_manager.has_combo("divine_wisdom")
	if lab == null:
		_content.add_child(_make_card([
			_make_label("尚未建造「系统研究院」", 15, Color(0.98, 0.88, 0.60)),
			_make_label("请先在主世界建造系统研究院（3×2，基础成本 30 信仰），解锁系统研发与词条槽位。", 13),
		]))
	else:
		var lab_def: BuildingDefinition = building_manager.get_definition("system_lab")
		var lab_line: String = "研究院等级：Lv.%d / %d ｜ 状态：%s ｜ 词条槽位：%d ｜ 研发耗时倍率：%d%%" % [
			lab.level, lab_def.max_level if lab_def != null else lab.level,
			"启用中" if lab.enabled else "已停用", slots, multiplier_percent,
		]
		var combo_line: String = ("神庭智慧已激活：研发耗时 -20%（按配置取整）" if wisdom_active else "与主神殿相邻可激活「神庭智慧」，研发耗时 -20%")
		_content.add_child(_make_card([
			_make_label(lab_line, 14, Color(0.96, 0.88, 0.68), true),
			_make_label(combo_line, 13, Color(0.75, 0.88, 0.94), true),
			_make_label("词条槽位随研究院等级提升（Lv.1~5：1/1/2/2/3）；当前槽位 %d，词条不会重复。" % slots, 12, Color(0.72, 0.78, 0.84), true),
		]))

	_content.add_child(_make_separator())
	_content.add_child(_make_section("可研发系统"))

	for def in system_manager.get_system_definitions_in_order():
		var type_id: String = str(def.get("system_type_id", ""))
		var cost: int = system_manager.get_research_cost(type_id)
		var base_ticks: int = system_manager.get_base_research_ticks(type_id)
		var effective_ticks: int = system_manager.get_effective_research_ticks(type_id)
		var affix_ids: Array[String] = system_manager.get_available_affix_ids(type_id)
		var affix_names: Array[String] = []
		for aid in affix_ids:
			affix_names.append(system_manager.get_affix_name(aid))
		var card_children: Array = []
		card_children.append(_make_label(str(def.get("name", type_id)), 16, Color(0.98, 0.88, 0.60), false))
		card_children.append(_make_label(str(def.get("description", "")), 13, Color(0.86, 0.88, 0.86)))
		var time_line: String = "研发费用：%d 信仰 ｜ 基础耗时：%d 时辰" % [cost, base_ticks]
		if absf(multiplier - 1.0) > 0.0001:
			time_line += " → 实际耗时：%d 时辰（神庭智慧 -20%%，倍率 %d%%）" % [effective_ticks, multiplier_percent]
		else:
			time_line += " ｜ 实际耗时：%d 时辰（当前无神庭智慧加成）" % effective_ticks
		card_children.append(_make_label(time_line, 13, Color(0.78, 0.88, 0.94)))
		card_children.append(_make_label("词条槽位：%d ｜ 可抽取词条池：%s" % [slots, "、".join(affix_names)], 13, Color(0.82, 0.88, 0.86)))
		# 当前是否正在研发该类型
		var researching_this: SystemInstance = null
		for system in system_manager.get_all_systems():
			if system.is_researching() and system.system_type_id == type_id:
				researching_this = system
		if researching_this != null:
			var progress: Dictionary = system_manager.get_research_progress(researching_this.system_id)
			card_children.append(_make_label("研发中：%s ｜ 剩余 %d / %d 时辰（%d%%）" % [
				system_manager.get_system_name(type_id), int(progress.get("remaining", 0)), int(progress.get("total", 0)),
				int(round(float(progress.get("percent", 0.0)) * 100.0)),
			], 13, Color(0.72, 0.94, 0.86)))
			var progress_bar := ProgressBar.new()
			progress_bar.custom_minimum_size = Vector2(0, 18)
			progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			progress_bar.min_value = 0.0
			progress_bar.max_value = 1.0
			progress_bar.value = float(progress.get("percent", 0.0))
			progress_bar.show_percentage = false
			card_children.append(progress_bar)
			var busy_btn: Button = _make_button("研发中…", Callable(), 150, 34)
			busy_btn.disabled = true
			card_children.append(busy_btn)
		else:
			var reason: String = system_manager.get_research_block_reason(type_id)
			if reason != "":
				card_children.append(_make_label("暂时无法研发：%s" % reason, 13, Color(0.96, 0.60, 0.52)))
			var start_btn: Button = _make_button("开始研发（%d 信仰）" % cost, _on_start_research_pressed.bind(type_id), 190, 34)
			start_btn.disabled = reason != ""
			card_children.append(start_btn)
		_content.add_child(_make_card(card_children))

	_content.add_child(_make_separator())
	_content.add_child(_make_section("词条说明（含战斗词条：护命/知险/迅捷/嗜战/孤注）"))
	for affix_id in system_manager.get_all_affix_ids():
		var adef: Dictionary = system_manager.get_affix_definition(str(affix_id))
		_content.add_child(_make_label("◆ %s：%s" % [str(adef.get("name", "特殊词条")), str(adef.get("description", ""))], 13, Color(0.86, 0.88, 0.84)))

	# 已研发 / 研发中的已制作的系统
	_content.add_child(_make_separator())
	_content.add_child(_make_section("已制作的系统"))
	var systems: Array[SystemInstance] = system_manager.get_all_systems()
	if systems.is_empty():
		_content.add_child(_make_label("尚未研发任何系统。", 13, Color(0.74, 0.78, 0.82)))
	else:
		for system in systems:
			var def: Dictionary = system_manager.get_system_definition(system.system_type_id)
			var state_text: String = ""
			if system.is_researching():
				state_text = "研发中 · 剩余 %d / %d 时辰" % [system.research_ticks_remaining, system.research_total_ticks]
			else:
				state_text = "研发完成"
			var deploy_text: String = "待投放"
			if system.is_deployed():
				var dworld: WorldInstance = world_manager.get_world(system.bound_world_id)
				var dhost: CharacterInstance = dworld.get_character(system.bound_host_id) if dworld != null else null
				deploy_text = "已投放至 %s → 宿主 %s" % [dworld.name if dworld != null else "未知世界", dhost.name if dhost != null else "昔日宿主"]
			var affix_text: String = "—"
			if not system.affixes.is_empty():
				var anames: Array[String] = []
				for aid in system.affixes:
					anames.append(system_manager.get_affix_name(str(aid)))
				affix_text = "、".join(anames)
			_content.add_child(_make_card([
				_make_label("%s ｜ 系统性格：%s" % [str(def.get("name", system.system_type_id)), system.personality], 14, Color(0.96, 0.88, 0.68), true),
				_make_label("状态：%s ｜ 投放：%s ｜ 词条：%s" % [state_text, deploy_text, affix_text], 13),
			], 8))
			var refund: int = system_manager.recycle_value(system)
			if refund > 0:
				var caption := "确认拆解并回收" if _recycle_pending == system.system_id else "回收 · 返还 %d 信仰" % refund
				_content.add_child(_make_button(caption, _recycle.bind(system.system_id), 200, 32))
				if _recycle_pending == system.system_id:
					_content.add_child(_make_button("取消回收", func(): _recycle_pending = ""; _refresh_content()))


func _recycle(id: String) -> void:
	if _recycle_pending == id:
		var amount: int = system_manager.recycle_system(id)
		_recycle_pending = ""
		_set_status("回收完成，返还 %d 信仰。" % amount if amount > 0 else "当前无法回收。", amount <= 0)
	else:
		_recycle_pending = id
	_refresh_content()

func _on_start_research_pressed(system_type_id: String) -> void:
	if game_state.request_start_research(system_type_id):
		var effective: int = system_manager.get_effective_research_ticks(system_type_id)
		_set_status("开始研发「%s」，预计 %d 个时辰 完成" % [system_manager.get_system_name(system_type_id), effective], false)
	else:
		var reason: String = system_manager.get_research_block_reason(system_type_id)
		_set_status("无法开始研发：%s" % (reason if reason != "" else "条件不满足"), true)
	_refresh_content()

# ---------------------------------------------------------------------------
# 投射门
# ---------------------------------------------------------------------------

func _build_gate_content() -> void:
	_subtitle_label.text = "诸天投射门负责与已发现世界建立正式连接并投放系统。每座投射门拥有 1 个连接名额，升级可提高容量。"
	var gate: BuildingInstance = building_manager.get_instance_by_building_id("projection_gate")
	var capacity: int = building_manager.get_world_capacity()
	var connected_count: int = world_manager.get_connected_count()
	if gate == null:
		_content.add_child(_make_card([
			_make_label("尚未建造「诸天投射门」", 15, Color(0.98, 0.88, 0.60)),
			_make_label("请先在主世界建造诸天投射门（2×2，基础成本 30 信仰）。没有投射门时，候选世界无法建立连接，系统也无法投放。", 13),
		]))
	else:
		var gate_def: BuildingDefinition = building_manager.get_definition("projection_gate")
		_content.add_child(_make_card([
			_make_label("投射门等级：Lv.%d / %d ｜ 状态：%s ｜ 连接容量：%d ｜ 已占用：%d" % [
				gate.level, gate_def.max_level if gate_def != null else gate.level,
				"启用中" if gate.enabled else "已停用", capacity, connected_count,
			], 14, Color(0.96, 0.88, 0.68), true),
			_make_label("连接规则：候选世界不占名额；接受候选即建立连接并占用 1 个名额；同一世界不能重复连接；停用投射门后无法连接或投放。", 12, Color(0.75, 0.84, 0.90)),
		]))
		if capacity <= 0:
			_content.add_child(_make_label("投射门未启用或容量为 0，无法连接世界或投放系统。", 13, Color(0.96, 0.60, 0.52)))

	_content.add_child(_make_separator())
	_content.add_child(_make_section("已连接世界"))

	var connected: Array[WorldInstance] = world_manager.get_connected_worlds()
	if connected.is_empty():
		_content.add_child(_make_label("尚未连接任何世界。请前往诸天观测台探索并接受候选世界。", 13, Color(0.74, 0.78, 0.82)))
		var goto_obs: Button = _make_button("前往观测台", open_observatory, 140, 32)
		_content.add_child(goto_obs)
	else:
		for world in connected:
			var host: CharacterInstance = world.focus_host()
			var host_text: String = "未投放系统"
			if host != null:
				var sys_name: String = "未知系统"
				var sys: SystemInstance = system_manager.get_system(host.system_id)
				if sys != null:
					sys_name = system_manager.get_system_name(sys.system_type_id)
				host_text = "宿主 %s（%s）· %s" % [host.name, HostBehavior.get_action_name(host.action_state), sys_name]
			var mode_text: String = "观察型（后台成长）" if world.interaction_mode == WorldInstance.INTERACTION_OBSERVING else "交互型（正在世界内）"
			var card_children: Array = []
			card_children.append(_make_label("%s · %d 星 ｜ 第 %d 天 ｜ %s" % [world.name, world.stars, world.world_time, mode_text], 15, Color(0.98, 0.88, 0.60), true))
			card_children.append(_make_label("宿主状态：%s ｜ 已投放系统 %d 个 ｜ 累计信仰贡献 %d" % [host_text, world.deployed_system_ids.size(), world.faith_contribution], 13))
			var wtpl: WorldDefinition = world_manager.get_world_definition(world)
			if wtpl != null:
				card_children.append(_make_label(_cultivation_line(wtpl, world.stars), 12, Color(0.80, 0.90, 0.86)))
			card_children.append(_make_label("三生司命盘已点亮，可选定一位宿主。" if ArtifactManager.owns("fate_compass") else "随机结缘。首次信仰回流后，可在神器收藏领取三生司命盘。", 12, Color(0.72, 0.80, 0.86)))
			var btn_row := HBoxContainer.new()
			btn_row.add_theme_constant_override("separation", 10)
			var has_active_system: bool = world.get_host() != null or world.focus_host() != null or not world.deployed_system_ids.is_empty()
			if has_active_system:
				card_children.append(_make_label("此界已投放系统，当前宿主飞升前不可再次投放。", 12, Color(0.74, 0.88, 0.80)))
			else:
				var select_host_btn: Button = _make_button("投放系统", _on_select_host_pressed.bind(world.world_id), 210, 34)
				btn_row.add_child(select_host_btn)
			btn_row.add_child(_make_button("进入世界", _on_enter_world_pressed.bind(world.world_id), 120, 34))
			card_children.append(btn_row)
			_content.add_child(_make_card(card_children))

	# 候选世界提示
	var candidate: WorldInstance = world_manager.get_candidate_world()
	if candidate != null:
		_content.add_child(_make_separator())
		var c_reason: String = world_manager.get_connect_block_reason(candidate.world_id)
		_content.add_child(_make_card([
			_make_label("发现候选世界：%s（%d 星），尚未建立连接。" % [candidate.name, candidate.stars], 14, Color(0.98, 0.88, 0.60)),
			_make_label("候选世界不占用连接名额，接受后才占用。" if c_reason == "" else "当前无法连接：%s" % c_reason, 13, Color(0.82, 0.86, 0.84) if c_reason == "" else Color(0.96, 0.60, 0.52)),
		], 8))

	# 可投放系统概览
	_content.add_child(_make_separator())
	_content.add_child(_make_section("待投放系统"))
	var idle: Array[SystemInstance] = system_manager.get_idle_researched_systems()
	if idle.is_empty():
		_content.add_child(_make_label("暂无已研发待投放的系统。请在系统研究院完成一次研发。", 13, Color(0.74, 0.78, 0.82)))
	else:
		for system in idle:
			var anames: Array[String] = []
			for aid in system.affixes:
				anames.append(system_manager.get_affix_name(str(aid)))
			_content.add_child(_make_label("◆ %s · %s ｜ 词条：%s ｜ 投放费用 %d 信仰" % [
				system.personality, system_manager.get_system_name(system.system_type_id),
				"、".join(anames) if not anames.is_empty() else "无", system_manager.get_deploy_cost(),
			], 13, Color(0.86, 0.90, 0.86)))

func _on_select_host_pressed(world_id: String) -> void:
	open_host_select(world_id)

func _on_enter_world_pressed(world_id: String) -> void:
	open_world_view(world_id)

# ---------------------------------------------------------------------------
# 宿主选择
# ---------------------------------------------------------------------------

func _build_host_select_content() -> void:
	var world: WorldInstance = world_manager.get_connected_world(_host_select_world_id)
	if world == null:
		_subtitle_label.text = ""
		_content.add_child(_make_label("目标世界不存在或尚未建立连接，无法投放系统。", 14, Color(0.96, 0.60, 0.52)))
		_content.add_child(_make_button("返回投射门", open_gate, 130, 32))
		return
	var template: WorldDefinition = world_manager.get_world_definition(world)
	var has_active_system: bool = world.get_host() != null or world.focus_host() != null or not world.deployed_system_ids.is_empty()
	_subtitle_label.text = "目标世界：%s（%d 星，第 %d 天）｜ 投放消耗 %d 信仰。投放成功后宿主将开始自主行动并领取系统任务。" % [
		world.name, world.stars, world.world_time, system_manager.get_deploy_cost(),
	]
	var back_btn: Button = _make_button("← 返回投射门", open_gate, 130, 30)
	_content.add_child(back_btn)
	if has_active_system:
		_content.add_child(_make_label("此界宿主已绑定系统，当前宿主飞升前不可重复投放；下方候选仅作观察展示。", 13, Color(0.96, 0.64, 0.52)))

	# 系统选择
	var idle: Array[SystemInstance] = system_manager.get_idle_researched_systems()
	if idle.is_empty():
		_content.add_child(_make_card([
			_make_label("没有可投放的系统", 15, Color(0.98, 0.88, 0.60)),
			_make_label("请先在系统研究院完成一次系统研发，再返回此处选择宿主投放。", 13),
		]))
	else:
		var system_row := HBoxContainer.new()
		system_row.add_theme_constant_override("separation", 10)
		system_row.add_child(_make_label("选择要投放的系统：", 14, Color(0.92, 0.90, 0.82), false))
		var option := OptionButton.new()
		option.custom_minimum_size = Vector2(520, 32)
		var selected_index: int = 0
		var valid_selection: bool = false
		for i in range(idle.size()):
			var sys: SystemInstance = idle[i]
			var anames: Array[String] = []
			for aid in sys.affixes:
				anames.append(system_manager.get_affix_name(str(aid)))
			option.add_item("%s · %s（词条：%s）" % [sys.personality, system_manager.get_system_name(sys.system_type_id), "、".join(anames) if not anames.is_empty() else "无"])
			if sys.system_id == _host_select_system_id:
				selected_index = i
				valid_selection = true
		if not valid_selection:
			_host_select_system_id = idle[0].system_id
			selected_index = 0
		option.select(selected_index)
		option.item_selected.connect(_on_host_system_selected.bind(idle))
		system_row.add_child(option)
		_content.add_child(system_row)

	_content.add_child(_make_separator())
	var pool: Array = system_manager.host_pool(world)
	if pool.is_empty():
		_content.add_child(_make_label("此界暂时没有可以结缘的宿主。"))
		return
	if not ArtifactManager.owns("fate_compass"):
		_content.add_child(_make_section("随缘投放"))
		_content.add_child(_make_label("系统会在此界随机寻找一位有缘人。首次信仰回流后，可在神器收藏领取三生司命盘，从三人中挑选宿主。"))
		if not idle.is_empty():
			var target: String = system_manager.draw_host(world, _host_select_system_id)
			var block: String = system_manager.get_deploy_block_reason(_host_select_system_id, world.world_id, target)
			var deploy := _make_button("随机结缘 · 消耗 %d 信仰" % system_manager.get_deploy_cost(), _on_deploy_pressed.bind(world.world_id, ""), 240, 44)
			deploy.disabled = block != ""
			_content.add_child(deploy)
			if block != "":
				_content.add_child(_make_label(block))
		return
	_content.add_child(_make_section("三生司命盘 · 选定一位宿主"))
	for cid in pool:
		var host: CharacterInstance = world.get_character(str(cid))
		if host == null:
			continue
		var realm_name: String = template.get_realm_name(host.realm) if template != null else "未知"
		var required: int = template.get_realm_required_progress(host.realm) if template != null else 100
		var talent_name: String = str(host.talent.get("name", "凡骨"))
		var talent_desc: String = str(host.talent.get("description", ""))
		var goals_text: String = "、".join(host.personal_goals)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var portrait := PortraitView.create_for_character(host, world, Vector2(108, 126))
		portrait.show_power_badge(CombatPowerCalculator.get_total(host))
		row.add_child(portrait)
		var info_col := VBoxContainer.new()
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_theme_constant_override("separation", 4)
		info_col.add_child(_make_label("【候选宿主】%s · %d 岁 · %s · %s · %s" % [
			host.name, host.age, host.identity_name(), host.get_school_name(), world.get_faction_name(host.faction_id),
		], 15, Color(0.98, 0.88, 0.60), true))
		info_col.add_child(_make_label(CombatPowerCalculator.get_detail_text(host), 13, Color(0.96, 0.80, 0.45), true))
		info_col.add_child(_make_label("身份：%s ｜ 性格：%s ｜ 天赋：%s（%s）" % [host.identity_line(), host.personality, talent_name, talent_desc], 13))
		info_col.add_child(_make_rich_label("所习招式（%d 式）：%s" % [host.combat_skills.size(), SkillDefinition.format_skill_list_bbcode(host.combat_skills, true, "  ")], 12))
		info_col.add_child(_make_label("背包（道具法宝战力 +%d）：%s" % [ItemCatalog.get_inventory_power_bonus(host.inventory), ItemCatalog.format_inventory_summary(host.inventory, template, 8) if ItemCatalog.get_inventory_entry_count(host.inventory) > 0 else "空"], 12, Color(0.82, 0.86, 0.84)))
		info_col.add_child(_make_label("境界：%s · 修为 %d / %d ｜ 健康 %d / 100 ｜ 所在地：%s" % [
			realm_name, host.cultivation_progress, required, host.health, world.get_region_name(host.location_id),
		], 13, Color(0.80, 0.88, 0.92)))
		info_col.add_child(_make_label("个人目标：%s" % goals_text, 13, Color(0.84, 0.86, 0.84)))
		var bound_text: String = "尚未绑定系统"
		if host.system_id != "":
			bound_text = "已绑定系统"
		info_col.add_child(_make_label("当前状态：%s" % bound_text, 13, Color(0.78, 0.84, 0.80)))
		var reason: String = ""
		if _host_select_system_id == "":
			reason = "没有可投放的系统"
		else:
			reason = system_manager.get_deploy_block_reason(_host_select_system_id, world.world_id, host.character_id)
		if reason != "":
			info_col.add_child(_make_label("无法投放：%s" % reason, 13, Color(0.96, 0.60, 0.52)))
		var deploy_btn: Button = _make_button("将系统投放给 %s" % host.name, _on_deploy_pressed.bind(world.world_id, host.character_id), 220, 34)
		deploy_btn.disabled = reason != ""
		info_col.add_child(deploy_btn)
		row.add_child(info_col)
		_content.add_child(_make_card([row]))

func _on_host_system_selected(index: int, idle: Array[SystemInstance]) -> void:
	if index >= 0 and index < idle.size():
		_host_select_system_id = idle[index].system_id
		_refresh_content()

func _on_deploy_pressed(world_id: String, host_id: String) -> void:
	if _host_select_system_id == "":
		_set_status("没有可投放的系统", true)
		return
	var world: WorldInstance = world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if game_state.request_deploy_system(_host_select_system_id, world_id, host_id):
		host = world.get_character(system_manager.get_system(_host_select_system_id).bound_host_id)
		var host_name: String = host.name if host != null else host_id
		_set_status("投放成功：%s 已绑定系统，花费 %d 信仰" % [host_name, system_manager.get_deploy_cost()], false)
		_host_select_system_id = ""
		_selected_host_id = host.character_id
		_selected_character_id = host.character_id
		open_world_view(world_id)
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
	if current != null and current.focus_host() != null:
		event_manager.request_opening(current, current.focus_host())
	_world_view_panel = WorldViewPanel.new()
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

func _build_artifact_collection_content() -> void:
	var available: Array = ArtifactManager.get_available_ruin_quests(game_state, world_manager)
	if not available.is_empty():
		var names: Array[String] = []
		for q in available:
			if typeof(q) == TYPE_DICTIONARY:
				names.append("%s（%s）" % [str(q.get("name", "")), str(q.get("quest_name", ""))])
		_content.add_child(_make_card([
			_make_label("可进行的遗迹任务：%s" % "、".join(names), 14, Color(0.98, 0.86, 0.50), true),
			_make_label("完成遗迹任务后可领取对应神器；每件神器奖励仅结算一次。", 12, Color(0.80, 0.86, 0.90)),
		], 8))
	var collection: Array = ArtifactManager.get_collection()
	for raw in collection:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var aid: String = str(raw.get("artifact_id", ""))
		var owned: bool = bool(raw.get("owned", false))
		var card_children: Array = []
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 12)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(96, 96)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var icon_path: String = str(raw.get("icon_path", ""))
		if icon_path != "" and ResourceLoader.exists(icon_path):
			icon.texture = load(icon_path)
		head.add_child(icon)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 4)
		info.add_child(_make_label("%s ［%s］" % [str(raw.get("name", aid)), "已获得" if owned else "未获得"], 18, Color(0.98, 0.86, 0.50) if owned else Color(0.78, 0.82, 0.88)))
		info.add_child(_make_label(str(raw.get("description", "")), 13, Color(0.88, 0.88, 0.84)))
		info.add_child(_make_label("神器故事：%s" % str(raw.get("lore", "")), 12, Color(0.74, 0.82, 0.90)))
		var ability_id: String = str(raw.get("ability_id", ""))
		info.add_child(_make_label("固定能力：%s" % str(ARTIFACT_ABILITY_DESC.get(ability_id, ability_id)), 12, Color(0.76, 0.92, 0.82)))
		head.add_child(info)
		card_children.append(head)
		if owned:
			var rec: Dictionary = raw.get("owned_record", {}) if typeof(raw.get("owned_record", {})) == TYPE_DICTIONARY else {}
			card_children.append(_make_label("获得于 %s · %s" % [str(rec.get("acquired_at", "")).replace("T"," "),str(rec.get("acquired_from",""))],12))
		else:
			var cond: Dictionary = raw.get("unlock_conditions", {}) if typeof(raw.get("unlock_conditions", {})) == TYPE_DICTIONARY else {}
			var cond_parts: Array[String] = []
			if str(cond.get("quest_name", "")) != "":
				cond_parts.append("遗迹任务：%s" % str(cond.get("quest_name", "")))
			if bool(cond.get("requires_first_faith_return", false)):
				cond_parts.append("完成首次信仰回流%s" % ("（已达成）" if bool(game_state.first_faith_return_done) else "（未达成）"))
			var req_w: int = int(cond.get("requires_connected_worlds", 0))
			if req_w > 0:
				cond_parts.append("成功连接 %d 个不同世界（当前 %d）" % [req_w, world_manager.get_distinct_connected_world_count()])
			card_children.append(_make_label("解锁条件：%s" % " ｜ ".join(cond_parts), 12, Color(0.84, 0.82, 0.76), true))
			card_children.append(_make_label("固定能力效果为主游戏流程提供永久加成；不提供升级/升星/随机词条/复制/分解/强化/觉醒。", 12, Color(0.68, 0.74, 0.80)))
			var block: String = ArtifactManager.get_claim_block_reason(aid, game_state, world_manager)
			var btn: Button = _make_button("完成遗迹任务并领取 %s" % str(raw.get("name", aid)), _on_claim_artifact_pressed.bind(aid), 240, 34)
			btn.disabled = block != ""
			card_children.append(btn)
			if block != "":
				card_children.append(_make_label("暂不可领取：%s" % block, 12, Color(0.94, 0.66, 0.54)))
		_content.add_child(_make_card(card_children, 10))
	_content.add_child(_make_separator())

func _on_claim_artifact_pressed(artifact_id: String) -> void:
	var result: Dictionary = game_state.request_claim_artifact(artifact_id)
	if bool(result.get("ok", false)):
		_set_status("已获得神器「%s」（遗迹任务完成，奖励仅结算一次）" % str(result.get("name", artifact_id)), false)
	else:
		_set_status("无法领取：%s" % str(result.get("reason", "条件不满足")), true)
	_refresh_content()

func _build_world_intel_content() -> void:
	var world: WorldInstance = world_manager.get_world(_view_world_id)
	if world == null:
		_content.add_child(_make_label("世界不存在或尚未选择世界。", 14, Color(0.94, 0.66, 0.54)))
		return
	var basic: Dictionary = IntelManager.get_basic_info(world)
	var unlocked: bool = IntelManager.is_deep_unlocked(world)
	_content.add_child(_make_card([
		_make_label("%s · %s  ｜  %s" % [world.name, StarConfig.star_name(world.stars), _state_tags_text(IntelManager.get_visible_state_tags(world))], 16, Color(0.98, 0.86, 0.50)),
		_make_label(_cultivation_line(world_manager.get_world_definition(world), world.stars), 13, Color(0.82, 0.88, 0.92)),
		_make_label("公开修炼概况：%s" % _public_cultivation_text(basic, world), 13, Color(0.86, 0.88, 0.84), true),
	], 10))
	var signs: Array = IntelManager.get_visible_anomaly_signs(world)
	if not signs.is_empty():
		var sign_lines: Array[String] = []
		for sg in signs:
			if typeof(sg) == TYPE_DICTIONARY:
				sign_lines.append("%s（%s ｜ 来源：%s ｜ 观测日：第 %d 天）" % [
					str(sg.get("text", "")), _confidence_label(str(sg.get("confidence", "suspected"))),
					str(sg.get("source", "未知")), int(sg.get("observed_day", -1)),
				])
		_content.add_child(_make_section("异常迹象（有限公开信息）"))
		_content.add_child(_make_card([_make_label("；".join(sign_lines), 12, Color(0.86, 0.78, 0.92), true)], 8))
	if not unlocked:
		_content.add_child(_make_section("深层情报"))
		_content.add_child(_make_card([
			_make_label("尚未解锁深层情报。", 15, Color(0.86, 0.82, 0.70)),
			_make_label("当前仅显示基础信息、星级、公开修炼概况与有限异常迹象。获得圣天眼后可观测势力格局、控制区域、重要强者、其他系统宿主、世界污染等级、污染区域/被侵蚀强者线索与特殊机缘线索。", 13, Color(0.76, 0.82, 0.88)),
		], 10))
		return
	var deep: Dictionary = IntelManager.get_deep_intel(world)
	var src: String = "圣天眼观测"
	var obs_day: int = int(deep.get("deep_observed_day", -1))
	_content.add_child(_make_section("圣天眼深层情报（观测日：第 %d 天 ｜ 来源：%s）" % [obs_day, src]))
	# 主要势力
	var major: Dictionary = deep.get("major_factions", {}) if typeof(deep.get("major_factions", {})) == TYPE_DICTIONARY else {}
	var faction_lines: Array[String] = []
	for fid in major.keys():
		var f: Dictionary = major[fid] if typeof(major[fid]) == TYPE_DICTIONARY else {}
		var regs_names: Array[String] = []
		for rid in f.get("controlled_regions", []):
			regs_names.append(world.get_region_name(str(rid)))
		faction_lines.append("%s（首领：%s ｜ 声望 %d ｜ 资源 %d ｜ 控制：%s ｜ %s）" % [
			str(f.get("name", fid)), str(f.get("leader_name", "无")), int(f.get("reputation", 0)), int(f.get("resource_total", 0)),
			"、".join(regs_names) if not regs_names.is_empty() else "无", _confidence_label(str(f.get("confidence", "confirmed"))),
		])
	_content.add_child(_make_card([_make_label("【主要势力】\n" + ("\n".join(faction_lines) if not faction_lines.is_empty() else "无"), 13, Color(0.88, 0.90, 0.84), true)], 8))
	# 势力关系
	var rels: Dictionary = deep.get("faction_relations", {}) if typeof(deep.get("faction_relations", {})) == TYPE_DICTIONARY else {}
	var rel_lines: Array[String] = []
	for key in rels.keys():
		var r: Dictionary = rels[key] if typeof(rels[key]) == TYPE_DICTIONARY else {}
		rel_lines.append("%s ↔ %s：%+d" % [str(r.get("a_name", "")), str(r.get("b_name", "")), int(r.get("relation", 0))])
	_content.add_child(_make_card([_make_label("【势力关系】\n" + ("\n".join(rel_lines) if not rel_lines.is_empty() else "暂无势力间关系记录"), 13, Color(0.86, 0.90, 0.90), true)], 8))
	# 观测重要强者
	var strong: Dictionary = deep.get("observed_strong", {}) if typeof(deep.get("observed_strong", {})) == TYPE_DICTIONARY else {}
	var strong_lines: Array[String] = []
	for cid in strong.keys():
		var s: Dictionary = strong[cid] if typeof(strong[cid]) == TYPE_DICTIONARY else {}
		strong_lines.append("%s · %s · %s ｜ 势力：%s ｜ 流派：%s ｜ 声望 %d" % [
			str(s.get("name", cid)), str(s.get("realm_name", "")), world.get_character(str(cid)).status_name() if world.get_character(str(cid)) != null else "修士",
			str(s.get("faction_name", "")), str(s.get("school", "")), int(s.get("reputation", 0)),
		])
	_content.add_child(_make_card([_make_label("【观测到的重要强者】\n" + ("\n".join(strong_lines) if not strong_lines.is_empty() else "无"), 13, Color(0.90, 0.88, 0.80), true)], 8))
	# 识别其他系统宿主
	var hosts: Dictionary = deep.get("identified_hosts", {}) if typeof(deep.get("identified_hosts", {})) == TYPE_DICTIONARY else {}
	var host_lines: Array[String] = []
	for cid in hosts.keys():
		var h: Dictionary = hosts[cid] if typeof(hosts[cid]) == TYPE_DICTIONARY else {}
		host_lines.append("%s（%s · 势力 %s · 体系 %s）" % [str(h.get("name", cid)), str(h.get("realm_name", "")), str(h.get("faction_name", "")), str(h.get("competitor_type", "系统宿主"))])
	_content.add_child(_make_card([_make_label("【已识别的其他系统宿主】\n" + ("\n".join(host_lines) if not host_lines.is_empty() else "未识别到其他系统宿主"), 13, Color(0.96, 0.86, 0.68), true)], 8))
	# 世界污染等级
	var wc: Dictionary = deep.get("world_corruption", {}) if typeof(deep.get("world_corruption", {})) == TYPE_DICTIONARY else {}
	var wc_text: String = "未知"
	if bool(wc.get("known", false)):
		wc_text = "%d / 100 · %s 阶段（%s ｜ 来源：%s ｜ 观测日：第 %d 天）" % [
			int(round(float(wc.get("value", 0.0)))), str(wc.get("stage_name", "")),
			_confidence_label(str(wc.get("confidence", "confirmed"))), str(wc.get("source", src)), int(wc.get("observed_day", obs_day)),
		]
	_content.add_child(_make_card([_make_label("【世界污染等级】%s" % wc_text, 13, Color(0.90, 0.76, 0.94), true)], 8))
	# 已发现污染区域
	var preg: Dictionary = deep.get("discovered_polluted_regions", {}) if typeof(deep.get("discovered_polluted_regions", {})) == TYPE_DICTIONARY else {}
	var preg_lines: Array[String] = []
	for rid in preg.keys():
		var pr: Dictionary = preg[rid] if typeof(preg[rid]) == TYPE_DICTIONARY else {}
		preg_lines.append("%s：污染 %d（%s）" % [str(pr.get("region_name", rid)), int(round(float(pr.get("value", 0.0)))), str(pr.get("stage_name", ""))])
	_content.add_child(_make_card([_make_label("【已发现的污染区域】\n" + ("\n".join(preg_lines) if not preg_lines.is_empty() else "未发现污染区域"), 13, Color(0.88, 0.80, 0.94), true)], 8))
	# 被侵蚀强者线索
	var clues: Dictionary = deep.get("corrupted_strong_clues", {}) if typeof(deep.get("corrupted_strong_clues", {})) == TYPE_DICTIONARY else {}
	var clue_lines: Array[String] = []
	for cid in clues.keys():
		var c: Dictionary = clues[cid] if typeof(clues[cid]) == TYPE_DICTIONARY else {}
		clue_lines.append("%s（%s ｜ 位置：%s ｜ 线索：%s ｜ %s）" % [str(c.get("name", cid)), str(c.get("stage_name", "")), str(c.get("region_name", "")), str(c.get("clue", "")), _confidence_label(str(c.get("confidence", "confirmed")))])
	_content.add_child(_make_card([_make_label("【被侵蚀强者线索】\n" + ("\n".join(clue_lines) if not clue_lines.is_empty() else "暂无线索"), 13, Color(0.94, 0.78, 0.82), true)], 8))
	# 特殊机缘线索
	var opps: Dictionary = deep.get("special_opportunities", {}) if typeof(deep.get("special_opportunities", {})) == TYPE_DICTIONARY else {}
	var opp_lines: Array[String] = []
	for oid in opps.keys():
		var o: Dictionary = opps[oid] if typeof(opps[oid]) == TYPE_DICTIONARY else {}
		opp_lines.append("%s（%s ｜ 类型：%s ｜ %s）" % [str(o.get("name", "无名机缘")), str(o.get("region_name", "")), {"secret_realm":"秘境","opportunity":"机缘","treasure":"宝藏","ruins":"遗迹"}.get(o.get("kind",""),"奇遇"), _confidence_label(str(o.get("confidence", "suspected")))])
	_content.add_child(_make_card([_make_label("【特殊机缘线索】\n" + ("\n".join(opp_lines) if not opp_lines.is_empty() else "暂无线索"), 13, Color(0.86, 0.90, 0.78), true)], 8))
	_content.add_child(_make_label("说明：所有深层情报均来自圣天眼对已发生/已存在事实的观测，不包含未来事件或隐藏目标。", 12, Color(0.68, 0.76, 0.84)))

func _public_cultivation_text(basic: Dictionary, world: WorldInstance = null) -> String:
	var summary: Dictionary = basic.get("public_cultivation_summary", {}) if typeof(basic.get("public_cultivation_summary", {})) == TYPE_DICTIONARY else {}
	var by_realm: Dictionary = summary.get("by_realm", {}) if typeof(summary.get("by_realm", {})) == TYPE_DICTIONARY else {}
	var keys: Array = by_realm.keys()
	keys.sort_custom(func(a, b): return int(str(a)) < int(str(b)))
	var parts: Array[String] = []
	for k in keys:
		var realm_label: String = world.get_realm_name(int(str(k))) if world != null else StarConfig.get_realm_name(int(str(k)))
		parts.append("%s %d 人" % [realm_label, int(by_realm[k])])
	return "存活 %d 人%s" % [int(summary.get("total_alive", 0)), "（%s）" % "、".join(parts) if not parts.is_empty() else ""]

func _build_world_pollution_content() -> void:
	var world: WorldInstance = world_manager.get_world(_view_world_id)
	if world == null:
		_content.add_child(_make_label("世界不存在或尚未选择世界。", 14, Color(0.94, 0.66, 0.54)))
		return
	var view: Dictionary = IntelManager.get_world_pollution_view(world)
	if not bool(view.get("known", false)):
		_content.add_child(_make_card([
			_make_label("%s · 世界污染面板" % world.name, 16, Color(0.86, 0.82, 0.70)),
			_make_label("情报状态：未知（置信度：%s）" % _confidence_label(str(view.get("confidence", "unknown"))), 13, Color(0.80, 0.80, 0.84)),
			_make_label(str(view.get("message", "尚未获得世界深层情报（圣天眼可解锁）")), 13, Color(0.76, 0.82, 0.88)),
			_make_label("未获得深层情报时，污染数值、污染源、区域污染与净化进度均不会显示。", 12, Color(0.68, 0.76, 0.84)),
		], 10))
		return
	var trend_map := {"rising": "上升", "falling": "下降", "stable": "平稳", "unknown": "未知"}
	_content.add_child(_make_card([
		_make_label("%s · 世界污染面板（圣天眼观测 ｜ 置信度：%s）" % [world.name, _confidence_label(str(view.get("confidence", "confirmed")))], 16, Color(0.90, 0.76, 0.94), true),
		_make_label("污染值：%d / 100 ｜ 阶段：%s ｜ 趋势：%s ｜ 净化进度：%.1f%% ｜ 抵抗强度：%.1f" % [
			int(round(float(view.get("value", 0.0)))), str(view.get("stage_name", "未知")),
			str(trend_map.get(str(view.get("trend", "unknown")), "未知")),
			float(view.get("purification_progress", 0.0)) * 100.0, float(view.get("resistance_strength", 0.0)),
		], 14, Color(0.90, 0.84, 0.90), true),
		_make_label("危机状态：%s ｜ 世界结局：%s ｜ 宿主结局：%s" % [
			{"host_fallen":"宿主堕魔","sealed":"暂时封印","collapsed":"世界崩溃"}.get(view.get("crisis_state",""),"无"),
			str(view.get("world_outcome_name", "尚未终局")), str(view.get("host_outcome_name", "尚未终局")),
		], 13, Color(0.86, 0.82, 0.76), true),
	], 10))
	var sources: Array = view.get("discovered_sources", []) if typeof(view.get("discovered_sources", [])) == TYPE_ARRAY else []
	var src_lines: Array[String] = []
	for s in sources:
		if typeof(s) == TYPE_STRING and s == "":
			continue
		if typeof(s) != TYPE_DICTIONARY:
			continue
		src_lines.append("%s · %s ｜ 区域：%s ｜ 强度 %.1f ｜ %s ｜ 净化需求：%s" % [
			str(s.get("name", s.get("source_id", ""))), "已封印" if bool(s.get("sealed", false)) else ("活跃" if bool(s.get("active", false)) else "已失效"),
			str(s.get("region_name", s.get("region_id", ""))), float(s.get("strength", 0.0)),
			_confidence_label(str(s.get("confidence", "confirmed"))), _purify_cost(s.get("purification_requirements",{})),
		])
	_content.add_child(_make_section("已发现污染源（%d）" % sources.size()))
	_content.add_child(_make_card([_make_label("\n".join(src_lines) if not src_lines.is_empty() else "未发现污染源", 13, Color(0.88, 0.82, 0.92), true)], 8))
	var regs: Array = view.get("corrupted_regions", []) if typeof(view.get("corrupted_regions", [])) == TYPE_ARRAY else []
	var reg_lines: Array[String] = []
	for r in regs:
		if typeof(r) == TYPE_DICTIONARY:
			reg_lines.append("%s：%d（%s）" % [str(r.get("region_name", r.get("region_id", ""))), int(round(float(r.get("value", 0.0)))), str(r.get("stage_name", ""))])
	_content.add_child(_make_section("受污染区域（%d）" % regs.size()))
	_content.add_child(_make_card([_make_label("\n".join(reg_lines) if not reg_lines.is_empty() else "暂无受污染区域", 13, Color(0.88, 0.80, 0.92), true)], 8))
	var log: Array = view.get("change_log", []) if typeof(view.get("change_log", [])) == TYPE_ARRAY else []
	var log_lines: Array[String] = []
	for i in range(log.size() - 1, maxi(-1, log.size() - 9), -1):
		if typeof(log[i]) == TYPE_DICTIONARY:
			var e: Dictionary = log[i]
			log_lines.append("第 %d 天：%+.2f（%s）%s" % [int(e.get("day", 0)), float(e.get("delta", 0.0)), _cause(str(e.get("reason", ""))), " ｜ " + str(e.get("detail", "")) if str(e.get("detail", "")) != "" else ""])
	_content.add_child(_make_section("污染变化记录"))
	_content.add_child(_make_card([_make_label("\n".join(log_lines) if not log_lines.is_empty() else "暂无变化记录", 12, Color(0.80, 0.84, 0.88), true)], 8))

func _build_world_ending_content() -> void:
	var world: WorldInstance = world_manager.get_world(_view_world_id)
	if world == null:
		_content.add_child(_make_label("世界不存在或尚未选择世界。", 14, Color(0.94, 0.66, 0.54)))
		return
	var deep: bool = IntelManager.is_deep_unlocked(world)
	var summary: Dictionary = CorruptionManager.get_summary(world) if deep else {}
	var world_outcome: String = str(summary.get("world_outcome", "")) if deep else ""
	var host_outcome: String = str(summary.get("host_outcome", "")) if deep else ""
	if world.get_world_state() == WorldInstance.WORLD_STATE_COLLAPSED:
		world_outcome = "collapsed"
	var world_name: String = str(summary.get("world_outcome_name", "")) if deep else (CorruptionManager.world_ending_name(world_outcome) if world_outcome != "" else "")
	var host_name: String = str(summary.get("host_outcome_name", "")) if deep else ""
	_content.add_child(_make_card([
		_make_label("%s · 世界终局" % world.name, 16, Color(0.98, 0.86, 0.50)),
		_make_label("世界结局：%s" % (world_name if world_outcome != "" else "尚未终局"), 14, Color(0.90, 0.86, 0.80), true),
		_make_label("宿主结局：%s" % (host_name if host_outcome != "" else "尚未终局（宿主结局与世界结局分别记录）"), 14, Color(0.90, 0.86, 0.80), true),
		_make_label("说明：世界结局（成功净化 / 暂时封印 / 成功撤离 / 世界崩溃 / 联合抵抗）与宿主结局（陨落 / 魔化 / 获救 / 净化）独立判定。", 12, Color(0.72, 0.80, 0.88), true),
	], 10))
	if not deep:
		_content.add_child(_make_label("未获得圣天眼深层情报：不显示污染史、关键人物命运与势力变更等隐藏细节。", 12, Color(0.72, 0.80, 0.88)))
		return
	var st: Dictionary = CorruptionManager.ensure_state(world)
	var host: CharacterInstance = world.focus_host()
	var key_lines: Array[String] = []
	if host != null:
		key_lines.append("已投放宿主：%s ｜ %s ｜ 存活：%s ｜ 污染阶段：%s" % [
			host.name, world.get_realm_name(host.realm), "是" if host.alive else "否", CharacterCorruption.stage_name(host.corruption_stage),
		])
	for c in world.characters:
		if c is CharacterInstance and c.alive and c.corruption_stage >= 2:
			key_lines.append("被侵蚀者：%s（%s，污染 %d）" % [c.name, CharacterCorruption.stage_name(c.corruption_stage), int(round(c.corruption_value))])
	if bool((st.get("host_outcome", "")) == "host_fallen" or str(st.get("host_outcome", "")) == "host_fallen"):
		key_lines.append("宿主已完全魔化：保留人物身份、记忆与系统绑定历史；等待后续解救/净化事件。")
	_content.add_child(_make_section("关键人物命运"))
	_content.add_child(_make_card([_make_label("\n".join(key_lines) if not key_lines.is_empty() else "暂无关键人物记录", 13, Color(0.88, 0.88, 0.84), true)], 8))
	var faction_lines: Array[String] = []
	for fid in world.faction_states.keys():
		var fs = world.faction_states[fid]
		if typeof(fs) == TYPE_DICTIONARY:
			faction_lines.append("%s ｜ 控制区域：%s ｜ 声望 %d" % [world.get_faction_name(str(fid)), "、".join(fs.get("controlled_regions", []).map(func(r):return world.get_region_name(str(r)))) if not fs.get("controlled_regions",[]).is_empty() else "暂无", int(fs.get("reputation", 0))])
	var coop: Dictionary = world.competition_state.get("cooperations", {}) if typeof(world.competition_state.get("cooperations", {})) == TYPE_DICTIONARY else {}
	if not coop.is_empty():
		faction_lines.append("竞争宿主合作关系：%d 组" % coop.size())
	_content.add_child(_make_section("势力变更"))
	_content.add_child(_make_card([_make_label("\n".join(faction_lines) if not faction_lines.is_empty() else "暂无势力状态", 13, Color(0.86, 0.88, 0.84), true)], 8))
	var logs: Array = st.get("change_log", []) if typeof(st.get("change_log", [])) == TYPE_ARRAY else []
	var hist: Array = st.get("endings_history", []) if typeof(st.get("endings_history", [])) == TYPE_ARRAY else []
	var ending_lines: Array[String] = []
	for e in hist:
		if typeof(e) == TYPE_DICTIONARY:
			var etype: String = str(e.get("type", ""))
			var ename: String = CorruptionManager.world_ending_name(str(e.get("ending", ""))) if etype == "world" else CorruptionManager.host_ending_name(str(e.get("ending", "")))
			ending_lines.append("第 %d 天 · %s结局：%s%s" % [int(e.get("day", 0)), "世界" if etype == "world" else "宿主", ename, " ｜ " + _cause(str(e.get("reason", ""))) if _cause(str(e.get("reason", ""))) != "" else ""])
	for i in range(logs.size() - 1, maxi(-1, logs.size() - 11), -1):
		if typeof(logs[i]) == TYPE_DICTIONARY:
			var lg: Dictionary = logs[i]
			ending_lines.append("第 %d 天 · 污染 %+.2f（%s）" % [int(lg.get("day", 0)), float(lg.get("delta", 0.0)), _cause(str(lg.get("reason", "")))])
	_content.add_child(_make_section("终局与污染历史"))
	_content.add_child(_make_card([_make_label("\n".join(ending_lines) if not ending_lines.is_empty() else "暂无终局与污染记录", 12, Color(0.82, 0.84, 0.88), true)], 8))
	var pq: Dictionary = st.get("purification_quest", {}) if typeof(st.get("purification_quest", {})) == TYPE_DICTIONARY else {}
	var reward_lines: Array[String] = []
	reward_lines.append("世界累计信仰贡献：%d ｜ 信仰倍率：×%.2f" % [world.faith_contribution, world.get_faith_multiplier()])
	if not pq.is_empty():
		reward_lines.append("净化任务：%s ｜ 状态：%s ｜ 奖励：%s" % [str(pq.get("title", "")), {"active":"进行中","completed":"已完成","failed":"失败","rewarded":"已领奖"}.get(pq.get("state",""),"待领取"),"信仰 +%d" % int(pq.get("rewards",{}).get("faith",0))])
	var arch: Dictionary = st.get("archive_snapshot", {}) if typeof(st.get("archive_snapshot", {})) == TYPE_DICTIONARY else {}
	if not arch.is_empty():
		reward_lines.append("最终归档：第 %d 天归档 ｜ 已释放投射门名额 ｜ 救援：%s" % [int(arch.get("day", 0)), "保留" if bool((st.get("rescue_interface", {}) as Dictionary).get("available", false)) else "未开启"])
	_content.add_child(_make_section("最终奖励与归档"))
	_content.add_child(_make_card([_make_label("\n".join(reward_lines), 13, Color(0.86, 0.88, 0.80), true)], 8))

# ===========================================================================
# MVP 0.8：飞升台 / 飞升者 / 宝库 / 演武场 / 结界 / 飞升纪事
# ===========================================================================

func _get_battle_panel() -> Node:
	return get_node_or_null("../../../BattleLayer/BattlePanel")

func _get_ritual() -> Node:
	return get_node_or_null("../../AscensionRitual")

func _rank_info(rank: String) -> Dictionary:
	var ranks: Dictionary = ascension_manager.config.get("ranks", {}) if typeof(ascension_manager.config.get("ranks", {})) == TYPE_DICTIONARY else {}
	var cfg = ranks.get(rank, {})
	if typeof(cfg) != TYPE_DICTIONARY:
		return {"symbol": rank, "title": rank + "级飞升者", "color": "#ffd76a"}
	return {"symbol": str(cfg.get("symbol", rank)), "title": str(cfg.get("title", rank + "级飞升者")), "color": str(cfg.get("color", "#ffd76a"))}

func _make_rank_badge(asc: AscendedCharacter) -> PanelContainer:
	var ri: Dictionary = _rank_info(asc.ascension_rank)
	var col: Color = Color.from_string(str(ri.get("color", "#ffd76a")), Color(0.96, 0.82, 0.46))
	var badge := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r * 0.22, col.g * 0.22, col.b * 0.22, 0.95)
	sb.border_color = col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	badge.add_theme_stylebox_override("panel", sb)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var lab := _make_label("◆ %s ｜ %s" % [str(ri.get("symbol", asc.ascension_rank)), str(ri.get("title", asc.ascension_rank))], 13, col, false)
	badge.add_child(lab)
	return badge

func _make_asc_portrait(asc: AscendedCharacter, p_size: Vector2 = Vector2(72, 84)) -> PortraitView:
	var pv := PortraitView.new()
	pv.custom_minimum_size = p_size
	pv.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pv.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pv.apply_spec(asc.portrait_spec)
	return pv

func _asc_status_text(asc: AscendedCharacter) -> String:
	var slot: String = ascension_manager.get_formation_slot(asc.ascended_id)
	var slot_txt: String = {"front": "前卫", "mid": "中卫", "rear": "后卫"}.get(slot, "未编队")
	var inj: String = "健康"
	if asc.injury_state == "injured":
		var remain: int = maxi(0, asc.injury_until_tick - ascension_manager.get_main_tick())
		inj = "受伤（还需 %d 时辰 恢复，战斗属性 ×%.1f）" % [remain, asc.get_injury_penalty()]
	elif asc.injury_state == "recovering":
		var remain2: int = maxi(0, asc.injury_until_tick - ascension_manager.get_main_tick())
		inj = "恢复中（还需 %d 时辰，战斗属性 ×%.2f）" % [remain2, asc.get_injury_penalty()]
	return "状态：%s ｜ 部署：%s ｜ 编队：%s" % [inj, {"idle":"待命","injured":"休养","deployed":"出战","defending":"守卫"}.get(asc.deployment_state,"待命"), slot_txt]

func _state_label_cn(state: String) -> String:
	return {
		"not_eligible": "未满足条件", "eligible": "可邀请", "invited": "已邀请",
		"accepted": "已接受邀请", "deferred": "暂缓", "declined": "婉拒",
		"ascending": "接引中", "ascended": "已飞升",
	}.get(state, "待定")

func _build_ascension_platform_content() -> void:
	ascension_manager.refresh_eligible_hosts()
	var ascended_list: Array = ascension_manager.get_all_ascended()
	var platform_built: bool = ascension_manager.get_platform_level() > 0
	_content.add_child(_make_card([
		_make_label("飞升台 · 飞升者档案库 ｜ 已归档 %d 位 ｜ 不限飞升名额" % ascended_list.size(), 14, Color(0.96, 0.86, 0.58), true),
		_make_label("尚未建造飞升台：请先在主神殿 Lv.2 后建造飞升台。" if not platform_built else "飞升台保存评级、来源世界、记忆、关系、装备与人生纪事，不限制飞升名额；邀请发出后宿主会自主决定（接受 / 暂缓 / 婉拒），尊重其留在原世界的选择同样会被记录。", 12, Color(0.78, 0.82, 0.88), true),
	], 10))
	# 可接引宿主
	_content.add_child(_make_section("可接引宿主（实时资格评估）"))
	var recs: Array = ascension_manager.get_candidates("", true)
	if recs.is_empty():
		_content.add_child(_make_card([_make_label("当前没有满足飞升条件的玩家宿主。条件：宿主存活、有效系统绑定、达到本世界最高境界圆满、完成重要人生目标或合法替代目标、未完全堕魔、不在未结算战斗中。", 13, Color(0.82, 0.86, 0.90), true)], 8))
	for rec in recs:
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var wid: String = str(rec.get("world_id", ""))
		var cid: String = str(rec.get("character_id", ""))
		var world: WorldInstance = world_manager.get_world(wid)
		if world == null:
			continue
		var host: CharacterInstance = world.get_character(cid)
		if host == null:
			continue
		var eval: Dictionary = ascension_manager.evaluate_host(wid, cid)
		var state: String = str(eval.get("state", rec.get("state", "not_eligible")))
		var rank: String = str(eval.get("rank", rec.get("rank", "A")))
		var ri: Dictionary = _rank_info(rank)
		var lines: Array[String] = []
		lines.append("%s ｜ %s · %s ｜ %s ｜ 飞升评级 %s（%s）" % [host.name, world.name, world.get_realm_name(host.realm), _state_label_cn(state), rank, str(ri.get("title", ""))])
		lines.append("宿主状态：生命 %d ｜ 系统信任 %d ｜ 突破 %d 次 ｜ 声望 %d ｜ 当前境界圆满进度 %d/%d" % [host.health, host.system_trust, host.breakthrough_count, host.reputation, host.cultivation_progress, world.get_realm_required_progress(host.realm)])
		if bool(eval.get("eligible", false)):
			var goal_names: Array = eval.get("goal_names", []) if typeof(eval.get("goal_names", [])) == TYPE_ARRAY else []
			if not goal_names.is_empty():
				lines.append("人生目标：已完成「%s」" % "、".join(goal_names))
			else:
				lines.append("合法替代目标：登临本界绝巅 / 突破 / 声望 / 世界信仰贡献（由真实人生数据判定）")
		else:
			var reasons: Array = eval.get("reasons", []) if typeof(eval.get("reasons", [])) == TYPE_ARRAY else []
			lines.append("未满足：" + "；".join(reasons))
		var rec_state: Dictionary = ascension_manager.get_candidate_record(wid, cid)
		if not rec_state.is_empty() and rec_state.has("decision_mechanics"):
			var mech: Dictionary = rec_state["decision_mechanics"]
			lines.append("累计邀请 %d 次 ｜ 上次答复：%s" % [int(rec_state.get("invite_count", 0)), _state_label_cn(str(rec_state.get("state", "")))])
			lines.append("依据：信任 %.2f ｜ 感激 %.2f ｜ 疑虑 %.2f ｜ 抱负 %.2f ｜ 牵挂 %.2f ｜ 帮助 %d 次 ｜ 高风险 %d 次" % [float(mech.get("trust", 0.0)), float(mech.get("gratitude", 0.0)), float(mech.get("suspicion", 0.0)), float(mech.get("ambition", 0.0)), float(mech.get("attachment", 0.0)), int(mech.get("help_count", 0)), int(mech.get("high_risk_count", 0))])
			var mreasons: Array = mech.get("reasons", []) if typeof(mech.get("reasons", [])) == TYPE_ARRAY else []
			if not mreasons.is_empty():
				lines.append("宿主考量：" + "、".join(mreasons))
			var cooldown: int = int(rec_state.get("cooldown_until_tick", 0)) - ascension_manager.get_main_tick()
			if cooldown > 0:
				lines.append("邀请冷却：剩余 %d 个时辰" % cooldown)
			if bool(rec_state.get("respected", false)):
				lines.append("主神已尊重宿主留在原世界的选择（历史已记录）。")
		var row_children: Array = []
		row_children.append(_make_rank_badge_from_rank(rank))
		row_children.append(_make_label("\n".join(lines), 12, Color(0.88, 0.90, 0.86), true))
		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		var can_act: bool = platform_built
		if bool(eval.get("eligible", false)) and state != "ascended":
			if state == "accepted":
				var ok_btn := _make_button("举行飞升接引", _on_asc_confirm.bind(wid, cid), 132, 30)
				btn_row.add_child(ok_btn)
			elif state in ["eligible", "deferred", "declined", "not_eligible"]:
				var inv_btn := _make_button("发出飞升邀请", _on_asc_invite.bind(wid, cid), 132, 30)
				inv_btn.disabled = not can_act
				btn_row.add_child(inv_btn)
			if state in ["accepted", "eligible", "deferred"]:
				btn_row.add_child(_make_button("暂缓接引", _on_asc_defer.bind(wid, cid), 92, 30))
			if state == "declined" and not bool(rec_state.get("respected", false)):
				btn_row.add_child(_make_button("尊重宿主选择", _on_asc_respect.bind(wid, cid), 120, 30))
		if state == "ascended":
			var existing_asc: AscendedCharacter = ascension_manager.get_ascended_by_origin(wid, cid)
			if existing_asc != null:
				btn_row.add_child(_make_button("查看飞升者档案", _on_open_asc_profile.bind(existing_asc.ascended_id), 130, 30))
		btn_row.add_child(_make_button("查看宿主人生", _on_open_host_profile.bind(wid, cid), 112, 30))
		btn_row.add_child(_make_button("查看飞升剧情", _on_open_story_filter.bind(cid), 112, 30))
		row_children.append(btn_row)
		var card_children: Array = [row_children[0], row_children[1], row_children[2]]
		_content.add_child(_make_card(card_children, 8))
	# 飞升者列表入口
	_content.add_child(_make_section("飞升者名册与飞升纪事"))
	var br := HBoxContainer.new()
	br.add_theme_constant_override("separation", 8)
	br.add_child(_make_button("查看全部飞升者（%d）" % ascended_list.size(), open_ascended_list, 190, 32))
	br.add_child(_make_button("查看飞升纪事", _on_open_story_filter.bind(""), 150, 32))
	br.add_child(_make_button("打开神庭宝库", open_celestial_treasury, 140, 32))
	br.add_child(_make_button("打开神庭演武场", open_training_arena, 140, 32))
	_content.add_child(br)
	# 邀请记录
	var invs: Array = ascension_manager.get_invitations()
	if not invs.is_empty():
		_content.add_child(_make_section("邀请与接引记录"))
		var inv_lines: Array[String] = []
		for i in range(invs.size() - 1, maxi(-1, invs.size() - 11), -1):
			var iv: Dictionary = invs[i]
			inv_lines.append("时辰 %d · %s（%s）→ %s ｜ 评级 %s" % [int(iv.get("tick", 0)), str(iv.get("character_name", "")), _world_display_name(str(iv.get("world_id", ""))), _state_label_cn(str(iv.get("decision", ""))), str(iv.get("rank", ""))])
		_content.add_child(_make_card([_make_label("\n".join(inv_lines), 12, Color(0.84, 0.88, 0.92), true)], 8))

func _make_rank_badge_from_rank(rank: String) -> PanelContainer:
	var ri: Dictionary = _rank_info(rank)
	var col: Color = Color.from_string(str(ri.get("color", "#ffd76a")), Color(0.96, 0.82, 0.46))
	var badge := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r * 0.22, col.g * 0.22, col.b * 0.22, 0.95)
	sb.border_color = col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	badge.add_theme_stylebox_override("panel", sb)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	badge.add_child(_make_label("◆ %s ｜ %s" % [str(ri.get("symbol", rank)), str(ri.get("title", rank))], 13, col, false))
	return badge

func _on_open_host_profile(world_id: String, host_id: String) -> void:
	open_character_profile(world_id, host_id)

func _on_open_asc_profile(ascended_id: String) -> void:
	open_ascended_profile(ascended_id)

func _on_open_story_filter(char_or_asc_id: String) -> void:
	open_ascension_story(char_or_asc_id)

func _on_asc_invite(world_id: String, host_id: String) -> void:
	var res: Dictionary = ascension_manager.invite_host(world_id, host_id)
	if bool(res.get("ok", false)):
		_set_status("飞升邀请已发出：%s（评级 %s）。可查看飞升剧情。" % [_state_label_cn(str(res.get("decision", ""))), str(res.get("mechanics", {}).get("rank", "")) if typeof(res.get("mechanics", {})) == TYPE_DICTIONARY else ""])
	else:
		_set_status("无法发出邀请：%s" % str(res.get("reason", "未知原因")), true)
	_refresh_content()

func _on_asc_confirm(world_id: String, host_id: String) -> void:
	var res: Dictionary = ascension_manager.confirm_ascension(world_id, host_id)
	if bool(res.get("ok", false)):
		var a: AscendedCharacter = res.get("ascended", null)
		_set_status("飞升接引完成：%s 已登临神域（%s）。系统已解绑，原世界行动冻结。" % [a.name if a != null else host_id, a.ascension_rank if a != null else ""])
		var ritual = _get_ritual()
		if ritual != null and ritual.has_method("play") and a != null:
			ritual.play(a)
		if a != null:
			_selected_ascended_id = a.ascended_id
		_refresh_content()
	else:
		_set_status("接引失败：%s" % str(res.get("reason", "未知原因")), true)
		_refresh_content()

func _on_asc_defer(world_id: String, host_id: String) -> void:
	var res: Dictionary = ascension_manager.defer_invitation(world_id, host_id, "主神选择暂缓接引")
	_set_status("已暂缓接引。" if bool(res.get("ok", false)) else str(res.get("reason", "无法暂缓")), not bool(res.get("ok", false)))
	_refresh_content()

func _on_asc_respect(world_id: String, host_id: String) -> void:
	var res: Dictionary = ascension_manager.respect_host_choice(world_id, host_id)
	_set_status("已尊重宿主留在原世界的选择，历史已记录。" if bool(res.get("ok", false)) else str(res.get("reason", "无法确认")), not bool(res.get("ok", false)))
	_refresh_content()

func _build_ascended_list_content() -> void:
	var all_asc: Array = ascension_manager.get_all_ascended()
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	var filter_names: Dictionary = {"all": "全部", "healthy": "健康", "injured": "受伤/恢复中", "idle": "待命", "formation": "已编队"}
	top.add_child(_make_button("筛选：%s" % str(filter_names.get(_ascended_filter, _ascended_filter)), _on_asc_cycle_filter, 150, 30))
	var sort_names: Dictionary = {"rank": "评级", "world": "来源世界", "name": "姓名"}
	top.add_child(_make_button("排序：%s" % str(sort_names.get(_ascended_sort, _ascended_sort)), _on_asc_cycle_sort, 130, 30))
	top.add_child(_make_button("返回飞升台", open_ascension_platform, 120, 30))
	top.add_child(_make_button("打开演武场", open_training_arena, 120, 30))
	_content.add_child(top)
	var items: Array = []
	for raw in all_asc:
		if not (raw is AscendedCharacter):
			continue
		var a: AscendedCharacter = raw
		if _ascended_filter == "healthy" and a.is_injured():
			continue
		if _ascended_filter == "injured" and not a.is_injured():
			continue
		if _ascended_filter == "idle" and a.deployment_state != "idle":
			continue
		if _ascended_filter == "formation" and ascension_manager.get_formation_slot(a.ascended_id) == "":
			continue
		items.append(a)
	items.sort_custom(func(x, y):
		var ax: AscendedCharacter = x
		var ay: AscendedCharacter = y
		if _ascended_sort == "world":
			return (ax.origin_world_name + ax.name) < (ay.origin_world_name + ay.name)
		if _ascended_sort == "name":
			return ax.name < ay.name
		return ax.get_power_score() > ay.get_power_score()
	)
	if items.is_empty():
		_content.add_child(_make_card([_make_label("暂无符合条件的飞升者。完成宿主飞升后，他们会真实出现在主世界神域中。", 13, Color(0.82, 0.86, 0.90), true)], 8))
		return
	for raw2 in items:
		var asc: AscendedCharacter = raw2
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.add_child(_make_asc_portrait(asc, Vector2(66, 77)))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		name_row.add_child(_make_label("%s ｜ %s" % [asc.name, asc.ascension_title], 15, Color(0.96, 0.88, 0.62), false))
		name_row.add_child(_make_rank_badge(asc))
		info.add_child(name_row)
		info.add_child(_make_label("来自 %s（原 %s）｜ 战斗流派：%s ｜ 当前定位：%s" % [asc.origin_world_name, asc.original_realm_name, _school_display_name(asc.combat_school), asc.current_role], 12, Color(0.86, 0.90, 0.92), true))
		info.add_child(_make_label(_asc_status_text(asc), 12, Color(0.76, 0.84, 0.92), true))
		var brow := HBoxContainer.new()
		brow.add_theme_constant_override("separation", 6)
		brow.add_child(_make_button("查看档案", _on_open_asc_profile.bind(asc.ascended_id), 100, 28))
		brow.add_child(_make_button("查看剧情", _on_open_story_filter.bind(asc.ascended_id), 100, 28))
		brow.add_child(_make_button("编队/演武场", open_training_arena, 120, 28))
		info.add_child(brow)
		row.add_child(info)
		_content.add_child(_make_card([row], 8))

func _on_asc_cycle_filter() -> void:
	var order: Array = ["all", "healthy", "injured", "idle", "formation"]
	var idx: int = order.find(_ascended_filter)
	_ascended_filter = str(order[(idx + 1) % order.size()])
	_refresh_content()

func _on_asc_cycle_sort() -> void:
	var order: Array = ["rank", "world", "name"]
	var idx: int = order.find(_ascended_sort)
	_ascended_sort = str(order[(idx + 1) % order.size()])
	_refresh_content()

func _build_ascended_profile_content() -> void:
	var asc: AscendedCharacter = ascension_manager.get_ascended(_selected_ascended_id)
	if asc == null:
		var all_asc: Array = ascension_manager.get_all_ascended()
		if all_asc.is_empty():
			_content.add_child(_make_card([_make_label("尚无飞升者。", 13)], 8))
			_content.add_child(_make_button("返回飞升台", open_ascension_platform, 140, 32))
			return
		asc = all_asc[0]
		_selected_ascended_id = asc.ascended_id
	var hero := HBoxContainer.new()
	hero.add_theme_constant_override("separation", 14)
	hero.add_child(_make_asc_portrait(asc, Vector2(104, 122)))
	var hinfo := VBoxContainer.new()
	hinfo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 8)
	nrow.add_child(_make_label("%s" % asc.name, 20, Color(0.98, 0.88, 0.56), false))
	nrow.add_child(_make_rank_badge(asc))
	hinfo.add_child(nrow)
	hinfo.add_child(_make_label("来自 %s（%d 星）｜ 原 %s ｜ 原系统 %s（%s）" % [asc.origin_world_name, asc.origin_world_stars, asc.original_realm_name, _system_display_name(asc.system_type_id), _original_system_label(asc)], 12, Color(0.82, 0.87, 0.94), true))
	hinfo.add_child(_make_label("飞升时辰 %d ｜ 世界日 %d ｜ 当前定位：%s ｜ 对主神态度：%s（%d）" % [asc.ascension_tick, asc.ascension_world_day, asc.current_role, asc.attitude_label, asc.attitude], 12, Color(0.86, 0.88, 0.84), true))
	hinfo.add_child(_make_label(_asc_status_text(asc), 12, Color(0.78, 0.86, 0.94), true))
	if asc.attitude_label == "敬仰" or asc.attitude_label == "信任":
		hinfo.add_child(_make_label("飞升前评价：%s" % asc.parting_words, 12, Color(0.92, 0.84, 0.68), true))
	hero.add_child(hinfo)
	_content.add_child(_make_card([hero], 10))
	# 属性
	var st: Dictionary = asc.combat_stats
	_content.add_child(_make_section("战斗属性与继承"))
	var attr_lines: Array[String] = []
	attr_lines.append("评级系数 ×%.2f（标准化境界 %d）｜ 生命 %d ｜ 法力 %d ｜ 攻击 %.1f ｜ 防御 %.1f ｜ 速度 %.1f" % [asc.rank_coefficient, asc.normalized_realm, int(st.get("max_hp", 0)), int(st.get("max_mp", 0)), float(st.get("attack", 0.0)), float(st.get("defense", 0.0)), float(st.get("move_speed", 0.0))])
	attr_lines.append("原世界境界：%s ｜ 流派：%s ｜ 技能：%s" % [asc.original_realm_name, _school_display_name(asc.combat_school), "、".join(_skill_name_list(asc.combat_skills))])
	if asc.inherited_affixes.is_empty():
		attr_lines.append("继承系统词条：无")
	else:
		attr_lines.append("继承系统词条：%s" % "、".join(_affix_name_list(asc.inherited_affixes)))
	attr_lines.append("护命继承：剩余 %d 次（耗尽的护命次数不会因飞升刷新）%s" % [asc.life_guard_charges, (" ｜ 护命配置：" + _life_guard_text(asc.life_guard_config)) if not asc.life_guard_config.is_empty() else ""])
	_content.add_child(_make_card([_make_label("\n".join(attr_lines), 12, Color(0.86, 0.90, 0.92), true)], 8))
	# 装备
	_content.add_child(_make_section("已装备超品道具"))
	var eq_items: Array = EquipmentManager.get_equipped(asc.ascended_id)
	if eq_items.is_empty():
		_content.add_child(_make_card([_make_label("尚未装备超品道具。可前往神庭宝库装备。", 12, Color(0.80, 0.84, 0.88), true)], 8))
	else:
		for raw_i in eq_items:
			var eq: Dictionary = raw_i
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var lab := _make_label("%s ｜ %s ｜ 来源：%s" % [str(eq.get("name", "")), _item_type_label(str(eq.get("item_type", ""))), _acquisition_source_label(str(eq.get("acquisition_source", "")))], 13, Color(0.94, 0.88, 0.70), true)
			lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(lab)
			row.add_child(_make_button("卸下", _on_unequip_item.bind(str(eq.get("instance_id", ""))), 76, 28))
			_content.add_child(_make_card([row], 6))
	_content.add_child(_make_button("打开神庭宝库", open_celestial_treasury, 140, 30))
	# 人生与记忆
	_content.add_child(_make_section("原世界人生 · 记忆 · 关系 · 目标"))
	var mem_lines: Array[String] = []
	mem_lines.append("普通记忆 %d 条 ｜ 重要记忆 %d 条 ｜ 原世界关系 %d 条 ｜ 人生目标 %d 条 ｜ 完整记忆与经历已随飞升保留。" % [asc.memories.size(), asc.important_memories.size(), asc.relationship_snapshot.size(), asc.personal_goals.size()])
	for i in range(asc.important_memories.size() - 1, maxi(-1, asc.important_memories.size() - 6), -1):
		var m = asc.important_memories[i]
		var mt: String = str(m.get("text", m.get("summary", m.get("content", "")))) if typeof(m) == TYPE_DICTIONARY else str(m)
		if mt.strip_edges() != "":
			mem_lines.append("· 重要记忆：" + mt)
	var rel_names: Array[String] = []
	for rid in asc.relationship_snapshot:
		var orig_w: WorldInstance = world_manager.get_world(asc.origin_world_id)
		var other_name: String = "故人"
		if orig_w != null and orig_w.get_character(str(rid)) != null:
			other_name = orig_w.get_character(str(rid)).name
		rel_names.append("%s(%+d)" % [other_name, int(asc.relationship_snapshot[rid])])
	if not rel_names.is_empty():
		mem_lines.append("原世界关系：" + "、".join(rel_names))
	var goal_names: Array[String] = []
	for g in asc.personal_goals:
		if typeof(g) == TYPE_DICTIONARY:
			goal_names.append(str(g.get("name", g.get("text", "旧愿"))))
		else:
			goal_names.append(str(g))
	if not goal_names.is_empty():
		mem_lines.append("原世界目标：" + "、".join(goal_names))
	_content.add_child(_make_card([_make_label("\n".join(mem_lines), 12, Color(0.86, 0.88, 0.86), true)], 8))
	# 污染历史
	_content.add_child(_make_section("污染与净化历史"))
	var corr_lines: Array[String] = []
	corr_lines.append("原污染值 %.1f ｜ 污染阶段 %s ｜ 净化状态：%s ｜ 曾被净化：%s" % [asc.corruption_value, CharacterCorruption.stage_name(CharacterCorruption.stage_for_value(asc.corruption_value)), {"none":"未净化","resisting":"抵抗中","purified":"已净化","sealed":"已封印","fallen":"已堕魔"}.get(asc.purification_state,"未知"), "是" if asc.was_purified else "否"])
	corr_lines.append("污染历史记录：%d 条" % asc.corruption_history.size())
	for ch in asc.corruption_history:
		if typeof(ch) == TYPE_DICTIONARY:
			corr_lines.append("· 第 %d 天 · %s %s" % [int(ch.get("day", 0)), "净化" if float(ch.get("delta",0)) < 0 else "侵蚀", str(ch.get("text",""))])
	_content.add_child(_make_card([_make_label("\n".join(corr_lines), 12, Color(0.86, 0.82, 0.92), true)], 8))
	# 操作
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.add_child(_make_button("返回飞升者名录", open_ascended_list, 140, 32))
	actions.add_child(_make_button("查看飞升纪事", _on_open_story_filter.bind(asc.ascended_id), 130, 32))
	actions.add_child(_make_button("前往演武场编队", open_training_arena, 140, 32))
	if asc.origin_world_id != "" and world_manager.get_world(asc.origin_world_id) != null:
		actions.add_child(_make_button("查看原世界宿主", _on_open_host_profile.bind(asc.origin_world_id, asc.origin_character_id), 140, 32))
	_content.add_child(actions)

func _build_celestial_treasury_content() -> void:
	var all: Array = EquipmentManager.get_all_instances()
	var barrier_state: Dictionary = invasion_manager.get_barrier_state()
	var head_lines: Array[String] = []
	head_lines.append("已拥有超品道具 %d 件 ｜ 宝库 %d ｜ 已装备 %d ｜ 结界嵌槽 %d/%d" % [all.size(), EquipmentManager.get_treasury_instances().size(), _count_equipped(), EquipmentManager.get_barrier_instances().size(), EquipmentManager.get_barrier_sockets()])
	head_lines.append("获取渠道：顶级秘境探索、污染强者战利品、世界净化奖励、特殊世界事件、宿主飞升携带、宿主主动赠予主神。每件道具同一获取事件只结算一次。")
	_content.add_child(_make_card([_make_label("\n".join(head_lines), 12, Color(0.92, 0.86, 0.66), true)], 10))
	_content.add_child(_make_section("超品道具与流转"))
	if all.is_empty():
		_content.add_child(_make_card([_make_label("宝库中尚无超品道具。首次宿主飞升时会获赠一件，亦可通过世界净化、特殊事件等渠道获得。", 13, Color(0.82, 0.86, 0.90), true)], 8))
	else:
		for raw in all:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var inst: Dictionary = raw
			var iid: String = str(inst.get("instance_id", ""))
			var loc: String = str(inst.get("location", "treasury"))
			var loc_txt: String = {"treasury": "神庭宝库", "equipped": "已装备", "barrier": "已嵌入神域结界", "carried": "携带中"}.get(loc, "暂存")
			if loc == "equipped":
				var eq_owner: AscendedCharacter = ascension_manager.get_ascended(str(inst.get("equipped_by", "")))
				if eq_owner != null:
					loc_txt = "已装备（%s）" % eq_owner.name
			var def: Dictionary = EquipmentManager.get_definition(str(inst.get("definition_id", "")))
			var lines: Array[String] = []
			lines.append("%s ｜ %s ｜ 状态：%s" % [str(inst.get("name", "")), _item_type_label(str(inst.get("item_type", ""))), loc_txt])
			lines.append(str(def.get("description", "")))
			var origin_world: String = _world_display_name(str(inst.get("origin_world_id", "")))
			var origin_char: String = _character_display_name(str(inst.get("origin_world_id", "")), str(inst.get("origin_character_id", "")))
			lines.append("来源：%s ｜ 原世界：%s ｜ 原人物：%s ｜ 获得于第 %d 时辰" % [_acquisition_source_label(str(inst.get("acquisition_source", ""))), origin_world, origin_char, int(inst.get("acquired_tick", 0))])
			var hist: Array = inst.get("history", [])
			if not hist.is_empty():
				var hist_parts: Array[String] = []
				for h in hist:
					if typeof(h) == TYPE_DICTIONARY:
						var h_actor: String = str(h.get("owner_id", ""))
						if h_actor != "":
							var h_asc: AscendedCharacter = ascension_manager.get_ascended(h_actor)
							h_actor = h_asc.name if h_asc != null else "神庭"
						hist_parts.append(_history_action_label(str(h.get("action", ""))) + (("→" + h_actor) if str(h.get("owner_id", "")) != "" else ""))
				lines.append("流转记录：" + " / ".join(hist_parts))
			lines.append("效果：被动 %s ｜ 触发 %s" % [_passive_effect_text(inst.get("passive_effects", {})), _summarize_triggers(inst.get("active_triggers", []))])
			var card_rows: Array = [_make_label("\n".join(lines), 12, Color(0.88, 0.90, 0.86), true)]
			var btns := HBoxContainer.new()
			btns.add_theme_constant_override("separation", 6)
			if loc == "treasury":
				var asc_list: Array = ascension_manager.get_all_ascended()
				for raw_a in asc_list:
					if raw_a is AscendedCharacter:
						var a: AscendedCharacter = raw_a
						btns.add_child(_make_button("装备给 %s" % a.name, _on_equip_item.bind(iid, a.ascended_id), 140, 28))
				if bool(def.get("barrier_socket_allowed", false)):
					var inst_btn := _make_button("嵌入神域结界", _on_install_barrier.bind(iid), 130, 28)
					inst_btn.disabled = EquipmentManager.get_barrier_instances().size() >= EquipmentManager.get_barrier_sockets()
					btns.add_child(inst_btn)
			elif loc == "equipped":
				btns.add_child(_make_button("卸下回宝库", _on_unequip_item.bind(iid), 120, 28))
			elif loc == "barrier":
				btns.add_child(_make_button("移出结界", _on_remove_barrier.bind(iid), 110, 28))
			if btns.get_child_count() > 0:
				card_rows.append(btns)
			_content.add_child(_make_card(card_rows, 8))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	foot.add_child(_make_button("查看神域结界", open_divine_barrier, 130, 32))
	foot.add_child(_make_button("查看飞升者名录", open_ascended_list, 140, 32))
	foot.add_child(_make_button("返回飞升台", open_ascension_platform, 120, 32))
	_content.add_child(foot)

func _count_equipped() -> int:
	var n: int = 0
	for inst in EquipmentManager.get_all_instances():
		if typeof(inst) == TYPE_DICTIONARY and str(inst.get("location", "")) == "equipped":
			n += 1
	return n

func _summarize_triggers(triggers) -> String:
	if typeof(triggers) != TYPE_ARRAY or (triggers as Array).is_empty():
		return "无主动触发"
	var parts: Array[String] = []
	for t in triggers:
		if typeof(t) == TYPE_DICTIONARY:
			parts.append("%s（%s）" % [str(t.get("name","法器效果")), {"battle_start":"开战","interval":"定时","on_poison_hit":"施毒命中","lethal":"受到致命伤","barrier_passive":"结界常驻"}.get(t.get("trigger",""),"被动")])
	return "、".join(parts)

func _on_equip_item(instance_id: String, owner_id: String) -> void:
	var res: Dictionary = EquipmentManager.equip(instance_id, owner_id)
	if bool(res.get("ok", false)):
		var a: AscendedCharacter = ascension_manager.get_ascended(owner_id)
		_set_status("已装备：%s → %s" % [str(res.get("instance", {}).get("name", "")), a.name if a != null else owner_id])
	else:
		_set_status("装备失败：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _on_unequip_item(instance_id: String) -> void:
	var res: Dictionary = EquipmentManager.unequip(instance_id)
	if bool(res.get("ok", false)):
		_set_status("已卸下并放回神庭宝库。")
	else:
		_set_status("卸下失败：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _on_install_barrier(instance_id: String) -> void:
	var res: Dictionary = EquipmentManager.install_barrier(instance_id)
	if bool(res.get("ok", false)):
		_set_status("已嵌入神域结界。")
	else:
		_set_status("嵌入失败：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _on_remove_barrier(instance_id: String) -> void:
	var res: Dictionary = EquipmentManager.remove_from_barrier(instance_id)
	if bool(res.get("ok", false)):
		_set_status("已从结界移出并放回宝库。")
	else:
		_set_status("移出失败：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _build_training_arena_content() -> void:
	_formation_option_slots.clear()
	var fe: Dictionary = ascension_manager.get_formation_effects()
	var formation: Dictionary = ascension_manager.get_formation()
	var current_preset: String = str(formation.get("preset", "balanced"))
	var fcfg: Dictionary = ascension_manager.config.get("formation", {}) if typeof(ascension_manager.config.get("formation", {})) == TYPE_DICTIONARY else {}
	var presets: Dictionary = fcfg.get("presets", {}) if typeof(fcfg.get("presets", {})) == TYPE_DICTIONARY else {}
	_content.add_child(_make_card([
		_make_label("当前阵型：%s ｜ %s" % [str(fe.get("preset_name", "")), str(fe.get("preset_description", ""))], 14, Color(0.96, 0.86, 0.58), true),
		_make_label("组合效果：%s ｜ %s\n全队攻击 ×%.2f ｜ 全队防御 ×%.2f ｜ 结界承伤 ×%.2f ｜ 上阵 %d/3" % [str((fe.get("combo", {}) as Dictionary).get("name", "无")), str((fe.get("combo", {}) as Dictionary).get("description", "")), float(fe.get("attack_multiplier", 1.0)), float(fe.get("defense_multiplier", 1.0)), float(fe.get("barrier_damage_multiplier", 1.0)), int(fe.get("member_count", 0))], 12, Color(0.84, 0.90, 0.94), true),
	], 9))
	# 阵型选择
	_content.add_child(_make_section("选择阵型（前卫/中卫/后卫）"))
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	for pid in ["balanced", "assault", "guard", "custom"]:
		var pcfg: Dictionary = presets.get(pid, {}) if typeof(presets.get(pid, {})) == TYPE_DICTIONARY else {}
		var pbtn := _make_button(("✓ " if current_preset == pid else "") + str(pcfg.get("name", pid)), _on_preset_selected.bind(pid), 120, 30)
		preset_row.add_child(pbtn)
	_content.add_child(preset_row)
	# 三席
	var all_asc: Array = ascension_manager.get_all_ascended()
	_content.add_child(_make_section("编队席位"))
	for slot_id in ["front", "mid", "rear"]:
		var slot_name: String = {"front": "前卫", "mid": "中卫", "rear": "后卫"}.get(slot_id, slot_id)
		var current_id: String = str((formation.get("slots", {}) as Dictionary).get(slot_id, "")) if typeof(formation.get("slots", {})) == TYPE_DICTIONARY else ""
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var slot_lab := _make_label("%s：" % slot_name, 13, Color(0.94, 0.84, 0.56), false)
		slot_lab.custom_minimum_size = Vector2(52, 0)
		row.add_child(slot_lab)
		var opt := OptionButton.new()
		opt.custom_minimum_size = Vector2(240, 30)
		opt.add_item("（空）")
		opt.set_item_metadata(0, "")
		var sel_idx: int = 0
		for raw in all_asc:
			if raw is AscendedCharacter:
				var a: AscendedCharacter = raw
				opt.add_item("%s（%s｜%s）" % [a.name, a.ascension_rank, "受伤" if a.is_injured() else "健康"])
				opt.set_item_metadata(opt.item_count - 1, a.ascended_id)
				if a.ascended_id == current_id:
					sel_idx = opt.item_count - 1
		opt.select(sel_idx)
		opt.item_selected.connect(_on_slot_selected.bind(slot_id, opt))
		row.add_child(opt)
		var current_asc: AscendedCharacter = ascension_manager.get_ascended(current_id)
		if current_asc != null:
			var info_lab := _make_label("生命 %d ｜ 攻 %.1f ｜ 防 %.1f ｜ %s" % [int(current_asc.combat_stats.get("max_hp", 0)), float(current_asc.combat_stats.get("attack", 0.0)), float(current_asc.combat_stats.get("defense", 0.0)), "负伤中（属性 ×%.1f）" % current_asc.get_injury_penalty() if current_asc.is_injured() else "健康"], 12, Color(0.84, 0.88, 0.92), false)
			row.add_child(info_lab)
		else:
			row.add_child(_make_label("未安排", 12, Color(0.68, 0.72, 0.78), false))
		_content.add_child(_make_card([row], 6))
	# 受伤提示
	var injured: Array = []
	for raw2 in all_asc:
		if raw2 is AscendedCharacter and raw2.is_injured():
			injured.append(raw2)
	if not injured.is_empty():
		var ilines: Array[String] = []
		for a in injured:
			ilines.append("%s：%s（攻击/防御/生命按惩罚系数折算，随时间恢复；战斗中不会永久死亡）" % [a.name, _asc_status_text(a)])
		_content.add_child(_make_card([_make_label("负伤飞升者\n" + "\n".join(ilines), 12, Color(0.96, 0.72, 0.62), true)], 8))
	# 模拟战
	_content.add_child(_make_section("演武场切磋"))
	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 8)
	info_row.add_child(_make_button("开始模拟战", _on_arena_simulate, 130, 32))
	info_row.add_child(_make_button("打开神域结界/防守", open_divine_barrier, 160, 32))
	info_row.add_child(_make_button("查看飞升者名录", open_ascended_list, 140, 32))
	info_row.add_child(_make_button("返回飞升台", open_ascension_platform, 120, 32))
	_content.add_child(info_row)
	_content.add_child(_make_label("使用当前编队切磋，不消耗生命、护具、护命次数或道具。", 12, Color(0.76, 0.82, 0.88), true))
	var reports: Array = ascension_manager.get_arena_reports()
	if not reports.is_empty():
		var rep: Dictionary = reports[reports.size() - 1]
		var fr: Dictionary = rep.get("result", {}) if typeof(rep.get("result", {})) == TYPE_DICTIONARY else {}
		var rlines: Array[String] = []
		var fighter_names := {}
		for fighter in rep.get("record",{}).get("combatants",[]):
			fighter_names[fighter.character_id] = fighter.name
		rlines.append("最近模拟战：%s ｜ 用时 %.2f 秒" % ["我方获胜" if int(fr.get("winner_team_id",-1)) == 0 else ("对方获胜" if int(fr.get("winner_team_id",-1)) == 1 else "平局"), float(fr.get("duration", 0.0))])
		var fh: Dictionary = fr.get("final_hp", {}) if typeof(fr.get("final_hp", {})) == TYPE_DICTIONARY else {}
		for cid in fh:
			var one: Dictionary = fh[cid]
			rlines.append("· %s：%d/%d（%s）" % [fighter_names.get(cid,"参战者"), int(one.get("hp", 0)), int(one.get("max_hp", 1)), "存活" if bool(one.get("alive", true)) else ("撤离" if bool(one.get("escaped", false)) else "倒下")])
		_content.add_child(_make_card([_make_label("\n".join(rlines), 12, Color(0.86, 0.90, 0.86), true)], 8))

func _on_preset_selected(preset: String) -> void:
	var res: Dictionary = ascension_manager.set_formation(preset, {})
	_set_status("阵型已切换：%s" % str((ascension_manager.config.get("formation", {}) as Dictionary).get("presets", {}).get(preset, {}).get("name", preset)) if bool(res.get("ok", false)) else str(res.get("reason", "")), not bool(res.get("ok", false)))
	_refresh_content()

func _on_slot_selected(index: int, slot_id: String, opt: OptionButton) -> void:
	var aid: String = str(opt.get_item_metadata(index))
	var preset: String = str((ascension_manager.get_formation() as Dictionary).get("preset", "custom"))
	var res: Dictionary = ascension_manager.set_formation(preset, {slot_id: aid})
	if bool(res.get("ok", false)):
		_set_status("编队已更新：%s。" % {"front": "前卫", "mid": "中卫", "rear": "后卫"}.get(slot_id, slot_id))
	else:
		_set_status("编队失败：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _on_arena_simulate() -> void:
	var res: Dictionary = ascension_manager.simulate_arena_battle()
	if bool(res.get("ok", false)):
		var record: Dictionary = res.get("report",{}).get("record",{})
		if not record.is_empty():
			_get_battle_panel()._play_record(null, record)
		_set_status("演武场切磋已记录。")
	else:
		_set_status("无法开始模拟战：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _build_divine_barrier_content() -> void:
	var bs: Dictionary = invasion_manager.get_barrier_state()
	var head_lines: Array[String] = []
	if not bool(bs.get("available", false)):
		head_lines.append("尚未建造神域结界。请先建造主神殿、飞升台与演武场后建造神域结界。")
	else:
		head_lines.append("%s Lv.%d ｜ 耐久 %d/%d（%d 段 × %d）｜ 伤害减免 %.0f%% ｜ 魔气暴露倍率 ×%.2f" % [str(bs.get("name", "神域结界")), int(bs.get("level", 0)), int(bs.get("current_hp", 0)), int(bs.get("max_hp", 0)), int(bs.get("segments", 3)), int(bs.get("segment_hp", 0)), float(bs.get("damage_reduction", 0.0)) * 100.0, float(bs.get("corruption_exposure_multiplier", 1.0))])
		var installed: Array = bs.get("installed", []) if typeof(bs.get("installed", [])) == TYPE_ARRAY else []
		var inst_names: Array[String] = []
		for it in installed:
			if typeof(it) == TYPE_DICTIONARY:
				inst_names.append(str(it.get("name", "")))
		head_lines.append("嵌槽 %d/%d ｜ 已嵌入：%s%s" % [installed.size(), int(bs.get("sockets", 2)), "、".join(inst_names) if not inst_names.is_empty() else "无", " ｜ 结界已损坏，重试防守前会修复" if bool(bs.get("broken", false)) else ""])
	var hcards: Array = [_make_label("\n".join(head_lines), 13, Color(0.86, 0.92, 0.96), true)]
	var hbtns := HBoxContainer.new()
	hbtns.add_theme_constant_override("separation", 6)
	hbtns.add_child(_make_button("修复结界", _on_repair_barrier, 100, 28))
	hbtns.add_child(_make_button("打开神庭宝库", open_celestial_treasury, 130, 28))
	hbtns.add_child(_make_button("打开演武场编队", open_training_arena, 140, 28))
	hcards.append(hbtns)
	_content.add_child(_make_card(hcards, 9))
	_content.add_child(_make_section("天外之魔入侵战役"))
	var campaigns: Array = invasion_manager.get_all_campaigns()
	for raw in campaigns:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = raw
		var cid: String = str(c.get("id", ""))
		var state: String = str(c.get("state", "locked"))
		var state_cn: String = {"locked": "未解锁", "warning": "预警", "preparation": "备战中", "in_progress": "防守进行中", "victory": "已胜利", "defeat": "防守失败", "recovery": "恢复状态"}.get(state, "待定")
		var lines: Array[String] = []
		lines.append("【%s】 ｜ 状态：%s ｜ 尝试 %d ｜ 胜利 %d ｜ 失败 %d" % [str(c.get("name", "入侵战役")), state_cn, int(c.get("attempts", 0)), int(c.get("victories", 0)), int(c.get("defeats", 0))])
		lines.append(str(c.get("description", "")))
		if state == "locked":
			lines.append("解锁条件：%s" % _campaign_trigger_text(cid))
		if state == "warning":
			lines.append("预警已出现（不会强制倒计时）。请先进入备战、调整编队后开始防守；玩家只能观看，不可操控战斗。")
		if state in ["defeat", "recovery"]:
			var reason: String = str(c.get("last_failure_reason", ""))
			if reason != "":
				lines.append("失败原因：" + reason)
			var an: Dictionary = c.get("last_analysis", {}) if typeof(c.get("last_analysis", {})) == TYPE_DICTIONARY else {}
			if not an.is_empty():
				lines.append("战报：结界 %d/%d ｜ 已出波次 %d/%d ｜ 飞升者负伤（非死亡），已进入恢复。" % [int(an.get("barrier_hp", 0)), int(an.get("barrier_max_hp", 0)), int(an.get("waves_spawned", 0)), int(an.get("waves_total", 0))])
		if state == "victory":
			lines.append("首次通关奖励：信仰 +%d ｜ 首次通关时辰 %d" % [int(c.get("reward_faith", 0)), int(c.get("first_clear_tick", -1))])
		var fallen: Dictionary = c.get("fallen_return", {}) if typeof(c.get("fallen_return", {})) == TYPE_DICTIONARY else {}
		if not fallen.is_empty():
			lines.append("特殊事件：%s 以【故人归来】姿态出现（原世界 %s / 人物 %s）。" % [str(fallen.get("name", "")), _world_display_name(str(fallen.get("world_id", ""))), _character_display_name(str(fallen.get("world_id", "")), str(fallen.get("character_id", "")))])
			var st: Dictionary = fallen.get("story", {}) if typeof(fallen.get("story", {})) == TYPE_DICTIONARY else {}
			if not st.is_empty():
				var paras = st.get("paragraphs", [])
				if typeof(paras) == TYPE_ARRAY:
					for ps in paras:
						lines.append("  " + str(ps))
		if str(c.get("fallen_outcome", "")) != "":
			lines.append("故人归来结算：%s" % str(c.get("fallen_outcome", "")))
		var res: Dictionary = c.get("last_result", {}) if typeof(c.get("last_result", {})) == TYPE_DICTIONARY else {}
		if not res.is_empty():
			var ar_list: Array = res.get("ascended", []) if typeof(res.get("ascended", [])) == TYPE_ARRAY else []
			for ar in ar_list:
				if typeof(ar) == TYPE_DICTIONARY:
					lines.append("  · %s：生命 %d/%d ｜ 伤情 %s%s" % [str(ar.get("name", "")), int(ar.get("hp", 0)), int(ar.get("max_hp", 0)), _injury_state_label(str(ar.get("injury_state", "healthy"))), " ｜ 护命触发（剩 %d 次）" % int(ar.get("life_guard_charges_left", 0)) if bool(ar.get("life_guard_triggered", false)) else ""])
		var crow: Array = [_make_label("\n".join(lines), 12, Color(0.88, 0.90, 0.88), true)]
		var btns := HBoxContainer.new()
		btns.add_theme_constant_override("separation", 6)
		match state:
			"locked":
				var lb := _make_button("尚未解锁", Callable(), 110, 28)
				lb.disabled = true
				btns.add_child(lb)
			"warning":
				btns.add_child(_make_button("进入备战", _on_campaign_prepare.bind(cid), 100, 28))
			"preparation":
				btns.add_child(_make_button("开始防守（观看）", _on_campaign_start.bind(cid), 150, 28))
			"in_progress":
				btns.add_child(_make_button("继续观战", _on_campaign_watch.bind(cid), 110, 28))
			"defeat":
				btns.add_child(_make_button("进入恢复", _on_campaign_ack.bind(cid), 100, 28))
				btns.add_child(_make_button("修复并重新挑战", _on_campaign_retry.bind(cid), 150, 28))
			"recovery":
				btns.add_child(_make_button("调整完成 · 重新挑战", _on_campaign_retry.bind(cid), 180, 28))
			"victory":
				var vb := _make_button("已守住", Callable(), 90, 28)
				vb.disabled = true
				btns.add_child(vb)
		if state in ["preparation", "warning", "defeat", "recovery"]:
			btns.add_child(_make_button("调整编队", open_training_arena, 100, 28))
		crow.append(btns)
		_content.add_child(_make_card(crow, 8))
	# 故人归来记录
	var frecs: Array = invasion_manager.get_fallen_return_records()
	if not frecs.is_empty():
		_content.add_child(_make_section("故人归来记录"))
		var fl: Array[String] = []
		for raw2 in frecs:
			if typeof(raw2) == TYPE_DICTIONARY:
				fl.append("%s ｜ 原世界 %s / 人物 %s ｜ 结果：%s ｜ 时辰 %d" % [str(raw2.get("name", "")), _world_display_name(str(raw2.get("world_id", ""))), _character_display_name(str(raw2.get("world_id", "")), str(raw2.get("character_id", ""))), str(raw2.get("outcome", "")), int(raw2.get("tick", 0))])
		_content.add_child(_make_card([_make_label("\n".join(fl), 12, Color(0.90, 0.84, 0.94), true)], 8))

func _campaign_trigger_text(cid: String) -> String:
	var cfg: Dictionary = invasion_manager.get_config_campaign(cid)
	var trig: Dictionary = cfg.get("trigger", {}) if typeof(cfg.get("trigger", {})) == TYPE_DICTIONARY else {}
	match str(trig.get("type", "")):
		"first_ascension":
			return "完成首次宿主飞升"
		"campaign_victory":
			var req: String = str(trig.get("mainline_required", ""))
			var extra: String = ""
			if req != "":
				extra += " 并完成主线「%s」" % _mainline_step_label(req)
			if int(trig.get("min_discovered_worlds", 0)) > 0:
				extra += " 且发现至少 %d 个世界" % int(trig.get("min_discovered_worlds", 0))
			var prev_cid: String = str(trig.get("campaign", ""))
			var prev_cfg: Dictionary = invasion_manager.get_config_campaign(prev_cid)
			return "击退「%s」%s" % [str(prev_cfg.get("name", prev_cid)), extra]
	return "满足对应主线与世界探索条件"

func _on_repair_barrier() -> void:
	invasion_manager.repair_barrier()
	_set_status("神域结界已修复。")
	_refresh_content()

func _on_campaign_prepare(cid: String) -> void:
	var res: Dictionary = invasion_manager.begin_preparation(cid)
	_set_status("已进入备战：%s" % cid if bool(res.get("ok", false)) else str(res.get("reason", "无法备战")), not bool(res.get("ok", false)))
	_refresh_content()

func _on_campaign_ack(cid: String) -> void:
	var res: Dictionary = invasion_manager.acknowledge_defeat(cid)
	_set_status("已进入恢复状态：飞升者将随时间恢复。" if bool(res.get("ok", false)) else str(res.get("reason", "")), not bool(res.get("ok", false)))
	_refresh_content()

func _on_campaign_start(cid: String) -> void:
	var res: Dictionary = invasion_manager.start_defense(cid)
	if bool(res.get("ok", false)):
		_set_status("神域防守开始。")
		if DisplayServer.get_name() != "headless":
			var bp = _get_battle_panel()
			if bp != null and bp.has_method("open_invasion_battle"):
				bp.open_invasion_battle(str(res.get("battle_id", "")))
	else:
		_set_status("无法开始防守：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _on_campaign_retry(cid: String) -> void:
	var res: Dictionary = invasion_manager.repair_and_retry(cid)
	if bool(res.get("ok", false)):
		_set_status("结界已修复，重新挑战。")
		if DisplayServer.get_name() != "headless":
			var bp = _get_battle_panel()
			if bp != null and bp.has_method("open_invasion_battle"):
				bp.open_invasion_battle(str(res.get("battle_id", "")))
	else:
		_set_status("无法重新挑战：%s" % str(res.get("reason", "")), true)
	_refresh_content()

func _on_campaign_watch(cid: String) -> void:
	var camp: Dictionary = invasion_manager.get_campaign(cid)
	var bid: String = str(camp.get("active_battle_id", ""))
	if bid != "" and DisplayServer.get_name() != "headless":
		var bp = _get_battle_panel()
		if bp != null and bp.has_method("open_invasion_battle"):
			bp.open_invasion_battle(bid)
	_refresh_content()

func _build_ascension_story_content() -> void:
	var stories: Array = ascension_manager.get_story_log(_story_filter_ascended_id)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	var filter_text: String = "全部飞升纪事"
	if _story_filter_ascended_id != "":
		var filt_asc: AscendedCharacter = ascension_manager.get_ascended(_story_filter_ascended_id)
		filter_text = filt_asc.name if filt_asc != null else "指定飞升者"
	top.add_child(_make_label("当前筛选：%s ｜ 共 %d 条记录" % [filter_text, stories.size()], 12, Color(0.82, 0.86, 0.92), false))
	top.add_child(_make_button("查看全部", _on_open_story_filter.bind(""), 100, 28))
	top.add_child(_make_button("返回飞升台", open_ascension_platform, 110, 28))
	_content.add_child(top)
	if stories.is_empty():
		_content.add_child(_make_card([_make_label("尚无飞升纪事。向满足条件的宿主发出邀请后，将依据其真实经历生成剧情。", 13, Color(0.84, 0.86, 0.90), true)], 8))
		return
	for i in range(stories.size() - 1, -1, -1):
		if typeof(stories[i]) != TYPE_DICTIONARY:
			continue
		var st: Dictionary = stories[i]
		var meta: Dictionary = st.get("meta", {}) if typeof(st.get("meta", {})) == TYPE_DICTIONARY else {}
		var header := VBoxContainer.new()
		header.add_theme_constant_override("separation", 2)
		header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title_lbl := _make_label("【%s】%s" % [_story_stage_label(str(st.get("stage", ""))), str(st.get("title", ""))], 15, Color(0.96, 0.84, 0.56), true)
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.custom_minimum_size = Vector2(420, 0)
		header.add_child(title_lbl)
		var meta_lbl := _make_label("时辰 %d ｜ 世界 %s ｜ 人物 %s" % [int(st.get("main_tick", 0)), str(meta.get("world_name", "")) if str(meta.get("world_name", "")) != "" else _world_display_name(str(meta.get("world_id", ""))), _character_display_name(str(meta.get("world_id", "")), str(meta.get("character_id", meta.get("ascended_id", ""))))], 11, Color(0.72, 0.78, 0.86), true)
		meta_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meta_lbl.custom_minimum_size = Vector2(420, 0)
		header.add_child(meta_lbl)
		var paras = st.get("paragraphs", [])
		var body: String = ""
		if typeof(paras) == TYPE_ARRAY:
			var pl: Array[String] = []
			for ps in paras:
				pl.append(str(ps))
			body = "\n".join(pl)
		var children: Array = [header, _make_label(body, 13, Color(0.90, 0.90, 0.88), true)]
		var choices = meta.get("choices", [])
		if typeof(choices) == TYPE_ARRAY and not (choices as Array).is_empty():
			children.append(_make_label("可选行动：" + "、".join(choices), 12, Color(0.80, 0.84, 0.92), true))
		if meta.has("mechanics") and typeof(meta.get("mechanics")) == TYPE_DICTIONARY:
			var mech: Dictionary = meta["mechanics"]
			children.append(_make_label("宿主的考量：信任 %.2f ｜ 感激 %.2f ｜ 疑虑 %.2f ｜ 抱负 %.2f ｜ 牵挂 %.2f ｜ 帮助 %d ｜ 高风险 %d ｜ 接受概率 %.2f ｜ 结果 %s" % [float(mech.get("trust", 0.0)), float(mech.get("gratitude", 0.0)), float(mech.get("suspicion", 0.0)), float(mech.get("ambition", 0.0)), float(mech.get("attachment", 0.0)), int(mech.get("help_count", 0)), int(mech.get("high_risk_count", 0)), float(mech.get("accept_chance", 0.0)), _state_label_cn(str(mech.get("decision", "")))], 11, Color(0.74, 0.80, 0.88), true))
		_content.add_child(_make_card(children, 9))


# ---------------------------------------------------------------------------
# 显示名 / 中文文案辅助（避免把内部 ID、英文枚举、JSON 直接显示给玩家）
# ---------------------------------------------------------------------------

func _school_display_name(school_id: String) -> String:
	if school_id == "":
		return "—"
	return SkillDefinition.get_school_name(school_id)

func _system_display_name(system_type_id: String) -> String:
	if system_type_id == "":
		return "无"
	if system_manager != null and system_manager.has_method("get_system_name"):
		return str(system_manager.get_system_name(system_type_id))
	return system_type_id

func _original_system_label(asc: AscendedCharacter) -> String:
	if asc.original_system_id == "":
		return "无系统"
	return "编号 %s" % asc.original_system_id

func _skill_name_list(skill_ids: Array) -> Array[String]:
	var out: Array[String] = []
	for raw in skill_ids:
		var sid: String = str(raw)
		var sk: Dictionary = SkillDefinition.get_skill(sid)
		out.append(str(sk.get("name", "秘术")))
	return out

func _affix_name_list(affix_ids: Array) -> Array[String]:
	var out: Array[String] = []
	for raw in affix_ids:
		var aid: String = str(raw)
		var nm: String = aid
		if system_manager != null and system_manager.has_method("get_affix_name"):
			nm = str(system_manager.get_affix_name(aid))
		out.append(nm)
	return out

func _life_guard_text(cfg: Dictionary) -> String:
	var eff: Dictionary = cfg.get("effect", cfg) if typeof(cfg.get("effect", cfg)) == TYPE_DICTIONARY else cfg
	if not eff.is_empty():
		var charges: int = int(eff.get("charges", 0))
		var hp_after: int = int(eff.get("hp_after", 1))
		return "受致命伤时保留 %d 点生命并自动脱离战斗（共 %d 次）" % [hp_after, maxi(1, charges)]
	return "护命已配置"

func _item_type_label(item_type: String) -> String:
	return {
		"weapon": "武器", "relic": "法宝", "seal": "印玺", "orb": "宝珠",
		"lotus": "灵莲", "bow": "长弓", "array": "阵盘", "lamp": "灵灯",
	}.get(item_type, item_type if item_type != "" else "道具")

func _acquisition_source_label(src: String) -> String:
	return {
		"top_secret_realm": "顶级秘境", "corrupted_boss": "污染强者战利品",
		"world_purified": "世界净化奖励", "special_event": "特殊世界事件",
		"ascension_gift": "宿主飞升携带", "host_gift": "宿主主动赠予",
	}.get(src, "其他来源")

func _history_action_label(action_id: String) -> String:
	return {
		"acquired": "获得", "equipped": "装备", "unequipped": "卸下",
		"installed_barrier": "嵌入结界", "removed_from_barrier": "移出结界",
	}.get(action_id, "流转")

func _passive_effect_text(raw) -> String:
	if typeof(raw) != TYPE_DICTIONARY or (raw as Dictionary).is_empty():
		return "无"
	var parts: Array[String] = []
	var names: Dictionary = {
		"attack_multiplier": "攻击", "defense_multiplier": "防御",
		"poison_duration_multiplier": "中毒持续时间", "poison_damage_multiplier": "中毒伤害",
		"barrier_max_hp_multiplier": "结界耐久", "barrier_damage_multiplier": "结界承伤",
		"corruption_exposure_multiplier": "魔气暴露",
	}
	for key in raw:
		var k: String = str(key)
		var v = raw[key]
		if k == "basic_attack_pierce" or k == "projectile_pierce":
			parts.append("%s额外穿透 %d 个目标" % ["普攻" if k == "basic_attack_pierce" else "投射物", int(v)])
		elif k == "demon_damage_bonus":
			parts.append("对魔族伤害 +%d%%" % int(round(float(v) * 100.0)))
		elif names.has(k) and (k.find("multiplier") >= 0):
			parts.append("%s ×%.2f" % [str(names[k]), float(v)])
		else:
			parts.append("附加效果已生效")
	return "、".join(parts) if not parts.is_empty() else "无"

func _world_display_name(world_id: String) -> String:
	if world_id == "":
		return "—"
	if world_manager != null:
		var w = world_manager.get_world(world_id)
		if w != null and str(w.name) != "":
			return str(w.name)
	return "未知世界"

func _character_display_name(world_id: String, character_id: String) -> String:
	if character_id == "":
		return "—"
	if world_manager != null:
		var w = world_manager.get_world(world_id)
		if w != null:
			var c = w.get_character(character_id)
			if c != null and str(c.name) != "":
				return str(c.name)
	return "未知人物"

func _injury_state_label(state: String) -> String:
	return {
		"healthy": "健康", "injured": "受伤", "recovering": "恢复中",
	}.get(state, state if state != "" else "健康")

func _mainline_step_label(step_id: String) -> String:
	if main_line_manager != null and main_line_manager.has_method("get_step_title"):
		var t: String = str(main_line_manager.get_step_title(step_id))
		if t != "" and t != step_id:
			return t
	return {
		"repel_void_scout": "击退虚空斥候",
		"complete_second_defense": "完成第二次神域防守",
		"defeat_demon_overlord": "击退天魔统领",
	}.get(step_id, "主线任务")

func _story_stage_label(stage: String) -> String:
	return {
		"first_meeting": "初见主神",
		"farewell": "告别宿主",
		"arrival": "登神长阶",
		"origin": "系统起源",
		"invitation": "接引邀请",
	}.get(stage, "往事")

func _purify_cost(req: Dictionary) -> String:
	if req.is_empty():
		return "无"
	var item := {"purification_crystal":"净化水晶","spirit_stone":"灵石"}.get(req.get("item",""),"净化材料") as String
	return "%s × %d" % [item,int(req.get("count",1))]

func _cause(value: String) -> String:
	var key := value.get_slice(":",0)
	return str({"settlement_tick":"魔气蔓延","seal_source":"封印污染源","npc_suppress":"修士压制",
		"host_fallen":"宿主堕魔","crusade":"讨伐","purification":"净化","collapse":"天地崩塌",
		"":"", "world_collapse":"世界崩溃"}.get(key,"局势变化" if value.is_valid_ascii_identifier() or "_" in value else value))
