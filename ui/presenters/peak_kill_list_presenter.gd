extends RefCounted
## 飞升击杀名单的只读数据模型：只列出当前世界真实存活且仍处最高境界的对手。
## 玩家可在界面查看目标情报并发布击杀令，具体行动仍由 WorldSimulation 校验与结算。

const METHOD_LABELS := {
	"": "由宿主自行判断",
	"assassinate": "暗杀",
	"poison": "下毒",
	"scheme": "用计",
	"duel": "正面对决",
}

var world_manager: Node
var ascension_manager: Node

func _init(worlds: Node, ascensions: Node) -> void:
	world_manager = worlds
	ascension_manager = ascensions

func view(world_id: String, selected_target_id: String = "") -> Dictionary:
	var world: WorldInstance = world_manager.get_world(world_id) if world_manager != null else null
	if world == null:
		return {"valid": false, "summary": "世界不存在或尚未选择世界。", "order_status": "", "rows": [], "selected_detail": {}}
	var host: CharacterInstance = world.focus_host()
	var limit: int = world.get_realm_limit()
	var bound_peak: bool = host != null and host.alive and not host.ascended and not host.is_competitor and host.system_id != "" and int(host.realm) >= limit
	if host == null:
		return {"valid": false, "summary": "当前世界尚未投放宿主。", "order_status": "", "rows": [], "selected_detail": {}}
	if not bound_peak:
		return {
			"valid": false,
			"summary": "宿主尚未达到本界最高境界（%s），暂不生成飞升击杀名单。" % world.get_realm_name(limit),
			"order_status": "", "rows": [], "selected_detail": {},
		}
	var peaks: Array[CharacterInstance] = []
	for c in world.characters:
		if c is CharacterInstance and c.character_id != host.character_id and c.alive and not c.ascended and int(c.realm) >= limit:
			peaks.append(c)
	peaks.sort_custom(func(a, b):
		var pa: int = CombatPowerCalculator.get_total(a)
		var pb: int = CombatPowerCalculator.get_total(b)
		if pa == pb:
			return str(a.character_id) < str(b.character_id)
		return pa < pb
	)
	var order: Dictionary = _peak_order(world, host)
	var order_id: String = str(order.get("target_id", ""))
	var order_method: String = str(order.get("method", ""))
	var order_method_label: String = str(METHOD_LABELS.get(order_method, order_method))
	var order_valid: bool = false
	for c in peaks:
		if c.character_id == order_id:
			order_valid = true
			break
	if order_valid:
		order_id = str(order.get("target_id", ""))
	else:
		order_id = ""
	var rows: Array = []
	for c in peaks:
		var designated: bool = order_id == c.character_id
		var relation: String = _relation_text(world, host, c)
		var row: Dictionary = {
			"id": c.character_id,
			"name": c.name,
			"realm_name": world.get_realm_name(c.realm),
			"power": CombatPowerCalculator.get_total(c),
			"health": int(c.health),
			"faction_name": world.get_faction_name(c.faction_id),
			"region_name": world.get_region_name(c.location_id),
			"identity": c.identity_name(),
			"age": c.get_age_years(world.world_time),
			"personality": c.personality,
			"action_name": HostBehavior.get_action_name(str(c.current_action)),
			"relation": relation,
			"friendly_count": _friendly_count(world, c),
			"designated": designated,
			"method_label": order_method_label if designated else "",
			"issued_day": int(order.get("issued_day", 0)) if designated else 0,
			"can_designate": not c.in_battle and not host.in_battle,
		}
		row["detail_text"] = _detail_text(world, c, row)
		rows.append(row)
	rows.sort_custom(func(a, b):
		var da: bool = bool(a.get("designated", false))
		var db: bool = bool(b.get("designated", false))
		if da != db:
			return da
		var pa: int = int(a.get("power", 0))
		var pb: int = int(b.get("power", 0))
		if pa == pb:
			return str(a.get("id", "")) < str(b.get("id", ""))
		return pa < pb
	)
	var result: Dictionary = {}
	if ascension_manager != null and ascension_manager.has_method("evaluate_host_read_only"):
		result = ascension_manager.evaluate_host_read_only(world_id, host.character_id)
	var summary := ""
	if bool(result.get("eligible", false)):
		summary = "飞升资格已满足：此界已无其他最高境界修行者。"
	elif rows.is_empty():
		summary = "此界已无其他最高境界修行者；可前往飞升台查看其余飞升条件。"
	else:
		summary = "宿主%s已至%s。飞升前必须清除 %d 名最高境界修行者；每击杀一人，系统吞噬其修为并夺取其遗物。" % [
			host.name, world.get_realm_name(limit), rows.size(),
		]
	var order_status := ""
	if rows.is_empty():
		order_status = "当前没有可发布的巅峰击杀目标。"
	elif order_id != "":
		var ordered_name: String = ""
		for row in rows:
			if str(row.get("id", "")) == order_id:
				ordered_name = str(row.get("name", ""))
				break
		order_status = "当前击杀令：目标「%s」 ｜ 手法：%s ｜ 发布于第 %d 天" % [ordered_name, order_method_label, maxi(1, int(order.get("issued_day", 1)))]
	else:
		order_status = "尚未指定击杀目标。可选择一名巅峰修士并发布击杀令，宿主会在下一个行动日出手。"
	var selected_detail: Dictionary = {}
	if selected_target_id != "":
		for row in rows:
			if str(row.get("id", "")) == selected_target_id:
				selected_detail = row.duplicate(true)
				break
	return {
		"valid": true,
		"summary": summary,
		"order_status": order_status,
		"rows": rows,
		"selected_detail": selected_detail,
	}

func _peak_order(world: WorldInstance, host: CharacterInstance) -> Dictionary:
	var raw = world.world_flags.get("peak_hunt_order_" + host.character_id, {})
	if typeof(raw) == TYPE_DICTIONARY:
		return raw
	if typeof(raw) == TYPE_STRING and str(raw) != "":
		return {"target_id": str(raw), "method": "", "method_label": "由宿主自行判断", "issued_day": 0}
	return {}

func _relation_text(world: WorldInstance, host: CharacterInstance, target: CharacterInstance) -> String:
	var rec: Dictionary = RelationshipManager.get_record(world, host.character_id, target.character_id)
	if rec.is_empty():
		return "尚无交集"
	return "%s（好感 %d / 信任 %d / 仇恨 %d）" % [
		RelationshipManager.relative_label(rec), int(rec.get("affection", 0)), int(rec.get("trust", 0)), int(rec.get("hostility", 0)),
	]

func _friendly_count(world: WorldInstance, target: CharacterInstance) -> int:
	var count := 0
	for c in world.characters:
		if not (c is CharacterInstance) or c == target or not c.alive:
			continue
		for rec in [c.relations.get(target.character_id, null), target.relations.get(c.character_id, null)]:
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			if int(rec.get("affection", 0)) >= 10 or int(rec.get("trust", 0)) >= 10:
				count += 1
				break
			var tags = rec.get("relationship_tags", [])
			if typeof(tags) == TYPE_ARRAY and (tags.has("朋友") or tags.has("同门") or tags.has("师徒") or tags.has("恋人") or tags.has("家人") or tags.has("恩人")):
				count += 1
				break
	return count

func _detail_text(world: WorldInstance, target: CharacterInstance, row: Dictionary) -> String:
	return "姓名：%s ｜ 境界：%s ｜ 战力：%d ｜ 健康：%d/100
身份：%s ｜ 势力：%s ｜ 所在：%s
年龄：%d 岁 ｜ 性格：%s ｜ 当前行动：%s
与宿主关系：%s
交好者：%d 人（行动败露时，交好者会因此记恨宿主）
处置提示：战力越低越易得手；正面对决必然暴露，下毒与暗杀风险较低，但仍可能失手。" % [
		target.name, str(row.get("realm_name", "")), int(row.get("power", 0)), int(row.get("health", 0)),
		str(row.get("identity", "")), str(row.get("faction_name", "")), str(row.get("region_name", "")),
		int(row.get("age", 0)), str(row.get("personality", "")), str(row.get("action_name", "")),
		str(row.get("relation", "")), int(row.get("friendly_count", 0)),
	]
