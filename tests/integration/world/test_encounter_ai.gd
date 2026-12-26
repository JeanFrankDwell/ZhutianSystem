extends "res://tests/fixtures/bound_host.gd"

const AIPresence := preload("res://scripts/world/ai_presence.gd")

var ai: Node

func _enable_mock_ai() -> void:
	ai = main.get_node("AIServiceClient")
	ai.debug_handler = Callable(self, "_transport")
	ai.apply_settings({
		"enabled": true, "provider": "mock", "base_url": "http://127.0.0.1:8799", "timeout_sec": 1.0,
		"max_concurrent_requests": 2, "max_queue_size": 32, "max_retries": 0, "budget_limit": 0,
		"allow_in_observation": true, "narrative_min_importance": 99999, "show_ai_source": false,
	})
	ai.reset_runtime_state()

func _first_legal(payload: Dictionary) -> String:
	for entry in payload.get("legal_actions", []):
		if typeof(entry) == TYPE_DICTIONARY:
			return str(entry.get("action_id", ""))
	return ""

func _transport(job: Dictionary) -> Dictionary:
	var endpoint := str(job.get("endpoint", ""))
	var payload: Dictionary = job.get("payload", {})
	if endpoint == "/flavor":
		if str(payload.get("mode", "")) == "battle":
			return {"ok": true, "code": 200, "body": {"text": "你这点修为也敢应战？|少说废话，手底下见真章。"}}
		return {"ok": true, "code": 200, "body": {"text": "【DEBUG风闻】"}}
	if endpoint == "/narrative":
		if str(payload.get("mode", "")) == "realm_log":
			return {"ok": true, "code": 200, "body": {"text": "【DEBUG纪事】" + str(payload.get("realm_name", "")) + "：这一日，山风穿堂，他听见丹田里有什么东西轻轻碎了又合上。"}}
		return {"ok": true, "code": 200, "body": {"text": "【DEBUG叙事】"}}
	if endpoint == "/memory/summarize":
		return {"ok": true, "code": 200, "body": {"summary": "【DEBUG摘要】"}}
	if endpoint == "/decision":
		return {"ok": true, "code": 200, "body": {"decision_id": str(payload.get("decision_id", "")), "action_id": _first_legal(payload), "reason": "debug", "dialogue": "debug"}}
	return {"ok": false, "error": "unknown_endpoint", "retryable": false}

func _wait_idle(max_frames: int = 60) -> void:
	for i in range(max_frames):
		await tree.process_frame
		var st: Dictionary = ai.get_status()
		if int(st.get("queue_size", 0)) == 0 and int(st.get("inflight", 0)) == 0:
			await tree.process_frame
			await tree.process_frame
			return

func _pick_other(exclude: CharacterInstance = null) -> CharacterInstance:
	for c in world.characters:
		if c is CharacterInstance and c != host and c != exclude and c.alive and not c.in_battle:
			return c
	return null

func _sim(source_type: String, other: CharacterInstance, seed_value: int = 5) -> CombatSimulation:
	var sim := CombatSimulation.new()
	sim.setup(world, [{"character_id": host.character_id, "team_id": 0}, {"character_id": other.character_id, "team_id": 1}], {"battle_id": "test_" + source_type, "seed": seed_value, "source": {"type": source_type}})
	return sim

func test_spar_disables_escape_and_death_battle_uses_composite_judgement() -> void:
	var other := _pick_other()
	assert_true(other != null, "需要一名对手")
	if other == null:
		return
	# 切磋：禁止逃跑
	var spar_sim := _sim("spar", other)
	assert_true(spar_sim.spar, "spar 类型识别为切磋")
	for cs in spar_sim.combatants:
		assert_false(cs.allow_escape, "切磋参战者禁止逃跑")
	var c0: CombatantState = spar_sim.combatants[0]
	c0.current_hp = maxi(1, int(c0.max_hp * 0.12))
	c0.decision_timer = 0.0
	c0.ai_state = "Idle"
	CombatAI.update(spar_sim, c0, 0.05)
	assert_true(c0.ai_state != "Retreat" and not c0.escaped, "切磋中低血也不会进入逃跑")
	var spar_esc: Dictionary = spar_sim.try_escape(c0)
	assert_false(bool(spar_esc.get("escaped", true)), "切磋 try_escape 必失败")
	assert_eq(str(spar_esc.get("reason", "")), "spar_no_escape")
	# 演武也按切磋处理
	var practice_sim := _sim("practice", other)
	assert_true(practice_sim.spar and not practice_sim.combatants[0].allow_escape, "演武同样禁止逃跑")
	# 死战：允许逃跑，但概率综合判定
	var weak_sim := _sim("death_encounter", other, 11)
	assert_false(weak_sim.spar, "death_encounter 是死战")
	var wc: CombatantState = weak_sim.combatants[0]
	var we: CombatantState = weak_sim.combatants[1]
	assert_true(wc.allow_escape, "死战允许尝试逃跑")
	wc.current_hp = maxi(1, int(wc.max_hp * 0.12))
	wc.move_speed = 60.0
	wc.realm = 0
	wc.combat_preferences["caution"] = 0.0
	we.realm = 4
	we.move_speed = 200.0
	we.current_hp = int(we.max_hp)
	var weak_chance: float = float(weak_sim.try_escape(wc).get("chance", 0.0))
	var strong_sim := _sim("death_encounter", other, 11)
	var sc: CombatantState = strong_sim.combatants[0]
	var se: CombatantState = strong_sim.combatants[1]
	sc.current_hp = maxi(1, int(sc.max_hp * 0.45))
	sc.move_speed = 220.0
	sc.realm = 4
	sc.combat_preferences["caution"] = 0.9
	se.realm = 1
	se.move_speed = 100.0
	se.current_hp = maxi(1, int(se.max_hp * 0.3))
	var strong_chance: float = float(strong_sim.try_escape(sc).get("chance", 0.0))
	assert_true(strong_chance > weak_chance + 0.25, "综合判定：状态好/速度快/境界高时逃生概率显著更高")
	assert_true(weak_chance >= 0.08 and strong_chance <= 0.92, "逃生概率有上下限")

func test_death_aftermath_spares_or_executes_and_records_event() -> void:
	var cm: Node = main.get_node("CombatManager")
	var winner := _pick_other()
	var loser := _pick_other(winner)
	assert_true(winner != null and loser != null, "需要两名 NPC 做胜负双方")
	if winner == null or loser == null:
		return
	var template: WorldDefinition = main.get_node("WorldManager").get_world_definition(world)
	# 性情仁厚 + 情谊深厚 → 饶恕
	winner.personality_traits = {"warmth": 10.0, "integrity": 10.0, "ambition": -5.0, "bravery": 0.0}
	RelationshipManager.apply_directed_delta(world, winner.character_id, loser.character_id, {"affection": 30, "trust": 10, "hostility": -20}, "")
	loser.health = 1
	var spare: Dictionary = cm._resolve_death_aftermath(world, winner, loser, {"source": {"type": "death_encounter", "encounter": "rival"}}, {}, "bt_after_spare", simulation._sim_ctx(), template)
	assert_eq(str(spare.get("disposition", "")), "spare", "仁厚且情谊深时应饶恕")
	assert_true(loser.alive, "饶恕后败者存活")
	var found_spare_event := false
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "battle_aftermath" and str(ev.get("state_changes", {}).get("disposition", "")) == "spare":
			found_spare_event = true
	assert_true(found_spare_event, "饶恕写入 battle_aftermath 事件")
	# 性情狠辣 + 旧怨深重 → 斩杀
	winner.personality_traits = {"warmth": -10.0, "integrity": -10.0, "ambition": 10.0, "bravery": 10.0}
	RelationshipManager.apply_directed_delta(world, winner.character_id, loser.character_id, {"hostility": 60, "affection": -30}, "")
	var exec_res: Dictionary = cm._resolve_death_aftermath(world, winner, loser, {"source": {"type": "death_encounter", "encounter": "rival"}}, {}, "bt_after_exec", simulation._sim_ctx(), template)
	assert_eq(str(exec_res.get("disposition", "")), "execute", "狠辣且旧怨深重时应斩杀")
	assert_false(loser.alive, "斩杀后败者死亡")
	var found_exec_event := false
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "battle_aftermath" and str(ev.get("state_changes", {}).get("disposition", "")) == "execute":
			found_exec_event = true
	assert_true(found_exec_event, "斩杀写入 battle_aftermath 事件")

func test_death_encounter_battle_settles_aftermath_event() -> void:
	var other := _pick_other()
	assert_true(other != null)
	if other == null:
		return
	var cm: Node = main.get_node("CombatManager")
	var found_seed := 0
	for sd in range(1, 80):
		var probe := CombatSimulation.new()
		probe.setup(world, [{"character_id": host.character_id, "team_id": 0}, {"character_id": other.character_id, "team_id": 1}], {"battle_id": "probe", "seed": sd, "world_id": world.world_id, "source": {"type": "death_encounter"}})
		probe.run_to_end()
		var res: Dictionary = probe.result
		if str(res.get("outcome", "")) == "victory" and not (res.get("dead", []) as Array).is_empty():
			found_seed = sd
			break
	assert_true(found_seed > 0, "找到产生倒地的死战种子")
	if found_seed == 0:
		return
	var info: Dictionary = cm.start_battle(world, [host.character_id], [other.character_id], {"seed": found_seed, "source": {"type": "death_encounter", "label": "死战", "encounter": "rival"}})
	assert_true(bool(info.get("ok", false)), "死战正常结算")
	var after_found := false
	var result_ev: Dictionary = {}
	for ev in world.event_history:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		if str(ev.get("event_type", "")) == "battle_aftermath":
			after_found = true
		if str(ev.get("event_type", "")) == "battle_result":
			result_ev = ev
	assert_true(after_found, "死战结算产生 battle_aftermath 处置事件")
	if not result_ev.is_empty():
		var afters = result_ev.get("state_changes", {}).get("aftermath", [])
		assert_true(typeof(afters) == TYPE_ARRAY and (afters as Array).size() >= 1, "battle_result 结算记录带 aftermath")
	var loser_id := str(info.get("result", {}).get("loser_id", ""))
	var loser: CharacterInstance = world.get_character(loser_id) if loser_id != "" else null
	if loser != null and after_found:
		var last_after: Dictionary = {}
		for ev in world.event_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "battle_aftermath":
				last_after = ev
		if last_after.get("state_changes", {}).get("disposition", "") == "execute":
			assert_false(loser.alive, "处置为斩杀时败者死亡")
		else:
			assert_true(loser.alive, "处置为饶恕时败者存活")

func test_encounter_actions_are_diverse_and_apply_effects() -> void:
	var battles := 0
	for entry in simulation.ENCOUNTER_ACTIONS:
		if str(entry.get("action_id", "")) in ["duel", "rival"]:
			battles += 1
	assert_true(simulation.ENCOUNTER_ACTIONS.size() >= 10, "际遇类型至少 10 种")
	assert_true(battles <= 2, "对战只占少数")
	var other := _pick_other()
	if other == null:
		assert_true(false, "需要一名同地人物")
		return
	other.location_id = host.location_id
	RelationshipManager.apply_directed_delta(world, host.character_id, other.character_id, {"affection": 12, "trust": 8}, "")
	for action in ["dao_discussion", "herb_gathering", "market_deal", "reunion", "ruin_explore", "heal_villager"]:
		var before: int = world.event_history.size()
		simulation._execute_encounter(world, host, action)
		assert_true(world.event_history.size() > before, "际遇产生事件：" + action)
		var last: Dictionary = world.event_history[world.event_history.size() - 1]
		assert_eq(str(last.get("event_type", "")), "host_encounter")
		assert_eq(str(last.get("state_changes", {}).get("encounter", "")), action, "按所选际遇记账：" + action)
	assert_true(host.alive, "非对战际遇不会致宿主死亡")

func test_battle_banter_ai_updates_event_and_scene() -> void:
	_enable_mock_ai()
	var other: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive and not c.in_battle and absi(int(c.realm) - int(host.realm)) <= 1:
			other = c
			break
	assert_true(other != null)
	if other == null:
		return
	other.location_id = host.location_id
	var before: int = world.event_history.size()
	simulation._execute_encounter(world, host, "duel")
	await _wait_idle()
	assert_true(world.event_history.size() > before, "切磋记录事件")
	var ev: Dictionary = {}
	for i in range(world.event_history.size() - 1, -1, -1):
		var e = world.event_history[i]
		if typeof(e) == TYPE_DICTIONARY and str(e.get("event_type", "")) == "host_encounter" and str(e.get("state_changes", {}).get("encounter", "")) == "duel":
			ev = e
			break
	assert_false(ev.is_empty(), "找到切磋事件")
	assert_true(str(ev.get("ai_narrative", "")).contains("你这点修为也敢应战"), "AI 对白写入事件叙事（对手台词）")
	assert_true(str(ev.get("ai_narrative", "")).contains("少说废话"), "AI 对白写入事件叙事（宿主台词）")
	world.battle_history.append({"battle_id": "bt_story_test", "source": {"type": "death_encounter", "encounter": "story", "scene": {"title": "夜半药香", "place": "青石村", "lines": []}}})
	simulation._receive_battle_banter({"text": "甲句|乙句"}, {"world_id": WORLD_ID, "host_id": host.character_id, "other_id": other.character_id, "kind_label": "死战", "event_id": "", "battle_id": "bt_story_test"})
	var rec: Dictionary = world.battle_history[world.battle_history.size() - 1]
	var lines: Array = rec.get("source", {}).get("scene", {}).get("lines", [])
	assert_true(lines.size() == 3 and str(lines[1][1]) == "甲句" and str(lines[2][1]) == "乙句", "AI 对白注入剧情战场景")

func test_realm_breakthrough_generates_ai_realm_log() -> void:
	_enable_mock_ai()
	var template: WorldDefinition = main.get_node("WorldManager").get_world_definition(world)
	host.realm = 0
	host.cultivation_progress = template.get_realm_required_progress(0) - 1
	simulation.apply_cultivation(world, host, 5, "test_breakthrough", true, template)
	assert_true(int(host.realm) >= 1, "已突破一个大境界")
	await _wait_idle()
	var logs: Array = AIPresence.get_realm_logs(world, host.character_id)
	assert_true(not logs.is_empty(), "突破大境界生成 AI 境界纪事")
	if not logs.is_empty():
		var entry: Dictionary = logs[logs.size() - 1]
		assert_eq(int(entry.get("realm", -1)), int(host.realm))
		assert_true(str(entry.get("text", "")).contains("【DEBUG纪事】"))

func test_world_intel_reports_worldwide_cultivator_population() -> void:
	var basic: Dictionary = IntelManager.get_basic_info(world)
	var summary: Dictionary = basic.get("public_cultivation_summary", {})
	assert_true(int(summary.get("world_cultivators", 0)) > int(summary.get("total_alive", 0)), "全界修士远多于名册在册人物")
	# 星级越高，全界修士越多（几何级差）
	var totals: Array = []
	for star in range(1, 6):
		var probe := WorldInstance.from_dict(world.to_dict())
		probe.stars = star
		var ps: Dictionary = IntelManager._cultivation_summary(probe)
		totals.append(int(ps.get("world_cultivators", 0)))
	for i in range(1, totals.size()):
		assert_true(int(totals[i]) > int(totals[i - 1]), "星级更高的世界全界修士更多")
	assert_true(int(totals[4]) >= int(totals[0]) * 10, "5 星世界修士数量远高于 1 星世界")
	var wbc: Dictionary = summary.get("world_by_realm", {})
	var total := 0
	for k in wbc.keys():
		total += int(wbc[k])
	assert_eq(total, int(summary.get("world_cultivators", 0)), "境界分档合计等于全界修士")
	var presenter = load("res://ui/presenters/world_intel_presenter.gd").new(main.get_node("WorldManager"))
	var view: Dictionary = presenter.intel_view(WORLD_ID)
	var line := str(view.get("public_line", ""))
	assert_true(line.contains("全界修士约"), "情报公开修炼概况展示全界修士规模")
	assert_true(line.contains("名册在册"), "同时说明名册在册（重点人物）人数")

func test_battle_cooldown_prevents_new_battles_and_popups() -> void:
	var other := _pick_other()
	assert_true(other != null)
	if other == null:
		return
	other.location_id = host.location_id
	world.world_flags["last_battle_day"] = int(world.world_time)
	var battles_before: int = world.battle_history.size()
	simulation._execute_encounter(world, host, "duel")
	assert_eq(world.battle_history.size(), battles_before, "战斗后 90 天内不再触发对战际遇")
	var last: Dictionary = world.event_history[world.event_history.size() - 1]
	assert_eq(str(last.get("state_changes", {}).get("encounter", "")), "dao_discussion", "冷却中的对战际遇改为非对战际遇")
	world.world_flags["drama_due_" + host.character_id] = 0
	assert_false(simulation._story_clock(world, host), "战斗后 90 天内剧情战也暂停")
	# 战斗面板弹窗 90 天冷却
	var battle: Node = main.get_node("BattleLayer/BattlePanel")
	world.world_flags["last_battle_popup_day"] = int(world.world_time)
	assert_true(battle._battle_popup_cooling(world), "刚弹过战斗后 90 天内不再弹战斗邀约")
	world.world_flags["last_battle_popup_day"] = int(world.world_time) - 89
	assert_true(battle._battle_popup_cooling(world), "第 89 天仍在冷却中")
	world.world_flags["last_battle_popup_day"] = int(world.world_time) - 90
	world.world_flags.erase("last_invitation_day")
	assert_false(battle._battle_popup_cooling(world), "满 90 天后恢复弹窗资格")

func test_death_aftermath_scene_is_galgame_dialogue() -> void:
	var cm: Node = main.get_node("CombatManager")
	var winner := _pick_other()
	assert_true(winner != null)
	if winner == null:
		return
	winner.personality_traits = {"warmth": 10.0, "integrity": 10.0, "ambition": -5.0, "bravery": 0.0}
	RelationshipManager.apply_directed_delta(world, winner.character_id, host.character_id, {"affection": 30, "trust": 10, "hostility": -20}, "")
	host.health = 1
	var tmpl: WorldDefinition = main.get_node("WorldManager").get_world_definition(world)
	var entry: Dictionary = cm._resolve_death_aftermath(world, winner, host, {"source": {"type": "death_encounter", "encounter": "rival"}}, {}, "bt_galgame_spare", simulation._sim_ctx(), tmpl)
	var scene = entry.get("scene", {})
	assert_true(typeof(scene) == TYPE_DICTIONARY and not (scene as Dictionary).is_empty(), "死战处置生成 galgame 对话场景")
	if typeof(scene) == TYPE_DICTIONARY:
		assert_eq(str(scene.get("title", "")), "死战 · 处置")
		assert_eq(str(scene.get("image", "")), "encounters/rival.png", "死战处置对话使用 rival 配图")
		assert_eq(scene.get("cast", []), [winner.character_id, host.character_id], "对话双方：胜者在左、败者在右")
		var lines: Array = scene.get("lines", [])
		assert_true(lines.size() >= 4, "处置对话有多句台词")
		assert_eq(int(lines[1][0]), 0, "第二句由胜者说出")
		assert_eq(int(lines[2][0]), 1, "第三句由败者说出")
		assert_true(str(lines[1][1]).contains("你走吧") or str(lines[3][1]).contains("留了"), "饶恕分支台词正确")
	# 战斗面板能从战报里认出宿主的处置对话
	var battle: Node = main.get_node("BattleLayer/BattlePanel")
	var fake_info: Dictionary = {"record": {"aftermath": [entry]}}
	assert_false(battle._aftermath_entry_for_host(world, fake_info).is_empty(), "宿主参与的处置可被弹窗识别")
	var npc_info: Dictionary = {"record": {"aftermath": [{"winner_id": "npc_x", "loser_id": "npc_y", "scene": scene}]}}
	assert_true(battle._aftermath_entry_for_host(world, npc_info).is_empty(), "与宿主无关的处置不弹窗")

func test_encounter_popup_eligibility_and_cooldown() -> void:
	var battle: Node = main.get_node("BattleLayer/BattlePanel")
	var ev: Dictionary = {"event_type": "host_encounter", "world_id": WORLD_ID, "world_time": world.world_time, "participants": [host.character_id], "location_id": host.location_id, "state_changes": {"encounter": "dao_discussion"}, "narrative_text": "林青在青石村与同道论道。"}
	assert_true(battle._can_popup_encounter(world, ev, host), "非对战际遇可像战斗事件一样弹窗")
	var ev_battle: Dictionary = ev.duplicate(true)
	ev_battle["state_changes"]["battle_id"] = "bt_1"
	assert_false(battle._can_popup_encounter(world, ev_battle, host), "带 battle_id 的对战事件不走际遇弹窗")
	var ev_duel: Dictionary = ev.duplicate(true)
	ev_duel["state_changes"]["encounter"] = "duel"
	assert_false(battle._can_popup_encounter(world, ev_duel, host), "切磋/死战不走际遇弹窗")
	world.world_flags["last_encounter_popup_day"] = int(world.world_time)
	assert_false(battle._can_popup_encounter(world, ev, host), "际遇弹窗有冷却，避免刷屏")
	world.world_flags["last_encounter_popup_day"] = int(world.world_time) - 8
	assert_true(battle._can_popup_encounter(world, ev, host), "冷却结束后可再次弹出")

func test_every_encounter_type_has_an_image() -> void:
	var battle: Node = main.get_node("BattleLayer/BattlePanel")
	for entry in simulation.ENCOUNTER_ACTIONS:
		var aid := str(entry.get("action_id", ""))
		var rel := str(BattlePanel.ENCOUNTER_IMAGES.get(aid, ""))
		assert_true(rel != "", "际遇类型有配图映射：" + aid)
		assert_true(FileAccess.file_exists(ProjectSettings.globalize_path("res://assets/ui/" + rel)), "配图文件存在：" + aid)
	assert_true(FileAccess.file_exists(ProjectSettings.globalize_path("res://assets/ui/" + battle._encounter_image_path("unknown_type"))), "未知类型回退到默认 encounter.png")
	var tex: Texture2D = PixelTheme.texture("encounters/rival.png")
	assert_true(tex != null, "际遇配图可被 PixelTheme 加载")


func test_unrelated_feud_does_not_postpone_host_story() -> void:
	var npcs := world.characters.filter(func(c): return c != host and c.alive)
	world.world_time = 95
	world.world_flags["last_battle_day"] = 3
	var cm := main.get_node("CombatManager")
	var result: Dictionary = cm.start_battle(world, [npcs[0].character_id], [npcs[1].character_id],
		{"source": {"type": "npc_feud"}})
	assert_true(result.get("ok", false))
	assert_eq(world.world_flags.last_battle_day, 3, "无关私斗不应刷新宿主冷却")
	var involved: Dictionary = cm.start_battle(world, [npcs[2].character_id], [host.character_id],
		{"source": {"type": "npc_feud"}})
	assert_true(involved.get("ok", false))
	assert_eq(world.world_flags.last_battle_day, 95, "宿主卷入时仍应冷却")
