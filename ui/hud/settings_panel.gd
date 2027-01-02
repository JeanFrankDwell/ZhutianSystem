class_name SettingsPanelView
extends PanelContainer
## 设置面板：网格、教程和 AI 设置入口由场景固定，只向主界面发出操作意图。

signal close_requested
signal tutorial_requested
signal ai_settings_requested
signal grid_toggled(enabled: bool)
signal new_game_requested
signal save_requested
signal load_requested
signal music_volume_changed(value: float)
signal sfx_volume_changed(value: float)

@onready var music_slider: HSlider = %MusicSlider
@onready var music_value_label: Label = %MusicValueLabel
@onready var sfx_slider: HSlider = %SfxSlider
@onready var sfx_value_label: Label = %SfxValueLabel
@onready var settings_close_button: Button = %SettingsCloseButton
@onready var grid_check: CheckBox = %GridCheck
@onready var tutorial_button: Button = %TutorialButton
@onready var ai_settings_button: Button = %AIButton
@onready var save_button: Button = %SaveButton
@onready var load_button: Button = %LoadButton
@onready var new_game_button: Button = %NewGameButton

var _pending: Dictionary = {}
var _has_pending: bool = false

func _ready() -> void:
	add_theme_stylebox_override("panel", PixelTheme.panel_box())
	resized.connect(_center_pivot)
	_center_pivot()
	settings_close_button.pressed.connect(func() -> void: close_requested.emit())
	tutorial_button.pressed.connect(func() -> void: tutorial_requested.emit())
	ai_settings_button.pressed.connect(func() -> void: ai_settings_requested.emit())
	PixelTheme.set_control_icon(save_button, "save", 20)
	PixelTheme.set_control_icon(load_button, "load", 20)
	save_button.pressed.connect(func() -> void: save_requested.emit())
	load_button.pressed.connect(func() -> void: load_requested.emit())
	new_game_button.pressed.connect(func() -> void: new_game_requested.emit())
	grid_check.toggled.connect(func(enabled: bool) -> void: grid_toggled.emit(enabled))
	music_slider.value_changed.connect(_on_music_slider_changed)
	sfx_slider.value_changed.connect(_on_sfx_slider_changed)
	UIMotion.bind_buttons(self)
	UIMotion.set_click_sfx(settings_close_button, "")
	if _has_pending:
		bind(_pending)
		_pending = {}
		_has_pending = false
	else:
		bind({
			"music_volume": AudioManager.get_music_volume(),
			"sfx_volume": AudioManager.get_sfx_volume(),
		})

func _center_pivot() -> void:
	pivot_offset = size * 0.5

func bind(data: Dictionary) -> void:
	if not is_node_ready():
		_pending = data.duplicate(true)
		_has_pending = true
		return
	if data.has("show_grid"):
		grid_check.set_pressed_no_signal(bool(data["show_grid"]))
	if data.has("music_volume"):
		var music_percent: float = clampf(float(data["music_volume"]), 0.0, 1.0) * 100.0
		music_slider.set_value_no_signal(music_percent)
		music_value_label.text = "%d%%" % roundi(music_percent)
	if data.has("sfx_volume"):
		var sfx_percent: float = clampf(float(data["sfx_volume"]), 0.0, 1.0) * 100.0
		sfx_slider.set_value_no_signal(sfx_percent)
		sfx_value_label.text = "%d%%" % roundi(sfx_percent)

func get_music_volume() -> float:
	return clampf(music_slider.value / 100.0, 0.0, 1.0)

func get_sfx_volume() -> float:
	return clampf(sfx_slider.value / 100.0, 0.0, 1.0)

func get_music_volume_text() -> String:
	return music_value_label.text

func get_sfx_volume_text() -> String:
	return sfx_value_label.text

func set_music_volume(value: float) -> void:
	music_slider.value = clampf(value, 0.0, 1.0) * 100.0

func set_sfx_volume(value: float) -> void:
	sfx_slider.value = clampf(value, 0.0, 1.0) * 100.0

func _on_music_slider_changed(value: float) -> void:
	_update_volume_label(music_value_label, value)
	music_volume_changed.emit(clampf(value / 100.0, 0.0, 1.0))

func _on_sfx_slider_changed(value: float) -> void:
	_update_volume_label(sfx_value_label, value)
	sfx_volume_changed.emit(clampf(value / 100.0, 0.0, 1.0))

func _update_volume_label(label: Label, value: float) -> void:
	label.text = "%d%%" % roundi(value)
