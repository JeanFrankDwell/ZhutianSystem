class_name EventTimelinePanel
extends VBoxContainer
## 世界事件时间线面板：支持全部 / 普通事件 / 重大事件筛选，区分显示并展示决策来源/结果。

var sp: Control
var world_id: String = ""
var filter_mode: String = "all"

func setup(panel_host: Control) -> void:
	sp = panel_host
	add_theme_constant_override("separation", 8)

func refresh(wid: String = "", mode: String = "") -> void:
	if wid != "":
		world_id = wid
	if mode != "":
		filter_mode = mode
	for ch in get_children():
		remove_child(ch)
		ch.queue_free()
	var world: WorldInstance = sp.world_manager.get_world(world_id) if world_id != "" else sp.session.get_current_world()
	if world == null:
		var connected: Array = sp.world_manager.get_connected_worlds()
		if connected.size() > 0:
			world = connected[0]
	if world == null:
		sp._title_label.text = "世界事件时间线"
		add_child(sp._make_label("没有可查看的已连接世界。", 14, Color(0.96, 0.60, 0.52)))
		return
	world_id = world.world_id
	sp._title_label.text = "世界事件时间线 · %s" % world.name
	sp._subtitle_label.text = "结构化事件历史（%d 条）：普通事件与重大人生事件区分显示；叙事文本只读，不反向修改核心状态。" % world.event_history.size()
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 8)
	for pair in [["all", "全部事件"], ["normal", "普通事件"], ["major", "重大事件"]]:
		var fid: String = str(pair[0])
		var btn: Button = sp._make_button(str(pair[1]), func(): refresh(world_id, fid), 110, 30)
		if filter_mode == fid:
			btn.disabled = true
			btn.text = "● " + btn.text
		filter_row.add_child(btn)
	filter_row.add_child(sp._make_button("返回世界观察", func():
		if sp.session.is_in_world():
			sp.open_world_view(world_id)
		else:
			sp.open_gate()
	, 130, 30))
	add_child(filter_row)

	var major_types: Array = []
	var dm = sp.get_node_or_null("../../../DecisionManager")
	if dm != null and dm.has_method("get_major_event_types"):
		major_types = dm.get_major_event_types()
	var names_map: Dictionary = {}
	for c in world.characters:
		if c is CharacterInstance:
			names_map[c.character_id] = c.name
	var shown: int = 0
	var total_major: int = 0
	var total_normal: int = 0
	for i in range(world.event_history.size() - 1, -1, -1):
		var ev = world.event_history[i]
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var etype: String = str(ev.get("event_type", ""))
		var sc = ev.get("state_changes", {}) if typeof(ev.get("state_changes", {})) == TYPE_DICTIONARY else {}
		var is_major: bool = major_types.has(etype) or int(MemoryManager._importance_for(etype)) >= 70 or sc.has("decision_id")
		if is_major:
			total_major += 1
		else:
			total_normal += 1
		if filter_mode == "major" and not is_major:
			continue
		if filter_mode == "normal" and is_major:
			continue
		if shown >= 80:
			continue
		shown += 1
		var card_children: Array = []
		var badge: String = "★ 重大" if is_major else "· 普通"
		var pnames: Array[String] = []
		var parts = ev.get("participants", [])
		if typeof(parts) == TYPE_ARRAY:
			for pid in parts:
				pnames.append(str(names_map.get(str(pid), str(pid))))
		card_children.append(sp._make_label("[第 %d 天] %s ｜ %s ｜ %s" % [
			int(ev.get("world_time", 0)), badge, etype,
			world.get_region_name(str(ev.get("location_id", ""))),
		], 13, Color(1.0, 0.86, 0.48) if is_major else Color(0.74, 0.88, 0.94)))
		card_children.append(sp._make_label(str(ev.get("narrative_text", "")), 13, Color(0.92, 0.90, 0.82) if is_major else Color(0.80, 0.84, 0.86)))
		if pnames.size() > 0:
			card_children.append(sp._make_label("参与者：%s ｜ 事件 ID：%s" % ["、".join(pnames), str(ev.get("event_id", ""))], 11, Color(0.68, 0.78, 0.86)))
		if sc.has("decision_id"):
			card_children.append(sp._make_label("决策：%s ｜ 选择：%s ｜ 来源：%s ｜ 结果：%s" % [
				str(sc.get("decision_id", "")), str(sc.get("chosen_action", sc.get("action_label", ""))),
				str(sc.get("source", sc.get("decision_source", ""))), str(sc.get("outcome", sc.get("result", ""))),
			], 11, Color(1.0, 0.82, 0.60)))
		if str(ev.get("ai_narrative", "")) != "":
			card_children.append(sp._make_label("AI 展示叙事（不改核心状态）：%s" % str(ev.get("ai_narrative", "")), 11, Color(0.68, 0.86, 0.95)))
		add_child(sp._make_card(card_children, 7))
	if shown == 0:
		add_child(sp._make_label("当前筛选条件下暂无事件。", 13, Color(0.76, 0.80, 0.84)))
	else:
		add_child(sp._make_label("当前显示 %d 条（重大 %d 条 / 普通 %d 条，最新在前）。" % [shown, total_major, total_normal], 11, Color(0.68, 0.76, 0.82)))
