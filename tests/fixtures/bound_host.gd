extends "res://tests/helpers/test_case.gd"
## 每例重新创建主场景和固定种子的青云界，使用真实研发、投放与干预流程。

const WORLD_ID := "tdd_world"
const SEED := 930202

var main: Node
var saves: Node
var simulation: Node
var intervention: Node
var session: Node
var world: WorldInstance
var host: CharacterInstance
var _save_path: String

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	saves = main.get_node("SaveManager")
	_save_path = "user://tdd_%d_%d.json" % [OS.get_process_id(), get_instance_id()]
	saves.save_path = _save_path
	tree.root.add_child(main)
	await tree.process_frame
	main.get_node("AIServiceClient").apply_settings({"enabled": false, "provider": "rule"})
	saves.new_game()
	main.get_node("TickManager").set_paused(true)
	simulation = main.get_node("WorldSimulation")
	intervention = main.get_node("InterventionManager")
	session = main.get_node("WorldSessionController")
	var buildings := main.get_node("BuildingManager")
	var worlds := main.get_node("WorldManager")
	var systems := main.get_node("SystemManager")

	main.get_node("GameState").add_faith(1000000)
	assert_true(buildings.build("projection_gate"), "建造投射门")
	assert_true(buildings.build("system_lab"), "建造研究院")
	world = WorldGenerator.generate(worlds.get_definition("qingyun_world"), SEED, WORLD_ID, 1,
		{"competition": false, "corruption": false, "corruption_roll": false})
	worlds.restore_state([], [world], 20, "", 1)
	assert_true(session.enter_world(WORLD_ID), "进入测试世界")
	assert_true(systems.start_research("checkin_system"), "开始研发签到系统")
	if not failures.is_empty():
		return
	var system: SystemInstance = systems.get_researching_system()
	for i in range(system.research_total_ticks):
		systems.on_main_tick()
	host = world.get_character(world.candidate_host_ids[0])
	assert_true(systems.deploy_system(system.system_id, WORLD_ID, host.character_id), "投放签到系统")

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	if not _save_path.is_empty():
		for suffix in ["", ".tmp", ".bak"]:
			var path: String = _save_path + suffix
			if FileAccess.file_exists(path):
				assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK, "清理测试存档")
