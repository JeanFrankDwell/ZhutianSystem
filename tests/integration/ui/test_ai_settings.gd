extends "res://tests/helpers/test_case.gd"

var main: Node
var saves: Node
var panels: Control
var ui: Control
var _save_path: String

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	saves = main.get_node("SaveManager")
	_save_path = "user://tdd_ai_settings_%d_%d.json" % [OS.get_process_id(), get_instance_id()]
	saves.save_path = _save_path
	tree.root.add_child(main)
	await tree.process_frame
	main.get_node("AIServiceClient").apply_settings({"enabled": false, "provider": "rule", "api_key": ""})
	saves.new_game(true)
	main.get_node("TickManager").set_paused(true)
	ui = main.get_node("UI/MainUI")
	panels = ui.get_node("WorldPanels")

func after_each() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await tree.process_frame
	for suffix in ["", ".tmp", ".bak"]:
		var path: String = _save_path + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _open() -> AISettingsPanel:
	panels.open_ai_settings()
	await tree.process_frame
	return panels.get_current_page() as AISettingsPanel

func test_scene_owns_the_ai_form_and_sensitive_input_is_masked() -> void:
	var form := await _open()
	assert_eq(form.scene_file_path, "res://ui/panels/ai_settings_panel.tscn")
	var key_edit := form.get_node_or_null("%ApiKey") as LineEdit
	assert_true(key_edit != null, "API 密钥输入框应由场景固定持有")
	if key_edit == null:
		return
	assert_true(key_edit.secret, "密钥输入始终保持遮蔽")
	assert_true(form.get_node_or_null("%EnableCheck") != null)
	assert_true(form.get_node_or_null("%TestButton") != null)
	assert_true(form.get_node_or_null("%SaveButton") != null)
	assert_true(form.get_node_or_null("%AdvancedSettings") != null)

func test_input_caret_and_advanced_state_survive_world_ticks() -> void:
	var form := await _open()
	var provider_select: OptionButton = form.get_node("%ProviderSelect")
	var base_url_edit: LineEdit = form.get_node("%BaseUrlEdit")
	var api_key_edit: LineEdit = form.get_node("%ApiKey")
	var advanced_toggle: Button = form.get_node("%AdvancedToggle")
	var advanced: VBoxContainer = form.get_node("%AdvancedSettings")
	provider_select.select(0)
	provider_select.item_selected.emit(0)
	base_url_edit.text = "http://127.0.0.1:8899/v1"
	api_key_edit.text = "fake-input-marker"
	api_key_edit.caret_column = 4
	api_key_edit.grab_focus()
	advanced_toggle.pressed.emit()
	await tree.process_frame
	assert_true(advanced.visible, "高级设置按钮应只切换本地显示状态")
	var tick_manager: Node = main.get_node("TickManager")
	tick_manager.set_paused(false)
	for i in range(3):
		tick_manager._physics_process(tick_manager.tick_interval / 4.0)
		await tree.process_frame
	assert_eq(panels.get_current_page(), form, "后台推进不应替换正在编辑的表单")
	assert_eq(base_url_edit.text, "http://127.0.0.1:8899/v1")
	assert_eq(api_key_edit.text, "fake-input-marker")
	assert_eq(api_key_edit.caret_column, 4)
	assert_true(api_key_edit.has_focus(), "时辰推进不应夺走输入焦点")
	assert_true(advanced.visible)

func test_closing_page_clears_sensitive_input_without_logging_it() -> void:
	var form := await _open()
	var api_key_edit: LineEdit = form.get_node("%ApiKey")
	var marker := "fake-secret-close-marker"
	api_key_edit.text = marker
	assert_eq(api_key_edit.text, marker)
	panels._on_close_pressed()
	assert_false(form.is_visible_in_tree(), "关闭 AI 页面后表单不可见")
	assert_eq(api_key_edit.text, "", "离开页面必须清空密钥输入")
	assert_false(JSON.stringify({"status": form.ai.get_status(), "config": form.ai.get_config()}).contains(marker), "公开状态不能携带输入中的密钥")
