extends SceneTree
## MVP 0.9 真实战斗视频录制辅助脚本（真实主场景 + 真实 BattlePanel 实时观战）
## 用法（图形模式 + Godot Movie Maker）：
##   $env:VIDEO_KIND="duel"     & $g --path . --fixed-fps 60 --write-movie artifacts/screenshots/0.9/videos/battle_duel.avi --script res://tests/audit_battle_video_09.gd
##   $env:VIDEO_KIND="3v3"      & $g --path . --fixed-fps 60 --write-movie artifacts/screenshots/0.9/videos/battle_3v3_black_tide.avi --script res://tests/audit_battle_video_09.gd
##   $env:VIDEO_KIND="overlord" & $g --path . --fixed-fps 60 --write-movie artifacts/screenshots/0.9/videos/battle_overlord.avi --script res://tests/audit_battle_video_09.gd
## 说明：所有战斗状态/伤害/结算均由真实 CombatSimulation 与 BattlePanel 驱动；设置/晋级/装备为审计夹具（与截图运行脚本同源）。
## 输出日志：tests/audit_video09_<kind>.log

const SAVE_PATH := "user://audit09_video_save.json"
var main: Node
var gs: Node
var bm: Node
var tm: Node
var sm: Node
var wm: Node
var sysm: Node
var em: Node
var sim: Node
var session: Node
var asc: Node
var inv: Node
var world: Node
var controller: Node
var ui: Control
var panels: Control
var cm: Node
var battle_panel: Control
var ritual: Control
var ai: Node
var kind: String = ""
var _log: Array = []

func _initialize() -> void:
	await _run()

func _wait_frames(count: int) -> void:
	for i in range(count):
		await process_frame

func _log_line(s: String) -> void:
	_log.append(s)
	print("[audit09 video] " + s)

func _build_auto(building_id: String) -> bool:
	if bm.get_instance_by_building_id(building_id) != null:
		return true
	for y in range(12):
		for x in range(12):
			if bm.can_build_at(building_id, Vector2i(x, y)):
				if bm.build(building_id, Vector2i(x, y)):
					return true
	return false

func _research_now(system_type_id: String) -> SystemInstance:
	if not sysm.start_research(system_type_id):
		return null
	var sys: SystemInstance = sysm.get_researching_system()
	if sys == null:
		return null
	for i in range(sys.research_total_ticks):
		sysm.on_main_tick()
	return sysm.get_system(sys.system_id)

func _pick_host(w: WorldInstance, index: int) -> CharacterInstance:
	var ids: Array = w.candidate_host_ids
	if ids.is_empty():
		return null
	return w.get_character(str(ids[clampi(index, 0, ids.size() - 1)]))

func _make_eligible(host: CharacterInstance, w: WorldInstance) -> void:
	host.alive = true
	host.demon_fallen = false
	host.corruption_stage = 0
	host.purification_state = "normal"
	host.system_suspended = false
	host.in_battle = false
	host.health = 100
	host.realm = w.get_realm_limit()
	host.cultivation_progress = StarConfig.get_realm_required_progress(host.realm)
	host.breakthrough_count = maxi(1, host.breakthrough_count)
	host.system_trust = 82
	if host.personal_goals.is_empty():
		host.personal_goals.append({"name": "登临本界绝巅", "state": "completed"})

func _ascend_host(w: WorldInstance, host: CharacterInstance) -> AscendedCharacter:
	_make_eligible(host, w)
	asc.invite_host(w.world_id, host.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	var r: Dictionary = asc.confirm_ascension(w.world_id, host.character_id)
	return r.get("ascended", null)

func _set_stats(a: AscendedCharacter, hp: int, atk: float, def: float, spd: float = 155.0) -> void:
	a.combat_stats = {"realm": 2, "max_hp": hp, "max_mp": 300, "attack": atk, "defense": def, "move_speed": spd, "attack_range": 112.0, "critical_rate": 0.2, "critical_multiplier": 1.9, "dodge": 0.08, "accuracy": 0.96}

func _base_setup() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	gs = main.get_node("GameState")
	bm = main.get_node("BuildingManager")
	tm = main.get_node("TickManager")
	sm = main.get_node("SaveManager")
	wm = main.get_node("WorldManager")
	sysm = main.get_node("SystemManager")
	em = main.get_node("EventManager")
	sim = main.get_node("WorldSimulation")
	session = main.get_node("WorldSessionController")
	asc = main.get_node("AscensionManager")
	inv = main.get_node("InvasionManager")
	world = main.get_node("World")
	controller = world.get_node("BuildModeController")
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")
	cm = main.get_node("CombatManager")
	battle_panel = main.get_node("BattleLayer/BattlePanel")
	ritual = main.get_node("UI/AscensionRitual")
	ai = main.get_node("AIServiceClient")
	ai.apply_settings({"enabled": false, "provider": "rule"})
	ai.reset_runtime_state()
	sm.save_path = SAVE_PATH
	sm.new_game()
	EquipmentManager.reset_runtime_state()
	asc.reset_runtime_state()
	inv.reset_runtime_state()
	tm.set_paused(true)
	gs.add_faith(100000000)
	gs.mark_first_faith_return()
	main.get_node("UI").visible = false
	main.get_node("World").visible = false

func _setup_world_and_ascended(need_two_worlds: bool = false, with_fallen: bool = false) -> Dictionary:
	_build_auto("observatory")
	_build_auto("projection_gate")
	_build_auto("system_lab")
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	if temple != null:
		bm.upgrade(temple.instance_id)
	_build_auto("ascension_platform")
	_build_auto("celestial_treasury")
	_build_auto("training_arena")
	_build_auto("divine_barrier")
	var def: WorldDefinition = wm.get_definition("qingyun_world")
	var w: WorldInstance = WorldGenerator.generate(def, 880101, "w_video", 1, {"competition": false, "corruption": false, "corruption_roll": false})
	var worlds: Array = [w]
	if need_two_worlds:
		var w2: WorldInstance = WorldGenerator.generate(def, 880102, "w_video_b", 1, {"competition": false, "corruption": false, "corruption_roll": false})
		worlds.append(w2)
	wm.restore_state([], worlds, 3, "", worlds.size())
	var sys: SystemInstance = _research_now("checkin_system")
	var h1: CharacterInstance = _pick_host(w, 0)
	sysm.deploy_system(sys.system_id, w.world_id, h1.character_id)
	var a1: AscendedCharacter = null
	_make_eligible(h1, w)
	asc.invite_host(w.world_id, h1.character_id, {"force_decision": "accepted", "ignore_cooldown": true})
	var c1: Dictionary = asc.confirm_ascension(w.world_id, h1.character_id)
	a1 = c1.get("ascended", null)
	var a2: AscendedCharacter = null
	var a3: AscendedCharacter = null
	var h2: CharacterInstance = _pick_host(w, 1)
	if h2 != null and sysm.deploy_system(sys.system_id, w.world_id, h2.character_id):
		a2 = _ascend_host(w, h2)
	var h3: CharacterInstance = _pick_host(w, 2)
	if h3 != null and sysm.deploy_system(sys.system_id, w.world_id, h3.character_id):
		a3 = _ascend_host(w, h3)
	if a2 == null:
		a2 = a1
	if a3 == null:
		a3 = a1
	asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
	var fallen: CharacterInstance = null
	if with_fallen:
		for c in w.characters:
			if c is CharacterInstance and c.alive and not c.ascended and not c.is_competitor and c.character_id != h1.character_id and c.character_id != h2.character_id and c.character_id != h3.character_id:
				fallen = c
				break
		if fallen != null:
			fallen.alive = true
			fallen.demon_fallen = true
			fallen.purification_state = "fallen"
			fallen.corruption_stage = 5
			fallen.consciousness = 12.0
			fallen.important_memories.append({"day": 5, "text": "曾在山门前与主神立誓守护同门。", "importance": 90})
			fallen.personal_history.append({"day": 5, "type": "demon_fallen", "text": "故人堕魔，化为天外之魔重返神域。"})
	return {"world": w, "a1": a1, "a2": a2, "a3": a3, "h1": h1}

func _run_battle_panel_until_done(max_frames: int, label: String) -> Dictionary:
	main.get_node("UI").visible = true
	main.get_node("World").visible = true
	battle_panel.visible = true
	var frames: int = 0
	var result_frames: int = 0
	while frames < max_frames:
		await process_frame
		frames += 1
		if bool(battle_panel.get("_result_shown")) or bool(battle_panel.get("_result_panel").visible if battle_panel.get("_result_panel") != null else false):
			result_frames += 1
			if result_frames >= 75 or frames >= max_frames:
				break
	var info: Dictionary = {"battle": label, "frames": frames, "result_shown": bool(battle_panel.get("_result_shown"))}
	_log_line("battle=%s frames=%d result_shown=%s" % [label, frames, str(info["result_shown"])])
	await _wait_frames(30)
	return info

func _run_duel() -> void:
	# 1v1 竞争世界宿主对决：真实竞争世界 + 真实 BattlePanel
	bm.build("observatory")
	bm.build("projection_gate")
	bm.build("system_lab")
	var gate: BuildingInstance = bm.get_instance_by_building_id("projection_gate")
	var obs: BuildingInstance = bm.get_instance_by_building_id("observatory")
	if obs != null:
		obs.enabled = true
	if gate != null:
		gate.enabled = true
		gate.level = 5
	var map_ok: bool = false
	wm.debug_force_competition = 1
	for attempt in range(12):
		var r: Dictionary = wm.explore_world()
		var w: WorldInstance = r.get("world", null)
		if w == null:
			break
		if w.is_competition_world() and w.get_competitor_hosts().size() > 0:
			wm.debug_force_competition = -1
			gs.request_accept_candidate(w.world_id)
			var comps: Array = w.get_competitor_hosts()
			var target: CharacterInstance = _pick_host(w, 0)
			var opp: CharacterInstance = comps[0]
			target.alive = true
			opp.alive = true
			target.health = 100
			opp.health = 100
			target.in_battle = false
			opp.in_battle = false
			var info: Dictionary = cm.start_battle(w, [target.character_id], [opp.character_id], {"seed": 41001, "defer_resolution": true, "source": {"type": "audit_video_duel"}})
			var bid: String = str(info.get("battle_id", ""))
			if bid == "":
				_log_line("duel start_battle failed: " + str(info.get("reason", "")))
				return
			battle_panel.open_live_battle(w.world_id, bid)
			_log_line("duel opened world=%s target=%s(%s) vs competitor=%s(%s) battle=%s" % [w.world_id, target.name, target.character_id, opp.name, opp.character_id, bid])
			map_ok = true
			break
		else:
			wm.abandon_candidate_round()
	if not map_ok:
		_log_line("duel setup failed")
		return
	await _run_battle_panel_until_done(1800, "1v1_host_duel")

func _run_invasion(campaign_id: String, with_fallen: bool) -> void:
	var data: Dictionary = await _setup_world_and_ascended(campaign_id == "demon_overlord", with_fallen)
	var a1: AscendedCharacter = data.get("a1", null)
	var a2: AscendedCharacter = data.get("a2", null)
	var a3: AscendedCharacter = data.get("a3", null)
	if a1 == null or a2 == null or a3 == null:
		_log_line("ascended setup failed")
		return
	if campaign_id == "black_tide":
		_set_stats(a1, 4200, 270.0, 95.0)
		_set_stats(a2, 4200, 270.0, 95.0)
		_set_stats(a3, 4200, 270.0, 95.0)
		asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
		# 先真实打完 void_scout 解锁 black_tide
		inv.refresh_campaign_triggers()
		inv.begin_preparation("void_scout")
		var sv: Dictionary = inv.start_defense("void_scout")
		var bv: String = str(sv.get("battle_id", ""))
		if bv != "":
			var simv: CombatSimulation = inv.get_active_simulation(bv)
			if simv != null and simv.state == "running":
				simv.run_to_end()
			inv.settle_active_battle(bv)
		inv.refresh_campaign_triggers()
	else:
		# 先真实打完 void_scout 和 black_tide 解锁 demon_overlord
		_set_stats(a1, 4200, 270.0, 95.0)
		_set_stats(a2, 4200, 270.0, 95.0)
		_set_stats(a3, 4200, 270.0, 95.0)
		for cid in ["void_scout", "black_tide"]:
			inv.refresh_campaign_triggers()
			if inv.get_campaign_state(cid) == "warning":
				inv.begin_preparation(cid)
			if inv.get_campaign_state(cid) in ["preparation", "recovery", "defeat"]:
				var rr: Dictionary = inv.start_defense(cid)
				var bid0: String = str(rr.get("battle_id", ""))
				if bid0 != "":
					var s0: CombatSimulation = inv.get_active_simulation(bid0)
					if s0 != null and s0.state == "running":
						s0.run_to_end()
					inv.settle_active_battle(bid0)
		inv.refresh_campaign_triggers()
		# 覆盖为更强的展示数值（与截图运行脚本一致，确保视频能展示完整波次/Boss 阶段）
		_set_stats(a1, 8000, 82.0, 150.0, 150.0)
		_set_stats(a2, 8000, 82.0, 150.0, 150.0)
		_set_stats(a3, 8000, 82.0, 150.0, 150.0)
		asc.set_formation("balanced", {"front": a1.ascended_id, "mid": a2.ascended_id, "rear": a3.ascended_id})
		inv.refresh_campaign_triggers()
	var st: String = inv.get_campaign_state(campaign_id)
	if st == "locked":
		_log_line(campaign_id + " still locked")
		return
	if st == "warning":
		inv.begin_preparation(campaign_id)
	var sd: Dictionary = inv.start_defense(campaign_id)
	var bid: String = str(sd.get("battle_id", ""))
	if bid == "":
		_log_line(campaign_id + " start_defense failed: " + str(sd.get("reason", "")))
		return
	_log_line("invasion %s battle=%s state=%s" % [campaign_id, bid, inv.get_campaign_state(campaign_id)])
	battle_panel.open_invasion_battle(bid)
	await _run_battle_panel_until_done(2400, campaign_id)

func _run() -> void:
	kind = OS.get_environment("VIDEO_KIND")
	if kind == "":
		kind = "duel"
	var t0: int = Time.get_ticks_msec()
	await _base_setup()
	if kind == "duel":
		await _run_duel()
	elif kind == "3v3":
		await _run_invasion("black_tide", false)
	elif kind == "overlord":
		await _run_invasion("demon_overlord", true)
	else:
		_log_line("unknown VIDEO_KIND=" + kind)
	var log_path: String = "res://tests/audit_video09_%s.log" % kind
	var f: FileAccess = FileAccess.open(log_path, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_log) + "\n")
		f.close()
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(SAVE_PATH + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH + suffix))
	_log_line("done kind=%s elapsed_ms=%d" % [kind, Time.get_ticks_msec() - t0])
	quit(0)
