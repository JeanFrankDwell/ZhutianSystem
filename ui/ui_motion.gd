class_name UIMotion
extends RefCounted
## 通用界面动效入口。保持轻量、可中断，避免各面板重复维护 Tween。

const HOVER_SCALE := 1.025
const FOCUS_SCALE := 1.018
const PRESS_SCALE := 0.955

const BOUND_META := "ui_motion_bound"
const HOVER_META := "ui_motion_hover"
const FOCUS_META := "ui_motion_focus"
const TWEEN_META := "ui_motion_tween"
const REST_ALPHA_META := "ui_motion_rest_alpha"
const TOKEN_META := "ui_motion_token"

static func bind_button(button: BaseButton) -> void:
	if not is_instance_valid(button) or _meta_bool(button, BOUND_META):
		return
	button.set_meta(BOUND_META, true)
	_center_pivot(button)
	button.mouse_entered.connect(func() -> void: _set_button_hover(button, true))
	button.mouse_exited.connect(func() -> void: _set_button_hover(button, false))
	button.focus_entered.connect(func() -> void: _set_button_focus(button, true))
	button.focus_exited.connect(func() -> void: _set_button_focus(button, false))
	button.button_down.connect(func() -> void: _set_button_pressed(button))
	button.button_up.connect(func() -> void: _refresh_button_scale(button, Tween.TRANS_BACK))

static func bind_buttons(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if root is BaseButton:
		bind_button(root)
	for child in root.find_children("*", "BaseButton", true, false):
		if child is BaseButton:
			bind_button(child)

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
	if not is_instance_valid(control) or not control.visible:
		return null
	_stop_control_tween(control)
	_center_pivot(control)
	var token: int = _meta_int(control, TOKEN_META) + 1
	control.set_meta(TOKEN_META, token)
	var alpha: float = _rest_alpha(control)
	var tween := _create_control_tween(control)
	if tween == null:
		control.visible = false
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
	)
	return tween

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
	_refresh_button_scale(button, Tween.TRANS_QUAD)

static func _set_button_focus(button: BaseButton, focused: bool) -> void:
	if not is_instance_valid(button):
		return
	button.set_meta(FOCUS_META, focused)
	_refresh_button_scale(button, Tween.TRANS_QUAD)

static func _set_button_pressed(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.disabled or not button.is_inside_tree():
		return
	_center_pivot(button)
	_animate_button_scale(button, PRESS_SCALE, 0.055, Tween.TRANS_QUAD, Tween.EASE_OUT)

static func _refresh_button_scale(button: BaseButton, trans: Tween.TransitionType) -> void:
	if not is_instance_valid(button) or not button.is_inside_tree():
		return
	_center_pivot(button)
	if button.disabled:
		_animate_button_scale(button, 1.0, 0.12, Tween.TRANS_QUAD, Tween.EASE_OUT)
		return
	var hovered: bool = _meta_bool(button, HOVER_META)
	var focused: bool = _meta_bool(button, FOCUS_META)
	var target: float = HOVER_SCALE if hovered else (FOCUS_SCALE if focused else 1.0)
	var ease_type: Tween.EaseType = Tween.EASE_OUT if target > 1.0 else Tween.EASE_IN_OUT
	_animate_button_scale(button, target, 0.13, trans, ease_type)

static func _animate_button_scale(button: BaseButton, target: float, duration: float,
		trans: Tween.TransitionType, ease_type: Tween.EaseType) -> void:
	_stop_control_tween(button)
	var tween := _create_control_tween(button)
	if tween == null:
		button.scale = Vector2.ONE * target
		return
	tween.tween_property(button, "scale", Vector2.ONE * target, duration).set_trans(trans).set_ease(ease_type)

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
