extends SceneTree
## 使用独立开局复现：先选投射门、多次切换建造分类，再点研究院。
var main: Node
var ui: Control
var tm: Node
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _frames(n := 3) -> void:
	for i in n:
		await process_frame

func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failures += 1

func _click(pos: Vector2, advance := false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	root.push_input(motion, true)
	for down in [true,false]:
		var ev := InputEventMouseButton.new()
		ev.position = pos
		ev.global_position = pos
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		root.push_input(ev,true)
		if down and advance:
			tm._physics_process(tm.tick_interval / tm.get_time_speed())
		await _frames()

func _point(id: String) -> Vector2:
	var inst: BuildingInstance = ui.building_manager.get_instance_by_building_id(id)
	return ui.world.get_global_transform_with_canvas() * GridUtils.get_footprint_center(inst.grid_position, inst.size)

func _shot(id: String) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("SHOT_DIR") == "":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("SHOT_DIR").path_join(id+".png"))

func _run() -> void:
	root.size = Vector2i(1280,720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames()
	ui = main.get_node("UI/MainUI")
	main.get_node("AIServiceClient").apply_settings({"enabled":false,"provider":"rule","api_key":""})
	ui.save_manager.save_path = "user://test_building_entry.json"
	ui.save_manager.new_game(true)
	ui.game_state.complete_onboarding()
	ui._tutorial.hide()
	tm = ui.tick_manager
	tm.set_physics_process(false)
	tm.set_paused(true)
	ui.left_panel.show()
	await _frames(6)
	_check(not ui.get_node("OnboardingOverlay").is_open() and ui.left_panel.category_bar.visible and ui.left_panel.category_bar.get_child_count() > 0,"完整 HUD 夹具已结束引导并显示分类")
	var panels = ui.world_panels
	var column: Node = ui.detail_level.get_parent()
	var original := column.get_child_count()
	await _click(_point("projection_gate"))
	_check(ui.right_panel.visible and ui.special_button.text=="打开投射门","地图点击投射门")
	var first_preview: Control = ui._detail_preview_box
	for i in 7:
		var b: Button = ui.category_bar.get_child((i+1)%ui.category_bar.get_child_count())
		await _click(b.get_global_rect().get_center())
		_check(ui._selected_category==ui._categories[(i+1)%ui.category_bar.get_child_count()].id,"建造分类 %d" % i)
	ui.left_panel.hide()
	await _click(_point("system_lab"))
	await _frames()
	var bounds:=root.get_visible_rect()
	print("children=",column.get_child_count()," original=",original," button=",ui.special_button.get_global_rect()," viewport=",bounds)
	_check(column.get_child_count()==original and first_preview==ui._detail_preview_box,"始终只有一个建筑预览")
	_check(ui.detail_name.text=="系统研究院" and ui._detail_preview_tex.texture_normal==BuildingView.get_building_texture("system_lab") and first_preview==ui._detail_preview_box,"研究院图文一致")
	_check(ui.special_button.is_visible_in_tree() and bounds.encloses(ui.special_button.get_global_rect()) and bounds.encloses(ui.move_button.get_global_rect()),"入口、移动按钮均在屏幕内")
	await _shot("building")
	await _click(ui.special_button.get_global_rect().get_center())
	_check(panels.visible and panels.get_current_panel()=="lab","暂停时从右侧进入研究院")
	await _shot("opened_lab")
	panels._close_all()
	await _frames()
	for pair in [["projection_gate","gate"],["observatory","observatory"],["system_lab","lab"]]:
		var id: String = pair[0]
		await _click(_point(id))
		_check(ui._detail_preview_tex.texture_normal==BuildingView.get_building_texture(id),"跟随所选建筑 "+id)
		tm.set_speed(4)
		var before: int = ui.world_manager.get_connected_worlds()[0].world_time
		await _click(ui.special_button.get_global_rect().get_center(),true)
		_check(panels.visible and panels.get_current_panel()==pair[1] and ui.world_manager.get_connected_worlds()[0].world_time>before,"四倍速跨时辰点击 "+id)
		panels._close_all()
		await _frames()
		await _click(ui._detail_preview_box.get_global_rect().get_center())
		_check(panels.visible and panels.get_current_panel()==pair[1],"点击预览直接进入 "+id)
		panels._close_all()
		await _frames()
		await _click(_point(id))
		_check(panels.visible and panels.get_current_panel()==pair[1],"再次点击地图建筑进入 "+id)
		panels._close_all()
		await _frames()
	await _click(_point("main_temple"))
	await _click(_point("main_temple"))
	_check(not panels.visible and not ui.special_button.visible and ui.right_panel.visible,"普通建筑保留管理操作")
	print("ENTRY failures=",failures)
	quit(1 if failures else 0)
