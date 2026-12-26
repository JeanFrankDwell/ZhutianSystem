extends SceneTree
var failed := 0
var main: Node
var panels: Control
var ai: Node

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failed += 1

func frames() -> void:
	for i in 5:
		await process_frame

func shot(id: String) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("SHOT_DIR") == "":
		return
	await frames()
	await create_timer(0.95).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("SHOT_DIR").path_join(id+".png"))

func answer(job: Dictionary) -> Dictionary:
	if job.endpoint == "/decision":
		return {"ok":true,"body":{"decision_id":job.payload.decision_id,"action_id":"cultivate" if job.meta.kind=="host_plan" else "watch","reason":"我想为故人守住山门。","dialogue":"就在此处修行。"}}
	return {"ok":true,"body":{"text":"一阵风起。【系统】你可愿同行？「好。」"}}

func _run() -> void:
	root.size = Vector2i(1280,720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames()
	var ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")
	var tm = main.get_node("TickManager")
	tm.set_physics_process(false)
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled":false,"provider":"rule","api_key":""})
	var sm = main.get_node("SaveManager")
	sm.save_path = "user://journey_test.json"
	var gs = main.get_node("GameState")
	var wm = main.get_node("WorldManager")
	var sys = main.get_node("SystemManager")
	var sim = main.get_node("WorldSimulation")
	var em = main.get_node("EventManager")
	var seeds := {}
	var seen := {}
	var w: WorldInstance
	var h: CharacterInstance
	var rendered := DisplayServer.get_name() != "headless"
	for i in (1 if rendered else 9):
		sm.new_game(true)
		ui._tutorial.hide()
		tm.set_paused(true)
		gs.add_faith(500)
		w = wm.get_connected_worlds()[0]
		seeds[w.seed] = true
		seen[w.template_id] = true
		panels.open_host_select(w.world_id)
		var id: String = panels._host_select_system_id
		var expected: String = sys.draw_host(w,id)
		panels._on_deploy_pressed(w.world_id,"")
		h = w.focus_host()
		check(h != null and h.character_id == expected and h.realm == 0 and w.known_people().size()==1 and h.visited_regions.size()==1,"随机结缘与初始视野")
		if h == null:
			quit(1)
			return
		var extras := []
		for c in w.characters:
			if c != h:
				extras.append(c.character_id)
		em.record_event(w,"character_meeting",extras.slice(0,2),h.location_id,{},{"_narrative":"无关事件"})
		check(w.known_people().size()==1 and w.journey_events(h).back().event_type=="system_bound","过滤旁人经历")
		if rendered:
			await shot("start")
		sim.advance_world_days(w.world_id,30)
		await frames()
		print(w.template_id," seed=",w.seed," realm=",h.realm," exp=",h.cultivation_progress," visits=",h.visited_regions," met=",w.known_people().size()," faith=",w.faith_contribution)
		check(h.realm < 3 and h.visited_regions.size()>1 and w.faith_contribution>0,"成长节奏、行旅和信仰")
		check(ArtifactManager.claim_artifact("fate_compass",gs,wm).get("ok",false) and sys.host_pool(w).size()==3,"解锁三选一")
		if rendered:
			panels.open_world_view(w.world_id)
			await shot("map")
			panels.open_event_timeline(w.world_id)
			await shot("timeline")
			panels.open_world_view(w.world_id)
		var count := w.journey_events(h).size()
		var seed_before := w.seed
		var saved: bool = sm.save_game()
		var loaded: bool = sm.load_game()
		w = wm.get_connected_worlds()[0]
		h = w.focus_host()
		check(saved and loaded and w.seed == seed_before and w.journey_events(h).size()==count and ArtifactManager.owns("fate_compass"),"读档恢复同一旅程 "+w.template_id)
		if not loaded:
			print("LOAD FAILED seed=",seed_before)
		await frames()
	if not rendered:
		check(seeds.size()==9,"独立新档种子")
	print("Templates ",seen)
	var ok: bool = sys.start_research("checkin_system")
	for i in 25:
		sys.on_main_tick()
	if ok:
		var spare: SystemInstance = sys.get_idle_researched_systems()[0]
		var before: int = gs.faith
		var value: int = sys.recycle_system(spare.system_id)
		check(value>0 and value==floori(spare.paid_faith/2.0) and gs.faith==before+value and sys.recycle_system(spare.system_id)==0 and sys.recycle_system(h.system_id)==0,"仅闲置系统可回收一次，返还一半")
	else:
		print("LAB ",sys.get_research_block_reason("checkin_system"))
		check(false,"研究院生产")
	ui._tutorial.hide()
	panels.open_world_view(w.world_id)
	var bp = main.get_node("BattleLayer/BattlePanel")
	if rendered:
		var enemy: CharacterInstance
		for c in w.characters:
			if c != h and c.alive:
				enemy=c
				break
		var result: Dictionary = main.get_node("CombatManager").start_battle(w,[h.character_id],[enemy.character_id],{"source":{"type":"competition"}})
		await frames()
		await shot("invite")
		check(is_instance_valid(bp._invitation),"实际战斗触发观战选择")
		if is_instance_valid(bp._invitation):
			var settled := w.settled_battle_ids.size()
			bp._invitation.confirmed.emit()
			await frames()
			check(bp.visible and bp._mode=="replay" and settled==w.settled_battle_ids.size(),"回放不重复结算")
			bp.close_panel()
			w.world_flags.erase("last_invitation_day")
			tm.set_paused(false)
			bp._consider_invitation(result)
			await frames()
			if is_instance_valid(bp._invitation):
				bp._invitation.canceled.emit()
			check(not tm.is_paused() and not bp.visible and w.settled_battle_ids.size()==settled,"跳过后恢复原有速度且奖励不变")
	else:
		var again: bool = sys.start_research("checkin_system")
		for i in 25:
			sys.on_main_tick()
		# 同一世界只能绑定一位在任宿主。升级投射门，在第二世界实际验证三选一。
		var bm := main.get_node("BuildingManager")
		if bm.get_world_capacity() < 2:
			gs.request_upgrade(bm.get_instance_by_building_id("main_temple").instance_id)
			gs.request_upgrade(bm.get_instance_by_building_id("projection_gate").instance_id)
		var second := WorldGenerator.generate(wm.get_definition("qingyun_world"), 930202, "journey_second", 1,
			{"competition": false, "corruption": false, "corruption_roll": false})
		wm.restore_state([second], [w], 3, "", 2)
		check(gs.request_accept_candidate(second.world_id), "连接第二世界")
		panels.open_host_select(second.world_id)
		var candidates: Array = sys.host_pool(second)
		var chosen: String = candidates.back()
		var eligible: int = panels.get_current_page().find_children("*","Button",true,false).filter(func(b):return b.text.begins_with("将系统投放给") and not b.disabled).size()
		panels._on_deploy_pressed(second.world_id,chosen)
		check(again and eligible == 3 and second.focus_host() != null and second.focus_host().character_id == chosen and second.known_people().size()==1 and w.focus_host() == h,"领取神器后明确三选一，切换宿主独立视野")
		check(sm.save_game() and sm.load_game() and wm.get_connected_world(second.world_id).focus_host().character_id == chosen and wm.get_connected_world(w.world_id).focus_host().character_id == h.character_id,"多宿主存档可恢复")
		sm.new_game(true)
		ui._tutorial.hide()
		tm.set_paused(true)
		w=wm.get_connected_worlds()[0]
		ai.debug_handler=answer
		ai.apply_settings({"enabled":true,"provider":"openai_direct","model":"fake","base_url":"http://127.0.0.1:8788/v1","api_key":"test-value"})
		panels.open_host_select(w.world_id)
		panels._on_deploy_pressed(w.world_id,"")
		h=w.focus_host()
		await frames()
		check(w.journey_events(h)[0].has("ai_narrative") and "一阵风起" in w.system_communications[0].text,"AI 绑定对白同步时间线和通讯")
		sim.advance_world_days(w.world_id,2)
		await frames()
		sim.advance_world_days(w.world_id,1)
		await frames()
		check(w.journey_events(h).any(func(e):return e.event_type=="host_intent"),"AI 选择行动并留下动机")
		ai.apply_settings({"enabled":false,"provider":"rule","api_key":""})
		ai.debug_handler = Callable()
	print("JOURNEY failures=",failed)
	quit(1 if failed else 0)
