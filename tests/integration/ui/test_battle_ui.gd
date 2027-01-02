extends "res://tests/fixtures/bound_host.gd"

func test_battle_panel_layout_is_scene_authored() -> void:
	var battle: Control = main.get_node("BattleLayer/BattlePanel")
	assert_eq(battle.scene_file_path, "res://scripts/ui/battle_panel.tscn", "战斗面板应由固定场景提供布局")
	for control_name in ["BattleTopBar", "BattlePauseButton", "BattleSkipButton", "BattleFollowOption",
		"BattleLeftPanel", "BattleRightPanel"]:
		assert_true(battle.get_node_or_null("%" + control_name) != null, "战斗场景应提供 %" + control_name)
	assert_true(battle.get_node_or_null("%BattleResultPanel") is BattleResultCard, "战果区应装配独立战果卡场景")

func test_battle_result_and_fighter_cards_are_scene_authored_components() -> void:
	assert_true(ResourceLoader.exists("res://scripts/ui/battle_result.tscn"), "战果卡应为独立场景")
	assert_true(ResourceLoader.exists("res://scripts/ui/fighter_card.tscn"), "参战者卡应为独立场景")
	if not ResourceLoader.exists("res://scripts/ui/battle_result.tscn") or not ResourceLoader.exists("res://scripts/ui/fighter_card.tscn"):
		return
	var result_card: Control = load("res://scripts/ui/battle_result.tscn").instantiate()
	assert_true(result_card.get_node_or_null("%BattleResultTitle") is Label, "战果卡固定提供标题")
	assert_true(result_card.get_node_or_null("%BattleResultSummary") is Label, "战果卡固定提供摘要")
	assert_true(result_card.get_node_or_null("%BattleResultDetails") is RichTextLabel, "战果卡固定提供详情")
	assert_true(result_card.get_node_or_null("%BattleReplayButton") is Button, "战果卡固定提供回放入口")
	assert_true(result_card.get_node_or_null("%BattleResultCloseButton") is Button, "战果卡固定提供关闭入口")
	result_card.free()
	var fighter_card: Control = load("res://scripts/ui/fighter_card.tscn").instantiate()
	assert_true(fighter_card.get_node_or_null("%PortraitSlot") is Control, "参战者卡固定提供立绘槽")
	assert_true(fighter_card.get_node_or_null("%SelectButton") is Button, "参战者卡固定提供选择按钮")
	assert_true(fighter_card.get_node_or_null("%ValueLabel") is Label, "参战者卡固定提供实时数值")
	fighter_card.free()

func test_encounter_stage_uses_fixed_scene_and_advances_story_controls() -> void:
	assert_true(ResourceLoader.exists("res://ui/encounter_stage.tscn"), "剧情演出应保存为可预览场景")
	if not ResourceLoader.exists("res://ui/encounter_stage.tscn"):
		return
	var stage: Control = load("res://ui/encounter_stage.tscn").instantiate()
	var panel: Control = main.get_node("BattleLayer/BattlePanel")
	panel.add_child(stage)
	for control_name in ["Vista", "Shade", "PortraitLeftSlot", "PortraitRightSlot", "Caption",
		"DialoguePanel", "SpeakerLabel", "LineLabel", "CounterLabel", "PreviousButton",
		"SkipButton", "NextButton", "ReturnButton", "RewriteButton"]:
		assert_true(stage.get_node_or_null("%" + control_name) != null,
			"剧情演出应由固定场景提供 %" + control_name)
	var opponent: CharacterInstance = null
	for raw in world.characters:
		if raw is CharacterInstance and raw != host:
			opponent = raw
			break
	assert_true(opponent != null)
	if opponent == null:
		stage.queue_free()
		return
	var scene: Dictionary = {
		"day": int(world.world_time), "place": "山门外", "title": "寒松问剑",
		"cast": [host.character_id, opponent.character_id],
		"names": [host.name, opponent.name],
		"lines": [[0, "今日特来请教。"], [1, "请。"], [0, "承让。"]],
	}
	var finished_events: Array = []
	stage.finished.connect(func(watch: bool) -> void: finished_events.append(watch))
	stage.setup(world, scene, true)
	var line_label: Label = stage.get_node("%LineLabel")
	var counter: Label = stage.get_node("%CounterLabel")
	assert_true(line_label.text.contains("今日特来请教"))
	assert_true(counter.text.contains("第 1 句"))
	(stage.get_node("%NextButton") as Button).pressed.emit()
	(stage.get_node("%NextButton") as Button).pressed.emit()
	assert_true(counter.text.contains("第 2 句"), "固定下一句按钮应推进剧情页")
	(stage.get_node("%SkipButton") as Button).pressed.emit()
	assert_eq(finished_events, [true], "观看剧情跳过只结束一次并保留观看意图")
	stage.queue_free()

func test_story_tip_stays_inside_current_world_session() -> void:
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	var opponent: CharacterInstance = null
	for raw in world.characters:
		if raw is CharacterInstance and raw != host and raw.alive:
			opponent = raw
			break
	assert_true(opponent != null, "夹具应提供剧情对手")
	if opponent == null:
		return
	var scene: Dictionary = {
		"day": int(world.world_time), "place": "山门外", "title": "松风问剑",
		"cast": [host.character_id, opponent.character_id],
		"names": [host.name, opponent.name],
		"lines": [[0, "今日特来请教。"], [1, "请。"], [0, "承让。"]],
	}
	var info: Dictionary = {
		"world_id": WORLD_ID, "battle_id": "story_session_guard", "participants": [],
		"source": {"type": "spar", "encounter": "story", "scene": scene}, "result": {},
	}
	session.return_to_main_world()
	await tree.process_frame
	panel._consider_invitation(info)
	await tree.process_frame
	assert_true(main.get_node_or_null("BattleLayer/EncounterTip") == null,
		"主世界不得弹出投射世界的剧情入口")
	assert_true(session.enter_world(WORLD_ID), "应可重新进入剧情所属世界")
	await tree.process_frame
	panel._consider_invitation(info)
	await tree.process_frame
	assert_true(main.get_node_or_null("BattleLayer/EncounterTip") != null,
		"进入剧情所属世界后才显示剧情入口")
	session.return_to_main_world()
	await tree.process_frame
	assert_true(main.get_node_or_null("BattleLayer/EncounterTip") == null,
		"离开剧情世界后应立即收起剧情入口")

func test_ascension_ritual_and_result_shell_are_scene_authored() -> void:
	var ritual: Control = main.get_node("UI/AscensionRitual")
	assert_eq(ritual.scene_file_path, "res://scripts/ui/ascension_ritual.tscn", "接引仪式应保存为可直接预览的场景")

func test_ritual_shows_snapshot_and_closes_once() -> void:
	var ritual: Control = main.get_node("UI/AscensionRitual")
	var ascended := AscendedCharacter.new()
	ascended.ascended_id = "asc_test_ritual"
	ascended.name = "测试飞升者"
	ascended.origin_world_name = "青云界"
	ascended.original_realm_name = "金丹"
	ascended.original_system_id = "sys_test"
	ascended.combat_school = "sword"
	ascended.ascension_rank = "S"
	ascended.ascension_title = "S级飞升者"
	ascended.parting_words = "此去珍重"
	var finished_events: Array = []
	ritual.finished.connect(func() -> void: finished_events.append(true))
	ritual.play(ascended)
	assert_true(ritual.visible and ritual.is_playing())
	assert_eq(ritual.get_playing_ascended_id(), "asc_test_ritual")
	var body: Label = ritual.get_node("%BodyLabel")
	assert_true(body.text.contains("测试飞升者") and body.text.contains("此去珍重"), "仪式显示飞升快照")
	ritual.close()
	ritual.close()
	assert_false(ritual.visible)
	assert_eq(finished_events.size(), 1, "重复关闭只完成一次")

func test_battle_presenter_waits_for_a_full_timestep_before_advancing_manager() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77121, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_live(combat, world, bid), "播放器应绑定真实延迟战斗")
	var before: int = int(world.active_battle.get("step_index", -1))
	presenter.advance(0.19)
	assert_eq(int(world.active_battle.get("step_index", -2)), before,
		"不足一个固定步长时不能触发管理器的保底一步")
	var result: Dictionary = presenter.advance(0.02)
	assert_true(bool(result.get("advanced", false)), "累计满一步应报告本次推进")
	assert_eq(int(world.active_battle.get("step_index", -3)), before + 1,
		"跨过步长阈值后只推进一个固定步")

func test_battle_presenter_pause_freezes_and_speed_scales_fixed_steps() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77122, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_live(combat, world, bid))
	presenter.set_paused(true)
	var before: int = int(world.active_battle.get("step_index", -1))
	var paused_result: Dictionary = presenter.advance(10.0)
	assert_false(bool(paused_result.get("advanced", true)), "暂停时即使经过很久也不得推进")
	assert_eq(int(world.active_battle.get("step_index", -2)), before, "暂停时模拟步数保持")
	presenter.set_speed(4)
	presenter.set_paused(false)
	var fast_result: Dictionary = presenter.advance(0.13)
	assert_true(bool(fast_result.get("advanced", false)))
	assert_eq(int(world.active_battle.get("step_index", -3)), before + 2,
		"4× 下 0.13 秒只累计两个完整 0.2 秒步长并推进两步")

func test_battle_presenter_skip_uses_manager_and_settles_once() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77123, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_live(combat, world, bid))
	var skipped: Dictionary = presenter.skip()
	assert_true(bool(skipped.get("finished", false)), "跳过应由管理器运行到结束")
	assert_eq(world.battle_history.size(), 1, "跳过只产生一份正式战报")
	assert_eq(world.settled_battle_ids.count("settle_" + bid), 1, "跳过只登记一次结算 ID")
	assert_true(world.active_battle.is_empty(), "跳过完成后不再保留进行中战斗")

func test_invasion_presenter_steps_through_manager_and_settles_once() -> void:
	var started: Dictionary = _start_defense_battle()
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var invasion: Node = main.get_node("InvasionManager")
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_invasion(invasion, bid), "播放器应绑定真实神域防守")
	var simulation: CombatSimulation = invasion.get_active_simulation(bid)
	assert_true(simulation != null)
	if simulation == null:
		return
	var step_seconds: float = simulation.timestep
	var before: int = simulation.step_index
	var partial: Dictionary = presenter.advance(step_seconds * 0.5)
	assert_false(bool(partial.get("advanced", true)), "防守战不足一步不得推进")
	assert_eq(simulation.step_index, before, "防守战零步时不得触发管理器保底一步")
	var finished: Dictionary = {}
	for _attempt in range(1000):
		finished = presenter.advance(step_seconds * 10.0)
		if bool(finished.get("finished", false)):
			break
	assert_true(bool(finished.get("finished", false)), "防守战应通过管理器推进到结束")
	assert_true(not (finished.get("record", {}) as Dictionary).is_empty(), "结束后应提供正式防守战报")
	assert_true(invasion.get_active_battle_ids().is_empty(), "结算后移除进行中防守")
	assert_true(str(invasion.get_campaign_state("void_scout")) in ["victory", "defeat"])
	var faith_after: int = int(main.get_node("GameState").faith)
	var barrier_after: int = int(invasion.get_barrier_state().get("current_hp", 0))
	var attempts_after: int = int(invasion.get_campaign("void_scout").get("attempts", 0))
	var repeated: Dictionary = presenter.advance(step_seconds * 10.0)
	assert_true(bool(repeated.get("finished", false)), "已结束的播放器继续查询仍返回同一完成态")
	presenter.skip()
	assert_eq(int(main.get_node("GameState").faith), faith_after, "重复推进不得再次发奖")
	assert_eq(int(invasion.get_barrier_state().get("current_hp", 0)), barrier_after, "重复推进不得再次改结界")
	assert_eq(int(invasion.get_campaign("void_scout").get("attempts", 0)), attempts_after, "重复推进不得新增防守次数")

func test_invasion_presenter_skip_uses_manager_end_and_settles_once() -> void:
	var started: Dictionary = _start_defense_battle()
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var invasion: Node = main.get_node("InvasionManager")
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_invasion(invasion, bid))
	var skipped: Dictionary = presenter.skip()
	assert_true(bool(skipped.get("finished", false)), "防守跳过应运行到结束")
	assert_true(not (skipped.get("record", {}) as Dictionary).is_empty(), "防守跳过应返回正式战报")
	assert_eq(str(skipped.get("settlement_id", "")), "inv_settle:" + bid, "防守跳过由入侵管理器结算")
	assert_true(invasion.get_active_battle_ids().is_empty(), "跳过结束后移除进行中防守")
	var faith_after: int = int(main.get_node("GameState").faith)
	var attempts_after: int = int(invasion.get_campaign("void_scout").get("attempts", 0))
	presenter.skip()
	presenter.advance(10.0)
	assert_eq(int(main.get_node("GameState").faith), faith_after, "重复跳过与推进不重复发奖")
	assert_eq(int(invasion.get_campaign("void_scout").get("attempts", 0)), attempts_after, "重复跳过与推进不新增次数")

func test_replay_presenter_finishes_without_formal_settlement() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77124, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var first_presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(first_presenter.bind_live(combat, world, bid))
	first_presenter.skip()
	var record: Dictionary = combat.get_replay(world, bid)
	assert_true(str(record.get("record_type", "")) == "full", "夹具应保留完整战报供回放")
	var replay := CombatSimulation.from_state(record.get("initial_state", {}))
	replay.state = "running"
	replay.result = {}
	replay.settled = false
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_replay(replay), "播放器应绑定只读回放模拟")
	var history_before: int = world.battle_history.size()
	var settled_before: int = world.settled_battle_ids.size()
	var faith_before: int = int(main.get_node("GameState").faith)
	var finished: Dictionary = {}
	for _attempt in range(1000):
		finished = presenter.advance(replay.timestep * 10.0)
		if bool(finished.get("finished", false)):
			break
	assert_true(bool(finished.get("finished", false)), "回放应只读推进到结算演出结束")
	assert_eq(str(replay.result.get("outcome", "")), str(record.get("final_result", {}).get("outcome", "")),
		"回放结果与原始战斗记录一致")
	assert_eq(world.battle_history.size(), history_before, "回放不新增正式战报")
	assert_eq(world.settled_battle_ids.size(), settled_before, "回放不登记新的结算 ID")
	assert_eq(int(main.get_node("GameState").faith), faith_before, "回放不发放奖励")
	assert_true(world.active_battle.is_empty(), "回放不得重建正式进行中战斗")

func test_replay_presenter_skip_never_records_settlement() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77125, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var first_presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(first_presenter.bind_live(combat, world, bid))
	first_presenter.skip()
	var record: Dictionary = combat.get_replay(world, bid)
	var replay := CombatSimulation.from_state(record.get("initial_state", {}))
	replay.state = "running"
	replay.result = {}
	replay.settled = false
	var presenter = load("res://ui/presenters/battle_presenter.gd").new()
	assert_true(presenter.bind_replay(replay))
	var history_before: int = world.battle_history.size()
	var settled_before: int = world.settled_battle_ids.size()
	var skipped: Dictionary = presenter.skip()
	assert_true(bool(skipped.get("finished", false)), "回放跳过只结束只读模拟")
	assert_true(replay.state == "finished", "回放跳过应完成模拟演出")
	assert_eq(world.battle_history.size(), history_before, "回放跳过不新增战报")
	assert_eq(world.settled_battle_ids.size(), settled_before, "回放跳过不登记结算")

func test_battle_panel_skip_consumes_live_manager_settlement_once() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77126, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	assert_true(panel.open_live_battle(WORLD_ID, bid))
	panel._skip_battle()
	assert_true(panel.get_result_panel_visible(), "跳过应立即展示正式战果")
	assert_eq(world.battle_history.size(), 1, "面板跳过只写一份战报")
	assert_eq(world.settled_battle_ids.count("settle_" + bid), 1, "面板跳过只结算一次")
	assert_true(world.active_battle.is_empty())
	panel._skip_battle()
	assert_eq(world.battle_history.size(), 1, "重复跳过不新增战报")
	assert_eq(world.settled_battle_ids.count("settle_" + bid), 1, "重复跳过不重复结算")
	panel.close_panel()

func test_battle_panel_skip_consumes_invasion_settlement_once() -> void:
	var started: Dictionary = _start_defense_battle()
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var invasion: Node = main.get_node("InvasionManager")
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	assert_true(panel.open_invasion_battle(bid))
	panel._skip_battle()
	assert_true(panel.get_result_panel_visible(), "防守跳过应立即展示战果")
	var faith_after: int = int(main.get_node("GameState").faith)
	var attempts_after: int = int(invasion.get_campaign("void_scout").get("attempts", 0))
	assert_true(invasion.get_active_battle_ids().is_empty(), "防守面板跳过只结算一次并移除活动战斗")
	panel._skip_battle()
	assert_eq(int(main.get_node("GameState").faith), faith_after, "重复跳过不重复发放防守奖励")
	assert_eq(int(invasion.get_campaign("void_scout").get("attempts", 0)), attempts_after, "重复跳过不新增防守次数")
	panel.close_panel()

func test_battle_panel_watched_steps_match_background_from_same_snapshot() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77127, 0.05)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var reference := CombatSimulation.from_state(world.active_battle.duplicate(true))
	reference.run_to_end()
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	assert_true(panel.open_live_battle(WORLD_ID, bid))
	panel._set_speed(4)
	for _attempt in range(1000):
		panel._process(0.2)
		if panel.get_result_panel_visible():
			break
	assert_true(panel.get_result_panel_visible(), "完整观看应由管理器推进并展示结算")
	var record: Dictionary = combat.get_replay(world, bid)
	var final_result: Dictionary = record.get("final_result", {})
	assert_eq(str(final_result.get("outcome", "")), str(reference.result.get("outcome", "")), "观看与后台结果一致")
	assert_eq(final_result.get("final_hp", {}), reference.result.get("final_hp", {}), "观看与后台最终生命一致")
	assert_eq(world.battle_history.size(), 1, "观看完成只保留一份战报")
	assert_eq(world.settled_battle_ids.count("settle_" + bid), 1, "观看完成只结算一次")
	panel.close_panel()

func test_battle_finished_signal_then_same_frame_skip_shows_one_result() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77128, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	assert_true(panel.open_live_battle(WORLD_ID, bid))
	combat.run_active_battle_to_end(world, bid)
	assert_true(panel.get_result_panel_visible(), "后台完成信号应立即展示现有战果")
	panel._skip_battle()
	assert_eq(world.battle_history.size(), 1, "结束信号与跳过同帧只保留一份战报")
	assert_eq(world.settled_battle_ids.count("settle_" + bid), 1, "结束信号与跳过同帧只结算一次")
	panel.close_panel()
	assert_true(panel.open_live_battle(WORLD_ID, bid), "重新打开已结算战斗应读取既有结果")
	assert_true(panel.get_result_panel_visible(), "重新打开直接显示战果")
	assert_eq(world.battle_history.size(), 1, "查看旧战果不写入新战报")
	panel.close_panel()

func test_live_battle_resumes_after_save_and_matches_direct_end() -> void:
	var combat: Node = main.get_node("CombatManager")
	var started: Dictionary = _start_deferred_battle(combat, 77129, 0.2)
	var bid: String = str(started.get("battle_id", ""))
	if bid == "":
		return
	combat.step_active_battle(world, bid, 7)
	var saved_state: Dictionary = world.active_battle.duplicate(true)
	var expected_step: int = int(saved_state.get("step_index", -1))
	var reference := CombatSimulation.from_state(saved_state)
	reference.run_to_end()
	assert_true(saves.save_game(), "应保存进行中的普通战斗")
	assert_true(saves.load_game(), "应读回进行中的普通战斗")
	var loaded_world: WorldInstance = main.get_node("WorldManager").get_connected_world(WORLD_ID)
	assert_true(loaded_world != null)
	if loaded_world == null:
		return
	assert_eq(int(loaded_world.active_battle.get("step_index", -2)), expected_step, "读档保留续战快照步数")
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	assert_true(panel.open_live_battle(WORLD_ID, bid), "读档后可从原快照继续观战")
	panel._skip_battle()
	var record: Dictionary = combat.get_replay(loaded_world, bid)
	var final_result: Dictionary = record.get("final_result", {})
	assert_eq(str(final_result.get("outcome", "")), str(reference.result.get("outcome", "")), "续战与同快照直接结束胜负一致")
	assert_eq(final_result.get("final_hp", {}), reference.result.get("final_hp", {}), "续战与同快照直接结束生命一致")
	assert_eq(loaded_world.battle_history.size(), 1, "续战只生成一份战报")
	assert_eq(loaded_world.settled_battle_ids.count("settle_" + bid), 1, "续战只结算一次")
	panel.close_panel()

func _start_deferred_battle(combat: Node, seed_value: int, timestep: float) -> Dictionary:
	var opponent: CharacterInstance = null
	for raw in world.characters:
		if raw is CharacterInstance and raw != host and raw.alive and not raw.in_battle:
			opponent = raw
			break
	assert_true(opponent != null, "夹具应提供可参战对手")
	if opponent == null:
		return {}
	var started: Dictionary = combat.start_battle(world, [host.character_id], [opponent.character_id], {
		"defer_resolution": true,
		"seed": seed_value,
		"timestep": timestep,
		"source": {"type": "ui_test"},
	})
	assert_true(bool(started.get("ok", false)), "应创建真实延迟战斗：%s" % str(started))
	return started

func _start_defense_battle() -> Dictionary:
	var game_state: Node = main.get_node("GameState")
	var buildings: Node = main.get_node("BuildingManager")
	var ascensions: Node = main.get_node("AscensionManager")
	game_state.add_faith(1000000)
	game_state.mark_first_faith_return()
	var temple: BuildingInstance = buildings.get_instance_by_building_id("main_temple")
	if temple == null:
		buildings.build("main_temple")
		temple = buildings.get_instance_by_building_id("main_temple")
	if temple != null and temple.level < 2:
		buildings.upgrade(temple.instance_id)
	for building_id in ["ascension_platform", "training_arena", "divine_barrier"]:
		if buildings.get_instance_by_building_id(building_id) == null:
			var reason: String = buildings.get_build_block_reason(building_id)
			assert_eq(reason, "", "夹具应可建造 %s" % building_id)
			assert_true(buildings.build(building_id), "夹具应成功建造 %s" % building_id)
	host.alive = true
	host.demon_fallen = false
	host.corruption_stage = 0
	host.purification_state = "normal"
	host.system_suspended = false
	host.in_battle = false
	host.health = 100
	host.realm = world.get_realm_limit()
	host.cultivation_progress = world.get_realm_required_progress(host.realm)
	host.breakthrough_count = maxi(1, host.breakthrough_count)
	host.system_trust = 75
	# 新飞升规则：宿主必须是此界唯一的最高境界修行者——夹具把其他最高境界者降回次一境
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive and int(c.realm) >= world.get_realm_limit():
			c.realm = world.get_realm_limit() - 1
	if host.personality_traits.is_empty():
		host.personality_traits = {"ambition": 60, "discipline": 50, "warmth": 50, "bravery": 50, "integrity": 50, "system_reliance": 70}
	var invitation: Dictionary = ascensions.invite_host(WORLD_ID, host.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	assert_true(bool(invitation.get("ok", false)), "夹具应能发出接引邀请：%s" % str(invitation))
	var ascended_result: Dictionary = ascensions.confirm_ascension(WORLD_ID, host.character_id)
	assert_true(bool(ascended_result.get("ok", false)), "夹具应能完成接引")
	var ascended: AscendedCharacter = ascended_result.get("ascended", null)
	assert_true(ascended != null)
	if ascended == null:
		return {}
	assert_true(bool(ascensions.set_formation("balanced", {"front": ascended.ascended_id, "mid": "", "rear": ""}).get("ok", false)))
	var invasion: Node = main.get_node("InvasionManager")
	if str(invasion.get_campaign_state("void_scout")) == "locked":
		invasion._campaigns["void_scout"]["state"] = "warning"
	var prepared: Dictionary = invasion.begin_preparation("void_scout")
	assert_true(bool(prepared.get("ok", false)), "夹具应能进入防守备战：%s" % str(prepared))
	var started: Dictionary = invasion.start_defense("void_scout")
	assert_true(bool(started.get("ok", false)), "夹具应能开始神域防守：%s" % str(started))
	return started

func test_battle_panel_releases_all_nodes() -> void:
	var scene: PackedScene = load("res://scripts/ui/battle_panel.tscn")
	var before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var panel := scene.instantiate()
	panel.free()
	assert_eq(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), before)

func test_defeat_recap_distinguishes_barrier_from_fallen_defenders() -> void:
	var card := main.get_node("BattleLayer/BattlePanel/%BattleResultPanel")
	assert_true(card.has_method("bind_defense_review"))
	if not card.has_method("bind_defense_review"):
		return
	card.bind_defense_review({"outcome":"defeat", "failure_reason":"barrier_broken", "analysis":{"barrier_hp":0}})
	assert_true(card.summary_label.text.contains("结界"))
	assert_true(card.get_node("%AdjustDefense").visible)
	card.bind_defense_review({"outcome":"defeat", "failure_reason":"all_defenders_down"})
	assert_true(card.summary_label.text.contains("伤"))
	card.bind_defense_review({"outcome":"victory"})
	assert_false(card.get_node("%AdjustDefense").visible)

func test_defense_turning_points_only_name_actual_friendly_losses() -> void:
	var card := main.get_node("BattleLayer/BattlePanel/%BattleResultPanel")
	var record := {"combatants":[{"character_id":"a", "team_id":0, "name":"云舒"}, {"character_id":"b", "team_id":1, "name":"魔兵"}],
		"battle_log":[{"kind":"death", "character_id":"b", "time":1.0}, {"kind":"death", "character_id":"a", "time":2.5}, {"kind":"death", "character_id":"__barrier__", "time":5.0}]}
	assert_true(card.has_method("defense_timeline"))
	if not card.has_method("defense_timeline"):
		return
	var recap: String = card.defense_timeline(record)
	assert_true("云舒" in recap and "2.50" in recap and "结界" in recap)
	assert_false("魔兵" in recap or "__barrier__" in recap)
	assert_eq(card.defense_timeline({}), "")

func test_guard_escape_in_defeat_timeline_is_not_death() -> void:
	var card := main.get_node("BattleLayer/BattlePanel/%BattleResultPanel")
	var record := {"combatants":[{"character_id":"a", "team_id":0, "name":"云舒"}],
		"battle_log":[{"kind":"life_guard_triggered", "character_id":"a", "time":2.5}]}
	var line: String = card.defense_timeline(record)
	assert_true("云舒" in line and "护命" in line and "撤离" in line)
