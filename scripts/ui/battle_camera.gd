class_name BattleCamera
extends Node2D
## 战斗镜头：只负责观看视角（跟随/缩放/平移），不影响任何战斗逻辑。

var follow_id: String = ""
var follow_mode: String = "auto"   # auto / host / actor / free
var focus: Vector2 = Vector2(480.0, 270.0)
var zoom: float = 1.0
var base_zoom: float = 1.0
var arena_size: Vector2 = Vector2(960.0, 540.0)
var _shake: float = 0.0
var _auto_frame := true

func configure(arena: Dictionary) -> void:
	arena_size = Vector2(float(arena.get("width", 960.0)), float(arena.get("height", 540.0)))
	focus = arena_size * 0.5
	zoom = 1.0
	_auto_frame = true

func reset_view() -> void:
	zoom = 1.0
	_auto_frame = true
	focus = arena_size * 0.5
	_shake = 0.0

func set_follow(character_id: String, mode: String = "actor") -> void:
	_auto_frame = mode == "auto"
	follow_id = character_id
	follow_mode = mode
	if character_id == "":
		follow_mode = "auto"

func set_free() -> void:
	follow_id = ""
	follow_mode = "free"

func update_follow(snapshot: Dictionary, delta: float, host_id: String = "") -> void:
	var target: Dictionary = {}
	var candidates: Array = []
	for c in snapshot.get("combatants", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		candidates.append(c)
		if follow_id != "" and str(c.get("character_id", "")) == follow_id:
			target = c
		elif follow_id == "" and host_id != "" and str(c.get("character_id", "")) == host_id:
			target = c
	if target.is_empty() and follow_id == "" and follow_mode != "free" and candidates.size() > 0:
		for c2 in candidates:
			if bool(c2.get("alive", true)) and not bool(c2.get("escaped", false)):
				target = c2
				break
	if follow_mode == "auto" and _auto_frame:
		var bounds := Rect2()
		var count := 0
		for unit in candidates:
			if not unit.alive or unit.escaped:
				continue
			var point := Vector2(unit.position.x,unit.position.y)
			bounds = Rect2(point,Vector2.ZERO) if count==0 else bounds.expand(point)
			count += 1
		if count > 0:
			var extent := bounds.size+Vector2(310,280)
			var goal := clampf(minf(arena_size.x/extent.x,arena_size.y/extent.y),1.,1.48 if count<=2 else 1.23)
			zoom = lerpf(zoom,goal,1.-exp(-delta*(6. if goal<zoom else 2.5)))
			focus = focus.lerp(bounds.get_center()-Vector2(0,22),1.-exp(-delta*5.))
	elif follow_mode == "free":
		pass
	elif not target.is_empty():
		var pos = target.get("position", {})
		var tp: Vector2 = Vector2(float(pos.get("x", focus.x)) if typeof(pos) == TYPE_DICTIONARY else focus.x, float(pos.get("y", focus.y)) if typeof(pos) == TYPE_DICTIONARY else focus.y)
		var k: float = clampf(delta * 4.5, 0.0, 1.0)
		focus = focus.lerp(tp, k)
	_clamp_focus()
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 2.5)

func add_shake(amount: float) -> void:
	_shake = minf(1.0, _shake + amount)

func pan(world_delta: Vector2) -> void:
	follow_mode = "free"
	follow_id = ""
	focus += world_delta / maxf(0.2, zoom)
	_clamp_focus()

func zoom_by(factor: float) -> void:
	_auto_frame = false
	zoom = clampf(zoom * factor, 0.75, 2.6)

func _clamp_focus() -> void:
	var half: Vector2 = arena_size / (2.0 * maxf(0.5, zoom))
	focus.x = clampf(focus.x, minf(half.x, arena_size.x * 0.5), maxf(arena_size.x - half.x, arena_size.x * 0.5))
	focus.y = clampf(focus.y, minf(half.y, arena_size.y * 0.5), maxf(arena_size.y - half.y, arena_size.y * 0.5))

func get_transform_for(rect_size: Vector2) -> Dictionary:
	var view_size: Vector2 = arena_size / maxf(0.5, zoom)
	var scale: float = minf(rect_size.x / view_size.x, rect_size.y / view_size.y)
	return {"scale": scale, "origin": rect_size * 0.5 - focus * scale}

func world_to_screen(world_pos: Vector2, rect_size: Vector2) -> Vector2:
	var t: Dictionary = get_transform_for(rect_size)
	return (t["origin"] as Vector2) + world_pos * float(t["scale"])

func screen_to_world(screen_pos: Vector2, rect_size: Vector2) -> Vector2:
	var t: Dictionary = get_transform_for(rect_size)
	return (screen_pos - (t["origin"] as Vector2)) / maxf(0.001, float(t["scale"]))
