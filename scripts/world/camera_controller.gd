extends Camera2D
## 摄像机控制：WASD/方向键平移、滚轮缩放、中键平移、右键环绕、镜头复位。
## 只影响视觉视角，不修改任何游戏数据。

const CONFIG_PATH := "res://data/game_config.json"
signal orbit_changed(pitch_degrees: float, yaw_degrees: float)
const DEFAULT_PITCH := 30.0
const DRAG_THRESHOLD := 4.0
var pitch := DEFAULT_PITCH
var yaw := 0.0
var _right_down := false
var _rotating := false
var _pending_drag := Vector2.ZERO

func set_pitch(degrees: float) -> void:
	_set_angles(degrees, yaw)

func _set_angles(vertical: float, horizontal: float) -> void:
	if get_node("../BuildModeController").mode != 0:
		vertical = DEFAULT_PITCH
		horizontal = 0.0
	var next := clampf(vertical, 0.0, 75.0)
	var turn := wrapf(horizontal, -180.0, 180.0)
	if pitch == next and yaw == turn:
		return
	pitch = next
	yaw = turn
	orbit_changed.emit(pitch, yaw)

func reset_angles() -> void:
	_right_down = false
	_set_angles(DEFAULT_PITCH, 0.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_right_down = false
		_dragging = false

@export var move_speed: float = 520.0
@export var min_zoom: float = 0.5
@export var max_zoom: float = 2.0
@export var zoom_step: float = 0.08
@export var default_zoom: float = 0.9
var _default_position: Vector2 = Vector2.ZERO
var _dragging: bool = false

func _ready() -> void:
	_load_config()
	default_zoom = clampf(default_zoom * 0.84, min_zoom, max_zoom)
	# 默认对准浮空岛中心（略向下偏，露出岛屿下半部分）
	_default_position = GridUtils.get_map_center_local() + Vector2(-129.0, 57.0)
	position = _default_position
	zoom = Vector2(default_zoom, default_zoom)

func _load_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var cfg = parsed.get("camera", {})
	if typeof(cfg) == TYPE_DICTIONARY:
		default_zoom = float(cfg.get("default_zoom", default_zoom))
		min_zoom = float(cfg.get("min_zoom", min_zoom))
		max_zoom = float(cfg.get("max_zoom", max_zoom))
		zoom_step = float(cfg.get("zoom_step", zoom_step))
		move_speed = float(cfg.get("move_speed", move_speed))

func _process(delta: float) -> void:
	var direction := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"):
		direction.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_action_pressed("ui_right"):
		direction.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		direction.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		direction.y += 1.0
	if direction != Vector2.ZERO:
		position += direction.normalized() * move_speed * delta / maxf(0.1, zoom.x)
		_clamp_position()

## 只从地图开始拖动，越过面板后仍能接收松键。
func _input(event: InputEvent) -> void:
	if not _right_down:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		_right_down = false
		if not _rotating:
			get_node("../BuildModeController").select_instance("")
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if not (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
			_right_down = false
			return
		get_viewport().set_input_as_handled()
		_pending_drag += event.relative
		if not _rotating and _pending_drag.length() < DRAG_THRESHOLD:
			return
		_rotating = true
		_set_angles(pitch - _pending_drag.y * 0.22, yaw - _pending_drag.x * 0.30)
		_pending_drag = Vector2.ZERO

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if get_node("../BuildModeController").mode == 0:
				_right_down = true
				_rotating = false
				_pending_drag = Vector2.ZERO
				get_viewport().set_input_as_handled()
		elif event.shift_pressed and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at_screen(event.position, zoom.x + zoom_step)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at_screen(event.position, zoom.x - zoom_step)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = event.pressed
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		position -= event.relative / maxf(0.1, zoom.x)
		_clamp_position()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_PAGEUP,KEY_PAGEDOWN]:
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_HOME:
		reset_camera()
		get_viewport().set_input_as_handled()

func _zoom_at_screen(screen_pos: Vector2, requested_zoom: float) -> void:
	var old_zoom: float = zoom.x
	var new_zoom: float = clampf(requested_zoom, min_zoom, max_zoom)
	if is_equal_approx(old_zoom, new_zoom):
		return
	var viewport_center: Vector2 = get_viewport_rect().size * 0.5
	var offset: Vector2 = screen_pos - viewport_center
	# 让鼠标指向的世界位置在缩放前后保持不动
	position += offset * (1.0 / old_zoom - 1.0 / new_zoom)
	zoom = Vector2(new_zoom, new_zoom)
	_clamp_position()

func _clamp_position() -> void:
	var center: Vector2 = GridUtils.get_map_center_local()
	var half_extent: Vector2 = Vector2(GridUtils.map_size.x, GridUtils.map_size.y) * Vector2(
		GridUtils.tile_width * 0.5, GridUtils.tile_height * 0.5
	) + Vector2(220.0, 200.0)
	position.x = clampf(position.x, center.x - half_extent.x, center.x + half_extent.x)
	position.y = clampf(position.y, center.y - half_extent.y, center.y + half_extent.y)

## 镜头复位：回到默认中心与默认缩放。
func reset_camera() -> void:
	reset_angles()
	_default_position = GridUtils.get_map_center_local() + Vector2(-129.0, 57.0)
	position = _default_position
	zoom = Vector2(default_zoom, default_zoom)

## 把镜头中心移到某个地图局部坐标（建筑管理面板定位用）。
func focus_on(local_position: Vector2) -> void:
	reset_angles()
	position = local_position + Vector2(0.0, -20.0)
	_clamp_position()
