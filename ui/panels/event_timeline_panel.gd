class_name EventTimelinePanel
extends WorldPageView
## 世界事件时间线面板：固定筛选与返回入口，只更新事件列表。

var sp: Control
var world_id: String = ""
var filter_mode: String = "all"

const FILTERS := [["all", "全部事件"], ["normal", "普通事件"], ["major", "重大事件"], ["ai", "心念与际遇"]]

func setup(panel_host: Control) -> void:
	super.setup(panel_host)
	sp = panel_host
	for pair in FILTERS:
		_filter_button(str(pair[0])).pressed.connect(_set_filter.bind(str(pair[0])))
	%ReturnButton.pressed.connect(_return_to_world)

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	refresh(world_id, filter_mode)

func refresh(wid: String = "", mode: String = "") -> void:
	if wid != "":
		world_id = wid
	if mode != "":
		filter_mode = mode
	var list: VBoxContainer = %EventList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "世界事件时间线"
		%EmptyLabel.text = "没有可查看的已连接世界。"
		%EmptyLabel.visible = true
		return
	world_id = world.world_id
	var hero := world.focus_host()
	sp._title_label.text = "人生时间线 · " + (hero.name if hero != null else world.name)
	sp._subtitle_label.text = "记录宿主亲历的事。其他人的故事仍在世界各处继续。"
	_update_filter_controls()
	if hero == null:
		%EmptyLabel.text = "等待宿主结缘。"
		%EmptyLabel.visible = true
		return

	var events := world.journey_events(hero)
	var count := 0
	for i in range(events.size() - 1, -1, -1):
		var ev: Dictionary = events[i]
		var kind := str(ev.event_type)
		if kind == "faith_return" or (filter_mode == "ai" and not ev.has("ai_narrative") and kind != "host_intent"):
			continue
		var major := kind in ["system_bound","quest_completed","realm_breakthrough","host_intent","master_injured","last_ferry","apprenticeship","battle_result"] or ev.has("ai_narrative") or MemoryManager._importance_for(kind) >= 70
		if (filter_mode == "major" and not major) or (filter_mode == "normal" and major):
			continue
		var tags := { "system_bound":"初遇系统","quest_completed":"任务达成","host_move":"行路","host_checkin":"签到","host_cultivation":"修炼","host_rest":"休整","realm_breakthrough":"破境","battle_result":"交锋","host_intent":"心念","character_meeting":"相逢","apprenticeship":"师缘","last_ferry":"最后一渡","master_injured":"师门变故" }
		var title := "第 %d 天   ·   %s" % [maxi(1, int(ev.world_time)), tags.get(kind, "见闻")]
		if _show_ai_source() and ev.has("ai_narrative"):
			title += "    ·    模型生成"
		var lines := [ui_label(title, 13, PixelTheme.GOLD if major else PixelTheme.JADE), ui_label(world.story_text(ev), 14)]
		if _show_ai_source() and ev.has("ai_narrative") and kind != "system_bound":
			lines.append(ui_label("原记载：" + world.display_text(str(ev.narrative_text)), 12, Color(0.65, 0.78, 0.86)))
		list.add_child(ui_card(lines, 9))
		count += 1
		if count == 80:
			break
	%EmptyLabel.visible = count == 0
	if count == 0:
		%EmptyLabel.text = "宿主的心念与际遇会收在这里。" if filter_mode == "ai" else "尚无此类经历。"

func _filter_button(filter_id: String) -> Button:
	return {"all": %FilterAllButton, "normal": %FilterNormalButton, "major": %FilterMajorButton, "ai": %FilterAIButton}.get(filter_id) as Button

func _update_filter_controls() -> void:
	for pair in FILTERS:
		var filter_id: String = str(pair[0])
		var button: Button = _filter_button(filter_id)
		button.disabled = filter_mode == filter_id
		button.text = ("● " if filter_mode == filter_id else "") + str(pair[1])

func _set_filter(filter_id: String) -> void:
	filter_mode = filter_id
	sp._timeline_filter = filter_mode
	refresh(world_id, filter_mode)

func _return_to_world() -> void:
	if sp.session.is_in_world():
		sp.open_world_view(world_id)
	else:
		sp.open_gate()

func _show_ai_source() -> bool:
	var ai := sp.get_node_or_null("../../../AIServiceClient")
	return ai != null and bool(ai.get_config().get("show_ai_source", false))
