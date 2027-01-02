
extends "res://tests/fixtures/bound_host.gd"

func test_early_request_delivers_paid_gift_once() -> void:
	simulation.advance_world_days(WORLD_ID, 12)
	var requests: Array = intervention.get_host_requests(WORLD_ID, true)
	assert_eq(requests.size(), 1)
	if requests.is_empty():
		return
	var req: Dictionary = requests[0]
	var item: String = req.item_id
	var before := host.get_item_count(item)
	var state := main.get_node("GameState")
	var cost: int = intervention.get_gift_item_def(item).faith_cost
	state.set_faith(cost - 1)
	assert_false(intervention.respond_host_request(WORLD_ID, req.request_id, true).ok)
	assert_eq(req.status, "open")
	state.set_faith(cost)
	assert_true(intervention.respond_host_request(WORLD_ID, req.request_id, true).ok)
	assert_eq(state.faith, 0)
	assert_eq(host.get_item_count(item), before + 1)
	assert_false(intervention.respond_host_request(WORLD_ID, req.request_id, true).ok)

func test_danger_request_allows_advice_instead_of_payment() -> void:
	host.health = 12
	simulation.advance_world_days(WORLD_ID, 1)
	var pending: Array = intervention.get_host_requests(WORLD_ID, true)
	assert_eq(pending.size(), 1)
	if pending.is_empty():
		return
	var req: Dictionary = pending[0]
	assert_eq(req.item_id, "healing_pill")
	var faith: int = main.get_node("GameState").faith
	assert_true(intervention.advise_request(WORLD_ID, req.request_id).ok)
	assert_eq(main.get_node("GameState").faith, faith)
	assert_eq(req.status, "advised")
	simulation.advance_world_days(WORLD_ID, 4)
	assert_true(req.has("outcome"))
	assert_eq(intervention.get_host_requests(WORLD_ID, true).size(), 0)

func test_hud_offers_a_way_back_to_pending_request() -> void:
	session.return_to_main_world()
	simulation.advance_world_days(WORLD_ID, 12)
	await tree.process_frame
	var ui := main.get_node("UI/MainUI")
	var notice := ui.get_node_or_null("HostNotice")
	assert_true(notice != null and notice.visible, "神域显示宿主来信")
	if notice == null:
		return
	assert_true(notice.get_node("Column/Title").text.contains(host.name))
	notice.get_node("Column/Choices/Open").pressed.emit()
	assert_true(session.is_in_world())
	assert_eq(ui.world_panels.get_current_panel(), "system_communication")

func test_lost_host_notice_preserves_history_and_opens_research() -> void:
	session.return_to_main_world()
	assert_true(LifeSimulation.kill_character(world, host, "试炼", {"system_manager": main.get_node("SystemManager")}))
	simulation.advance_world_days(WORLD_ID, 1)
	await tree.process_frame
	var ui := main.get_node("UI/MainUI")
	var notice := ui.get_node("HostNotice")
	assert_true(notice.visible, "命灯熄灭后展示补救路径")
	if not notice.visible:
		return
	assert_true(notice.get_node("Column/Title").text.contains(host.name))
	notice.get_node("Column/Actions/Research").pressed.emit()
	assert_eq(ui.world_panels.get_current_panel(), "lab")
	assert_true(main.get_node("SystemManager").get_system(host.system_id).is_lost_contact())

func test_rival_in_same_sect_opens_conflict_and_records_choice() -> void:
	var other: CharacterInstance = world.get_character(world.candidate_host_ids[1])
	host.faction_id = "test_sect"
	other.faction_id = host.faction_id
	RelationshipManager.apply_directed_delta(world, host.character_id, other.character_id, {"affection": -100, "hostility": 60})
	simulation.advance_world_days(WORLD_ID, 1)
	var pending: Array = intervention.get_host_requests(WORLD_ID, true)
	assert_eq(pending.size(), 1)
	if pending.is_empty():
		return
	var req: Dictionary = pending[0]
	assert_eq(req.request_type, "rival")
	var old: int = host.relations[other.character_id].affection
	assert_true(intervention.advise_request(WORLD_ID, req.request_id).ok)
	assert_true(host.relations[other.character_id].affection > old)
	assert_false(intervention.advise_request(WORLD_ID, req.request_id).ok)

func test_request_can_be_funded_from_hud_and_survives_loading() -> void:
	session.return_to_main_world()
	simulation.advance_world_days(WORLD_ID, 12)
	await tree.process_frame
	var notice := main.get_node("UI/MainUI/HostNotice")
	var fund := notice.get_node_or_null("Column/Actions/Fund")
	assert_true(fund != null, "显示带价格的直接援助按钮")
	if fund == null:
		return
	var state := main.get_node("GameState")
	var before: int = state.faith
	var req: Dictionary = intervention.get_host_requests(WORLD_ID, true)[0]
	fund.pressed.emit()
	assert_eq(req.status, "accepted")
	assert_eq(state.faith, before - int(intervention.get_gift_item_def(req.item_id).faith_cost))
	assert_false(session.is_in_world())
	assert_true(saves.save_game())
	assert_true(saves.load_game())
	assert_eq(intervention.get_host_requests(WORLD_ID, true).size(), 0)
	assert_eq(intervention.get_host_requests(WORLD_ID)[0].status, "accepted")

func test_expedition_uses_existing_exploration_and_cannot_repeat() -> void:
	world.world_time = host.system_bind_day + 31
	world.host_requests.append({"request_id":"old", "host_id":host.character_id, "status":"expired", "day":10, "item_id":"cultivation_pill", "request_type":"supplies"})
	host.cultivation_progress = 0
	host.health = 100
	simulation.advance_world_days(WORLD_ID, 1)
	var req: Dictionary = intervention.get_host_requests(WORLD_ID, true)[0]
	assert_eq(req.request_type, "journey")
	assert_true(intervention.has_method("encourage_exploration"))
	if not intervention.has_method("encourage_exploration"):
		return
	host.system_trust = 85
	var count := int(host.action_counters.get("explore", 0))
	assert_true(intervention.encourage_exploration(WORLD_ID, req.request_id).ok)
	assert_eq(int(host.action_counters.get("explore", 0)), count + 1)
	assert_false(intervention.encourage_exploration(WORLD_ID, req.request_id).ok)

func test_urgent_injury_pauses_once_and_later_restores_speed() -> void:
	session.return_to_main_world()
	var clock := main.get_node("TickManager")
	clock.set_speed(4)
	host.health = 12
	simulation.advance_world_days(WORLD_ID, 1)
	await tree.process_frame
	var notice := main.get_node("UI/MainUI/HostNotice")
	assert_true(clock.is_paused(), "重伤来信暂停")
	notice.get_node("Column/Choices/Later").pressed.emit()
	assert_false(clock.is_paused())
	assert_eq(clock.get_speed(), 4)

func test_investment_shortcut_targets_affordable_temple_without_auto_spend() -> void:
	session.return_to_main_world()
	var state := main.get_node("GameState")
	state.mark_first_faith_return()
	var bm := main.get_node("BuildingManager")
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	var before: int = state.faith
	var ui := main.get_node("UI/MainUI")
	await tree.process_frame
	var offer := ui.get_node_or_null("CurrentGoal/VBox/Investment")
	assert_true(offer != null and offer.visible)
	if offer == null:
		return
	assert_true(offer.text.contains("主神殿"))
	offer.pressed.emit()
	assert_eq(ui.controller.selected_instance_id, temple.instance_id)
	assert_eq(state.faith, before)
