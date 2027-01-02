class_name UIMotion
extends RefCounted
## 通用界面动效入口。保持轻量、可中断，避免各面板重复维护 Tween。

const HOVER_SCALE := 1.03
const FOCUS_SCALE := 1.02
const PRESS_SCALE := 0.94
const HOVER_TINT := Color(1.0, 0.985, 0.92)
const FOCUS_TINT := Color(1.0, 0.992, 0.96)
const PRESS_TINT := Color(0.84, 0.80, 0.72)

const BOUND_META := "ui_motion_bound"
const HOVER_META := "ui_motion_hover"
const FOCUS_META := "ui_motion_focus"
const TWEEN_META := "ui_motion_tween"
const REST_ALPHA_META := "ui_motion_rest_alpha"
const REST_TINT_META := "ui_motion_rest_tint"
const TOKEN_META := "ui_motion_token"
const CLOSING_META := "ui_motion_closing"
const CLICK_SFX_META := "ui_motion_click_sfx"

static var _bound_tree_id: int = 0

static func bind_button(button: BaseButton) -> void:
	if not is_instance_valid(button) or _meta_bool(button, BOUND_META):
		return
	button.set_meta(BOUND_META, true)
	button.set_meta(REST_TINT_META, button.self_modulate)
	_center_pivot(button)
	button.mouse_entered.connect(func() -> void:
		if not button.disabled:
			AudioManager.play_sfx("ui_hover")
		_set_button_hover(button, true))
	button.mouse_exited.connect(func() -> void: _set_button_hover(button, false))
	button.focus_entered.connect(func() -> void: _set_button_focus(button, true))
	button.focus_exited.connect(func() -> void: _set_button_focus(button, false))
	button.button_down.connect(func() -> void:
		if not button.disabled:
			var click_sfx: String = str(button.get_meta(CLICK_SFX_META, "ui_click"))
			if click_sfx != "":
				AudioManager.play_sfx(click_sfx)
		_set_button_pressed(button))
	button.button_up.connect(func() -> void: _refresh_button_feedback(button, Tween.TRANS_BACK))

## 为按钮指定按下音；传空字符串表示该按钮的反馈由显式语义音效负责，避免叠加两种按下音。
static func set_click_sfx(button: BaseButton, sfx: String) -> void:
	if is_instance_valid(button):
		button.set_meta(CLICK_SFX_META, sfx)

static func bind_buttons(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if root is BaseButton:
		bind_button(root)
	for child in root.find_children("*", "BaseButton", true, false):
		if child is BaseButton:
			bind_button(child)
	if root.is_inside_tree():
		_hook_tree(root.get_tree())

static func _hook_tree(tree: SceneTree) -> void:
	if tree == null or tree.get_instance_id() == _bound_tree_id:
		return
	_bound_tree_id = tree.get_instance_id()
	tree.node_added.connect(_on_tree_node_added)

static func _on_tree_node_added(node: Node) -> void:
	if node is BaseButton:
		bind_button(node)

static func pop_in(control: Control, delay: float = 0.0, from_scale: float = 0.965,
		duration: float = 0.18) -> Tween:
	if not is_instance_valid(control):
		return null
	_stop_control_tween(control)
	control.visible = true
	_center_pivot(control)
	var alpha: float = _rest_alpha(control)
	control.scale = Vector2.ONE * from_scale
	_set_alpha(control, 0.0)
	var tween := _create_control_tween(control)
	if tween == null:
		control.scale = Vector2.ONE
		_set_alpha(control, alpha)
		return null
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.set_parallel(true)
	tween.tween_property(control, "scale", Vector2.ONE, duration).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "modulate:a", alpha, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return tween

static func pop_out(control: Control, delay: float = 0.0, to_scale: float = 0.98,
		duration: float = 0.13) -> Tween:
	return _pop_out(control, delay, to_scale, duration, Callable())

static func _pop_out(control: Control, delay: float, to_scale: float, duration: float,
		on_hidden: Callable) -> Tween:
	if not is_instance_valid(control) or not control.visible:
		return null
	_stop_control_tween(control)
	_center_pivot(control)
	var token: int = _meta_int(control, TOKEN_META) + 1
	control.set_meta(TOKEN_META, token)
	control.set_meta(CLOSING_META, true)
	var alpha: float = _rest_alpha(control)
	var tween := _create_control_tween(control)
	if tween == null:
		control.remove_meta(CLOSING_META)
		control.visible = false
		_invoke_hidden(on_hidden)
		return null
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.set_parallel(true)
	tween.tween_property(control, "scale", Vector2.ONE * to_scale, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(control, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void:
		if not is_instance_valid(control) or _meta_int(control, TOKEN_META) != token:
			return
		control.scale = Vector2.ONE
		_set_alpha(control, alpha)
		control.visible = false
		control.remove_meta(CLOSING_META)
		_invoke_hidden(on_hidden)
	)
	return tween

static func dismiss(control: Control, on_hidden: Callable = Callable(), delay: float = 0.0,
		to_scale: float = 0.98, duration: float = 0.13, respect_headless: bool = true) -> Tween:
	if not is_instance_valid(control) or _meta_bool(control, CLOSING_META):
		return null
	if not control.visible:
		_invoke_hidden(on_hidden)
		return null
	if respect_headless and DisplayServer.get_name() == "headless":
		hide_now(control)
		_invoke_hidden(on_hidden)
		return null
	return _pop_out(control, delay, to_scale, duration, on_hidden)

static func is_dismissing(control: Control) -> bool:
	return is_instance_valid(control) and control.visible and _meta_bool(control, CLOSING_META)

static func fade_in(control: Control, delay: float = 0.0, duration: float = 0.14) -> Tween:
	if not is_instance_valid(control):
		return null
	_stop_control_tween(control)
	control.visible = true
	var alpha: float = _rest_alpha(control)
	_set_alpha(control, 0.0)
	var tween := _create_control_tween(control)
	if tween == null:
		_set_alpha(control, alpha)
		return null
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_property(control, "modulate:a", alpha, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return tween

static func fade_out(control: Control, delay: float = 0.0, duration: float = 0.13) -> Tween:
	if not is_instance_valid(control) or not control.visible:
		return null
	_stop_control_tween(control)
	var tween := _create_control_tween(control)
	if tween == null:
		return null
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_property(control, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	return tween

static func hide_now(control: Control) -> void:
	if not is_instance_valid(control):
		return
	_stop_control_tween(control)
	control.scale = Vector2.ONE
	_set_alpha(control, _rest_alpha(control))
	control.visible = false

static func _set_button_hover(button: BaseButton, hovered: bool) -> void:
	if not is_instance_valid(button):
		return
	button.set_meta(HOVER_META, hovered)
	_refresh_button_feedback(button, Tween.TRANS_QUAD)

static func _set_button_focus(button: BaseButton, focused: bool) -> void:
	if not is_instance_valid(button):
		return
	button.set_meta(FOCUS_META, focused)
	_refresh_button_feedback(button, Tween.TRANS_QUAD)

static func _set_button_pressed(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.disabled or not button.is_inside_tree():
		return
	_center_pivot(button)
	_animate_button_feedback(button, PRESS_SCALE, _tint_button(button, PRESS_TINT),
		0.055, Tween.TRANS_QUAD, Tween.EASE_OUT)

static func _refresh_button_feedback(button: BaseButton, trans: Tween.TransitionType) -> void:
	if not is_instance_valid(button) or not button.is_inside_tree():
		return
	_center_pivot(button)
	if button.disabled:
		_animate_button_feedback(button, 1.0, _tint_button(button, Color.WHITE),
			0.12, Tween.TRANS_QUAD, Tween.EASE_OUT)
		return
	var hovered: bool = _meta_bool(button, HOVER_META)
	var focused: bool = _meta_bool(button, FOCUS_META)
	var target: float = HOVER_SCALE if hovered else (FOCUS_SCALE if focused else 1.0)
	var tint: Color = HOVER_TINT if hovered else (FOCUS_TINT if focused else Color.WHITE)
	var ease_type: Tween.EaseType = Tween.EASE_OUT if target > 1.0 else Tween.EASE_IN_OUT
	_animate_button_feedback(button, target, _tint_button(button, tint), 0.13, trans, ease_type)

static func _tint_button(button: BaseButton, factor: Color) -> Color:
	var rest: Color = button.get_meta(REST_TINT_META) if button.has_meta(REST_TINT_META) else Color.WHITE
	return Color(rest.r * factor.r, rest.g * factor.g, rest.b * factor.b, rest.a)

static func _animate_button_feedback(button: BaseButton, target: float, tint: Color, duration: float,
		trans: Tween.TransitionType, ease_type: Tween.EaseType) -> void:
	_stop_control_tween(button)
	var tween := _create_control_tween(button)
	if tween == null:
		button.scale = Vector2.ONE * target
		button.self_modulate = tint
		return
	tween.set_parallel(true)
	tween.tween_property(button, "scale", Vector2.ONE * target, duration).set_trans(trans).set_ease(ease_type)
	tween.tween_property(button, "self_modulate", tint, duration).set_trans(trans).set_ease(ease_type)

static func _center_pivot(control: Control) -> void:
	control.pivot_offset = control.size * 0.5

static func _rest_alpha(control: Control) -> float:
	if not control.has_meta(REST_ALPHA_META):
		control.set_meta(REST_ALPHA_META, control.modulate.a)
	return float(control.get_meta(REST_ALPHA_META))

static func _set_alpha(control: Control, alpha: float) -> void:
	var tone := control.modulate
	tone.a = alpha
	control.modulate = tone

static func _stop_control_tween(control: Control) -> void:
	var active: Variant = control.get_meta(TWEEN_META) if control.has_meta(TWEEN_META) else null
	if active is Tween and active.is_valid():
		active.kill()
	control.remove_meta(TWEEN_META)
	control.remove_meta(CLOSING_META)

static func _invoke_hidden(on_hidden: Callable) -> void:
	if on_hidden.is_valid():
		on_hidden.call()

static func _create_control_tween(control: Control) -> Tween:
	if not control.is_inside_tree():
		return null
	var tween := control.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	control.set_meta(TWEEN_META, tween)
	return tween

static func _meta_bool(object: Object, key: String) -> bool:
	return object.has_meta(key) and bool(object.get_meta(key))

static func _meta_int(object: Object, key: String) -> int:
	return int(object.get_meta(key)) if object.has_meta(key) else 0
