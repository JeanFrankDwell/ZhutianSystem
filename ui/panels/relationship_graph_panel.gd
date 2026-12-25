class_name RelationshipGraphPanel
extends WorldPageView
## 人物关系网络面板：人物关系图 + 有方向关系明细 + 标签/恩怨统计。

const AIPresence := preload("res://scripts/world/ai_presence.gd")

var sp: Control
var world_id: String = ""
var character_id: String = ""
var _picker: OptionButton
var _open_profile: Button
var _graph_slot: Control
var _details: VBoxContainer
var _known_people: Array = []
var detail_page: int = 0

func setup(panel_host: Control) -> void:
	super.setup(panel_host)
	sp = panel_host
	_picker = %CenterSelect
	_open_profile = %OpenProfileButton
	_graph_slot = %GraphSlot
	_details = %Details
	_picker.item_selected.connect(_on_center_selected)
	_open_profile.pressed.connect(_open_current_profile)

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	refresh(world_id, character_id)

func refresh(wid: String = "", cid: String = "") -> void:
	if wid != "":
		world_id = wid
	if cid != "":
		character_id = cid
	for ch in _graph_slot.get_children():
		_graph_slot.remove_child(ch)
		ch.queue_free()
	for ch in _details.get_children():
		_details.remove_child(ch)
		ch.queue_free()
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "人物关系网络"
		_known_people.clear()
		_picker.clear()
		_picker.disabled = true
		_open_profile.disabled = true
		_details.add_child(ui_label("没有可查看的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	world_id = world.world_id
	sp._title_label.text = "人物关系网络 · %s" % world.name
	sp._subtitle_label.text = "有方向关系：好感/信任/尊重/敌意/熟悉度与标签；关系图默认展示最紧密的 6 人，完整明细分页显示。"
	var people := world.known_people()
	_known_people = []
	for person in people:
		if person is CharacterInstance:
			_known_people.append(person)
	var focus: CharacterInstance = world.get_character(character_id)
	if not focus in people:
		focus = null
	if focus == null:
		focus = world.focus_host()
	if focus == null and people.size() > 0:
		focus = people[0]
	if focus == null:
		_picker.clear()
		_picker.disabled = true
		_open_profile.disabled = true
		_details.add_child(ui_label("该世界暂无人物。", 14))
		return
	character_id = focus.character_id
	_picker.clear()
	var selected_idx: int = 0
	for i in range(_known_people.size()):
		var c: CharacterInstance = _known_people[i]
		_picker.add_item("%s%s" % [c.name, "【宿主】" if c.system_id != "" else ""], i)
		if c.character_id == focus.character_id:
			selected_idx = i
	_picker.disabled = _picker.item_count == 0
	if _picker.item_count > 0:
		_picker.select(selected_idx)
	_open_profile.disabled = false

	var graph := RelationshipGraphControl.new()
	graph.custom_minimum_size = Vector2(760, 380)
	graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	graph.setup(world, focus.character_id)
	_graph_slot.add_child(graph)
	_details.add_child(ui_label("关系图只画出关系最紧密的 6 位相识者；更多关系可在下方明细中翻页查看。", 11, Color(0.70, 0.78, 0.84)))
	# AI 关系评语：展示与关系最紧密的一位相识者眼中的对方
	var closest: CharacterInstance = null
	var closest_score := -INF
	for tid in focus.relations.keys():
		var other: CharacterInstance = world.get_character(str(tid))
		if other == null or not other.alive:
			continue
		var note: Dictionary = AIPresence.get_relationship_note(world, focus.character_id, other.character_id)
		if not bool(note.get("visible", false)):
			continue
		var rec0 = focus.relations[tid]
		var s0: float = (float(rec0.get("familiarity", 0)) + absi(int(rec0.get("affection", 0))) + int(rec0.get("hostility", 0))) if typeof(rec0) == TYPE_DICTIONARY else 0.0
		if s0 > closest_score:
			closest_score = s0
			closest = other
	if closest != null:
		var note2: Dictionary = AIPresence.get_relationship_note(world, focus.character_id, closest.character_id)
		_details.add_child(ui_card([
			ui_label("%s眼中的%s（第 %d 天）：“%s”" % [focus.name, closest.name, maxi(1, int(note2.get("day", 0))), str(note2.get("text", ""))], 12, Color(0.88, 0.92, 0.86), true),
		], 8))

	# 标签统计
	var tag_counts: Dictionary = {}
	var directed_count: int = 0
	for c in people:
		if not (c is CharacterInstance):
			continue
		for tid in c.relations.keys():
			if world.get_character(str(tid)) not in people:
				continue
			var rec = c.relations[tid]
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			directed_count += 1
			var tags = rec.get("relationship_tags", [])
			if typeof(tags) == TYPE_ARRAY:
				for t in tags:
					tag_counts[str(t)] = int(tag_counts.get(str(t), 0)) + 1
	var tag_parts: Array[String] = []
	for t in ["家人", "师徒", "同门", "朋友", "恋人", "竞争者", "仇敌", "恩人"]:
		if int(tag_counts.get(t, 0)) > 0:
			tag_parts.append("%s %d" % [t, int(tag_counts[t])])
	_details.add_child(ui_section("相识之人"))
	_details.add_child(ui_card([
		ui_label("交往记录 %d 条 ｜ 标签分布：%s" % [directed_count, " ｜ ".join(tag_parts) if not tag_parts.is_empty() else "暂无"], 12, Color(0.84, 0.90, 0.88)),
	], 8))

	# 明细：focus 对他人（有方向）与他人对 focus（反向）
	_details.add_child(ui_section("%s 的关系明细" % focus.name))
	var rows: Array[Node] = []
	var rel_ids: Array = focus.relations.keys()
	rel_ids.sort_custom(func(a, b):
		var ra: Dictionary = focus.relations[a]
		var rb: Dictionary = focus.relations[b]
		var sa: int = int(ra.get("familiarity", 0)) + absi(int(ra.get("affection", 0))) + int(ra.get("hostility", 0))
		var sb: int = int(rb.get("familiarity", 0)) + absi(int(rb.get("affection", 0))) + int(rb.get("hostility", 0))
		if sa == sb:
			return str(a) < str(b)
		return sa > sb
	)
	var valid_ids: Array = []
	for tid_raw in rel_ids:
		var tid_check: String = str(tid_raw)
		if world.get_character(tid_check) in people and typeof(focus.relations[tid_check]) == TYPE_DICTIONARY:
			valid_ids.append(tid_check)
	var page_size: int = 8
	var total_pages: int = maxi(1, int(ceil(float(valid_ids.size()) / float(page_size))))
	detail_page = clampi(detail_page, 0, total_pages - 1)
	var start_idx: int = detail_page * page_size
	var end_idx: int = mini(valid_ids.size(), start_idx + page_size)
	for idx in range(start_idx, end_idx):
		var tid: String = str(valid_ids[idx])
		var rec: Dictionary = focus.relations[tid]
		var other: CharacterInstance = world.get_character(tid)
		if other == null:
			continue
		var tags = rec.get("relationship_tags", [])
		var label: String = RelationshipManager.relative_label(rec)
		var tags_text: String = "、".join(tags) if typeof(tags) == TYPE_ARRAY and tags.size() > 0 else "无"
		var line := "%s（%s）：好感 %d ｜ 信任 %d ｜ 尊重 %d ｜ 敌意 %d ｜ 熟悉 %d ｜ 标签 %s ｜ 当前定位 %s" % [
			other.name, "存活" if other.alive else "已故",
			int(rec.get("affection", 0)), int(rec.get("trust", 0)), int(rec.get("respect", 0)),
			int(rec.get("hostility", 0)), int(rec.get("familiarity", 0)), tags_text, label,
		]
		var reverse: Dictionary = RelationshipManager.get_record(world, tid, focus.character_id)
		if not reverse.is_empty():
			line += " ｜ 对方→我：好感 %d 敌意 %d" % [int(reverse.get("affection", 0)), int(reverse.get("hostility", 0))]
		rows.append(ui_label(line, 12))
	if rows.is_empty():
		_details.add_child(ui_label("暂无关系记录（可通过互动、事件与决策建立关系）。", 12, Color(0.78, 0.82, 0.86)))
	else:
		for r in rows:
			_details.add_child(r)
		if total_pages > 1:
			var pager := HBoxContainer.new()
			pager.add_theme_constant_override("separation", 8)
			var prev_btn: Button = ui_button("上一页", func() -> void:
				detail_page = maxi(0, detail_page - 1)
				refresh(world.world_id, focus.character_id)
			, 84, 28)
			prev_btn.disabled = detail_page <= 0
			pager.add_child(prev_btn)
			pager.add_child(ui_label("关系明细 %d / %d 页（共 %d 条）" % [detail_page + 1, total_pages, valid_ids.size()], 12, Color(0.78, 0.84, 0.90)))
			var next_btn: Button = ui_button("下一页", func() -> void:
				detail_page = mini(total_pages - 1, detail_page + 1)
				refresh(world.world_id, focus.character_id)
			, 84, 28)
			next_btn.disabled = detail_page >= total_pages - 1
			pager.add_child(next_btn)
			_details.add_child(pager)

func _on_center_selected(index: int) -> void:
	if index < 0 or index >= _known_people.size():
		return
	var person: CharacterInstance = _known_people[index]
	sp._selected_character_id = person.character_id
	detail_page = 0
	refresh(world_id, person.character_id)

func _open_current_profile() -> void:
	if world_id != "" and character_id != "":
		sp.open_character_profile(world_id, character_id)
