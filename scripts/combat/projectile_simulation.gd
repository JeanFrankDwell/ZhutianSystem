class_name ProjectileSimulation
extends RefCounted
## 投射物模拟：固定步长移动、边界裁剪、命中检测（支持穿透与多段投射物）。
## 纯逻辑，不依赖动画/节点；BattleView 只读取这里生成的真实状态用于绘制。

var projectiles: Array = []
var next_projectile_seq: int = 0

func spawn(owner: CombatantState, skill: Dictionary, direction: Vector2, speed_override: float = -1.0, time: float = 0.0, step: int = 0) -> Dictionary:
	next_projectile_seq += 1
	var dir: Vector2 = direction.normalized() if direction.length() > 0.001 else Vector2.RIGHT
	var speed: float = speed_override if speed_override > 0.0 else float(skill.get("projectile_speed", 480.0))
	var p: Dictionary = {
		"projectile_id": "proj_%d" % next_projectile_seq,
		"owner_id": owner.character_id,
		"team_id": owner.team_id,
		"skill_id": str(skill.get("skill_id", "")),
		"skill_name": str(skill.get("name", "")),
		"position": {"x": owner.position.x + dir.x * (owner.radius + 6.0), "y": owner.position.y + dir.y * (owner.radius + 6.0)},
		"velocity": {"x": dir.x * speed, "y": dir.y * speed},
		"speed": speed,
		"radius": float(skill.get("projectile_radius", 8.0)),
		"damage_multiplier": float(skill.get("damage_multiplier", 1.0)),
		"status_effect": str(skill.get("status_effect", "")),
		"status_duration": float(skill.get("status_duration", 0.0)),
		"status_stacks": int(skill.get("status_stacks", 1)),
		"ttl": 3.0,
		"pierce": int(skill.get("pierce", 0)),
		"hit_ids": [],
		"skill": skill.duplicate(true),
		"visual_ref": (skill.get("visual_ref", {}) as Dictionary).duplicate(true) if typeof(skill.get("visual_ref", {})) == TYPE_DICTIONARY else {},
		"created_time": time,
		"created_step": step,
	}
	projectiles.append(p)
	return p

func update(dt: float, combatants: Array, arena: Dictionary) -> Array:
	var hits: Array = []
	if dt <= 0.0:
		return hits
	var w: float = float(arena.get("width", 960.0))
	var h: float = float(arena.get("height", 540.0))
	var margin: float = float(arena.get("margin", 36.0))
	var kept: Array = []
	for raw in projectiles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var p: Dictionary = raw
		var pos: Vector2 = _to_vec2(p.get("position", {}))
		var vel: Vector2 = _to_vec2(p.get("velocity", {}))
		pos += vel * dt
		p["position"] = {"x": pos.x, "y": pos.y}
		p["ttl"] = float(p.get("ttl", 3.0)) - dt
		var alive_p: bool = float(p["ttl"]) > 0.0
		if pos.x < margin - 20.0 or pos.x > w - margin + 20.0 or pos.y < margin - 20.0 or pos.y > h - margin + 20.0:
			alive_p = false
		if alive_p:
			var p_radius: float = float(p.get("radius", 8.0))
			var hit_ids: Array = p.get("hit_ids", [])
			for c in combatants:
				if not (c is CombatantState):
					continue
				var target: CombatantState = c
				if not target.is_active():
					continue
				if target.character_id == str(p.get("owner_id", "")):
					continue
				if target.team_id == int(p.get("team_id", 0)):
					continue
				if hit_ids.has(target.character_id):
					continue
				if pos.distance_to(target.position) <= p_radius + target.radius:
					hit_ids.append(target.character_id)
					p["hit_ids"] = hit_ids
					hits.append({"projectile": p, "target_id": target.character_id, "position": {"x": pos.x, "y": pos.y}})
					if int(p.get("pierce", 0)) > 0:
						p["pierce"] = int(p["pierce"]) - 1
					else:
						alive_p = false
						break
		if alive_p:
			kept.append(p)
	projectiles = kept
	return hits

func to_dict() -> Dictionary:
	return {"projectiles": projectiles.duplicate(true), "next_projectile_seq": next_projectile_seq}

static func from_dict(data: Dictionary) -> ProjectileSimulation:
	var ps := ProjectileSimulation.new()
	ps.next_projectile_seq = int(data.get("next_projectile_seq", 0))
	var raw = data.get("projectiles", [])
	if typeof(raw) == TYPE_ARRAY:
		ps.projectiles = raw.duplicate(true)
	return ps

static func _to_vec2(v) -> Vector2:
	if typeof(v) == TYPE_DICTIONARY:
		return Vector2(float(v.get("x", 0.0)), float(v.get("y", 0.0)))
	if v is Vector2:
		return v
	return Vector2.ZERO
