class_name EventTimelinePanel
extends VBoxContainer
## 世界事件时间线面板：支持全部 / 普通事件 / 重大事件筛选，区分显示并展示决策来源/结果。

var sp: Control
var world_id: String = ""
var filter_mode: String = "all"

func setup(panel_host: Control) -> void:
	sp = panel_host
	add_theme_constant_override("separation", 8)

func refresh(wid: String = "", mode: String = "") -> void:
	if wid != "":
		world_id = wid
	if mode != "":
		filter_mode = mode
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "世界事件时间线"
		add_child(sp._make_label("没有可查看的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	world_id = world.world_id
	var hero := world.focus_host()
	sp._title_label.text = "人生时间线 · " + (hero.name if hero != null else world.name)
	sp._subtitle_label.text = "记录宿主亲历的事。其他人的故事仍在世界各处继续。"
	if hero == null:
		add_child(sp._make_label("等待宿主结缘。"))
		return
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 8)
	for pair in [["all", "全部事件"], ["normal", "普通事件"], ["major", "重大事件"], ["ai","AI 续写"]]:
		var fid: String = str(pair[0])
		var btn: Button = sp._make_button(str(pair[1]), func(): refresh(world_id, fid), 110, 30)
		if filter_mode == fid:
			btn.disabled = true
			btn.text = "● " + btn.text
		filter_row.add_child(btn)
	filter_row.add_child(sp._make_button("返回世界观察", func():
		if sp.session.is_in_world():
			sp.open_world_view(world_id)
		else:
			sp.open_gate()
	, 130, 30))
	add_child(filter_row)

	var events := world.journey_events(hero)
	var count := 0
	for i in range(events.size()-1,-1,-1):
		var ev: Dictionary = events[i]
		var kind := str(ev.event_type)
		if kind == "faith_return" or (filter_mode == "ai" and not ev.has("ai_narrative") and kind != "host_intent"):
			continue
		var major := kind in ["system_bound","quest_completed","realm_breakthrough","host_intent","master_injured","last_ferry","apprenticeship","battle_result"] or ev.has("ai_narrative") or MemoryManager._importance_for(kind) >= 70
		if (filter_mode == "major" and not major) or (filter_mode == "normal" and major):
			continue
		var tags := { "system_bound":"初遇系统","quest_completed":"任务达成","host_move":"行路","host_checkin":"签到","host_cultivation":"修炼","host_rest":"休整","realm_breakthrough":"破境","battle_result":"交锋","host_intent":"心念","character_meeting":"相逢","apprenticeship":"师缘","last_ferry":"最后一渡","master_injured":"师门变故" }
		var title := "第 %d 天   ·   %s" % [maxi(1,int(ev.world_time)),tags.get(kind,"见闻")]
		if ev.has("ai_narrative") or kind == "host_intent":
			title += "    ·    AI 续写"
		var lines := [sp._make_label(title,13,PixelTheme.GOLD if major else PixelTheme.JADE),sp._make_label(world.story_text(ev),14)]
		if ev.has("ai_narrative") and kind != "system_bound":
			lines.append(sp._make_label(world.display_text(str(ev.narrative_text)),12,Color(0.65,0.78,0.86)))
		add_child(sp._make_card(lines,9))
		count += 1
		if count == 80:
			break
	if count == 0:
		add_child(sp._make_label("启用 AI 直连后，宿主的心声与续写片段将收在这里。" if filter_mode == "ai" else "尚无此类经历。"))
