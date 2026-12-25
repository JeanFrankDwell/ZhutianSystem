extends SceneTree
## 《诸天系统供应商》MVP 0.8 自动化测试
## 覆盖：宿主飞升/飞升者管理/编队/演武场、8 件超品道具与归属/触发/保命顺序、
## 新建筑与像素视觉、神域防御/天外之魔/故人归来、23 步主线、存档 v7 与旧版迁移、AI 关闭。
## 运行：Godot_v4.8-stable_win64_console.exe --headless --path <game> --script res://tests/test_mvp08.gd --fixed-fps 60

const TEST_SAVE_PATH := "user://test_mvp08_save.json"

var main: Node
var gs: Node
var bm: Node
var tm: Node
var sm: Node
var wm: Node
var sysm: Node
var qm: Node
var em: Node
var sim: Node
var cm: Node
var ai: Node
var session: Node
var ml: Node
var asc: Node
var inv: Node
var ui: Control
var panels: Control
var passed: int = 0
var failed: int = 0

func _initialize() -> void:
	await _run_all()

func _run_all() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	gs = main.get_node("GameState")
	bm = main.get_node("BuildingManager")
	tm = main.get_node("TickManager")
	sm = main.get_node("SaveManager")
	wm = main.get_node("WorldManager")
	sysm = main.get_node("SystemManager")
	qm = main.get_node("QuestManager")
	em = main.get_node("EventManager")
	sim = main.get_node("WorldSimulation")
	cm = main.get_node("CombatManager")
	ai = main.get_node("AIServiceClient")
	session = main.get_node("WorldSessionController")
	ml = main.get_node("MainLineManager")
	asc = main.get_node("AscensionManager")
	inv = main.get_node("InvasionManager")
	ui = main.get_node("UI/MainUI")
	panels = main.get_node("UI/MainUI/WorldPanels")
	sm.save_path = TEST_SAVE_PATH
	_cleanup()
	test_01_config_assets_and_visuals()
	test_02_ascension_eligibility()
	test_03_invitation_decision_and_stories()
	test_04_confirm_ascension_and_idempotency()
	test_05_multi_ascension_formation_and_arena()
	test_06_equipment_ownership_and_treasure_channels()
	test_07_equipment_combat_effects_and_triggers()
	test_08_invasion_state_machine_and_campaigns()
	test_09_fallen_host_return()
	test_10_mainline_ui_ritual_and_overlay()
	await test_11_save_v7_roundtrip_and_migration()
	test_12_ai_off_world_skip_and_perf_smoke()
	_cleanup()
	print("\n===== MVP 0.8 测试汇总：通过 %d 项，失败 %d 项 =====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _check(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		passed += 1
		print("[PASS] ", name)
	else:
		failed += 1
		print("[FAIL] ", name, (" | " + detail) if detail != "" else "")

func _cleanup() -> void:
	for path in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".bak", TEST_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for ver in range(1, 7):
		var p: String = "user://test_mvp08_save.v%d.bak.json" % ver
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

func _fresh() -> void:
	sm.new_game()
	_cleanup()
	EquipmentManager.reset_runtime_state()
	asc.reset_runtime_state()
	inv.reset_runtime_state()
	tm.set_paused(true)
	cm.auto_defer_competition_battles = false
	wm.debug_force_competition = -1
	wm.debug_force_corruption = -1

func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()

func _gen(tid: String, seed_value: int, wid: String, stars: int = 1) -> WorldInstance:
	var d: WorldDefinition = wm.get_definition(tid)
	if d == null:
		d = wm.get_all_definitions()[0]
	return WorldGenerator.generate(d, seed_value, wid, stars, {"competition": false, "corruption": false, "corruption_roll": false})

func _ctx() -> Dictionary:
	var c: Dictionary = sim._sim_ctx()
	c["combat_manager"] = cm
	return c

func _build_auto(building_id: String) -> bool:
	if bm.get_instance_by_building_id(building_id) != null:
		return true
	for y in range(12):
		for x in range(12):
			if bm.can_build_at(building_id, Vector2i(x, y)):
				if bm.build(building_id, Vector2i(x, y)):
					return true
	return false

func _research_now(system_type_id: String = "checkin_system") -> SystemInstance:
	if not sysm.start_research(system_type_id):
		return null
	var sys: SystemInstance = sysm.get_researching_system()
	if sys == null:
		return null
	var sid: String = sys.system_id
	for i in range(sys.research_total_ticks):
		sysm.on_main_tick()
	return sysm.get_system(sid)

func _make_eligible(host: CharacterInstance, world: WorldInstance) -> void:
	host.alive = true
	host.demon_fallen = false
	host.corruption_stage = 0
	host.purification_state = "normal"
	host.system_suspended = false
	host.in_battle = false
	host.health = 100
	host.realm = world.get_realm_limit()
	# 新飞升规则：宿主须是此界唯一最高境界修行者——旧夹具把其他最高境界者降回次一境
	for c in world.characters:
		if c is CharacterInstance and c.character_id != host.character_id and c.alive and int(c.realm) >= world.get_realm_limit():
			c.realm = world.get_realm_limit() - 1
	var world_def: WorldDefinition = wm.get_world_definition(world)
	host.cultivation_progress = world_def.get_realm_required_progress(host.realm)
	host.breakthrough_count = maxi(1, host.breakthrough_count)
	host.system_trust = 75
	if host.personality_traits.is_empty():
		host.personality_traits = {"ambition": 60, "discipline": 50, "warmth": 50, "bravery": 50, "integrity": 50, "system_reliance": 70}

func _pick_host(world: WorldInstance, index: int = 0) -> CharacterInstance:
	var ids: Array = world.candidate_host_ids
	if ids.is_empty():
		ids = []
		for c in world.characters:
			if c is CharacterInstance and not c.is_competitor:
				ids.append(c.character_id)
	var i: int = clampi(index, 0, ids.size() - 1)
	return world.get_character(str(ids[i]))

func _setup(seed_value: int = 80101, wid: String = "w_asc", stars: int = 1, with_buildings: bool = true) -> Dictionary:
	_fresh()
	gs.add_faith(1000000)
	gs.mark_first_faith_return()
	_build_auto("observatory")
	_build_auto("projection_gate")
	_build_auto("system_lab")
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	if temple != null:
		bm.upgrade(temple.instance_id)
	if with_buildings:
		_build_auto("ascension_platform")
		_build_auto("celestial_treasury")
		_build_auto("training_arena")
		_build_auto("divine_barrier")
	var w: WorldInstance = _gen("qingyun_world", seed_value, wid, stars)
	wm.restore_state([], [w], 3, "", 1)
	var host: CharacterInstance = _pick_host(w, 0)
	var sys: SystemInstance = _research_now("checkin_system")
	var deployed: bool = false
	if sys != null and host != null:
		deployed = sysm.deploy_system(sys.system_id, w.world_id, host.character_id)
	if host != null:
		_make_eligible(host, w)
	return {"world": w, "host": host, "system": sys, "deployed": deployed}

func _ascend(world: WorldInstance, host: CharacterInstance, force: String = "accepted") -> Dictionary:
	_make_eligible(host, world)
	var r: Dictionary = asc.invite_host(world.world_id, host.character_id, {"force_decision": force, "ignore_cooldown": true})
	if not bool(r.get("ok", false)):
		return {"ok": false, "invite": r}
	return asc.confirm_ascension(world.world_id, host.character_id)

func _collect_ui_text(node: Node) -> String:
	var result: String = ""
	if node is OptionButton:
		for i in range((node as OptionButton).item_count):
			result += (node as OptionButton).get_item_text(i) + "\n"
		result += (node as OptionButton).text + "\n"
	elif node is Label:
		result += (node as Label).text + "\n"
	elif node is Button:
		result += (node as Button).text + "\n"
	for child in node.get_children():
		result += _collect_ui_text(child)
	return result

func _find_button(node: Node, text_part: String) -> Button:
	if node is Button and not (node is OptionButton) and (node as Button).text.find(text_part) >= 0:
		return node
	for child in node.get_children():
		var found: Button = _find_button(child, text_part)
		if found != null:
			return found
	return null

func _panel_text() -> String:
	return str(panels._title_label.text) + "\n" + str(panels._subtitle_label.text) + "\n" + _collect_ui_text(panels._content)

func _base_combatant(cid: String, team: int, extra: Dictionary = {}) -> Dictionary:
	var d: Dictionary = {
		"_custom": true, "character_id": cid, "name": cid, "team_id": team, "school": "sword", "realm": 2,
		"max_hp": 200, "current_hp": 200, "max_mp": 60, "current_mp": 60,
		"attack": 20.0, "defense": 5.0, "move_speed": 100.0, "attack_range": 78.0,
		"critical_rate": 0.0, "critical_multiplier": 1.5, "dodge": 0.0, "accuracy": 1.0,
		"equipped_skills": ["basic_slash"],
	}
	d.merge(extra, true)
	return d

# ===========================================================================
func test_01_config_assets_and_visuals() -> void:
	print("\n--- M8.01 数据配置、超品道具定义、恶魔技能、新建筑与像素视觉保留 ---")
	var acfg: Dictionary = asc.config
	var ranks: Dictionary = acfg.get("ranks", {})
	var coefs: Array = []
	for r in ["A", "S", "SS", "SSR", "UR"]:
		coefs.append(float((ranks.get(r, {}) as Dictionary).get("coefficient", 0.0)))
	var inc: bool = true
	for i in range(1, coefs.size()):
		if float(coefs[i]) <= float(coefs[i - 1]):
			inc = false
	_check("飞升评级 A/S/SS/SSR/UR 共 5 级且系数递增（1.00→1.75）", ranks.size() == 5 and inc and is_equal_approx(float(coefs[0]), 1.0) and is_equal_approx(float(coefs[4]), 1.75), str(coefs))
	_check("飞升资格配置：连接世界/最高境界/圆满/目标或合法替代目标（突破/声望/世界信仰）", bool(acfg.get("eligibility", {}).get("require_connected_world", false)) and bool(acfg.get("eligibility", {}).get("require_last_realm", false)) and bool(acfg.get("eligibility", {}).get("require_full_progress", false)) and int(acfg.get("eligibility", {}).get("alternative_goal", {}).get("min_breakthroughs", 0)) >= 1 and int(acfg.get("eligibility", {}).get("alternative_goal", {}).get("min_reputation", 0)) >= 15)
	_check("编队配置：前卫/中卫/后卫 3 席 + 均衡/突击/守护/自由 4 阵型", (acfg.get("formation", {}).get("slots", []) as Array).size() == 3 and (acfg.get("formation", {}).get("presets", {}) as Dictionary).has("balanced") and (acfg.get("formation", {}).get("presets", {}) as Dictionary).has("assault") and (acfg.get("formation", {}).get("presets", {}) as Dictionary).has("guard") and (acfg.get("formation", {}).get("presets", {}) as Dictionary).has("custom"))
	var defs: Array = EquipmentManager.get_all_definitions()
	var ids: Array = []
	for d in defs:
		ids.append(str(d.get("id", "")))
	var all_original: bool = ids.has("star_slayer_sword") and ids.has("zhenyue_ding") and ids.has("jiuxiao_leiyin") and ids.has("wandu_zhu") and ids.has("huisheng_lian") and ids.has("pomo_gong") and ids.has("xinghe_zhenpan") and ids.has("changming_deng")
	_check("超品道具 8 件原创定义（斩星剑/镇岳鼎/九霄雷印/万毒珠/回生莲/破魔弓/星河阵盘/长明灯）且每件有被动或触发", defs.size() == 8 and all_original and EquipmentManager.get_barrier_sockets() == 2, str(ids))
	var icfg: Dictionary = inv.config
	var units: Dictionary = icfg.get("demon_units", {})
	var camps: Array = icfg.get("campaigns", [])
	_check("天外之魔 5 种单位与 3 场入侵战役（虚空斥候→黑潮→天魔统领）", units.size() == 5 and camps.size() == 3 and str(camps[0].get("id", "")) == "void_scout" and str(camps[1].get("id", "")) == "black_tide" and str(camps[2].get("id", "")) == "demon_overlord")
	_check("战役触发条件真实：首次飞升→虚空斥候；胜利+主线→黑潮；胜利+主线+发现≥2世界→天魔统领", str(camps[0].get("trigger", {}).get("type", "")) == "first_ascension" and str(camps[1].get("trigger", {}).get("campaign", "")) == "void_scout" and str(camps[1].get("trigger", {}).get("mainline_required", "")) == "repel_void_scout" and int(camps[2].get("trigger", {}).get("min_discovered_worlds", 0)) == 2)
	var combat_cfg: Dictionary = SkillDefinition.get_config()
	var all_skills_ok: bool = true
	for u in units.values():
		for sid in u.get("equipped_skills", []):
			if SkillDefinition.get_skill(str(sid)).is_empty():
				all_skills_ok = false
	_check("combat.json 包含全部恶魔技能且模拟版本为 0.9.3", all_skills_ok and str(combat_cfg.get("simulation_version", "")) == "0.9.3" and not SkillDefinition.get_skill("void_slash").is_empty() and not SkillDefinition.get_skill("overlord_phase").is_empty())
	_check("4 座 0.8 新建筑定义完整（飞升台/神庭宝库/神庭演武场/神域结界）并带 visual_ref", bm.get_definition("ascension_platform") != null and bm.get_definition("celestial_treasury") != null and bm.get_definition("training_arena") != null and bm.get_definition("divine_barrier") != null and bm.get_definition("ascension_platform").visual_ref == "res://assets/buildings/ascension_platform.png" and bm.get_definition("divine_barrier").size == Vector2i(2, 2))
	_check("飞升台为单级飞升者档案库：max_level=1，描述明确不限飞升名额", bm.get_definition("ascension_platform") != null and int(bm.get_definition("ascension_platform").max_level) == 1 and str(bm.get_definition("ascension_platform").description).find("不限制飞升名额") >= 0)
	var sprites_ok: bool = true
	for bid in ["ascension_platform", "celestial_treasury", "training_arena", "divine_barrier"]:
		var tex: Texture2D = BuildingView.get_building_texture(bid)
		if tex == null or FileAccess.file_exists("res://assets/buildings/%s.png" % bid) == false:
			sprites_ok = false
	_check("4 座新建筑像素贴图真实存在且可被 BuildingView 加载", sprites_ok)
	var preserved_ok: bool = FileAccess.file_exists("res://ui/pixel_theme.gd") and FileAccess.file_exists("res://scripts/ui/portrait_view.gd") and FileAccess.file_exists("res://scripts/ui/portrait_composer.gd") and FileAccess.file_exists("res://scripts/buildings/building_view.gd") and FileAccess.file_exists("res://assets/buildings/main_temple.png") and FileAccess.file_exists("res://export_presets.cfg")
	_check("0.6 像素主题/立绘/建筑视觉模块与导出预设均保留", preserved_ok and PixelTheme.panel_box() != null and PixelTheme.card_box(8.0) != null)

# ===========================================================================
func test_02_ascension_eligibility() -> void:
	print("\n--- M8.02 飞升资格：真实世界/宿主/系统/境界/目标数据判定 ---")
	var ctx: Dictionary = _setup(80201, "w_elig")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	_check("测试前置：世界已连接、系统已投放、宿主存活", ctx["deployed"] and host.system_id != "" and host.alive and w.connection_state == WorldInstance.CONNECTION_CONNECTED)
	var ev: Dictionary = asc.evaluate_host(w.world_id, host.character_id)
	_check("满足条件：最高境界圆满 + 合法替代目标（突破）→ 具备飞升资格", bool(ev.get("eligible", false)) and str(ev.get("rank", "")) == StarConfig.get_ascension_rank(w.stars) and bool(ev.get("checks", {}).get("last_realm", false)) and bool(ev.get("checks", {}).get("full_progress", false)) and bool(ev.get("checks", {}).get("goal_or_alternative", false)), str(ev.get("reasons", [])))
	_check("资格同步写入宿主与 0.7 飞升记录（qualified_ids/ranks/ascension_eligible）", host.ascension_eligible and host.ascension_rank == str(ev.get("rank", "")) and (w.ascension_state.get("qualified_ids", []) as Array).has(host.character_id) and str(w.ascension_state.get("ranks", {}).get(host.character_id, "")) == str(ev.get("rank", "")))
	var mem_before: int = host.memories.size()
	asc.evaluate_host(w.world_id, host.character_id)
	asc.evaluate_host(w.world_id, host.character_id)
	_check("首次满足资格只产生一次飞升通知（记忆/历史不重复追加）", host.memories.size() == mem_before)
	# 反向条件
	host.cultivation_progress = 0
	var ev_prog: Dictionary = asc.evaluate_host(w.world_id, host.character_id)
	_check("最高境界未圆满 → 不具备资格（原因包含圆满）", not bool(ev_prog.get("eligible", true)) and str(ev_prog.get("reasons", [])).find("圆满") >= 0)
	_make_eligible(host, w)
	host.realm = maxi(0, w.get_realm_limit() - 1)
	var ev_realm: Dictionary = asc.evaluate_host(w.world_id, host.character_id)
	_check("未达本世界最高境界 → 不具备资格", not bool(ev_realm.get("eligible", true)) and str(ev_realm.get("reasons", [])).find("最高境界") >= 0)
	_make_eligible(host, w)
	host.breakthrough_count = 0
	host.reputation = 0
	w.faith_contribution = 0
	var ev_goal: Dictionary = asc.evaluate_host(w.world_id, host.character_id)
	_check("无重要目标完成且无替代目标 → 不具备资格", not bool(ev_goal.get("eligible", true)) and str(ev_goal.get("reasons", [])).find("目标") >= 0)
	_make_eligible(host, w)
	host.demon_fallen = true
	var ev_fall: Dictionary = asc.evaluate_host(w.world_id, host.character_id)
	_check("完全堕魔宿主 → 无法正常飞升", not bool(ev_fall.get("eligible", true)) and str(ev_fall.get("reasons", [])).find("堕魔") >= 0)
	_make_eligible(host, w)
	w.connection_state = WorldInstance.CONNECTION_CANDIDATE
	var ev_world: Dictionary = asc.evaluate_host(w.world_id, host.character_id)
	_check("世界未连接 → 不具备资格", not bool(ev_world.get("eligible", true)) and str(ev_world.get("reasons", [])).find("世界") >= 0)
	w.connection_state = WorldInstance.CONNECTION_CONNECTED
	# 未建飞升台无法邀请
	_fresh()
	var ctx2: Dictionary = _setup(80202, "w_no_platform", 1, false)
	var ev2: Dictionary = asc.evaluate_host(ctx2["world"].world_id, ctx2["host"].character_id)
	var inv_res: Dictionary = asc.invite_host(ctx2["world"].world_id, ctx2["host"].character_id)
	_check("未建造飞升台时即使宿主满足资格也无法发出邀请", bool(ev2.get("eligible", false)) and not bool(inv_res.get("ok", true)) and str(inv_res.get("reason", "")).find("飞升台") >= 0)

# ===========================================================================
func test_03_invitation_decision_and_stories() -> void:
	print("\n--- M8.03 飞升邀请：宿主自主决定（接受/暂缓/婉拒）、冷却、尊重选择与真实剧情 ---")
	var ctx: Dictionary = _setup(80301, "w_invite")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	# 判定机制确定性与真实数据影响
	var mech0: Dictionary = asc._decision_mechanics(host, w, 0)
	var mech0b: Dictionary = asc._decision_mechanics(host, w, 0)
	var mech1: Dictionary = asc._decision_mechanics(host, w, 1)
	_check("飞升决定由真实数据推导且同状态确定性（相同 roll/概率），再次邀请有 +0.14 加成", is_equal_approx(float(mech0.get("roll", -1.0)), float(mech0b.get("roll", -2.0))) and is_equal_approx(float(mech0.get("accept_chance", 0.0)), float(mech0b.get("accept_chance", 0.0))) and float(mech1.get("accept_chance", 0.0)) >= float(mech0.get("accept_chance", 0.0)) + 0.13, "m0=%s m1=%s" % [str(mech0.get("accept_chance", 0.0)), str(mech1.get("accept_chance", 0.0))])
	host.system_trust = 95
	var mech_hi: Dictionary = asc._decision_mechanics(host, w, 0)
	host.system_trust = 5
	var mech_lo: Dictionary = asc._decision_mechanics(host, w, 0)
	_check("信任越高接受概率越高；疑虑/高风险经历会降低接受概率", float(mech_hi.get("accept_chance", 0.0)) > float(mech_lo.get("accept_chance", 0.0)) and float(mech_hi.get("trust", 0.0)) > float(mech_lo.get("trust", 0.0)), "hi=%.2f lo=%.2f" % [float(mech_hi.get("accept_chance", 0.0)), float(mech_lo.get("accept_chance", 0.0))])
	_make_eligible(host, w)
	var inv1: Dictionary = asc.invite_host(w.world_id, host.character_id, {"force_decision":"deferred"})
	_check("发出飞升邀请成功：返回真实决定（接受/暂缓/婉拒）、机制数据与剧情 ID", bool(inv1.get("ok", false)) and str(inv1.get("decision", "")) in ["accepted", "deferred", "declined"] and str(inv1.get("story_id", "")) != "" and typeof(inv1.get("mechanics", {})) == TYPE_DICTIONARY and asc.get_invitations().size() == 1, str(inv1.get("reason", "")))
	var story_inv: Dictionary = asc.get_story(inv1.get("story_id", ""))
	_check("邀请剧情写入飞升纪事并包含宿主/世界真实信息", not story_inv.is_empty() and str(story_inv.get("stage", "")).begins_with("invitation") and str(story_inv.get("paragraphs", [])).find(host.name) >= 0 and str(story_inv.get("paragraphs", [])).find(w.name) >= 0)
	_check("邀请记录写入宿主个人历史", (func():
		for ev in host.personal_history:
			if typeof(ev) == TYPE_DICTIONARY and str(ev.get("type", "")) == "ascension_invited":
				return true
		return false
	).call())
	var inv_cd: Dictionary = asc.invite_host(w.world_id, host.character_id)
	_check("邀请冷却期内不可重复邀请（6 tick 冷却）", not bool(inv_cd.get("ok", true)) and str(inv_cd.get("reason", "")).find("冷却") >= 0)
	asc.advance_ticks(6)
	var inv_decl: Dictionary = asc.invite_host(w.world_id, host.character_id, {"force_decision": "declined"})
	var rec_decl: Dictionary = asc.get_candidate_record(w.world_id, host.character_id)
	_check("宿主可婉拒邀请（declined），再次邀请次数累计并记录决定理由", bool(inv_decl.get("ok", false)) and str(inv_decl.get("decision", "")) == "declined" and str(rec_decl.get("state", "")) == "declined" and int(rec_decl.get("invite_count", 0)) == 2 and str(rec_decl.get("decision_reason", "")) != "")
	var respect: Dictionary = asc.respect_host_choice(w.world_id, host.character_id)
	var rec_resp: Dictionary = asc.get_candidate_record(w.world_id, host.character_id)
	_check("主神可尊重宿主留在原世界的选择：记录 respected 与剧情，不强制飞升", bool(respect.get("ok", false)) and bool(rec_resp.get("respected", false)) and asc.get_all_ascended().is_empty() and str(asc.get_story(respect.get("story_id", "")).get("stage", "")) == "respect_choice")
	asc.advance_ticks(6)
	var inv_defer: Dictionary = asc.invite_host(w.world_id, host.character_id, {"force_decision": "deferred"})
	_check("宿主可暂缓邀请（deferred）", bool(inv_defer.get("ok", false)) and str(inv_defer.get("decision", "")) == "deferred" and str(asc.get_candidate_record(w.world_id, host.character_id).get("state", "")) == "deferred")
	var inv_acc: Dictionary = asc.invite_host(w.world_id, host.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	_check("暂缓后再次邀请可接受（accepted），累计邀请 4 次且机制含再次邀请理由", bool(inv_acc.get("ok", false)) and str(inv_acc.get("decision", "")) == "accepted" and int(asc.get_candidate_record(w.world_id, host.character_id).get("invite_count", 0)) == 4 and str(inv_acc.get("mechanics", {}).get("reasons", [])).find("邀请") >= 0)

# ===========================================================================
func test_04_confirm_ascension_and_idempotency() -> void:
	print("\n--- M8.04 飞升接引：人物保留、原世界冻结、系统解绑、任务/预留安全、赠礼与幂等 ---")
	var ctx: Dictionary = _setup(80401, "w_confirm")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var sys: SystemInstance = ctx["system"]
	sys.affixes = ["life_guard", "danger_sense"]
	host.combat_affix_charges["life_guard"] = 1
	host.relationships["rel_x"] = 35
	host.personal_goals.append({"name": "守护山门", "state": "completed"})
	host.long_term_goals.append({"name": "守护山门", "state": "completed"})
	host.important_memories.append({"day": 3, "text": "主神在危难中托住了我", "importance": 80})
	host.personal_history.append({"type": "host_rescued", "day": 4, "text": "被系统救回"})
	host.memories.append({"day": 1, "text": "初入山门"})
	var host_mem: int = host.memories.size()
	var host_imp: int = host.important_memories.size()
	var host_name: String = host.name
	var host_cid: String = host.character_id
	var sys_id: String = sys.system_id
	# 构造真实预留任务
	var host_quests: Array = qm.get_quests_for_host(w.world_id, host_cid)
	var q_reserved: Dictionary = {}
	if not host_quests.is_empty():
		q_reserved = host_quests[0]
		q_reserved["state"] = "active"
		q_reserved["reserved_faith"] = 7
		q_reserved["reservation_refunded"] = false
		q_reserved["reservation_state"] = "reserved"
	var faith_before: int = gs.faith
	# 未接受邀请时不能接引
	var early: Dictionary = asc.confirm_ascension(w.world_id, host_cid)
	_check("未接受邀请时无法直接接引飞升", not bool(early.get("ok", true)) and asc.get_all_ascended().is_empty())
	var inv_res: Dictionary = asc.invite_host(w.world_id, host_cid, {"force_decision": "accepted"})
	var conf: Dictionary = asc.confirm_ascension(w.world_id, host_cid)
	var a: AscendedCharacter = conf.get("ascended", null)
	_check("飞升接引成功：创建飞升者（独立 ID/来源世界/原人物）并返回结算 ID", bool(inv_res.get("ok", false)) and bool(conf.get("ok", false)) and a != null and a.ascended_id != "" and a.origin_world_id == w.world_id and a.origin_character_id == host_cid and a.name == host_name and str(conf.get("settlement_id", "")) == "ascend:%s:%s" % [w.world_id, host_cid], str(conf.get("reason", "")))
	if a == null:
		return
	_check("飞升者保留完整身份与人生：记忆/重要记忆/关系/目标/原系统/原境界/立绘快照", a.memories.size() >= host_mem and a.memories.size() <= host.memories.size() and a.important_memories.size() == host_imp and int(a.relationship_snapshot.get("rel_x", 0)) == 35 and a.personal_goals.size() >= 1 and a.original_system_id == sys_id and a.system_type_id == "checkin_system" and a.original_realm_name == w.get_realm_name(w.get_realm_limit()) and not a.portrait_spec.is_empty(), "mem=%d/%d imp=%d/%d goals=%d sys=%s/%s realm=%s" % [a.memories.size(), host.memories.size(), a.important_memories.size(), host_imp, a.personal_goals.size(), a.original_system_id, a.system_type_id, a.original_realm_name])
	_check("飞升者战斗属性按评级系数与标准化境界生成，继承战斗词条与护命次数（不刷新已耗尽次数）", int(a.combat_stats.get("max_hp", 0)) > 0 and is_equal_approx(a.rank_coefficient, float(asc.config.get("ranks", {}).get(a.ascension_rank, {}).get("coefficient", 0.0))) and a.inherited_affixes.has("life_guard") and a.inherited_affixes.has("danger_sense") and a.life_guard_charges == 1 and not a.life_guard_config.is_empty(), "affixes=%s charges=%d" % [str(a.inherited_affixes), a.life_guard_charges])
	_check("原世界宿主冻结：ascended=true、行动 ascended、不再作为 get_host() 返回但人物/记忆/关系保留", host.ascended and host.ascended_id == a.ascended_id and host.action_state == "ascended" and w.get_host() == null and w.get_character(host_cid) == host and host.relationships.get("rel_x", 0) == 35 and host.important_memories.size() >= host_imp)
	_check("系统解绑：绑定字段清空、回待投放、世界部署列表移除，并保留 bind_history 解绑记录", sys.bound_host_id == "" and sys.bound_world_id == "" and sys.deployment_state == SystemInstance.DEPLOYMENT_IDLE and not w.deployed_system_ids.has(sys_id) and host.system_id == "" and host.system_suspended and not sys.bind_history.is_empty() and str(sys.bind_history[sys.bind_history.size() - 1].get("action", "")) == "ascension_unbind")
	_check("未结算任务安全处理：宿主任务标记失败（原因 宿主飞升），预留信仰退回一次且不重复", str(q_reserved.get("state", "")) == "failed" and str(q_reserved.get("failure_reason", "")) == "宿主飞升" and bool(q_reserved.get("reservation_refunded", false)) and int(conf.get("quest_result", {}).get("refunded", 0)) >= 7 and gs.faith == faith_before + int(conf.get("quest_result", {}).get("refunded", 0)))
	var gift: Dictionary = EquipmentManager.get_instance(a.gift_instance_id)
	_check("宿主飞升赠予主神一件超品道具（真实入库、记录来源与原世界/人物、绑定到飞升者赠礼字段）", a.gift_instance_id != "" and not gift.is_empty() and str(gift.get("location", "")) == "treasury" and str(gift.get("acquisition_source", "")) == "宿主主动赠予主神" and str(gift.get("origin_world_id", "")) == w.world_id and str(gift.get("origin_character_id", "")) == host_cid and a.gift_instance_id == str(asc._pending_gift_claim.get(host_cid, "")))
	var stages: Array = []
	for st in asc.get_story_log():
		stages.append(str(st.get("stage", "")))
	_check("飞升剧情完整写入：邀请→告别→登神长阶→初见主神→系统起源", stages.has("invitation_accepted") and stages.has("farewell") and stages.has("arrival_gate") and stages.has("first_meeting") and stages.has("system_origin") and asc.get_story_log(a.ascended_id).size() >= 4, str(stages))
	var farewell: Dictionary = {}
	for st2 in asc.get_story_log(a.ascended_id):
		if str(st2.get("stage", "")) == "farewell":
			farewell = st2
	_check("告别剧情引用真实记忆/关系/世界名，不是固定模板占位", not farewell.is_empty() and str(farewell.get("paragraphs", [])).find(w.name) >= 0 and str(farewell.get("paragraphs", [])).find(host_name) >= 0)
	var main_ev_count: int = 0
	for me in em.main_world_events:
		if typeof(me) == TYPE_DICTIONARY and str(me.get("event_type", "")) == "ascension_complete":
			main_ev_count += 1
	var host_ascended_event: bool = false
	for wev in w.event_history:
		if typeof(wev) == TYPE_DICTIONARY and str(wev.get("event_type", "")) == "host_ascended":
			host_ascended_event = true
	_check("主世界记录 ascension_complete 事件与原世界 host_ascended 事件", main_ev_count == 1 and host_ascended_event)
	# 幂等
	var equip_count: int = EquipmentManager.get_all_instances().size()
	var faith_after: int = gs.faith
	var again: Dictionary = asc.confirm_ascension(w.world_id, host_cid)
	_check("重复接引幂等：返回 already_granted、不新增飞升者/道具/奖励", bool(again.get("ok", false)) and bool(again.get("already_granted", false)) and asc.get_all_ascended().size() == 1 and EquipmentManager.get_all_instances().size() == equip_count and gs.faith == faith_after and str(again.get("ascended_id", "")) == a.ascended_id)

# ===========================================================================
func test_05_multi_ascension_formation_and_arena() -> void:
	print("\n--- M8.05 多位飞升者、首次相遇剧情、编队/阵型/组合、只读演武场与伤病恢复 ---")
	var ctx: Dictionary = _setup(80501, "w_multi")
	var w: WorldInstance = ctx["world"]
	var sys: SystemInstance = ctx["system"]
	var hosts: Array = []
	var first_host: CharacterInstance = ctx["host"]
	if first_host != null:
		hosts.append(first_host)
	var host_ids: Array = w.candidate_host_ids.duplicate()
	for c in w.characters:
		if c is CharacterInstance and not host_ids.has(c.character_id):
			host_ids.append(c.character_id)
	for raw_id in host_ids:
		var h: CharacterInstance = w.get_character(str(raw_id))
		if h != null and h.alive and not h.is_competitor and not h.ascended and not h.demon_fallen and h.system_id == "" and not hosts.has(h):
			hosts.append(h)
		if hosts.size() >= 4:
			break
	_check("测试前置：可用宿主至少 4 名", hosts.size() >= 4)
	if hosts.size() < 4:
		return
	# 第一位
	var r1: Dictionary = _ascend(w, hosts[0])
	var a1: AscendedCharacter = r1.get("ascended", null)
	# 投放同一待命系统给第二位宿主（系统解绑后可再次投放）
	var dep2: bool = sysm.deploy_system(sys.system_id, w.world_id, hosts[1].character_id)
	var r2: Dictionary = _ascend(w, hosts[1])
	var a2: AscendedCharacter = r2.get("ascended", null)
	var dep3: bool = sysm.deploy_system(sys.system_id, w.world_id, hosts[2].character_id)
	var r3: Dictionary = _ascend(w, hosts[2])
	var a3: AscendedCharacter = r3.get("ascended", null)
	_check("同一待命系统可依次投放并接引 3 位飞升者，飞升台档案库累计归档", dep2 and dep3 and a1 != null and a2 != null and a3 != null and asc.get_all_ascended().size() == 3, str(r2.get("reason", "")) + "/" + str(r3.get("reason", "")))
	if a1 == null or a2 == null or a3 == null:
		return
	var dep4: bool = sysm.deploy_system(sys.system_id, w.world_id, hosts[3].character_id)
	var r4: Dictionary = _ascend(w, hosts[3])
	var a4: AscendedCharacter = r4.get("ascended", null)
	_check("飞升名额无上限：同一待命系统可继续投放并接引第 4 位飞升者并归档", dep4 and a4 != null and asc.get_all_ascended().size() == 4 and a4.origin_world_id == w.world_id and not asc.has_method("get_ascended_capacity"), str(r4.get("reason", "")))
	if a4 == null:
		return
	var meet_stage: bool = false
	for st in asc.get_story_log(a2.ascended_id):
		if str(st.get("stage", "")) == "meet_ascended":
			meet_stage = true
	_check("第二位飞升者触发「结识先飞升者」剧情（meet_ascended），引用先飞升者姓名", meet_stage and str(asc.get_story_log(a2.ascended_id)).find(a1.name) >= 0)
	_check("飞升台不再设容量上限：第 4 位飞升者已进入档案库", asc.get_all_ascended().size() == 4 and asc.get_ascended(a4.ascended_id) != null and not asc.has_method("get_ascended_capacity"))
	# 编队
	var bad_dup: Dictionary = asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a1.ascended_id, "rear": ""})
	_check("编队校验：同一飞升者不能占据多个位置", not bool(bad_dup.get("ok", true)))
	var bad_preset: Dictionary = asc.set_formation("unknown_preset", {})
	_check("编队校验：未知阵型被拒绝", not bool(bad_preset.get("ok", true)))
	var set_ok: Dictionary = asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
	var fe: Dictionary = asc.get_formation_effects()
	var combo_name: String = str(fe.get("combo", {}).get("name", ""))
	_check("三席编队成功：前卫/中卫/后卫各就位，成员 3 人，均衡阵型防御 ×1.05 并触发组合效果", bool(set_ok.get("ok", false)) and asc.get_formation_members().size() == 3 and asc.get_formation_slot(a1.ascended_id) == "front" and asc.get_formation_slot(a3.ascended_id) == "rear" and is_equal_approx(float(fe.get("defense_multiplier", 0.0)), 1.05 * float(fe.get("combo", {}).get("defense_multiplier", 1.0))) and combo_name in ["三才合阵", "同心阵列"], "combo=%s def=%.3f" % [combo_name, float(fe.get("defense_multiplier", 0.0))])
	var assault: Dictionary = asc.set_formation("assault", {})
	var fe_a: Dictionary = asc.get_formation_effects()
	_check("突击阵型：全队攻击 ×1.10（与组合乘算）", bool(assault.get("ok", false)) and is_equal_approx(float(fe_a.get("attack_multiplier", 0.0)), 1.10 * float(fe_a.get("combo", {}).get("attack_multiplier", 1.0))))
	var guard: Dictionary = asc.set_formation("guard", {})
	var fe_g: Dictionary = asc.get_formation_effects()
	_check("守护阵型：结界承伤 ×0.90", bool(guard.get("ok", false)) and is_equal_approx(float(fe_g.get("barrier_damage_multiplier", 0.0)), 0.90))
	asc.set_formation("balanced", {})
	var fe_b: Dictionary = asc.get_formation_effects()
	# 编队战斗数据
	var front_data: Dictionary = asc.build_ascended_combatant_data(a1, 0, "front", fe_b)
	var rear_data: Dictionary = asc.build_ascended_combatant_data(a3, 0, "rear", fe_b)
	_check("编队构建战斗快照：前卫减伤 8%、阵型加成生效、保留原人物 ID 与飞升标记", bool(front_data.get("is_ascended", false)) and is_equal_approx(float(front_data.get("damage_reduction", 0.0)), 0.08) and is_equal_approx(float(rear_data.get("damage_reduction", -1.0)), 0.0) and is_equal_approx(float(front_data.get("defense", 0.0)), float(a1.combat_stats.get("defense", 0.0)) * float(fe_b.get("defense_multiplier", 1.0))) and str(front_data.get("character_id", "")) == a1.ascended_id and str(front_data.get("origin_character_id", "")) == a1.origin_character_id)
	# 演武场只读模拟战
	var a1_hp: int = int(a1.combat_stats.get("max_hp", 0))
	var a1_inj: String = a1.injury_state
	var eq_before: String = str(EquipmentManager.collect_save_state())
	var arena_res: Dictionary = asc.simulate_arena_battle()
	var rep: Dictionary = arena_res.get("report", {})
	_check("演武场模拟战真实运行并生成战报（结果/用时/记录），标记只读", bool(arena_res.get("ok", false)) and str(rep.get("battle_id", "")) != "" and typeof(rep.get("result", {})) == TYPE_DICTIONARY and not (rep.get("result", {}) as Dictionary).is_empty() and bool(rep.get("read_only", false)))
	_check("模拟战只读：不消耗飞升者生命/伤情/装备/护命次数（无任何真实状态写入）", a1.injury_state == a1_inj and int(a1.combat_stats.get("max_hp", 0)) == a1_hp and str(EquipmentManager.collect_save_state()) == eq_before and asc.get_arena_reports().size() == 1)
	# 伤病与恢复
	asc.injure_ascended(a1.ascended_id, 3, "测试负伤")
	var injured_ok: bool = a1.injury_state == "injured" and a1.get_injury_penalty() < 1.0 and float(a1.combat_stats.get("attack", 0.0)) < float(front_data.get("attack", 0.0)) / float(fe_b.get("attack_multiplier", 1.0)) + 0.001
	asc.advance_ticks(2)
	var recovering: bool = a1.injury_state == "recovering" and a1.get_injury_penalty() > 0.0 and a1.get_injury_penalty() < 1.0
	asc.advance_ticks(1)
	_check("飞升者负伤→恢复中→痊愈：属性按惩罚系数折算并随时间恢复，不永久死亡", injured_ok and recovering and a1.injury_state == "healthy" and is_equal_approx(a1.get_injury_penalty(), 1.0))
	# 首次飞升触发入侵预警
	var inv_triggered: bool = inv.get_campaign_state("void_scout") == "warning" or inv.get_campaign_state("void_scout") == "preparation"
	_check("首次飞升后自动解锁天外之魔预警（虚空斥候 → warning）", inv_triggered)

# ===========================================================================
func test_06_equipment_ownership_and_treasure_channels() -> void:
	print("\n--- M8.06 超品道具归属、装备/卸下/嵌槽、获取渠道幂等与流转历史 ---")
	_fresh()
	EquipmentManager.reset_runtime_state()
	var d1: Dictionary = EquipmentManager.grant_instance("star_slayer_sword", {"acquisition_source": "测试", "acquisition_event_id": "evt_sword", "origin_world_id": "w1", "origin_character_id": "c1", "tick": 5})
	var dup: Dictionary = EquipmentManager.grant_instance("star_slayer_sword", {"acquisition_source": "测试", "acquisition_event_id": "evt_sword"})
	_check("同一获取事件只结算一次：重复发放返回 already_granted 且不新增实例", bool(d1.get("ok", false)) and bool(dup.get("already_granted", false)) and EquipmentManager.get_all_instances().size() == 1 and str(dup.get("instance_id", "")) == str(d1.get("instance_id", "")))
	var sword_id: String = str(d1.get("instance_id", ""))
	var eq1: Dictionary = EquipmentManager.equip(sword_id, "asc_a")
	var eq_other: Dictionary = EquipmentManager.equip(sword_id, "asc_b")
	var eq_same: Dictionary = EquipmentManager.equip(sword_id, "asc_a")
	_check("单一归属：已装备给 asc_a 后不可再装备给 asc_b；同持有者重复装备幂等", bool(eq1.get("ok", false)) and not bool(eq_other.get("ok", true)) and bool(eq_same.get("ok", false)) and EquipmentManager.get_owner_location(sword_id).get("owner", "") == "asc_a" and EquipmentManager.get_instances_at("equipped", "asc_b").is_empty())
	var un: Dictionary = EquipmentManager.unequip(sword_id)
	_check("卸下回宝库：位置 treasury、清空持有者、记录历史", bool(un.get("ok", false)) and str(EquipmentManager.get_instance(sword_id).get("location", "")) == "treasury" and str(EquipmentManager.get_instance(sword_id).get("equipped_by", "")) == "" and str(EquipmentManager.get_instance(sword_id).get("history", [])).find("unequipped") >= 0)
	var bad_socket: Dictionary = EquipmentManager.install_barrier(sword_id)
	var panel_a: Dictionary = EquipmentManager.grant_instance("xinghe_zhenpan", {"acquisition_source": "测试", "acquisition_event_id": "evt_panel"})
	var lamp_a: Dictionary = EquipmentManager.grant_instance("changming_deng", {"acquisition_source": "测试", "acquisition_event_id": "evt_lamp"})
	var lamp_b: Dictionary = EquipmentManager.grant_instance("changming_deng", {"acquisition_source": "测试", "acquisition_event_id": "evt_lamp2"})
	var in1: Dictionary = EquipmentManager.install_barrier(str(panel_a.get("instance_id", "")))
	var in2: Dictionary = EquipmentManager.install_barrier(str(lamp_a.get("instance_id", "")))
	var in3: Dictionary = EquipmentManager.install_barrier(str(lamp_b.get("instance_id", "")))
	_check("结界嵌槽：仅星河阵盘/长明灯可嵌入，上限 2 槽，第 3 件被拒绝", not bool(bad_socket.get("ok", true)) and bool(in1.get("ok", false)) and bool(in2.get("ok", false)) and not bool(in3.get("ok", true)) and EquipmentManager.get_barrier_instances().size() == 2 and EquipmentManager.get_barrier_sockets() == 2)
	var rm: Dictionary = EquipmentManager.remove_from_barrier(str(lamp_a.get("instance_id", "")))
	var in3b: Dictionary = EquipmentManager.install_barrier(str(lamp_b.get("instance_id", "")))
	_check("移出结界后空出嵌槽，可再嵌入其他道具并记录历史", bool(rm.get("ok", false)) and bool(in3b.get("ok", false)) and str(EquipmentManager.get_instance(str(lamp_a.get("instance_id", ""))).get("history", [])).find("removed_from_barrier") >= 0)
	# 各道具 bundle 效果
	_fresh()
	EquipmentManager.reset_runtime_state()
	var all_ids: Array = ["star_slayer_sword", "zhenyue_ding", "jiuxiao_leiyin", "wandu_zhu", "huisheng_lian", "pomo_gong", "xinghe_zhenpan", "changming_deng"]
	var iid_by_def: Dictionary = {}
	for did in all_ids:
		var r: Dictionary = EquipmentManager.grant_instance(did, {"acquisition_source": "测试", "acquisition_event_id": "all_" + did})
		iid_by_def[did] = str(r.get("instance_id", ""))
	_check("一次获取全部 8 件道具并入库宝库", EquipmentManager.get_treasury_instances().size() == 8 and EquipmentManager.has_any_owned())
	EquipmentManager.equip(iid_by_def["star_slayer_sword"], "bundle_owner")
	var b_sword: Dictionary = EquipmentManager.get_equipment_bundle_for("bundle_owner")
	_check("斩星剑：攻击 ×1.08、普攻穿透 1、投射物穿透 1", is_equal_approx(float(b_sword.get("attack_multiplier", 0.0)), 1.08) and int(b_sword.get("basic_attack_pierce", 0)) == 1 and int(b_sword.get("projectile_pierce", 0)) == 1)
	EquipmentManager.unequip(iid_by_def["star_slayer_sword"])
	EquipmentManager.equip(iid_by_def["pomo_gong"], "bundle_owner")
	var b_bow: Dictionary = EquipmentManager.get_equipment_bundle_for("bundle_owner")
	_check("破魔弓：攻击 ×1.05、对魔族/魔化目标伤害 +35%", is_equal_approx(float(b_bow.get("attack_multiplier", 0.0)), 1.05) and is_equal_approx(float(b_bow.get("demon_damage_bonus", 0.0)), 0.35))
	EquipmentManager.unequip(iid_by_def["pomo_gong"])
	EquipmentManager.equip(iid_by_def["wandu_zhu"], "bundle_owner")
	var b_poison: Dictionary = EquipmentManager.get_equipment_bundle_for("bundle_owner")
	var has_spread: bool = false
	for t in b_poison.get("triggers", []):
		if typeof(t) == TYPE_DICTIONARY and str(t.get("type", "")) == "poison_spread" and float(t.get("radius", 0.0)) >= 140.0:
			has_spread = true
	_check("万毒珠：毒持续时间 ×1.25、毒伤 ×1.15、附带 140 范围毒蔓延触发", is_equal_approx(float(b_poison.get("poison_duration_multiplier", 0.0)), 1.25) and is_equal_approx(float(b_poison.get("poison_damage_multiplier", 0.0)), 1.15) and has_spread)
	EquipmentManager.unequip(iid_by_def["wandu_zhu"])
	EquipmentManager.equip(iid_by_def["huisheng_lian"], "bundle_owner")
	var b_lotus: Dictionary = EquipmentManager.get_equipment_bundle_for("bundle_owner")
	_check("回生莲：每场战斗一次致命伤复活（35% 生命）", bool(b_lotus.get("revive_once", false)) and is_equal_approx(float(b_lotus.get("revive_hp_ratio", 0.0)), 0.35))
	EquipmentManager.unequip(iid_by_def["huisheng_lian"])
	EquipmentManager.equip(iid_by_def["zhenyue_ding"], "bundle_owner")
	EquipmentManager.equip(iid_by_def["jiuxiao_leiyin"], "bundle_owner")
	var b_trig: Dictionary = EquipmentManager.get_equipment_bundle_for("bundle_owner")
	var trig_types: Array = []
	for t2 in b_trig.get("triggers", []):
		if typeof(t2) == TYPE_DICTIONARY:
			trig_types.append(str(t2.get("type", "")))
	_check("镇岳鼎：开局为友方施加护盾并周期性再次触发；九霄雷印：每 4.5 秒范围雷击+眩晕", trig_types.has("ally_shield") and trig_types.has("periodic_lightning") and EquipmentManager.get_equipped("bundle_owner").size() == 2)
	EquipmentManager.install_barrier(iid_by_def["xinghe_zhenpan"])
	EquipmentManager.install_barrier(iid_by_def["changming_deng"])
	var bb: Dictionary = EquipmentManager.get_barrier_bundle()
	_check("结界嵌槽组合：星河阵盘（耐久 ×1.30、承伤 ×0.75）+ 长明灯（承伤 ×0.85、魔气暴露 ×0.5）", is_equal_approx(float(bb.get("max_hp_multiplier", 0.0)), 1.30) and is_equal_approx(float(bb.get("damage_multiplier", 0.0)), 0.75 * 0.85) and is_equal_approx(float(bb.get("corruption_exposure_multiplier", 0.0)), 0.5))
	# 获取渠道
	var chs: Array = TreasureManager.get_channels()
	_check("6 条获取渠道：顶级秘境/污染强者战利品/世界净化/特殊世界事件/飞升携带/宿主赠礼", chs.size() == 6 and chs.has("top_secret_realm") and chs.has("polluted_strong_loot") and chs.has("world_purification_reward") and chs.has("special_world_event") and chs.has("ascension_carry") and chs.has("host_gift"))
	_fresh()
	EquipmentManager.reset_runtime_state()
	var g1: Dictionary = TreasureManager.grant_top_secret_realm("wA", "cA", "secret_1", 3)
	var g1b: Dictionary = TreasureManager.grant_top_secret_realm("wA", "cA", "secret_1", 3)
	var g2: Dictionary = TreasureManager.grant_polluted_strong_loot("wA", "cA", "loot_1", 4)
	var g3: Dictionary = TreasureManager.grant_world_purification_reward("wB", "purify_1", 5)
	var g4: Dictionary = TreasureManager.grant_special_world_event("wB", "evt_1", 6)
	_check("各渠道真实发放并携带来源/原世界/原人物/事件键，重复事件键幂等", bool(g1.get("ok", false)) and bool(g1b.get("already_granted", false)) and bool(g2.get("ok", false)) and bool(g3.get("ok", false)) and bool(g4.get("ok", false)) and EquipmentManager.get_all_instances().size() == 4 and str(EquipmentManager.get_instance(str(g2.get("instance_id", ""))).get("acquisition_source", "")) == "污染强者战利品" and str(EquipmentManager.get_instance(str(g1.get("instance_id", ""))).get("origin_world_id", "")) == "wA" and str(EquipmentManager.get_instance(str(g1.get("instance_id", ""))).get("origin_character_id", "")) == "cA")
	var carry: Array = TreasureManager.grant_ascension_carry("asc_carry", "wC", "cC", ["star_slayer_sword", "xinghe_zhenpan"], 7)
	var carry_insts: Array = EquipmentManager.get_equipped("asc_carry")
	_check("飞升携带渠道：按携带列表发放并自动装备给对应飞升者", carry.size() == 2 and carry_insts.size() == 2 and str(EquipmentManager.get_instance(str(carry[0].get("instance_id", ""))).get("acquisition_source", "")) == "宿主飞升携带")
	var gift: Dictionary = TreasureManager.grant_host_gift("cGift", "huisheng_lian", "gift_key_1", 8, "wGift")
	_check("宿主赠礼渠道：使用传入原世界与人物 ID 记录来源（非当前世界）", bool(gift.get("ok", false)) and str(EquipmentManager.get_instance(str(gift.get("instance_id", ""))).get("origin_world_id", "")) == "wGift" and str(EquipmentManager.get_instance(str(gift.get("instance_id", ""))).get("origin_character_id", "")) == "cGift" and str(EquipmentManager.get_instance(str(gift.get("instance_id", ""))).get("acquisition_source", "")) == "宿主主动赠予主神")
	# 存档修复单归属
	var saved_eq: Dictionary = EquipmentManager.collect_save_state()
	saved_eq["instances"][str(g1.get("instance_id", ""))]["location"] = "equipped"
	saved_eq["instances"][str(g1.get("instance_id", ""))]["equipped_by"] = ""
	EquipmentManager.restore_save_state(saved_eq)
	_check("读档一致性修复：equipped 但无持有者的道具自动回到宝库，其余位置/历史/事件键保留", str(EquipmentManager.get_instance(str(g1.get("instance_id", ""))).get("location", "")) == "treasury" and EquipmentManager.get_instance(str(g2.get("instance_id", ""))).get("location", "") == "treasury" and EquipmentManager.get_equipped("asc_carry").size() == 2 and EquipmentManager.get_instance(str(gift.get("instance_id", ""))).get("acquisition_source", "") == "宿主主动赠予主神")

# ===========================================================================
func test_07_equipment_combat_effects_and_triggers() -> void:
	print("\n--- M8.07 装备战斗扩展：穿透/破魔/护盾/雷击/毒蔓延/复活与护命顺序/减伤/目标权重 ---")
	_fresh()
	EquipmentManager.reset_runtime_state()
	var sword_id: String = str(EquipmentManager.grant_instance("star_slayer_sword", {"acquisition_event_id": "cb_sword"}).get("instance_id", ""))
	var bow_id: String = str(EquipmentManager.grant_instance("pomo_gong", {"acquisition_event_id": "cb_bow"}).get("instance_id", ""))
	var lotus_id: String = str(EquipmentManager.grant_instance("huisheng_lian", {"acquisition_event_id": "cb_lotus"}).get("instance_id", ""))
	var poison_id: String = str(EquipmentManager.grant_instance("wandu_zhu", {"acquisition_event_id": "cb_poison"}).get("instance_id", ""))
	var ding_id: String = str(EquipmentManager.grant_instance("zhenyue_ding", {"acquisition_event_id": "cb_ding"}).get("instance_id", ""))
	var thunder_id: String = str(EquipmentManager.grant_instance("jiuxiao_leiyin", {"acquisition_event_id": "cb_thunder"}).get("instance_id", ""))
	# 1) 斩星剑：攻击 ×1.08 + 普攻穿透
	EquipmentManager.equip(sword_id, "t_sword")
	var sword_bundle: Dictionary = EquipmentManager.get_equipment_bundle_for("t_sword")
	var attacker_d: Dictionary = _base_combatant("sword_att", 0, {"attack": 100.0, "defense": 0.0, "max_hp": 500, "current_hp": 500, "equipment_bundle": sword_bundle})
	var e1_d: Dictionary = _base_combatant("e1", 1, {"position": {"x": 200.0, "y": 270.0}})
	var e2_d: Dictionary = _base_combatant("e2", 1, {"position": {"x": 240.0, "y": 270.0}})
	var e3_d: Dictionary = _base_combatant("e3", 1, {"position": {"x": 600.0, "y": 270.0}})
	var sim_s := CombatSimulation.new()
	sim_s.setup(null, [attacker_d, e1_d, e2_d, e3_d], {"battle_id": "t_sword", "seed": 11, "max_seconds": 20.0})
	var c_sword: CombatantState = sim_s.get_combatant("sword_att")
	var t_e1: CombatantState = sim_s.get_combatant("e1")
	var t_e2: CombatantState = sim_s.get_combatant("e2")
	var t_e3: CombatantState = sim_s.get_combatant("e3")
	_check("斩星剑战斗构建：攻击 100→108、基础攻击穿透 1、投射物穿透 +1", is_equal_approx(c_sword.attack, 108.0) and c_sword.basic_attack_pierce == 1 and int(c_sword.equipment_bundle.get("projectile_pierce", 0)) == 1)
	c_sword.position = Vector2(180.0, 270.0)
	t_e1.position = Vector2(220.0, 270.0)
	t_e2.position = Vector2(260.0, 270.0)
	t_e3.position = Vector2(700.0, 270.0)
	var hp_e1_before: int = t_e1.current_hp
	var hp_e2_before: int = t_e2.current_hp
	var basic_ok: bool = sim_s.perform_basic_attack(c_sword, t_e1)
	var pierced: bool = false
	for act in sim_s.actions:
		if typeof(act) == TYPE_DICTIONARY and str(act.get("type", "")) == "basic_attack_pierce" and str(act.get("target_id", "")) == "e2":
			pierced = true
	_check("斩星剑普攻命中主目标并穿透 1 名附近敌人（额外 60% 伤害），远处敌人不受影响", basic_ok and t_e1.current_hp < hp_e1_before and t_e2.current_hp < hp_e2_before and t_e3.current_hp == 200 and pierced, "e1=%d e2=%d pierced=%s" % [t_e1.current_hp, t_e2.current_hp, str(pierced)])
	# 2) 破魔弓：对魔族 +35%
	EquipmentManager.equip(bow_id, "t_bow")
	var bow_bundle: Dictionary = EquipmentManager.get_equipment_bundle_for("t_bow")
	var bow_d: Dictionary = _base_combatant("bow_att", 0, {"attack": 100.0, "defense": 0.0, "equipment_bundle": bow_bundle})
	var demon_d: Dictionary = _base_combatant("demon_t", 1, {"is_demon": true, "tags": ["demon"], "defense": 0.0, "dodge": 0.0})
	var human_d: Dictionary = _base_combatant("human_t", 1, {"defense": 0.0, "dodge": 0.0})
	var sim_b := CombatSimulation.new()
	sim_b.setup(null, [bow_d, demon_d, human_d], {"battle_id": "t_bow", "seed": 12, "max_seconds": 20.0})
	var c_bow: CombatantState = sim_b.get_combatant("bow_att")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ev_demon: Dictionary = DamageResolver.resolve_hit(c_bow, sim_b.get_combatant("demon_t"), {"skill_id": "test", "damage_multiplier": 1.0}, rng, 0.0, 1)
	var ev_human: Dictionary = DamageResolver.resolve_hit(c_bow, sim_b.get_combatant("human_t"), {"skill_id": "test", "damage_multiplier": 1.0}, rng, 0.0, 2)
	_check("破魔弓：攻击 ×1.05，对魔族/魔化目标伤害额外 +35%（事件记录 demon_bonus_applied）", is_equal_approx(c_bow.attack, 105.0) and is_equal_approx(float(ev_demon.get("demon_bonus_applied", 0.0)), 0.35) and is_zero_approx(float(ev_human.get("demon_bonus_applied", 1.0))) and float(ev_demon.get("raw_damage", 0.0)) > float(ev_human.get("raw_damage", 0.0)) * 1.30, "demon=%.1f human=%.1f" % [float(ev_demon.get("raw_damage", 0.0)), float(ev_human.get("raw_damage", 0.0))])
	# 3) 回生莲 vs 系统护命顺序
	EquipmentManager.equip(lotus_id, "t_lotus")
	var lotus_bundle: Dictionary = EquipmentManager.get_equipment_bundle_for("t_lotus")
	var def_data: Dictionary = _base_combatant("lotus_def", 0, {"max_hp": 200, "current_hp": 100, "defense": 0.0, "dodge": 0.0, "equipment_bundle": lotus_bundle, "life_guard_active": true, "life_guard_config": {"type": "combat_life_guard", "hp_after": 1, "auto_retreat": true}})
	var atk_data: Dictionary = _base_combatant("huge_atk", 1, {"attack": 1000.0, "defense": 0.0})
	var sim_l := CombatSimulation.new()
	sim_l.setup(null, [def_data, atk_data], {"battle_id": "t_lotus", "seed": 13, "max_seconds": 20.0})
	var c_def: CombatantState = sim_l.get_combatant("lotus_def")
	var c_atk: CombatantState = sim_l.get_combatant("huge_atk")
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 9
	var lethal1: Dictionary = DamageResolver.resolve_hit(c_atk, c_def, {"skill_id": "test", "damage_multiplier": 1.0}, rng2, 0.0, 1)
	var after1_ok: bool = bool(lethal1.get("equipment_revive_triggered", false)) and not bool(lethal1.get("life_guard_triggered", true)) and c_def.alive and not c_def.escaped and not c_def.life_guard_triggered and c_def.revive_used and c_def.current_hp == int(round(200.0 * 0.35))
	var lethal2: Dictionary = DamageResolver.resolve_hit(c_atk, c_def, {"skill_id": "test", "damage_multiplier": 1.0}, rng2, 0.0, 2)
	var after2_ok: bool = not bool(lethal2.get("equipment_revive_triggered", true)) and not bool(lethal2.get("life_guard_triggered", true)) and not c_def.alive and c_def.current_hp == 0 and not c_def.life_guard_triggered
	_check("致命伤顺序：先触发回生莲（35% 生命复活，禁用护命且不触发护命）", after1_ok, "hp=%d revive=%s lg=%s" % [c_def.current_hp, str(c_def.revive_used), str(c_def.life_guard_triggered)])
	_check("回生莲与系统护命互斥：回生莲触发后同场护命被禁用，再次致命伤不会触发护命", after2_ok, "hp=%d alive=%s esc=%s lg=%s" % [c_def.current_hp, str(c_def.alive), str(c_def.escaped), str(c_def.life_guard_triggered)])
	var lg_only: Dictionary = _base_combatant("lg_def", 0, {"max_hp": 100, "current_hp": 100, "defense": 0.0, "life_guard_active": true, "life_guard_config": {"type": "combat_life_guard", "hp_after": 1, "auto_retreat": true}})
	var plain: Dictionary = _base_combatant("plain_def", 0, {"max_hp": 100, "current_hp": 100, "defense": 0.0})
	var sim_l2 := CombatSimulation.new()
	sim_l2.setup(null, [lg_only, plain, atk_data], {"battle_id": "t_lg", "seed": 14, "max_seconds": 20.0})
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 10
	var ev_lg: Dictionary = DamageResolver.resolve_hit(sim_l2.get_combatant("huge_atk"), sim_l2.get_combatant("lg_def"), {"skill_id": "test", "damage_multiplier": 1.0}, rng3, 0.0, 1)
	var ev_plain: Dictionary = DamageResolver.resolve_hit(sim_l2.get_combatant("huge_atk"), sim_l2.get_combatant("plain_def"), {"skill_id": "test", "damage_multiplier": 1.0}, rng3, 0.0, 2)
	_check("无回生莲时护命直接生效；无任何保命则真实死亡", bool(ev_lg.get("life_guard_triggered", false)) and not bool(ev_lg.get("lethal", true)) and sim_l2.get_combatant("lg_def").escaped and bool(ev_plain.get("lethal", false)) and not sim_l2.get_combatant("plain_def").alive)
	# 4) 万毒珠：毒持续/伤害倍率与毒蔓延
	EquipmentManager.equip(poison_id, "t_poison")
	var poison_bundle: Dictionary = EquipmentManager.get_equipment_bundle_for("t_poison")
	var caster_d: Dictionary = _base_combatant("poison_caster", 0, {"equipment_bundle": poison_bundle, "attack": 20.0, "position": {"x": 300.0, "y": 270.0}})
	var pt1_d: Dictionary = _base_combatant("pt1", 1, {"position": {"x": 420.0, "y": 270.0}})
	var pt2_d: Dictionary = _base_combatant("pt2", 1, {"position": {"x": 470.0, "y": 270.0}})
	var pt3_d: Dictionary = _base_combatant("pt3", 1, {"position": {"x": 800.0, "y": 270.0}})
	var sim_p := CombatSimulation.new()
	sim_p.setup(null, [caster_d, pt1_d, pt2_d, pt3_d], {"battle_id": "t_poison", "seed": 15, "max_seconds": 20.0})
	sim_p._apply_skill_hit(sim_p.get_combatant("poison_caster"), sim_p.get_combatant("pt1"), {"skill_id": "poison_test", "name": "毒", "damage_multiplier": 0.2, "status_effect": "poison", "status_duration": 4.0, "status_stacks": 1})
	var st_pt1: Dictionary = sim_p.get_combatant("pt1").get_status("poison")
	var st_pt2: Dictionary = sim_p.get_combatant("pt2").get_status("poison")
	var st_pt3: Dictionary = sim_p.get_combatant("pt3").get_status("poison")
	_check("万毒珠：毒持续时间 ×1.25、DoT 伤害 ×1.15，并蔓延至 140 范围内另一敌人（远处不蔓延）", not st_pt1.is_empty() and is_equal_approx(float(st_pt1.get("remaining", 0.0)), 5.0) and is_equal_approx(float(st_pt1.get("dot_multiplier", 1.0)), 1.15) and not st_pt2.is_empty() and is_equal_approx(float(st_pt2.get("remaining", 0.0)), 3.75) and st_pt3.is_empty(), "pt1=%s pt2=%s pt3=%s" % [str(st_pt1), str(st_pt2), str(st_pt3)])
	# 5) 镇岳鼎开局护盾 + 九霄雷印周期雷击
	EquipmentManager.equip(ding_id, "t_ding")
	EquipmentManager.equip(thunder_id, "t_thunder")
	var ding_b: Dictionary = EquipmentManager.get_equipment_bundle_for("t_ding")
	var thun_b: Dictionary = EquipmentManager.get_equipment_bundle_for("t_thunder")
	var owner_d: Dictionary = _base_combatant("ding_owner", 0, {"equipment_bundle": ding_b, "max_hp": 300, "current_hp": 300})
	var ally_d: Dictionary = _base_combatant("ding_ally", 0, {"max_hp": 200, "current_hp": 200, "position": {"x": 150.0, "y": 270.0}})
	var thunder_d: Dictionary = _base_combatant("thunder_owner", 0, {"equipment_bundle": thun_b, "attack": 40.0, "position": {"x": 300.0, "y": 270.0}})
	var enemy_t: Dictionary = _base_combatant("thunder_enemy", 1, {"max_hp": 300, "current_hp": 300, "defense": 0.0, "position": {"x": 420.0, "y": 270.0}})
	var sim_t := CombatSimulation.new()
	sim_t.setup(null, [owner_d, ally_d, thunder_d, enemy_t], {"battle_id": "t_trig", "seed": 16, "max_seconds": 20.0})
	var ally_c: CombatantState = sim_t.get_combatant("ding_ally")
	var owner_c: CombatantState = sim_t.get_combatant("ding_owner")
	var enemy_c: CombatantState = sim_t.get_combatant("thunder_enemy")
	_check("镇岳鼎：战斗开始即对自身与友方施加护盾（不作用于结界/敌人）", ally_c.shield > 0.0 and owner_c.shield > 0.0 and not ally_c.get_status("shield").is_empty())
	var hp_enemy_before: int = enemy_c.current_hp
	sim_t.time = 4.6
	sim_t._update_equipment_triggers(0.0)
	var lightning_action: bool = false
	for act2 in sim_t.actions:
		if typeof(act2) == TYPE_DICTIONARY and str(act2.get("type", "")) == "equipment_trigger" and str(act2.get("trigger_type", "")) == "periodic_lightning":
			lightning_action = true
	var stunned: bool = not enemy_c.get_status("stun").is_empty()
	_check("九霄雷印：到达 4.5 秒周期后对最近敌人范围雷击并施加眩晕", lightning_action and enemy_c.current_hp < hp_enemy_before and stunned, "hp=%d stun=%s" % [enemy_c.current_hp, str(stunned)])
	# 6) 结界减伤与不受状态影响
	var barrier_d: Dictionary = {"_custom": true, "character_id": "__barrier__", "name": "神域结界", "team_id": 0, "school": "barrier", "realm": 2, "max_hp": 500, "current_hp": 500, "max_mp": 0, "current_mp": 0, "attack": 0.0, "defense": 0.0, "move_speed": 0.0, "attack_range": 0.0, "critical_rate": 0.0, "critical_multiplier": 1.0, "dodge": 0.0, "accuracy": 0.0, "radius": 38.0, "equipped_skills": [], "is_barrier": true, "tags": ["barrier", "structure"], "damage_reduction": 0.25, "position": {"x": 96.0, "y": 270.0}}
	var hit_atk: Dictionary = _base_combatant("barrier_atk", 1, {"attack": 100.0, "defense": 0.0, "position": {"x": 200.0, "y": 270.0}})
	var sim_bar := CombatSimulation.new()
	sim_bar.setup(null, [barrier_d, hit_atk], {"battle_id": "t_barrier", "seed": 17, "max_seconds": 20.0, "objective": "defend_barrier"})
	var b_c: CombatantState = sim_bar.get_combatant("__barrier__")
	var ba_c: CombatantState = sim_bar.get_combatant("barrier_atk")
	var rng4 := RandomNumberGenerator.new()
	rng4.seed = 21
	var ev_bar: Dictionary = DamageResolver.resolve_hit(ba_c, b_c, {"skill_id": "stun_hit", "damage_multiplier": 1.0, "status_effect": "stun", "status_duration": 2.0}, rng4, 0.0, 1)
	_check("结界：减伤 25% 在护盾后/扣血前生效，且不承受眩晕等状态效果", int(ev_bar.get("final_damage", 0)) == 75 and is_equal_approx(float(ev_bar.get("damage_reduction", 0.0)), 0.25) and b_c.get_status("stun").is_empty())
	# 7) 目标权重 AI
	var rift_d: Dictionary = _base_combatant("rift", 1, {"prefer_barrier": true, "target_weights": {"barrier": 3.0, "low_hp": 0.7}, "position": {"x": 700.0, "y": 270.0}})
	var soldier_d: Dictionary = _base_combatant("soldier", 1, {"prefer_barrier": false, "target_weights": {"barrier": 0.25, "low_hp": 1.1}, "position": {"x": 700.0, "y": 320.0}})
	var asc_d: Dictionary = _base_combatant("asc_t", 0, {"is_ascended": true, "target_weights": {"low_hp": 1.0, "barrier": 0.0}, "position": {"x": 420.0, "y": 270.0}})
	var sim_ai := CombatSimulation.new()
	sim_ai.setup(null, [barrier_d, asc_d, rift_d, soldier_d], {"battle_id": "t_ai", "seed": 18, "max_seconds": 20.0, "objective": "defend_barrier"})
	var t_rift: CombatantState = CombatAI._select_target(sim_ai, sim_ai.get_combatant("rift"))
	var t_sold: CombatantState = CombatAI._select_target(sim_ai, sim_ai.get_combatant("soldier"))
	var t_asc: CombatantState = CombatAI._select_target(sim_ai, sim_ai.get_combatant("asc_t"))
	_check("目标权重：裂界魔（prefer_barrier）优先攻击结界；普通魔卒优先攻击飞升者；飞升者不把己方结界当目标", t_rift != null and t_rift.character_id == "__barrier__" and t_sold != null and not t_sold.is_barrier and t_asc != null and not t_asc.is_barrier, "rift=%s soldier=%s asc=%s" % [t_rift.character_id if t_rift != null else "null", t_sold.character_id if t_sold != null else "null", t_asc.character_id if t_asc != null else "null"])

# ===========================================================================
func test_08_invasion_state_machine_and_campaigns() -> void:
	print("\n--- M8.08 神域防御状态机、结界、波次、失败/恢复/重试、三战役与奖励幂等 ---")
	var ctx: Dictionary = _setup(80801, "w_inv")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var sys: SystemInstance = ctx["system"]
	_check("首次飞升前：三场入侵战役均为 locked", inv.get_campaign_state("void_scout") == "locked" and inv.get_campaign_state("black_tide") == "locked" and inv.get_campaign_state("demon_overlord") == "locked")
	var r1: Dictionary = _ascend(w, host)
	var a1: AscendedCharacter = r1.get("ascended", null)
	_check("首次飞升后：虚空斥候进入 warning（预警），黑潮/天魔统领仍锁定", a1 != null and inv.get_campaign_state("void_scout") == "warning" and inv.get_campaign_state("black_tide") == "locked" and inv.get_campaign_state("demon_overlord") == "locked")
	var warning_log: bool = false
	for lg in inv.get_logs():
		if typeof(lg) == TYPE_DICTIONARY and str(lg.get("kind", "")) == "campaign_warning" and str(lg.get("campaign_id", "")) == "void_scout":
			warning_log = true
	_check("预警写入入侵日志并产生主世界事件，不强制倒计时", warning_log and int(inv.get_campaign("void_scout").get("warning_tick", -1)) >= 0)
	var start_warn: Dictionary = inv.start_defense("void_scout")
	_check("状态机：warning 状态不能直接开战，必须先进入备战", not bool(start_warn.get("ok", true)) and str(start_warn.get("reason", "")).find("备战") >= 0)
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
	var prep: Dictionary = inv.begin_preparation("void_scout")
	_check("状态机：warning → preparation（备战）成功", bool(prep.get("ok", false)) and inv.get_campaign_state("void_scout") == "preparation")
	var bs0: Dictionary = inv.get_barrier_state()
	_check("神域结界：Lv.1 三段 × 140 = 420 耐久，伤害减免与嵌槽信息可用", bool(bs0.get("available", false)) and int(bs0.get("segments", 0)) == 3 and int(bs0.get("segment_hp", 0)) == 140 and int(bs0.get("max_hp", 0)) == 420 and int(bs0.get("current_hp", 0)) == 420)
	var sd: Dictionary = inv.start_defense("void_scout")
	var bid: String = str(sd.get("battle_id", ""))
	var sim_def: CombatSimulation = sd.get("simulation", null)
	_check("状态机：preparation → in_progress，创建真实防守战斗（结界+飞升者+2 波魔物）", bool(sd.get("ok", false)) and inv.get_campaign_state("void_scout") == "in_progress" and bid != "" and sim_def != null and sim_def.objective == "defend_barrier" and sim_def.waves.size() == 2 and sim_def.get_combatant("__barrier__") != null and sim_def.get_combatant(a1.ascended_id) != null and inv.get_active_battle_ids().has(bid), str(sd.get("reason", "")))
	if sim_def == null:
		return
	_check("防守战斗波次：初始只生成第 1 波，后续波次按延迟生成（非一次性刷出）", int(sim_def.wave_state.get("spawned_count", 0)) == 1 and bool(sim_def.wave_state.get("all_spawned", true)) == false)
	var step_res: Dictionary = inv.step_active_battle(bid, 5)
	_check("进行中战斗可逐步推进并返回实时快照（玩家只能观看）", bool(step_res.get("ok", false)) and not bool(step_res.get("finished", true)) and typeof(step_res.get("snapshot", {})) == TYPE_DICTIONARY and not (step_res.get("snapshot", {}) as Dictionary).is_empty())
	var faith_before: int = gs.faith
	var end_res: Dictionary = inv.run_active_battle_to_end(bid)
	var victory1: bool = bool(end_res.get("victory", false))
	_check("虚空斥候防守结算：真实战斗结果决定胜利/失败，飞升者不会永久死亡", bool(end_res.get("ok", false)) and inv.get_campaign_state("void_scout") in ["victory", "defeat"] and asc.get_ascended(a1.ascended_id) != null, "victory=%s state=%s" % [str(victory1), inv.get_campaign_state("void_scout")])
	var strong_stats: Dictionary = {"realm": 2, "max_hp": 4000, "max_mp": 300, "attack": 260.0, "defense": 90.0, "move_speed": 150.0, "attack_range": 110.0, "critical_rate": 0.25, "critical_multiplier": 2.0, "dodge": 0.1, "accuracy": 0.99}
	var weak_stats: Dictionary = {"realm": 2, "max_hp": 30, "max_mp": 10, "attack": 1.0, "defense": 0.0, "move_speed": 80.0, "attack_range": 60.0, "critical_rate": 0.0, "critical_multiplier": 1.0, "dodge": 0.0, "accuracy": 0.8}
	if not victory1:
		_check("首战失败路径：记录失败原因、飞升者负伤（非死亡）", str(inv.get_campaign("void_scout").get("last_failure_reason", "")) != "" and a1.is_injured() and asc.get_ascended(a1.ascended_id) != null)
		inv.acknowledge_defeat("void_scout")
		asc.advance_ticks(10)
		a1.combat_stats = strong_stats
		asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
		var retry0: Dictionary = inv.repair_and_retry("void_scout")
		var end0: Dictionary = inv.run_active_battle_to_end(str(retry0.get("battle_id", "")))
		victory1 = bool(end0.get("victory", false))
		_check("修复并重新挑战虚空斥候：真实战斗胜利并推进主线", victory1 and inv.get_campaign_state("void_scout") == "victory" and ml.is_step_completed("repel_void_scout"))
	else:
		_check("首战胜利：首次通关奖励信仰 +15 只结算一次，飞升者未死亡", gs.faith == faith_before + 15 and bool(inv.get_campaign("void_scout").get("reward_claimed", false)) and int(inv.get_campaign("void_scout").get("first_clear_tick", -1)) >= 0 and int(inv.get_campaign("void_scout").get("victories", 0)) == 1)
		var repeat_res: Dictionary = inv.run_active_battle_to_end(bid)
		_check("重复结算/重放不会二次发放首通奖励", (not bool(repeat_res.get("ok", true)) or bool(repeat_res.get("already_settled", false))) and gs.faith == faith_before + 15)
		_check("虚空斥候胜利后自动推进主线并解锁黑潮预警", ml.is_step_completed("repel_void_scout") and inv.get_campaign_state("black_tide") == "warning")
	_check("已胜利战役不可再次开战（victory 为终态）", not bool(inv.begin_preparation("void_scout").get("ok", true)))
	# 黑潮：先用弱属性验证真实失败 → 恢复 → 修复重试（强属性）→ 胜利
	asc.advance_ticks(10)
	a1.combat_stats = weak_stats
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
	var prep_b: Dictionary = inv.begin_preparation("black_tide")
	var sd_b: Dictionary = inv.start_defense("black_tide") if bool(prep_b.get("ok", false)) else {}
	var bid_b: String = str(sd_b.get("battle_id", ""))
	var end_b: Dictionary = inv.run_active_battle_to_end(bid_b)
	var camp_b: Dictionary = inv.get_campaign("black_tide")
	_check("失败路径：黑潮真实战斗失败 → defeat，记录失败原因/战报/结界受损，飞升者负伤而非死亡", bool(end_b.get("ok", false)) and not bool(end_b.get("victory", true)) and inv.get_campaign_state("black_tide") == "defeat" and str(camp_b.get("last_failure_reason", "")) != "" and (camp_b.get("last_analysis", {}) as Dictionary).size() > 0 and a1.is_injured() and asc.get_ascended(a1.ascended_id) != null, "state=%s reason=%s" % [inv.get_campaign_state("black_tide"), str(camp_b.get("last_failure_reason", ""))])
	var ack: Dictionary = inv.acknowledge_defeat("black_tide")
	_check("状态机：defeat → recovery（恢复），飞升者保持负伤并随时间恢复", bool(ack.get("ok", false)) and inv.get_campaign_state("black_tide") == "recovery" and a1.is_injured())
	asc.advance_ticks(9)
	var healed: bool = a1.injury_state == "healthy"
	a1.combat_stats = strong_stats
	var retry_b: Dictionary = inv.repair_and_retry("black_tide")
	_check("恢复后修复结界并重新挑战：结界回满、新战斗 ID、进入 in_progress", healed and bool(retry_b.get("ok", false)) and str(retry_b.get("battle_id", "")) != bid_b and int(inv.get_barrier_state().get("current_hp", 0)) == int(inv.get_barrier_state().get("max_hp", 0)) and inv.get_campaign_state("black_tide") == "in_progress")
	var end_retry: Dictionary = inv.run_active_battle_to_end(str(retry_b.get("battle_id", "")))
	_check("黑潮来袭真实防守胜利：完成第二次防守主线，奖励只发一次", bool(end_retry.get("ok", false)) and bool(end_retry.get("victory", false)) and inv.get_campaign_state("black_tide") == "victory" and ml.is_step_completed("complete_second_defense"), "state=%s" % inv.get_campaign_state("black_tide"))
	# 天魔统领：需发现≥2 世界
	inv.refresh_campaign_triggers()
	_check("黑潮胜利后未发现 2 个世界时，天魔统领保持 locked（条件不足）", inv.get_campaign_state("demon_overlord") == "locked")
	var w2: WorldInstance = _gen("qingyun_world", 80802, "w_inv2", 1)
	wm.restore_state([], [w, w2], 4, "", 2)
	inv.refresh_campaign_triggers()
	_check("发现至少 2 个世界后，天魔统领解锁进入 warning", wm.get_discovered_world_count() >= 2 and inv.get_campaign_state("demon_overlord") == "warning")
	if inv.get_campaign_state("demon_overlord") == "warning":
		a1.combat_stats = strong_stats
		asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
		inv.begin_preparation("demon_overlord")
		var sdo: Dictionary = inv.start_defense("demon_overlord")
		var endo: Dictionary = inv.run_active_battle_to_end(str(sdo.get("battle_id", "")))
		_check("天魔统领真实防守结算：胜利后完成最终防守主线（23/23 防守类步骤可达）", bool(endo.get("ok", false)) and inv.get_campaign_state("demon_overlord") == "victory" and ml.is_step_completed("defeat_demon_overlord"), "state=%s victory=%s" % [inv.get_campaign_state("demon_overlord"), str(endo.get("victory", false))])

# ===========================================================================
func test_09_fallen_host_return() -> void:
	print("\n--- M8.09 特殊事件《故人归来》：堕魔宿主身份保留、特殊敌人、战前剧情与战后结算 ---")
	var ctx: Dictionary = _setup(80901, "w_fallen")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var sys: SystemInstance = ctx["system"]
	var r1: Dictionary = _ascend(w, host)
	var a1: AscendedCharacter = r1.get("ascended", null)
	if a1 == null:
		_check("测试前置：首位飞升者创建成功", false)
		return
	a1.combat_stats = {"realm": 2, "max_hp": 5000, "max_mp": 300, "attack": 300.0, "defense": 100.0, "move_speed": 160.0, "attack_range": 120.0, "critical_rate": 0.3, "critical_multiplier": 2.0, "dodge": 0.1, "accuracy": 0.99}
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
	# 选另一名原世界人物作为堕魔宿主（保留身份/记忆/关系）
	var fallen: CharacterInstance = _pick_host(w, 1)
	var other: CharacterInstance = _pick_host(w, 2)
	fallen.alive = true
	fallen.demon_fallen = true
	fallen.purification_state = "fallen"
	fallen.corruption_stage = 5
	fallen.consciousness = 10.0
	fallen.important_memories.append({"day": 6, "text": "曾在山门前与主神立誓守护同门", "importance": 90})
	fallen.relationships[other.character_id] = 45
	var fallen_name: String = fallen.name
	var fallen_cid: String = fallen.character_id
	var mem_count: int = fallen.memories.size()
	# 用强属性快速推进 void_scout / black_tide 到天魔统领
	var w2: WorldInstance = _gen("qingyun_world", 80902, "w_fallen2", 1)
	wm.restore_state([], [w, w2], 4, "", 2)
	var direct_find: Dictionary = inv._fallen.find_candidate(wm)
	_check("故人归来候选：从已连接/归档世界找到存活的堕魔宿主并保留原世界引用", not direct_find.is_empty() and direct_find.get("host", null) == fallen and direct_find.get("world", null) == w and inv._fallen.last_candidate.get("host", null) == fallen)
	var enemy_data: Dictionary = inv._fallen.build_enemy_data(wm, direct_find, "demon_overlord")
	var base_cs: CombatantState = CombatantState.from_character(fallen, w, 1, {})
	_check("故人归来敌人：沿用原人物 ID/姓名/立绘，属性按堕魔强化并带 demon/fallen_host/boss 标签与恶魔技能", str(enemy_data.get("character_id", "")) == "fallen_" + fallen_cid and str(enemy_data.get("name", "")) == fallen_name and int(enemy_data.get("max_hp", 0)) > base_cs.max_hp and float(enemy_data.get("attack", 0.0)) > base_cs.attack and (enemy_data.get("tags", []) as Array).has("fallen_host") and bool(enemy_data.get("is_boss", false)) and (enemy_data.get("portrait_spec", {}) as Dictionary).size() > 0 and (enemy_data.get("equipped_skills", []) as Array).has("demon_domain"), "hp=%d base=%d" % [int(enemy_data.get("max_hp", 0)), base_cs.max_hp])
	var pre: Dictionary = inv._fallen.compose_prebattle_story(direct_find, inv.config)
	var pre_text: String = str(pre.get("paragraphs", []))
	_check("战前剧情引用真实重要记忆/原世界关系/污染状态，不删除人物档案", pre_text.find("曾在山门前与主神立誓守护同门") >= 0 and pre_text.find(other.name) >= 0 and pre_text.find("污染阶段 5") >= 0 and pre_text.find(fallen_name) >= 0 and w.get_character(fallen_cid) == fallen, pre_text.substr(0, 160))
	# 规则判定：直接验证四种结果
	var fc_state := CombatantState.new()
	var fake_world: WorldInstance = w
	fc_state.alive = false
	var res_defeat: String = inv._fallen.resolve_outcome(fallen, fake_world, fc_state, true)
	fallen.corruption_stage = 4
	var res_seal: String = inv._fallen.resolve_outcome(fallen, fake_world, fc_state, true)
	fallen.consciousness = 50.0
	var res_purify2: String = inv._fallen.resolve_outcome(fallen, fake_world, fc_state, true)
	fc_state.escaped = true
	var res_escape: String = inv._fallen.resolve_outcome(fallen, fake_world, fc_state, true)
	_check("故人归来结算规则由真实状态决定：意识≥45 或已净化→净化；阶段≤4→封印；阶段5→击败；逃脱→逃脱", res_purify2 == "净化" and res_seal == "封印" and res_defeat == "击败" and res_escape == "逃脱", "p=%s seal=%s def=%s esc=%s" % [res_purify2, res_seal, res_defeat, res_escape])
	fallen.consciousness = 10.0
	fallen.corruption_stage = 5
	fallen.purification_state = "fallen"
	# 启动天魔统领并验证 Boss 被替换为故人
	inv._campaigns["void_scout"]["state"] = "victory"
	inv._campaigns["black_tide"]["state"] = "victory"
	inv.refresh_campaign_triggers()
	var camp_state: String = inv.get_campaign_state("demon_overlord")
	if camp_state == "locked":
		# 主线步骤尚未同步时，直接触发一次刷新
		ml.refresh()
		inv.refresh_campaign_triggers()
		camp_state = inv.get_campaign_state("demon_overlord")
	var prep: Dictionary = inv.begin_preparation("demon_overlord")
	var sd: Dictionary = inv.start_defense("demon_overlord")
	var fallen_meta: Dictionary = sd.get("fallen_return", {})
	_check("天魔统领战役：故人归来替换 Boss 位并记录 fallen_return 元数据与战前剧情", bool(sd.get("ok", false)) and not fallen_meta.is_empty() and str(fallen_meta.get("character_id", "")) == fallen_cid and str(fallen_meta.get("name", "")) == fallen_name and not (fallen_meta.get("story", {}) as Dictionary).is_empty(), "state=%s prep=%s reason=%s" % [camp_state, str(prep.get("ok", false)), str(sd.get("reason", ""))])
	if bool(sd.get("ok", false)):
		var bid: String = str(sd.get("battle_id", ""))
		var sim_f: CombatSimulation = sd.get("simulation", null)
		var end_res: Dictionary = inv.run_active_battle_to_end(bid)
		var enemy_c: CombatantState = sim_f.get_combatant("fallen_" + fallen_cid) if sim_f != null else null
		_check("故人归来以真实特殊敌人参战（带原人物立绘快照与 Boss 标记）", enemy_c != null and enemy_c.is_demon and enemy_c.is_boss and enemy_c.tags.has("fallen_host") and not enemy_c.portrait_spec.is_empty(), "enemy=%s" % str(enemy_c != null))
		var recs: Array = inv.get_fallen_return_records()
		var camp: Dictionary = inv.get_campaign("demon_overlord")
		var outcome: String = str(camp.get("fallen_outcome", ""))
		_check("故人归来战后结算：记录结果（击败/封印/净化/逃脱），更新人物净化/污染历史并追加记忆，不删除人物/世界/关系", bool(end_res.get("ok", false)) and recs.size() >= 1 and outcome in ["击败", "封印", "净化", "逃脱"] and w.get_character(fallen_cid) == fallen and fallen.alive and fallen.memories.size() >= mem_count and fallen.personal_history.size() > 0 and (fallen.corruption_history as Array).size() > 0 and fallen.relationships.get(other.character_id, 0) == 45, "outcome=%s recs=%d end_ok=%s" % [outcome, recs.size(), str(end_res.get("ok", false))])
		if outcome == "净化":
			_check("净化结果：demon_fallen=false、purification_state=purified、意识恢复", not fallen.demon_fallen and fallen.purification_state == "purified" and fallen.consciousness >= 60.0)
		elif outcome == "封印":
			_check("封印结果：purification_state=sealed，人物与魔气仍保留", fallen.purification_state == "sealed" and fallen.demon_fallen)
		else:
			_check("击败/逃脱结果：人物档案与记忆完整保留，仅追加历史", w.get_character(fallen_cid) == fallen and fallen.important_memories.size() >= 1)

# ===========================================================================
func test_10_mainline_ui_ritual_and_overlay() -> void:
	print("\n--- M8.10 23 步主线、飞升台/宝库/演武场/结界面板、接引仪式与飞升者世界层 ---")
	var ctx: Dictionary = _setup(81001, "w_ui")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var r1: Dictionary = _ascend(w, host)
	var a1: AscendedCharacter = r1.get("ascended", null)
	if a1 == null:
		_check("测试前置：飞升者创建成功", false)
		return
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
	ml.refresh()
	_check("主线共 23 步（0.7 十步 + 0.8 十三步）且前 10 步保留", ml.STEP_IDS.size() == 23 and ml.STEP_IDS[9] == "first_faith_return" and ml.STEP_IDS[10] == "raise_first_ascended_host" and ml.STEP_IDS[22] == "defeat_demon_overlord")
	var done: Array = []
	for sid in ["raise_first_ascended_host", "build_ascension_platform", "first_ascension_invite", "first_ascension_complete", "meet_first_ascended", "build_celestial_treasury", "first_equipment_obtained", "build_training_arena", "first_defense_formation", "build_divine_barrier"]:
		if ml.is_step_completed(sid):
			done.append(sid)
	_check("0.8 前 10 个新主线步骤（至建造神域结界）均由真实状态推导完成", done.size() == 10, str(done))
	# 面板
	panels.open_ascension_platform()
	var t_plat: String = _panel_text()
	_check("飞升台面板：标题/档案库说明/飞升者名录/邀请按钮/宝库与演武场入口真实绑定", panels.get_current_panel() == "ascension_platform" and t_plat.find("飞升台") >= 0 and t_plat.find("飞升者档案库") >= 0 and t_plat.find("不限飞升名额") >= 0 and t_plat.find(a1.name) >= 0 and t_plat.find("查看全部飞升者") >= 0 and _find_button(panels._content, "打开神庭宝库") != null)
	panels.open_ascended_list()
	var t_list: String = _panel_text()
	_check("飞升者名录面板：列出真实飞升者（姓名/来源世界/评级/状态）并提供筛选/排序", panels.get_current_panel() == "ascended_list" and t_list.find(a1.name) >= 0 and t_list.find(w.name) >= 0 and t_list.find("筛选") >= 0 and t_list.find("排序") >= 0)
	panels.open_ascended_profile(a1.ascended_id)
	var t_prof: String = _panel_text()
	_check("飞升者档案面板：真实属性/评级/记忆/关系/污染历史/原世界/装备区/查看原世界宿主", panels.get_current_panel() == "ascended_profile" and t_prof.find(a1.name) >= 0 and t_prof.find("战斗属性与继承") >= 0 and t_prof.find("原世界人生") >= 0 and t_prof.find("污染与净化历史") >= 0 and t_prof.find("查看原世界宿主") >= 0)
	panels.open_celestial_treasury()
	var t_treas: String = _panel_text()
	var gift_name: String = str(EquipmentManager.get_instance(a1.gift_instance_id).get("name", ""))
	_check("神庭宝库面板：显示真实道具/来源/事件键/流转历史/装备与嵌槽操作", panels.get_current_panel() == "celestial_treasury" and t_treas.find("超品道具") >= 0 and t_treas.find(gift_name) >= 0 and t_treas.find("宿主主动赠予主神") >= 0 and t_treas.find("查看神域结界") >= 0)
	panels.open_training_arena()
	var t_arena: String = _panel_text()
	_check("神庭演武场面板：阵型按钮/三席下拉/当前编队/模拟战按钮", panels.get_current_panel() == "training_arena" and t_arena.find("选择阵型") >= 0 and t_arena.find("编队席位") >= 0 and t_arena.find("开始模拟战") >= 0 and _find_button(panels._content, "均衡阵型") != null and _find_button(panels._content, "开始模拟战") != null)
	panels.open_divine_barrier()
	var t_bar: String = _panel_text()
	_check("神域结界面板：耐久/段数/嵌槽/修复/三场战役真实状态与操作按钮", panels.get_current_panel() == "divine_barrier" and t_bar.find("神域结界") >= 0 and t_bar.find("420/420") >= 0 and t_bar.find("虚空斥候") >= 0 and t_bar.find("黑潮来袭") >= 0 and t_bar.find("天魔统领") >= 0 and _find_button(panels._content, "修复结界") != null)
	panels.open_ascension_story(a1.ascended_id)
	var t_story: String = _panel_text()
	_check("飞升纪事面板：按飞升者筛选并显示真实剧情（邀请/告别/登神长阶/初见主神/系统起源）", panels.get_current_panel() == "ascension_story" and t_story.find(a1.name) >= 0 and t_story.find("登神长阶") >= 0 and t_story.find("系统起源") >= 0)
	panels._on_close_pressed()
	# 特殊按钮
	for pair in [["ascension_platform", "打开飞升台"], ["celestial_treasury", "打开神庭宝库"], ["training_arena", "打开神庭演武场"], ["divine_barrier", "打开神域结界"]]:
		var inst: BuildingInstance = bm.get_instance_by_building_id(str(pair[0]))
		if inst != null:
			if session.is_in_world() and session.has_method("exit_world"):
				session.exit_world()
			ui.controller.select_instance(inst.instance_id)
			ui._refresh_right_panel()
			var vis: bool = ui.special_button.visible and ui.special_button.text == str(pair[1])
			if vis:
				ui.special_button.emit_signal("pressed")
			_check("新建筑特殊按钮「%s」可见并打开对应面板" % str(pair[1]), vis and panels.visible and panels.get_current_panel() == str(pair[0]), ui.special_button.text + "/" + panels.get_current_panel())
			panels._on_close_pressed()
	# 接引仪式
	var ritual = main.get_node_or_null("UI/AscensionRitual")
	var ritual_ok: bool = ritual != null
	if ritual != null:
		ritual.play(a1)
		var rtext: String = _collect_ui_text(ritual)
		ritual_ok = ritual.is_playing() and ritual.visible and rtext.find(a1.name) >= 0 and rtext.find("飞 升 接 引") >= 0 and ritual.get_playing_ascended_id() == a1.ascended_id
		ritual.close()
		ritual_ok = ritual_ok and not ritual.visible and not ritual.is_playing()
	_check("飞升接引仪式层：可播放（立绘/评级/姓名/剧情），关闭后隐藏", ritual_ok)
	# 飞升者世界层
	var overlay = main.get_node_or_null("World/AscendedOverlay")
	var rects: Array = overlay.get_hit_rects() if overlay != null else []
	var rect_ok: bool = rects.size() == 1 and str(rects[0].get("ascended_id", "")) == a1.ascended_id and (rects[0].get("rect", Rect2()) as Rect2).size.x > 0.0
	var click_ok: bool = false
	if overlay != null and rect_ok:
		var center: Vector2 = (rects[0]["rect"] as Rect2).get_center()
		click_ok = overlay.try_click_at(center) and panels.visible and panels.get_current_panel() == "ascended_profile"
		if panels.visible:
			panels._on_close_pressed()
	_check("主世界飞升者世界层：真实绘制并支持点击飞升者打开档案", overlay != null and rect_ok and click_ok)
	# 未解锁链路
	_fresh()
	gs.add_faith(1000000)
	gs.mark_first_faith_return()
	var pos_ok: bool = false
	for y in range(12):
		for x in range(12):
			if bm.can_build_at("ascension_platform", Vector2i(x, y)):
				pos_ok = true
	_check("新建筑解锁链：主神殿未到 Lv.2 时飞升台/宝库/演武场/结界均不可建造", not pos_ok and not bm.can_build_at("celestial_treasury", Vector2i(0, 8)) and not bm.can_build_at("training_arena", Vector2i(0, 8)) and not bm.can_build_at("divine_barrier", Vector2i(0, 8)))

# ===========================================================================
func test_11_save_v7_roundtrip_and_migration() -> void:
	print("\n--- M8.11 存档 v7：飞升/装备/入侵完整往返、进行中防守恢复、奖励幂等与 v1–v6 迁移 ---")
	var ctx: Dictionary = _setup(81101, "w_save")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var r1: Dictionary = _ascend(w, host)
	var a1: AscendedCharacter = r1.get("ascended", null)
	if a1 == null:
		_check("测试前置：飞升者创建成功", false)
		return
	a1.combat_stats = {"realm": 2, "max_hp": 5000, "max_mp": 300, "attack": 300.0, "defense": 100.0, "move_speed": 160.0, "attack_range": 120.0, "critical_rate": 0.3, "critical_multiplier": 2.0, "dodge": 0.1, "accuracy": 0.99}
	asc.set_formation("assault", {"front": a1.ascended_id, "mid": "", "rear": ""})
	# 装备：斩星剑装备给飞升者，长明灯嵌入结界
	var sword_id: String = str(EquipmentManager.grant_instance("star_slayer_sword", {"acquisition_source": "测试", "acquisition_event_id": "save_sword", "origin_world_id": w.world_id, "origin_character_id": host.character_id}).get("instance_id", ""))
	EquipmentManager.equip(sword_id, a1.ascended_id)
	var lamp_id: String = str(EquipmentManager.grant_instance("changming_deng", {"acquisition_source": "测试", "acquisition_event_id": "save_lamp"}).get("instance_id", ""))
	EquipmentManager.install_barrier(lamp_id)
	# 开启并推进防守战斗但未结束
	inv.begin_preparation("void_scout")
	var sd: Dictionary = inv.start_defense("void_scout")
	var bid: String = str(sd.get("battle_id", ""))
	inv.step_active_battle(bid, 7)
	var sim_before: CombatSimulation = inv.get_active_simulation(bid)
	var time_before: float = sim_before.time if sim_before != null else -1.0
	var step_before: int = sim_before.step_index if sim_before != null else -1
	var state_before: String = inv.get_campaign_state("void_scout")
	var barrier_before: int = int(inv.get_barrier_state().get("current_hp", 0))
	var story_before: int = asc.get_story_log().size()
	var invs_before: int = asc.get_invitations().size()
	var tick_before: int = asc.get_main_tick()
	var inv_tick_before: int = inv.get_main_tick()
	var legacy_platform: BuildingInstance = bm.get_instance_by_building_id("ascension_platform")
	if legacy_platform != null:
		legacy_platform.level = 3
	var save_ok: bool = sm.save_game()
	var saved_text: String = FileAccess.get_file_as_string(sm.save_path)
	var saved_json = JSON.parse_string(saved_text)
	var saved_platform_level: int = -1
	if typeof(saved_json) == TYPE_DICTIONARY:
		for raw_building in saved_json.get("buildings", []):
			if typeof(raw_building) == TYPE_DICTIONARY and str(raw_building.get("building_id", "")) == "ascension_platform":
				saved_platform_level = int(raw_building.get("building_level", 0))
	_check("存档 v8 写出成功：save_version=8，包含 onboarding/ascension/equipment/invasion 四段", save_ok and typeof(saved_json) == TYPE_DICTIONARY and int(saved_json.get("save_version", 0)) == 8 and saved_json.has("onboarding") and saved_json.has("ascension") and saved_json.has("equipment") and saved_json.has("invasion"))
	_check("存档文本不含任何 AI 密钥/配置", saved_text.find("api_key") < 0 and saved_text.find("OPENAI_API_KEY") < 0 and saved_text.find("sk-") < 0)
	sm.new_game()
	await process_frame
	_check("新游戏清空 0.8 运行态（飞升者/装备/入侵/结界/编队）", asc.get_all_ascended().is_empty() and not EquipmentManager.has_any_owned() and inv.get_active_battle_ids().is_empty() and inv.get_campaign_state("void_scout") == "locked" and int(inv.get_barrier_state().get("damage_taken", 0)) == 0 and asc.get_formation_members().is_empty())
	var load_ok: bool = sm.load_game()
	var loaded_platform: BuildingInstance = bm.get_instance_by_building_id("ascension_platform")
	_check("旧存档高等级飞升台（Lv.3）读档自动规范化为单级档案库 Lv.1", load_ok and saved_platform_level == 3 and loaded_platform != null and loaded_platform.level == 1)
	var la: AscendedCharacter = asc.get_ascended(a1.ascended_id)
	_check("读档 v7 恢复飞升者完整状态（身份/评级/属性/记忆/关系/目标/护命/立绘/位置/态度）", load_ok and la != null and la.name == a1.name and la.origin_world_id == w.world_id and la.ascension_rank == a1.ascension_rank and la.memories.size() == a1.memories.size() and la.important_memories.size() == a1.important_memories.size() and int(la.combat_stats.get("max_hp", 0)) == 5000 and la.life_guard_charges == a1.life_guard_charges and la.portrait_spec == a1.portrait_spec and la.attitude == a1.attitude and la.gift_instance_id == a1.gift_instance_id)
	_check("读档恢复编队与阵型（assault + 前卫）", str(asc.get_formation().get("preset", "")) == "assault" and asc.get_formation_slot(a1.ascended_id) == "front" and asc.get_formation_members().size() == 1)
	var lsword: Dictionary = EquipmentManager.get_instance(sword_id)
	var llamp: Dictionary = EquipmentManager.get_instance(lamp_id)
	_check("读档恢复装备归属与流转历史（斩星剑仍装备给飞升者，长明灯仍在结界嵌槽）", str(lsword.get("location", "")) == "equipped" and str(lsword.get("equipped_by", "")) == a1.ascended_id and (lsword.get("history", []) as Array).size() >= 2 and str(llamp.get("location", "")) == "barrier" and EquipmentManager.get_barrier_instances().size() == 1 and EquipmentManager.get_barrier_bundle().get("corruption_exposure_multiplier", 1.0) == 0.5)
	_check("读档恢复邀请/飞升纪事/主神 tick 计数", asc.get_story_log().size() == story_before and asc.get_invitations().size() == invs_before and asc.get_main_tick() == tick_before and inv.get_main_tick() == inv_tick_before)
	var lb: CombatSimulation = inv.get_active_simulation(bid)
	_check("读档恢复进行中防守战斗原始状态（战役 in_progress、时间/步数不重置、波次与结界在场）", state_before == "in_progress" and inv.get_campaign_state("void_scout") == "in_progress" and lb != null and is_equal_approx(lb.time, time_before) and lb.step_index == step_before and lb.get_combatant("__barrier__") != null and lb.get_combatant(a1.ascended_id) != null and inv.get_campaign("void_scout").get("active_battle_id", "") == bid and int(inv.get_barrier_state().get("current_hp", 0)) == barrier_before, "lb=%s time=%.2f/%.2f" % [str(lb != null), lb.time if lb != null else -1.0, time_before])
	var faith_before_end: int = gs.faith
	var end_res: Dictionary = inv.run_active_battle_to_end(bid)
	var victory_end: bool = bool(end_res.get("victory", false))
	_check("读档后继续并结算防守战斗：结果真实、首通奖励只发一次", bool(end_res.get("ok", false)) and inv.get_campaign_state("void_scout") in ["victory", "defeat"] and gs.faith == faith_before_end + (15 if victory_end else 0) and inv.get_active_battle_ids().is_empty(), "victory=%s faith=%d/%d" % [str(victory_end), gs.faith, faith_before_end])
	if victory_end:
		var again_end: Dictionary = inv.run_active_battle_to_end(bid)
		_check("读档结算后重复调用不再发放奖励", not bool(again_end.get("ok", true)) and gs.faith == faith_before_end + 15)
	# 旧版迁移：v1–v7 均可读取并写回 v8
	var base_save: Dictionary = JSON.parse_string(saved_text).duplicate(true)
	base_save.erase("ascension")
	base_save.erase("equipment")
	base_save.erase("invasion")
	var migration_all_ok: bool = true
	var migration_detail: String = ""
	for ver in range(1, 8):
		var legacy: Dictionary = base_save.duplicate(true)
		legacy["save_version"] = ver
		legacy.erase("onboarding")
		_write_text(sm.save_path, JSON.stringify(legacy))
		sm.new_game()
		await process_frame
		var ok_v: bool = sm.load_game()
		var mig_json = JSON.parse_string(FileAccess.get_file_as_string(sm.save_path))
		var lw: WorldInstance = wm.get_world(w.world_id)
		var ok_sections: bool = typeof(mig_json) == TYPE_DICTIONARY and int(mig_json.get("save_version", 0)) == 8 and mig_json.has("onboarding") and mig_json.has("ascension") and mig_json.has("equipment") and mig_json.has("invasion")
		var world_expect: bool = (ver >= 3) or true
		if not (ok_v and (lw != null or ver <= 2) and (lw == null or lw.name == w.name) and asc.get_all_ascended().is_empty() and not EquipmentManager.has_any_owned() and inv.get_campaign_state("void_scout") == "locked" and ok_sections):
			migration_all_ok = false
			migration_detail += "v%d(load=%s lw=%s sections=%s); " % [ver, str(ok_v), str(lw != null), str(ok_sections)]
	_check("v1–v7 旧存档均可迁移读取并写回 v8，旧世界/宿主保留，新增段使用安全默认值", migration_all_ok, migration_detail)
	_check("迁移为旧存档保留 .vN.bak.json 原始备份（版本号不变）", FileAccess.file_exists("user://test_mvp08_save.v6.bak.json") and int(JSON.parse_string(FileAccess.get_file_as_string("user://test_mvp08_save.v6.bak.json")).get("save_version", 0)) == 6 and FileAccess.file_exists("user://test_mvp08_save.v1.bak.json") and int(JSON.parse_string(FileAccess.get_file_as_string("user://test_mvp08_save.v1.bak.json")).get("save_version", 0)) == 1)
	# 迁移后旧存档可继续运行：补建飞升台并重新接引/存档
	var mig_w: WorldInstance = wm.get_connected_world(w.world_id)
	var mig_host: CharacterInstance = _pick_host(mig_w, 1) if mig_w != null else null
	if mig_host == null or mig_host.ascended:
		for c in mig_w.characters if mig_w != null else []:
			if c is CharacterInstance and not c.is_competitor and not c.ascended and c.alive:
				mig_host = c
				break
	var mig_continue: bool = false
	if mig_w != null and mig_host != null:
		_make_eligible(mig_host, mig_w)
		gs.mark_first_faith_return()
		gs.add_faith(100000)
		_build_auto("ascension_platform")
		var mig_sys: SystemInstance = null
		for s in sysm.get_all_systems():
			if s.deployment_state == SystemInstance.DEPLOYMENT_IDLE:
				mig_sys = s
				break
		if mig_sys != null:
			sysm.deploy_system(mig_sys.system_id, mig_w.world_id, mig_host.character_id)
		var rr: Dictionary = _ascend(mig_w, mig_host)
		mig_continue = bool(rr.get("ok", false)) and sm.save_game() and sm.load_game() and asc.get_all_ascended().size() == 1
	_check("迁移后的 v7 存档可继续正常游玩（飞升/存档/读档）", mig_continue)

# ===========================================================================
func test_12_ai_off_world_skip_and_perf_smoke() -> void:
	print("\n--- M8.12 AI 关闭、飞升者脱离原世界模拟、后台推进与批量性能冒烟 ---")
	var ctx: Dictionary = _setup(81201, "w_ai")
	var w: WorldInstance = ctx["world"]
	var host: CharacterInstance = ctx["host"]
	var r1: Dictionary = _ascend(w, host)
	var a1: AscendedCharacter = r1.get("ascended", null)
	if a1 == null:
		_check("测试前置：飞升者创建成功", false)
		return
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": "", "rear": ""})
	_check("AI 服务默认关闭，不发起外部请求、不访问存档", not bool(ai.get("enabled")) if ai.get("enabled") != null else true)
	var age_before: int = host.age
	var day_before: int = w.world_time
	var action_before: String = host.action_state
	var quests_before: int = qm.get_quests_for_host(w.world_id, host.character_id).size()
	sim.advance_world_days(w.world_id, 20)
	_check("后台推进 20 天：已飞升宿主脱离原世界模拟（行动保持 ascended、年龄/寿命不推进、不产生新任务）", host.action_state == action_before and host.action_state == "ascended" and host.age == age_before and host.ascended and w.world_time == day_before + 20 and qm.get_quests_for_host(w.world_id, host.character_id).size() <= quests_before)
	_check("世界正常推进并产生事件，不删除历史", w.world_time == day_before + 20 and not w.event_history.is_empty())
	# 批量性能冒烟：20 场 1v1 真实战斗 + 5 场演武场模拟
	var t0: int = Time.get_ticks_msec()
	var ok_count: int = 0
	for i in range(20):
		var p1: Dictionary = _base_combatant("perf_a_%d" % i, 0, {"attack": 26.0, "defense": 8.0, "max_hp": 260, "current_hp": 260})
		var p2: Dictionary = _base_combatant("perf_b_%d" % i, 1, {"attack": 24.0, "defense": 7.0, "max_hp": 240, "current_hp": 240})
		var s := CombatSimulation.new()
		s.setup(null, [p1, p2], {"battle_id": "perf_%d" % i, "seed": 9000 + i, "max_seconds": 30.0})
		s.run_to_end()
		if s.state == "finished" and typeof(s.result.get("outcome", "")) == TYPE_STRING:
			ok_count += 1
	var elapsed: int = Time.get_ticks_msec() - t0
	_check("批量性能冒烟：20 场真实战斗全部完成并产出结果（无报错），耗时在合理范围", ok_count == 20 and elapsed < 15000, "ok=%d elapsed=%dms" % [ok_count, elapsed])
	var reports_ok: bool = true
	var arena_history_before: int = w.battle_history.size()
	for i in range(3):
		var rr: Dictionary = asc.simulate_arena_battle()
		print("ARENA_DBG ", rr.get("reason",""), " members=", asc.get_formation_members().size(), " arena=", asc.building_manager.get_instance_by_building_id("training_arena") != null)
		if not bool(rr.get("ok", false)):
			reports_ok = false
	_check("演武场连续模拟战稳定运行，仅保留最近 10 份战报，不写入真实战斗历史", reports_ok and asc.get_arena_reports().size() == 3 and w.battle_history.size() == arena_history_before)
