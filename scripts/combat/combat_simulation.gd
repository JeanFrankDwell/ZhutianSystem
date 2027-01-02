class_name CombatSimulation
extends RefCounted
## 纯逻辑自主战斗模拟器（MVP 0.6）。
## 独立固定步长（默认 20 步/秒，可配置），独立随机种子与 RNG 状态；不依赖任何节点/动画。
## 前台观看、加速、跳过与后台快进均推进同一套固定步长模拟，因此最终结果完全一致。

var battle_id: String = ""
var world_id: String = ""
var battle_seed: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var timestep: float = 0.05
var time: float = 0.0
var step_index: int = 0
var combatants: Array = []
var projectiles: ProjectileSimulation = ProjectileSimulation.new()
var zones: Array = []
var actions: Array = []
var damage_events: Array = []
var damage_event_total: int = 0
var status_events: Array = []
var battle_log: Array = []
var result: Dictionary = {}
var state: String = "running"
var max_seconds: float = 40.0
var arena: Dictionary = {}
var spar: bool = false
var objective: String = "defeat_all_enemies"
var simulation_version: String = "0.6.0"
var world_day: int = 0
var initial_snapshot: Array = []
var initial_state: Dictionary = {}
var source: Dictionary = {}
var next_zone_seq: int = 0
var settled: bool = false
# ---- MVP 0.8：多波次防守、结界目标与飞升者/魔族自定义战斗者 ----
var waves: Array = []
var wave_state: Dictionary = {"spawned_count": 0, "next_delay": 0.0, "current_wave": -1, "all_spawned": true, "pending": false}
var barrier_id: String = ""

func setup(world: WorldInstance, participants: Array, options: Dictionary = {}) -> void:
	simulation_version = SkillDefinition.get_simulation_version()
	var raw_step: float = float(options.get("timestep", SkillDefinition.get_timestep()))
	if raw_step <= 0.0:
		raw_step = SkillDefinition.get_timestep()
	timestep = clampf(raw_step, 0.01, 0.5)
	var raw_max: float = float(options.get("max_seconds", -1.0))
	if raw_max <= 0.0:
		raw_max = float(SkillDefinition.get_config().get("max_battle_seconds", 40.0))
	max_seconds = maxf(1.0, raw_max)
	arena = (SkillDefinition.get_config().get("arena", {}) as Dictionary).duplicate(true) if typeof(SkillDefinition.get_config().get("arena", {})) == TYPE_DICTIONARY else {"width": 960.0, "height": 540.0, "margin": 36.0}
	battle_id = str(options.get("battle_id", "battle_001"))
	world_id = str(options.get("world_id", world.world_id if world != null else ""))
	battle_seed = int(options.get("seed", 12345))
	rng = RandomNumberGenerator.new()
	rng.seed = maxi(1, battle_seed)
	world_day = int(options.get("world_day", world.world_time if world != null else 0))
	objective = str(options.get("objective", "defeat_all_enemies"))
	spar = str((options.get("source", {}) as Dictionary).get("type", "")) in ["spar", "npc_feud", "practice"] if typeof(options.get("source", {})) == TYPE_DICTIONARY else false
	source = (options.get("source", {}) as Dictionary).duplicate(true) if typeof(options.get("source", {})) == TYPE_DICTIONARY else {}
	time = 0.0
	step_index = 0
	state = "running"
	result = {}
	settled = false
	projectiles = ProjectileSimulation.new()
	zones = []
	actions = []
	damage_events = []
	damage_event_total = 0
	status_events = []
	battle_log = []
	initial_snapshot = []
	next_zone_seq = 0
	combatants = []
	barrier_id = ""
	waves = []
	wave_state = {"spawned_count": 0, "next_delay": 0.0, "current_wave": -1, "all_spawned": true, "pending": false}
	var raw_waves = options.get("waves", [])
	if typeof(raw_waves) == TYPE_ARRAY:
		for rw in raw_waves:
			if typeof(rw) == TYPE_DICTIONARY:
				waves.append({"delay": float(rw.get("delay", 0.0)), "participants": (rw.get("participants", []) as Array).duplicate(true) if typeof(rw.get("participants", [])) == TYPE_ARRAY else [], "wave_index": int(rw.get("wave_index", waves.size()))})
	var life_guard_flags: Dictionary = options.get("life_guard_active", {}) if typeof(options.get("life_guard_active", {})) == TYPE_DICTIONARY else {}
	var slot_by_team: Dictionary = {}
	for raw in participants:
		var cid: String = ""
		var team: int = 0
		var extra: Dictionary = {}
		if raw is CharacterInstance:
			cid = raw.character_id
			team = int(options.get("default_team", 0))
		elif typeof(raw) == TYPE_DICTIONARY:
			cid = str(raw.get("character_id", ""))
			team = int(raw.get("team_id", 0))
			extra = raw
		if cid == "":
			continue
		var is_custom: bool = bool(extra.get("_custom", false)) or (extra.has("max_hp") and (world == null or world.get_character(cid) == null)) or bool(extra.get("is_barrier", false)) or bool(extra.get("is_ascended", false)) or bool(extra.get("is_demon", false))
		var slot: int = int(slot_by_team.get(team, 0))
		var cs: CombatantState = null
		if is_custom:
			slot_by_team[team] = slot + 1
			cs = CombatantState.from_custom(extra, {"slot_index": slot, "position": extra.get("position", null)})
			if cs.character_id == "":
				cs.character_id = cid
			if bool(extra.get("is_barrier", false)):
				barrier_id = cs.character_id
			if bool(extra.get("life_guard_active", false)) and not cs.life_guard_config.is_empty():
				cs.life_guard_active = true
		else:
			var character: CharacterInstance = world.get_character(cid) if world != null else null
			if character == null or not character.alive:
				continue
			slot_by_team[team] = slot + 1
			var opts: Dictionary = {
				"slot_index": slot,
				"system_manager": options.get("system_manager", null),
				"system": options.get("systems", {}).get(cid, null) if typeof(options.get("systems", {})) == TYPE_DICTIONARY else null,
				"position": extra.get("position", null),
			}
			cs = CombatantState.from_character(character, world, team, opts)
			if bool(life_guard_flags.get(cid, false)) and not cs.life_guard_config.is_empty():
				cs.life_guard_active = true
				cs.combat_preferences["protection_affix"] = true
			# 对手与历史仇恨（关系 + 重要记忆）影响战斗偏好
			var enemy_preview := _preview_enemy(participants, cid, team)
			if enemy_preview != "":
				cs.combat_preferences["opponent_id"] = enemy_preview
				if world != null:
					var rec: Dictionary = RelationshipManager.get_record(world, cid, enemy_preview)
					cs.combat_preferences["historical_hatred"] = int(rec.get("hostility", 0))
		if cid == source.get("aid_host", ""):
			match source.get("aid", ""):
				"heal":
					cs.current_hp = cs.max_hp
				"mana":
					cs.max_mp += 30
					cs.current_mp += 30
				"attack":
					cs.attack *= 1.15
				"defense":
					cs.defense *= 1.15
				"shield":
					StatusEffectManager.apply_shield(cs, cs.max_hp * 0.25, max_seconds + 1.0, cid, 0.0, 0)
				"guard":
					cs.life_guard_config = {"hp_after": 1, "auto_retreat": true}
					cs.life_guard_active = true
		combatants.append(cs)
	# 切磋/私斗/演武不允许逃跑；死战可尝试脱离，但需通过综合逃生判定
	for cs_es in combatants:
		cs_es.allow_escape = not spar
	# 多波次：第一波在开局加入；其余波次等待战场清空后按延迟出现
	if not waves.is_empty():
		_spawn_wave_internal(0, true)
	# 没有外部指定位置时按队伍分散
	_arrange_start_positions()
	_init_equipment_effects()
	initial_snapshot = []
	for c2 in combatants:
		initial_snapshot.append(c2.to_dict())
	# 保存开局完整状态，供只读回放从第 0 步确定性复现（不修改任何世界数据）
	initial_state = serialize_state()
	initial_state["initial_state"] = {}
	_record_log("battle_start", {"battle_id": battle_id, "world_id": world_id, "seed": battle_seed, "combatants": combatants.size(), "source": source, "objective": objective, "waves": waves.size()})

func _spawn_wave_internal(wave_idx: int, at_start: bool = false) -> void:
	if wave_idx < 0 or wave_idx >= waves.size():
		return
	var wave: Dictionary = waves[wave_idx]
	var parts: Array = wave.get("participants", []) if typeof(wave.get("participants", [])) == TYPE_ARRAY else []
	var slot: int = 0
	for raw in parts:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = (raw as Dictionary).duplicate(true)
		if not data.has("team_id"):
			data["team_id"] = 1
		if not data.has("position"):
			var w: float = float(arena.get("width", 960.0))
			var h: float = float(arena.get("height", 540.0))
			var margin: float = float(arena.get("margin", 36.0))
			var ratio: float = float(data.get("spawn_x_ratio", 0.80))
			var y: float = h * 0.5 + (float(slot) - float(maxi(1, parts.size()) - 1) * 0.5) * 92.0
			data["position"] = {"x": clampf(w * ratio, margin + 30.0, w - margin - 30.0), "y": clampf(y, margin + 30.0, h - margin - 30.0)}
		var cs: CombatantState = CombatantState.from_custom(data, {"slot_index": slot, "position": null})
		if cs.character_id == "":
			cs.character_id = "wave_%d_%d" % [wave_idx, slot]
		if cs.is_barrier:
			barrier_id = cs.character_id
		cs.allow_escape = not spar
		combatants.append(cs)
		slot += 1
	wave_state["spawned_count"] = wave_idx + 1
	wave_state["current_wave"] = wave_idx
	wave_state["all_spawned"] = int(wave_state.get("spawned_count", 0)) >= waves.size()
	wave_state["pending"] = false
	wave_state["next_delay"] = 0.0
	if not at_start:
		actions.append({"time": time, "step": step_index, "type": "wave_spawned", "wave_index": wave_idx, "count": slot})
		_record_log("wave_spawned", {"wave_index": wave_idx, "count": slot})

func _init_equipment_effects() -> void:
	for c in combatants:
		if c == null:
			continue
		var bundle: Dictionary = c.equipment_bundle if typeof(c.equipment_bundle) == TYPE_DICTIONARY else {}
		var triggers: Array = bundle.get("triggers", []) if typeof(bundle.get("triggers", [])) == TYPE_ARRAY else []
		if triggers.is_empty():
			continue
		for i in range(triggers.size()):
			var trig = triggers[i]
			if typeof(trig) != TYPE_DICTIONARY:
				continue
			var ttype: String = str(trig.get("type", ""))
			var key: String = "%s_%d" % [ttype, i]
			if str(trig.get("trigger", "")) == "battle_start":
				c.equipment_trigger_state[key] = {"next_time": 0.0, "done": true, "trigger": trig.duplicate(true)}
				if ttype == "ally_shield":
					_apply_equipment_ally_shield(c, trig)
			elif float(trig.get("interval", 0.0)) > 0.0:
				c.equipment_trigger_state[key] = {"next_time": float(trig.get("interval", 1.0)), "done": false, "trigger": trig.duplicate(true)}

func _apply_equipment_ally_shield(owner_c: CombatantState, trig: Dictionary) -> void:
	var shield_amt: float = float(trig.get("shield", 0.0))
	var duration: float = float(trig.get("duration", 6.0))
	if shield_amt <= 0.0:
		return
	var targets: Array = [owner_c]
	targets.append_array(get_allies(owner_c))
	for a in targets:
		if not (a is CombatantState) or not a.is_active() or a.is_barrier:
			continue
		var sev: Dictionary = StatusEffectManager.apply_shield(a, shield_amt, duration, owner_c.character_id, time, step_index)
		if not sev.is_empty():
			sev["kind"] = "equipment_trigger"
			sev["trigger_type"] = "ally_shield"
			sev["trigger_name"] = str(trig.get("name", "装备护盾"))
			status_events.append(sev)
	actions.append({"time": time, "step": step_index, "type": "equipment_trigger", "actor_id": owner_c.character_id, "trigger_type": "ally_shield", "trigger_name": str(trig.get("name", "装备护盾"))})

func _update_equipment_triggers(_dt: float) -> void:
	for c in combatants:
		if c == null or not c.is_active() or c.is_barrier:
			continue
		if c.equipment_trigger_state.is_empty():
			continue
		for key in c.equipment_trigger_state.keys():
			var st: Dictionary = c.equipment_trigger_state[key]
			var trig: Dictionary = st.get("trigger", {}) if typeof(st.get("trigger", {})) == TYPE_DICTIONARY else {}
			var ttype: String = str(trig.get("type", ""))
			if ttype in ["revive_once", "barrier_reinforce", "corruption_resist", "poison_spread"]:
				continue
			var interval: float = float(trig.get("interval", 0.0))
			if interval <= 0.0:
				continue
			if time + 0.0001 < float(st.get("next_time", interval)):
				continue
			st["next_time"] = float(st.get("next_time", interval)) + interval
			c.equipment_trigger_state[key] = st
			match ttype:
				"ally_shield":
					_apply_equipment_ally_shield(c, trig)
				"periodic_lightning":
					_trigger_periodic_lightning(c, trig)

func _trigger_periodic_lightning(owner_c: CombatantState, trig: Dictionary) -> void:
	var enemies: Array = get_enemies(owner_c)
	if enemies.is_empty():
		return
	var target: CombatantState = null
	var best_d: float = INF
	for e in enemies:
		if e.is_barrier:
			continue
		var d: float = owner_c.position.distance_to(e.position)
		if d < best_d:
			best_d = d
			target = e
	if target == null:
		return
	var radius: float = float(trig.get("radius", 90.0))
	var skill: Dictionary = {"skill_id": "equip_jiuxiao_leiyin", "name": str(trig.get("name", "九霄雷击")), "damage_multiplier": float(trig.get("damage_multiplier", 0.85)), "status_effect": "stun" if float(trig.get("stun_duration", 0.0)) > 0.0 else "", "status_duration": float(trig.get("stun_duration", 0.0))}
	var hit_pos: Vector2 = target.position
	var victims: Array = []
	for e in enemies:
		if e.is_barrier:
			continue
		if e.position.distance_to(hit_pos) <= radius + e.radius:
			victims.append(e)
	actions.append({"time": time, "step": step_index, "type": "equipment_trigger", "actor_id": owner_c.character_id, "trigger_type": "periodic_lightning", "trigger_name": str(trig.get("name", "九霄雷击")), "target_id": target.character_id, "position": {"x": hit_pos.x, "y": hit_pos.y}, "radius": radius})
	_record_log("equipment_trigger", {"actor_id": owner_c.character_id, "trigger_type": "periodic_lightning", "targets": victims.size()})
	for v in victims:
		if not v.is_active():
			continue
		var ev: Dictionary = DamageResolver.resolve_hit(owner_c, v, skill, rng, time, step_index)
		ev["equipment_trigger"] = str(trig.get("name", "九霄雷击"))
		_record_damage_event(ev)
		if not bool(ev.get("dodged", false)) and float(trig.get("stun_duration", 0.0)) > 0.0:
			var sev: Dictionary = StatusEffectManager.apply_status(v, "stun", float(trig.get("stun_duration", 0.0)), 1, owner_c.character_id, time, step_index)
			if not sev.is_empty():
				sev["kind"] = "equipment_trigger"
				status_events.append(sev)
		_handle_target_after_damage(v, ev)

func _preview_enemy(participants: Array, cid: String, team: int) -> String:
	for raw in participants:
		if typeof(raw) == TYPE_DICTIONARY:
			if str(raw.get("character_id", "")) != cid and int(raw.get("team_id", 0)) != team:
				return str(raw.get("character_id", ""))
	return ""

func _arrange_start_positions() -> void:
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var margin: float = float(arena.get("margin", 36.0))
	var by_team: Dictionary = {}
	for c in combatants:
		if not by_team.has(c.team_id):
			by_team[c.team_id] = []
		by_team[c.team_id].append(c)
	for tid in by_team:
		var arr: Array = by_team[tid]
		var team: int = int(tid)
		for i in range(arr.size()):
			var c: CombatantState = arr[i]
			var ratio: float = 0.22 if team == 0 else 0.78
			if team > 1:
				ratio = 0.15 + 0.14 * float(team)
			if c.is_barrier:
				if not bool(c.combat_preferences.get("_fixed_position", false)):
					c.position = Vector2(w * 0.11, h * 0.5)
				c.position.x = clampf(c.position.x, margin + c.radius, w - margin - c.radius)
				c.position.y = clampf(c.position.y, margin + c.radius, h - margin - c.radius)
				c.facing = Vector2.RIGHT if team == 0 else Vector2.LEFT
				continue
			if bool(c.combat_preferences.get("_fixed_position", false)):
				c.position.x = clampf(c.position.x, margin + c.radius, w - margin - c.radius)
				c.position.y = clampf(c.position.y, margin + c.radius, h - margin - c.radius)
				c.facing = Vector2.RIGHT if team == 0 else Vector2.LEFT
				continue
			var y: float = h * 0.5 + (float(i) - float(arr.size() - 1) * 0.5) * 95.0
			c.position = Vector2(w * ratio, y)
			c.position.x = clampf(c.position.x, margin + c.radius, w - margin - c.radius)
			c.position.y = clampf(c.position.y, margin + c.radius, h - margin - c.radius)
			c.facing = Vector2.RIGHT if team == 0 else Vector2.LEFT

func _record_log(kind: String, data: Dictionary = {}) -> void:
	var entry: Dictionary = {"time": time, "step": step_index, "kind": kind}
	entry.merge(data, true)
	battle_log.append(entry)
	if battle_log.size() > 2000:
		battle_log.pop_front()

func get_combatant(cid: String) -> CombatantState:
	for c in combatants:
		if c.character_id == cid:
			return c
	return null

func get_active() -> Array:
	var out: Array = []
	for c in combatants:
		if c.is_active():
			out.append(c)
	return out

func get_enemies(c: CombatantState) -> Array:
	var out: Array = []
	for other in combatants:
		if other.character_id != c.character_id and other.team_id != c.team_id and other.is_active():
			out.append(other)
	return out

func get_allies(c: CombatantState) -> Array:
	var out: Array = []
	for other in combatants:
		if other.character_id != c.character_id and other.team_id == c.team_id and other.is_active():
			out.append(other)
	return out

func get_nearest_enemy(c: CombatantState) -> CombatantState:
	var best: CombatantState = null
	var best_d: float = INF
	for other in get_enemies(c):
		var d: float = c.position.distance_to(other.position)
		if d < best_d:
			best_d = d
			best = other
	return best

func get_enemy_of(team_id: int) -> CombatantState:
	for other in combatants:
		if other.team_id != team_id and other.is_active():
			return other
	return null

func move_combatant(c: CombatantState, direction: Vector2, dt: float, speed_mult: float = 1.0) -> void:
	if c == null or not c.is_active() or dt <= 0.0:
		return
	var dir: Vector2 = direction
	if dir.length() < 0.001:
		c.velocity = Vector2.ZERO
		return
	dir = dir.normalized()
	var speed: float = c.get_effective_move_speed(StatusEffectManager) * speed_mult
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var margin: float = float(arena.get("margin", 36.0))
	c.position += dir * speed * dt
	c.position.x = clampf(c.position.x, margin + c.radius, w - margin - c.radius)
	c.position.y = clampf(c.position.y, margin + c.radius, h - margin - c.radius)
	c.velocity = dir * speed
	c.facing = dir

func uses_momentum() -> bool:
	return simulation_version in ["0.9.2","0.9.3"]

func _gain_momentum(c: CombatantState, skill_id: String) -> void:
	if not uses_momentum():
		return
	if skill_id in CombatantState.FINISHERS:
		c.momentum = 0
	else:
		c.momentum = mini(3,c.momentum+1)
		if skill_id == "basic_attack":
			c.current_mp = mini(c.max_mp,c.current_mp+5)

func start_cast(caster: CombatantState, skill_id: String, target_pos: Vector2, target_id: String = "") -> bool:
	if caster == null or not caster.is_active() or StatusEffectManager.is_stunned(caster):
		return false
	if uses_momentum() and skill_id in CombatantState.FINISHERS and caster.momentum < 3:
		return false
	if not caster.pending_cast.is_empty():
		return false
	var skill := SkillDefinition.get_skill(skill_id)
	if skill.is_empty():
		return false
	if bool(skill.get("passive", false)):
		return false
	if bool(skill.get("once_per_battle", false)) and caster.demon_possession_used:
		return false
	if skill.has("hp_threshold") and caster.hp_ratio() > float(skill.get("hp_threshold", 0.5)):
		return false
	if caster.get_skill_cooldown(skill_id) > 0.0:
		return false
	var mp_cost: int = int(skill.get("mp_cost", 0))
	if caster.current_mp < mp_cost:
		return false
	caster.current_mp -= mp_cost
	caster.set_skill_cooldown(skill_id, float(skill.get("cooldown", 1.0)))
	var windup: float = maxf(0.0, float(skill.get("cast_windup", 0.0)))
	var dir: Vector2 = target_pos - caster.position
	if dir.length() > 0.01:
		caster.facing = dir.normalized()
	actions.append({"time": time, "step": step_index, "type": "cast_start", "actor_id": caster.character_id, "skill_id": skill_id, "skill_name": str(skill.get("name", skill_id)), "target_id": target_id, "target_pos": {"x": target_pos.x, "y": target_pos.y}, "windup": windup})
	_record_log("cast_start",{"actor_id":caster.character_id,"skill_id":skill_id})
	if windup <= 0.0:
		_execute_cast(caster, skill, target_pos, target_id)
	else:
		caster.pending_cast = {"skill_id": skill_id, "remaining": windup, "target_pos": {"x": target_pos.x, "y": target_pos.y}, "target_id": target_id, "skill": skill}
	caster.ai_state = "CastSkill"
	return true

func _execute_cast(caster: CombatantState, skill: Dictionary, target_pos: Vector2, target_id: String) -> void:
	if caster == null or not caster.is_active():
		return
	var stype: String = str(skill.get("type", "projectile"))
	var skill_id: String = str(skill.get("skill_id", ""))
	var target: CombatantState = get_combatant(target_id) if target_id != "" else null
	if target == null or not target.is_active():
		target = get_nearest_enemy(caster)
	var dir: Vector2 = target_pos - caster.position
	if target != null:
		dir = target.position - caster.position
	if dir.length() < 0.001:
		dir = caster.facing
	dir = dir.normalized()
	_gain_momentum(caster,skill_id)
	actions.append({"time": time, "step": step_index, "type": "cast_execute", "origin": {"x":caster.position.x,"y":caster.position.y}, "direction":{"x":dir.x,"y":dir.y}, "actor_id": caster.character_id, "skill_id": skill_id, "skill_name": str(skill.get("name", skill_id)), "skill_type": stype})
	match stype:
		"projectile":
			projectiles.spawn(caster, _projectile_skill_for(caster, skill), dir, -1.0, time, step_index)
		"multi_projectile":
			var count: int = maxi(1, int(skill.get("projectile_count", 3)))
			var spread: float = float(skill.get("spread_angle", 0.12))
			var pskill: Dictionary = _projectile_skill_for(caster, skill)
			for i in range(count):
				var offset: float = (float(i) - float(count - 1) * 0.5) * spread
				var d2: Vector2 = dir.rotated(offset)
				projectiles.spawn(caster, pskill, d2, -1.0, time, step_index)
		"multi_target":
			var max_targets: int = maxi(1, int(skill.get("target_count", 2)))
			var candidates: Array = get_enemies(caster)
			candidates.sort_custom(func(a, b): return caster.position.distance_to(a.position) < caster.position.distance_to(b.position))
			if target != null and candidates.has(target):
				candidates.erase(target)
				candidates.push_front(target)
			var hit_count: int = 0
			for e in candidates:
				if hit_count >= max_targets:
					break
				if caster.position.distance_to(e.position) <= float(skill.get("cast_range", 300.0)) + e.radius + 40.0:
					_apply_skill_hit(caster, e, skill)
					hit_count += 1
		"ally_shield":
			var shield_val: float = float(skill.get("shield", skill.get("buff_shield", 0.0)))
			var dur: float = float(skill.get("buff_duration", 6.0))
			var targets: Array = [caster]
			targets.append_array(get_allies(caster))
			for a in targets:
				if a != null and a.is_active() and not a.is_barrier:
					var aev: Dictionary = StatusEffectManager.apply_shield(a, shield_val, dur, caster.character_id, time, step_index)
					if not aev.is_empty():
						aev["kind"] = "ally_shield_applied"
						status_events.append(aev)
			actions.append({"time": time, "step": step_index, "type": "ally_shield", "actor_id": caster.character_id, "skill_id": skill_id, "shield": shield_val})
		"melee":
			if target != null and caster.position.distance_to(target.position) <= float(skill.get("cast_range", 88.0)) + target.radius + caster.radius:
				_apply_skill_hit(caster, target, skill)
		"aoe_self":
			var radius: float = float(skill.get("aoe_radius", 100.0))
			for enemy in get_enemies(caster):
				if caster.position.distance_to(enemy.position) <= radius + enemy.radius:
					_apply_skill_hit(caster, enemy, skill)
		"zone":
			var radius2: float = float(skill.get("aoe_radius", 120.0))
			var pos: Vector2 = target_pos
			if target != null:
				pos = target.position
			next_zone_seq += 1
			var zone: Dictionary = {
				"zone_id": "zone_%d" % next_zone_seq,
				"skill_id": skill_id, "skill_name": str(skill.get("name", skill_id)), "owner_id": caster.character_id,
				"team_id": caster.team_id, "skill": skill.duplicate(true),
				"position": {"x": pos.x, "y": pos.y}, "radius": radius2,
				"warning_remaining": maxf(0.0, float(skill.get("zone_warning", 0.4))),
				"remaining": float(skill.get("zone_duration", 1.2)) + maxf(0.0, float(skill.get("zone_warning", 0.4))),
				"tick_interval": maxf(0.1, float(skill.get("zone_tick_interval", 0.4))),
				"tick_timer": 0.0, "ticks_done": 0, "max_ticks": maxi(1, int(skill.get("zone_ticks", 3))),
				"visual_ref": (skill.get("visual_ref", {}) as Dictionary).duplicate(true) if typeof(skill.get("visual_ref", {})) == TYPE_DICTIONARY else {},
				"created_step": step_index,
			}
			zones.append(zone)
			actions.append({"time": time, "step": step_index, "type": "zone_created", "actor_id": caster.character_id, "skill_id": skill_id, "position": zone["position"], "radius": radius2})
		"dash":
			var dist: float = float(skill.get("dash_distance", 150.0))
			var start_pos: Vector2 = caster.position
			var w: float = float(arena.get("width", 960.0))
			var h: float = float(arena.get("height", 540.0))
			var margin: float = float(arena.get("margin", 36.0))
			if uses_momentum() and float(skill.get("dash_damage_multiplier",0)) <= 0:
				# 身法向侧后方拉开距离，靠墙时选择空间更大的一侧。
				var side := dir.orthogonal()
				if side.dot(Vector2(w,h)*0.5-start_pos) < 0:
					side = -side
				dir = (side*0.85-dir*0.72).normalized()
			var dest: Vector2 = start_pos + dir * dist
			dest.x = clampf(dest.x, margin + caster.radius, w - margin - caster.radius)
			dest.y = clampf(dest.y, margin + caster.radius, h - margin - caster.radius)
			caster.position = dest
			caster.velocity = dir * float(skill.get("projectile_speed", 600.0))
			actions.append({"time": time, "step": step_index, "type": "dash", "actor_id": caster.character_id, "skill_id": skill_id, "from": {"x": start_pos.x, "y": start_pos.y}, "to": {"x": dest.x, "y": dest.y}})
			var dash_mult: float = float(skill.get("dash_damage_multiplier", 0.0))
			if dash_mult > 0.0:
				var dash_skill: Dictionary = skill.duplicate(true)
				dash_skill["damage_multiplier"] = dash_mult
				for enemy in get_enemies(caster):
					var near_dest: bool = dest.distance_to(enemy.position) <= 46.0 + enemy.radius
					var near_seg: bool = _point_segment_distance(enemy.position, start_pos, dest) <= 34.0 + enemy.radius
					if near_dest or near_seg:
						_apply_skill_hit(caster, enemy, dash_skill)
			if float(skill.get("buff_dodge", 0.0)) > 0.0:
				caster.buffs.append({"id": skill_id, "remaining": float(skill.get("buff_duration", 2.0)), "dodge_bonus": float(skill.get("buff_dodge", 0.0))})
				status_events.append({"time": time, "step": step_index, "target_id": caster.character_id, "source_id": caster.character_id, "status_id": skill_id, "kind": "buff_applied", "dodge_bonus": float(skill.get("buff_dodge", 0.0))})
		"buff":
			var shield_amt: float = float(skill.get("buff_shield", 0.0))
			if shield_amt > 0.0:
				var sev: Dictionary = StatusEffectManager.apply_shield(caster, shield_amt, float(skill.get("buff_duration", 6.0)), caster.character_id, time, step_index)
				if not sev.is_empty():
					status_events.append(sev)
			var buff_entry: Dictionary = {"id": skill_id, "remaining": float(skill.get("buff_duration", 6.0))}
			if float(skill.get("buff_defense_multiplier", 1.0)) != 1.0:
				buff_entry["defense_multiplier"] = float(skill.get("buff_defense_multiplier", 1.0))
			if float(skill.get("buff_attack_multiplier", 1.0)) != 1.0:
				buff_entry["attack_multiplier"] = float(skill.get("buff_attack_multiplier", 1.0))
			caster.buffs.append(buff_entry)
			var buff_status: String = str(skill.get("status_effect", ""))
			if buff_status != "" and buff_status != "shield":
				var bstatus_ev: Dictionary = StatusEffectManager.apply_status(caster, buff_status, float(skill.get("status_duration", skill.get("buff_duration", 6.0))), int(skill.get("status_stacks", 1)), caster.character_id, time, step_index)
				if not bstatus_ev.is_empty():
					status_events.append(bstatus_ev)
			status_events.append({"time": time, "step": step_index, "target_id": caster.character_id, "source_id": caster.character_id, "status_id": skill_id, "kind": "buff_applied"})
			# 天魔附体：一次性阶段切换，获得额外污染技能（不替换原有技能）
			if bool(skill.get("phase_change", false)) or bool(skill.get("once_per_battle", false)):
				if not caster.demon_possession_used:
					caster.demon_possession_used = true
					var bonuses = skill.get("bonus_skills", [])
					if typeof(bonuses) == TYPE_ARRAY:
						for bs in bonuses:
							var bsid: String = str(bs)
							if bsid != "" and not SkillDefinition.get_skill(bsid).is_empty():
								if not caster.equipped_skills.has(bsid):
									caster.equipped_skills.append(bsid)
								if not caster.corrupted_skills.has(bsid):
									caster.corrupted_skills.append(bsid)
								caster.skill_cooldowns[bsid] = 0.0
					status_events.append({"time": time, "step": step_index, "target_id": caster.character_id, "source_id": caster.character_id, "status_id": skill_id, "kind": "corruption_phase_change", "bonus_skills": (bonuses as Array).duplicate() if typeof(bonuses) == TYPE_ARRAY else []})
					_record_log("corruption_phase_change", {"actor_id": caster.character_id, "skill_id": skill_id, "bonus_skills": (bonuses as Array).duplicate() if typeof(bonuses) == TYPE_ARRAY else []})
		_:
			pass

func _projectile_skill_for(caster: CombatantState, skill: Dictionary) -> Dictionary:
	var pskill: Dictionary = skill.duplicate(true)
	var extra_pierce: int = 0
	if caster != null and typeof(caster.equipment_bundle) == TYPE_DICTIONARY:
		extra_pierce = int(caster.equipment_bundle.get("projectile_pierce", 0))
	if extra_pierce > 0:
		pskill["pierce"] = int(skill.get("pierce", 0)) + extra_pierce
	return pskill

func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)

func _apply_skill_hit(caster: CombatantState, target: CombatantState, skill: Dictionary) -> void:
	if target == null or not target.is_active():
		return
	var ev: Dictionary = DamageResolver.resolve_hit(caster, target, skill, rng, time, step_index)
	_record_damage_event(ev)
	# 状态效果仅在命中时施加（结界不承受状态效果）
	if not bool(ev.get("dodged", false)) and str(skill.get("status_effect", "")) != "" and not target.is_barrier:
		var st_id: String = str(skill.get("status_effect", ""))
		var st_dur: float = float(skill.get("status_duration", 1.0))
		if st_id == "poison":
			st_dur *= maxf(0.1, caster.poison_duration_multiplier)
		var sev: Dictionary = StatusEffectManager.apply_status(target, st_id, st_dur, int(skill.get("status_stacks", 1)), caster.character_id, time, step_index)
		if not sev.is_empty():
			if st_id == "poison" and caster.poison_damage_multiplier != 1.0:
				var entry: Dictionary = target.get_status("poison")
				if not entry.is_empty():
					entry["dot_multiplier"] = maxf(float(entry.get("dot_multiplier", 1.0)), caster.poison_damage_multiplier)
			status_events.append(sev)
			# 万毒珠：中毒命中后向附近敌人蔓延
			if st_id == "poison" and _has_equipment_trigger(caster, "poison_spread"):
				_spread_poison(caster, target, st_id)
	# 魔气侵蚀：命中累加战斗内污染暴露（长明灯等可降低）
	if not bool(ev.get("dodged", false)) and float(skill.get("corruption_on_hit", 0.0)) > 0.0 and not target.is_barrier:
		var before_exp: float = target.corruption_exposure
		target.corruption_exposure = minf(100.0, target.corruption_exposure + float(skill.get("corruption_on_hit", 0.0)) * maxf(0.0, target.corruption_exposure_multiplier))
		status_events.append({"time": time, "step": step_index, "target_id": target.character_id, "source_id": caster.character_id, "status_id": "demon_qi", "kind": "corruption_exposure", "before": before_exp, "after": target.corruption_exposure})
	_handle_target_after_damage(target, ev)

func _has_equipment_trigger(c: CombatantState, trig_type: String) -> bool:
	if c == null or typeof(c.equipment_bundle) != TYPE_DICTIONARY:
		return false
	for trig in c.equipment_bundle.get("triggers", []):
		if typeof(trig) == TYPE_DICTIONARY and str(trig.get("type", "")) == trig_type:
			return true
	return false

func _get_equipment_trigger(c: CombatantState, trig_type: String) -> Dictionary:
	if c == null or typeof(c.equipment_bundle) != TYPE_DICTIONARY:
		return {}
	for trig in c.equipment_bundle.get("triggers", []):
		if typeof(trig) == TYPE_DICTIONARY and str(trig.get("type", "")) == trig_type:
			return trig
	return {}

func _spread_poison(caster: CombatantState, center_target: CombatantState, st_id: String) -> void:
	var trig: Dictionary = _get_equipment_trigger(caster, "poison_spread")
	if trig.is_empty():
		return
	var radius: float = float(trig.get("radius", 140.0))
	var stacks: int = int(trig.get("stacks", 1))
	var dur: float = float(trig.get("duration", 3.0)) * maxf(0.1, caster.poison_duration_multiplier)
	for other in get_enemies(caster):
		if other == center_target or other.is_barrier or not other.is_active():
			continue
		if other.position.distance_to(center_target.position) > radius + other.radius:
			continue
		if not other.get_status(st_id).is_empty():
			continue
		var sev: Dictionary = StatusEffectManager.apply_status(other, st_id, dur, stacks, caster.character_id, time, step_index)
		if not sev.is_empty():
			sev["kind"] = "poison_spread"
			sev["source_target_id"] = center_target.character_id
			var entry2: Dictionary = other.get_status("poison")
			if not entry2.is_empty():
				entry2["dot_multiplier"] = maxf(float(entry2.get("dot_multiplier", 1.0)), caster.poison_damage_multiplier)
			status_events.append(sev)

func _handle_target_after_damage(target: CombatantState, ev: Dictionary) -> void:
	if bool(ev.get("lethal", false)):
		target.alive = false
		target.current_hp = 0
		target.ai_state = "Dead"
		target.pending_cast = {}
		target.move_direction = Vector2.ZERO
		_record_log("defeated" if spar else "death", {"character_id": target.character_id, "killer_id": str(ev.get("attacker_id", "")), "skill_id": str(ev.get("skill_id", ""))})
	elif bool(ev.get("equipment_revive_triggered", false)):
		target.ai_state = "Recovered"
		target.escaped = false
		target.alive = true
		target.move_direction = Vector2.ZERO
		_record_log("equipment_revive", {"character_id": target.character_id, "attacker_id": str(ev.get("attacker_id", "")), "hp_after": target.current_hp})
	elif bool(ev.get("life_guard_triggered", false)):
		target.ai_state = "Escaped"
		target.pending_cast = {}
		target.move_direction = Vector2.ZERO
		_record_log("life_guard_triggered", {"character_id": target.character_id, "attacker_id": str(ev.get("attacker_id", "")), "hp_after": target.current_hp})
	elif bool(ev.get("auto_retreat", false)) or target.escaped:
		target.ai_state = "Escaped"

func _record_damage_event(ev: Dictionary) -> void:
	var victim := get_combatant(str(ev.get("defender_id","")))
	if victim != null:
		ev["impact"] = {"x":victim.position.x,"y":victim.position.y}
	damage_events.append(ev)
	damage_event_total += 1
	if damage_events.size() > 4000:
		damage_events.pop_front()

func perform_basic_attack(caster: CombatantState, target: CombatantState) -> bool:
	if caster == null or target == null or not caster.is_active() or not target.is_active():
		return false
	if StatusEffectManager.is_stunned(caster) or caster.attack_cooldown > 0.0 or not caster.pending_cast.is_empty():
		return false
	var base := SkillDefinition.get_base_stats()
	var reach: float = caster.attack_range + target.radius + caster.radius
	if caster.position.distance_to(target.position) > reach + 6.0:
		return false
	caster.attack_cooldown = float(base.get("basic_attack_cooldown", 0.85))
	var dir: Vector2 = target.position - caster.position
	if dir.length() > 0.01:
		caster.facing = dir.normalized()
	_gain_momentum(caster,"basic_attack")
	_record_log("basic_attack",{"actor_id":caster.character_id,"target_id":target.character_id})
	actions.append({"time": time, "step": step_index, "type": "basic_attack", "origin":{"x":caster.position.x,"y":caster.position.y},"direction":{"x":caster.facing.x,"y":caster.facing.y}, "actor_id": caster.character_id, "target_id": target.character_id, "skill_id": "basic_attack"})
	var skill: Dictionary = {"skill_id": "basic_attack", "name": "普通攻击", "damage_multiplier": float(base.get("basic_attack_multiplier", 1.0)), "status_effect": ""}
	_apply_skill_hit(caster, target, skill)
	# 斩星剑：普通攻击可穿透额外目标
	if caster.basic_attack_pierce > 0 and target.alive:
		var extra_hit: int = 0
		var secondary: Dictionary = skill.duplicate(true)
		secondary["damage_multiplier"] = float(skill["damage_multiplier"]) * 0.6
		secondary["skill_id"] = "basic_attack_pierce"
		for other in get_enemies(caster):
			if extra_hit >= caster.basic_attack_pierce:
				break
			if other == target or other.is_barrier or not other.is_active():
				continue
			if other.position.distance_to(target.position) <= 150.0 + other.radius:
				_apply_skill_hit(caster, other, secondary)
				actions.append({"time": time, "step": step_index, "type": "basic_attack_pierce", "actor_id": caster.character_id, "target_id": other.character_id})
				extra_hit += 1
	return true

func step(dt_override: float = -1.0) -> void:
	if state != "running":
		return
	var dt: float = dt_override if dt_override > 0.0 else timestep
	time += dt
	step_index += 1
	# 1. 计时器/冷却
	for c in combatants:
		if not c.alive:
			continue
		c.attack_cooldown = maxf(0.0, c.attack_cooldown - dt)
		c.dodge_cooldown = maxf(0.0, c.dodge_cooldown - dt)
		c.decision_timer = maxf(0.0, c.decision_timer - dt)
		c.reaction_timer = maxf(0.0, c.reaction_timer - dt)
		c.dodge_timer = maxf(0.0, c.dodge_timer - dt)
		c.state_timer = maxf(0.0, c.state_timer - dt)
		for sid in c.skill_cooldowns.keys():
			c.skill_cooldowns[sid] = maxf(0.0, float(c.skill_cooldowns[sid]) - dt)
		var kept_buffs: Array = []
		for b in c.buffs:
			if typeof(b) != TYPE_DICTIONARY:
				continue
			b["remaining"] = float(b.get("remaining", 0.0)) - dt
			if float(b["remaining"]) > 0.0:
				kept_buffs.append(b)
			else:
				status_events.append({"time": time, "step": step_index, "target_id": c.character_id, "status_id": str(b.get("id", "")), "kind": "buff_expired"})
		c.buffs = kept_buffs
		if c.current_mp < c.max_mp:
			var regen: float = float(SkillDefinition.get_base_stats().get("mp_regen_per_sec", 3.0)) * dt
			c.current_mp = mini(c.max_mp, int(c.current_mp + int(floor(regen))) if regen >= 1.0 else c.current_mp)
			if regen < 1.0:
				# 保留小数恢复：累计到属性中
				var acc: float = float(c.get_meta("mp_acc", 0.0)) + regen
				if acc >= 1.0:
					c.current_mp = mini(c.max_mp, c.current_mp + int(floor(acc)))
					acc -= floor(acc)
				c.set_meta("mp_acc", acc)
	# 2. 状态效果（DoT / 到期）
	for c in combatants:
		if not c.alive:
			continue
		var upd: Dictionary = StatusEffectManager.update(c, dt, time, step_index)
		for sev in upd.get("events", []):
			status_events.append(sev)
		for dot in upd.get("dot_events", []):
			if not c.is_active():
				break
			var dev: Dictionary = DamageResolver.apply_dot(c, float(dot.get("damage", 0)), str(dot.get("source_id", "")), str(dot.get("status_id", "poison")), time, step_index)
			_record_damage_event(dev)
			_handle_target_after_damage(c, dev)
			# 魔气侵蚀持续伤害也累积战斗内污染暴露
			if str(dot.get("status_id", "")) == "demon_qi" and c.alive:
				var qi_cfg: Dictionary = SkillDefinition.get_status_config("demon_qi")
				c.corruption_exposure = minf(100.0, c.corruption_exposure + float(qi_cfg.get("corruption_exposure_per_stack", 0.8)) * float(dot.get("stacks", 1)) * dt * 2.0 * maxf(0.0, c.corruption_exposure_multiplier))
		# 魔化狂暴：低生命时自动触发一次（攻击提升/防御下降，来自配置）
		if c.is_active() and c.equipped_skills.has("demon_berserk") and not c.demon_berserk_triggered:
			var berserk_skill: Dictionary = SkillDefinition.get_skill("demon_berserk")
			var threshold: float = float(berserk_skill.get("trigger_hp_threshold", 0.45))
			if c.hp_ratio() <= threshold:
				c.demon_berserk_triggered = true
				var duration: float = float(berserk_skill.get("buff_duration", 8.0))
				var atk_mult: float = float(berserk_skill.get("buff_attack_multiplier", 1.35))
				var def_mult: float = float(berserk_skill.get("buff_defense_multiplier", 0.75))
				c.buffs.append({"id": "demon_berserk", "remaining": duration, "attack_multiplier": atk_mult, "defense_multiplier": def_mult})
				var bsev: Dictionary = StatusEffectManager.apply_status(c, "demon_berserk", duration, 1, c.character_id, time, step_index)
				if not bsev.is_empty():
					bsev["kind"] = "corruption_berserk"
					bsev["attack_multiplier"] = atk_mult
					bsev["defense_multiplier"] = def_mult
					status_events.append(bsev)
				_record_log("corruption_berserk", {"actor_id": c.character_id, "hp_ratio": c.hp_ratio(), "attack_multiplier": atk_mult, "defense_multiplier": def_mult, "duration": duration})
	# 2b. 装备周期/触发效果（镇岳鼎护盾、九霄雷印雷击等，均由真实装备配置驱动）
	_update_equipment_triggers(dt)
	# 3. AI 决策（不逐帧调用 LLM；固定决策间隔 + 反应延迟）
	for c in combatants:
		if not c.is_active():
			continue
		if StatusEffectManager.is_stunned(c):
			c.ai_state = "Stunned"
			c.move_direction = Vector2.ZERO
			c.pending_cast = {}
			continue
		CombatAI.update(self, c, dt)
	# 4. 施法前摇
	for c in combatants:
		if not c.is_active() or c.pending_cast.is_empty():
			continue
		var pc: Dictionary = c.pending_cast
		pc["remaining"] = float(pc.get("remaining", 0.0)) - dt
		if float(pc["remaining"]) <= 0.0:
			var skill: Dictionary = pc.get("skill", {}) if typeof(pc.get("skill", {})) == TYPE_DICTIONARY else SkillDefinition.get_skill(str(pc.get("skill_id", "")))
			var tp: Vector2 = _to_vec2(pc.get("target_pos", {}))
			var tid: String = str(pc.get("target_id", ""))
			c.pending_cast = {}
			_execute_cast(c, skill, tp, tid)
	# 5. 移动（施法中不移动；眩晕不移动；背身拉扯/后撤速度较慢，避免近战被无限风筝）
	var tactical: Dictionary = SkillDefinition.get_config().get("tactical", {}) if typeof(SkillDefinition.get_config().get("tactical", {})) == TYPE_DICTIONARY else {}
	var backpedal_mult: float = clampf(float(tactical.get("backpedal_speed_multiplier", 0.78)), 0.3, 1.0)
	for c in combatants:
		if not c.is_active():
			continue
		if not c.pending_cast.is_empty() or StatusEffectManager.is_stunned(c):
			c.velocity = Vector2.ZERO
			continue
		if c.move_direction.length() > 0.01:
			var move_mult: float = 1.0
			var enemy_near: CombatantState = get_nearest_enemy(c)
			if enemy_near != null:
				var to_enemy: Vector2 = enemy_near.position - c.position
				if to_enemy.length() > 0.01 and c.move_direction.normalized().dot(to_enemy.normalized()) < -0.25:
					move_mult *= backpedal_mult
			move_combatant(c, c.move_direction, dt, move_mult)
		else:
			c.velocity = Vector2.ZERO
	# 6. 投射物推进与命中
	var hits: Array = projectiles.update(dt, combatants, arena)
	for hit in hits:
		var proj: Dictionary = hit.get("projectile", {})
		var target_c: CombatantState = get_combatant(str(hit.get("target_id", "")))
		var owner_c: CombatantState = get_combatant(str(proj.get("owner_id", "")))
		if target_c == null or not target_c.is_active():
			continue
		var skill_p: Dictionary = proj.get("skill", {}) if typeof(proj.get("skill", {})) == TYPE_DICTIONARY else SkillDefinition.get_skill(str(proj.get("skill_id", "")))
		if owner_c == null or not owner_c.alive:
			# 施法者已死亡时投射物仍按原轨迹结算（不凭空消失），使用快照攻击属性
			owner_c = _make_snapshot_attacker(str(proj.get("owner_id", "")), int(proj.get("team_id", 0)))
		if owner_c == null:
			continue
		_apply_skill_hit(owner_c, target_c, skill_p)
		_record_log("projectile_hit", {"projectile_id": str(proj.get("projectile_id", "")), "skill_id": str(proj.get("skill_id", "")), "target_id": target_c.character_id})
	# 7. 区域效果（预警 → 周期伤害）
	_update_zones(dt)
	# 7b. 多波次入侵推进
	_update_waves(dt)
	# 8. 胜负判定
	_check_end_condition()

func _make_snapshot_attacker(owner_id: String, team_id: int) -> CombatantState:
	# 从初始快照重建施法者属性（用于施法者死亡后仍在飞行的投射物）
	for snap in initial_snapshot:
		if typeof(snap) == TYPE_DICTIONARY and str(snap.get("character_id", "")) == owner_id:
			var c := CombatantState.from_dict(snap)
			c.alive = true
			c.escaped = false
			return c
	var c2 := CombatantState.new()
	c2.character_id = owner_id
	c2.team_id = team_id
	c2.attack = 14.0
	c2.critical_rate = 0.0
	c2.accuracy = 0.9
	return c2

func _update_zones(dt: float) -> void:
	var kept: Array = []
	for raw in zones:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var z: Dictionary = raw
		z["remaining"] = float(z.get("remaining", 0.0)) - dt
		if float(z.get("warning_remaining", 0.0)) > 0.0:
			z["warning_remaining"] = float(z["warning_remaining"]) - dt
			if float(z["warning_remaining"]) > 0.0:
				if float(z["remaining"]) > 0.0:
					kept.append(z)
				continue
		z["tick_timer"] = float(z.get("tick_timer", 0.0)) - dt
		if float(z["tick_timer"]) <= 0.0 and int(z.get("ticks_done", 0)) < int(z.get("max_ticks", 3)):
			z["tick_timer"] = float(z.get("tick_interval", 0.4))
			z["ticks_done"] = int(z.get("ticks_done", 0)) + 1
			_tick_zone(z)
		if float(z.get("remaining", 0.0)) > 0.0 and int(z.get("ticks_done", 0)) < int(z.get("max_ticks", 3)):
			kept.append(z)
		else:
			_record_log("zone_expired", {"zone_id": str(z.get("zone_id", "")), "skill_id": str(z.get("skill_id", ""))})
	zones = kept

func _tick_zone(z: Dictionary) -> void:
	var owner_c: CombatantState = get_combatant(str(z.get("owner_id", "")))
	if owner_c == null or not owner_c.alive:
		owner_c = _make_snapshot_attacker(str(z.get("owner_id", "")), int(z.get("team_id", 0)))
	if owner_c == null:
		return
	var skill: Dictionary = z.get("skill", {}) if typeof(z.get("skill", {})) == TYPE_DICTIONARY else SkillDefinition.get_skill(str(z.get("skill_id", "")))
	var pos: Vector2 = _to_vec2(z.get("position", {}))
	var radius: float = float(z.get("radius", 120.0))
	for c in combatants:
		if not (c is CombatantState) or not c.is_active():
			continue
		if c.team_id == int(z.get("team_id", 0)):
			continue
		if c.position.distance_to(pos) <= radius + c.radius:
			_apply_skill_hit(owner_c, c, skill)
			_record_log("zone_hit", {"zone_id": str(z.get("zone_id", "")), "skill_id": str(z.get("skill_id", "")), "target_id": c.character_id, "tick": int(z.get("ticks_done", 0))})

func _enemies_of_defense_active() -> bool:
	for c in combatants:
		if c != null and c.team_id != 0 and c.is_active():
			return true
	return false

func _defenders_of_barrier_active() -> bool:
	for c in combatants:
		if c != null and c.team_id == 0 and not c.is_barrier and c.is_active():
			return true
	return false

func _update_waves(_dt: float) -> void:
	if waves.is_empty():
		return
	if bool(wave_state.get("all_spawned", false)):
		return
	if _enemies_of_defense_active():
		return
	# 当前波敌人已清空：等待下一波延迟
	if not bool(wave_state.get("pending", false)):
		wave_state["pending"] = true
		var next_idx: int = int(wave_state.get("spawned_count", 0))
		var delay: float = 0.0
		if next_idx < waves.size():
			delay = float(waves[next_idx].get("delay", 0.0))
		wave_state["next_delay"] = maxf(0.0, delay)
		_record_log("wave_cleared", {"wave_index": int(wave_state.get("current_wave", -1)), "next_wave": next_idx})
	if float(wave_state.get("next_delay", 0.0)) <= 0.0:
		var idx: int = int(wave_state.get("spawned_count", 0))
		if idx < waves.size():
			_spawn_wave_internal(idx, false)
		else:
			wave_state["all_spawned"] = true
	else:
		wave_state["next_delay"] = float(wave_state.get("next_delay", 0.0)) - _dt

func _check_end_condition() -> void:
	if state != "running":
		return
	if objective == "defend_barrier" or not waves.is_empty():
		var barrier: CombatantState = get_combatant(barrier_id) if barrier_id != "" else null
		if barrier_id != "" and (barrier == null or not barrier.alive):
			_finish("defeat", 1, "barrier_destroyed")
			return
		if barrier_id != "" and not _defenders_of_barrier_active():
			_finish("defeat", 1, "defenders_wiped")
			return
		var all_spawned: bool = bool(wave_state.get("all_spawned", waves.is_empty()))
		if all_spawned and not _enemies_of_defense_active():
			if barrier_id == "" or (barrier != null and barrier.alive):
				_finish("victory", 0, "waves_cleared")
				return
		if time >= max_seconds:
			var timeout_mode: String = str(SkillDefinition.get_config().get("timeout_result", "timeout"))
			_finish("timeout", -1, "timeout")
			return
		return
	var teams: Dictionary = {}
	for c in combatants:
		if not teams.has(c.team_id):
			teams[c.team_id] = {"active": 0, "alive": 0, "escaped": 0, "dead": 0}
		var t: Dictionary = teams[c.team_id]
		if c.is_active():
			t["active"] = int(t["active"]) + 1
		if c.alive and not c.escaped:
			t["alive"] = int(t["alive"]) + 1
		if c.escaped:
			t["escaped"] = int(t["escaped"]) + 1
		if not c.alive:
			t["dead"] = int(t["dead"]) + 1
	var active_teams: Array = []
	for tid in teams:
		if int(teams[tid]["active"]) > 0:
			active_teams.append(int(tid))
	if active_teams.size() <= 1:
		var winner_team: int = int(active_teams[0]) if active_teams.size() == 1 else -1
		var outcome: String = "victory" if winner_team >= 0 else "draw"
		if winner_team >= 0 and _all_escaped(teams, winner_team):
			outcome = "retreat"
		_finish(outcome, winner_team)
		return
	if time >= max_seconds:
		var timeout_mode: String = str(SkillDefinition.get_config().get("timeout_result", "draw"))
		var winner_team2: int = -1
		var outcome2: String = "timeout"
		if timeout_mode == "hp_ratio":
			var best_team: int = -1
			var best_ratio: float = -1.0
			for tid2 in teams:
				var ratio_sum: float = 0.0
				var count: int = 0
				for c2 in combatants:
					if c2.team_id == int(tid2):
						ratio_sum += c2.hp_ratio() if c2.alive else 0.0
						count += 1
				var avg: float = ratio_sum / maxf(1.0, float(count))
				if avg > best_ratio:
					best_ratio = avg
					best_team = int(tid2)
			winner_team2 = best_team
			outcome2 = "timeout"
		_finish(outcome2, winner_team2)

## 死战中的综合逃生判定：生命、境界差、身法速度、警戒性情、护命与敌方状态共同决定。
func try_escape(c: CombatantState) -> Dictionary:
	if c == null or not c.alive or c.escaped:
		return {"escaped": false, "chance": 0.0}
	if spar or not c.allow_escape:
		return {"escaped": false, "chance": 0.0, "reason": "spar_no_escape"}
	var enemy: CombatantState = null
	for other in combatants:
		if other.team_id == c.team_id or not other.is_active():
			continue
		if enemy == null or other.current_hp > enemy.current_hp:
			enemy = other
	var chance: float = 0.34
	chance += clampf((c.hp_ratio() - 0.25) * 1.1, -0.26, 0.3)
	if enemy != null:
		chance -= clampf(float(enemy.realm - c.realm) * 0.09, -0.27, 0.27)
		var speed_ratio: float = c.move_speed / maxf(1.0, enemy.move_speed)
		chance += clampf((speed_ratio - 1.0) * 0.55, -0.22, 0.28)
		if StatusEffectManager.is_stunned(enemy):
			chance += 0.18
		if enemy.hp_ratio() < 0.4:
			chance += 0.1
		if enemy.ai_state == "Retreat" or enemy.escaped:
			chance += 0.18
	chance += (clampf(float(c.combat_preferences.get("caution", 0.4)), 0.0, 1.0) - 0.4) * 0.4
	if c.life_guard_active:
		chance += 0.12
	chance += float(c.combat_preferences.get("retreat_bias", 0.0))
	chance = clampf(chance, 0.08, 0.92)
	var roll: float = rng.randf()
	return {"escaped": roll <= chance, "chance": chance, "roll": roll}

func _all_escaped(teams: Dictionary, winner_team: int) -> bool:
	var t: Dictionary = teams.get(winner_team, {})
	var loser_teams: Array = []
	for tid in teams:
		if int(tid) != winner_team:
			loser_teams.append(tid)
	for lt in loser_teams:
		if int(teams[lt]["active"]) > 0:
			return false
		# 只有对手全员主动逃离才算“脱离战斗”；全员阵亡属于正常胜利
		if int(teams[lt]["dead"]) > 0 or int(teams[lt]["escaped"]) <= 0:
			return false
	return int(t.get("active", 0)) > 0

func _finish(outcome: String, winner_team: int, finish_reason: String = "") -> void:
	state = "finished"
	var survivors: Array = []
	var dead: Array = []
	var escaped: Array = []
	for c in combatants:
		if c.alive and not c.escaped:
			survivors.append(c.character_id)
		if not c.alive:
			dead.append(c.character_id)
		if c.escaped:
			escaped.append(c.character_id)
	var winner_id: String = ""
	var loser_id: String = ""
	var team0_ids: Array = []
	var team1_ids: Array = []
	for c in combatants:
		if c.team_id == winner_team and winner_team >= 0:
			if winner_id == "" or c.current_hp > (get_combatant(winner_id).current_hp if get_combatant(winner_id) != null else -1):
				winner_id = c.character_id
		if c.team_id == 0:
			team0_ids.append(c.character_id)
		else:
			team1_ids.append(c.character_id)
	if winner_team >= 0:
		var loser_team: int = 1 if winner_team == 0 else 0
		var best_loser: CombatantState = null
		for c in combatants:
			if c.team_id == loser_team:
				if best_loser == null or c.current_hp > best_loser.current_hp:
					best_loser = c
		if best_loser != null:
			loser_id = best_loser.character_id
	var barrier_c: CombatantState = get_combatant(barrier_id) if barrier_id != "" else null
	result = {
		"battle_id": battle_id, "world_id": world_id, "battle_seed": battle_seed,
		"outcome": outcome, "winner_team_id": winner_team, "winner_id": winner_id, "loser_id": loser_id,
		"draw": winner_team < 0 and outcome == "draw", "timeout": outcome == "timeout",
		"duration": time, "steps": step_index, "simulation_version": simulation_version,
		"survivors": survivors, "dead": dead, "escaped": escaped,
		"team0": team0_ids, "team1": team1_ids,
		"final_hp": _final_hp_map(), "settled": false, "settlement_id": "",
		"objective": objective, "barrier_id": barrier_id,
		"barrier_hp": barrier_c.current_hp if barrier_c != null else 0,
		"barrier_alive": barrier_c.alive if barrier_c != null else false,
		"waves_total": waves.size(), "waves_spawned": int(wave_state.get("spawned_count", 0)),
		"waves_all_spawned": bool(wave_state.get("all_spawned", false)),
		"finish_reason": finish_reason,
	}
	_record_log("battle_end", {"outcome": outcome, "winner_team_id": winner_team, "winner_id": winner_id, "loser_id": loser_id, "duration": time, "finish_reason": finish_reason})

func _final_hp_map() -> Dictionary:
	var out: Dictionary = {}
	for c in combatants:
		out[c.character_id] = {"hp": c.current_hp, "max_hp": c.max_hp, "alive": c.alive, "escaped": c.escaped}
	return out

func run_to_end(max_steps: int = 100000) -> Dictionary:
	var guard: int = 0
	while state == "running" and guard < max_steps:
		step()
		guard += 1
	if state == "running":
		_finish("timeout", -1)
	return result

func is_finished() -> bool:
	return state == "finished"

func get_snapshot_for_view() -> Dictionary:
	var recent := []
	for i in range(actions.size()-1,-1,-1):
		if time-float(actions[i].time) > 1.1:
			break
		recent.append(actions[i].duplicate(true))
	return {
		"recent_actions":recent, "uses_momentum":uses_momentum(),
		"battle_id": battle_id, "world_id": world_id, "time": time, "step": step_index, "state": state,
		"arena": arena.duplicate(true), "combatants": combatants.map(func(c): return c.to_dict()),
		"projectiles": projectiles.projectiles.duplicate(true), "zones": zones.duplicate(true),
		"damage_events": damage_events.duplicate(true), "damage_event_total": damage_event_total, "status_events": status_events.duplicate(true),
		"battle_log": battle_log.duplicate(true),
		"result": result.duplicate(true), "source": source.duplicate(true),
		"waves": waves.duplicate(true), "wave_state": wave_state.duplicate(true),
		"barrier_id": barrier_id, "objective": objective,
	}

func to_record(settlement_id: String = "") -> Dictionary:
	return {
		"battle_id": battle_id,
		"world_id": world_id,
		"battle_seed": battle_seed,
		"world_day": world_day,
		"simulation_version": simulation_version,
		"initial_snapshot": initial_snapshot.duplicate(true),
		"initial_state": initial_state.duplicate(true),
		"combatants": combatants.map(func(c): return {"character_id": c.character_id, "name": c.name, "team_id": c.team_id, "school": c.school, "realm": c.realm, "max_hp": c.max_hp, "max_mp": c.max_mp}),
		"actions": actions.duplicate(true),
		"damage_events": damage_events.duplicate(true),
		"status_events": status_events.duplicate(true),
		"battle_log": battle_log.duplicate(true),
		"final_result": result.duplicate(true),
		"settlement_id": settlement_id,
		"source": source.duplicate(true),
		"state": state,
	}

func serialize_state() -> Dictionary:
	return {
		"battle_id": battle_id, "world_id": world_id, "battle_seed": battle_seed,
		"rng_state": str(rng.state), "rng_seed": rng.seed,
		"timestep": timestep, "time": time, "step_index": step_index,
		"state": state, "max_seconds": max_seconds, "arena": arena.duplicate(true),
		"objective": objective, "simulation_version": simulation_version, "world_day": world_day,
		"initial_snapshot": initial_snapshot.duplicate(true), "initial_state": initial_state.duplicate(true), "source": source.duplicate(true),
		"combatants": combatants.map(func(c): return c.to_dict()),
		"projectiles": projectiles.to_dict(),
		"zones": zones.duplicate(true), "actions": actions.duplicate(true),
		"damage_events": damage_events.duplicate(true), "status_events": status_events.duplicate(true),
		"damage_event_total": damage_event_total,
		"battle_log": battle_log.duplicate(true), "result": result.duplicate(true),
		"next_zone_seq": next_zone_seq, "settled": settled,
		"waves": waves.duplicate(true), "wave_state": wave_state.duplicate(true),
		"barrier_id": barrier_id,
	}

static func from_state(data: Dictionary) -> CombatSimulation:
	var sim := CombatSimulation.new()
	sim.battle_id = str(data.get("battle_id", ""))
	sim.world_id = str(data.get("world_id", ""))
	sim.battle_seed = int(data.get("battle_seed", 0))
	sim.rng = RandomNumberGenerator.new()
	sim.rng.seed = int(data.get("rng_seed", sim.battle_seed))
	var rs: String = str(data.get("rng_state", ""))
	if rs.is_valid_int():
		sim.rng.state = int(rs)
	sim.timestep = float(data.get("timestep", 0.05))
	sim.time = float(data.get("time", 0.0))
	sim.step_index = int(data.get("step_index", 0))
	sim.state = str(data.get("state", "running"))
	sim.max_seconds = float(data.get("max_seconds", 40.0))
	sim.arena = (data.get("arena", {}) as Dictionary).duplicate(true) if typeof(data.get("arena", {})) == TYPE_DICTIONARY else {}
	sim.objective = str(data.get("objective", "defeat_all_enemies"))
	sim.simulation_version = str(data.get("simulation_version", "0.6.0"))
	sim.world_day = int(data.get("world_day", 0))
	var raw_init_state = data.get("initial_state", {})
	if typeof(raw_init_state) == TYPE_DICTIONARY:
		sim.initial_state = raw_init_state.duplicate(true)
	var raw_snap = data.get("initial_snapshot", [])
	if typeof(raw_snap) == TYPE_ARRAY:
		sim.initial_snapshot = raw_snap.duplicate(true)
	var raw_src = data.get("source", {})
	if typeof(raw_src) == TYPE_DICTIONARY:
		sim.source = raw_src.duplicate(true)
		sim.spar = sim.source.get("type","") in ["spar","npc_feud","practice"]
	sim.combatants = []
	var raw_c = data.get("combatants", [])
	if typeof(raw_c) == TYPE_ARRAY:
		for cdata in raw_c:
			if typeof(cdata) == TYPE_DICTIONARY:
				sim.combatants.append(CombatantState.from_dict(cdata))
	for c_es in sim.combatants:
		c_es.allow_escape = not sim.spar
	var proj_data = data.get("projectiles", {})
	sim.projectiles = ProjectileSimulation.from_dict(proj_data if typeof(proj_data) == TYPE_DICTIONARY else {})
	var raw_z = data.get("zones", [])
	if typeof(raw_z) == TYPE_ARRAY:
		sim.zones = raw_z.duplicate(true)
	for key in ["actions", "damage_events", "status_events", "battle_log"]:
		var arr = data.get(key, [])
		if typeof(arr) == TYPE_ARRAY:
			sim.set(key, arr.duplicate(true))
	sim.damage_event_total = int(data.get("damage_event_total", sim.damage_events.size()))
	var raw_res = data.get("result", {})
	if typeof(raw_res) == TYPE_DICTIONARY:
		sim.result = raw_res.duplicate(true)
	sim.next_zone_seq = int(data.get("next_zone_seq", 0))
	sim.settled = bool(data.get("settled", false))
	sim.barrier_id = str(data.get("barrier_id", ""))
	if typeof(data.get("waves", [])) == TYPE_ARRAY:
		sim.waves = (data["waves"] as Array).duplicate(true)
	if typeof(data.get("wave_state", {})) == TYPE_DICTIONARY:
		sim.wave_state = (data["wave_state"] as Dictionary).duplicate(true)
	return sim

static func _to_vec2(v) -> Vector2:
	if typeof(v) == TYPE_DICTIONARY:
		return Vector2(float(v.get("x", 0.0)), float(v.get("y", 0.0)))
	if v is Vector2:
		return v
	return Vector2.ZERO
