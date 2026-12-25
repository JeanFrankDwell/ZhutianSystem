class_name CombatAI
extends RefCounted
## 战斗 AI：状态机（FSM）+ 效用评分（Utility AI）。
## 状态：Idle / AcquireTarget / Approach / KeepDistance / Attack / CastSkill / Dodge / Retreat / Chase / Stunned / Dead / Escaped
## 只读取当前真实战场状态（生命/法力/距离/冷却/投射物/危险区域/性格/关系/历史仇恨/护命词条），
## 不知道未来随机结果；带反应延迟与决策间隔，不逐帧调用 LLM。

const STATE_NAMES := ["Idle", "AcquireTarget", "Approach", "KeepDistance", "Attack", "CastSkill", "Dodge", "Retreat", "Chase", "Stunned", "Dead", "Escaped"]

static func update(sim, c: CombatantState, dt: float) -> void:
	if c == null or sim == null:
		return
	if not c.alive:
		c.ai_state = "Dead"
		return
	if c.escaped:
		c.ai_state = "Escaped"
		c.move_direction = Vector2.ZERO
		return
	if StatusEffectManager.is_stunned(c):
		c.ai_state = "Stunned"
		c.move_direction = Vector2.ZERO
		return
	if c.is_barrier:
		c.ai_state = "Guard"
		c.move_direction = Vector2.ZERO
		return
	var ai_cfg: Dictionary = SkillDefinition.get_ai_config()
	# 目标获取：多目标评分（距离、威胁、残血、法力、职业、前排、结界权重），避免无条件只打最近目标
	var target: CombatantState = sim.get_combatant(c.target_id)
	if target == null or not target.is_active() or target.team_id == c.team_id:
		target = _select_target(sim, c)
		c.target_id = target.character_id if target != null else ""
	if target == null:
		c.ai_state = "Idle"
		c.move_direction = Vector2.ZERO
		return
	if c.ai_state == "Idle" or c.ai_state == "":
		c.ai_state = "AcquireTarget"
	# 1) 危险感知与闪避（只基于当前可见投射物/危险区；有反应延迟与冷却，不会无限完美闪避）
	if c.dodge_timer > 0.0:
		c.ai_state = "Dodge"
		c.move_direction = c.dodge_direction
		return
	if c.reaction_timer > 0.0:
		# 反应延迟中：保持当前动作，不立刻响应新危险
		_apply_current_motion(sim, c, target, dt)
		return
	var danger := _detect_danger(sim, c, ai_cfg)
	if bool(danger.get("dangerous", false)) and c.dodge_cooldown <= 0.0 and c.pending_cast.is_empty():
		var chance: float = float(ai_cfg.get("dodge_reaction_chance", 0.62))
		var discipline: float = float(c.combat_preferences.get("caution", 0.4))
		chance = clampf(chance + (discipline - 0.4) * 0.25, 0.15, 0.9)
		if sim.rng.randf() <= chance:
			c.dodge_cooldown = float(ai_cfg.get("dodge_cooldown", 1.6))
			c.reaction_timer = float(ai_cfg.get("base_reaction_delay", 0.34)) * c.reaction_multiplier * (0.85 + sim.rng.randf() * 0.3)
			c.dodge_timer = 0.42
			c.dodge_direction = (danger.get("escape_dir", Vector2.ZERO) as Vector2)
			if c.dodge_direction.length() < 0.01:
				c.dodge_direction = (c.position - target.position).normalized()
			c.ai_state = "Dodge"
			sim.actions.append({"time": sim.time, "step": sim.step_index, "type": "dodge_start", "actor_id": c.character_id, "danger_type": str(danger.get("type", "")), "reaction_delay": c.reaction_timer})
			return
	# 2) 施法前摇中：站定完成施法
	if not c.pending_cast.is_empty():
		c.ai_state = "CastSkill"
		c.move_direction = Vector2.ZERO
		return
	# 3) 决策间隔
	if c.decision_timer > 0.0:
		_apply_current_motion(sim, c, target, dt)
		return
	c.decision_timer = float(ai_cfg.get("decision_interval", 0.22)) * (0.85 + sim.rng.randf() * 0.3)
	var distance: float = c.position.distance_to(target.position)
	var hp_ratio: float = c.hp_ratio()
	var school_cfg := SkillDefinition.get_school_config(c.school)
	var preferred_range: float = float(c.combat_preferences.get("preferred_range", school_cfg.get("preferred_range", 120.0)))
	var aggression: float = clampf(float(c.combat_preferences.get("aggression", 0.6)), 0.0, 1.5)
	var caution: float = clampf(float(c.combat_preferences.get("caution", 0.4)), 0.0, 1.0)
	var retreat_ratio: float = float(c.combat_preferences.get("retreat_hp_ratio", float(ai_cfg.get("retreat_hp_ratio", 0.25))))
	if c.life_guard_active:
		retreat_ratio *= 0.6
	# 4) 撤退状态（生命过低且非孤注一掷性格）
	if c.allow_escape and hp_ratio <= retreat_ratio and c.ai_state != "Retreat":
		c.ai_state = "Retreat"
		c.state_timer = 0.8
		sim.actions.append({"time": sim.time, "step": sim.step_index, "type": "retreat_start", "actor_id": c.character_id, "hp_ratio": hp_ratio})
	if c.allow_escape and c.ai_state == "Retreat":
		# 逃向场地边缘/远离敌人；到达边界后通过综合判定才真正脱离战斗
		var w: float = float(sim.arena.get("width", 960.0))
		var h: float = float(sim.arena.get("height", 540.0))
		var margin: float = float(sim.arena.get("margin", 36.0))
		var away: Vector2 = (c.position - target.position)
		if away.length() < 0.01:
			away = Vector2(-1 if c.team_id == 0 else 1, 0)
		away = away.normalized()
		# 优先朝最近的边界撤退
		var edge_dir: Vector2 = Vector2.ZERO
		if c.position.x <= margin + 70.0 or c.position.x >= w - margin - 70.0 or c.position.y <= margin + 70.0 or c.position.y >= h - margin - 70.0:
			edge_dir = away
		else:
			edge_dir = away
		c.move_direction = edge_dir
		if not sim.uses_momentum():
			c.state_timer = maxf(0.0, c.state_timer - dt)
		var at_edge: bool = c.position.x <= margin + c.radius + 4.0 or c.position.x >= w - margin - c.radius - 4.0 or c.position.y <= margin + c.radius + 4.0 or c.position.y >= h - margin - c.radius - 4.0
		if at_edge and c.state_timer <= 0.0:
			var esc: Dictionary = sim.try_escape(c)
			if bool(esc.get("escaped", false)):
				c.escaped = true
				c.ai_state = "Escaped"
				c.move_direction = Vector2.ZERO
				sim.actions.append({"time": sim.time, "step": sim.step_index, "type": "retreat_escaped", "actor_id": c.character_id})
				sim._record_log("escaped", {"character_id": c.character_id})
			else:
				# 逃生判定失败：被对手缠住/拦下，退回场内再寻机会
				c.state_timer = 1.1
				c.ai_state = "KeepDistance"
				sim.actions.append({"time": sim.time, "step": sim.step_index, "type": "retreat_failed", "actor_id": c.character_id, "chance": float(esc.get("chance", 0.0))})
				var cx: float = float(sim.arena.get("width", 960.0)) * 0.5
				var cy: float = float(sim.arena.get("height", 540.0)) * 0.5
				c.position = c.position.move_toward(Vector2(cx, cy), 26.0)
		return
	# 5) 选择技能（Utility AI）
	var chosen := _choose_skill(sim, c, target, distance, hp_ratio, preferred_range, aggression, caution)
	if not chosen.is_empty():
		var skill_id: String = str(chosen.get("skill_id", ""))
		var ok: bool = sim.start_cast(c, skill_id, target.position, target.character_id)
		if ok:
			c.ai_state = "CastSkill"
			return
	# 6) 普通攻击
	var attack_reach: float = c.attack_range + target.radius + c.radius
	if distance <= attack_reach + 6.0 and c.attack_cooldown <= 0.0:
		if sim.perform_basic_attack(c, target):
			c.ai_state = "Attack"
			c.move_direction = Vector2.ZERO
			return
	# 7) 移动：接近 / 保持距离 / 追击
	var to_target: Vector2 = target.position - c.position
	var dir_to: Vector2 = to_target.normalized() if to_target.length() > 0.001 else Vector2.RIGHT
	var desired_range: float = preferred_range
	if hp_ratio < 0.4:
		desired_range += 55.0 * caution
	# 新版走位仅用于新战斗，旧回放按初始状态里的模拟版本运行。
	if sim.simulation_version == "0.9.3" and not c.is_training_dummy and not target.is_barrier:
		var side_dir := dir_to.orthogonal()
		var beat := int((sim.time + float(hash(c.character_id) & 7)*0.13)/1.25)
		if beat % 2 == 0:
			side_dir = -side_dir
		var mid := Vector2(float(sim.arena.width),float(sim.arena.height))*0.5
		if side_dir.dot(mid-c.position) < -minf(mid.x,mid.y)*0.58:
			side_dir = -side_dir
		if distance < attack_reach+6 and c.attack_cooldown > 0.12 and target.is_active():
			# 近战收招时沿攻击圈切侧，远程斜撤给下一招留出空间。
			var spacing := attack_reach * (0.71 if c.school=="body" else 0.90)
			var bias := clampf((distance-spacing)/34.0,-0.72,0.72)
			c.ai_state = "KeepDistance"
			c.move_direction = (side_dir*0.68+dir_to*bias).normalized()
			return
		if distance > maxf(desired_range,attack_reach)+72.0:
			c.ai_state = "Approach"
			c.move_direction = (dir_to + side_dir*(0.20 if c.school=="body" else 0.36)).normalized()
			return
	if sim.uses_momentum() and c.school in ["mage","poison","sword"] and distance > attack_reach and absf(distance-desired_range) < 45 and c.current_mp >= 10:
		# 技能间隙以对手为圆心横移，仍可被预警法阵和弹道命中。
		c.ai_state = "KeepDistance"
		var tangent := dir_to.orthogonal()
		var arena_center := Vector2(float(sim.arena.width),float(sim.arena.height))*0.5
		if tangent.dot(arena_center-c.position) < -50:
			tangent = -tangent
		c.move_direction = (tangent + dir_to*(distance-desired_range)/55.0).normalized()
		return
	if distance > desired_range + float(ai_cfg.get("keep_distance_tolerance", 42.0)):
		c.ai_state = "Chase" if hp_ratio > 0.5 and aggression > 0.75 else "Approach"
		c.move_direction = dir_to
	elif distance < desired_range - float(ai_cfg.get("keep_distance_tolerance", 42.0)) and preferred_range > c.attack_range + 30.0:
		c.ai_state = "KeepDistance"
		c.move_direction = -dir_to
		# 侧向绕行，避免直线后退被逼入角落
		var perp: Vector2 = Vector2(-dir_to.y, dir_to.x)
		var side: float = 1.0 if (absi(hash(c.character_id)) % 2 == 0) else -1.0
		c.move_direction = (c.move_direction + perp * 0.45 * side).normalized()
	elif distance <= attack_reach + 8.0:
		c.ai_state = "Attack"
		# 攻击冷却中：近战保持贴身，远程小幅拉扯
		if preferred_range > c.attack_range + 30.0 and distance < preferred_range * 0.55:
			c.move_direction = -dir_to
		else:
			c.move_direction = Vector2.ZERO
	else:
		c.ai_state = "Approach"
		c.move_direction = dir_to

static func _select_target(sim, c: CombatantState) -> CombatantState:
	var enemies: Array = sim.get_enemies(c)
	if enemies.is_empty():
		return null
	var weights: Dictionary = c.target_weights if typeof(c.target_weights) == TYPE_DICTIONARY else {}
	var has_barrier: bool = false
	for e in enemies:
		if e.is_barrier:
			has_barrier = true
			break
	var best: CombatantState = null
	var best_score: float = -INF
	var atk_ref: float = maxf(1.0, c.get_effective_attack())
	for e in enemies:
		var d: float = c.position.distance_to(e.position)
		var score: float = 0.0
		if e.is_barrier:
			var bw: float = float(weights.get("barrier", 0.3))
			if c.prefer_barrier:
				bw = maxf(bw, 3.0)
			score = 78.0 * bw + 20.0 / (1.0 + d / 300.0)
		else:
			score = 100.0 / (1.0 + d / 220.0)
			if e.hp_ratio() <= 0.4:
				score *= float(weights.get("low_hp", 1.0))
			if e.max_mp >= 80 and e.mp_ratio() > 0.45:
				score *= float(weights.get("high_mp", 1.0))
			if e.school == "mage":
				score *= float(weights.get("mage", 1.0))
			var threat: float = clampf((e.get_effective_attack() * 100.0 / (100.0 + maxf(0.0, c.get_effective_defense()))) / atk_ref, 0.3, 2.5)
			score *= lerpf(1.0, threat, clampf(float(weights.get("threat", 0.5)), 0.0, 1.0))
			if e.formation_slot == "front":
				score *= float(weights.get("front", 1.0))
			if c.ai_role == "guard" and e.formation_slot != "front" and e.is_ascended:
				score *= 0.8
			if c.prefer_barrier and has_barrier:
				score *= 0.35
			if e.is_training_dummy:
				score *= 0.9
		if e.character_id == c.target_id:
			score += 10.0
		if score > best_score:
			best_score = score
			best = e
	return best

static func _apply_current_motion(sim, c: CombatantState, target: CombatantState, _dt: float) -> void:
	# 反应延迟期间沿用上一帧意图，不重新决策
	if c.dodge_timer > 0.0:
		c.move_direction = c.dodge_direction
	elif c.pending_cast.is_empty() and c.move_direction.length() < 0.01 and target != null:
		pass

static func _detect_danger(sim, c: CombatantState, ai_cfg: Dictionary) -> Dictionary:
	var margin: float = float(ai_cfg.get("danger_radius_margin", 42.0))
	var proj_radius: float = float(ai_cfg.get("projectile_danger_radius", 120.0))
	# 危险区域：带预警；知险词条更早感知（提前量）
	for z in sim.zones:
		if typeof(z) != TYPE_DICTIONARY:
			continue
		if int(z.get("team_id", 0)) == c.team_id:
			continue
		var pos: Vector2 = CombatSimulation._to_vec2(z.get("position", {}))
		var radius: float = float(z.get("radius", 120.0))
		var dist: float = c.position.distance_to(pos)
		if dist <= radius + margin:
			var away: Vector2 = c.position - pos
			if away.length() < 0.01:
				away = Vector2.RIGHT
			return {"dangerous": true, "type": "zone", "zone_id": str(z.get("zone_id", "")), "escape_dir": away.normalized()}
	# 来袭投射物：只检查当前位置与当前速度，不预知未来
	for raw in sim.projectiles.projectiles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var p: Dictionary = raw
		if int(p.get("team_id", 0)) == c.team_id:
			continue
		var ppos: Vector2 = CombatSimulation._to_vec2(p.get("position", {}))
		var pvel: Vector2 = CombatSimulation._to_vec2(p.get("velocity", {}))
		var rel: Vector2 = c.position - ppos
		var dist2: float = rel.length()
		if dist2 > proj_radius + c.radius:
			continue
		if pvel.length() < 0.01:
			continue
		var to_me: Vector2 = rel.normalized()
		if pvel.normalized().dot(to_me) < 0.25:
			continue
		# 垂直方向闪避
		var perp: Vector2 = Vector2(-pvel.y, pvel.x).normalized()
		if perp.dot(rel) < 0.0:
			perp = -perp
		return {"dangerous": true, "type": "projectile", "projectile_id": str(p.get("projectile_id", "")), "escape_dir": perp}
	return {"dangerous": false, "type": "", "escape_dir": Vector2.ZERO}

static func _choose_skill(sim, c: CombatantState, target: CombatantState, distance: float, hp_ratio: float, preferred_range: float, aggression: float, caution: float) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = 0.0
	var enemy_count: int = sim.get_enemies(c).size()
	var low_hp: bool = hp_ratio <= 0.45
	var very_low: bool = hp_ratio <= 0.3
	var status_poison_max: bool = false
	var pstat: Dictionary = target.get_status("poison")
	if not pstat.is_empty():
		var pcfg := SkillDefinition.get_status_config("poison")
		status_poison_max = int(pstat.get("stacks", 1)) >= int(pcfg.get("max_stacks", 6))
	for sid in c.equipped_skills:
		var skill := SkillDefinition.get_skill(str(sid))
		if skill.is_empty():
			continue
		if bool(skill.get("passive", false)):
			continue
		if bool(skill.get("once_per_battle", false)) and c.demon_possession_used:
			continue
		var skill_id: String = str(sid)
		if c.get_skill_cooldown(skill_id) > 0.0:
			continue
		if c.current_mp < int(skill.get("mp_cost", 0)):
			continue
		if skill.has("hp_threshold") and hp_ratio > float(skill.get("hp_threshold", 0.5)):
			continue
		var stype: String = str(skill.get("type", ""))
		var cond: Dictionary = skill.get("ai_conditions", {}) if typeof(skill.get("ai_conditions", {})) == TYPE_DICTIONARY else {}
		var cast_range: float = float(skill.get("cast_range", 0.0))
		var score: float = float(cond.get("priority", 0.5)) * 100.0
		if sim.uses_momentum() and skill_id in CombatantState.FINISHERS:
			if c.momentum < 3:
				continue
			score += 95.0
		var usable: bool = true
		match stype:
			"projectile", "multi_projectile", "multi_target":
				if distance > cast_range + target.radius:
					usable = false
				else:
					score += 18.0
					if distance > preferred_range * 0.7 and distance < cast_range:
						score += 12.0
					if status_poison_max and str(skill.get("status_effect", "")) == "poison":
						score -= 30.0
			"ally_shield":
				var need_count: int = 0
				var any_window: bool = sim.time < 0.6
				var all_allies: Array = [c]
				all_allies.append_array(sim.get_allies(c))
				for al in all_allies:
					if al == null or not al.is_active() or al.is_barrier:
						continue
					if al.get_status("shield").is_empty() or al.hp_ratio() <= 0.55:
						need_count += 1
				if need_count == 0 and not any_window:
					usable = false
				else:
					score += 22.0 + float(need_count) * 8.0
					if any_window:
						score += 12.0
			"melee":
				if distance > cast_range + target.radius + c.radius:
					usable = false
				else:
					score += 25.0
			"aoe_self":
				if distance > float(skill.get("aoe_radius", 100.0)) + target.radius + c.radius:
					usable = false
				else:
					score += 20.0 + float(enemy_count - 1) * 15.0
					if low_hp:
						score -= 10.0
			"zone":
				if distance > cast_range + target.radius:
					usable = false
				else:
					score += 14.0
					if target.current_hp <= 0:
						usable = false
					# 预判区域：目标当前所在位置；若目标高机动/距离过远则降低命中期望
					if distance > cast_range * 0.92:
						score -= 20.0
					if very_low and stype == "zone" and float(skill.get("cast_windup", 0.0)) > 0.45:
						score -= 12.0
					if str(skill.get("status_effect", "")) == "poison" and status_poison_max:
						score -= 25.0
			"dash":
				var dash_dmg: float = float(skill.get("dash_damage_multiplier", 0.0))
				if dash_dmg > 0.0:
					if distance > cast_range + target.radius + 80.0:
						usable = false
					else:
						score += 10.0 if distance > c.attack_range + 40.0 else -12.0
						if distance < c.attack_range * 0.6:
							score -= 20.0
				else:
					# 纯位移/逃生技能：低血或距离过近时使用
					if sim.uses_momentum() and distance > preferred_range*0.7:
						continue
					if low_hp or distance < preferred_range * 0.45:
						score += 35.0
					else:
						score -= 25.0
			"buff":
				var already_shield: bool = c.has_status("shield")
				var use_when: String = str(cond.get("use_when", ""))
				if use_when == "low_hp_once" and not low_hp:
					usable = false
				elif already_shield:
					usable = false
				else:
					if low_hp:
						score += 30.0
					if distance < 160.0 and c.school == "body":
						score += 12.0
					if sim.time < 1.2:
						score += 10.0
					if very_low and c.has_status("shield"):
						usable = false
			_:
				usable = false
		if not usable:
			continue
		# 性格/流派修正
		score += (aggression - 0.6) * 22.0
		score += (caution - 0.4) * 8.0
		score += sim.rng.randf_range(-4.0, 4.0)
		if score > best_score:
			best_score = score
			best = {"skill_id": skill_id, "score": score}
	return best if best_score > 42.0 else {}
