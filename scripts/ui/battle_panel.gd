class_name BattlePanel
extends Control
## 战斗观看界面：实时观战 / 加速 / 跳过 / 跟随 / 查看属性技能状态 / 日志 / 结果 / 只读回放。
## 设计原则：玩家只能观看与调整观看方式，不能手动释放技能或改变战斗结果。

const PANEL_BG := Color("0c202bf7")
const PANEL_BORDER := Color("8b7955")
const GOLD := Color(0.96, 0.82, 0.46, 1.0)
const TEXT_MAIN := Color(0.90, 0.93, 0.97, 1.0)
const TEXT_DIM := Color(0.64, 0.72, 0.82, 1.0)
const BattlePlayback := preload("res://ui/presenters/battle_presenter.gd")
## 各际遇类型的配图（assets/ui/ 下，z-image-turbo 生成的像素风仙侠场景）
const ENCOUNTER_IMAGES := {
	"dao_discussion": "encounters/dao_discussion.png",
	"herb_gathering": "encounters/herb_gathering.png",
	"market_deal": "encounters/market_deal.png",
	"reunion": "encounters/reunion.png",
	"ruin_explore": "encounters/ruin_explore.png",
	"heal_villager": "encounters/heal_villager.png",
	"treasure": "encounters/treasure.png",
	"help": "encounters/help.png",
	"sect_task": "encounters/sect_task.png",
	"duel": "encounters/duel.png",
	"rival": "encounters/rival.png",
}

var _main: Node = null
var _combat_manager: Node = null
var _world_manager: Node = null
var _tick_manager: Node = null
var _invasion_manager: Node = null
var _session: Node = null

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
var _barrier_icon: TextureRect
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
var _playback = BattlePlayback.new()
var _playback_result: Dictionary = {}
var _victory_sfx_played: Dictionary = {}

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
		_session = _main.get_node_or_null("WorldSessionController")
		if _session != null and _session.has_signal("session_changed"):
			if not _session.is_connected("session_changed", Callable(self, "_on_session_changed")):
				_session.connect("session_changed", Callable(self, "_on_session_changed"))
		if _invasion_manager != null:
			if _invasion_manager.has_signal("defense_started"):
				_invasion_manager.defense_started.connect(_on_defense_started)
	_bind_scene()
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
		var em := _main.get_node_or_null("EventManager")
		if em != null and em.has_signal("event_recorded"):
			em.event_recorded.connect(_on_event_recorded)

func _find_main() -> Node:
	var n: Node = get_parent()
	while n != null:
		if n.has_node("CombatManager") and n.has_node("WorldManager"):
			return n
		n = n.get_parent()
	return null

func _style(bg: Color, border: Color, radius: int = PixelTheme.RADIUS_LARGE) -> StyleBoxFlat:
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

func _bind_scene() -> void:
	# 固定布局由 battle_panel.tscn 持有；这里只绑定节点、主题和交互入口。
	_view = get_node("BattleView") as BattleView
	_camera = get_node("BattleCamera") as BattleCamera
	_view.name = "BattleView"
	_view.setup(_camera)

	var top := get_node("%BattleTopBar") as PanelContainer
	top.add_theme_stylebox_override("panel", _style(PANEL_BG, PANEL_BORDER))
	_top_title = get_node("%BattleTitleLabel") as Label
	_top_mode = get_node("%BattleModeLabel") as Label
	_top_time = get_node("%BattleTimeLabel") as Label
	_pause_btn = get_node("%BattlePauseButton") as Button
	PixelTheme.set_control_icon(_pause_btn, "pause", 16)
	_pause_btn.pressed.connect(_toggle_pause)
	_speed_btns = [get_node("%BattleSpeed1Button"), get_node("%BattleSpeed2Button"), get_node("%BattleSpeed4Button")]
	for index in range(3):
		var speed: int = [1, 2, 4][index]
		var button := _speed_btns[index] as Button
		PixelTheme.set_control_icon(button, "speed_%dx" % speed, 22)
		button.pressed.connect(_set_speed.bind(speed))
	_skip_btn = get_node("%BattleSkipButton") as Button
	_skip_btn.pressed.connect(_skip_battle)
	_follow_opt = get_node("%BattleFollowOption") as OptionButton
	_follow_opt.add_item("镜头：自动")
	_follow_opt.item_selected.connect(_on_follow_selected)
	_auto_defer_check = get_node("%AutoDeferCheck") as CheckBox
	_auto_defer_check.toggled.connect(_on_auto_defer_toggled)
	var wide := get_node("%CinemaView") as Button
	var left := get_node("%BattleLeftPanel") as PanelContainer
	var right := get_node("%BattleRightPanel") as PanelContainer
	left.add_theme_stylebox_override("panel", _style(PANEL_BG, PANEL_BORDER))
	right.add_theme_stylebox_override("panel", _style(PANEL_BG, PANEL_BORDER))
	wide.toggled.connect(func(expanded: bool):
		left.visible = not expanded
		right.visible = not expanded
		_view.offset_left = 8.0 if expanded else 230.0
		_view.offset_right = -8.0 if expanded else -315.0
		wide.text = "详情" if expanded else "全景"
		wide.tooltip_text = "展开人物与战报" if expanded else "收起两侧面板，放大战场"
	)
	(get_node("%BattleCloseButton") as Button).pressed.connect(close_panel)

	_fighters_box = get_node("%BattleFightersBox") as VBoxContainer
	_hint_label = get_node("%BattleHintLabel") as Label
	_inspect_portrait = get_node("%BattleInspectPortrait") as PortraitView
	_barrier_icon = get_node("%BattleBarrierIcon") as TextureRect
	_barrier_icon.texture = BuildingView.get_building_texture("divine_barrier")
	_barrier_icon.hide()
	_inspect_header_label = get_node("%BattleInspectHeaderLabel") as Label
	_inspect_label = get_node("%BattleInspectLabel") as RichTextLabel
	_log_label = get_node("%BattleLogLabel") as RichTextLabel

	var result_card := get_node("%BattleResultPanel") as BattleResultCard
	_result_panel = result_card
	result_card.add_theme_stylebox_override("panel", _style(Color(0.07, 0.09, 0.14, 0.98), Color(0.65, 0.55, 0.32, 0.9), 10))
	_result_title = result_card.title_label
	_result_summary = result_card.summary_label
	_result_details = result_card.detail_text
	_result_narrative = result_card.narrative_text
	_replay_btn = result_card.replay_button
	_replay_btn.pressed.connect(_on_replay_pressed)
	_result_close_btn = result_card.close_button
	_result_close_btn.pressed.connect(close_panel)
	result_card.get_node("%AdjustDefense").pressed.connect(_prepare_defense.bind(false))
	result_card.get_node("%DefenseTreasury").pressed.connect(_prepare_defense.bind(true))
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
	if _closing:
		_finish_close()
	if not _playback.bind_live(_combat_manager, w, battle_id):
		return false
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
	_playback_result = {}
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
	_show_panel()
	_start_battle_music()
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
	if _closing:
		_finish_close()
	if not _playback.bind_invasion(_invasion_manager, battle_id):
		return false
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
	_playback_result = {}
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
	_show_panel()
	_start_battle_music()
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
	_playback.clear()
	_playback_result = {}
	var camp: Dictionary = {}
	for c in _invasion_manager.get_all_campaigns():
		if str(c.get("last_battle_id", "")) == battle_id:
			camp = c
			break
	if _closing:
		_finish_close()
	_invasion_result = camp.get("last_result", {}) if typeof(camp.get("last_result", {})) == TYPE_DICTIONARY else {}
	_record = rec
	_world = null
	_world_id = "main"
	_battle_id = battle_id
	_sim = null
	_replay_sim = null
	_is_invasion = true
	_host_id = ""
	_invasion_campaign_id = str(camp.get("id", ""))
	_mode = "result"
	_show_panel()
	AudioManager.push_bgm("battle", &"battle")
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

func _prepare_defense(treasury: bool) -> void:
	close_panel()
	var panels := get_node("../../UI/MainUI/WorldPanels")
	if treasury:
		panels.open_celestial_treasury()
	else:
		panels.open_training_arena()

func _append_invasion_result_text() -> void:
	(_result_panel as BattleResultCard).bind_defense_review(_invasion_result)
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
		var recap := ""
		if _invasion_result.get("outcome") == "defeat":
			_result_title.text = "神域防守失败"
			var timeline := (_result_panel as BattleResultCard).defense_timeline(_record)
			if timeline != "":
				recap = "[color=#f0d27a]防线战况[/color]\n" + timeline + "\n\n"
		_result_details.text = recap + _result_details.text + extra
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
	if _closing:
		_finish_close()
	_playback.clear()
	_playback_result = {}
	_record = rec
	_world = w
	_world_id = world_id
	_battle_id = battle_id
	_sim = null
	_replay_sim = null
	_settled_summary = {"record": rec, "result": rec.get("final_result", {}), "already_settled": true}
	_host_id = _get_player_host_id(w)
	_is_invasion = false
	_invasion_campaign_id = ""
	_invasion_result = {}
	_mode = "result"
	_show_panel()
	AudioManager.push_bgm("battle", &"battle")
	_view.view_mode = "result"
	_show_result(rec, str(rec.get("final_result", {}).get("outcome", "")), true)
	return true

const Stage = preload("res://ui/encounter_stage.tscn")
const Dramas = preload("res://scripts/world/encounter_scenes.gd")
@onready var writer := preload("res://scripts/ui/local_scene_writer.gd").new()
var _stage:Control
var _story_tip:Button
var _closing: bool = false

func _show_panel() -> void:
	if DisplayServer.get_name() == "headless":
		visible = true
		return
	if visible and not UIMotion.is_dismissing(self):
		return
	UIMotion.fade_in(self, 0.0, 0.16)

func _start_battle_music() -> void:
	AudioManager.push_bgm("battle", &"battle")
	AudioManager.play_sfx("battle_start")

func _finish_close() -> void:
	UIMotion.hide_now(self)
	AudioManager.pop_bgm(&"battle")
	_closing = false
	_playback.clear()
	_playback_result = {}
	_clear_stage()
	_restore_world_pause()
	_mode = "live"
	_is_invasion = false
	_invasion_campaign_id = ""
	_invasion_result = {}
	_host_id = ""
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

func _clear_stage() -> void:
	if is_instance_valid(_stage):
		_stage.hide()
		_stage.queue_free()
	_stage=null

func _hide_tip() -> void:
	if is_instance_valid(_story_tip):
		var tip := _story_tip
		_story_tip = null
		tip.hide()
		if tip.get_parent() != null:
			tip.get_parent().remove_child(tip)
		tip.queue_free()

func _is_current_session_world(world_id: String) -> bool:
	return world_id != "" and _session != null and str(_session.get("current_world_id")) == world_id

func _on_session_changed(_world_id: String, _in_world: bool) -> void:
	_hide_tip()
	if is_instance_valid(_stage):
		close_panel()

func _tip_for(w:WorldInstance,info:Dictionary) -> void:
	if w == null or not _is_current_session_world(w.world_id):
		_hide_tip()
		return
	var hero := w.focus_host()
	var scene:Dictionary=info.source.scene
	if hero==null or scene.cast[0]!=hero.character_id or w.world_time>int(scene.day)+2:
		return
	if _battle_popup_cooling(w):
		return
	w.world_flags["last_battle_popup_day"] = w.world_time
	w.world_flags["last_invitation_day"] = w.world_time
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
		if _is_current_session_world(w.world_id) and not visible and _find_world(w.world_id)==w:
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
	_stage=Stage.instantiate() as Control
	add_child(_stage)
	_stage.setup(w,scene,can_watch)
	_stage.finished.connect(_end_stage,CONNECT_ONE_SHOT)

func _end_stage(watch:bool) -> void:
	_clear_stage()
	if not watch:
		close_panel()

func open_story(w:WorldInstance,scene:Dictionary) -> void:
	if _closing:
		_finish_close()
	_playback.clear()
	_playback_result = {}
	_pause_world_for_view()
	_host_id = _get_player_host_id(w)
	_is_invasion = false
	_invasion_campaign_id = ""
	_invasion_result = {}
	_mode="result"
	_world=w
	_show_panel()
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
	rival.merge({"position":{"x":748.0,"y":270.0},"character_id":"mirror","portrait_spec":{}, "gender":hero.resolved_gender(),"name":{"sword":"青霜剑客","mage":"赤霞术士","poison":"碧萝药师","body":"铁衣武者"}[school],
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
	if _closing:
		_finish_close()
	_playback.clear()
	_playback_result = {}
	_pause_world_for_view()
	_host_id = _get_player_host_id(w)
	_is_invasion = false
	_invasion_campaign_id = ""
	_invasion_result = {}
	_settled_summary = {}
	_record = rec
	_world = w
	_world_id = w.world_id if w != null else "main"
	_battle_id = str(rec.get("battle_id",""))
	_sim = null
	_result_shown = false
	_result_panel.visible = false
	_show_panel()
	_start_battle_music()
	_top_title.text = "镜中切磋" if _battle_id == "practice" else ("演武场切磋" if w == null else "宿主交锋")
	if str(rec.get("record_type", "full")) != "full":
		_replay_sim = null
		_mode = "result"
		_view.view_mode = "result"
		_show_result(rec, "brief", true)
		(_result_panel as BattleResultCard).bind_defense_review({})
		_result_details.text = "[color=#a9b8cc]该记录已压缩为简要战报，无完整回放数据：[/color]\n" + w.display_text(str(rec.get("summary", "")))
		_replay_btn.disabled = true
		return true
	var init_state = rec.get("initial_state", {})
	if typeof(init_state) != TYPE_DICTIONARY or (init_state as Dictionary).is_empty():
		_mode = "result"
		_view.view_mode = "result"
		_show_result(rec, "noreplay", true)
		(_result_panel as BattleResultCard).bind_defense_review({})
		_result_details.text = "[color=#a9b8cc]记录缺少开局状态，无法逐帧回放。[/color]\n" + "可在战报中查看交锋结果。"
		_replay_btn.disabled = true
		return true
	_mode = "replay"
	_replay_sim = CombatSimulation.from_state(init_state)
	if not _playback.bind_replay(_replay_sim):
		return false
	_replay_sim.state = "running"
	_replay_sim.result = {}
	_replay_sim.settled = false
	_paused = false
	_speed = 1
	_accum = 0.0
	_view_accum = 0.0
	_log_accum = 0.0
	_selected_id = ""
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
	if _closing:
		return
	_playback.clear()
	_playback_result = {}
	_restore_world_pause()
	if DisplayServer.get_name() == "headless":
		_finish_close()
		return
	_closing = true
	UIMotion.dismiss(self, _finish_close, 0.0, 0.985, 0.14)

func get_result_panel_visible() -> bool:
	return _result_panel != null and _result_panel.visible

# ---------------------------------------------------------------------------
# 信号
# ---------------------------------------------------------------------------

var _invitation: ConfirmationDialog
var _encounter_dialog: ConfirmationDialog
var _dialog_scene: Dictionary = {}

func _consider_invitation(info: Dictionary) -> void:
	if visible or is_instance_valid(_invitation) or info.get("source",{}).get("type","") in ["demo","training","test"]:
		return
	var w := _find_world(info.world_id)
	if w != null and _is_current_session_world(w.world_id):
		var after_entry := _aftermath_entry_for_host(w, info)
		if not after_entry.is_empty():
			_offer_aftermath(w, after_entry)
			return
	if w!=null and info.get("source",{}).has("scene"):
		if _is_current_session_world(w.world_id):
			if not _battle_popup_cooling(w):
				_tip_for(w,info)
		else:
			_hide_tip()
		return
	if info.get("source",{}).get("type","")=="spar":
		return
	if w == null or _battle_popup_cooling(w):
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
	if _battle_popup_cooling(w):
		return
	w.world_flags["last_battle_popup_day"] = w.world_time
	w.world_flags["last_invitation_day"] = w.world_time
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
	if _closing or is_instance_valid(_stage) or not visible:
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
	var playback_result: Dictionary = {}
	if sim.state == "running" and not _paused:
		playback_result = _playback.advance(delta)
		_accum = _playback.accumulator
		if bool(playback_result.get("advanced", false)):
			_playback_result = playback_result
			if _mode == "replay":
				_replay_sim = _playback.simulation
	_view_accum += delta
	if _view_accum >= 0.033 or sim.state == "finished":
		var dt_view: float = _view_accum
		_view_accum = 0.0
		_refresh_view(sim.get_snapshot_for_view(), dt_view, false)
	if _mode == "live" and sim.state == "finished":
		_finish_live_settlement(playback_result)
	elif _mode == "replay" and sim.state == "finished" and not _result_shown:
		_paused = true
		_result_shown = true
		_update_speed_buttons()
		_show_result(_record, "replay_end", true)

func _refresh_view(snap: Dictionary, delta: float, force_log: bool) -> void:
	_last_snapshot = snap
	_camera.update_follow(snap, delta, _host_id)
	_view.encounter = _record.get("source",{}).get("scene",{})
	_view.set_snapshot(snap, _view.view_mode, _world)
	var sim_t: float = float(snap.get("time", 0.0))
	_top_time.text = "%.2fs · %d×%s" % [sim_t, _speed, " · 已暂停" if _paused else ""]
	_log_accum += delta
	if force_log or _log_accum >= 0.15:
		_log_accum = 0.0
		_update_log(snap)
		_update_inspect()
		_update_fighter_values(snap)

func _finish_live_settlement(playback_result: Dictionary = {}) -> void:
	if _is_invasion:
		_finish_invasion_settlement(playback_result)
		return
	if _result_shown or _sim == null or _world == null or _combat_manager == null:
		return
	_result_shown = true
	_paused = true
	_update_speed_buttons()
	_skip_btn.disabled = true
	var effective_result: Dictionary = playback_result if not playback_result.is_empty() else _playback.finalized_result
	var summary: Dictionary = effective_result.get("settlement", {}) if typeof(effective_result.get("settlement", {})) == TYPE_DICTIONARY else {}
	if summary.is_empty():
		summary = _combat_manager.get_last_result(_battle_id)
	var record: Dictionary = summary.get("record", {}) if typeof(summary.get("record", {})) == TYPE_DICTIONARY else {}
	if record.is_empty():
		record = _combat_manager.get_replay(_world, _battle_id)
	_settled_summary = summary if not summary.is_empty() else {"record": record, "already_settled": true}
	_record = record
	# 活动战斗状态由 CombatManager 的正式结算/清理流程维护；面板只消费结算结果，不直接清空世界字段。
	var outcome: String = str(_sim.result.get("outcome", record.get("final_result", {}).get("outcome", "")))
	_show_result(_record, outcome, true)

func _finish_invasion_settlement(playback_result: Dictionary = {}) -> void:
	if _result_shown or _sim == null or _invasion_manager == null:
		return
	_result_shown = true
	_paused = true
	_update_speed_buttons()
	_skip_btn.disabled = true
	var effective_result: Dictionary = playback_result if not playback_result.is_empty() else _playback.finalized_result
	var settled_res: Dictionary = effective_result.get("settlement", {}) if typeof(effective_result.get("settlement", {})) == TYPE_DICTIONARY else {}
	if settled_res.is_empty():
		settled_res = effective_result
	var record: Dictionary = effective_result.get("record", {}) if typeof(effective_result.get("record", {})) == TYPE_DICTIONARY else {}
	if record.is_empty():
		record = _invasion_manager.get_battle_record(_battle_id)
	if record.is_empty():
		record = BattleRecorder.build_record(_sim, str(effective_result.get("settlement_id", "")))
	_invasion_result = settled_res.get("result", {}) if typeof(settled_res.get("result", {})) == TYPE_DICTIONARY else {}
	_settled_summary = settled_res
	_record = record
	_show_result(_record, str(_sim.result.get("outcome", "")), true)
	_append_invasion_result_text()

func _show_result(rec: Dictionary, outcome: String, already_settled: bool) -> void:
	UIMotion.pop_in(_result_panel, 0.0, 0.94, 0.18)
	_result_shown = true
	(_result_panel as BattleResultCard).bind_defense_review({})
	_skip_btn.disabled = true
	_speed = 0
	_playback.set_speed(0)
	_update_speed_buttons()
	var fr: Dictionary = rec.get("final_result", {}) if typeof(rec.get("final_result", {})) == TYPE_DICTIONARY else {}
	var winner_id: String = str(fr.get("winner_id", ""))
	var loser_id: String = str(fr.get("loser_id", ""))
	var player_won: bool = str(_invasion_result.get("outcome", "")) == "victory" if _is_invasion else (_host_id != "" and winner_id == _host_id and str(fr.get("outcome", outcome)) in ["victory", "retreat", "replay_end"])
	if player_won:
		var victory_key: String = "%s|%s|%s|%s" % [_world_id, _battle_id, str(rec.get("battle_seed", "")), str(rec.get("settlement_id", ""))]
		if not _victory_sfx_played.has(victory_key):
			_victory_sfx_played[victory_key] = true
			AudioManager.play_sfx("victory")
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
	_playback.set_paused(_paused)
	_update_speed_buttons()
	if _last_snapshot.size() > 0:
		_top_time.text = "%.2fs · %d×%s" % [float(_last_snapshot.get("time", 0.0)), _speed, " · 已暂停" if _paused else ""]

func _set_speed(sp: int) -> void:
	if _mode == "result" or (_sim == null and _replay_sim == null):
		return
	_speed = sp
	_paused = false
	_playback.set_speed(sp)
	_playback.set_paused(false)
	_update_speed_buttons()
	if _last_snapshot.size() > 0:
		_top_time.text = "%.2fs · %d×%s" % [float(_last_snapshot.get("time", 0.0)), _speed, ""]

func _update_speed_buttons() -> void:
	if _pause_btn != null:
		_pause_btn.text = "继续" if _paused else "暂停"
		_pause_btn.icon = PixelTheme.texture("cel/controls/icon_resume.png" if _paused else "cel/controls/icon_pause.png")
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
	if _mode == "replay" and _replay_sim != null:
		var replay_result: Dictionary = _playback.skip()
		if replay_result.is_empty():
			return
		_playback_result = replay_result
		_replay_sim = _playback.simulation
		_view_accum = 1.0
		_refresh_view(_replay_sim.get_snapshot_for_view(), 0.0, true)
		if not _result_shown:
			_result_shown = true
			_paused = true
			_playback.set_paused(true)
			_update_speed_buttons()
			_show_result(_record, "replay_end", true)
		return
	if _mode == "live" and _sim != null and _playback.mode != "":
		var result: Dictionary = _playback.skip()
		if result.is_empty():
			return
		_playback_result = result
		_view_accum = 1.0
		var snapshot: Dictionary = result.get("snapshot", {}) if typeof(result.get("snapshot", {})) == TYPE_DICTIONARY else {}
		_refresh_view(snapshot if not snapshot.is_empty() else _sim.get_snapshot_for_view(), 0.0, true)
		_finish_live_settlement(result)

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

const FIGHTER_CARD_SCENE = preload("res://scripts/ui/fighter_card.tscn")

func _rebuild_fighter_cards(snap: Dictionary) -> void:
	if _fighters_box == null:
		return
	for child in _fighters_box.get_children():
		if child.has_meta("fighter_card"):
			_fighters_box.remove_child(child)
			child.queue_free()
	for raw in snap.get("combatants", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var combatant: Dictionary = raw
		var cid: String = str(combatant.get("character_id", ""))
		var card := FIGHTER_CARD_SCENE.instantiate() as FighterCard
		card.set_meta("fighter_card", true)
		_fighters_box.add_child(card)
		var title: String = "神域结界" if bool(combatant.get("is_barrier", false)) else "%s · %s" % [
			str(combatant.get("name", cid)), _school_label(str(combatant.get("school", ""))),
		]
		card.bind_snapshot(combatant, _world, title)
		card.set_brief(_fighter_brief(combatant))
		card.selected.connect(_on_fighter_selected)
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
	for raw in snap.get("combatants", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var combatant: Dictionary = raw
		var cid: String = str(combatant.get("character_id", ""))
		for child in _fighters_box.get_children():
			if child is FighterCard and child.character_id == cid:
				child.set_brief(_fighter_brief(combatant))
				break
func _on_fighter_selected(cid: String) -> void:
	_selected_id = cid
	_update_inspect()

func status_icon_markup(status_id: String) -> String:
	var key := str(SkillDefinition.get_status_config(status_id).get("icon", ""))
	if key.is_empty():
		return ""
	var icon := PixelTheme.texture("cel/status/%s.png" % key)
	return "[img=16x16]%s[/img] " % icon.resource_path if icon else ""

func status_rows(effects: Array) -> Array[String]:
	var status_parts: Array[String] = []
	var status_names := {"shield":"护盾","poison": "毒", "slow": "缓速", "stun": "眩晕", "demon_qi": "魔气侵蚀", "demon_berserk": "魔化狂暴", "demon_possession": "天魔附体"}
	for raw in effects:
		if typeof(raw) == TYPE_DICTIONARY:
			var sid_s: String = str(raw.get("id", raw.get("status_id", "")))
			var label := str(status_names.get(sid_s, SkillDefinition.get_status_config(sid_s).get("name", "特殊状态")))
			status_parts.append("%s%s×%d(%.1fs)" % [
				status_icon_markup(sid_s), label, int(raw.get("stacks", 1)), float(raw.get("remaining", 0.0))
			])
	var rows: Array[String] = []
	for i in range(0, status_parts.size(), 2):
		rows.append("    ".join(status_parts.slice(i, i + 2)))
	return rows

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
	var rows := status_rows(target.get("active_status_effects", []))
	lines.append("[color=#9fd8ff]状态[/color] %s" % ("\n".join(rows) if not rows.is_empty() else "无"))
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


# ---------------------------------------------------------------------------
# 战斗弹窗 90 天冷却 / 死战处置 galgame 对话 / 宿主际遇弹窗
# ---------------------------------------------------------------------------

func _battle_popup_cooling(w: WorldInstance) -> bool:
	if w == null:
		return true
	if w.world_time - int(w.world_flags.get("last_battle_popup_day", -999)) < 90:
		return true
	# 兼容旧字段（旧存档/旧脚本可能只写过 last_invitation_day）
	return w.world_time - int(w.world_flags.get("last_invitation_day", -999)) < 90

func _aftermath_entry_for_host(w: WorldInstance, info: Dictionary) -> Dictionary:
	if w == null or typeof(info.get("record", null)) != TYPE_DICTIONARY:
		return {}
	var afters = (info.get("record", {}) as Dictionary).get("aftermath", [])
	if typeof(afters) != TYPE_ARRAY:
		return {}
	var hero: CharacterInstance = w.focus_host()
	if hero == null:
		return {}
	for raw in afters:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var win := str(raw.get("winner_id", ""))
		var lose := str(raw.get("loser_id", ""))
		var scene = raw.get("scene", null)
		if (win == hero.character_id or lose == hero.character_id) and typeof(scene) == TYPE_DICTIONARY and not (scene as Dictionary).is_empty():
			return raw
	return {}

func _offer_aftermath(w: WorldInstance, entry: Dictionary) -> void:
	if w == null or visible or is_instance_valid(_invitation):
		return
	var scene = entry.get("scene", {})
	if typeof(scene) != TYPE_DICTIONARY or (scene as Dictionary).is_empty():
		return
	_pause_world_for_view()
	_invitation = ConfirmationDialog.new()
	_invitation.title = "死战处置"
	_invitation.dialog_text = "%s · 第 %d 天\n%s 击败了 %s。\n处置：%s\n\n要查看处置对话吗？" % [
		w.name, int(w.world_time), str(entry.get("winner_name", "胜者")), str(entry.get("loser_name", "败者")),
		str(entry.get("disposition_label", "处置")),
	]
	_invitation.ok_button_text = "查看对话"
	_invitation.cancel_button_text = "略过"
	_attach_dialog_image(_invitation, _encounter_image_path("rival"))
	var meta := {"kind": "aftermath", "world_id": w.world_id, "scene": (scene as Dictionary).duplicate(true)}
	_invitation.confirmed.connect(_finish_aftermath.bind(meta, true))
	_invitation.canceled.connect(_finish_aftermath.bind(meta, false))
	_main.add_child(_invitation)
	_invitation.popup_centered(Vector2i(620, 560))

func _finish_aftermath(meta: Dictionary, view: bool) -> void:
	if not is_instance_valid(_invitation):
		return
	_invitation.queue_free()
	_invitation = null
	if not view:
		_restore_world_pause()
		return
	var w := _find_world(str(meta.get("world_id", "")))
	var scene: Dictionary = meta.get("scene", {}) if typeof(meta.get("scene", {})) == TYPE_DICTIONARY else {}
	if w == null or scene.is_empty():
		_restore_world_pause()
		return
	open_story(w, scene)

func _encounter_image_path(action_id: String) -> String:
	return str(ENCOUNTER_IMAGES.get(action_id, "encounter.png"))

func _attach_dialog_image(dlg: AcceptDialog, image_path: String) -> void:
	if dlg == null:
		return
	# AcceptDialog 将直接子控件铺满同一个内容区。只挂一个布局容器。
	var theme := PixelTheme.build()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("102931")
	frame.border_color = Color("bda268")
	frame.set_border_width_all(1)
	frame.set_content_margin_all(12)
	frame.set_corner_radius_all(PixelTheme.RADIUS_LARGE)
	frame.anti_aliasing = true
	theme.set_stylebox("panel", "AcceptDialog", frame)
	var title_frame := frame.duplicate() as StyleBoxFlat
	title_frame.expand_margin_top = 32
	theme.set_stylebox("embedded_border", "Window", title_frame)
	theme.set_color("title_color", "Window", Color("ffdc91"))
	dlg.theme = theme
	dlg.get_ok_button().custom_minimum_size.x = 128
	var message := dlg.dialog_text
	dlg.dialog_text = ""
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	dlg.add_child(column)
	var tex := PixelTheme.texture(image_path) if image_path != "" else null
	if tex != null:
		var pic := TextureRect.new()
		pic.name = "Illustration"
		pic.texture = tex
		pic.custom_minimum_size.y = 280
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(pic)
	var scroll := ScrollContainer.new()
	scroll.name = "StoryScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 100
	scroll.get_v_scroll_bar().custom_minimum_size.x = 12
	column.add_child(scroll)
	var body := Label.new()
	body.text = message
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_constant_override("line_spacing", 5)
	scroll.add_child(body)

func _encounter_label(action_id: String) -> String:
	for entry in [["dao_discussion", "参研论道"], ["herb_gathering", "上山采药"], ["market_deal", "坊市交易"], ["reunion", "旧友重逢"], ["ruin_explore", "秘境探幽"], ["heal_villager", "施药救人"], ["treasure", "寻宝探秘"], ["help", "相助乡邻"], ["sect_task", "宗门差事"], ["duel", "同门切磋"], ["rival", "宿敌死战"]]:
		if str(entry[0]) == action_id:
			return str(entry[1])
	return "际遇"

func _can_popup_encounter(w: WorldInstance, event: Dictionary, hero: CharacterInstance) -> bool:
	if w == null or hero == null or event.is_empty():
		return false
	if str(event.get("event_type", "")) not in ["host_encounter", "romance"]:
		return false
	if str(event.get("world_id", "")) != w.world_id:
		return false
	var sc = event.get("state_changes", {})
	if typeof(sc) != TYPE_DICTIONARY or (sc as Dictionary).has("battle_id"):
		return false
	if str(sc.get("encounter", "")) in ["duel", "rival"]:
		return false
	var parts = event.get("participants", [])
	if typeof(parts) != TYPE_ARRAY or not (parts as Array).has(hero.character_id):
		return false
	if w.world_time - int(w.world_flags.get("last_encounter_popup_day", -999)) < 8:
		return false
	return true

func _on_event_recorded(event: Dictionary) -> void:
	if DisplayServer.get_name() == "headless" or visible or is_instance_valid(_invitation) or is_instance_valid(_encounter_dialog):
		return
	var wid := str(event.get("world_id", ""))
	if wid == "" or not _is_current_session_world(wid):
		return
	var w := _find_world(wid)
	if w == null:
		return
	var hero: CharacterInstance = w.focus_host()
	if not _can_popup_encounter(w, event, hero):
		return
	w.world_flags["last_encounter_popup_day"] = w.world_time
	var sc: Dictionary = event.get("state_changes", {}) if typeof(event.get("state_changes", {})) == TYPE_DICTIONARY else {}
	_dialog_scene = {}
	var is_romance := str(event.get("event_type", "")) == "romance"
	var enc_id := str(sc.get("encounter", ""))
	var label := _encounter_label(enc_id)
	var image_path := _encounter_image_path(enc_id)
	if is_romance:
		label = "情缘 · " + str(sc.get("stage_label", "心动"))
		image_path = _encounter_image_path("reunion")
		var romance_scene = sc.get("scene", {})
		if typeof(romance_scene) == TYPE_DICTIONARY:
			_dialog_scene = (romance_scene as Dictionary).duplicate(true)
	elif enc_id == "":
		if sc.has("ai_seed"):
			label = str(sc.get("seed_title", "际遇"))
			var seed_kind := str(sc.get("seed_kind", "opportunity"))
			image_path = _encounter_image_path(str({"opportunity": "treasure", "peril": "rival", "windfall": "treasure", "insight": "dao_discussion", "reunion": "reunion"}.get(seed_kind, "")))
		elif sc.has("goal"):
			label = str(sc.get("goal", "际遇")).left(14)
	_encounter_dialog = ConfirmationDialog.new()
	_encounter_dialog.title = label if is_romance else ("宿主际遇 · " + label)
	_encounter_dialog.dialog_text = "%s · 第 %d 天\n%s 在%s有了新的经历：%s\n\n%s" % [
		w.name, int(event.get("world_time", w.world_time)), hero.name,
		w.get_region_name(str(event.get("location_id", ""))), label, w.story_text(event),
	]
	_encounter_dialog.ok_button_text = ("查看剧情" if not _dialog_scene.is_empty() else "查看际遇")
	_encounter_dialog.cancel_button_text = "知道了"
	_attach_dialog_image(_encounter_dialog, image_path)
	_encounter_dialog.confirmed.connect(_finish_encounter_dialog.bind(wid, true))
	_encounter_dialog.canceled.connect(_finish_encounter_dialog.bind(wid, false))
	_main.add_child(_encounter_dialog)
	_encounter_dialog.popup_centered(Vector2i(620, 580))

func _finish_encounter_dialog(world_id: String, view: bool) -> void:
	if is_instance_valid(_encounter_dialog):
		_encounter_dialog.queue_free()
	_encounter_dialog = null
	var scene: Dictionary = _dialog_scene
	_dialog_scene = {}
	if not view or _main == null:
		return
	if not scene.is_empty():
		var w := _find_world(world_id)
		if w != null:
			open_story(w, scene)
		return
	var panels = _main.get_node_or_null("UI/MainUI/WorldPanels")
	if panels != null and panels.has_method("open_world_view"):
		panels.open_world_view(world_id)
