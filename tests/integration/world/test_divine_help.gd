
extends "res://tests/fixtures/bound_host.gd"

func test_monthly_blessing_costs_once_and_changes_real_combat() -> void:
	var state := main.get_node("GameState")
	assert_true(intervention.has_method("bless_host"), "需要定期强化")
	if not intervention.has_method("bless_host"):
		return
	var old := CombatantState.from_character(host, world, 0)
	var power := CombatPowerCalculator.get_total(host)
	world.world_time = host.system_bind_day + 29
	assert_false(intervention.bless_host(WORLD_ID, host.character_id, "attack").ok)
	world.world_time += 1
	state.set_faith(19)
	assert_false(intervention.bless_host(WORLD_ID, host.character_id, "attack").ok)
	state.set_faith(60)
	assert_true(intervention.bless_host(WORLD_ID, host.character_id, "attack").ok)
	assert_false(intervention.bless_host(WORLD_ID, host.character_id, "cultivate").ok)
	assert_eq(state.faith, 40)
	assert_true(CombatPowerCalculator.get_total(host) > power)
	assert_true(CombatantState.from_character(host, world, 0).attack > old.attack)
	assert_true(saves.save_game())
	assert_true(saves.load_game())
	var restored: WorldInstance = main.get_node("WorldManager").get_connected_world(WORLD_ID)
	var hero := restored.focus_host()
	assert_false(intervention.bless_host(WORLD_ID, hero.character_id, "attack").ok)
	assert_true(CombatantState.from_character(hero, restored, 0).attack > old.attack)

func test_danger_waits_for_choice_and_spends_once() -> void:
	var combat := main.get_node("CombatManager")
	assert_true(combat.has_method("resolve_danger"), "死战须等待选择")
	if not combat.has_method("resolve_danger"):
		return
	combat.ask_before_danger = true
	var foe := world.get_character(world.candidate_host_ids[1])
	var state := main.get_node("GameState")
	state.set_faith(20)
	var start: Dictionary = combat.start_battle(world, [host.character_id], [foe.character_id], {"source": {"type": "death_encounter"}})
	assert_true(start.deferred)
	assert_true(host.alive)
	assert_false(combat.resolve_danger(world, start.battle_id, "leave").ok)
	assert_eq(state.faith, 20)
	var res: Dictionary = combat.resolve_danger(world, start.battle_id, "attack")
	assert_true(res.ok)
	assert_eq(state.faith, 5)
	assert_false(combat.resolve_danger(world, start.battle_id, "attack").ok)
	assert_eq(state.faith, 5)

func test_rescue_only_before_execution() -> void:
	var combat := main.get_node("CombatManager")
	combat.ask_before_danger = true
	var foe := world.get_character(world.candidate_host_ids[1])
	foe.realm = 9
	foe.personality_traits = {"ambition": 100, "bravery": 100}
	host.realm = 0
	host.health = 10
	var state := main.get_node("GameState")
	state.set_faith(100)
	var start: Dictionary = combat.start_battle(world, [host.character_id], [foe.character_id], {"source": {"type": "death_encounter"}, "seed": 42})
	var result: Dictionary = combat.resolve_danger(world, start.battle_id, "watch")
	assert_true(result.get("rescue", false), "将被斩杀应等待救援")
	if not result.get("rescue", false):
		return
	assert_true(host.alive)
	assert_true(saves.save_game())
	assert_true(saves.load_game())
	var restored: WorldInstance = main.get_node("WorldManager").get_connected_world(WORLD_ID)
	assert_true(combat.resolve_danger(restored, start.battle_id, "rescue").ok)
	assert_true(restored.focus_host().alive)
	assert_eq(state.faith, 20)
	assert_false(combat.resolve_danger(restored, start.battle_id, "rescue").ok)

func test_advance_stops_at_month_boundary_and_restores_pause() -> void:
	var clock := main.get_node("TickManager")
	world.world_time = host.system_bind_day + 29
	assert_true(clock.has_method("start_advance"), "须能推进至下一事件")
	if not clock.has_method("start_advance"):
		return
	var before: int = clock.tick_count
	assert_true(clock.start_advance())
	await tree.physics_frame
	await tree.physics_frame
	assert_eq(clock.tick_count, before + 1)
	assert_false(clock.advancing)
	assert_true(clock.is_paused())
	assert_false(clock.start_advance(1))

func test_training_panel_offers_quarterly_purification() -> void:
	world.world_time = host.system_bind_day + 90
	host.corruption_value = 40
	var panel := main.get_node_or_null("UI/MainUI/DivineHelp")
	assert_true(panel != null, "培养入口")
	if panel == null:
		return
	panel.open_training(world)
	var btn := panel.find_child("purify", true, false)
	assert_true(btn != null)
	if btn != null:
		btn.pressed.emit()
		assert_true(host.corruption_value < 40)
		assert_false(intervention.bless_host(WORLD_ID, host.character_id, "defense").ok)

func test_each_realm_can_ask_for_breakthrough() -> void:
	world.world_time = host.system_bind_day + 90
	for kind in ["supplies", "breakthrough"]:
		world.host_requests.append({"host_id": host.character_id, "day": 20, "item_id": "cultivation_pill", "status": "expired", "request_type": kind, "realm": 0})
	host.health = 100
	host.realm = 1
	host.relations.clear()
	host.cultivation_progress = main.get_node("WorldManager").get_world_definition(world).get_realm_required_progress(host.realm)
	intervention.check_host_needs(world)
	assert_eq(world.host_requests.back().request_type, "breakthrough")
	assert_eq(world.host_requests.back().get("realm"), 1)

func test_training_shortcut_offers_existing_quest() -> void:
	var panel := main.get_node("UI/MainUI/DivineHelp")
	panel.open_training(world)
	var btn := panel.find_child("cultivate_times", true, false)
	assert_true(btn != null, "可直接委托修炼")
	if btn != null:
		btn.pressed.emit()
		var messages: Array = intervention.get_communications(WORLD_ID)
		assert_true(messages.any(func(m): return m.get("kind") == "quest_publish"))

func test_bad_pending_danger_rejected_without_state_change() -> void:
	world.world_flags["danger"] = {"hero": host.character_id}
	var saved: bool = saves.save_game()
	world.world_flags.erase("danger")
	assert_false(saved, "不能写入无法继续的死战")
	assert_true(host.alive)

func test_exploration_uses_real_action_and_month() -> void:
	world.world_time = host.system_bind_day + 30
	host.health = 100
	var before := world.make_rng().state
	var res: Dictionary = intervention.bless_host(WORLD_ID, host.character_id, "explore")
	assert_true(res.ok, "当月可换一次探索")
	assert_true(world.make_rng().state != before)
	assert_false(intervention.bless_host(WORLD_ID, host.character_id, "defense").ok)

func test_paid_spar_is_nonlethal_and_uses_this_month() -> void:
	world.world_time = host.system_bind_day + 30
	host.health = 100
	var before := world.next_battle_seq
	var other := world.get_character(world.candidate_host_ids[1])
	host.location_id = other.location_id
	var result: Dictionary = intervention.bless_host(WORLD_ID, host.character_id, "spar")
	assert_true(result.ok, "应能发起切磋")
	assert_true(host.alive)
	assert_eq(world.next_battle_seq, before + 1)
	assert_false(intervention.bless_host(WORLD_ID, host.character_id, "spar").ok)

func test_world_panels_include_training_shortcut() -> void:
	var ui := main.get_node("UI/MainUI")
	ui.world_panels.open_system_communication(WORLD_ID, host.character_id)
	await tree.process_frame
	var btn: Node = ui.world_panels.find_child("TrainHost", true, false)
	assert_true(btn != null, "通讯页应能打开培养")
	if btn != null:
		btn.pressed.emit()
		assert_true(ui.get_node("DivineHelp").visible)

func test_pending_encounter_reserves_both_characters_until_retreat() -> void:
	var combat := main.get_node("CombatManager")
	combat.ask_before_danger = true
	var foe := world.get_character(world.candidate_host_ids[1])
	var start: Dictionary = combat.start_battle(world, [host.character_id], [foe.character_id], {"source": {"type": "death_encounter"}})
	assert_true(host.in_battle and foe.in_battle, "等待时双方不应继续行动")
	assert_eq(simulation.advance_world_days(WORLD_ID, 1), 0)
	assert_true(saves.save_game())
	assert_true(saves.load_game())
	var restored: WorldInstance = main.get_node("WorldManager").get_connected_world(WORLD_ID)
	assert_true(restored.focus_host().in_battle)
	assert_true(combat.resolve_danger(restored, start.battle_id, "leave").ok)
	assert_false(restored.focus_host().in_battle)
	assert_false(restored.get_character(foe.character_id).in_battle)

func test_faith_wait_can_target_exact_cost_and_stop() -> void:
	var panel := main.get_node("UI/MainUI/DivineHelp")
	var clock := main.get_node("TickManager")
	var state := main.get_node("GameState")
	state.set_faith(30)
	panel.open_training(world)
	var target: Node = panel.find_child("FaithTarget", true, false)
	assert_true(target != null, "可自选目标信仰")
	if target == null:
		return
	target.value = 31
	panel.find_child("wait", true, false).pressed.emit()
	assert_true(clock.advancing)
	state.set_faith(31)
	await tree.physics_frame
	await tree.physics_frame
	assert_false(clock.advancing)
	assert_true(clock.is_paused())

func test_peak_training_can_finish_but_not_overfill_ascension_progress() -> void:
	world.world_time = host.system_bind_day + 60
	host.realm = world.get_realm_limit()
	var required: int = main.get_node("WorldManager").get_world_definition(world).get_realm_required_progress(host.realm)
	host.cultivation_progress = required - 15
	var result: Dictionary = intervention.bless_host(WORLD_ID, host.character_id, "cultivate")
	assert_true(result.ok, "踏入最高境界后仍能补足圆满进度")
	assert_eq(host.cultivation_progress, required)
	world.world_time += 30
	assert_false(intervention.bless_host(WORLD_ID, host.character_id, "cultivate").ok)
