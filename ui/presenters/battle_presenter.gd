extends RefCounted
## 战斗播放状态与正式推进接口。

var combat_manager: Node
var invasion_manager: Node
var world: WorldInstance
var battle_id: String = ""
var simulation: CombatSimulation
var accumulator: float = 0.0
var paused: bool = false
var speed: int = 1
var mode: String = ""
var finalized_result: Dictionary = {}

func clear() -> void:
	combat_manager = null
	invasion_manager = null
	world = null
	battle_id = ""
	simulation = null
	mode = ""
	accumulator = 0.0
	paused = false
	speed = 1
	finalized_result = {}

func bind_live(manager: Node, world_value: WorldInstance, requested_battle_id: String) -> bool:
	if manager == null or world_value == null or requested_battle_id == "":
		return false
	var active: CombatSimulation = manager.get_active_simulation(world_value, requested_battle_id)
	if active == null:
		return false
	combat_manager = manager
	invasion_manager = null
	world = world_value
	battle_id = requested_battle_id
	simulation = active
	mode = "live"
	accumulator = 0.0
	paused = false
	speed = 1
	finalized_result = {}
	return true

func bind_invasion(manager: Node, requested_battle_id: String) -> bool:
	if manager == null or requested_battle_id == "":
		return false
	var active: CombatSimulation = manager.get_active_simulation(requested_battle_id)
	if active == null:
		return false
	combat_manager = null
	invasion_manager = manager
	world = null
	battle_id = requested_battle_id
	simulation = active
	mode = "invasion"
	accumulator = 0.0
	paused = false
	speed = 1
	finalized_result = {}
	return true

func bind_replay(replay_simulation: CombatSimulation) -> bool:
	if replay_simulation == null:
		return false
	combat_manager = null
	invasion_manager = null
	world = null
	battle_id = replay_simulation.battle_id
	simulation = replay_simulation
	mode = "replay"
	accumulator = 0.0
	paused = false
	speed = 1
	finalized_result = {}
	return true

func advance(_delta: float) -> Dictionary:
	if not finalized_result.is_empty():
		return finalized_result
	if simulation == null or simulation.state != "running":
		return {}
	if paused:
		return {"ok": true, "advanced": false, "snapshot": simulation.get_snapshot_for_view()}
	accumulator += _delta * float(speed)
	var steps: int = 0
	while accumulator >= simulation.timestep and steps < 120:
		accumulator -= simulation.timestep
		steps += 1
	if steps == 0:
		return {"ok": true, "advanced": false, "snapshot": simulation.get_snapshot_for_view()}
	var result: Dictionary = {}
	if mode == "replay":
		for _step in range(steps):
			if simulation.state != "running":
				break
			simulation.step()
		result = {
			"ok": true,
			"finished": simulation.state == "finished",
			"snapshot": simulation.get_snapshot_for_view(),
		}
	elif mode == "invasion" and invasion_manager != null:
		result = invasion_manager.step_active_battle(battle_id, steps)
	elif mode == "live" and combat_manager != null and world != null:
		result = combat_manager.step_active_battle(world, battle_id, steps)
	else:
		return {}
	result["advanced"] = steps > 0
	if bool(result.get("finished", false)):
		if mode == "invasion":
			var settled: Dictionary = invasion_manager.settle_active_battle(battle_id)
			result["settlement"] = settled
			result["record"] = invasion_manager.get_battle_record(battle_id)
		finalized_result = result
	return result

func set_paused(value: bool) -> void:
	paused = value

func set_speed(value: int) -> void:
	speed = value

func skip() -> Dictionary:
	if not finalized_result.is_empty():
		return finalized_result
	if mode == "invasion" and invasion_manager != null:
		accumulator = 0.0
		var result: Dictionary = invasion_manager.run_active_battle_to_end(battle_id)
		if not bool(result.get("ok", false)):
			return result
		result["finished"] = true
		result["advanced"] = true
		result["snapshot"] = simulation.get_snapshot_for_view()
		result["record"] = invasion_manager.get_battle_record(battle_id)
		finalized_result = result
		return result
	if mode == "replay" and simulation != null:
		accumulator = 0.0
		simulation.run_to_end()
		var replay_result: Dictionary = {
			"ok": true,
			"advanced": true,
			"finished": true,
			"snapshot": simulation.get_snapshot_for_view(),
		}
		finalized_result = replay_result
		return replay_result
	if combat_manager == null or world == null or battle_id == "":
		return {}
	accumulator = 0.0
	var live_result: Dictionary = combat_manager.skip_active_battle(world, battle_id)
	finalized_result = live_result
	return live_result
