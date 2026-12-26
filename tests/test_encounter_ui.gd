extends SceneTree
## 独立存档，不启用在线或本机推理。
var failed := 0
func _initialize():
	call_deferred("run")
func verify(ok:bool, label:String):
	print("PASS " if ok else "FAIL ",label)
	if not ok: failed+=1
func run():
	var main=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui=main.get_node("UI/MainUI")
	var panels=ui.get_node("WorldPanels")
	var tick=main.get_node("TickManager")
	tick.set_physics_process(false)
	var sm=main.get_node("SaveManager")
	sm.save_path="user://encounter_ui_test.json"
	sm.new_game(true)
	tick.set_paused(true)
	ui._tutorial.hide()
	main.get_node("AIServiceClient").set_enabled(false)
	var wm=main.get_node("WorldManager")
	var w:WorldInstance=wm.get_connected_worlds()[0]
	panels.open_host_select(w.world_id)
	panels._on_deploy_pressed(w.world_id,"")
	var hero:=w.focus_host()
	w.world_flags.last_invitation_day=99999
	verify(not panels.journey_worthy({"event_type":"host_checkin"}) and not panels.journey_worthy({"event_type":"host_cultivation"}) and panels.journey_worthy({"event_type":"realm_breakthrough"}),"日常修炼与突破分流")
	verify(not "_" in w.display_text(hero.character_id+"获得spirit_stone") and not "action_id" in w.display_text('{"action_id":"cultivate"}'),"旧存档字段过滤")
	# 约战有 90 日冷却。按日推进，集齐三段真实剧情便停止。
	for day in range(360):
		main.get_node("WorldSimulation").advance_world_days(w.world_id, 1)
		if w.battle_history.filter(func(r):return r.get("source",{}).has("scene")).size() >= 3 or not hero.alive:
			break
	verify(sm.save_game() and sm.load_game(),"剧情存档")
	w=wm.get_connected_worlds()[0]
	hero=w.focus_host()
	var stories:=w.battle_history.filter(func(r):return r.get("source",{}).has("scene"))
	verify(stories.size()>=3,"约战与回顾")
	if not stories.is_empty():
		var bp=panels._get_battle_panel()
		var count:=w.settled_battle_ids.size()
		var rec:Dictionary=stories.back()
		verify(bp.open_replay(w.world_id,rec.battle_id) and is_instance_valid(bp._stage),"双人对白")
		if is_instance_valid(bp._stage):
			bp._stage.finished.emit(rec.record_type=="full")
			if rec.record_type=="full": bp._skip_battle()
		bp.close_panel()
		verify(count==w.settled_battle_ids.size(),"重看不重复结算")
	var contacts: Array=[]
	for person in w.characters:
		if person!=hero: contacts.append(person.character_id)
	w.world_flags["met_"+hero.character_id]=contacts
	panels.open_world_view(w.world_id)
	await process_frame
	var btn=panels.find_child("NextFriends",true,false)
	verify(btn!=null,"人物第二页入口")
	if btn!=null:
		btn.pressed.emit()
		await process_frame
		panels._refresh_content()
		verify(1 in panels.friend_pages.values(),"后台刷新保留页码")
	panels.open_chapters()
	await process_frame
	var chapter_page: Node = panels._content.get_child(0) if panels._content.get_child_count() == 1 else null
	verify(chapter_page != null and chapter_page.get_child_count()>1,"浮生录")
	quit(failed)
