extends SceneTree
var main
var ui
var panels
var w
var hero
var sim
var failures := 0
func check(ok: bool,label: String):
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failures += 1
func _initialize():
	call_deferred("run")
func frames(n=4):
	for i in n:
		await process_frame
func scan(key):
	var regex := RegEx.create_from_string("[a-zA-Z]{3,}|[_{}]")
	for node in panels.find_children("*","Control",true,false):
		if node is Label or node is Button or node is RichTextLabel:
			var scan_text: String = node.get_parsed_text() if node is RichTextLabel else str(node.text)
			if node.is_visible_in_tree() and regex.search(scan_text):
				check(false,key+" "+scan_text.left(160))
func run():
	root.size=Vector2i(1280,720)
	main=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames()
	ui=main.get_node("UI/MainUI")
	ui._tutorial.hide()
	main.get_node("TickManager").set_physics_process(false)
	var sm=main.get_node("SaveManager")
	sm.save_path="user://test_v092.json"
	sm.new_game(true)
	main.get_node("GameState").complete_onboarding()
	main.get_node("TickManager").set_paused(true)
	ui._tutorial.hide()
	w=main.get_node("WorldManager").get_connected_worlds()[0]
	panels=ui.get_node("WorldPanels")
	sim=main.get_node("WorldSimulation")
	await frames()
	check(ui._shortcuts.visible and ui._shortcuts.get_global_rect().end.x <= root.size.x and ui._shortcuts.position.x > 1000,"主界面右侧快捷按钮")
	ui._shortcuts.get_node("host").pressed.emit()
	check(panels.get_current_panel()=="world_view" and not ui._shortcuts.visible,"直达宿主界面")
	panels._on_close_pressed()
	panels.open_host_select(w.world_id)
	panels._on_deploy_pressed(w.world_id,"")
	hero=w.focus_host()
	var ai = main.get_node("AIServiceClient")
	check(not ai._validate_response("/narrative",{"text":{"action_id":"foo"}}).ok and not ai._validate_response("/dialogue",{"reply":"{\"action_id\":\"attack\"}"}).ok,"拦截叙事中混入的后端对象")
	var wm = main.get_node("WorldManager")
	for def in wm.get_all_definitions():
		for stars in range(1,6):
			var copy := WorldGenerator.generate(def,23109,"fixture",stars)
			var runtime_def: WorldDefinition = wm.get_world_definition(copy)
			var actor: CharacterInstance = copy.characters[0]
			actor.realm=0
			actor.system_id="fixture"
			var cap := copy.get_realm_limit()
			var line: String = panels._cultivation_line(runtime_def,stars)
			sim.apply_cultivation(copy,actor,100000,"test",false,runtime_def,false)
			var ok := actor.realm==cap and line.ends_with(runtime_def.get_realm_name(cap)) and actor.ascension_eligible
			for n in range(8):
				ok = ok and ((runtime_def.get_realm_name(n) in line)==(n<=cap))
			actor.cultivation_progress=runtime_def.get_realm_required_progress(cap)-1
			var am = main.get_node("AscensionManager")
			ok = ok and not am._check_eligibility(copy,actor).checks.full_progress
			actor.cultivation_progress+=1
			ok = ok and am._check_eligibility(copy,actor).checks.full_progress
			check(ok,"%s %d星 境界预览、突破、飞升" % [def.display_name,stars])
	w.world_flags.last_invitation_day=2000
	sim.advance_world_days(w.world_id,85)
	await frames()
	print("TRAVEL ",w.regions.size()," / ",hero.visited_regions.size())
	check(hero.visited_regions.size()>5 and w.regions.size()>5,"连续发现新地点")
	check(sm.save_game() and sm.load_game(),"存档可重载")
	w=wm.get_connected_worlds()[0]
	hero=w.focus_host()
	var ok := true
	for r in w.regions:
		ok = ok and not HostBehavior.find_path(w,hero.location_id,r.region_id).is_empty()
		for link in r.connections:
			ok = ok and HostBehavior.are_regions_adjacent(w,link,r.region_id)
	check(ok and hero.visited_regions.size()>5,"重载后道路连通、足迹保留")
	var fixture := WorldInstance.from_dict(w.to_dict())
	var explorer := fixture.focus_host()
	for i in 65:
		explorer.visited_regions = fixture.regions.map(func(r):return r.region_id)
		fixture.grow_frontier(explorer)
	var cells := {}
	var titles := {}
	for r in fixture.regions:
		cells[WorldInstance.map_cell(r)] = true
		titles[r.name]=true
	check(cells.size()==54 and titles.size()==54 and fixture.regions.size()==54,"全图容量、坐标和地名唯一")
	panels.open_world_view(w.world_id)
	await frames()
	panels.find_child("ExpandMap",true,false).pressed.emit()
	await frames()
	var atlas=panels.find_child("Atlas",true,false)
	check(atlas!=null and panels.get_current_panel()=="atlas","放大镜打开全图")
	atlas.region_clicked.emit(hero.location_id)
	await frames()
	check(panels.get_current_panel()=="atlas" and panels._selected_region_id==hero.location_id,"全图点选不退出")
	panels._on_close_pressed()
	check(panels.get_current_panel()=="world_view","全图关闭后恢复小地图")
	var battle = panels._get_battle_panel()
	check(SkillDefinition.get_status_config("missing").is_empty() and "毒" in battle._view._status_text({"active_status_effects":[{"id":"poison","stacks":2}]}),"状态图标读取中毒层数，兼容未知状态")
	var before := [hero.health,w.battle_history.size(),w.settled_battle_ids.size(),main.get_node("GameState").faith]
	var finishers := {}
	for school in ["mage","body","sword","poison"]:
		check(battle.practice(w,hero,school),"镜中切磋 "+school)
		var duel: CombatSimulation = battle._replay_sim
		var rec: Dictionary = battle._record
		var casters := {}
		for act in rec.actions:
			if act.type=="cast_execute":
				casters[act.actor_id]=true
				if act.skill_id in CombatantState.FINISHERS:
					finishers[act.skill_id]=true
		check(casters.size()==2,"双方均实际出招")
		for i in range(22):
			duel.step()
		var resumed := CombatSimulation.from_state(duel.serialize_state())
		resumed.run_to_end()
		battle._skip_battle()
		check(duel.result.final_hp==rec.final_result.final_hp and resumed.result.final_hp==duel.result.final_hp, "跳过、回放、断点续战一致")
		battle.close_panel()
	print("ULTIMATES ",finishers.keys())
	check(not finishers.is_empty(),"蓄势后触发绝招")
	check(before==[hero.health,w.battle_history.size(),w.settled_battle_ids.size(),main.get_node("GameState").faith],"镜像不影响人物和结算")
	IntelManager.ensure_world_intel(w)["deep_unlocked"]=true
	IntelManager.refresh_world_intel(w)
	for key in ["world_view","world_intel","world_ending","world_pollution","character_profile","event_timeline","system_communication","quest_editor","relationship_graph","gate","lab","observatory","artifact_collection","ascension_platform","ascended_list","training_arena","divine_barrier","celestial_treasury"]:
		panels.call("open_"+key,w.world_id) if key in ["world_view","world_intel","world_ending","world_pollution","character_profile","event_timeline","system_communication","quest_editor","relationship_graph"] else panels.call("open_"+key)
		await frames(2)
		scan(key)
	print("V092 failures=",failures)
	quit(1 if failures else 0)
