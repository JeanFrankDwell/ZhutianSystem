class_name TitleScreen
extends Control
## 启动页：读取存档或开始新游戏，不承载任何运行态。

const MAIN_SCENE := "res://scenes/main.tscn"
const DEFAULT_SAVE_PATH := "user://savegame.json"

@export var save_path: String = DEFAULT_SAVE_PATH

@onready var backdrop: ColorRect = $Backdrop
@onready var vignette: ColorRect = $Vignette
@onready var title_layout: Control = $TitleLayout
@onready var continue_button: Button = $TitleLayout/Center/TitleCard/Margin/Column/ContinueButton
@onready var new_game_button: Button = $TitleLayout/Center/TitleCard/Margin/Column/NewGameButton
@onready var save_state_label: Label = $TitleLayout/Center/TitleCard/Margin/Column/SaveStateLabel
@onready var version_label: Label = $VersionLabel
@onready var new_game_confirm: ConfirmationDialog = $NewGameConfirm
var _launching: bool = false

func _ready() -> void:
	theme = PixelTheme.build()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	AudioManager.set_base_bgm("title")
	UIMotion.bind_buttons(self)
	UIMotion.set_click_sfx(continue_button, "")
	UIMotion.set_click_sfx(new_game_button, "")
	UIMotion.set_click_sfx(new_game_confirm.get_ok_button(), "")
	UIMotion.set_click_sfx(new_game_confirm.get_cancel_button(), "")
	continue_button.pressed.connect(request_continue_game)
	new_game_button.pressed.connect(request_new_game)
	new_game_confirm.confirmed.connect(_launch_new_game)
	new_game_confirm.canceled.connect(func() -> void: AudioManager.play_sfx("ui_back"))
	version_label.text = "版本 %s" % str(ProjectSettings.get_setting("application/config/version", "0.9.0"))
	refresh_save_state()
	new_game_button.grab_focus()
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(backdrop, 0.0, 0.32)
		UIMotion.fade_in(vignette, 0.04, 0.32)
		UIMotion.pop_in(title_layout, 0.08, 0.985, 0.28)
		UIMotion.fade_in(version_label, 0.18, 0.2)

func has_save() -> bool:
	return FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path + ".bak")

func refresh_save_state() -> void:
	if continue_button == null:
		return
	var available: bool = has_save()
	continue_button.disabled = not available
	save_state_label.text = "已在神域留下记录" if available else "尚未发现存档 · 从神域初醒开始"
	save_state_label.add_theme_color_override("font_color", PixelTheme.JADE if available else Color(0.62, 0.70, 0.74))

func request_continue_game() -> void:
	if not has_save():
		refresh_save_state()
		return
	_launch_main("continue")

func request_new_game() -> void:
	if has_save():
		AudioManager.play_sfx("ui_open")
		new_game_confirm.popup_centered()
		return
	_launch_new_game()

func _launch_new_game() -> void:
	_launch_main("new")

func _launch_main(action: String) -> void:
	if _launching:
		return
	_launching = true
	AudioManager.play_sfx("ui_confirm")
	get_tree().set_meta("launch_action", action)
	if DisplayServer.get_name() != "headless":
		continue_button.disabled = true
		new_game_button.disabled = true
		UIMotion.fade_out(backdrop, 0.0, 0.2)
		UIMotion.fade_out(vignette, 0.0, 0.2)
		UIMotion.fade_out(version_label, 0.0, 0.14)
		UIMotion.dismiss(title_layout, _change_scene, 0.0, 0.985, 0.2)
		return
	_change_scene()

func _change_scene() -> void:
	var error: int = get_tree().change_scene_to_file(MAIN_SCENE)
	if error != OK:
		push_error("[TitleScreen] 无法载入主场景：%s" % error_string(error))
		_launching = false
		new_game_button.disabled = false
		refresh_save_state()
		UIMotion.fade_in(backdrop, 0.0, 0.16)
		UIMotion.fade_in(vignette, 0.0, 0.16)
		UIMotion.fade_in(version_label, 0.0, 0.16)
		UIMotion.pop_in(title_layout, 0.0, 0.985, 0.18)
