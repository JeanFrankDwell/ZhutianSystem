class_name SystemCommunicationPanel
extends VBoxContainer
## 系统通讯面板：对话、建议、道具赐予、玩家任务入口、宿主请求与通讯记录。
## 所有操作调用 InterventionManager；观察型世界只读并禁用干预按钮。

var sp: Control
var world_id: String = ""
var host_id: String = ""
var _updates: VBoxContainer
var _system_info: Label
var _location_info: Label
var last_result_text: String = ""

func setup(panel_host: Control) -> void:
	sp = panel_host
	add_theme_constant_override("separation", 8)

func refresh(wid: String = "", hid: String = "") -> void:
	if wid != "":
		world_id = wid
	if hid != "":
		host_id = hid
	_updates = null
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	var im = sp.get_node_or_null("../../../InterventionManager")
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "系统通讯"
		add_child(sp._make_label("没有可通讯的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	world_id = world.world_id
	sp._title_label.text = "系统通讯 · %s" % world.name
	var block: String = im.get_intervention_block_reason(world_id) if im != null else "干预管理器不可用"
	if block != "":
		add_child(sp._make_card([sp._make_label(block, 12, Color(0.98, 0.78, 0.56))], 8))
	# 宿主选择
	var hosts: Array[CharacterInstance] = []
	for c in world.characters:
		if c is CharacterInstance and c.system_id != "" and not c.is_competitor:
			hosts.append(c)
	var host: CharacterInstance = world.get_character(host_id)
	if host == null or host.system_id == "":
		if hosts.size() > 0:
			host = hosts[0]
	if host == null or host.system_id == "":
		add_child(sp._make_label("该世界尚未绑定任何宿主，请先投放系统。", 13, Color(0.92, 0.80, 0.62)))
		return
	host_id = host.character_id
	var top_card_row := HBoxContainer.new()
	top_card_row.add_theme_constant_override("separation", 12)
	top_card_row.add_child(PortraitView.create_for_character(host, world, Vector2(84, 98)))
	var top_col := VBoxContainer.new()
	top_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_col.add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.add_child(sp._make_label("沟通宿主：", 13, Color(0.82, 0.86, 0.90), false))
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(220, 30)
	var selected_idx: int = 0
	for i in range(hosts.size()):
		var h: CharacterInstance = hosts[i]
		picker.add_item("%s（信任 %d%s）" % [h.name, h.system_trust, "，已故" if not h.alive else ""], i)
		if h.character_id == host.character_id:
			selected_idx = i
	if picker.item_count > 0:
		picker.select(selected_idx)
	picker.item_selected.connect(func(i: int):
		if i < hosts.size():
			refresh(world.world_id, hosts[i].character_id)
	)
	top.add_child(picker)
	top_col.add_child(top)
	_system_info = sp._make_label("", 12, Color(0.74, 0.90, 0.84), true, true)
	_location_info = sp._make_label("", 12, Color(0.80, 0.86, 0.90), true, true)
	top_col.add_child(_system_info)
	top_col.add_child(_location_info)
	top_card_row.add_child(top_col)
	add_child(sp._make_card([top_card_row], 8))
	if last_result_text != "":
		add_child(sp._make_label("最近操作：%s" % last_result_text, 12, Color(1.0, 0.86, 0.58)))

	# 对话
	add_child(sp._make_section("与宿主对话（玩家主动发起）"))
	var chat_row := HBoxContainer.new()
	chat_row.add_theme_constant_override("separation", 8)
	var chat_input := LineEdit.new()
	chat_input.placeholder_text = "输入想对宿主说的话……"
	chat_input.custom_minimum_size = Vector2(380, 32)
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_row.add_child(chat_input)
	chat_row.add_child(sp._make_button("发送", func():
		var res: Dictionary = im.talk_to_host(world.world_id, host.character_id, chat_input.text)
		last_result_text = "对话：%s" % (str(res.get("reply", "")) if bool(res.get("ok", false)) else str(res.get("reason", "失败")))
		refresh(world.world_id, host.character_id)
	, 80, 32))
	add_child(chat_row)

	# 建议
	add_child(sp._make_section("给予建议（宿主按自身规则参考，低信任会降低依从）"))
	var advice_row := HBoxContainer.new()
	advice_row.add_theme_constant_override("separation", 8)
	var advice_types = sp.quest_manager.get_player_config().get("advice_types", {})
	if typeof(advice_types) == TYPE_DICTIONARY:
		for atype in advice_types:
			var ad = advice_types[atype]
			if typeof(ad) != TYPE_DICTIONARY:
				continue
			var aid: String = str(atype)
			var btn: Button = sp._make_button(str(ad.get("label", aid)), func():
				var res: Dictionary = im.give_advice(world.world_id, host.character_id, aid)
				last_result_text = "建议：%s" % (str(res.get("reply", "")) if bool(res.get("ok", false)) else str(res.get("reason", "失败")))
				refresh(world.world_id, host.character_id)
			, 110, 30)
			btn.disabled = block != ""
			advice_row.add_child(btn)
	add_child(advice_row)

	# 赐予道具
	add_child(sp._make_section("赐予道具（主世界信仰兑换 → 进入宿主库存，由宿主自主决定使用）"))
	var gift_row := HBoxContainer.new()
	gift_row.add_theme_constant_override("separation", 8)
	var gifts = sp.quest_manager.get_player_config().get("gift_items", [])
	if typeof(gifts) == TYPE_ARRAY:
		for g in gifts:
			if typeof(g) != TYPE_DICTIONARY:
				continue
			var iid: String = str(g.get("item_id", ""))
			var gbtn: Button = sp._make_button("赐予%s（%d信仰）" % [str(g.get("name", iid)), int(g.get("faith_cost", 0))], func():
				var res: Dictionary = im.gift_item(world.world_id, host.character_id, iid)
				last_result_text = "赐予%s：%s" % [str(g.get("name", iid)), ("成功，宿主库存 %d，由宿主自主使用" % int(res.get("host_item_count", 0))) if bool(res.get("ok", false)) else str(res.get("reason", "失败"))]
				refresh(world.world_id, host.character_id)
			, 150, 30)
			gbtn.disabled = block != ""
			gift_row.add_child(gbtn)
	add_child(gift_row)

	# 快捷入口
	var entry_row := HBoxContainer.new()
	entry_row.add_theme_constant_override("separation", 8)
	entry_row.add_child(sp._make_button("玩家任务编辑器", func(): sp.open_quest_editor(world.world_id, host.character_id), 140, 30))
	entry_row.add_child(sp._make_button("人物档案", func(): sp.open_character_profile(world.world_id, host.character_id), 100, 30))
	entry_row.add_child(sp._make_button("AI设置", func(): sp.open_ai_settings(), 90, 30))
	add_child(entry_row)

	_updates = VBoxContainer.new()
	_updates.add_theme_constant_override("separation", 8)
	add_child(_updates)
	refresh_live_data()

func refresh_live_data() -> void:
	var world: WorldInstance = sp.world_manager.get_world(world_id)
	var host: CharacterInstance = world.get_character(host_id) if world != null else null
	if _updates == null or host == null or host.system_id == "":
		refresh()
		return
	var im = sp.get_node_or_null("../../../InterventionManager")
	var block: String = im.get_intervention_block_reason(world_id) if im != null else "干预管理器不可用"
	var mode_text: String = "干预型（可通讯/建议/发布任务/赐予道具）" if block == "" else "观察型（只读，不可干预）"
	sp._subtitle_label.text = "当前模式：%s。系统人格影响措辞；低信任宿主会质疑但不会解除绑定；预留奖励拒绝/取消/失败退回。信仰：%d" % [mode_text, sp.game_state.faith]
	var sys: SystemInstance = sp.system_manager.get_system(host.system_id)
	var sys_label: String = "未绑定"
	if sys != null:
		sys_label = "%s ｜ 人格：%s ｜ 状态：%s ｜ 信任：%d" % [
			sp.system_manager.get_system_name(sys.system_type_id), sys.personality,
			"失联" if sys.is_lost_contact() else ("已投放" if sys.is_deployed() else "待命"), host.system_trust,
		]
	_system_info.text = sys_label
	_location_info.text = "当前位置：%s ｜ 流派：%s ｜ 健康 %d/100" % [
		world.get_region_name(host.location_id), host.get_school_name(), host.health,
	]
	for child in _updates.get_children():
		_updates.remove_child(child)
		child.queue_free()
	# 宿主请求
	_updates.add_child(sp._make_section("宿主请求"))
	var reqs: Array = im.get_host_requests(world.world_id, false) if im != null else []
	var open_reqs: Array = []
	for r in reqs:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("status", "")) == "open" and r.get("host_id",host_id) == host_id:
			open_reqs.append(r)
	if open_reqs.is_empty():
		_updates.add_child(sp._make_label("暂无待处理宿主请求。", 12, Color(0.76, 0.80, 0.84)))
	else:
		for r in open_reqs:
			var req_row := HBoxContainer.new()
			req_row.add_theme_constant_override("separation", 8)
			var rid: String = str(r.get("request_id", ""))
			req_row.add_child(sp._make_label("[第 %d 天] %s" % [int(r.get("day", 0)), str(r.get("text", ""))], 12, Color(0.94, 0.88, 0.72), true, true))
			var accept_btn: Button = sp._make_button("回应并同意", func():
				var res: Dictionary = im.respond_host_request(world.world_id, rid, true, "你的请求已收到，稍后处理。")
				last_result_text = "回应请求：%s" % ("已同意" if bool(res.get("ok", false)) else str(res.get("reason", "失败")))
				refresh(world.world_id, host.character_id)
			, 110, 28)
			accept_btn.disabled = block != ""
			req_row.add_child(accept_btn)
			var decline_btn: Button = sp._make_button("婉拒", func():
				var res: Dictionary = im.respond_host_request(world.world_id, rid, false, "眼下不便回应。")
				last_result_text = "回应请求：%s" % ("已婉拒" if bool(res.get("ok", false)) else str(res.get("reason", "失败")))
				refresh(world.world_id, host.character_id)
			, 70, 28)
			decline_btn.disabled = block != ""
			req_row.add_child(decline_btn)
			_updates.add_child(req_row)

	# 通讯记录
	_updates.add_child(sp._make_section("通讯记录（最新在前）"))
	var comms: Array = im.get_communications(world.world_id, 50) if im != null else []
	if comms.is_empty():
		_updates.add_child(sp._make_label("暂无通讯记录。", 12, Color(0.76, 0.80, 0.84)))
	else:
		var shown: int = 0
		for i in range(comms.size() - 1, -1, -1):
			if shown >= 18:
				break
			var c = comms[i]
			if typeof(c) != TYPE_DICTIONARY or str(c.get("host_id",host_id)) != host_id:
				continue
			shown += 1
			var speaker: String = str(c.get("speaker", ""))
			var who: String = "玩家" if speaker == "player" else ("系统" if speaker == "system" else ("宿主" if speaker == "host" else "来信"))
			var kind: String = "宿主心声" if c.get("ai_generated",false) else "传讯"
			var col: Color = Color(0.74, 0.88, 0.95) if speaker == "system" else (Color(1.0, 0.88, 0.62) if speaker == "host" else Color(0.82, 0.94, 0.82))
			_updates.add_child(sp._make_label("[第 %d 天][%s·%s] %s" % [maxi(1,int(c.get("day", 0))), who, kind, world.display_text(str(c.get("text", ""))) if speaker!="player" else str(c.get("text",""))], 12, col))
