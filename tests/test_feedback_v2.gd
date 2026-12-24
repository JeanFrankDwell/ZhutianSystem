extends SceneTree
## 针对“AI 参与低 / 战斗少 / NPC 齐元婴 / 无飞升入口 / 选世界看不到修行体系”的回归。
var failed := 0
var main: Node
var ui: Control

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String, detail: String = "") -> void:
	print("PASS " if ok else "FAIL ", label, "  ", detail if not ok else "")
	if not ok:
		failed += 1

func frames(n := 3) -> void:
	for i in n:
		await process_frame

func answer(job: Dictionary) -> Dictionary:
	if job.endpoint == "/decision":
		var action := "cultivate"
		if job.meta.kind == "host_encounter":
			action = "duel" if job.payload.legal_actions.any(func(a): return a.action_id == "duel") else "treasure"
		return {"ok": true, "body": {"decision_id": job.payload.decision_id, "action_id": action, "reason": "想试试这些日子练的剑。", "dialogue": "请。"}}
	return {"ok": true, "body": {"text": "山风掠过，%s握紧了剑柄。" % str(job.payload.get("event_type", ""))}}

func _run() -> void:
	root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames()
	ui = main.get_node("UI/MainUI")
	ui._tutorial.hide()
	var tm = main.get_node("TickManager")
	tm.set_physics_process(false)
	var sm = main.get_node("SaveManager")
	sm.save_path = "user://test_feedback_v2.json"
	sm.new_game(true)
	tm.set_paused(true)
	var ai = main.get_node("AIServiceClient")
	var wm = main.get_node("WorldManager")
	var sys = main.get_node("SystemManager")
	var sim = main.get_node("WorldSimulation")
	var gs = main.get_node("GameState")
	var panels = ui.get_node("WorldPanels")
	var w: WorldInstance = wm.get_connected_worlds()[0]
	ai.debug_handler = answer
	ai.apply_settings({"enabled": true, "provider": "openai_direct", "model": "fake", "base_url": "http://127.0.0.1:8788/v1", "api_key": "test-value"})
	panels.open_host_select(w.world_id)
	panels._on_deploy_pressed(w.world_id, "")
	var h: CharacterInstance = w.focus_host()

	# 1) AI：观察型世界也能续写，宿主每 4 天向 AI 倾诉打算
	check(ai.can_use_ai_in_world(w), "已连接世界允许 AI 参与（含观察模式）")
	await frames()
	check(w.journey_events(h)[0].has("ai_narrative"), "绑定剧情由 AI 续写")
	var battles_before: int = w.battle_history.size()
	for day in 8:
		sim.advance_world_days(w.world_id, 1)
		await frames(2)
	var intents: int = w.journey_events(h).filter(func(e): return e.event_type == "host_intent").size()
	check(intents >= 1, "AI 为宿主选择行动并留下心声", "intents=%d" % intents)
	var encounters: int = w.journey_events(h).filter(func(e): return e.event_type == "host_encounter").size()
	check(encounters >= 1 and w.battle_history.size() > battles_before, "AI 编排的际遇触发真实战斗", "encounters=%d battles=%d->%d" % [encounters, battles_before, w.battle_history.size()])
	var spar_records: int = w.battle_history.filter(func(r): return str(r.get("source", {}).get("type", "")) == "spar").size()
	check(h.alive and (spar_records == 0 or h.health > 0), "切磋点到为止，宿主不会因此身亡")
	ai.apply_settings({"enabled": false, "provider": "rule", "api_key": ""})
	ai.debug_handler = Callable()

	# 2) 规则模式也有际遇与战斗，NPC 不再齐刷刷元婴
	var realm_count: Dictionary = {}
	var npc_total := 0
	for c in w.characters:
		if c.system_id == "" and c.alive:
			npc_total += 1
			realm_count[c.realm] = int(realm_count.get(c.realm, 0)) + 1
	check(npc_total > 0 and float(realm_count.get(3, 0)) / npc_total < 0.25, "开局 NPC 境界分布合理", str(realm_count))
	var npc_before: Dictionary = {}
	for c in w.characters:
		if c.system_id == "" and c.alive:
			npc_before[c.character_id] = c.realm
	sim.advance_world_days(w.world_id, 240)
	var risen := 0
	for c in w.characters:
		if npc_before.has(c.character_id) and c.alive and c.realm > int(npc_before[c.character_id]):
			risen += 1
	var reached_top := 0
	for c in w.characters:
		if npc_before.has(c.character_id) and c.alive and int(npc_before[c.character_id]) < 3 and c.realm >= 3:
			reached_top += 1
	check(risen * 2 <= npc_before.size() and reached_top == 0, "240 天内普通 NPC 极少破境、无人跻身元婴", "risen=%d of %d top=%d" % [risen, npc_before.size(), reached_top])
	check(h.realm < 3, "宿主 250 余天仍在金丹及以下", "realm=%d progress=%d" % [h.realm, h.cultivation_progress])
	var rule_battles: int = w.battle_history.filter(func(r): return str(r.get("source", {}).get("type", "")) in ["spar", "feud", "npc_feud"]).size()
	check(rule_battles >= 1, "规则模式下世界仍有战斗发生", "battles=%d" % rule_battles)

	# 3) 飞升：宿主登顶后世界观察出现入口与条件说明
	h.realm = w.get_realm_limit()
	h.cultivation_progress = 0
	sim.apply_cultivation(w, h, 5, "test", true, wm.get_world_definition(w))
	check(h.alive, "际遇战斗不会让宿主死亡", "alive=%s health=%d" % [str(h.alive), h.health])
	var peak_events: int = w.journey_events(h).filter(func(e): return e.event_type == "host_peak_realm").size()
	check(peak_events == 1, "登顶时记录“已至本界之巅”", "events=%d" % peak_events)
	gs.add_faith(500)
	panels.open_world_view(w.world_id)
	await frames()
	var text: String = _text(panels._content)
	check("飞升之路" in text and "前往飞升台" in text, "世界观察显示飞升入口")
	var plat_def: BuildingDefinition = main.get_node("BuildingManager").get_definition("ascension_platform")
	check(plat_def.base_cost <= 80, "飞升台造价已下调", "cost=%d" % plat_def.base_cost)
	h.cultivation_progress = StarConfig.get_realm_required_progress(h.realm)
	panels.open_world_view(w.world_id)
	await frames()
	text = _text(panels._content)
	check("建造飞升台" in text or "飞升资格已备" in text or "尚缺" in text, "飞升条件实时显示", text.substr(0, 80))

	# 4) 选世界时显示修行体系
	var obs_text: String = panels._cultivation_line(wm.get_world_definition(w))
	check("修行体系" in obs_text and " → " in obs_text, "候选世界卡片显示体系/灵气/境界阶梯", obs_text)
	sm.save_game()
	print("FEEDBACK failures=", failed)
	quit(1 if failed else 0)

func _text(node: Node) -> String:
	var out := ""
	for n in node.find_children("*", "Label", true, false):
		out += (n as Label).text + "\n"
	for b in node.find_children("*", "Button", true, false):
		out += (b as Button).text + "\n"
	return out
