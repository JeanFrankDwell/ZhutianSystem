class_name AISettingsPanel
extends VBoxContainer
## 连接测试只更新下拉列表；保存成功后才切换游戏运行中的模型。
const DEFAULT_URL := "http://127.0.0.1:8788/v1"
const PROVIDERS := ["openai_direct", "openai_compatible", "ollama", "mock", "rule"]
const MUTED := Color(0.71, 0.81, 0.90)
const ERROR := Color(1.0, 0.63, 0.51)
var sp: Control
var ai: Node
var _enable_check := CheckBox.new()
var _provider_select := OptionButton.new()
var _base_url_edit := LineEdit.new()
var _api_key_edit := LineEdit.new()
var _model_select := OptionButton.new()
var _timeout_edit := LineEdit.new()
var _concurrency_edit := LineEdit.new()
var _budget_edit := LineEdit.new()
var _advanced := VBoxContainer.new()
var _state: Label
var _result: Label
var _stats: Label
var _test: Button
var _save: Button
var _forget: Button
var _model_row: HBoxContainer
var _model_ids: Array[String] = []
var _revision := 0
var _verified := false
var _busy := false

func setup(panel_host: Control) -> void:
	sp = panel_host
	ai = sp.get_node_or_null("../../../AIServiceClient")
	add_theme_constant_override("separation", 12)
	visibility_changed.connect(_on_visibility_changed)

func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_revision += 1
		_api_key_edit.text = ""

func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	return row

func _field(title: String, control: Control) -> HBoxContainer:
	var row := _row()
	var caption: Label = sp._make_label(title, 14, PixelTheme.PAPER, false)
	caption.custom_minimum_size.x = 86
	row.add_child(caption)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.custom_minimum_size.y = 38
	row.add_child(control)
	return row

func _provider() -> String:
	return PROVIDERS[_provider_select.selected]

func _url() -> String:
	return _base_url_edit.text.strip_edges().rstrip("/")

func _can_reuse() -> bool:
	var st: Dictionary = ai.get_status()
	return st.has_api_key and _url() == str(st.base_url).rstrip("/") and _provider() == st.provider

func refresh() -> void:
	sp._title_label.text = "AI 设置"
	sp._subtitle_label.text = "连接本机模型，为宿主对话、重要决策和事件叙述提供 AI 回复。连接失败时自动使用游戏规则。"
	if ai == null:
		add_child(sp._make_label("AI 服务未加载。", 14, ERROR))
		return
	var st: Dictionary = ai.get_status()
	var idx := PROVIDERS.find(st.provider)
	if idx < 0 or st.provider == "rule":
		idx = 0
	for title in ["OpenAI 兼容 · 直连", "Python 适配 · OpenAI", "Python 适配 · Ollama", "Python 适配 · Mock", "内置规则"]:
		_provider_select.add_item(title)
	_provider_select.select(idx)
	var header := _row()
	_enable_check.text = "启用 AI 服务"
	_enable_check.button_pressed = st.enabled
	header.add_child(_enable_check)
	_state = sp._make_label("", 13, PixelTheme.JADE, false, true)
	_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_state)
	add_child(header)

	var connection := VBoxContainer.new()
	connection.add_theme_constant_override("separation", 10)
	_base_url_edit.placeholder_text = DEFAULT_URL
	_base_url_edit.text = DEFAULT_URL if st.provider == "rule" else str(st.base_url)
	connection.add_child(_field("接口地址", _base_url_edit))
	_api_key_edit.secret = true
	_api_key_edit.secret_character = "*"
	_api_key_edit.name = "ApiKey"
	_api_key_edit.max_length = 1600
	var key_row := _field("API Key", _api_key_edit)
	_test = sp._make_button("测试连接", _test_connection, 126, 38)
	key_row.add_child(_test)
	connection.add_child(key_row)
	_model_select.fit_to_longest_item = false
	_model_select.clip_text = true
	_model_select.get_popup().max_size = Vector2i(620, 320)
	_model_row = _field("选择模型", _model_select)
	connection.add_child(_model_row)
	_result = sp._make_label("", 13, MUTED, true)
	_result.custom_minimum_size.y = 22
	connection.add_child(_result)
	add_child(sp._make_card([connection], 12))

	var actions := _row()
	_save = sp._make_button("保存并应用", _save_profile, 158, 40)
	_save.add_theme_color_override("font_color", PixelTheme.GOLD)
	actions.add_child(_save)
	actions.add_child(sp._make_label("API 密钥由 Windows 加密保存，下次启动自动恢复。", 13, MUTED, true, true))
	_forget = sp._make_button("清除密钥", _forget_key, 110, 36)
	actions.add_child(_forget)
	add_child(actions)
	var extra := _row()
	var toggle: Button = sp._make_button("高级设置  ＋", Callable(), 130, 32)
	toggle.pressed.connect(func():
		_advanced.visible = not _advanced.visible
		sp._apply_panel_size(false, not _advanced.visible)
		sp._scroll.scroll_vertical = 0
		toggle.text = "收起设置  －" if _advanced.visible else "高级设置  ＋"
	)
	extra.add_child(toggle)
	_stats = sp._make_label("", 12, MUTED, true, true)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	extra.add_child(_stats)
	add_child(extra)
	_advanced.visible = false
	_advanced.add_theme_constant_override("separation", 8)
	_advanced.add_child(_field("Provider", _provider_select))
	var limits := _row()
	for pair in [["超时（秒）", _timeout_edit, 45.0 if st.provider == "rule" else st.timeout_sec], ["并发数", _concurrency_edit, st.max_concurrent_requests], ["会话预算", _budget_edit, st.budget_limit]]:
		var edit: LineEdit = pair[1]
		edit.text = str(pair[2])
		edit.custom_minimum_size.x = 80
		limits.add_child(_field(pair[0], edit))
	_advanced.add_child(limits)
	_advanced.add_child(sp._make_label("直连使用 /v1 地址。旧版 Python 适配服务使用根地址，模型由服务端指定。会话预算为 0 时不限次数。", 12, MUTED))
	add_child(_advanced)
	_base_url_edit.text_changed.connect(_invalidate)
	_api_key_edit.text_changed.connect(_invalidate)
	_api_key_edit.text_submitted.connect(func(_value): _test_connection())
	_model_select.item_selected.connect(func(_index):
		_note("点击「保存并应用」切换到所选模型。", PixelTheme.GOLD)
	)
	_provider_select.item_selected.connect(_change_provider)
	ai.status_changed.connect(_status)
	_status()
	_invalidate()
	if ai.key_load_failed:
		_note("已保存的密钥无法解密，请重新输入并测试连接。", ERROR)
	elif _can_reuse() and _provider() == "openai_direct":
		if st.model != "":
			_set_models([str(st.model)], str(st.model))
			_verified = true
		_note("已恢复上次配置。点击「测试连接」可重新读取模型。", PixelTheme.JADE)
		call_deferred("_load_saved_models", _revision)

func _load_saved_models(revision: int) -> void:
	if revision == _revision and is_visible_in_tree() and not _busy and _enable_check.button_pressed:
		await _test_connection()

func _note(message: String, color: Color = MUTED) -> void:
	_result.text = message
	_result.add_theme_color_override("font_color", color)

func _status() -> void:
	if not is_inside_tree():
		return
	var st: Dictionary = ai.get_status()
	var model := str(st.model) if st.provider == "openai_direct" else str(st.provider)
	_state.text = "当前使用   " + model if st.active else "当前启用：否（规则模式）"
	_state.clip_text = true
	_stats.text = "本次调用 %d    成功 %d    降级 %d" % [st.stats.calls, st.stats.succeeded, st.stats.fallbacks]
	_forget.disabled = not st.has_api_key and not ai.key_load_failed and _api_key_edit.text.is_empty()

func _set_models(ids: Array, selected: String) -> void:
	_model_ids.assign(ids)
	_model_select.clear()
	_model_select.disabled = ids.is_empty()
	if ids.is_empty():
		_model_select.add_item("测试连接后自动读取可用模型")
		return
	for id in ids:
		_model_select.add_item(id)
	_model_select.select(maxi(0, _model_ids.find(selected)))

func _change_provider(_index: int) -> void:
	_api_key_edit.text = ""
	_base_url_edit.text = DEFAULT_URL if _provider() == "openai_direct" else "http://127.0.0.1:8765"
	if _provider() == ai.get_config().provider:
		_base_url_edit.text = str(ai.get_config().base_url)
	_invalidate()

func _invalidate(_value: String = "") -> void:
	_forget.text = "清除密钥"
	_revision += 1
	_verified = false
	_busy = false
	_test.disabled = _provider() == "rule"
	_test.text = "测试连接"
	_model_row.visible = _provider() == "openai_direct"
	_api_key_edit.editable = _provider() in ["openai_direct", "openai_compatible"]
	_api_key_edit.placeholder_text = "已保存，留空沿用当前密钥" if _can_reuse() else "粘贴 API Key"
	if not _api_key_edit.editable:
		_api_key_edit.placeholder_text = "当前模式无需密钥"
	_set_models([], "")
	_status()
	_note("填写地址和密钥后，点击「测试连接」读取模型列表。" if _model_row.visible else "适配模式只检查服务状态，模型由适配服务选择。")

func _test_connection() -> void:
	if _busy or not is_visible_in_tree():
		return
	_forget.text = "清除密钥"
	var url := _url()
	if url == "":
		_note("请填写接口地址。", ERROR)
		return
	var revision := _revision
	_busy = true
	_test.disabled = true
	_test.text = "连接中…"
	_note("正在读取模型列表……" if _model_row.visible else "正在检查适配服务……")
	var result: Dictionary
	if _model_row.visible:
		result = await ai.fetch_models(url, _api_key_edit.text.strip_edges())
	else:
		result = await ai.check_health(url)
	if revision != _revision or not is_inside_tree():
		return
	_busy = false
	_test.disabled = false
	_test.text = "测试连接"
	if not _model_row.visible:
		var ok: bool = result.get("ok", false) and result.get("info", {}).get("provider", "") == _provider()
		_note("已连接适配服务。未验证上游密钥。" if ok else "请检查适配服务地址和 Provider。", PixelTheme.JADE if ok else ERROR)
		return
	if result.has("error"):
		_note(result.error, ERROR)
		return
	var preferred := str(ai.get_config().model) if _model_ids.is_empty() else _model_ids[_model_select.selected]
	_set_models(result.models, preferred)
	_verified = true
	var total := "连接成功，已读取 %d 个模型。" % _model_ids.size()
	if _can_reuse() and _api_key_edit.text == "" and _model_select.text == ai.get_config().model:
		_note(total + "已恢复上次选择。", PixelTheme.JADE)
	elif preferred != "" and not preferred in _model_ids:
		_note(total + "原模型已不可用，请重新选择并保存。", PixelTheme.GOLD)
	else:
		_note(total + "选择模型后点击「保存并应用」。", PixelTheme.JADE)

func _save_profile() -> void:
	_forget.text = "清除密钥"
	var direct := _provider() == "openai_direct"
	var enabled := _enable_check.button_pressed and _provider() != "rule"
	if direct and not _verified and (enabled or _api_key_edit.text != ""):
		_note("请先点击「测试连接」，从返回的列表中选择模型。", ERROR)
		return
	if not _timeout_edit.text.is_valid_float() or not _budget_edit.text.is_valid_int() or not _concurrency_edit.text.is_valid_int():
		_note("请在高级设置中输入有效的超时、并发数和会话预算。", ERROR)
		return
	var cfg := {
		"base_url": _url(), "provider": _provider(), "enabled": enabled,
		"model": _model_ids[_model_select.selected] if direct and _verified else "",
		"timeout_sec": clampf(float(_timeout_edit.text), 1.0, 300.0),
		"max_concurrent_requests": clampi(int(_concurrency_edit.text), 1, 4),
		"budget_limit": maxi(0, int(_budget_edit.text)),
	}
	var err: String = ai.save_profile(cfg, _api_key_edit.text, not _can_reuse() and _api_key_edit.text.is_empty() and not ai.key_load_failed)
	if err != "":
		_note(err, ERROR)
		return
	_revision += 1
	_busy = false
	_test.disabled = _provider() == "rule"
	_test.text = "测试连接"
	_enable_check.button_pressed = enabled
	_api_key_edit.text = ""
	_api_key_edit.placeholder_text = "已保存，留空沿用当前密钥" if ai.has_api_key() else "未使用本机密钥"
	_note("已保存并启用，下次启动自动恢复。" if enabled else "已保存。当前 AI 已关闭，游戏使用内置规则。", PixelTheme.JADE)
	_status()

func _forget_key() -> void:
	if _forget.text != "确认清除":
		_forget.text = "确认清除"
		_note("再次点击确认将清除已保存的密钥并停用 AI。", PixelTheme.GOLD)
		get_tree().create_timer(5.0).timeout.connect(func():
			if _forget.text == "确认清除":
				_forget.text = "清除密钥"
				_note("已取消清除，密钥未变更。")
		)
		return
	_forget.text = "清除密钥"
	var err: String = ai.save_profile({"enabled": false, "model": ""}, "", true)
	if err != "":
		_note(err, ERROR)
		return
	_enable_check.button_pressed = false
	_api_key_edit.text = ""
	_invalidate()
	_note("已清除本机密钥并停用 AI。", PixelTheme.JADE)
