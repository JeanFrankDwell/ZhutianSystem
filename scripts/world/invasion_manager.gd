class_name InvasionManager
extends Node
## 天外之魔入侵与神域防守（MVP 0.8）。
## 状态机：locked → warning → preparation → in_progress → victory / defeat → recovery（可重新备战）。
## 战斗复用 CombatSimulation 固定步长模拟器；神域结界是真实可被攻击的目标。

signal campaign_state_changed(campaign_id, state)
signal campaign_warning(campaign_id, data)
signal defense_started(battle_id, campaign_id)
signal defense_finished(campaign_id, result)
signal fallen_return_story(story)

const CONFIG_PATH := "res://data/invasion.json"

var config: Dictionary = {}
var world_manager: Node = null
var ascension_manager: Node = null
var main_line_manager: Node = null
var game_state: Node = null
var building_manager: Node = null
var event_manager: Node = null
var system_manager: Node = null

var _main_tick: int = 0
var _campaigns: Dictionary = {}
var _barrier: Dictionary = {"damage_taken": 0, "broken": false, "last_damage_tick": -1, "broken_tick": -1, "repair_count": 0}
var _active_sims: Dictionary = {}
var _active_meta: Dictionary = {}
var _settlement_ids: Dictionary = {}
var _battle_seq: int = 0
var _logs: Array = []
var _battle_records: Dictionary = {}
var _fallen: FallenHostReturnManager = FallenHostReturnManager.new()
var _last_trigger_refresh_tick: int = -1

func _ready() -> void:
	_ensure_refs()
	_load_config()
	var tm := get_parent().get_node_or_null("TickManager") if get_parent() != null else null
	if tm != null and tm.has_signal("tick"):
		if not tm.tick.is_connected(on_main_tick):
			tm.tick.connect(on_main_tick)
	_ensure_campaigns()

func _ensure_refs() -> void:
	var p := get_parent()
	if p == null:
		return
	if world_manager == null or not is_instance_valid(world_manager):
		world_manager = p.get_node_or_null("WorldManager")
	if ascension_manager == null or not is_instance_valid(ascension_manager):
		ascension_manager = p.get_node_or_null("AscensionManager")
	if main_line_manager == null or not is_instance_valid(main_line_manager):
		main_line_manager = p.get_node_or_null("MainLineManager")
	if game_state == null or not is_instance_valid(game_state):
		game_state = p.get_node_or_null("GameState")
	if building_manager == null or not is_instance_valid(building_manager):
		building_manager = p.get_node_or_null("BuildingManager")
	if event_manager == null or not is_instance_valid(event_manager):
		event_manager = p.get_node_or_null("EventManager")
	if system_manager == null or not is_instance_valid(system_manager):
		system_manager = p.get_node_or_null("SystemManager")
	_load_config()

func _load_config() -> void:
	if not config.is_empty():
		return
	config = _load_config_static()

static func _load_config_static() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func refresh_config() -> void:
	config = {}
	_load_config()

static func get_demon_unit_config(unit_id: String) -> Dictionary:
	var cfg: Dictionary = _load_config_static()
	var units: Dictionary = cfg.get("demon_units", {}) if typeof(cfg.get("demon_units", {})) == TYPE_DICTIONARY else {}
	var u = units.get(unit_id, {})
	return u if typeof(u) == TYPE_DICTIONARY else {}

func reset_runtime_state() -> void:
	_main_tick = 0
	_campaigns = {}
	_barrier = {"damage_taken": 0, "broken": false, "last_damage_tick": -1, "broken_tick": -1, "repair_count": 0}
	_active_sims = {}
	_active_meta = {}
	_settlement_ids = {}
	_battle_seq = 0
	_logs = []
	_battle_records = {}
	_fallen = FallenHostReturnManager.new()
	_last_trigger_refresh_tick = -1
	_ensure_campaigns()

func _ensure_campaigns() -> void:
	var raw = config.get("campaigns", [])
	if typeof(raw) != TYPE_ARRAY:
		return
	for c in raw:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cid: String = str(c.get("id", ""))
		if cid == "":
			continue
		if not _campaigns.has(cid):
			_campaigns[cid] = {
				"id": cid, "name": str(c.get("name", cid)), "order": int(c.get("order", 99)),
				"state": "locked", "unlocked_tick": -1, "warning_tick": -1, "prep_tick": -1,
				"start_tick": -1, "victory_tick": -1, "defeat_tick": -1, "recovery_tick": -1,
				"attempts": 0, "victories": 0, "defeats": 0, "reward_claimed": false,
				"reward_faith": int((c.get("victory_reward", {}) as Dictionary).get("faith", 0)) if typeof(c.get("victory_reward", {})) == TYPE_DICTIONARY else 0,
				"last_outcome": "", "last_failure_reason": "", "last_analysis": {}, "last_battle_id": "",
				"active_battle_id": "", "defense_results": [], "fallen_return": {}, "fallen_outcome": "",
				"first_clear_tick": -1,
			}

func get_config_campaign(campaign_id: String) -> Dictionary:
	var raw = config.get("campaigns", [])
	if typeof(raw) == TYPE_ARRAY:
		for c in raw:
			if typeof(c) == TYPE_DICTIONARY and str(c.get("id", "")) == campaign_id:
				return c
	return {}

func get_campaign_ids_in_order() -> Array:
	var out: Array = []
	var raw = config.get("campaigns", [])
	if typeof(raw) == TYPE_ARRAY:
		var arr: Array = []
		for c in raw:
			if typeof(c) == TYPE_DICTIONARY:
				arr.append(c)
		arr.sort_custom(func(a, b): return int(a.get("order", 99)) < int(b.get("order", 99)))
		for c in arr:
			out.append(str(c.get("id", "")))
	return out

func get_campaign(campaign_id: String) -> Dictionary:
	_ensure_campaigns()
	if _campaigns.has(campaign_id):
		return (_campaigns[campaign_id] as Dictionary).duplicate(true)
	return {}

func get_all_campaigns() -> Array:
	_ensure_campaigns()
	var out: Array = []
	for cid in get_campaign_ids_in_order():
		var c: Dictionary = get_campaign(cid)
		var cfg: Dictionary = get_config_campaign(cid)
		c["description"] = str(cfg.get("description", ""))
		c["prelude"] = str(cfg.get("prelude", ""))
		c["waves_count"] = (cfg.get("waves", []) as Array).size() if typeof(cfg.get("waves", [])) == TYPE_ARRAY else 0
		out.append(c)
	return out

func get_campaign_state(campaign_id: String) -> String:
	_ensure_campaigns()
	if not _campaigns.has(campaign_id):
		return ""
	return str((_campaigns[campaign_id] as Dictionary).get("state", "locked"))

func get_main_tick() -> int:
	return _main_tick

func get_logs() -> Array:
	return _logs.duplicate(true)

func _log(kind: String, data: Dictionary = {}) -> void:
	var entry: Dictionary = {"time": _main_tick, "kind": kind}
	entry.merge(data, true)
	_logs.append(entry)
	if _logs.size() > 500:
		_logs.pop_front()

# ---------------- 结界 ----------------

func _barrier_cfg() -> Dictionary:
	var b = config.get("barrier", {})
	return b if typeof(b) == TYPE_DICTIONARY else {}

func get_barrier_level() -> int:
	if building_manager == null:
		return 0
	var inst = building_manager.get_instance_by_building_id("divine_barrier")
	if inst == null:
		return 0
	return int(inst.level)

func _barrier_max_hp_for_level(level: int, segments: int, seg_hp: int) -> int:
	if level <= 0:
		return 0
	var bundle: Dictionary = EquipmentManager.get_barrier_bundle()
	return maxi(1, int(round(float(segments * seg_hp) * float(bundle.get("max_hp_multiplier", 1.0)))))

func get_barrier_state() -> Dictionary:
	var bcfg: Dictionary = _barrier_cfg()
	var level: int = get_barrier_level()
	var segments: int = maxi(1, int(bcfg.get("base_segments", 3)))
	var seg_hp: int = int(bcfg.get("segment_hp", 140)) + maxi(0, level - 1) * int(bcfg.get("hp_per_building_level", 45))
	var max_hp: int = _barrier_max_hp_for_level(level, segments, seg_hp)
	var damage: int = clampi(int(_barrier.get("damage_taken", 0)), 0, maxi(0, max_hp))
	var cur_hp: int = maxi(0, max_hp - damage)
	var broken: bool = level > 0 and cur_hp <= 0
	var bundle: Dictionary = EquipmentManager.get_barrier_bundle()
	var dmg_mult: float = float(bundle.get("damage_multiplier", 1.0))
	return {
		"available": level > 0, "level": level, "name": str(bcfg.get("name", "神域结界")),
		"segments": segments, "segment_hp": seg_hp, "max_hp": max_hp, "current_hp": cur_hp,
		"damage_taken": damage, "broken": broken, "damage_multiplier": dmg_mult,
		"damage_reduction": clampf(1.0 - dmg_mult, 0.0, 0.9),
		"corruption_exposure_multiplier": float(bundle.get("corruption_exposure_multiplier", 1.0)),
		"installed": bundle.get("items", []).duplicate(true), "sockets": EquipmentManager.get_barrier_sockets(),
		"last_damage_tick": int(_barrier.get("last_damage_tick", -1)), "repair_count": int(_barrier.get("repair_count", 0)),
	}

func repair_barrier() -> Dictionary:
	_barrier["damage_taken"] = 0
	_barrier["broken"] = false
	_barrier["repair_count"] = int(_barrier.get("repair_count", 0)) + 1
	_barrier["repair_tick"] = _main_tick
	_log("barrier_repaired", {"tick": _main_tick})
	campaign_state_changed.emit("", "")
	return {"ok": true, "barrier": get_barrier_state()}

func _apply_barrier_damage_result(max_hp: int, barrier_hp: int) -> void:
	var dmg: int = clampi(max_hp - maxi(0, barrier_hp), 0, maxi(0, max_hp))
	_barrier["damage_taken"] = dmg
	_barrier["broken"] = max_hp > 0 and barrier_hp <= 0
	_barrier["last_damage_tick"] = _main_tick
	if bool(_barrier["broken"]):
		_barrier["broken_tick"] = _main_tick

# ---------------- 触发与状态机 ----------------

func _trigger_satisfied(campaign_cfg: Dictionary) -> bool:
	var trig: Dictionary = campaign_cfg.get("trigger", {}) if typeof(campaign_cfg.get("trigger", {})) == TYPE_DICTIONARY else {}
	var ttype: String = str(trig.get("type", ""))
	match ttype:
		"first_ascension":
			if ascension_manager == null:
				return false
			return ascension_manager.get_all_ascended().size() >= 1
		"campaign_victory":
			var prev: String = str(trig.get("campaign", ""))
			if get_campaign_state(prev) != "victory":
				return false
			var req_step: String = str(trig.get("mainline_required", ""))
			if req_step != "" and main_line_manager != null and main_line_manager.has_method("is_step_completed"):
				if not bool(main_line_manager.is_step_completed(req_step)):
					return false
			var min_worlds: int = int(trig.get("min_discovered_worlds", 0))
			if min_worlds > 0:
				if world_manager == null or not world_manager.has_method("get_discovered_world_count"):
					return false
				if int(world_manager.get_discovered_world_count()) < min_worlds:
					return false
			return true
		_:
			return false

func refresh_campaign_triggers(force: bool = false) -> Array:
	_ensure_refs()
	_ensure_campaigns()
	var newly: Array = []
	for cid in get_campaign_ids_in_order():
		var camp: Dictionary = _campaigns[cid]
		if str(camp.get("state", "")) != "locked":
			continue
		var cfg: Dictionary = get_config_campaign(cid)
		if _trigger_satisfied(cfg):
			camp["state"] = "warning"
			camp["unlocked_tick"] = _main_tick
			camp["warning_tick"] = _main_tick
			_campaigns[cid] = camp
			var text: String = "天外之魔入侵预警：%s。%s" % [str(cfg.get("name", cid)), str(cfg.get("prelude", cfg.get("description", "")))]
			_log("campaign_warning", {"campaign_id": cid, "text": text})
			newly.append(cid)
			if event_manager != null and event_manager.has_method("record_main_event"):
				event_manager.record_main_event("invasion_warning", [], {"campaign_id": cid}, {"_narrative": text})
			campaign_warning.emit(cid, {"campaign_id": cid, "name": str(cfg.get("name", cid)), "text": text, "prelude": str(cfg.get("prelude", ""))})
			campaign_state_changed.emit(cid, "warning")
	if not newly.is_empty() and main_line_manager != null and main_line_manager.has_method("refresh"):
		main_line_manager.refresh()
	return newly

func begin_preparation(campaign_id: String) -> Dictionary:
	_ensure_campaigns()
	if not _campaigns.has(campaign_id):
		return {"ok": false, "reason": "战役不存在"}
	var camp: Dictionary = _campaigns[campaign_id]
	var st: String = str(camp.get("state", "locked"))
	if st == "locked":
		refresh_campaign_triggers()
		st = str(camp.get("state", "locked"))
	if not (st in ["warning", "preparation", "defeat", "recovery"]):
		return {"ok": false, "reason": "当前状态无法进入备战：" + st}
	if get_barrier_level() <= 0:
		return {"ok": false, "reason": "尚未建造神域结界"}
	camp["state"] = "preparation"
	camp["prep_tick"] = _main_tick
	_campaigns[campaign_id] = camp
	campaign_state_changed.emit(campaign_id, "preparation")
	_log("preparation_started", {"campaign_id": campaign_id})
	return {"ok": true, "campaign_id": campaign_id, "state": "preparation", "barrier": get_barrier_state()}

func acknowledge_defeat(campaign_id: String) -> Dictionary:
	_ensure_campaigns()
	if not _campaigns.has(campaign_id):
		return {"ok": false, "reason": "战役不存在"}
	var camp: Dictionary = _campaigns[campaign_id]
	if str(camp.get("state", "")) != "defeat":
		return {"ok": false, "reason": "当前不是失败状态"}
	camp["state"] = "recovery"
	camp["recovery_tick"] = _main_tick
	_campaigns[campaign_id] = camp
	campaign_state_changed.emit(campaign_id, "recovery")
	_log("recovery_started", {"campaign_id": campaign_id})
	return {"ok": true, "campaign_id": campaign_id, "state": "recovery"}

func on_ascension_completed(_ascended) -> void:
	refresh_campaign_triggers()

func on_main_tick() -> void:
	_main_tick += 1
	_ensure_campaigns()
	for cid in _campaigns.keys():
		var camp: Dictionary = _campaigns[cid]
		if str(camp.get("state", "")) == "defeat":
			camp["state"] = "recovery"
			camp["recovery_tick"] = _main_tick
			_campaigns[cid] = camp
			campaign_state_changed.emit(cid, "recovery")
	# 主动刷新已解锁的后续战役（避免依赖外部调用）
	if _last_trigger_refresh_tick != _main_tick:
		_last_trigger_refresh_tick = _main_tick
		refresh_campaign_triggers()

func advance_ticks(count: int) -> void:
	for i in range(maxi(0, count)):
		on_main_tick()

# ---------------- 构建防守战斗 ----------------

func _formation_slot_position(slot_id: String, index: int) -> Dictionary:
	var arena: Dictionary = SkillDefinition.get_config().get("arena", {}) if typeof(SkillDefinition.get_config().get("arena", {})) == TYPE_DICTIONARY else {}
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var x_ratio: float = 0.30 if slot_id == "front" else (0.38 if slot_id == "mid" else 0.46)
	var y_off: float = 0.0
	if slot_id == "mid":
		y_off = -96.0
	elif slot_id == "rear":
		y_off = 96.0
	if index > 0:
		y_off += float(index) * 40.0
	return {"x": w * x_ratio, "y": h * 0.5 + y_off}

func _build_ascended_defense_participants(formation_effects: Dictionary, barrier_bundle: Dictionary, barrier_state: Dictionary) -> Dictionary:
	var participants: Array = []
	var participant_ids: Array = []
	if ascension_manager == null:
		return {"participants": participants, "ids": participant_ids}
	var members: Array = ascension_manager.get_formation_members()
	for idx in range(members.size()):
		var m: Dictionary = members[idx]
		var a: AscendedCharacter = m.get("ascended", null)
		if a == null:
			continue
		var slot: String = str(m.get("slot", "front"))
		var data: Dictionary = ascension_manager.build_ascended_combatant_data(a, 0, slot, formation_effects)
		data["_custom"] = true
		data["position"] = _formation_slot_position(slot, idx)
		data["corruption_exposure_multiplier"] = float(data.get("corruption_exposure_multiplier", 1.0)) * float(barrier_state.get("corruption_exposure_multiplier", 1.0))
		data["target_weights"] = {"low_hp": 1.0, "barrier": 0.0}
		# 结界存在时，飞升者不应主动把结界当作目标（同队，不会出现在敌人列表）
		participants.append(data)
		participant_ids.append(a.ascended_id)
	return {"participants": participants, "ids": participant_ids}

func _build_barrier_participant(barrier_state: Dictionary, formation_effects: Dictionary) -> Dictionary:
	var arena: Dictionary = SkillDefinition.get_config().get("arena", {}) if typeof(SkillDefinition.get_config().get("arena", {})) == TYPE_DICTIONARY else {}
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var bcfg: Dictionary = _barrier_cfg()
	var max_hp: int = int(barrier_state.get("max_hp", 0))
	var current_hp: int = int(barrier_state.get("current_hp", max_hp))
	if current_hp <= 0 or bool(barrier_state.get("broken", false)):
		current_hp = max_hp
	var dmg_mult: float = float(barrier_state.get("damage_multiplier", 1.0)) * float(formation_effects.get("barrier_damage_multiplier", 1.0))
	var reduction: float = clampf(1.0 - dmg_mult, 0.0, 0.9)
	var data: Dictionary = {
		"_custom": true, "character_id": "__barrier__", "name": str(barrier_state.get("name", "神域结界")),
		"team_id": 0, "school": "barrier", "realm": 2,
		"max_hp": max_hp, "current_hp": current_hp, "max_mp": 0, "current_mp": 0,
		"attack": 0.0, "defense": 0.0, "move_speed": 0.0, "attack_range": 0.0,
		"critical_rate": 0.0, "critical_multiplier": 1.0, "dodge": 0.0, "accuracy": 0.0,
		"radius": float(bcfg.get("radius", 38.0)), "equipped_skills": [],
		"combat_preferences": {"aggression": 0.0, "caution": 1.0, "preferred_range": 0.0, "retreat_hp_ratio": 0.0},
		"is_barrier": true, "tags": ["barrier", "structure"], "damage_reduction": reduction,
		"visual": {"shape": "barrier", "color": "#66d9ff", "accent": "#ffd76a"},
		"position": {"x": w * float(bcfg.get("x_ratio", 0.10)), "y": h * float(bcfg.get("y_ratio", 0.5))},
	}
	return data

func _build_enemy_unit(unit_id: String, count_index: int, wave_idx: int, campaign_id: String) -> Dictionary:
	var u: Dictionary = get_demon_unit_config(unit_id)
	if u.is_empty():
		return {}
	var skills: Array = (u.get("equipped_skills", []) as Array).duplicate() if typeof(u.get("equipped_skills", [])) == TYPE_ARRAY else []
	return {
		"_custom": true,
		"character_id": "inv_%s_w%d_%s_%d" % [campaign_id, wave_idx, unit_id, count_index],
		"name": str(u.get("name", unit_id)), "team_id": 1, "school": str(u.get("school", "body")),
		"realm": int(u.get("realm", 2)), "max_hp": int(u.get("max_hp", 150)), "current_hp": int(u.get("max_hp", 150)),
		"max_mp": int(u.get("max_mp", 60)), "current_mp": int(u.get("max_mp", 60)),
		"attack": float(u.get("attack", 18.0)), "defense": float(u.get("defense", 6.0)),
		"move_speed": float(u.get("move_speed", 120.0)), "attack_range": float(u.get("attack_range", 78.0)),
		"critical_rate": float(u.get("critical_rate", 0.06)), "critical_multiplier": float(u.get("critical_multiplier", 1.5)),
		"dodge": float(u.get("dodge", 0.04)), "accuracy": float(u.get("accuracy", 0.92)),
		"equipped_skills": skills,
		"combat_preferences": {"aggression": float(u.get("aggression", 0.7)), "caution": float(u.get("caution", 0.35)), "preferred_range": float(u.get("preferred_range", 80.0)), "retreat_hp_ratio": 0.12},
		"is_demon": true, "is_boss": bool(u.get("is_boss", false)), "tags": (u.get("tags", ["demon"]) as Array).duplicate() if typeof(u.get("tags", [])) == TYPE_ARRAY else ["demon"],
		"visual": (u.get("visual", {}) as Dictionary).duplicate(true) if typeof(u.get("visual", {})) == TYPE_DICTIONARY else {},
		"target_weights": (u.get("target_weights", {}) as Dictionary).duplicate(true) if typeof(u.get("target_weights", {})) == TYPE_DICTIONARY else {},
		"prefer_barrier": bool(u.get("prefer_barrier", false)),
		"ai_role": "guard" if unit_id == "demon_guard" else "",
	}

func _build_waves(campaign_cfg: Dictionary, campaign_id: String) -> Dictionary:
	var waves_out: Array = []
	var raw_waves = campaign_cfg.get("waves", [])
	var allow_fallen: bool = campaign_id == "demon_overlord" or int(campaign_cfg.get("order", 0)) >= 3
	var fallen_candidate: Dictionary = {}
	if allow_fallen:
		fallen_candidate = _fallen.find_candidate(world_manager)
	var fallen_used: bool = false
	var fallen_meta: Dictionary = {}
	var prebattle_story: Dictionary = {}
	var fallen_enemy: Dictionary = {}
	if not fallen_candidate.is_empty():
		fallen_enemy = _fallen.build_enemy_data(world_manager, fallen_candidate, campaign_id)
		prebattle_story = _fallen.compose_prebattle_story(fallen_candidate, config)
	if typeof(raw_waves) == TYPE_ARRAY:
		for wi in range(raw_waves.size()):
			var wcfg = raw_waves[wi]
			if typeof(wcfg) != TYPE_DICTIONARY:
				continue
			var parts: Array = []
			var enemy_entries = wcfg.get("enemies", [])
			if typeof(enemy_entries) == TYPE_ARRAY:
				for entry in enemy_entries:
					if typeof(entry) != TYPE_DICTIONARY:
						continue
					var unit_id: String = str(entry.get("unit", ""))
					var count: int = int(entry.get("count", 1))
					if unit_id == "demon_overlord" and not fallen_enemy.is_empty() and not fallen_used:
						fallen_used = true
						var fd: Dictionary = fallen_enemy.duplicate(true)
						fd["team_id"] = 1
						fd["_custom"] = true
						parts.append(fd)
						fallen_meta = {
							"world_id": str(fallen_candidate["world"].world_id), "character_id": str(fallen_candidate["host"].character_id),
							"name": str(fallen_candidate["host"].name), "enemy_id": str(fd.get("character_id", "")),
							"story": prebattle_story, "wave_index": wi,
						}
						continue
					for i in range(maxi(1, count)):
						var ed: Dictionary = _build_enemy_unit(unit_id, i, wi, campaign_id)
						if not ed.is_empty():
							parts.append(ed)
			waves_out.append({"delay": float(wcfg.get("delay", 0.0)), "participants": parts, "wave_index": wi})
	if not fallen_candidate.is_empty() and fallen_meta.is_empty() and not fallen_enemy.is_empty():
		# 若战役没有 Boss 占位，则追加到最后一波作为特殊敌人
		if waves_out.is_empty():
			waves_out.append({"delay": 0.0, "participants": [], "wave_index": 0})
		var last_idx: int = waves_out.size() - 1
		var fd2: Dictionary = fallen_enemy.duplicate(true)
		fd2["team_id"] = 1
		fd2["_custom"] = true
		(waves_out[last_idx]["participants"] as Array).append(fd2)
		fallen_meta = {
			"world_id": str(fallen_candidate["world"].world_id), "character_id": str(fallen_candidate["host"].character_id),
			"name": str(fallen_candidate["host"].name), "enemy_id": str(fd2.get("character_id", "")),
			"story": prebattle_story, "wave_index": last_idx,
		}
	return {"waves": waves_out, "fallen_meta": fallen_meta, "prebattle_story": prebattle_story}

func start_defense(campaign_id: String) -> Dictionary:
	_ensure_refs()
	_load_config()
	_ensure_campaigns()
	if not _campaigns.has(campaign_id):
		return {"ok": false, "reason": "战役不存在"}
	var camp: Dictionary = _campaigns[campaign_id]
	var st: String = str(camp.get("state", "locked"))
	if st == "locked":
		refresh_campaign_triggers()
		st = str(camp.get("state", "locked"))
	if not (st in ["preparation", "recovery", "defeat"]):
		if st == "warning":
			return {"ok": false, "reason": "请先完成备战（warning → preparation）"}
		return {"ok": false, "reason": "当前状态无法开始防守：" + st}
	if get_barrier_level() <= 0:
		return {"ok": false, "reason": "尚未建造神域结界"}
	var barrier_state: Dictionary = get_barrier_state()
	if bool(barrier_state.get("broken", false)) or int(barrier_state.get("current_hp", 0)) <= 0:
		# 失败/恢复后重新挑战：战前修复结界
		repair_barrier()
		barrier_state = get_barrier_state()
	if ascension_manager == null:
		return {"ok": false, "reason": "飞升系统未就绪"}
	var members: Array = ascension_manager.get_formation_members()
	if members.is_empty():
		return {"ok": false, "reason": "编队为空，请先在神庭演武场安排飞升者"}
	var formation_effects: Dictionary = ascension_manager.get_formation_effects()
	var barrier_bundle: Dictionary = EquipmentManager.get_barrier_bundle()
	var barrier_participant: Dictionary = _build_barrier_participant(barrier_state, formation_effects)
	var asc_result: Dictionary = _build_ascended_defense_participants(formation_effects, barrier_bundle, barrier_state)
	var participants: Array = [barrier_participant]
	participants.append_array(asc_result.get("participants", []))
	var campaign_cfg: Dictionary = get_config_campaign(campaign_id)
	var waves_result: Dictionary = _build_waves(campaign_cfg, campaign_id)
	var waves_out: Array = waves_result.get("waves", [])
	var fallen_meta: Dictionary = waves_result.get("fallen_meta", {})
	# 战斗 ID 与确定性种子
	_battle_seq += 1
	var battle_id: String = "inv_%s_%03d" % [campaign_id, _battle_seq]
	var seed_str: String = "invasion|%s|%d|%d|%d" % [campaign_id, int(camp.get("attempts", 0)) + 1, _main_tick, _battle_seq]
	var seed_val: int = absi(int(hash(seed_str))) % 2147483646 + 1
	var arena: Dictionary = SkillDefinition.get_config().get("arena", {}) if typeof(SkillDefinition.get_config().get("arena", {})) == TYPE_DICTIONARY else {}
	var max_seconds: float = float(campaign_cfg.get("max_seconds", 75.0))
	var sim := CombatSimulation.new()
	sim.setup(null, participants, {
		"battle_id": battle_id, "world_id": "main", "seed": seed_val, "objective": "defend_barrier",
		"waves": waves_out, "max_seconds": max_seconds,
		"source": {"type": "invasion_defense", "campaign_id": campaign_id, "threshold": "main",
			"formation_preset": str((ascension_manager.get_formation() as Dictionary).get("preset", "balanced")),
			"formation_effects": formation_effects.duplicate(true), "fallen_return": fallen_meta.duplicate(true)},
	})
	# setup 后修正结界初始位置/血量（确保与结界状态一致）
	var barrier_c: CombatantState = sim.get_combatant("__barrier__")
	if barrier_c != null:
		barrier_c.max_hp = int(barrier_state.get("max_hp", barrier_c.max_hp))
		barrier_c.current_hp = int(barrier_participant.get("current_hp", barrier_c.max_hp))
		barrier_c.damage_reduction = float(barrier_participant.get("damage_reduction", 0.0))
	camp["attempts"] = int(camp.get("attempts", 0)) + 1
	camp["state"] = "in_progress"
	camp["active_battle_id"] = battle_id
	camp["last_battle_id"] = battle_id
	camp["start_tick"] = _main_tick
	camp["fallen_return"] = fallen_meta.duplicate(true) if not fallen_meta.is_empty() else {}
	_campaigns[campaign_id] = camp
	_active_sims[battle_id] = sim
	_active_meta[battle_id] = {
		"campaign_id": campaign_id, "participant_ids": asc_result.get("ids", []),
		"fallen_meta": fallen_meta.duplicate(true), "barrier_max_hp": int(barrier_state.get("max_hp", 0)),
		"barrier_start_hp": int(barrier_participant.get("current_hp", 0)),
	}
	_log("defense_started", {"campaign_id": campaign_id, "battle_id": battle_id, "ascended": asc_result.get("ids", []), "waves": waves_out.size(), "fallen_return": not fallen_meta.is_empty()})
	if not fallen_meta.is_empty() and not (fallen_meta.get("story", {}) as Dictionary).is_empty():
		fallen_return_story.emit(fallen_meta.get("story", {}))
		campaign_warning.emit(campaign_id, {"campaign_id": campaign_id, "name": "故人归来", "text": str((fallen_meta.get("story", {}) as Dictionary).get("title", "故人归来")), "story": fallen_meta.get("story", {})})
	defense_started.emit(battle_id, campaign_id)
	campaign_state_changed.emit(campaign_id, "in_progress")
	return {"ok": true, "battle_id": battle_id, "campaign_id": campaign_id, "simulation": sim, "snapshot": sim.get_snapshot_for_view(), "fallen_return": fallen_meta, "formation_effects": formation_effects, "barrier": get_barrier_state()}

func get_active_simulation(battle_id: String) -> CombatSimulation:
	return _active_sims.get(battle_id, null)

func get_active_meta(battle_id: String) -> Dictionary:
	return (_active_meta.get(battle_id, {}) as Dictionary).duplicate(true)

func get_active_battle_ids() -> Array:
	return _active_sims.keys()

func step_active_battle(battle_id: String, steps: int = 1) -> Dictionary:
	var sim: CombatSimulation = _active_sims.get(battle_id, null)
	if sim == null:
		return {"ok": false, "reason": "战斗不存在"}
	for i in range(maxi(1, steps)):
		if sim.state != "running":
			break
		sim.step()
	if sim.state == "finished":
		return {"ok": true, "finished": true, "result": sim.result, "snapshot": sim.get_snapshot_for_view()}
	return {"ok": true, "finished": false, "snapshot": sim.get_snapshot_for_view()}

func run_active_battle_to_end(battle_id: String) -> Dictionary:
	var sim: CombatSimulation = _active_sims.get(battle_id, null)
	if sim == null:
		return {"ok": false, "reason": "战斗不存在"}
	if sim.state == "running":
		sim.run_to_end()
	return settle_active_battle(battle_id)

func settle_active_battle(battle_id: String) -> Dictionary:
	var sim: CombatSimulation = _active_sims.get(battle_id, null)
	if sim == null:
		return {"ok": false, "reason": "战斗不存在"}
	if sim.state != "finished":
		return {"ok": false, "reason": "战斗尚未结束"}
	if _settlement_ids.has(battle_id):
		var meta0: Dictionary = _active_meta.get(battle_id, {})
		return {"ok": true, "already_settled": true, "campaign_id": str(meta0.get("campaign_id", "")), "settlement_id": "inv_settle:" + battle_id}
	var meta: Dictionary = _active_meta.get(battle_id, {})
	var campaign_id: String = str(meta.get("campaign_id", ""))
	if not _campaigns.has(campaign_id):
		return {"ok": false, "reason": "战役不存在"}
	var camp: Dictionary = _campaigns[campaign_id]
	var cfg: Dictionary = get_config_campaign(campaign_id)
	var result: Dictionary = sim.result
	var victory: bool = str(result.get("outcome", "")) == "victory" and int(result.get("winner_team_id", -1)) == 0
	var max_hp: int = int(meta.get("barrier_max_hp", get_barrier_state().get("max_hp", 0)))
	var barrier_hp: int = int(result.get("barrier_hp", 0))
	_apply_barrier_damage_result(max_hp, barrier_hp)
	# 飞升者结算：原世界死亡与神域防守负伤严格区分；不删除飞升者
	var asc_results: Array = []
	for aid in meta.get("participant_ids", []):
		var a: AscendedCharacter = ascension_manager.get_ascended(str(aid)) if ascension_manager != null else null
		if a == null:
			continue
		var c: CombatantState = sim.get_combatant(str(aid))
		var life_guard_used: bool = c != null and c.life_guard_triggered
		if life_guard_used and a.life_guard_charges > 0:
			a.life_guard_charges -= 1
		var revive_used: bool = c != null and c.revive_used
		if not victory:
			ascension_manager.injure_ascended(a.ascended_id, -1, "神域防守失败负伤")
		elif c != null and (not c.alive or c.escaped):
			ascension_manager.injure_ascended(a.ascended_id, 4, "神域防守重伤")
		elif c != null and c.hp_ratio() < 0.35 and not a.is_injured():
			a.injury_state = "recovering"
			a.injury_until_tick = ascension_manager.get_main_tick() + 3
			a.deployment_state = "recovering"
			a.current_role = "恢复中"
			a.refresh_combat_stats()
		asc_results.append({"ascended_id": a.ascended_id, "name": a.name, "alive": c.alive if c != null else true, "hp": c.current_hp if c != null else 0, "max_hp": c.max_hp if c != null else 0, "life_guard_triggered": life_guard_used, "life_guard_charges_left": a.life_guard_charges, "equipment_revive_used": revive_used, "injury_state": a.injury_state})
	# 故人归来结算
	var fallen_meta: Dictionary = meta.get("fallen_meta", {})
	var fallen_result: Dictionary = {}
	if not fallen_meta.is_empty() and world_manager != null:
		var fw: WorldInstance = world_manager.get_world(str(fallen_meta.get("world_id", "")))
		if fw == null:
			fw = world_manager.get_archived_world(str(fallen_meta.get("world_id", "")))
		var fh: CharacterInstance = fw.get_character(str(fallen_meta.get("character_id", ""))) if fw != null else null
		if fw != null and fh != null:
			var fc: CombatantState = sim.get_combatant(str(fallen_meta.get("enemy_id", "")))
			var outcome: String = _fallen.resolve_outcome(fh, fw, fc, victory)
			fallen_result = _fallen.apply_outcome(world_manager, fh, fw, outcome, battle_id, _main_tick)
			camp["fallen_outcome"] = outcome
	# 战役状态与失败原因
	var analysis: Dictionary = {
		"battle_id": battle_id, "outcome": str(result.get("outcome", "")), "finish_reason": str(result.get("finish_reason", "")),
		"barrier_hp": barrier_hp, "barrier_max_hp": max_hp, "barrier_alive": bool(result.get("barrier_alive", false)),
		"waves_spawned": int(result.get("waves_spawned", 0)), "waves_total": int(result.get("waves_total", 0)),
		"waves_all_spawned": bool(result.get("waves_all_spawned", false)), "duration": float(result.get("duration", 0.0)),
		"ascended": asc_results, "fallen_return": fallen_result,
	}
	var failure_reason: String = ""
	if victory:
		camp["state"] = "victory"
		camp["victories"] = int(camp.get("victories", 0)) + 1
		camp["last_outcome"] = "victory"
		camp["victory_tick"] = _main_tick
		if int(camp.get("first_clear_tick", -1)) < 0:
			camp["first_clear_tick"] = _main_tick
		if not bool(camp.get("reward_claimed", false)):
			camp["reward_claimed"] = true
			var faith_reward: int = int(camp.get("reward_faith", 0))
			if faith_reward > 0 and game_state != null and game_state.has_method("add_faith"):
				game_state.add_faith(faith_reward)
			analysis["faith_reward"] = faith_reward
		var narrative: String = "神域防守胜利：%s 被击退。结界剩余 %d/%d，参战飞升者 %d 人，负伤者已进入恢复流程；未删除任何飞升者。" % [str(cfg.get("name", campaign_id)), barrier_hp, max_hp, asc_results.size()]
		if not fallen_result.is_empty():
			narrative += "\n" + str(fallen_result.get("text", ""))
		if event_manager != null and event_manager.has_method("record_main_event"):
			event_manager.record_main_event("invasion_victory", [], {"campaign_id": campaign_id, "battle_id": battle_id}, {"_narrative": narrative})
		_log("defense_victory", {"campaign_id": campaign_id, "battle_id": battle_id, "barrier_hp": barrier_hp, "fallen_outcome": str(camp.get("fallen_outcome", ""))})
	else:
		camp["state"] = "defeat"
		camp["defeats"] = int(camp.get("defeats", 0)) + 1
		camp["last_outcome"] = "defeat"
		camp["defeat_tick"] = _main_tick
		var fr: String = str(result.get("finish_reason", ""))
		if fr == "barrier_destroyed" or barrier_hp <= 0:
			failure_reason = "神域结界被击破"
		elif fr == "defenders_wiped":
			failure_reason = "防线飞升者全部失去战斗力"
		elif fr == "timeout" or str(result.get("outcome", "")) == "timeout":
			failure_reason = "防守超时，未能清除全部魔潮"
		elif str(result.get("outcome", "")) == "draw":
			failure_reason = "战斗陷入僵持"
		else:
			failure_reason = "防线失守（战斗结果：%s）" % str(result.get("outcome", ""))
		camp["last_failure_reason"] = failure_reason
		camp["last_analysis"] = analysis.duplicate(true)
		var narrative2: String = "神域防守失败：%s。原因：%s。结界受损 %d/%d，参战飞升者均负伤（非死亡），可调整编队后重新挑战。" % [str(cfg.get("name", campaign_id)), failure_reason, barrier_hp, max_hp]
		if not fallen_result.is_empty():
			narrative2 += "\n" + str(fallen_result.get("text", ""))
		if event_manager != null and event_manager.has_method("record_main_event"):
			event_manager.record_main_event("invasion_defeat", [], {"campaign_id": campaign_id, "battle_id": battle_id, "reason": failure_reason}, {"_narrative": narrative2})
		_log("defense_defeat", {"campaign_id": campaign_id, "battle_id": battle_id, "reason": failure_reason, "barrier_hp": barrier_hp})
	var result_record: Dictionary = {
		"battle_id": battle_id, "campaign_id": campaign_id, "outcome": "victory" if victory else "defeat",
		"failure_reason": failure_reason, "analysis": analysis, "result": result.duplicate(true),
		"ascended": asc_results, "fallen_return": fallen_result, "tick": _main_tick,
		"settlement_id": "inv_settle:" + battle_id,
	}
	if camp["defense_results"] is Array:
		(camp["defense_results"] as Array).append(result_record)
		# 防守战报只保留最近 30 条，避免长局存档无限膨胀
		while (camp["defense_results"] as Array).size() > 30:
			(camp["defense_results"] as Array).pop_front()
	camp["last_result"] = result_record.duplicate(true)
	camp["last_analysis"] = analysis.duplicate(true)
	camp["active_battle_id"] = ""
	camp["last_battle_id"] = battle_id
	_campaigns[campaign_id] = camp
	_settlement_ids[battle_id] = "victory" if victory else "defeat"
	_battle_records[battle_id] = sim.to_record("inv_settle:" + battle_id)
	if _battle_records.size() > 10:
		# 仅保留最近 10 场完整回放记录，历史结果与战报仍完整保存在 defense_results（不删除历史）
		var oldest_key = _battle_records.keys()[0]
		_battle_records.erase(oldest_key)
	_active_sims.erase(battle_id)
	_active_meta.erase(battle_id)
	defense_finished.emit(campaign_id, result_record)
	campaign_state_changed.emit(campaign_id, str(camp.get("state", "")))
	if victory:
		refresh_campaign_triggers()
	if main_line_manager != null and main_line_manager.has_method("refresh"):
		main_line_manager.refresh()
	return {"ok": true, "campaign_id": campaign_id, "victory": victory, "result": result_record, "settlement_id": "inv_settle:" + battle_id}

func get_battle_record(battle_id: String) -> Dictionary:
	return (_battle_records.get(battle_id, {}) as Dictionary).duplicate(true)

func get_fallen_return_records() -> Array:
	return _fallen.get_records()

func repair_and_retry(campaign_id: String) -> Dictionary:
	_ensure_campaigns()
	if not _campaigns.has(campaign_id):
		return {"ok": false, "reason": "战役不存在"}
	var camp: Dictionary = _campaigns[campaign_id]
	if str(camp.get("state", "")) == "defeat":
		acknowledge_defeat(campaign_id)
	repair_barrier()
	if str(_campaigns[campaign_id].get("state", "")) != "preparation":
		var prep: Dictionary = begin_preparation(campaign_id)
		if not bool(prep.get("ok", false)):
			return prep
	return start_defense(campaign_id)

# ---------------- 存档 ----------------

func collect_save_state() -> Dictionary:
	_ensure_campaigns()
	var active_state: Dictionary = {}
	for bid in _active_sims:
		active_state[bid] = (_active_sims[bid] as CombatSimulation).serialize_state()
	return {
		"main_tick": _main_tick, "campaigns": _campaigns.duplicate(true), "barrier": _barrier.duplicate(true),
		"active_sims": active_state, "active_meta": _active_meta.duplicate(true),
		"settlement_ids": _settlement_ids.duplicate(true), "battle_seq": _battle_seq,
		"logs": _logs.duplicate(true), "fallen": _fallen.collect_save_state(),
		"battle_records": _battle_records.duplicate(true),
	}

func restore_save_state(data: Dictionary) -> void:
	reset_runtime_state()
	if typeof(data) != TYPE_DICTIONARY or data.is_empty():
		return
	_ensure_campaigns()
	_main_tick = int(data.get("main_tick", 0))
	if typeof(data.get("campaigns", {})) == TYPE_DICTIONARY:
		for cid in data["campaigns"]:
			if typeof(data["campaigns"][cid]) == TYPE_DICTIONARY and _campaigns.has(str(cid)):
				var merged: Dictionary = (_campaigns[str(cid)] as Dictionary).duplicate(true)
				merged.merge((data["campaigns"][cid] as Dictionary).duplicate(true), true)
				_campaigns[str(cid)] = merged
	if typeof(data.get("barrier", {})) == TYPE_DICTIONARY:
		_barrier.merge((data["barrier"] as Dictionary).duplicate(true), true)
	if typeof(data.get("active_meta", {})) == TYPE_DICTIONARY:
		_active_meta = (data["active_meta"] as Dictionary).duplicate(true)
	if typeof(data.get("settlement_ids", {})) == TYPE_DICTIONARY:
		_settlement_ids = (data["settlement_ids"] as Dictionary).duplicate(true)
	_battle_seq = int(data.get("battle_seq", 0))
	if typeof(data.get("logs", [])) == TYPE_ARRAY:
		_logs = (data["logs"] as Array).duplicate(true)
	if typeof(data.get("battle_records", {})) == TYPE_DICTIONARY:
		_battle_records = (data["battle_records"] as Dictionary).duplicate(true)
	if typeof(data.get("fallen", {})) == TYPE_DICTIONARY:
		_fallen.restore_save_state(data["fallen"])
	if typeof(data.get("active_sims", {})) == TYPE_DICTIONARY:
		for bid in data["active_sims"]:
			if typeof(data["active_sims"][bid]) == TYPE_DICTIONARY:
				_active_sims[str(bid)] = CombatSimulation.from_state(data["active_sims"][bid])
