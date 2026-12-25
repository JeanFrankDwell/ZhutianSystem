class_name BattlePanel
extends Control
## 战斗观看界面：实时观战 / 加速 / 跳过 / 跟随 / 查看属性技能状态 / 日志 / 结果 / 只读回放。
## 设计原则：玩家只能观看与调整观看方式，不能手动释放技能或改变战斗结果。

const PANEL_BG := Color("0c202bf7")
const PANEL_BORDER := Color("8b7955")
const GOLD := Color(0.96, 0.82, 0.46, 1.0)
const TEXT_MAIN := Color(0.90, 0.93, 0.97, 1.0)
const TEXT_DIM := Color(0.64, 0.72, 0.82, 1.0)

var _main: Node = null
var _combat_manager: Node = null
var _world_manager: Node = null
var _tick_manager: Node = null
var _invasion_manager: Node = null

var _view: BattleView = null
var _camera: BattleCamera = null
var _top_title: Label = null
var _top_mode: Label = null
var _top_time: Label = null
var _pause_btn: Button = null
var _speed_btns: Array = []
var _skip_btn: Button = null
var _follow_opt: OptionButton = null
var _auto_defer_check: CheckBox = null
var _inspect_portrait: PortraitView = null
var _barrier_icon := TextureRect.new()
var _inspect_header_label: Label = null
var _inspect_label: RichTextLabel = null
var _log_label: RichTextLabel = null
var _fighters_box: VBoxContainer = null
var _result_panel: PanelContainer = null
var _result_title: Label = null
var _result_summary: Label = null
var _result_details: RichTextLabel = null
var _result_narrative: RichTextLabel = null
var _replay_btn: Button = null
var _result_close_btn: Button = null
var _hint_label: Label = null

var _mode: String = "live"          # live / replay
var _world: WorldInstance = null
var _world_id: String = ""
var _battle_id: String = ""
var _sim: CombatSimulation = null
var _replay_sim: CombatSimulation = null
var _record: Dictionary = {}
var _settled_summary: Dictionary = {}
var _host_id: String = ""
var _selected_id: String = ""
var _paused: bool = false
var _speed: int = 1
var _accum: float = 0.0
var _view_accum: float = 0.0
var _log_accum: float = 0.0
var _last_snapshot: Dictionary = {}
var _world_was_paused: bool = false
var _paused_world: bool = false
var _result_shown: bool = false
var _is_invasion: bool = false
var _invasion_campaign_id: String = ""
var _invasion_result: Dictionary = {}

func _ready() -> void:
	add_child(writer)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	anchors_preset = Control.PRESET_FULL_RECT
	anchor_right = 1.0
	anchor_bottom = 1.0
	_main = _find_main()
	if _main != null:
		_combat_manager = _main.get_node_or_null("CombatManager")
		_world_manager = _main.get_node_or_null("WorldManager")
		_tick_manager = _main.get_node_or_null("TickManager")
		_invasion_manager = _main.get_node_or_null("InvasionManager")
		if _invasion_manager != null:
			if _invasion_manager.has_signal("defense_started"):
				_invasion_manager.defense_started.connect(_on_defense_started)
	_build_ui()
	if _combat_manager != null:
		if _combat_manager.has_signal("battle_started"):
			_combat_manager.battle_started.connect(_on_battle_started)
		if _combat_manager.has_signal("battle_finished"):
			_combat_manager.battle_finished.connect(_on_battle_finished)
		if _auto_defer_check != null:
			_auto_defer_check.button_pressed = bool(_combat_manager.get("auto_defer_competition_battles"))
	var gs = _main.get_node_or_null("GameState") if _main != null else null
	if gs != null and gs.has_signal("game_loaded"):
		gs.game_loaded.connect(_on_game_loaded)
	if _main != null:
		var ai := _main.get_node_or_null("AIServiceClient")
		if ai != null:
			ai.ai_request_completed.connect(_invitation_answer)
			ai.ai_request_failed.connect(_invitation_failed)

func _find_main() -> Node:
	var n: Node = get_parent()
	while n != null:
		if n.has_node("CombatManager") and n.has_node("WorldManager"):
			return n
		n = n.get_parent()
	return null

func _style(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _make_button(text: String, min_w: float = 62.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 30)
	b.focus_mode = Control.FOCUS_NONE
	UIMotion.bind_button(b)
	return b

func _build_ui() -> void:
	# 背景遮罩
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.03, 0.86)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_camera = BattleCamera.new()
	_camera.name = "BattleCamera"
	add_child(_camera)
	_view = BattleView.new()
	_view.name = "BattleView"
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.anchor_right = 1.0
	_view.anchor_bottom = 1.0
	# 战场只占据左右信息栏之间的可见区域，避免 Boss / 右侧敌人被面板遮挡
	_view.offset_left = 230.0
	_view.offset_right = -315.0
	_view.offset_top = 92.0
	_view.offset_bottom = -8.0
	add_child(_view)
	_view.setup(_camera)

	# 顶部控制栏（纯观看操作）
	var top := PanelContainer.new()
	top.name = "BattleTopBar"
	top.add_theme_stylebox_override("panel", _style(PANEL_BG, PANEL_BORDER))
	top.anchor_right = 1.0
	top.offset_left = 0
	top.offset_top = 38
	top.offset_right = 0
	top.offset_bottom = 84
	add_child(top)
	var top_margin := MarginContainer.new()
	top_margin.add_theme_constant_override("margin_left", 12)
	top_margin.add_theme_constant_override("margin_right", 12)
	top_margin.add_theme_constant_override("margin_top", 4)
	top_margin.add_theme_constant_override("margin_bottom", 4)
	top.add_child(top_margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	top_margin.add_child(row)
	_top_title = Label.new()
	_top_title.name = "BattleTitleLabel"
	_top_title.text = "战斗观战"
	_top_title.add_theme_color_override("font_color", GOLD)
	_top_title.add_theme_font_size_override("font_size", 16)
	row.add_child(_top_title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_top_mode = Label.new()
	_top_mode.name = "BattleModeLabel"
	_top_title.text = "宿主交锋"
	_top_mode.text = "实时观战"
	_top_mode.add_theme_color_override("font_color", Color(0.98, 0.80, 0.46))
	_top_mode.add_theme_font_size_override("font_size", 13)
	row.add_child(_top_mode)
	_top_time = Label.new()
	_top_time.name = "BattleTimeLabel"
	_top_time.text = "0.00s"
	_top_time.custom_minimum_size = Vector2(140, 0)
	_top_time.add_theme_color_override("font_color", Color(0.72, 0.86, 0.96))
	row.add_child(_top_time)
	_pause_btn = _make_button("暂停", 58)
	_pause_btn.name = "BattlePauseButton"
	_pause_btn.pressed.connect(_toggle_pause)
	row.add_child(_pause_btn)
	for sp in [1, 2, 4]:
		var b := _make_button("%d×" % sp, 48)
		b.name = "BattleSpeed%dButton" % sp
		b.pressed.connect(_set_speed.bind(sp))
		row.add_child(b)
		_speed_btns.append(b)
	_skip_btn = _make_button("跳过", 58)
	_skip_btn.name = "BattleSkipButton"
	_skip_btn.pressed.connect(_skip_battle)
	row.add_child(_skip_btn)
	_follow_opt = OptionButton.new()
	_follow_opt.name = "BattleFollowOption"
	_follow_opt.custom_minimum_size = Vector2(140, 30)
	_follow_opt.focus_mode = Control.FOCUS_NONE
	_follow_opt.add_item("镜头：自动")
	_follow_opt.item_selected.connect(_on_follow_selected)
	row.add_child(_follow_opt)
	_auto_defer_check = CheckBox.new()
	_auto_defer_check.name = "AutoDeferCheck"
	_auto_defer_check.text = "自动观战"
	_auto_defer_check.tooltip_text = "开启后：竞争遭遇战选择战斗将进入观战界面，可暂停/加速/跳过"
	_auto_defer_check.focus_mode = Control.FOCUS_NONE
	_auto_defer_check.toggled.connect(_on_auto_defer_toggled)
	row.add_child(_auto_defer_check)
	_auto_defer_check.hide()
	var wide := _make_button("全景",64)
	wide.name = "CinemaView"
	wide.toggle_mode = true
	wide.tooltip_text = "收起两侧面板，放大战场"
	row.add_child(wide)
	var close_btn := _make_button("关闭", 58)
	close_btn.name = "BattleCloseButton"
	close_btn.pressed.connect(close_panel)
	row.add_child(close_btn)

	# 左侧参战者列表
	var left := PanelContainer.new()
	left.name = "BattleLeftPanel"
	left.add_theme_stylebox_override("panel", _style(PANEL_BG, PANEL_BORDER))
	left.anchor_left = 0.0
	left.anchor_right = 0.0
	left.anchor_top = 0.0
	left.anchor_bottom = 1.0
	left.offset_left = 12
	left.offset_top = 96
	left.offset_right = 226
	left.offset_bottom = -16
	add_child(left)
	var left_scroll := ScrollContainer.new()
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(left_scroll)
	_fighters_box = VBoxContainer.new()
	_fighters_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fighters_box.add_theme_constant_override("separation", 6)
	left_scroll.add_child(_fighters_box)
	var f_title := Label.new()
	f_title.text = "参战者（点击查看）"
	f_title.add_theme_color_override("font_color", GOLD)
	f_title.add_theme_font_size_override("font_size", 14)
	_fighters_box.add_child(f_title)
	_hint_label = Label.new()
	_hint_label.text = "仅观看 · 出招积势\n三格蓄满可施展绝招\n空格暂停 · 1/2/4 调速 · Esc 关闭"
	_hint_label.add_theme_color_override("font_color", TEXT_DIM)
	_hint_label.add_theme_font_size_override("font_size", 11)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fighters_box.add_child(_hint_label)

	# 右侧信息：属性/技能/状态 + 日志
	var right := PanelContainer.new()
	right.name = "BattleRightPanel"
	right.add_theme_stylebox_override("panel", _style(PANEL_BG, PANEL_BORDER))
	right.anchor_left = 1.0
	right.anchor_right = 1.0
	right.anchor_top = 0.0
	right.anchor_bottom = 1.0
	right.offset_left = -311
	right.offset_top = 96
	right.offset_right = -12
	right.offset_bottom = -16
	add_child(right)
	wide.toggled.connect(func(expanded:bool):
		left.visible = not expanded
		right.visible = not expanded
		_view.offset_left = 8. if expanded else 230.
		_view.offset_right = -8. if expanded else -315.
		wide.text = "详情" if expanded else "全景"
		wide.tooltip_text = "展开人物与战报" if expanded else "收起两侧面板，放大战场")
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 6)
	right.add_child(rbox)
	var inspect_title := Label.new()
	inspect_title.text = "人物属性 / 技能 / 状态"
	inspect_title.add_theme_color_override("font_color", GOLD)
	inspect_title.add_theme_font_size_override("font_size", 14)
	rbox.add_child(inspect_title)
	var inspect_hdr := HBoxContainer.new()
	inspect_hdr.add_theme_constant_override("separation", 8)
	_inspect_portrait = PortraitView.new()
	_inspect_portrait.custom_minimum_size = Vector2(52, 61)
	_inspect_portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_inspect_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inspect_hdr.add_child(_inspect_portrait)
	_barrier_icon.custom_minimum_size = Vector2(52,61)
	_barrier_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_barrier_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_barrier_icon.texture = BuildingView.get_building_texture("divine_barrier")
	_barrier_icon.hide()
	inspect_hdr.add_child(_barrier_icon)
	_inspect_header_label = Label.new()
	_inspect_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_header_label.add_theme_font_size_override("font_size", 12)
	_inspect_header_label.add_theme_color_override("font_color", GOLD)
	_inspect_header_label.text = "点击左侧参战者查看详情"
	inspect_hdr.add_child(_inspect_header_label)
	rbox.add_child(inspect_hdr)
	_inspect_label = RichTextLabel.new()
	_inspect_label.name = "BattleInspectLabel"
	_inspect_label.bbcode_enabled = true
	_inspect_label.fit_content = false
	_inspect_label.custom_minimum_size = Vector2(0, 230)
	_inspect_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspect_label.add_theme_font_size_override("normal_font_size", 12)
	_inspect_label.add_theme_color_override("default_color", TEXT_MAIN)
	_inspect_label.text = "点击左侧参战者查看详细属性、技能与状态。"
	rbox.add_child(_inspect_label)
	var log_title := Label.new()
	log_title.text = "战斗日志"
	log_title.add_theme_color_override("font_color", GOLD)
	log_title.add_theme_font_size_override("font_size", 14)
	rbox.add_child(log_title)
	_log_label = RichTextLabel.new()
	_log_label.name = "BattleLogLabel"
	_log_label.bbcode_enabled = true
	_log_label.scroll_following = true
	_log_label.custom_minimum_size = Vector2(0, 180)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_label.add_theme_font_size_override("normal_font_size", 11)
	_log_label.add_theme_color_override("default_color", Color(0.82, 0.88, 0.95))
	rbox.add_child(_log_label)

	# 结果面板
	_result_panel = PanelContainer.new()
	_result_panel.name = "BattleResultPanel"
	_result_panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.09, 0.14, 0.98), Color(0.65, 0.55, 0.32, 0.9), 10))
	_result_panel.anchor_left = 0.5
	_result_panel.anchor_right = 0.5
	_result_panel.anchor_top = 0.5
	_result_panel.anchor_bottom = 0.5
	_result_panel.offset_left = -350
	_result_panel.offset_right = 350
	_result_panel.offset_top = -300
	_result_panel.offset_bottom = 285
	_result_panel.visible = false
	add_child(_result_panel)
	var rcol := VBoxContainer.new()
	rcol.add_theme_constant_override("separation", 6)
	_result_panel.add_child(rcol)
	_result_title = Label.new()
	_result_title.name = "BattleResultTitle"
	_result_title.text = "战斗结果"
	_result_title.add_theme_color_override("font_color", GOLD)
	_result_title.add_theme_font_size_override("font_size", 20)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rcol.add_child(_result_title)
	_result_summary = Label.new()
	_result_summary.name = "BattleResultSummary"
	_result_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_summary.add_theme_color_override("font_color", TEXT_MAIN)
	_result_summary.add_theme_font_size_override("font_size", 13)
	rcol.add_child(_result_summary)
	_result_details = RichTextLabel.new()
	_result_details.name = "BattleResultDetails"
	_result_details.bbcode_enabled = true
	_result_details.scroll_active = true
	_result_details.custom_minimum_size = Vector2(0, 160)
	_result_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_details.add_theme_font_size_override("normal_font_size", 12)
	rcol.add_child(_result_details)
	_result_narrative = RichTextLabel.new()
	_result_narrative.name = "BattleResultNarrative"
	_result_narrative.bbcode_enabled = true
	_result_narrative.scroll_active = true
	_result_narrative.custom_minimum_size = Vector2(0, 62)
	_result_narrative.add_theme_font_size_override("normal_font_size", 12)
	_result_narrative.add_theme_color_override("default_color", Color(0.82, 0.90, 0.82))
	rcol.add_child(_result_narrative)
	var rbtns := HBoxContainer.new()
	rbtns.alignment = BoxContainer.ALIGNMENT_CENTER
	rbtns.add_theme_constant_override("separation", 10)
	rcol.add_child(rbtns)
	_replay_btn = _make_button("回放（只读）", 120)
	_replay_btn.name = "BattleReplayButton"
	_replay_btn.pressed.connect(_on_replay_pressed)
	rbtns.add_child(_replay_btn)
	_result_close_btn = _make_button("关闭", 90)
	_result_close_btn.name = "BattleResultCloseButton"
	_result_close_btn.pressed.connect(close_panel)
	rbtns.add_child(_result_close_btn)
	UIMotion.bind_buttons(self)

# ---------------------------------------------------------------------------
# 对外接口
# ---------------------------------------------------------------------------

func is_open() -> bool:
	return visible

func get_view_mode() -> String:
	return _mode

func get_current_battle_id() -> String:
	return _battle_id

func open_live_battle(world_id: String, battle_id: String) -> bool:
	var w: WorldInstance = _find_world(world_id)
	if w == null or _combat_manager == null:
		return false
	var sim: CombatSimulation = _combat_manager.get_active_simulation(w, battle_id)
	if sim == null:
		return show_result_for(world_id, battle_id)
	_world = w
	_world_id = world_id
	_battle_id = battle_id
	_sim = sim
	_replay_sim = null
	_record = {}
	_settled_summary = {}
	_result_shown = false
	_is_invasion = false
	_invasion_campaign_id = ""
	_invasion_result = {}
	_mode = "live"
	_paused = false
	_speed = 1
	_accum = 0.0
	_view_accum = 0.0
	_log_accum = 0.0
	_selected_id = ""
	_host_id = _get_player_host_id(w)
	_top_title.text = "宿主交锋"
	_top_mode.text = "实时观战"
	_result_panel.visible = false
	_skip_btn.disabled = false
	_skip_btn.text = "跳过"
	_auto_defer_check.disabled = false
	visible = true
	_view.view_mode = "live"
	var snap: Dictionary = sim.get_snapshot_for_view()
	var arena = snap.get("arena", {})
	_camera.configure(arena if typeof(arena) == TYPE_DICTIONARY else {})
	_camera.set_follow("", "auto")
	_last_snapshot = snap
	_build_follow_options(snap)
	_rebuild_fighter_cards(snap)
	_update_speed_buttons()
	_select_first_combatant(snap)
	_pause_world_for_view()
	_refresh_view(snap, 0.0, true)
	return true

func open_invasion_battle(battle_id: String) -> bool:
	if _invasion_manager == null:
		return false
	var sim: CombatSimulation = _invasion_manager.get_active_simulation(battle_id)
	if sim == null:
		return _show_invasion_result_by_battle(battle_id)
	var meta: Dictionary = _invasion_manager.get_active_meta(battle_id)
	_world = null
	_world_id = "main"
	_battle_id = battle_id
	_sim = sim
	_replay_sim = null
	_record = {}
	_settled_summary = {}
	_result_shown = false
	_invasion_result = {}
	_is_invasion = true
	_invasion_campaign_id = str(meta.get("campaign_id", ""))
	_mode = "live"
	_paused = false
	_speed = 1
	_accum = 0.0
	_view_accum = 0.0
	_log_accum = 0.0
	_selected_id = ""
	_host_id = ""
	_result_panel.visible = false
	_skip_btn.disabled = false
	_skip_btn.text = "跳过"
	_auto_defer_check.disabled = true
	_top_title.text = "神域防守 · %s" % _campaign_display_name(_invasion_campaign_id)
	_top_mode.text = "神域防守观战 · 玩家不可操作"
	visible = true
	_view.view_mode = "live"
	var snap: Dictionary = sim.get_snapshot_for_view()
	var arena = snap.get("arena", {})
	_camera.configure(arena if typeof(arena) == TYPE_DICTIONARY else {})
	_camera.set_follow("", "auto")
	_last_snapshot = snap
	_build_follow_options(snap)
	_rebuild_fighter_cards(snap)
	_update_speed_buttons()
	_select_first_combatant(snap)
	_pause_world_for_view()
	_refresh_view(snap, 0.0, true)
	return true

func _show_invasion_result_by_battle(battle_id: String) -> bool:
	if _invasion_manager == null:
		return false
	var rec: Dictionary = _invasion_manager.get_battle_record(battle_id)
	if rec.is_empty():
		return false
	var camp: Dictionary = {}
	for c in _invasion_manager.get_all_campaigns():
		if str(c.get("last_battle_id", "")) == battle_id:
			camp = c
			break
	_invasion_result = camp.get("last_result", {}) if typeof(camp.get("last_result", {})) == TYPE_DICTIONARY else {}
	_record = rec
	_world = null
	_world_id = "main"
	_battle_id = battle_id
	_sim = null
	_replay_sim = null
	_is_invasion = true
	_invasion_campaign_id = str(camp.get("id", ""))
	_mode = "result"
	visible = true
	_view.view_mode = "result"
	_show_result(rec, str(rec.get("final_result", {}).get("outcome", "")), true)
	_append_invasion_result_text()
	return true

func _on_defense_started(battle_id: String, _campaign_id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if visible and _mode == "live" and _is_invasion:
		return
	if battle_id != "":
		open_invasion_battle(battle_id)

func _append_invasion_result_text() -> void:
	if _invasion_result.is_empty():
		return
	var outcome_txt: String = "防守胜利" if str(_invasion_result.get("outcome", "")) == "victory" else "防守失败"
	var reason: String = str(_invasion_result.get("failure_reason", ""))
	var analysis: Dictionary = _invasion_result.get("analysis", {}) if typeof(_invasion_result.get("analysis", {})) == TYPE_DICTIONARY else {}
	var extra: String = "\n\n[color=#9fd8ff]神域防守结算：%s%s[/color]" % [outcome_txt, ("（" + _failure_reason_label(reason) + "）") if reason != "" else ""]
	extra += "\n结界耐久：%d/%d ｜ 波次：%d/%d" % [int(analysis.get("barrier_hp", 0)), int(analysis.get("barrier_max_hp", 0)), int(analysis.get("waves_spawned", 0)), int(analysis.get("waves_total", 0))]
	for ar in analysis.get("ascended", []):
		if typeof(ar) == TYPE_DICTIONARY:
			extra += "\n· %s：生命 %d/%d，伤情 %s%s" % [str(ar.get("name", "")), int(ar.get("hp", 0)), int(ar.get("max_hp", 0)), _injury_display(str(ar.get("injury_state", "healthy"))), "（护命触发，剩余 %d 次）" % int(ar.get("life_guard_charges_left", 0)) if bool(ar.get("life_guard_triggered", false)) else ""]
	if _result_details != null:
		_result_details.text = _result_details.text + extra
	elif _result_narrative != null:
		_result_narrative.text = _result_narrative.text + extra

func _campaign_display_name(campaign_id: String) -> String:
	if _invasion_manager != null and _invasion_manager.has_method("get_config_campaign"):
		var cfg: Dictionary = _invasion_manager.get_config_campaign(campaign_id)
		if not cfg.is_empty():
			return str(cfg.get("name", "神域之战"))
	return "神域之战"

func _failure_reason_label(reason: String) -> String:
	return {
		"barrier_broken": "结界被击破",
		"timeout": "超时未能守住",
		"all_defenders_down": "守卫者全部倒下",
		"waves_not_cleared": "魔潮未被清除",
	}.get(reason, reason)

func _injury_display(state: String) -> String:
	return {"healthy": "健康", "injured": "受伤", "recovering": "恢复中"}.get(state, state)

func show_result_for(world_id: String, battle_id: String) -> bool:
	var w: WorldInstance = _find_world(world_id)
	if w == null or _combat_manager == null:
		return false
	var rec: Dictionary = _combat_manager.get_replay(w, battle_id)
	if rec.is_empty():
		var hist = w.battle_history
		for raw in hist:
			if typeof(raw) == TYPE_DICTIONARY and str(raw.get("battle_id", "")) == battle_id:
				rec = raw.duplicate(true)
				break
	if rec.is_empty():
		return false
	_record = rec
	_world = w
	_world_id = world_id
	_battle_id = battle_id
	_sim = null
	_replay_sim = null
	_settled_summary = {"record": rec, "result": rec.get("final_result", {}), "already_settled": true}
	_mode = "result"
	visible = true
	_view.view_mode = "result"
	_show_result(rec, str(rec.get("final_result", {}).get("outcome", "")), true)
	return true

const Stage = preload("res://ui/encounter_stage.gd")
const Dramas = preload("res://scripts/world/encounter_scenes.gd")
var writer:=preload("res://scripts/ui/local_scene_writer.gd").new()
var _stage:Control
var _story_tip:Button

func _clear_stage() -> void:
	if is_instance_valid(_stage):
		_stage.hide()
		_stage.queue_free()
	_stage=null

func _hide_tip() -> void:
	if is_instance_valid(_story_tip):
		_story_tip.hide()
		_story_tip.queue_free()
	_story_tip=null

func _tip_for(w:WorldInstance,info:Dictionary) -> void:
	var hero := w.focus_host()
	var scene:Dictionary=info.source.scene
	if hero==null or scene.cast[0]!=hero.character_id or w.world_time>int(scene.day)+2:
		return
	if w.world_flags.get("last_invitation_day",-1)>w.world_time:
		return
	_hide_tip()
	_story_tip=Button.new()
	_story_tip.name="EncounterTip"
	_story_tip.theme=theme
	_story_tip.text="  %s  ·  %s  邀战  %s     查看剧情  ›  " % [scene.title,scene.names[1],hero.name]
	_story_tip.add_theme_stylebox_override("normal",PixelTheme.card_box(12,true))
	_story_tip.add_theme_color_override("font_color",PixelTheme.GOLD)
	get_parent().add_child(_story_tip)
	_story_tip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_story_tip.offset_left=-216
	_story_tip.offset_right=216
	_story_tip.offset_top=-113
	_story_tip.offset_bottom=-69
	var bid:=str(info.battle_id)
	_story_tip.pressed.connect(func():
		_hide_tip()
		if not visible and _find_world(w.world_id)==w:
			open_replay(w.world_id,bid))
	UIMotion.bind_button(_story_tip)
	UIMotion.pop_in(_story_tip, 0.0, 0.94, 0.16)
	var tw:=_story_tip.create_tween()
	tw.tween_interval(6)
	tw.tween_property(_story_tip,"modulate:a",0.,0.45)
	tw.tween_callback(_hide_tip)

func _start_stage(w:WorldInstance,scene:Dictionary,can_watch:bool) -> void:
	_clear_stage()
	_hide_tip()
	_stage=Stage.new()
	add_child(_stage)
	_stage.setup(w,scene,can_watch)
	_stage.finished.connect(_end_stage,CONNECT_ONE_SHOT)

func _end_stage(watch:bool) -> void:
	_clear_stage()
	if not watch:
		close_panel()

func open_story(w:WorldInstance,scene:Dictionary) -> void:
	_pause_world_for_view()
	_mode="result"
	_world=w
	visible=true
	_result_panel.hide()
	_start_stage(w,scene,false)

func open_replay(world_id: String, battle_id: String) -> bool:
	var w: WorldInstance = _find_world(world_id)
	if w == null or _combat_manager == null:
		return false
	var rec: Dictionary = _combat_manager.get_replay(w, battle_id)
	if rec.is_empty():
		return false
	var scene:Dictionary=rec.get("source",{}).get("scene",{})
	if not scene.is_empty() and rec.get("record_type","full")!="full":
		scene=scene.duplicate(true)
		scene.lines.append(Dramas.ending(scene,rec.get("final_result",{})))
		open_story(w,scene)
		return true
	var ok:=_play_record(w,rec)
	if ok and not scene.is_empty():
		_start_stage(w,scene,true)
	return ok

func practice(w: WorldInstance, hero: CharacterInstance, school: String) -> bool:
	if hero == null or not hero.alive or not school in CharacterInstance.COMBAT_SCHOOLS:
		return false
	var training := CombatSimulation.new()
	var rival := CombatantState.from_character(hero,w,1,{}).to_dict()
	rival.merge({"position":{"x":748.0,"y":270.0},"character_id":"mirror","name":{"sword":"青霜剑客","mage":"赤霞术士","poison":"碧萝药师","body":"铁衣武者"}[school],
		"school":school, "team_id":1,"_custom":true,"equipped_skills":SkillDefinition.get_school_skill_ids(school),
		"combat_preferences":{},"system_affixes":[], "system_type_id":"","current_hp":rival.max_hp,"current_mp":rival.max_mp},true)
	training.setup(w,[{"character_id":hero.character_id,"team_id":0},rival],{
		"source":{"type":"practice"},"battle_id":"practice","seed":absi(hash("%s/%s/%s" % [w.seed,hero.character_id,school]))})
	for fighter in training.combatants:
		fighter.current_hp = fighter.max_hp
		for entry in training.initial_state.combatants:
			if entry.character_id == fighter.character_id:
				entry.current_hp = fighter.max_hp
	training.run_to_end()
	return _play_record(w,BattleRecorder.build_record(training))

func _play_record(w: WorldInstance, rec: Dictionary) -> bool:
	_pause_world_for_view()
	_is_invasion = false
	_settled_summary = {}
	_record = rec
	_world = w
	_world_id = w.world_id if w != null else "main"
	_battle_id = str(rec.get("battle_id",""))
	_sim = null
	_result_shown = false
	_result_panel.visible = false
	visible = true
	_top_title.text = "镜中切磋" if _battle_id == "practice" else ("演武场切磋" if w == null else "宿主交锋")
	if str(rec.get("record_type", "full")) != "full":
		_replay_sim = null
		_mode = "result"
		_view.view_mode = "result"
		_show_result(rec, "brief", true)
		_result_details.text = "[color=#a9b8cc]该记录已压缩为简要战报，无完整回放数据：[/color]\n" + w.display_text(str(rec.get("summary", "")))
		_replay_btn.disabled = true
		return true
	var init_state = rec.get("initial_state", {})
	if typeof(init_state) != TYPE_DICTIONARY or (init_state as Dictionary).is_empty():
		_mode = "result"
		_view.view_mode = "result"
		_show_result(rec, "noreplay", true)
		_result_details.text = "[color=#a9b8cc]记录缺少开局状态，无法逐帧回放。[/color]\n" + "可在战报中查看交锋结果。"
		_replay_btn.disabled = true
		return true
	_mode = "replay"
	_replay_sim = CombatSimulation.from_state(init_state)
	_replay_sim.state = "running"
	_replay_sim.result = {}
	_replay_sim.settled = false
	_paused = false
	_speed = 1
	_accum = 0.0
	_view_accum = 0.0
	_log_accum = 0.0
	_selected_id = ""
	_host_id = _get_player_host_id(w)
	_skip_btn.disabled = false
	_skip_btn.text = "跳过"
	_auto_defer_check.disabled = true
	_view.view_mode = "replay"
	var snap: Dictionary = _replay_sim.get_snapshot_for_view()
	var arena = snap.get("arena", {})
	_camera.configure(arena if typeof(arena) == TYPE_DICTIONARY else {})
	_camera.set_follow("", "auto")
	_last_snapshot = snap
	_build_follow_options(snap)
	_rebuild_fighter_cards(snap)
	_update_speed_buttons()
	_select_first_combatant(snap)
	_top_mode.text = "演练 · 不消耗资源" if _battle_id == "practice" else "战斗回放"
	_refresh_view(snap, 0.0, true)
	return true

func close_panel() -> void:
	_clear_stage()
	visible = false
	_restore_world_pause()
	_mode = "live"
	_is_invasion = false
	_invasion_campaign_id = ""
	_invasion_result = {}
	_sim = null
	_replay_sim = null
	_record = {}
	_settled_summary = {}
	_result_shown = false
	_result_panel.visible = false
	_view.set_snapshot({}, "live")
	if _main != null:
		var panels = _main.get_node_or_null("UI/MainUI/WorldPanels")
		if panels != null and panels.has_method("refresh_all"):
			panels.refresh_all()

func get_result_panel_visible() -> bool:
	return _result_panel != null and _result_panel.visible

# ---------------------------------------------------------------------------
# 信号
# ---------------------------------------------------------------------------

var _invitation: ConfirmationDialog

func _consider_invitation(info: Dictionary) -> void:
	if visible or is_instance_valid(_invitation) or info.get("source",{}).get("type","") in ["demo","training","test"]:
		return
	var w := _find_world(info.world_id)
	if w!=null and info.get("source",{}).has("scene"):
		_tip_for(w,info)
		return
	if info.get("source",{}).get("type","")=="spar":
		return
	if w == null or w.world_time - int(w.world_flags.get("last_invitation_day",-30)) < 8:
		return
	var hero := w.focus_host()
	if hero == null:
		return
	var team := -1
	for p in info.participants:
		if p.character_id == hero.character_id:
			team = p.team_id
	if team == -1:
		return
	var dangerous := hero.health <= 40 or not hero.alive
	var opponents := []
	for p in info.participants:
		if p.team_id == team:
			continue
		var foe := w.get_character(p.character_id)
		if foe != null:
			opponents.append(foe.name + "（" + str(foe.realm - hero.realm) + " 阶境界差）")
			dangerous = dangerous or foe.is_competitor or foe.realm > hero.realm or foe.demon_fallen
	var meta := {"kind":"battle_invite", "battle":info.battle_id, "world_id":w.world_id, "seed":w.seed, "host":hero.character_id, "day":w.world_time, "important":dangerous}
	var ai := _main.get_node("AIServiceClient")
	if ai.can_use_ai_in_world(w) and ai.get_config().provider == "openai_direct":
		var ask := {"decision_id":info.battle_id,"legal_actions":[{"action_id":"watch","label":"值得观看"},{"action_id":"skip","label":"略过"}],"问题":"判断宿主这场战斗是否值得邀请玩家观看。生死关头、宿敌重逢、越境挑战或关键转折选 watch，普通切磋选 skip。","人物":ai.character_context(w,hero),"对手":opponents,"重要交锋":dangerous,"战斗时长":info.result.get("duration",0)}
		if ai._enqueue("/decision",ask,meta).get("queued",false):
			return
	_invitation_failed("","",meta)

func _invitation_failed(_id: String, _why: String, meta: Dictionary) -> void:
	if meta.get("kind") == "battle_invite" and meta.important:
		_offer_replay(meta)

func _invitation_answer(_id: String, response: Dictionary, meta: Dictionary) -> void:
	if meta.get("kind") != "battle_invite":
		return
	if response.get("fallback",false) or response.get("decision_id") != meta.battle or not response.get("action_id") in ["watch","skip"]:
		_invitation_failed("","",meta)
	elif response.action_id == "watch":
		_offer_replay(meta)

func _offer_replay(meta: Dictionary) -> void:
	var w := _find_world(meta.world_id)
	if visible or is_instance_valid(_invitation) or w == null or w.seed != meta.seed or w.world_time < meta.day or w.world_time > meta.day+8:
		return
	var session := _main.get_node_or_null("WorldSessionController") if _main != null else null
	if session != null and str(session.current_world_id) != w.world_id:
		return
	if w.focus_host() == null or w.focus_host().character_id != meta.host or _combat_manager.get_replay(w,meta.battle).get("record_type","full") != "full":
		return
	if w.world_time - int(w.world_flags.get("last_invitation_day",-60)) < 30:
		return
	w.world_flags.last_invitation_day = w.world_time
	_pause_world_for_view()
	_invitation = ConfirmationDialog.new()
	_invitation.title = "宿主交锋"
	_invitation.dialog_text = "%s · 第 %d 天\n%s 遭遇了一场关键战斗。要观看这场交锋吗？\n\n跳过不影响战果与奖励。" % [w.name,meta.day,w.focus_host().name]
	_invitation.ok_button_text = "观看战斗"
	_invitation.cancel_button_text = "跳过战斗"
	_invitation.confirmed.connect(_finish_invite.bind(meta,true))
	_invitation.canceled.connect(_finish_invite.bind(meta,false))
	_main.add_child(_invitation)
	_invitation.popup_centered(Vector2i(450,195))

func _finish_invite(meta: Dictionary, watch: bool) -> void:
	if not is_instance_valid(_invitation):
		return
	_invitation.queue_free()
	_invitation = null
	if not watch or not open_replay(meta.world_id,meta.battle):
		_restore_world_pause()

func _on_battle_started(info: Dictionary) -> void:
	if not bool(info.get("deferred", false)):
		if DisplayServer.get_name() != "headless":
			_consider_invitation.call_deferred(info)
		return
	if DisplayServer.get_name() == "headless":
		return
	var bid: String = str(info.get("battle_id", ""))
	var wid: String = str(info.get("world_id", ""))
	if bid != "" and wid != "":
		open_live_battle(wid, bid)

func _on_battle_finished(info: Dictionary) -> void:
	if not visible:
		return
	if str(info.get("battle_id", "")) == _battle_id and _mode == "live" and _sim != null and _sim.state == "finished":
		_finish_live_settlement()

func _on_game_loaded() -> void:
	_hide_tip()
	_finish_invite({},false)
	if not _combat_manager:
		return
	if visible:
		close_panel()
	if DisplayServer.get_name() == "headless":
		return
	# 读档后若存在进行中的神域防守，继续观战（不重置）
	if _invasion_manager != null and _invasion_manager.has_method("get_active_battle_ids"):
		for ib in _invasion_manager.get_active_battle_ids():
			if str(ib) != "" and open_invasion_battle(str(ib)):
				return
	# 读档后若存在进行中的战斗，自动继续观战（不重置）
	for pair in [["connected", true], ["candidate", false]]:
		var worlds: Array = []
		if _world_manager != null:
			worlds = _world_manager.get_connected_worlds() if bool(pair[1]) else _world_manager.get_candidate_worlds()
		for w in worlds:
			if w != null and typeof(w.active_battle) == TYPE_DICTIONARY and not w.active_battle.is_empty():
				var bid: String = str(w.active_battle.get("battle_id", ""))
				if bid != "" and open_live_battle(w.world_id, bid):
					return

# ---------------------------------------------------------------------------
# 每帧推进（固定步长；与后台自动结算完全一致）
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if is_instance_valid(_stage) or not visible:
		return
	var sim: CombatSimulation = _sim if _mode == "live" else _replay_sim
	if _mode == "result" or sim == null:
		return
	if _mode == "replay" and sim.state == "finished" and _result_shown:
		# 仍允许镜头平滑
		_view_accum += delta
		if _view_accum >= 0.033:
			_view_accum = 0.0
			_refresh_view(sim.get_snapshot_for_view(), delta, false)
		return
	if sim.state == "running" and not _paused:
		_accum += delta * float(_speed)
		var steps_to_run: int = 0
		while _accum >= sim.timestep and steps_to_run < 120:
			_accum -= sim.timestep
			steps_to_run += 1
		for i in range(steps_to_run):
			if sim.state != "running":
				break
			sim.step()
		if _mode == "live" and not _is_invasion and _world != null:
			_world.active_battle = sim.serialize_state()
	_view_accum += delta
	if _view_accum >= 0.033 or sim.state == "finished":
		var dt_view: float = _view_accum
		_view_accum = 0.0
		_refresh_view(sim.get_snapshot_for_view(), dt_view, false)
	if _mode == "live" and sim.state == "finished":
		_finish_live_settlement()
	elif _mode == "replay" and sim.state == "finished" and not _result_shown:
		_paused = true
		_result_shown = true
		_update_speed_buttons()
		_show_result(_record, "replay_end", true)

func _refresh_view(snap: Dictionary, delta: float, force_log: bool) -> void:
	_last_snapshot = snap
	_camera.update_follow(snap, delta, _host_id)
	_view.encounter = _record.get("source",{}).get("scene",{})
	_view.set_snapshot(snap, _view.view_mode)
	var sim_t: float = float(snap.get("time", 0.0))
	_top_time.text = "%.2fs · %d×%s" % [sim_t, _speed, " · 已暂停" if _paused else ""]
	_log_accum += delta
	if force_log or _log_accum >= 0.15:
		_log_accum = 0.0
		_update_log(snap)
		_update_inspect()
		_update_fighter_values(snap)

func _finish_live_settlement() -> void:
	if _is_invasion:
		_finish_invasion_settlement()
		return
	if _result_shown or _sim == null or _world == null or _combat_manager == null:
		return
	_result_shown = true
	_paused = true
	_update_speed_buttons()
	_skip_btn.disabled = true
	# 若战斗已被其他入口（例如后台快进/同一帧内的跳过）正式结算，只读取已存记录，绝不重复结算
	if _sim.settled or _world.settled_battle_ids.has("settle_" + _battle_id) or _world.settled_battle_ids.has(_battle_id):
		var existing: Dictionary = _combat_manager.get_replay(_world, _battle_id)
		var last_summary: Dictionary = _combat_manager.get_last_result(_battle_id)
		_record = existing
		_settled_summary = last_summary if not last_summary.is_empty() else {"record": existing, "already_settled": true}
		_world.active_battle = {}
		_show_result(_record, str(_sim.result.get("outcome", "")), true)
		return
	var record: Dictionary = BattleRecorder.build_record(_sim, "")
	var summary: Dictionary = _combat_manager.settle_battle(_world, _sim, record)
	_settled_summary = summary
	_world.active_battle = {}
	_record = summary.get("record", record)
	_show_result(_record, str(_sim.result.get("outcome", "")), false)

func _finish_invasion_settlement() -> void:
	if _result_shown or _sim == null or _invasion_manager == null:
		return
	_result_shown = true
	_paused = true
	_update_speed_buttons()
	_skip_btn.disabled = true
	var settled_res: Dictionary = _invasion_manager.settle_active_battle(_battle_id)
	var record: Dictionary = _invasion_manager.get_battle_record(_battle_id)
	if record.is_empty():
		record = BattleRecorder.build_record(_sim, str(settled_res.get("settlement_id", "")))
	_invasion_result = settled_res.get("result", {}) if typeof(settled_res.get("result", {})) == TYPE_DICTIONARY else {}
	_settled_summary = settled_res
	_record = record
	_show_result(_record, str(_sim.result.get("outcome", "")), false)
	_append_invasion_result_text()

func _show_result(rec: Dictionary, outcome: String, already_settled: bool) -> void:
	UIMotion.pop_in(_result_panel, 0.0, 0.94, 0.18)
	_result_shown = true
	_skip_btn.disabled = true
	_speed = 0
	_update_speed_buttons()
	var fr: Dictionary = rec.get("final_result", {}) if typeof(rec.get("final_result", {})) == TYPE_DICTIONARY else {}
	var winner_id: String = str(fr.get("winner_id", ""))
	var loser_id: String = str(fr.get("loser_id", ""))
	var name_by_id: Dictionary = {}
	for c in rec.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY:
			name_by_id[str(c.get("character_id", ""))] = str(c.get("name", "修士"))
	var safe := str(rec.get("source",{}).get("type","")) in ["practice","spar","npc_feud","arena_simulation"]
	var title: String = "神域防守结果" if _is_invasion else ("切磋结果" if safe else "战斗结果")
	var outcome_txt: String = "双方战平"
	match str(fr.get("outcome", outcome)):
		"victory", "retreat":
			outcome_txt = "%s 获胜" % str(name_by_id.get(winner_id, "胜方"))
			if str(fr.get("outcome", "")) == "retreat":
				outcome_txt += "（对手脱离战斗）"
		"draw":
			outcome_txt = "双方同时倒下，战平"
		"timeout":
			outcome_txt = "超时判定：%s 占优" % str(name_by_id.get(winner_id, "无人")) if winner_id != "" else "超时未分胜负"
		"replay_end":
			if winner_id != "":
				outcome_txt = "%s 获胜" % str(name_by_id.get(winner_id, "胜方"))
			elif bool(fr.get("draw", false)):
				outcome_txt = "双方战平"
			else:
				outcome_txt = "超时未分胜负"
		_:
			outcome_txt = str(rec.get("summary", outcome_txt))
	_result_title.text = "%s · %s" % [title, outcome_txt]
	var dur: float = float(fr.get("duration", 0.0))
	_result_summary.text = "用时 %.2f 秒  ·  %s" % [dur,"演练不计入战绩" if _battle_id == "practice" else "战斗已结束"]
	var lines: Array = []
	lines.append("[color=#f0d27a]最终生命[/color]")
	for cid in fr.get("final_hp", {}):
		var fh: Dictionary = fr["final_hp"][cid]
		var tag: String = "存活"
		if not bool(fh.get("alive", true)):
			tag = "落败" if safe else "阵亡"
		elif bool(fh.get("escaped", false)):
			tag = "脱离战斗"
		lines.append("  %s：%d / %d（%s）" % [str(name_by_id.get(cid, "修士")), int(fh.get("hp", 0)), int(fh.get("max_hp", 1)), tag])
	var deaths: Array = fr.get("dead", [])
	var escaped: Array = fr.get("escaped", [])
	if not deaths.is_empty():
		var dn: Array = []
		for d in deaths:
			dn.append(str(name_by_id.get(str(d), "修士")))
		lines.append("[color=#ff8a80]%s：%s[/color]" % ["落败" if safe else "阵亡","、".join(dn)])
	if not escaped.is_empty():
		var en: Array = []
		for e in escaped:
			en.append(str(name_by_id.get(str(e), "修士")))
		lines.append("[color=#9fd8ff]脱离战斗：%s[/color]" % "、".join(en))
	if str(rec.get("settlement_id", "")) != "" and rec.get("source",{}).get("type","") != "arena_simulation":
		lines.append("[color=#8fa6c0]本场战斗结果已正式结算并写入世界，不会重复发放奖励。[/color]")
	# 战后真实结算内容（读 world 事件与人物状态）
	var event_id: String = str(rec.get("battle_event_id", ""))
	if _world != null and event_id != "":
		for ev in _world.event_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_id", "")) == event_id:
				var sc: Dictionary = ev.get("state_changes", {}) if typeof(ev.get("state_changes", {})) == TYPE_DICTIONARY else {}
				var loot = sc.get("loot", {})
				if typeof(loot) == TYPE_DICTIONARY and not (loot.get("items", {}) as Dictionary).is_empty():
					lines.append("[color=#f0d27a]战利品[/color]")
					for iid in loot.get("items", {}):
						var nm: String = _item_display_name(iid)
						for ci in _world.characters:
							if ci.inventory.has(iid) and ci.character_id == winner_id:
								nm = _item_display_name(iid)
						lines.append("  %s ×%d → %s" % [nm, int(loot["items"][iid]), str(name_by_id.get(winner_id, "胜方"))])
				var sres = sc.get("system_quest_results", [])
				if typeof(sres) == TYPE_ARRAY and not sres.is_empty():
					lines.append("[color=#f0d27a]系统任务[/color] 已按真实战斗结果推进 %d 人" % sres.size())
				var prot = sc.get("protection_reservations", [])
				if typeof(prot) == TYPE_ARRAY and not prot.is_empty():
					lines.append("[color=#9fd8ff]护命词条[/color] 战前已预留：%d 人" % prot.size())
				break
	if _record.get("record_type", "full") == "full":
		lines.append("[color=#f0d27a]招式与伤害[/color]")
		for cid in name_by_id:
			var skill_counts := {}
			var total := 0
			for action in rec.get("actions",[]):
				if action.get("actor_id","") == cid and action.get("type","") in ["cast_execute","basic_attack"]:
					var title_skill := _skill_display(action.skill_id)
					skill_counts[title_skill] = int(skill_counts.get(title_skill,0))+1
			for ev in rec.get("damage_events",[]):
				if ev.get("attacker_id","") == cid:
					total += int(ev.get("final_damage",0))
			if not skill_counts.is_empty():
				var parts := []
				for skill in skill_counts:
					parts.append("%s × %d" % [skill,skill_counts[skill]])
				lines.append("  %s · 造成 %d 点伤害\n  %s" % [name_by_id[cid],total,"  /  ".join(parts)])
		var lg: Array = _record.get("battle_log", [])
		for entry in lg:
			if typeof(entry) == TYPE_DICTIONARY and str(entry.get("kind", "")) == "life_guard_triggered":
				lines.append("[color=#8fe8ff]护命触发[/color]：%s 在致命伤害中保留生命并脱离战斗" % str(name_by_id.get(str(entry.get("character_id", "")), entry.get("character_id", ""))))
	_result_details.text = "\n".join(lines) if not lines.is_empty() else "无额外结算信息。"
	# 战后叙事（模板或 AI 展示文本，不改变事实）
	var narrative: String = ""
	if _world != null and event_id != "":
		for ev2 in _world.event_history:
			if typeof(ev2) == TYPE_DICTIONARY and str(ev2.get("event_id", "")) == event_id:
				narrative = _world.story_text(ev2)
				break
	if narrative == "" and _settled_summary.has("record"):
		var r2: Dictionary = _settled_summary["record"]
		if typeof(r2.get("narrative", "")) == TYPE_STRING:
			narrative = str(r2.get("narrative", ""))
	if rec.get("source",{}).get("type","") == "arena_simulation":
		narrative = "本次演练已结束，未消耗生命、护命次数或道具。"
	elif _battle_id == "practice":
		narrative = "镜像消散，切磋结束。宿主的健康、物品和战绩均不受影响。"
	var tale:Dictionary=rec.get("source",{}).get("scene",{})
	if not tale.is_empty():
		var end:=Dramas.ending(tale,fr)
		narrative=("%s：“%s”" % [tale.names[end[0]],end[1]] if end[0]>=0 else str(end[1]))+"\n"+narrative
	_result_narrative.text = "[color=#f0d27a]战后纪事[/color]\n" + (narrative if narrative != "" else "战斗已正式载入世界史册。")
	var can_replay: bool = not _is_invasion and str(rec.get("record_type", "full")) == "full" and typeof(rec.get("initial_state", null)) == TYPE_DICTIONARY and not (rec.get("initial_state", {}) as Dictionary).is_empty()
	_replay_btn.disabled = not can_replay
	_replay_btn.visible = can_replay
	_result_close_btn.text = "关闭"

	var lg: Array = _record.get("battle_log", [])
	_name_by_id.clear()
	for c_raw in _record.get("combatants", []):
		if typeof(c_raw) == TYPE_DICTIONARY:
			_name_by_id[str(c_raw.get("character_id", ""))] = str(c_raw.get("name", c_raw.get("character_id", "")))
			_name_by_id[str(c_raw.get("name", ""))] = str(c_raw.get("name", ""))

func _item_display_name(iid: String) -> String:
	if _world != null:
		var claims = _world.competition_state.get("unique_claims", {})
		if typeof(claims) == TYPE_DICTIONARY and claims.has(iid):
			var c = claims[iid]
			if typeof(c) == TYPE_DICTIONARY and str(c.get("name", "")) != "":
				return str(c["name"])
	if _world_manager != null and _world != null:
		var template: WorldDefinition = _world_manager.get_world_definition(_world)
		if template != null and not template.get_resource_definition(iid).is_empty():
			return template.get_resource_name(iid)
	return "战利品"

# ---------------------------------------------------------------------------
# 控件回调
# ---------------------------------------------------------------------------

func _toggle_pause() -> void:
	if _mode == "result" or (_sim == null and _replay_sim == null):
		return
	_paused = not _paused
	_update_speed_buttons()
	if _last_snapshot.size() > 0:
		_top_time.text = "%.2fs · %d×%s" % [float(_last_snapshot.get("time", 0.0)), _speed, " · 已暂停" if _paused else ""]

func _set_speed(sp: int) -> void:
	if _mode == "result" or (_sim == null and _replay_sim == null):
		return
	_speed = sp
	_paused = false
	_update_speed_buttons()
	if _last_snapshot.size() > 0:
		_top_time.text = "%.2fs · %d×%s" % [float(_last_snapshot.get("time", 0.0)), _speed, ""]

func _update_speed_buttons() -> void:
	if _pause_btn != null:
		_pause_btn.text = "继续" if _paused else "暂停"
	for i in range(_speed_btns.size()):
		var b: Button = _speed_btns[i]
		b.disabled = _paused
		if i == 0:
			b.modulate = Color(1.0, 0.92, 0.62) if _speed == 1 and not _paused else Color.WHITE
		elif i == 1:
			b.modulate = Color(1.0, 0.92, 0.62) if _speed == 2 and not _paused else Color.WHITE
		else:
			b.modulate = Color(1.0, 0.92, 0.62) if _speed == 4 and not _paused else Color.WHITE

func _skip_battle() -> void:
	if _is_invasion and _mode == "live" and _sim != null:
		if _sim.state == "running":
			_sim.run_to_end()
		_view_accum = 1.0
		_refresh_view(_sim.get_snapshot_for_view(), 0.0, true)
		_finish_live_settlement()
		return
	if _mode == "live" and _sim != null and _world != null and _combat_manager != null:
		if _sim.state == "running":
			# 跳过：直接以同一固定步长模拟到结束，再走正式结算（结果与逐帧观看一致）
			_sim.run_to_end()
			_world.active_battle = _sim.serialize_state()
		_view_accum = 1.0
		_refresh_view(_sim.get_snapshot_for_view(), 0.0, true)
		_finish_live_settlement()
	elif _mode == "replay" and _replay_sim != null:
		_replay_sim.run_to_end()
		_refresh_view(_replay_sim.get_snapshot_for_view(), 0.0, true)
		if not _result_shown:
			_result_shown = true
			_paused = true
			_update_speed_buttons()
			_show_result(_record, "replay_end", true)

func _on_follow_selected(index: int) -> void:
	if _camera == null:
		return
	if index <= 0:
		_camera.set_follow("", "auto")
		return
	var ids: Array = []
	for c in _last_snapshot.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY:
			ids.append([str(c.get("character_id", "")), str(c.get("name", ""))])
	var idx: int = index - 1
	if idx >= 0 and idx < ids.size():
		_camera.set_follow(str(ids[idx][0]), "actor")

func _on_auto_defer_toggled(pressed: bool) -> void:
	if _combat_manager != null:
		_combat_manager.set("auto_defer_competition_battles", pressed)

func _on_replay_pressed() -> void:
	if _battle_id == "practice" or _record.get("source",{}).get("type","") == "arena_simulation":
		_play_record(_world,_record)
	elif _world_id != "" and _battle_id != "":
		open_replay(_world_id, _battle_id)

func _build_follow_options(snap: Dictionary) -> void:
	if _follow_opt == null:
		return
	_follow_opt.clear()
	_follow_opt.add_item("镜头：自动")
	for c in snap.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY:
			_follow_opt.add_item("跟随：%s" % str(c.get("name", "修士")))
	_follow_opt.select(0)

func _select_first_combatant(snap: Dictionary) -> void:
	var host_sel: String = ""
	var first_id: String = ""
	for c in snap.get("combatants", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		if first_id == "":
			first_id = str(c.get("character_id", ""))
		if _host_id != "" and str(c.get("character_id", "")) == _host_id:
			host_sel = _host_id
	_selected_id = host_sel if host_sel != "" else first_id
	_update_inspect()

func _rebuild_fighter_cards(snap: Dictionary) -> void:
	if _fighters_box == null:
		return
	for child in _fighters_box.get_children():
		if child.has_meta("fighter_card"):
			_fighters_box.remove_child(child)
			child.queue_free()
	for c in snap.get("combatants", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cid: String = str(c.get("character_id", ""))
		var frow := HBoxContainer.new()
		frow.set_meta("fighter_card", true)
		frow.add_theme_constant_override("separation", 6)
		if bool(c.get("is_barrier", false)):
			# 神域结界不是人物：用结界建筑贴图代替人物立绘
			var btex: Texture2D = BuildingView.get_building_texture("divine_barrier")
			if btex != null:
				var bicon := TextureRect.new()
				bicon.texture = btex
				bicon.custom_minimum_size = Vector2(48, 56)
				bicon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				bicon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				frow.add_child(bicon)
			else:
				var blab := Label.new()
				blab.text = "结界"
				blab.custom_minimum_size = Vector2(48, 56)
				blab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				blab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				frow.add_child(blab)
		else:
			frow.add_child(PortraitView.create_for_snapshot(c, _world, Vector2(48, 56)))
		var fcol := VBoxContainer.new()
		fcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fcol.add_theme_constant_override("separation", 2)
		var btn := Button.new()
		btn.name = "FighterCard_%s" % cid
		btn.text = "神域结界" if c.is_barrier else "%s · %s" % [str(c.get("name", cid)), _school_label(str(c.get("school", "")))]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 30)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_fighter_selected.bind(cid))
		UIMotion.bind_button(btn)
		fcol.add_child(btn)
		var l := Label.new()
		l.name = "FighterValue_%s" % cid
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.text = _fighter_brief(c)
		fcol.add_child(l)
		frow.add_child(fcol)
		_fighters_box.add_child(frow)

func _fighter_brief(c: Dictionary) -> String:
	var alive: bool = bool(c.get("alive", true))
	var escaped: bool = bool(c.get("escaped", false))
	var st: String = "在场"
	if not alive:
		st = "落败"
	elif escaped:
		st = "脱离战斗"
	var title := "%s · %s  %d / %d" % ["我方" if int(c.team_id)==0 else "敌方",st,int(c.current_hp),int(c.max_hp)]
	if _last_snapshot.get("combatants",[]).size() > 3 or c.is_barrier:
		return title
	var lines := [title,"灵力  %d / %d" % [int(c.current_mp),int(c.max_mp)],""]
	for id in c.equipped_skills:
		var skill := SkillDefinition.get_skill(id)
		var cd := float(c.skill_cooldowns.get(id,0))
		var label := "就绪" if cd<=0 else "%.1f 秒" % cd
		if skill.get("passive",false):
			label = "被动"
		elif id in CombatantState.FINISHERS and _last_snapshot.get("uses_momentum",false) and c.momentum < 3:
			label = "蓄势 %d/3" % c.momentum
		elif c.pending_cast.get("skill_id","") == id:
			label = "施展中"
		elif cd<=0 and int(c.current_mp)<int(skill.get("mp_cost",0)):
			label = "灵力不足"
		lines.append("%s  ·  %s" % [skill.get("name","秘术"),label])
	return "\n".join(lines)

func _update_fighter_values(snap: Dictionary) -> void:
	for c in snap.get("combatants", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cid: String = str(c.get("character_id", ""))
		var lbl = _fighters_box.find_child("FighterValue_%s" % cid, true, false)
		if lbl != null:
			lbl.text = _fighter_brief(c)

func _on_fighter_selected(cid: String) -> void:
	_selected_id = cid
	_update_inspect()

func _update_inspect() -> void:
	if _inspect_label == null:
		return
	var target: Dictionary = {}
	for c in _last_snapshot.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY and str(c.get("character_id", "")) == _selected_id:
			target = c
			break
	if target.is_empty():
		return
	_barrier_icon.visible = target.is_barrier
	_inspect_portrait.visible = not target.is_barrier
	if target.is_barrier:
		_inspect_header_label.text = "神域结界 · 防守目标\n耐久  %d / %d" % [target.current_hp,target.max_hp]
		_inspect_label.text = "守住结界，抵御来袭的天魔。\n\n选择左侧参战者查看其技能与状态。"
		return
	_inspect_portrait.set_snapshot(target, _world)
	var state_txt: String = "存活"
	if not bool(target.get("alive", true)):
		state_txt = "落败"
	elif bool(target.get("escaped", false)):
		state_txt = "脱离战斗"
	if _inspect_header_label != null:
		_inspect_header_label.text = "%s · %s\n%s · %s · %s\nHP %d/%d · MP %d/%d" % [
			str(target.get("name", "")), _school_label(str(target.get("school", ""))),
			"我方" if int(target.get("team_id", 0)) == 0 else "敌方", (_world.get_realm_name(int(target.get("realm", 0))) if _world != null else StarConfig.get_realm_name(int(target.get("realm", 0)))), state_txt,
			int(target.get("current_hp", 0)), int(target.get("max_hp", 1)),
			int(target.get("current_mp", 0)), int(target.get("max_mp", 1)),
		]
	var lines: Array = []
	# 名称/队伍/境界/HP·MP 已显示在上方立绘标题区，正文避免重复占用高度
	lines.append("护盾 %d · 状态：%s" % [int(target.get("shield", 0.0)), state_txt])
	lines.append("攻击 %.1f · 防御 %.1f · 移速 %.0f · 攻击距离 %.0f" % [float(target.get("attack", 0)), float(target.get("defense", 0)), float(target.get("move_speed", 0)), float(target.get("attack_range", 0))])
	lines.append("暴击 %.0f%%（×%.1f）· 闪避 %.0f%% · 命中 %.0f%%" % [float(target.get("critical_rate", 0)) * 100.0, float(target.get("critical_multiplier", 1.5)), float(target.get("dodge", 0)) * 100.0, float(target.get("accuracy", 0)) * 100.0])
	var stance := str({"Idle":"凝神","AcquireTarget":"锁定","Approach":"接近","KeepDistance":"游走","Attack":"进攻","CastSkill":"运功","Dodge":"闪身","Retreat":"撤离","Chase":"追击","Stunned":"眩晕","Dead":"落败","Escaped":"离场","Guard":"守御"}.get(target.get("ai_state",""),"凝神"))
	lines.append("[color=#9fd8ff]AI 状态 · %s[/color] · 对手 %s" % [stance, _actor_display(str(target.get("target_id","")))])
	lines.append("[color=#9fd8ff]护命[/color] %s" % ("待触发（已预留 1 次）" if bool(target.get("life_guard_active", false)) else ("本场已触发" if bool(target.get("life_guard_triggered", false)) else "无/未激活")))
	var prefs: Dictionary = target.get("combat_preferences", {}) if typeof(target.get("combat_preferences", {})) == TYPE_DICTIONARY else {}
	var status_parts: Array = []
	var status_names := {"shield":"护盾","poison": "毒", "slow": "缓速", "stun": "眩晕", "demon_qi": "魔气侵蚀", "demon_berserk": "魔化狂暴", "demon_possession": "天魔附体"}
	for raw in target.get("active_status_effects", []):
		if typeof(raw) == TYPE_DICTIONARY:
			var sid_s: String = str(raw.get("id", raw.get("status_id", "")))
			status_parts.append("%s×%d(%.1fs)" % [str(status_names.get(sid_s, SkillDefinition.get_status_config(sid_s).get("name","特殊状态"))), int(raw.get("stacks", 1)), float(raw.get("remaining", 0.0))])
	lines.append("[color=#9fd8ff]状态[/color] %s" % ("、".join(status_parts) if not status_parts.is_empty() else "无"))
	var corr_stage_i: int = int(prefs.get("corruption_stage", 0))
	var corr_skills_i: Array = target.get("corrupted_skills", []) if typeof(target.get("corrupted_skills", [])) == TYPE_ARRAY else []
	if corr_stage_i > 0 or not corr_skills_i.is_empty() or float(target.get("corruption_exposure", 0.0)) > 0.0:
		lines.append("[color=#d79cff]天魔侵蚀[/color] 阶段 %s · 战斗内魔气暴露 %.1f · 魔化技能：%s · 魔化狂暴已触发：%s · 天魔附体已使用：%s" % [
			CharacterCorruption.stage_name(corr_stage_i), float(target.get("corruption_exposure", 0.0)),
			"、".join(corr_skills_i.map(_skill_display)) if not corr_skills_i.is_empty() else "无",
			"是" if bool(target.get("demon_berserk_triggered", false)) else "否",
			"是" if bool(target.get("demon_possession_used", false)) else "否",
		])
	lines.append("[color=#f0d27a]技能[/color]")
	if _last_snapshot.get("uses_momentum",false):
		lines.append("  蓄势 %d / 3    ·    普通攻击回灵 5" % int(target.get("momentum",0)))
	var cds: Dictionary = target.get("skill_cooldowns", {}) if typeof(target.get("skill_cooldowns", {})) == TYPE_DICTIONARY else {}
	for sid_raw in target.get("equipped_skills", []):
		var sid: String = str(sid_raw)
		if sid == "basic_attack":
			continue
		var sk: Dictionary = SkillDefinition.get_skill(sid)
		if sk.is_empty():
			continue
		var cd: float = float(cds.get(sid, 0.0))
		var cd_txt: String = "就绪" if cd <= 0.0 else "冷却 %.1fs" % cd
		if sk.get("passive",false):
			cd_txt = "被动"
		elif sid in CombatantState.FINISHERS and _last_snapshot.get("uses_momentum",false) and int(target.get("momentum",0)) < 3:
			cd_txt = "蓄势中"
		elif cd <= 0 and int(target.current_mp) < int(sk.get("mp_cost",0)):
			cd_txt = "灵力不足"
		var grade: String = SkillDefinition.get_skill_grade(sid)
		var grade_color: String = SkillDefinition.get_grade_color(grade)
		lines.append("  · [color=%s]【%s】[b]%s[/b][/color]（耗灵 %d，%s）%s" % [grade_color, grade, str(sk.get("name", sid)), int(sk.get("mp_cost", 0)), cd_txt, str(sk.get("description", ""))])
	var sys_txt: String = str(target.get("system_type_id", ""))
	if sys_txt != "":
		var aff: Array = target.get("system_affixes", [])
		var aff_names: Array = []
		for raw_aff in aff:
			aff_names.append(_affix_label(str(raw_aff)))
		var sys_name: String = sys_txt
		var sm: Node = _main.get_node_or_null("SystemManager") if _main != null else null
		if sm != null and sm.has_method("get_system_name"):
			sys_name = str(sm.get_system_name(sys_txt))
		lines.append("[color=#9fd8ff]系统[/color] %s · 词条：%s" % [sys_name, "、".join(aff_names) if not aff_names.is_empty() else "无"])
	var eq: Dictionary = target.get("equipment_snapshot", {}) if typeof(target.get("equipment_snapshot", {})) == TYPE_DICTIONARY else {}
	if not eq.is_empty():
		var eq_names: Array = []
		for slot in eq:
			var item = eq[slot]
			if typeof(item) == TYPE_DICTIONARY:
				eq_names.append(str(item.get("name", slot)))
		lines.append("[color=#9fd8ff]装备[/color] %s" % "、".join(eq_names))
	_inspect_label.text = "\n".join(lines)

var _name_by_id: Dictionary = {}

func _update_log(snap: Dictionary) -> void:
	if _log_label == null:
		return
	_name_by_id.clear()
	for c in snap.get("combatants", []):
		if typeof(c) == TYPE_DICTIONARY:
			_name_by_id[str(c.get("character_id", ""))] = str(c.get("name", "修士"))
	var lg: Array = snap.get("battle_log", [])
	var start_i: int = maxi(0, lg.size() - 60)
	var lines: Array = []
	for i in range(start_i, lg.size()):
		var e = lg[i]
		if typeof(e) != TYPE_DICTIONARY:
			continue
		lines.append(_format_log_entry(e))
	_log_label.text = "\n".join(lines)

func _actor_display(id: String) -> String:
	if id == "":
		return "—"
	if _name_by_id.has(id):
		return str(_name_by_id[id])
	if id.find("inv_") == 0:
		return "魔物"
	return "某位修士"

func _skill_display(skill_id: String) -> String:
	if skill_id.begins_with("basic_attack"):
		return "普通攻击"
	var sk: Dictionary = SkillDefinition.get_skill(skill_id)
	var nm: String = str(sk.get("name", ""))
	return nm if nm != "" else "未知招式"

func _outcome_display(outcome: String) -> String:
	return {
		"victory": "我方胜利", "defeat": "我方败北", "draw": "平局",
		"timeout": "超时", "retreat": "对手脱离战斗",
	}.get(outcome, "结束")

func _status_display(status_id: String) -> String:
	return {
		"poison": "中毒", "slow": "缓速", "stun": "眩晕", "demon_qi": "魔气侵蚀",
		"demon_berserk": "魔化狂暴", "demon_possession": "天魔附体",
	}.get(status_id, "特殊状态")

func _format_log_entry(e: Dictionary) -> String:
	var t: float = float(e.get("time", 0.0))
	var kind: String = str(e.get("kind", ""))
	var txt: String = kind
	var color: String = "#c9d5e6"
	match kind:
		"battle_start":
			if typeof(e.get("source", {})) == TYPE_DICTIONARY and str(e.get("source", {}).get("type", "")) == "invasion_defense":
				txt = "神域防守开始（%d 人，%d 波）" % [int(e.get("combatants", 0)), int(e.get("waves", 0))]
			else:
				txt = "战斗开始（%d 人）" % int(e.get("combatants", 0))
		"battle_end":
			txt = "战斗结束：%s，用时 %.2fs" % [_actor_display(str(e.get("winner_id",""))) + "获胜" if e.get("winner_id","") != "" else "平局", float(e.get("duration", 0.0))]
			color = "#f0d27a"
		"cast_start":
			txt = "%s 开始施放 %s" % [_actor_display(str(e.get("actor_id", ""))), _skill_display(str(e.get("skill_id", "")))]
		"basic_attack":
			txt = "%s 普通攻击 %s" % [_actor_display(str(e.get("actor_id", ""))), _actor_display(str(e.get("target_id", "")))]
		"death", "defeated":
			txt = "%s 被 %s 击败（%s）" % [_actor_display(str(e.get("character_id", ""))), _actor_display(str(e.get("killer_id", ""))), _skill_display(str(e.get("skill_id", "")))]
			color = "#ff8a80"
		"life_guard_triggered":
			txt = "%s 护命触发，保留生命并脱离战斗！" % _actor_display(str(e.get("character_id", "")))
			color = "#8fe8ff"
		"projectile_hit":
			txt = "投射物命中 %s（%s）" % [_actor_display(str(e.get("target_id", ""))), _skill_display(str(e.get("skill_id", "")))]
		"zone_created":
			txt = "生成区域：%s" % _skill_display(str(e.get("skill_id", "")))
		"zone_hit":
			txt = "区域命中 %s（%s）" % [_actor_display(str(e.get("target_id", ""))), _skill_display(str(e.get("skill_id", "")))]
		"zone_expired":
			txt = "区域消散"
		"dodge_start":
			txt = "%s 察觉危险，开始闪避" % _actor_display(str(e.get("actor_id", "")))
		"retreat_start":
			txt = "%s 生命垂危，尝试脱离战斗" % _actor_display(str(e.get("actor_id", "")))
		"retreat_escaped":
			txt = "%s 成功脱离战斗" % _actor_display(str(e.get("actor_id", "")))
		"status_applied":
			txt = "%s 被施加 %s" % [_actor_display(str(e.get("target_id", ""))), _status_display(str(e.get("status_id", "")))]
		"corruption_phase_change":
			txt = "%s 触发【天魔附体】阶段变化，技能组异变！" % _actor_display(str(e.get("actor_id", "")))
			color = "#ff6ad5"
		"corruption_berserk":
			txt = "%s 生命过低触发【魔化狂暴】：攻击 ×%.2f，防御 ×%.2f，持续 %.1fs" % [_actor_display(str(e.get("actor_id", ""))), float(e.get("attack_multiplier", 1.0)), float(e.get("defense_multiplier", 1.0)), float(e.get("duration", 0.0))]
			color = "#ff6b78"
		"wave_spawned":
			txt = "第 %d 波魔潮抵达（%d 名敌人）" % [int(e.get("wave_index", 0)) + 1, int(e.get("count", 0))]
			color = "#ff9b5c"
		"wave_cleared":
			txt = "第 %d 波已清除" % [int(e.get("wave_index", 0)) + 1]
			color = "#8fe8ff"
		"equipment_trigger":
			txt = "%s 触发超品道具效果【%s】" % [_actor_display(str(e.get("actor_id", ""))), _trigger_display(str(e.get("trigger_type", "")))]
			color = "#ffd76a"
		"equipment_revive":
			txt = "%s 触发【回生莲】，以 %d 点生命重新站起！" % [_actor_display(str(e.get("character_id", ""))), int(e.get("hp_after", 0))]
			color = "#ffb7e6"
		_:
			txt = "战斗进行中"
	return "[color=#6f819b][%.2fs][/color] [color=%s]%s[/color]" % [t, color, txt]

func _trigger_display(trigger_type: String) -> String:
	return {
		"ally_shield": "镇岳护盾", "periodic_lightning": "九霄雷击", "poison_spread": "万毒蔓延",
		"revive_once": "回生莲", "barrier_reinforce": "星河加固", "corruption_resist": "长明照世",
	}.get(trigger_type, "超品道具效果")

func _school_label(school_id: String) -> String:
	return {"barrier": "结界", "corrupted": "天魔"}.get(school_id, SkillDefinition.get_school_name(school_id))

func _affix_label(affix_id: String) -> String:
	if _main != null:
		var sm: Node = _main.get_node_or_null("SystemManager")
		if sm != null and sm.has_method("get_affix_name"):
			return str(sm.get_affix_name(affix_id))
	return affix_id

# ---------------------------------------------------------------------------
# 世界暂停与镜头输入
# ---------------------------------------------------------------------------

func _pause_world_for_view() -> void:
	if DisplayServer.get_name() == "headless" or _tick_manager == null:
		return
	if not _paused_world:
		_world_was_paused = bool(_tick_manager.is_paused())
		_paused_world = true
	if not bool(_tick_manager.is_paused()):
		_tick_manager.set_paused(true)

func _restore_world_pause() -> void:
	if _paused_world and _tick_manager != null:
		# 只恢复“因打开观战界面而暂停”的世界；保持用户原本的暂停状态
		if not _world_was_paused:
			_tick_manager.set_paused(false)
	_paused_world = false

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_stage) or not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_toggle_pause()
				get_viewport().set_input_as_handled()
			KEY_1:
				_set_speed(1)
				get_viewport().set_input_as_handled()
			KEY_2:
				_set_speed(2)
				get_viewport().set_input_as_handled()
			KEY_4:
				_set_speed(4)
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				close_panel()
				get_viewport().set_input_as_handled()
			KEY_LEFT:
				_camera.pan(Vector2(-60, 0))
				get_viewport().set_input_as_handled()
			KEY_RIGHT:
				_camera.pan(Vector2(60, 0))
				get_viewport().set_input_as_handled()
			KEY_UP:
				_camera.pan(Vector2(0, -60))
				get_viewport().set_input_as_handled()
			KEY_DOWN:
				_camera.pan(Vector2(0, 60))
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_camera.zoom_by(1.1)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_camera.zoom_by(0.9)
			get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# 工具
# ---------------------------------------------------------------------------

func _find_world(world_id: String) -> WorldInstance:
	if _world_manager == null:
		return null
	if _world_manager.has_method("get_world"):
		return _world_manager.get_world(world_id)
	var w = _world_manager.get_connected_world(world_id)
	if w != null:
		return w
	var w2 = _world_manager.get_candidate_world()
	if w2 != null and w2.world_id == world_id:
		return w2
	return null

func _get_player_host_id(w: WorldInstance) -> String:
	if w == null:
		return ""
	for c in w.characters:
		if c is CharacterInstance and c.alive and c.system_id != "" and not c.is_competitor:
			return c.character_id
	return ""
