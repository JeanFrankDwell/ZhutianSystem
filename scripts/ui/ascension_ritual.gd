extends Control
## 飞升接引仪式层（MVP 0.8）：播放宿主飞升的像素风接引演出与剧情，只读展示，不改数据。
## 由世界面板在确认飞升后调用 play(ascended)；也可被截图脚本直接驱动。

signal finished

var _playing: bool = false
var _ascended_id: String = ""
var _panel: PanelContainer = null
var _portrait: PortraitView = null
var _title_label: Label = null
var _rank_label: Label = null
var _body_label: Label = null
var _close_button: Button = null
var _time: float = 0.0
var _dim: ColorRect = null

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()

func _build() -> void:
	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = Color(0.02, 0.03, 0.08, 0.78)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(620, 0)
	var sb: StyleBox = PixelTheme.card_box(16.0, true)
	if sb != null:
		_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_panel.add_child(col)
	_title_label = Label.new()
	_title_label.text = "飞 升 接 引"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 24)
	_title_label.add_theme_color_override("font_color", PixelTheme.GOLD)
	col.add_child(_title_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	_portrait = PortraitView.new()
	_portrait.custom_minimum_size = Vector2(130, 152)
	_portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(_portrait)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 6)
	row.add_child(info)
	_rank_label = Label.new()
	_rank_label.add_theme_font_size_override("font_size", 16)
	_rank_label.add_theme_color_override("font_color", PixelTheme.GOLD)
	info.add_child(_rank_label)
	_body_label = Label.new()
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.add_theme_font_size_override("font_size", 13)
	_body_label.add_theme_color_override("font_color", PixelTheme.PAPER)
	_body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_body_label)
	_close_button = Button.new()
	_close_button.text = "迎接飞升者进入神域"
	_close_button.custom_minimum_size = Vector2(220, 38)
	_close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_close_button.pressed.connect(close)
	col.add_child(_close_button)
	UIMotion.bind_button(_close_button)

func _process(delta: float) -> void:
	if _playing:
		_time += delta
		queue_redraw()

func _draw() -> void:
	if not _playing:
		return
	var vp: Vector2 = size
	var center := vp * 0.5
	# 上升的金色光柱与粒子（纯视觉）
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
	for i in range(14):
		var phase: float = fmod(_time * 0.35 + float(i) / 14.0, 1.0)
		var x: float = center.x + sin(float(i) * 2.1) * 220.0
		var y: float = lerp(vp.y + 20.0, -20.0, phase)
		draw_rect(Rect2(x - 2.0, y - 6.0, 4.0, 12.0), Color(1.0, 0.86, 0.46, 0.35 + 0.35 * pulse))
	for i in range(3):
		var w: float = 26.0 - float(i) * 6.0
		draw_rect(Rect2(center.x - w * 0.5, 0.0, w, vp.y), Color(1.0, 0.88, 0.55, 0.035 + 0.02 * pulse))

func play(asc: AscendedCharacter) -> void:
	if asc == null:
		return
	_ascended_id = asc.ascended_id
	_time = 0.0
	_playing = true
	visible = true
	_portrait.apply_spec(asc.portrait_spec)
	var rank_hex: String = "#ffd76a"
	var rank_title: String = asc.ascension_title
	var rank_symbol: String = asc.ascension_rank
	var mgr = get_node_or_null("../AscensionManager")
	if mgr == null:
		mgr = get_node_or_null("../../AscensionManager")
	if mgr != null and typeof(mgr.config) == TYPE_DICTIONARY:
		var ranks = mgr.config.get("ranks", {})
		if typeof(ranks) == TYPE_DICTIONARY and typeof(ranks.get(asc.ascension_rank, null)) == TYPE_DICTIONARY:
			var rc: Dictionary = ranks[asc.ascension_rank]
			rank_hex = str(rc.get("color", rank_hex))
			rank_title = str(rc.get("title", rank_title))
			rank_symbol = str(rc.get("symbol", rank_symbol))
	var col: Color = Color(rank_hex) if Color.html_is_valid(rank_hex) else PixelTheme.GOLD
	_rank_label.text = "◆ %s ｜ %s" % [rank_symbol, rank_title]
	_rank_label.add_theme_color_override("font_color", col)
	var lines: Array[String] = []
	lines.append("%s ｜ 来自 %s（%s）" % [asc.name, asc.origin_world_name, asc.original_realm_name])
	lines.append("原系统：%s ｜ 流派：%s ｜ 评级系数 ×%.2f" % [asc.original_system_id, asc.combat_school, asc.rank_coefficient])
	lines.append("")
	if asc.parting_words != "":
		lines.append("「%s」" % asc.parting_words)
	lines.append("光柱自神域飞升台升起，%s 回望了原世界的山川与故人，随后踏光而上。" % asc.name)
	lines.append("记忆、关系、人生目标、旧伤与护命次数均随其登临；系统已在原世界解绑，新的旅程由主神见证。")
	if asc.gift_instance_id != "":
		var gift = EquipmentManager.get_instance(asc.gift_instance_id)
		if gift != null:
			lines.append("临行前，%s 将「%s」赠予主神。" % [asc.name, str(gift.get("name", ""))])
	_body_label.text = "\n".join(lines)
	queue_redraw()
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(_dim, 0.0, 0.14)
		UIMotion.pop_in(_panel, 0.01, 0.94, 0.18)

func close() -> void:
	if not visible:
		return
	UIMotion.hide_now(_panel)
	UIMotion.hide_now(_dim)
	visible = false
	_playing = false
	finished.emit()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func is_playing() -> bool:
	return _playing and visible

func get_playing_ascended_id() -> String:
	return _ascended_id
