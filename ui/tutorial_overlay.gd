class_name TutorialOverlay
extends Control
## 新手教程 / 建筑图鉴浮层：逐页介绍开局流程与每座建筑的用途、成本与效果。
## 纯展示层，不修改任何游戏状态；由 MainUI 创建并持有，可从设置面板或建造列表的「?」打开。

signal closed

const BUILDING_ORDER: Array[String] = [
	"main_temple", "faith_furnace", "observatory", "projection_gate", "system_lab",
	"ascension_platform", "celestial_treasury", "training_arena", "divine_barrier",
]

# 每座建筑的一句话“怎么用/什么时候建”提示
const BUILDING_TIPS := {
	"main_temple": "开局自带。主神殿等级就是神域等级，决定其他建筑的等级上限；升到 Lv.2 需要先完成首次宿主信仰回流。",
	"faith_furnace": "开局没有熔炉！先攒够 30 信仰把它建起来，这是神域稳定的信仰来源。之后优先升级它来提高每时辰 产出。",
	"observatory": "开局自带 Lv.1。决定可发现的世界星级：Lv.1 只能发现 1 星世界，升级后能探索更高星级。",
	"projection_gate": "开局自带 Lv.1。与世界正式连接、投放系统都靠它；Lv.1 同时只能连接 1 个世界，升级可增加名额。",
	"system_lab": "开局自带 Lv.1。研发新系统（签到/寻宝/任务/战斗辅助）与锻造词条的场所，等级越高可用词条槽位越多。",
	"ascension_platform": "完成首次飞升后解锁：接引圆满宿主并建立不限名额的飞升者档案库，保存评级、记忆、关系、装备与飞升纪事。",
	"celestial_treasury": "存放与装备超品道具的宝库。解锁飞升台后即可建造。",
	"training_arena": "给飞升者编队（前卫/中卫/后卫）与选择阵型，还能观看模拟战。",
	"divine_barrier": "天外之魔入侵时首当其冲的防线。升级可提升每段结界的耐久。",
}

const FLOW_PAGES := [
	{
		"title": "欢迎来到神域",
		"text": "你是诸天系统的供应商：在神域建造建筑、产出信仰，把系统投放给诸天世界的宿主，观察他们的一生，并在他们圆满时接引飞升。\n\n开局你拥有主神殿，以及诸天赠送的基础建筑：诸天观测台、诸天投射门、系统研究院（均为 Lv.1），外加 30 点初始信仰、1 个初始世界和 1 个基础签到系统。\n\n注意：开局没有信仰熔炉，需要你自己建造——这是神域稳定的信仰来源。",
	},
	{
		"title": "第一步：建造信仰熔炉",
		"text": "左侧「建造」列表里每座建筑都标明了成本与效果。\n\n开局没有信仰熔炉——请点击左侧的「信仰熔炉」再建造（需要 30 信仰，正好是开局赠送的信仰）。建好后它会持续产出信仰；点击建筑可以查看详情并升级。\n\n相邻放置特定建筑会触发组合加成（例如主神殿 + 信仰熔炉 = 神火供奉），可以试着摆在一起。",
	},
	{
		"title": "世界与宿主",
		"text": "你已获赠 1 个初始世界。点击地图上已建好的「诸天投射门」可以进入世界观察：\n\n· 世界里的角色各有自己的人生、目标与关系；\n· 投放系统会随机结缘，地图与人物档案随宿主的见闻展开；\n· 宿主完成任务会产生「信仰回流」，可升级主神殿，并在神器收藏领取三生司命盘，解锁三选一。",
	},
	{
		"title": "时间与节奏",
		"text": "主世界每 4 秒推进 一个时辰（可切换 1× / 2× / 4× 或暂停）。每个时辰 都会结算信仰产出、推进系统研发与世界时间。\n\n建议：前期用 4× 速积累信仰，需要做决定时暂停。\n\n记得随时在底部「存档 / 读档」保存进度。",
	},
	{
		"title": "建筑图鉴",
		"text": "接下来依次介绍神域的全部 9 座建筑：用途、造价与建造时机。\n\n也可以用左上角下拉菜单直接跳到想看的建筑。\n\n之后随时可以在「设置 → 新手教程 / 建筑图鉴」重新打开本教程，或点击建造列表旁的「?」查看单座建筑。",
	},
]

var _page_index: int = 0
var _pages: Array[Dictionary] = []
var _page_jump: OptionButton = null
var _title_label: Label = null
var _body_label: RichTextLabel = null
var _progress_label: Label = null
var _prev_btn: Button = null
var _next_btn: Button = null
var _close_btn: Button = null
var _built: bool = false
var _dim: ColorRect = null
var _panel: PanelContainer = null

func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_pages()
	_build_ui()

func _build_pages() -> void:
	_pages.clear()
	for p in FLOW_PAGES:
		_pages.append({"title": str(p["title"]), "text": str(p["text"])})
	var bm: Node = get_node_or_null("../../../BuildingManager")
	if bm == null:
		bm = get_node_or_null("../../BuildingManager")
	for bid in BUILDING_ORDER:
		var def = bm.get_definition(bid) if bm != null else null
		if def == null:
			continue
		var lines: Array[String] = []
		lines.append(str(def.description))
		lines.append("")
		lines.append("建造消耗：%d 信仰 ｜ 占地 %d×%d ｜ 最高 Lv.%d" % [int(def.base_cost), int(def.size.x), int(def.size.y), int(def.max_level)])
		var effect_text: String = bm.get_preview_effect_text(bid)
		if effect_text != "" and effect_text != "—":
			lines.append("Lv.1 效果：%s" % effect_text)
		lines.append("")
		lines.append("提示：%s" % str(BUILDING_TIPS.get(bid, "")))
		_pages.append({"title": "建筑图鉴 · %s" % str(def.display_name), "text": "\n".join(lines), "building_id": bid})

func _build_ui() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.01, 0.015, 0.03, 0.78)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(680, 430)
	_panel.add_theme_stylebox_override("panel", PixelTheme.panel_box())
	center.add_child(_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	_panel.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title_label)
	_page_jump = OptionButton.new()
	_page_jump.custom_minimum_size = Vector2(190, 30)
	_page_jump.focus_mode = Control.FOCUS_NONE
	_page_jump.add_theme_font_size_override("font_size", 12)
	_page_jump.item_selected.connect(_on_jump_selected)
	head.add_child(_page_jump)
	_body_label = RichTextLabel.new()
	_body_label.bbcode_enabled = true
	_body_label.fit_content = false
	_body_label.scroll_active = true
	_body_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_label.add_theme_font_size_override("normal_font_size", 16)
	_body_label.add_theme_color_override("default_color", Color(0.90, 0.92, 0.96))
	col.add_child(_body_label)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	col.add_child(foot)
	_progress_label = Label.new()
	_progress_label.add_theme_font_size_override("font_size", 13)
	_progress_label.add_theme_color_override("font_color", Color(0.66, 0.76, 0.86))
	_progress_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_progress_label)
	_prev_btn = Button.new()
	_prev_btn.text = "上一步"
	_prev_btn.custom_minimum_size = Vector2(92, 34)
	_prev_btn.pressed.connect(_on_prev_pressed)
	foot.add_child(_prev_btn)
	_next_btn = Button.new()
	_next_btn.text = "下一步"
	_next_btn.custom_minimum_size = Vector2(92, 34)
	_next_btn.pressed.connect(_on_next_pressed)
	foot.add_child(_next_btn)
	_close_btn = Button.new()
	_close_btn.text = "跳过教程"
	_close_btn.custom_minimum_size = Vector2(104, 34)
	_close_btn.pressed.connect(close_tutorial)
	foot.add_child(_close_btn)
	for i in range(_pages.size()):
		_page_jump.add_item(str(_pages[i].get("title", "")))
	_built = true
	UIMotion.bind_buttons(self)
	_show_page(0)

## 打开教程；start_index 省略时从头开始，传入 building_id 时跳到对应建筑页。
func open_tutorial(start_index: int = 0, building_id: String = "") -> void:
	if not _built:
		return
	if building_id != "":
		for i in range(_pages.size()):
			if str(_pages[i].get("building_id", "")) == building_id:
				start_index = i
				break
	visible = true
	_show_page(start_index)
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(_dim, 0.0, 0.14)
		UIMotion.pop_in(_panel, 0.0, 0.96, 0.18)

func close_tutorial() -> void:
	UIMotion.hide_now(_panel)
	UIMotion.hide_now(_dim)
	visible = false
	closed.emit()

func is_open() -> bool:
	return visible

func get_page_count() -> int:
	return _pages.size()

func get_current_page_title() -> String:
	if _page_index >= 0 and _page_index < _pages.size():
		return str(_pages[_page_index].get("title", ""))
	return ""

func _show_page(index: int) -> void:
	if _pages.is_empty():
		return
	_page_index = clampi(index, 0, _pages.size() - 1)
	var page: Dictionary = _pages[_page_index]
	_title_label.text = str(page.get("title", ""))
	_body_label.text = str(page.get("text", ""))
	_progress_label.text = "第 %d / %d 页" % [_page_index + 1, _pages.size()]
	_prev_btn.disabled = _page_index <= 0
	_next_btn.text = "完成" if _page_index >= _pages.size() - 1 else "下一步"
	_close_btn.text = "完成" if _page_index >= _pages.size() - 1 else "跳过教程"
	if _page_jump != null:
		_page_jump.select(_page_index)
	if _built and is_inside_tree():
		UIMotion.fade_in(_body_label, 0.0, 0.08)

func _on_prev_pressed() -> void:
	_show_page(_page_index - 1)

func _on_next_pressed() -> void:
	if _page_index >= _pages.size() - 1:
		close_tutorial()
	else:
		_show_page(_page_index + 1)

func _on_jump_selected(index: int) -> void:
	_show_page(index)
