extends Node
## 建造模式 / 移动模式 / 建筑选择 的状态机与输入控制器。
## 只负责交互与预览：预览不创建正式实例，确认建造/移动统一通过 GameState.request_build/request_move。
## 节点位于 World 下，名称为 BuildModeController。

# 模式变化（NONE / BUILD / MOVE）
signal mode_changed(mode: int, info: Dictionary)
# 选中建筑变化（空字符串 = 未选中）
signal selection_changed(instance_id: String)
# 只有玩家再次点击已选中的建筑才进入，读档、移动和管理列表选中时不触发。
signal building_activated
# 操作失败提示（UI 显示原因）
signal action_failed(message: String)
# 操作完成提示：action 为 build / move / cancel，message 为玩家提示。
signal action_succeeded(action: String, message: String)

enum Mode { NONE, BUILD, MOVE }

const INVALID_GRID := Vector2i(-999, -999)
const BUILDING_VIEW_SCENE := "res://scenes/buildings/building_view.tscn"

var mode: int = Mode.NONE
var build_building_id: String = ""
var move_instance_id: String = ""
var selected_instance_id: String = ""

var hovered_grid: Vector2i = INVALID_GRID
var hover_valid: bool = false
var hover_reason: String = ""

var _ghost: BuildingView = null
var _debug_hover: bool = false

@onready var world_map: Node2D = get_parent()
@onready var overlay: Node2D = get_parent().get_node("GridOverlay")
@onready var top_overlay: Node2D = get_parent().get_node("TopOverlay")
@onready var preview_layer: Node2D = get_parent().get_node("PreviewLayer")
@onready var building_manager: Node = get_node("../../BuildingManager")
@onready var game_state: Node = get_node("../../GameState")

func _ready() -> void:
	game_state.resource_changed.connect(_refresh_hover_state)
	game_state.game_loaded.connect(_on_game_loaded)
	building_manager.building_changed.connect(_on_world_changed)

func _on_game_loaded() -> void:
	# 读档 / 新游戏：退出建造/移动模式并清空选择，避免旧选择指向新实例
	_finish_mode()
	select_instance("")

func _process(_delta: float) -> void:
	if _debug_hover:
		return
	# 鼠标位于任意 UI 控件上时不显示世界悬停（UI 点击不穿透到地图）
	if get_viewport().gui_get_hovered_control() != null:
		_apply_hover(INVALID_GRID)
		return
	_apply_hover(GridUtils.visual_to_grid(world_map.get_local_mouse_position()))

# ---------------------------------------------------------------------------
# 输入
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if mode != Mode.NONE:
				cancel_current()
			elif selected_instance_id != "":
				select_instance("")
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			match mode:
				Mode.BUILD, Mode.MOVE:
					confirm_current()
					get_viewport().set_input_as_handled()
				Mode.NONE:
					var local: Vector2 = world_map.make_canvas_position_local(event.position)
					var target: String = world_map.get_building_at_local(local)
					if target != "" and target == selected_instance_id:
						building_activated.emit()
					else:
						select_instance(target)
					get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT and mode != Mode.NONE:
			cancel_current()
			get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# 选择
# ---------------------------------------------------------------------------

func select_instance(instance_id: String) -> void:
	var target: String = instance_id
	if target != "" and building_manager.get_building(target) == null:
		target = ""
	if selected_instance_id == target:
		return
	selected_instance_id = target
	overlay.selected_instance_id = target
	top_overlay.selected_instance_id = target
	world_map.set_selected_instance(target)
	overlay.queue_redraw()
	top_overlay.queue_redraw()
	selection_changed.emit(target)

# ---------------------------------------------------------------------------
# 建造模式
# ---------------------------------------------------------------------------

## 进入建造模式：鼠标跟随半透明建筑预览，左键确认，右键 / Esc 取消。
func start_build(building_id: String) -> bool:
	var def: BuildingDefinition = building_manager.get_definition(building_id)
	if def == null:
		return false
	_clear_ghost()
	mode = Mode.BUILD
	build_building_id = building_id
	move_instance_id = ""
	select_instance("")
	_ghost = _create_ghost(building_id, def.size)
	mode_changed.emit(mode, {"building_id": building_id})
	_refresh_hover_state()
	return true

# ---------------------------------------------------------------------------
# 移动模式
# ---------------------------------------------------------------------------

## 进入移动模式：原位置的建筑实例保持不变，只有预览跟随鼠标。
func start_move(instance_id: String) -> bool:
	var inst: BuildingInstance = building_manager.get_building(instance_id)
	if inst == null:
		return false
	var def: BuildingDefinition = building_manager.get_definition(inst.building_id)
	if def == null:
		return false
	_clear_ghost()
	mode = Mode.MOVE
	move_instance_id = instance_id
	build_building_id = ""
	# 移动时保持该建筑处于选中状态
	if selected_instance_id != instance_id:
		select_instance(instance_id)
	_ghost = _create_ghost(inst.building_id, def.size)
	mode_changed.emit(mode, {"instance_id": instance_id})
	_refresh_hover_state()
	return true

# ---------------------------------------------------------------------------
# 确认 / 取消
# ---------------------------------------------------------------------------

## 当前位置的占地左上角（逻辑坐标）。所有建造与移动都以鼠标悬停格为占地左上角并自动吸附网格。
func get_footprint_origin() -> Vector2i:
	return hovered_grid

## 确认当前建造 / 移动（左键或测试调用）。返回是否成功。
func confirm_current() -> bool:
	match mode:
		Mode.BUILD:
			return _confirm_build()
		Mode.MOVE:
			return _confirm_move()
	return false

func _confirm_build() -> bool:
	if mode != Mode.BUILD:
		return false
	var origin: Vector2i = get_footprint_origin()
	if origin == INVALID_GRID:
		action_failed.emit("请把鼠标移到地图上选择位置")
		return false
	var reason: String = building_manager.get_build_block_reason_at(build_building_id, origin)
	if reason != "":
		action_failed.emit("无法建造：%s" % reason)
		return false
	var built_type: String = build_building_id
	# 通过 GameState.request_build 走统一校验与扣费
	if not game_state.request_build(built_type, origin):
		action_failed.emit("建造失败")
		return false
	var new_instance: BuildingInstance = building_manager.get_instance_by_building_id(built_type)
	_finish_mode()
	action_succeeded.emit("build", "建造完成")
	if new_instance != null:
		select_instance(new_instance.instance_id)
	return true

func _confirm_move() -> bool:
	if mode != Mode.MOVE:
		return false
	var origin: Vector2i = get_footprint_origin()
	if origin == INVALID_GRID:
		action_failed.emit("请把鼠标移到地图上选择位置")
		return false
	var reason: String = building_manager.get_move_block_reason(move_instance_id, origin)
	if reason != "":
		action_failed.emit("无法移动：%s" % reason)
		return false
	var moving_id: String = move_instance_id
	if not game_state.request_move(moving_id, origin):
		action_failed.emit("移动失败")
		return false
	_finish_mode()
	action_succeeded.emit("move", "移动完成")
	select_instance(moving_id)
	return true

## 取消当前建造 / 移动（右键 / Esc）；原建筑位置、信仰均不改变。
func cancel_current() -> void:
	if mode == Mode.NONE:
		if selected_instance_id != "":
			select_instance("")
		return
	var cancelled_mode: int = mode
	_finish_mode()
	action_succeeded.emit("cancel", "已取消" if cancelled_mode == Mode.BUILD else "已取消移动")

# ---------------------------------------------------------------------------
# 悬停与预览刷新
# ---------------------------------------------------------------------------

func _refresh_hover_state() -> void:
	# 资源或建筑变化后，重新计算当前悬停格的可操作性
	_apply_hover(hovered_grid)

func _apply_hover(grid: Vector2i) -> void:
	hovered_grid = grid
	hover_valid = false
	hover_reason = ""
	var overlay_footprint_visible: bool = false
	var footprint_size: Vector2i = Vector2i.ONE

	match mode:
		Mode.BUILD:
			var def: BuildingDefinition = building_manager.get_definition(build_building_id)
			if def != null and grid != INVALID_GRID:
				overlay_footprint_visible = true
				hover_reason = building_manager.get_build_block_reason_at(build_building_id, grid)
				hover_valid = hover_reason == ""
				footprint_size = def.size
				top_overlay.footprint_origin = grid
				top_overlay.footprint_size = def.size
				_update_ghost(grid, def.size, hover_valid)
		Mode.MOVE:
			var inst: BuildingInstance = building_manager.get_building(move_instance_id)
			if inst != null and grid != INVALID_GRID:
				var inst_def: BuildingDefinition = building_manager.get_definition(inst.building_id)
				if inst_def != null:
					overlay_footprint_visible = true
					hover_reason = building_manager.get_move_block_reason(move_instance_id, grid)
					hover_valid = hover_reason == ""
					footprint_size = inst_def.size
					top_overlay.footprint_origin = grid
					top_overlay.footprint_size = inst_def.size
					_update_ghost(grid, inst_def.size, hover_valid)
		Mode.NONE:
			pass

	overlay.footprint_visible = overlay_footprint_visible
	overlay.footprint_valid = hover_valid
	overlay.cursor_grid = grid if (mode == Mode.NONE and GridUtils.is_inside_map(grid)) else INVALID_GRID
	top_overlay.footprint_visible = overlay_footprint_visible
	top_overlay.footprint_valid = hover_valid
	overlay.queue_redraw()
	top_overlay.queue_redraw()

func _update_ghost(grid: Vector2i, size: Vector2i, valid: bool) -> void:
	if _ghost == null or not is_instance_valid(_ghost):
		return
	_ghost.visible = grid != INVALID_GRID
	_ghost.position = GridUtils.get_footprint_center(grid, size)
	if valid:
		_ghost.modulate = Color(0.72, 1.0, 0.80, 0.72)
	else:
		_ghost.modulate = Color(1.0, 0.52, 0.50, 0.68)

func _create_ghost(building_id: String, size: Vector2i) -> BuildingView:
	var ghost: BuildingView = load(BUILDING_VIEW_SCENE).instantiate()
	preview_layer.add_child(ghost)
	ghost.setup_preview(building_id, size)
	ghost.modulate = Color(0.72, 1.0, 0.80, 0.72)
	return ghost

func _clear_ghost() -> void:
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null

func _finish_mode() -> void:
	_clear_ghost()
	mode = Mode.NONE
	build_building_id = ""
	move_instance_id = ""
	hover_valid = false
	hover_reason = ""
	overlay.footprint_visible = false
	if overlay != null:
		overlay.queue_redraw()
	if top_overlay != null:
		top_overlay.footprint_visible = false
		top_overlay.queue_redraw()
	mode_changed.emit(mode, {})

func _on_world_changed() -> void:
	# 建筑被建造 / 移动 / 读档替换后：清理失效的选择与移动目标，并刷新悬停预览
	if selected_instance_id != "" and building_manager.get_building(selected_instance_id) == null:
		select_instance("")
	if mode == Mode.MOVE and building_manager.get_building(move_instance_id) == null:
		_finish_mode()
	_refresh_hover_state()

# ---------------------------------------------------------------------------
# 测试 / 截图辅助：直接设定悬停格（不依赖真实鼠标）
# ---------------------------------------------------------------------------

func set_debug_hover(grid: Vector2i) -> void:
	_debug_hover = true
	_apply_hover(grid)

func clear_debug_hover() -> void:
	_debug_hover = false

func get_ghost() -> BuildingView:
	return _ghost

func is_in_build_mode() -> bool:
	return mode == Mode.BUILD

func is_in_move_mode() -> bool:
	return mode == Mode.MOVE
