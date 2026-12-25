extends SceneTree
## 实机图形截图脚本：验证 5 座 32-bit 像素风建筑在 Godot 4.8 浮空岛与建造/详情 UI 中的真实渲染效果！

const OUT_DIR := "res://artifacts/screenshots/legacy/buildings_v1"
const SHOT_SAVE_PATH := "user://building_shot_save.json"

func _initialize() -> void:
	await _run()

func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var dir_path: String = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path: String = dir_path.path_join(file_name)
	var err: int = image.save_png(path)
	print("[building_shot] %s err=%d size=%s" % [path, err, image.get_size()])

func _run() -> void:
	var target_res := Vector2i(1280, 720)
	root.size = target_res
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait_frames(3)
	DisplayServer.window_set_size(target_res)
	root.size = target_res
	await _wait_frames(4)

	var gs: Node = main.get_node("GameState")
	var bm: Node = main.get_node("BuildingManager")
	var tm: Node = main.get_node("TickManager")
	var sm: Node = main.get_node("SaveManager")
	var world: Node2D = main.get_node("World")
	var controller: Node = world.get_node("BuildModeController")
	var camera: Camera2D = world.get_node("Camera2D")
	var ui: Control = main.get_node("UI/MainUI")

	sm.save_path = SHOT_SAVE_PATH
	sm.new_game()
	tm.set_paused(true)
	camera.reset_camera()
	gs.add_faith(5000)

	# 1) 建造全部 5 座建筑并激活全部三种邻接组合
	var furnace: BuildingInstance = bm.get_instance_by_building_id("faith_furnace")
	bm.move_building(furnace.instance_id, Vector2i(3, 0))
	bm.build("system_lab", Vector2i(0, 3))
	bm.build("observatory", Vector2i(6, 5))
	bm.build("projection_gate", Vector2i(8, 5))
	var temple: BuildingInstance = bm.get_instance_by_building_id("main_temple")
	gs.mark_first_faith_return()
	bm.upgrade(temple.instance_id)
	bm.upgrade(furnace.instance_id)
	bm.upgrade(bm.get_instance_by_building_id("observatory").instance_id)
	bm.upgrade(bm.get_instance_by_building_id("system_lab").instance_id)
	ui._refresh_all()
	ui.toast_label.visible = false
	await _wait_frames(20)
	ui.toast_label.visible = false
	await _capture("01_island_all_buildings.png")

	# 2) 选中系统研究院展示右侧建筑详情立绘卡 + 组合效果
	controller.select_instance(bm.get_instance_by_building_id("system_lab").instance_id)
	await _wait_frames(12)
	ui.toast_label.visible = false
	await _capture("02_building_selected_detail.png")

	# 3) 选中主神殿 + 建造预览截图
	controller.select_instance("")
	sm.new_game()
	camera.reset_camera()
	gs.add_faith(500)
	controller.start_build("observatory")
	controller.set_debug_hover(Vector2i(5, 4))
	await _wait_frames(12)
	ui.toast_label.visible = false
	await _capture("03_build_preview_observatory.png")

	for p in [SHOT_SAVE_PATH, SHOT_SAVE_PATH + ".bak", SHOT_SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	quit(0)
