class_name AISettingsPanel
extends VBoxContainer
## AI 设置面板：启用/切换 Provider/服务地址/模型/并发/预算/测试连接/运行状态与降级统计。
## 不显示、不保存任何 API 密钥（密钥仅属于本地 Python 服务环境变量）。

var sp: Control
var last_result_text: String = ""
var _enable_check: CheckBox
var _provider_select: OptionButton
var _base_url_edit: LineEdit
var _model_edit: LineEdit
var _timeout_edit: LineEdit
var _concurrency_edit: LineEdit
var _budget_edit: LineEdit
var _providers: Array[String] = ["rule", "mock", "ollama", "openai_compatible"]

func setup(panel_host: Control) -> void:
	sp = panel_host
	add_theme_constant_override("separation", 8)

func _ai() -> Node:
	return sp.get_node_or_null("../../../AIServiceClient")

func refresh() -> void:
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	var ai := _ai()
	sp._title_label.text = "AI 设置（可选外部推理服务）"
	sp._subtitle_label.text = "默认规则模式，可完全离线游玩；启用后仅重大决策/玩家主动对话/重大事件叙事/周期人生摘要可能异步调用 AI，失败自动规则兜底。"
	if ai == null:
		add_child(sp._make_label("AIServiceClient 未加载。", 14, Color(0.96, 0.60, 0.52)))
		return
	var st: Dictionary = ai.get_status()
	var stats: Dictionary = st.get("stats", {}) if typeof(st.get("stats", {})) == TYPE_DICTIONARY else {}
	# 状态卡片
	var status_lines: Array[String] = [
		"启用：%s ｜ 生效：%s ｜ Provider：%s ｜ 模型：%s" % ["是" if bool(st.get("enabled", false)) else "否", "是（AI 活跃）" if bool(st.get("active", false)) else "否（规则模式）", str(st.get("provider", "rule")), str(st.get("model", "")) if str(st.get("model", "")) != "" else "—"],
		"服务地址：%s ｜ 超时 %.1fs ｜ 并发上限 %d ｜ 队列上限 %d ｜ 重试上限 %d" % [str(st.get("base_url", "")), float(st.get("timeout_sec", 0.0)), int(st.get("max_concurrent_requests", 0)), int(st.get("max_queue_size", 0)), int(st.get("max_retries", 0))],
		"队列 %d ｜ 在途 %d ｜ 预算 %d/%d ｜ 逻辑请求 %d ｜ HTTP 调用 %d" % [int(st.get("queue_size", 0)), int(st.get("inflight", 0)), int(st.get("budget_used", 0)), int(st.get("budget_limit", 0)), int(stats.get("total_requests", 0)), int(stats.get("calls", 0))],
		"成功 %d ｜ 失败 %d ｜ 超时 %d ｜ 坏响应 %d ｜ 重试 %d ｜ 拒绝 %d ｜ 降级 %d ｜ 取消 %d" % [int(stats.get("succeeded", 0)), int(stats.get("failed", 0)), int(stats.get("timeouts", 0)), int(stats.get("bad_responses", 0)), int(stats.get("retries", 0)), int(stats.get("rejected", 0)), int(stats.get("fallbacks", 0)), int(stats.get("canceled", 0))],
		"最近错误：%s ｜ 最近 Provider：%s" % [str(stats.get("last_error", "")) if str(stats.get("last_error", "")) != "" else "无", str(stats.get("last_provider", "")) if str(stats.get("last_provider", "")) != "" else "—"],
	]
	add_child(sp._make_card([sp._make_label("\n".join(status_lines), 12, Color(0.84, 0.90, 0.88))], 8))
	if str(stats.get("last_error", "")) != "" or int(stats.get("fallbacks", 0)) > 0:
		add_child(sp._make_label("降级提示：最近存在 AI 失败/拒绝请求，已自动使用规则结果；核心状态与存档未受影响。", 12, Color(1.0, 0.78, 0.48)))
	if last_result_text != "":
		add_child(sp._make_label("最近操作：%s" % last_result_text, 12, Color(1.0, 0.88, 0.60)))

	# 配置表单
	add_child(sp._make_section("连接与运行配置（不包含 API 密钥）"))
	_enable_check = CheckBox.new()
	_enable_check.text = "启用 AI 服务（关闭时完全使用内置规则）"
	_enable_check.button_pressed = bool(st.get("enabled", false))
	add_child(_enable_check)
	var prov_row := HBoxContainer.new()
	prov_row.add_theme_constant_override("separation", 8)
	prov_row.add_child(sp._make_label("Provider：", 12, Color(0.82, 0.86, 0.90), false))
	_provider_select = OptionButton.new()
	_provider_select.custom_minimum_size = Vector2(180, 30)
	var cur_provider: String = str(st.get("provider", "rule"))
	var sel: int = 0
	for i in range(_providers.size()):
		_provider_select.add_item(_providers[i], i)
		if _providers[i] == cur_provider:
			sel = i
	_provider_select.select(sel)
	prov_row.add_child(_provider_select)
	prov_row.add_child(sp._make_label("服务地址：", 12, Color(0.82, 0.86, 0.90), false))
	_base_url_edit = LineEdit.new()
	_base_url_edit.text = str(st.get("base_url", ""))
	_base_url_edit.custom_minimum_size = Vector2(260, 30)
	prov_row.add_child(_base_url_edit)
	add_child(prov_row)
	var form_row := HBoxContainer.new()
	form_row.add_theme_constant_override("separation", 8)
	form_row.add_child(sp._make_label("模型：", 12, Color(0.82, 0.86, 0.90), false))
	_model_edit = LineEdit.new()
	_model_edit.text = str(st.get("model", ""))
	_model_edit.custom_minimum_size = Vector2(150, 30)
	form_row.add_child(_model_edit)
	form_row.add_child(sp._make_label("超时(秒)：", 12, Color(0.82, 0.86, 0.90), false))
	_timeout_edit = LineEdit.new()
	_timeout_edit.text = str(st.get("timeout_sec", 4.0))
	_timeout_edit.custom_minimum_size = Vector2(60, 30)
	form_row.add_child(_timeout_edit)
	form_row.add_child(sp._make_label("并发：", 12, Color(0.82, 0.86, 0.90), false))
	_concurrency_edit = LineEdit.new()
	_concurrency_edit.text = str(st.get("max_concurrent_requests", 2))
	_concurrency_edit.custom_minimum_size = Vector2(44, 30)
	form_row.add_child(_concurrency_edit)
	form_row.add_child(sp._make_label("会话预算：", 12, Color(0.82, 0.86, 0.90), false))
	_budget_edit = LineEdit.new()
	_budget_edit.text = str(st.get("budget_limit", 60))
	_budget_edit.custom_minimum_size = Vector2(60, 30)
	form_row.add_child(_budget_edit)
	add_child(form_row)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.add_child(sp._make_button("应用设置", func():
		var provider: String = _providers[_provider_select.selected] if _provider_select.selected >= 0 and _provider_select.selected < _providers.size() else "rule"
		var timeout_v: float = float(_timeout_edit.text) if _timeout_edit.text.is_valid_float() else 4.0
		var conc_v: int = clampi(int(_concurrency_edit.text) if _concurrency_edit.text.is_valid_int() else 2, 1, 4)
		var budget_v: int = maxi(0, int(_budget_edit.text) if _budget_edit.text.is_valid_int() else 60)
		ai.apply_settings({
			"enabled": _enable_check.button_pressed, "provider": provider, "base_url": _base_url_edit.text.strip_edges(),
			"model": _model_edit.text.strip_edges(), "timeout_sec": timeout_v, "max_concurrent_requests": conc_v, "budget_limit": budget_v,
		})
		last_result_text = "已应用设置（%s / %s）" % [provider, "启用" if _enable_check.button_pressed else "关闭"]
		refresh()
	, 110, 32))
	btn_row.add_child(sp._make_button("保存本机设置（不含密钥）", func():
		ai.save_local_settings()
		last_result_text = "已保存非敏感设置到 user://ai_settings.json（不保存密钥/存档）"
		refresh()
	, 190, 32))
	btn_row.add_child(sp._make_button("测试连接", func():
		_do_health_check(ai)
	, 100, 32))
	btn_row.add_child(sp._make_button("刷新状态", func(): refresh(), 100, 32))
	btn_row.add_child(sp._make_button("恢复规则默认", func():
		ai.apply_settings({"enabled": false, "provider": "rule"})
		last_result_text = "已恢复规则默认（离线，不发起任何 AI 请求）"
		refresh()
	, 120, 32))
	add_child(btn_row)

	add_child(sp._make_section("使用说明与安全边界"))
	add_child(sp._make_card([
		sp._make_label("• 默认规则模式可完整游玩；Python 服务为可选，启动方式见 ai_service/README.md。", 12),
		sp._make_label("• 仅重大人生决策、玩家主动发起的宿主对话、重大事件叙事、周期人生摘要可能调用 AI；普通 NPC 日常行动与宿主普通修炼/签到/移动不调用。", 12),
		sp._make_label("• 观察型世界默认仅规则；进入世界的干预型世界才可能调用 AI。HTTP 请求异步非阻塞，队列/并发/超时/重试/预算均有上限。", 12),
		sp._make_label("• 返回结果会重新校验人物存活、状态版本、候选合法性与是否重复执行；失败/非法/超时/坏 JSON 自动规则兜底，不修改核心状态。", 12),
		sp._make_label("• API 密钥仅通过本地 Python 服务的环境变量提供，绝不写入 Git、日志、游戏设置或存档；本面板与游戏存档均不保存密钥。", 12, Color(0.84, 0.94, 0.86)),
	], 8))

func _do_health_check(ai: Node) -> void:
	last_result_text = "正在测试连接 %s/health ..." % str(ai.get_config().get("base_url", ""))
	refresh()
	var res: Dictionary = await ai.check_health()
	if bool(res.get("ok", false)):
		last_result_text = "连接成功：%s" % JSON.stringify(res.get("info", {}))
	else:
		last_result_text = "连接失败：%s（已自动保持规则降级，不影响游戏）" % JSON.stringify(res.get("info", {}))
	refresh()
