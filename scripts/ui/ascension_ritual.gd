extends Control
## 飞升接引仪式层（MVP 0.8）：固定场景展示飞升者档案，只读演出，不改数据。

signal finished

const ASCEND_SFX_DELAY := 0.35

var _playing: bool = false
var _ascended_id: String = ""
var _time: float = 0.0
var _ascend_played: bool = false

@onready var _dim: ColorRect = %Dim
@onready var _panel: PanelContainer = %Panel
@onready var _portrait: PortraitView = %Portrait
@onready var _title_label: Label = %TitleLabel
@onready var _rank_label: Label = %RankLabel
@onready var _body_label: Label = %BodyLabel
@onready var _close_button: Button = %CloseButton

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_panel.add_theme_stylebox_override("panel", PixelTheme.card_box(16.0, true))
	_close_button.pressed.connect(close)
	UIMotion.bind_button(_close_button)

func _process(delta: float) -> void:
	if _playing:
		_time += delta
		if not _ascend_played and _time >= ASCEND_SFX_DELAY:
			_ascend_played = true
			AudioManager.play_sfx("ascend")
		queue_redraw()

func _draw() -> void:
	if not _playing:
		return
	var viewport: Vector2 = size
	var center: Vector2 = viewport * 0.5
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
	for index in range(14):
		var phase: float = fmod(_time * 0.35 + float(index) / 14.0, 1.0)
		var x: float = center.x + sin(float(index) * 2.1) * 220.0
		var y: float = lerp(viewport.y + 20.0, -20.0, phase)
		draw_rect(Rect2(x - 2.0, y - 6.0, 4.0, 12.0), Color(1.0, 0.86, 0.46, 0.35 + 0.35 * pulse))
	for index in range(3):
		var width: float = 26.0 - float(index) * 6.0
		draw_rect(
			Rect2(center.x - width * 0.5, 0.0, width, viewport.y),
			Color(1.0, 0.88, 0.55, 0.035 + 0.02 * pulse)
		)

func play(asc: AscendedCharacter) -> void:
	if asc == null:
		return
	_ascended_id = asc.ascended_id
	_time = 0.0
	_ascend_played = false
	_playing = true
	visible = true
	AudioManager.push_bgm("ascension", &"ascension")
	AudioManager.play_sfx("cast")
	_portrait.apply_spec(asc.portrait_spec)
	var rank_hex: String = "#ffd76a"
	var rank_title: String = asc.ascension_title
	var rank_symbol: String = asc.ascension_rank
	var manager: Node = get_node_or_null("../AscensionManager")
	if manager == null:
		manager = get_node_or_null("../../AscensionManager")
	if manager != null and typeof(manager.get("config")) == TYPE_DICTIONARY:
		var ranks = manager.get("config").get("ranks", {})
		if typeof(ranks) == TYPE_DICTIONARY and typeof(ranks.get(asc.ascension_rank, null)) == TYPE_DICTIONARY:
			var rank_config: Dictionary = ranks[asc.ascension_rank]
			rank_hex = str(rank_config.get("color", rank_hex))
			rank_title = str(rank_config.get("title", rank_title))
			rank_symbol = str(rank_config.get("symbol", rank_symbol))
	var color: Color = Color(rank_hex) if Color.html_is_valid(rank_hex) else PixelTheme.GOLD
	_rank_label.text = "◆ %s ｜ %s" % [rank_symbol, rank_title]
	_rank_label.add_theme_color_override("font_color", color)
	var lines: Array[String] = []
	lines.append("%s ｜ 来自 %s（%s）" % [asc.name, asc.origin_world_name, asc.original_realm_name])
	var system_manager: Node = get_node_or_null("../../SystemManager")
	if system_manager == null:
		system_manager = get_node_or_null("../SystemManager")
	lines.append("原系统：%s ｜ 流派：%s ｜ 评级系数 ×%.2f" % [
		_system_display_name(asc, system_manager), _school_display_name(asc.combat_school), asc.rank_coefficient,
	])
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
	if not visible or not _playing:
		return
	_playing = false
	if DisplayServer.get_name() == "headless":
		UIMotion.hide_now(_panel)
		UIMotion.hide_now(_dim)
		visible = false
		AudioManager.pop_bgm(&"ascension")
		finished.emit()
		return
	UIMotion.fade_out(_dim, 0.0, 0.13)
	UIMotion.dismiss(_panel, _finish_close, 0.0, 0.94, 0.13)

func _finish_close() -> void:
	UIMotion.hide_now(_dim)
	visible = false
	AudioManager.pop_bgm(&"ascension")
	finished.emit()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()

func is_playing() -> bool:
	return _playing and visible

func get_playing_ascended_id() -> String:
	return _ascended_id

func _school_display_name(school: String) -> String:
	return str({"sword": "剑修", "body": "体修", "mage": "法修", "poison": "毒修"}.get(school, "未定流派"))

func _system_display_name(asc: AscendedCharacter, system_manager: Node) -> String:
	if asc.system_type_id == "":
		return "已解绑系统" if asc.original_system_id != "" else "无系统"
	if system_manager != null and system_manager.has_method("get_system_name"):
		var display_name: String = str(system_manager.get_system_name(asc.system_type_id))
		if display_name != "" and display_name != asc.system_type_id:
			return display_name
	return "未知系统"
