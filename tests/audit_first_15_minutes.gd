extends SceneTree
## 固定世界与签到系统人格，比较一倍速 15 分钟内的经营路线。只计运行时间，不计读卡暂停。
const SEED := 930202
const SAVE := "user://audit_first_15_minutes.json"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var ok := true
	for route in ["放养", "援助", "经营", "扩张", "放手", "早夭", "冲关", "强攻", "固守"]:
		var main := load("res://scenes/main.tscn").instantiate() as Node
		var saves := main.get_node("SaveManager")
		saves.save_path = SAVE
		root.add_child(main)
		await process_frame
		main.get_node("AIServiceClient").apply_settings({"enabled": false, "provider": "rule"})
		saves.new_game(true)
		var clock := main.get_node("TickManager")
		clock.set_physics_process(false)
		var wm := main.get_node("WorldManager")
		var gs := main.get_node("GameState")
		var bm := main.get_node("BuildingManager")
		var sm := main.get_node("SystemManager")
		var aid := main.get_node("InterventionManager")
		var world := WorldGenerator.generate(wm.get_definition("qingyun_world"), SEED, "world_0001", 1,
			{"competition": false, "corruption": false, "corruption_roll": false})
		world.world_flags["first_bond"] = true
		world.world_flags["starter_world"] = true
		wm.restore_state([], [world], 2, "", 1)
		var system: SystemInstance = sm.get_idle_researched_systems()[0]
		system.personality = "温和引导型"
		system.affix_seed = SEED
		var id: String = sm.host_pool(world)[0]
		var host := world.get_character(id)
		gs.skip_onboarding()
		if not gs.request_deploy_system(system.system_id, world.world_id, id) or gs.faith != 30:
			push_error("首投失败")
			quit(1)
			return
		var first_return := -1
		var first_request := -1
		var strategies := {"冲关": "cultivate", "强攻": "attack", "固守": "defense"}
		var peak_day := -1
		var eligible_day := -1
		var training_count := 0
		var decisions := 1
		var last_choice := 0
		var longest_gap := 0
		var seen := {}
		var first_branch := -1
		var investment_options := {}
		var investment := main.get_node("UI/MainUI/CurrentGoal/VBox/Investment")
		var connected := false
		var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
		var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
		if route == "早夭":
			LifeSimulation.kill_character(world, host, "试炼", {"system_manager": sm})
		for t in range(1, int(900.0 / clock.tick_interval) + 1):
			var before := decisions
			clock.tick.emit()
			if gs.first_faith_return_done and first_return < 0:
				first_return = t
			var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
			if furnace == null and (gs.first_faith_return_done or not host.alive):
				if gs.request_build("faith_furnace"):
					decisions += 1
			elif furnace != null and furnace.level == 1 and bm.can_upgrade(furnace.instance_id):
				gs.request_upgrade(furnace.instance_id)
				decisions += 1
			if route == "经营" and bm.can_upgrade(temple.instance_id):
				gs.request_upgrade(temple.instance_id)
				decisions += 1
			if route in ["扩张", "早夭"] and not connected:
				if gate.level == 1 and bm.can_upgrade(gate.instance_id):
					if gs.request_upgrade(gate.instance_id):
						decisions += 1
				if gate.level > 1 and gs.faith >= wm.get_exploration_cost():
					if wm.get_candidate_world() == null:
						wm.explore_world()
						decisions += 1
					var candidate: WorldInstance = wm.get_candidate_world()
					if candidate != null:
						connected = wm.accept_candidate(candidate.world_id)
						decisions += int(connected)
			if route == "早夭" and connected and not sm.has_deployed_system():
				if not sm.get_idle_researched_systems().is_empty():
					if gs.request_deploy_system(sm.get_idle_researched_systems()[0].system_id, wm.get_connected_worlds()[1].world_id, ""):
						decisions += 1
				elif sm.can_start_research("checkin_system"):
					if sm.start_research("checkin_system"):
						decisions += 1
			if investment.visible and not investment_options.has(investment.text):
				investment_options[investment.text] = t
			for req in aid.get_host_requests("", true):
				if not req.has("item_id"):
					continue
				if req.request_type in ["rival", "journey", "breakthrough"] and first_branch < 0:
					first_branch = t
				var key := "%s/%s" % [req.world_id, req.request_id]
				if not seen.has(key):
					seen[key] = t
					longest_gap = maxi(longest_gap, t - last_choice)
					last_choice = t
				if first_request < 0:
					first_request = t
				if route in ["援助", "放手"]:
					gs.request_enter_world(req.world_id)
					if aid.respond_host_request(req.world_id, req.request_id, route == "援助").ok:
						decisions += 1
					gs.request_return_to_main_world()
			if strategies.has(route) and host.alive and aid.training_options(world, host).has(strategies[route]):
				if gs.request_enter_world(world.world_id):
					if aid.bless_host(world.world_id, id, strategies[route]).ok:
						training_count += 1
						decisions += 1
					gs.request_return_to_main_world()
			if eligible_day < 0 and host.ascension_eligible:
				eligible_day = t
			if peak_day < 0 and host.realm >= world.get_realm_limit():
				peak_day = t
			if decisions != before:
				longest_gap = maxi(longest_gap, t - last_choice)
				last_choice = t
			if t % 10 == 0:
				await process_frame
		longest_gap = maxi(longest_gap, int(900.0 / clock.tick_interval) - last_choice)
		if strategies.has(route) or route == "放养":
			var fighter := CombatantState.from_character(host, world, 0)
			print("[培养] %s 次数=%d 达上限日=%d 圆满日=%d 境界=%d 修为=%d 攻=%.1f 防=%.1f 战力=%d 剩余信仰=%d 最长间隔=%d秒" % [route, training_count, peak_day, eligible_day, host.realm, host.cultivation_progress, fighter.attack, fighter.defense, CombatPowerCalculator.get_total(host), gs.faith, longest_gap * clock.tick_interval])
			if strategies.has(route) and training_count == 0:
				ok = false
		print("  投资提示出现时辰=", investment_options)
		print("  首次分岔时辰=%d 脚本操作或来信最长间隔=%d秒（含末段，不含未点击的经营入口）" % [first_branch, longest_gap * clock.tick_interval])
		print("[15min] %s 首回流=%d 首请求=%d 信仰=%d 境界=%d 存活=%s 世界=%d 已投放=%s 请求数=%d 已执行选择=%d" % [route, first_return, first_request, gs.faith, host.realm, host.alive, wm.get_connected_count(), sm.has_deployed_system(), seen.size(), decisions])
		if route == "早夭":
			ok = ok and connected and sm.has_deployed_system()
		else:
			ok = ok and first_return > 0 and first_request > 0 and first_request * clock.tick_interval <= 180
		main.queue_free()
		await process_frame
	quit(0 if ok else 1)
