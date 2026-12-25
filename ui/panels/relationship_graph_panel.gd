class_name RelationshipGraphPanel
extends VBoxContainer
## 人物关系网络面板：人物关系图 + 有方向关系明细 + 标签/恩怨统计。

var sp: Control
var world_id: String = ""
var character_id: String = ""
var detail_page: int = 0

func setup(panel_host: Control) -> void:
	sp = panel_host
	add_theme_constant_override("separation", 8)

func refresh(wid: String = "", cid: String = "") -> void:
	if wid != "":
		world_id = wid
	if cid != "":
		character_id = cid
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "人物关系网络"
		add_child(sp._make_label("没有可查看的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	world_id = world.world_id
	sp._title_label.text = "人物关系网络 · %s" % world.name
	sp._subtitle_label.text = "有方向关系：好感/信任/尊重/敌意/熟悉度与标签；关系图默认展示最紧密的 6 人，完整明细分页显示。"
	var people := world.known_people()
	var focus: CharacterInstance = world.get_character(character_id)
	if not focus in people:
		focus = null
	if focus == null:
		focus = world.focus_host()
	if focus == null and people.size() > 0:
		focus = people[0]
	if focus == null:
		add_child(sp._make_label("该世界暂无人物。", 14))
		return
	character_id = focus.character_id
	var picker_row := HBoxContainer.new()
	picker_row.add_theme_constant_override("separation", 8)
	picker_row.add_child(sp._make_label("中心人物：", 13, Color(0.82, 0.86, 0.90), false))
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(220, 30)
	var selected_idx: int = 0
	for i in range(people.size()):
		var c: CharacterInstance = people[i]
		picker.add_item("%s%s" % [c.name, "【宿主】" if c.system_id != "" else ""], i)
		if c.character_id == focus.character_id:
			selected_idx = i
	if picker.item_count > 0:
		picker.select(selected_idx)
	picker.item_selected.connect(func(i: int):
		if i < people.size():
			refresh(world.world_id, people[i].character_id)
	)
	picker_row.add_child(picker)
	picker_row.add_child(sp._make_button("打开人物档案", func(): sp.open_character_profile(world.world_id, focus.character_id), 120, 30))
	add_child(picker_row)

	var graph := RelationshipGraphControl.new()
	graph.custom_minimum_size = Vector2(760, 380)
	graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	graph.setup(world, focus.character_id)
	add_child(graph)
	add_child(sp._make_label("关系图只画出关系最紧密的 6 位相识者；更多关系可在下方明细中翻页查看。", 11, Color(0.70, 0.78, 0.84)))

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
	add_child(sp._make_section("相识之人"))
	add_child(sp._make_card([
		sp._make_label("交往记录 %d 条 ｜ 标签分布：%s" % [directed_count, " ｜ ".join(tag_parts) if not tag_parts.is_empty() else "暂无"], 12, Color(0.84, 0.90, 0.88)),
	], 8))

	# 明细：focus 对他人（有方向）与他人对 focus（反向）
	add_child(sp._make_section("%s 的关系明细" % focus.name))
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
		rows.append(sp._make_label(line, 12))
	if rows.is_empty():
		add_child(sp._make_label("暂无关系记录（可通过互动、事件与决策建立关系）。", 12, Color(0.78, 0.82, 0.86)))
	else:
		for r in rows:
			add_child(r)
		if total_pages > 1:
			var pager := HBoxContainer.new()
			pager.add_theme_constant_override("separation", 8)
			var prev_btn: Button = sp._make_button("上一页", func():
				detail_page = maxi(0, detail_page - 1)
				refresh(world.world_id, focus.character_id)
			, 84, 28)
			prev_btn.disabled = detail_page <= 0
			pager.add_child(prev_btn)
			pager.add_child(sp._make_label("关系明细 %d / %d 页（共 %d 条）" % [detail_page + 1, total_pages, valid_ids.size()], 12, Color(0.78, 0.84, 0.90), true))
			var next_btn: Button = sp._make_button("下一页", func():
				detail_page = mini(total_pages - 1, detail_page + 1)
				refresh(world.world_id, focus.character_id)
			, 84, 28)
			next_btn.disabled = detail_page >= total_pages - 1
			pager.add_child(next_btn)
			add_child(pager)
