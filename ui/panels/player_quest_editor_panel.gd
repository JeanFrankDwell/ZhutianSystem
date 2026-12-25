class_name PlayerQuestEditorPanel
extends VBoxContainer
## 玩家任务编辑器：六类任务参数编辑、风险/预留/奖励预览、发布（宿主自主接受/拒绝）、取消与预留退款查看。

var sp: Control
var world_id: String = ""
var host_id: String = ""
var last_result_text: String = ""
var _host_info: Label
var _quest_list: VBoxContainer
var _type_select: OptionButton
var _title_edit: LineEdit
var _desc_edit: LineEdit
var _deadline_edit: LineEdit
var _region_select: OptionButton
var _item_select: OptionButton
var _amount_edit: LineEdit
var _count_edit: LineEdit
var _char_select: OptionButton
var _affection_edit: LineEdit
var _param_box: VBoxContainer
var _preview_label: Label
var _type_ids: Array[String] = []

func setup(panel_host: Control) -> void:
	sp = panel_host
	add_theme_constant_override("separation", 8)

func _make_option(items: Array, selected_value: String = "") -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(220, 30)
	var sel: int = 0
	for i in range(items.size()):
		var pair = items[i]
		ob.add_item(str(pair[0]), i)
		ob.set_item_metadata(i, str(pair[1]))
		if str(pair[1]) == selected_value:
			sel = i
	if ob.item_count > 0:
		ob.select(sel)
	return ob

func refresh(wid: String = "", hid: String = "") -> void:
	if wid != "":
		world_id = wid
	if hid != "":
		host_id = hid
	_quest_list = null
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	last_result_text = str(sp._quest_editor_result) if sp.get("_quest_editor_result") != null else ""
	var im = sp.get_node_or_null("../../../InterventionManager")
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "玩家任务编辑器"
		add_child(sp._make_label("没有可用的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	world_id = world.world_id
	sp._title_label.text = "玩家任务编辑器 · %s" % world.name
	sp._subtitle_label.text = "发布任务会预留信仰奖励（不增加信仰收益）；宿主按信任/风险/奖励/性格自主接受或拒绝，拒绝/取消/失败/身故时幂等退回预留。"
	var block: String = im.get_intervention_block_reason(world_id) if im != null else "干预管理器不可用"
	if block != "":
		add_child(sp._make_card([sp._make_label(block, 12, Color(0.98, 0.78, 0.56))], 8))
	var hosts: Array[CharacterInstance] = []
	for c in world.known_people():
		if c is CharacterInstance and c.system_id != "" and not c.is_competitor:
			hosts.append(c)
	var host: CharacterInstance = world.get_character(host_id)
	if host == null or host.system_id == "":
		if hosts.size() > 0:
			host = hosts[0]
	if host == null or host.system_id == "":
		add_child(sp._make_label("该世界尚未绑定宿主，无法发布玩家任务。", 13, Color(0.92, 0.80, 0.62)))
		return
	host_id = host.character_id
	# 宿主选择 + 信仰
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(sp._make_label("目标宿主：", 13, Color(0.82, 0.86, 0.90), false))
	var hp := OptionButton.new()
	hp.custom_minimum_size = Vector2(200, 30)
	var hsel: int = 0
	for i in range(hosts.size()):
		hp.add_item("%s（信任 %d）" % [hosts[i].name, hosts[i].system_trust], i)
		if hosts[i].character_id == host.character_id:
			hsel = i
	if hp.item_count > 0:
		hp.select(hsel)
	hp.item_selected.connect(func(i: int):
		if i < hosts.size():
			refresh(world.world_id, hosts[i].character_id)
	)
	head.add_child(hp)
	_host_info = sp._make_label("", 12, Color(0.78, 0.90, 0.94), true, true)
	head.add_child(_host_info)
	add_child(head)
	if last_result_text != "":
		add_child(sp._make_label("最近操作：%s" % last_result_text, 12, Color(1.0, 0.86, 0.58)))

	# 类型选择
	var type_row := HBoxContainer.new()
	type_row.add_theme_constant_override("separation", 8)
	type_row.add_child(sp._make_label("任务类型：", 13, Color(0.82, 0.86, 0.90), false))
	_type_select = OptionButton.new()
	_type_select.custom_minimum_size = Vector2(220, 30)
	_type_ids.clear()
	var qtypes: Dictionary = sp.quest_manager.get_player_config().get("quest_types", {}) if typeof(sp.quest_manager.get_player_config().get("quest_types", {})) == TYPE_DICTIONARY else {}
	for qtype in qtypes:
		var defc = qtypes[qtype]
		if typeof(defc) != TYPE_DICTIONARY:
			continue
		_type_ids.append(str(qtype))
		_type_select.add_item(str(defc.get("label", qtype)), _type_ids.size() - 1)
	if _type_select.item_count > 0:
		_type_select.select(0)
	_type_select.item_selected.connect(_on_type_changed)
	type_row.add_child(_type_select)
	type_row.add_child(sp._make_label("标题：", 13, Color(0.82, 0.86, 0.90), false))
	_title_edit = LineEdit.new()
	_title_edit.custom_minimum_size = Vector2(220, 30)
	_title_edit.placeholder_text = "任务标题（可选）"
	type_row.add_child(_title_edit)
	type_row.add_child(sp._make_label("期限(天)：", 13, Color(0.82, 0.86, 0.90), false))
	_deadline_edit = LineEdit.new()
	_deadline_edit.custom_minimum_size = Vector2(60, 30)
	_deadline_edit.text = "30"
	type_row.add_child(_deadline_edit)
	add_child(type_row)
	var desc_row := HBoxContainer.new()
	desc_row.add_theme_constant_override("separation", 8)
	desc_row.add_child(sp._make_label("描述：", 13, Color(0.82, 0.86, 0.90), false))
	_desc_edit = LineEdit.new()
	_desc_edit.custom_minimum_size = Vector2(520, 30)
	_desc_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desc_edit.placeholder_text = "任务描述（可选，默认使用模板）"
	desc_row.add_child(_desc_edit)
	add_child(desc_row)

	# 参数区（全部控件保留，按当前类型显示对应参数行）
	var template: WorldDefinition = sp.world_manager.get_world_definition(world)
	_param_box = VBoxContainer.new()
	_param_box.add_theme_constant_override("separation", 6)
	add_child(_param_box)
	var region_items: Array = []
	for r in world.regions:
		if typeof(r) == TYPE_DICTIONARY and world.seen_region(str(r.region_id)) and str(r.get("region_id", "")) != host.location_id:
			region_items.append([str(r.get("name", r.get("region_id", ""))), str(r.get("region_id", ""))])
	_region_select = _make_option(region_items)
	_region_select.name = "ParamRegion"
	_param_box.add_child(_labeled_row("目标区域：", _region_select, "region"))
	var item_items: Array = []
	if template != null:
		var seen_items: Dictionary = {}
		for rid in template.resource_definitions:
			if str(rid) != "ferry_seal":
				seen_items[str(rid)] = true
				item_items.append([template.get_resource_name(str(rid)), str(rid)])
		for raw_item in ItemCatalog.get_definitions():
			if typeof(raw_item) == TYPE_DICTIONARY:
				var iid: String = str(raw_item.get("id", ""))
				if iid != "" and iid != "ferry_seal" and not seen_items.has(iid):
					seen_items[iid] = true
					item_items.append([str(raw_item.get("name", iid)), iid])
	_item_select = _make_option(item_items)
	_item_select.name = "ParamItem"
	_param_box.add_child(_labeled_row("目标物品：", _item_select, "item"))
	_amount_edit = LineEdit.new()
	_amount_edit.text = "1"
	_amount_edit.custom_minimum_size = Vector2(70, 30)
	_param_box.add_child(_labeled_row("物品数量：", _amount_edit, "item"))
	_count_edit = LineEdit.new()
	_count_edit.text = "2"
	_count_edit.custom_minimum_size = Vector2(70, 30)
	_param_box.add_child(_labeled_row("修炼次数：", _count_edit, "count"))
	var char_items: Array = []
	for c in world.known_people():
		if c is CharacterInstance and c.alive and c.character_id != host.character_id:
			char_items.append([c.name, c.character_id])
	_char_select = _make_option(char_items)
	_char_select.name = "ParamCharacter"
	_param_box.add_child(_labeled_row("目标人物：", _char_select, "char"))
	_affection_edit = LineEdit.new()
	_affection_edit.text = "25"
	_affection_edit.custom_minimum_size = Vector2(70, 30)
	_param_box.add_child(_labeled_row("目标好感：", _affection_edit, "affection"))
	_preview_label = sp._make_label("", 12, Color(0.86, 0.88, 0.80))
	_param_box.add_child(_preview_label)

	var publish_row := HBoxContainer.new()
	publish_row.add_theme_constant_override("separation", 8)
	var pub_btn: Button = sp._make_button("发布任务（宿主自主决定）", _on_publish_pressed, 200, 34)
	pub_btn.disabled = block != ""
	publish_row.add_child(pub_btn)
	publish_row.add_child(sp._make_button("查看系统通讯", func(): sp.open_system_communication(world.world_id, host.character_id), 130, 32))
	add_child(publish_row)

	# 当前玩家任务列表
	add_child(sp._make_section("当前宿主的玩家任务（预留/退款/状态）"))
	_quest_list = VBoxContainer.new()
	_quest_list.add_theme_constant_override("separation", 8)
	add_child(_quest_list)
	_on_type_changed(0)
	refresh_live_data()

func refresh_live_data() -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if _quest_list == null or host == null or host.system_id == "":
		refresh()
		return
	_host_info.text = "主世界信仰：%d ｜ 宿主信任：%d ｜ 健康：%d ｜ 性格：%s" % [sp.game_state.faith, host.system_trust, host.health, host.personality]
	var im = sp.get_node_or_null("../../../InterventionManager")
	var block: String = im.get_intervention_block_reason(world_id) if im != null else "干预管理器不可用"
	for child in _quest_list.get_children():
		_quest_list.remove_child(child)
		child.queue_free()
	var pquests: Array = []
	for q in sp.quest_manager.get_all_quests():
		if typeof(q) == TYPE_DICTIONARY and str(q.get("source", "")) == "player" and str(q.get("world_id", "")) == world.world_id and q.get("host_id") == host_id:
			pquests.append(q)
	if pquests.is_empty():
		_quest_list.add_child(sp._make_label("暂无玩家任务。", 12, Color(0.76, 0.80, 0.84)))
	else:
		for i in range(pquests.size() - 1, -1, -1):
			var q: Dictionary = pquests[i]
			var qiid: String = str(q.get("quest_instance_id", ""))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var info: String = "「%s」[%s] 进度 %d ｜ 预留 %d（%s%s）｜ 宿主：%s" % [
				sp.quest_manager.get_quest_title(q), {"offered":"待接受","active":"进行中","completed":"已完成","rewarded":"已结算","declined":"已婉拒","failed":"已失败","cancelled":"已取消"}.get(q.get("state"),"已结束"), int(q.get("progress", 0)),
				int(q.get("reserved_faith", 0)), "已退还" if q.get("reservation_refunded",false) else "任务奖励",
				("，已退 %d" % int(q.get("refunded_faith", 0))) if bool(q.get("reservation_refunded", false)) else "",
				world.get_character(q.host_id).name if world.get_character(q.host_id) != null else "故人",
			]
			var lbl: Label = sp._make_label(info, 12, Color(0.88, 0.90, 0.84), true, true)
			row.add_child(lbl)
			var st := str(q.get("state", ""))
			if [sp.quest_manager.STATE_OFFERED, sp.quest_manager.STATE_ACTIVE, sp.quest_manager.STATE_COMPLETED].has(st):
				var cancel_btn: Button = sp._make_button("取消并退回", func():
					var res: Dictionary = im.cancel_player_quest(qiid)
					last_result_text = "取消任务：%s" % (("已退回 %d 信仰" % int(res.get("refunded", 0))) if bool(res.get("ok", false)) else str(res.get("reason", "失败")))
					if sp.get("_quest_editor_result") != null:
						sp._quest_editor_result = last_result_text
					refresh(world.world_id, host.character_id)
				, 110, 28)
				cancel_btn.disabled = block != ""
				row.add_child(cancel_btn)
			_quest_list.add_child(row)

func _labeled_row(label_text: String, control: Control, tag: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.set_meta("param_tag", tag)
	row.add_child(sp._make_label(label_text, 12, Color(0.82, 0.86, 0.90), false))
	row.add_child(control)
	return row

func _current_type_id() -> String:
	if _type_select == null:
		return ""
	var idx: int = _type_select.selected
	if idx < 0 or idx >= _type_ids.size():
		return ""
	return _type_ids[idx]

func _on_type_changed(_idx: int) -> void:
	var qtype := _current_type_id()
	var defc: Dictionary = sp.quest_manager.get_player_quest_type_def(qtype)
	var requires = defc.get("requires", [])
	var req_set: Dictionary = {}
	if typeof(requires) == TYPE_ARRAY:
		for r in requires:
			req_set[str(r)] = true
	var ctype: String = str(defc.get("completion_type", ""))
	# 参数行可见性
	if _param_box != null:
		for row in _param_box.get_children():
			if row is HBoxContainer and row.has_meta("param_tag"):
				var tag: String = str(row.get_meta("param_tag"))
				var vis: bool = false
				match tag:
					"region": vis = ctype == "visited_region"
					"item": vis = ctype == "item_at_least"
					"count": vis = ctype == "action_count"
					"char": vis = ctype == "helped_character" or ctype == "affection_at_least"
					"affection": vis = ctype == "affection_at_least"
				row.visible = vis
	if _preview_label != null:
		var host_reward: Dictionary = defc.get("host_reward", {}) if typeof(defc.get("host_reward", {})) == TYPE_DICTIONARY else {}
		_preview_label.text = "风险 %d ｜ 预留 %d 信仰 ｜ 宿主修为 +%d ｜ 自定任务不额外产出信仰" % [
			int(defc.get("risk",0)), int(defc.get("reserve_faith",0)),int(host_reward.get("cultivation",0))]

func _on_publish_pressed() -> void:
	var im = sp.get_node_or_null("../../../InterventionManager")
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	if im == null or world == null:
		return
	var qtype := _current_type_id()
	var defc: Dictionary = sp.quest_manager.get_player_quest_type_def(qtype)
	var ctype: String = str(defc.get("completion_type", ""))
	var params: Dictionary = {}
	match ctype:
		"visited_region":
			params["target_region_id"] = str(_region_select.get_item_metadata(_region_select.selected)) if _region_select.item_count > 0 else ""
		"item_at_least":
			params["item_id"] = str(_item_select.get_item_metadata(_item_select.selected)) if _item_select.item_count > 0 else ""
			params["amount"] = maxi(1, int(_amount_edit.text))
		"action_count":
			params["count"] = maxi(1, int(_count_edit.text))
		"helped_character":
			params["target_id"] = str(_char_select.get_item_metadata(_char_select.selected)) if _char_select.item_count > 0 else ""
		"affection_at_least":
			params["target_id"] = str(_char_select.get_item_metadata(_char_select.selected)) if _char_select.item_count > 0 else ""
			params["min_affection"] = maxi(1, int(_affection_edit.text))
	var deadline: int = int(_deadline_edit.text) if _deadline_edit.text.is_valid_int() else -1
	var res: Dictionary = im.publish_player_quest(world.world_id, host_id, qtype, params, _title_edit.text.strip_edges(), _desc_edit.text.strip_edges(), deadline, true)
	var title_prefix: String = "「%s」" % _title_edit.text.strip_edges() if _title_edit.text.strip_edges() != "" else ""
	if bool(res.get("ok", false)):
		var dec: Dictionary = res.get("decision", {})
		var accepted: bool = bool(dec.get("accepted", false))
		var q: Dictionary = res.get("quest", {})
		last_result_text = "%s发布成功（预留 %d 信仰）→ 宿主%s：%s" % [title_prefix, int(res.get("reserved_faith", 0)), "接受" if accepted else "拒绝", str(dec.get("reason", ""))]
		if not accepted:
			last_result_text += "（已退回预留 %d）" % int(q.get("refunded_faith", 0))
	else:
		last_result_text = "%s发布失败：%s" % [title_prefix, str(res.get("reason", "未知原因"))]
	if sp.get("_quest_editor_result") != null:
		sp._quest_editor_result = last_result_text
	refresh(world.world_id, host_id)
