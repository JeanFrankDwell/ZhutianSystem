extends RefCounted
## 神庭宝库、演武场与结界的显示模型。归属、编队、修复和战役结算仍由原管理器执行。

var ascension_manager: Node
var invasion_manager: Node
var world_manager: Node

func _init(ascensions: Node, invasions: Node, worlds: Node) -> void:
	ascension_manager = ascensions
	invasion_manager = invasions
	world_manager = worlds

func treasury_view() -> Dictionary:
	var all: Array = EquipmentManager.get_all_instances()
	var barrier: Dictionary = invasion_manager.get_barrier_state()
	var lines: Array[String] = [
		"已拥有超品道具 %d 件 ｜ 宝库 %d ｜ 已装备 %d ｜ 结界嵌槽 %d/%d" % [
			all.size(), EquipmentManager.get_treasury_instances().size(), _count_equipped(),
			EquipmentManager.get_barrier_instances().size(), EquipmentManager.get_barrier_sockets(),
		],
		"获取渠道：顶级秘境探索、污染强者战利品、世界净化奖励、特殊世界事件、宿主飞升携带、宿主主动赠予主神。每件道具同一获取事件只结算一次。",
	]
	var items: Array[Dictionary] = []
	for raw in all:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var instance: Dictionary = raw
		var instance_id: String = str(instance.get("instance_id", ""))
		var location: String = str(instance.get("location", "treasury"))
		var location_text: String = {
			"treasury": "神庭宝库", "equipped": "已装备", "barrier": "已嵌入神域结界", "carried": "携带中",
		}.get(location, "暂存")
		if location == "equipped":
			var owner: AscendedCharacter = ascension_manager.get_ascended(str(instance.get("equipped_by", "")))
			if owner != null:
				location_text = "已装备（%s）" % owner.name
		var definition: Dictionary = EquipmentManager.get_definition(str(instance.get("definition_id", "")))
		var text_lines: Array[String] = []
		text_lines.append("%s ｜ %s ｜ 状态：%s" % [
			str(instance.get("name", "")), _item_type_label(str(instance.get("item_type", ""))), location_text,
		])
		text_lines.append(str(definition.get("description", "")))
		text_lines.append("来源：%s ｜ 原世界：%s ｜ 原人物：%s ｜ 获得于第 %d 时辰" % [
			_acquisition_source_label(str(instance.get("acquisition_source", ""))),
			_world_name(str(instance.get("origin_world_id", ""))),
			_character_name(str(instance.get("origin_world_id", "")), str(instance.get("origin_character_id", ""))),
			int(instance.get("acquired_tick", 0)),
		])
		var history_parts: Array[String] = []
		for entry in instance.get("history", []):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var actor: String = str(entry.get("owner_id", ""))
			if actor != "":
				var ascended_actor: AscendedCharacter = ascension_manager.get_ascended(actor)
				actor = ascended_actor.name if ascended_actor != null else "神庭"
			history_parts.append(_history_action_label(str(entry.get("action", "")))
				+ ("→" + actor if str(entry.get("owner_id", "")) != "" else ""))
		if not history_parts.is_empty():
			text_lines.append("流转记录：" + " / ".join(history_parts))
		text_lines.append("效果：被动 %s ｜ 触发 %s" % [
			_passive_effect_text(instance.get("passive_effects", {})),
			_summarize_triggers(instance.get("active_triggers", [])),
		])
		var actions: Array[Dictionary] = []
		if location == "treasury":
			for raw_ascended in ascension_manager.get_all_ascended():
				if raw_ascended is AscendedCharacter:
					var ascended: AscendedCharacter = raw_ascended
					actions.append({"kind": "equip", "owner_id": ascended.ascended_id,
						"label": "装备给 %s" % ascended.name, "enabled": true})
			if bool(definition.get("barrier_socket_allowed", false)):
				actions.append({"kind": "install", "label": "嵌入神域结界",
					"enabled": EquipmentManager.get_barrier_instances().size() < EquipmentManager.get_barrier_sockets()})
		elif location == "equipped":
			actions.append({"kind": "unequip", "label": "卸下回宝库", "enabled": true})
		elif location == "barrier":
			actions.append({"kind": "remove", "label": "移出结界", "enabled": true})
		items.append({
			"id": instance_id,
			"name": str(instance.get("name", "")),
			"text": "\n".join(text_lines),
			"actions": actions,
		})
	return {"summary": "\n".join(lines), "items": items, "empty": items.is_empty(),
		"barrier_installed": int((barrier.get("installed", []) as Array).size()) if typeof(barrier.get("installed", [])) == TYPE_ARRAY else 0}

func equip_item(instance_id: String, owner_id: String) -> Dictionary:
	var result: Dictionary = EquipmentManager.equip(instance_id, owner_id)
	if bool(result.get("ok", false)):
		var ascended: AscendedCharacter = ascension_manager.get_ascended(owner_id)
		return {"ok": true, "message": "已装备：%s → %s" % [
			str(result.get("instance", {}).get("name", "")), ascended.name if ascended != null else "该飞升者",
		]}
	return {"ok": false, "message": "装备失败：%s" % str(result.get("reason", ""))}

func unequip_item(instance_id: String) -> Dictionary:
	var result: Dictionary = EquipmentManager.unequip(instance_id)
	return {"ok": bool(result.get("ok", false)),
		"message": "已卸下并放回神庭宝库。" if bool(result.get("ok", false)) else "卸下失败：%s" % str(result.get("reason", ""))}

func install_barrier(instance_id: String) -> Dictionary:
	var result: Dictionary = EquipmentManager.install_barrier(instance_id)
	return {"ok": bool(result.get("ok", false)),
		"message": "已嵌入神域结界。" if bool(result.get("ok", false)) else "嵌入失败：%s" % str(result.get("reason", ""))}

func remove_barrier(instance_id: String) -> Dictionary:
	var result: Dictionary = EquipmentManager.remove_from_barrier(instance_id)
	return {"ok": bool(result.get("ok", false)),
		"message": "已从结界移出并放回宝库。" if bool(result.get("ok", false)) else "移出失败：%s" % str(result.get("reason", ""))}

func training_view() -> Dictionary:
	var effects: Dictionary = ascension_manager.get_formation_effects()
	var formation: Dictionary = ascension_manager.get_formation()
	var current_preset: String = str(formation.get("preset", "balanced"))
	var config: Dictionary = ascension_manager.config.get("formation", {}) if typeof(ascension_manager.config.get("formation", {})) == TYPE_DICTIONARY else {}
	var presets: Dictionary = config.get("presets", {}) if typeof(config.get("presets", {})) == TYPE_DICTIONARY else {}
	var preset_rows: Array[Dictionary] = []
	for preset_id in ["balanced", "assault", "guard", "custom"]:
		var preset_config: Dictionary = presets.get(preset_id, {}) if typeof(presets.get(preset_id, {})) == TYPE_DICTIONARY else {}
		preset_rows.append({
			"id": preset_id,
			"label": ("✓ " if current_preset == preset_id else "") + str(preset_config.get("name", preset_id)),
			"selected": current_preset == preset_id,
		})
	var all_ascended: Array = ascension_manager.get_all_ascended()
	var options: Array[Dictionary] = []
	for raw in all_ascended:
		if raw is AscendedCharacter:
			var ascended: AscendedCharacter = raw
			options.append({
				"id": ascended.ascended_id,
				"label": "%s（%s｜%s）" % [ascended.name, ascended.ascension_rank, "受伤" if ascended.is_injured() else "健康"],
			})
	var slots: Array[Dictionary] = []
	var slot_names: Dictionary = {"front": "前卫", "mid": "中卫", "rear": "后卫"}
	var slot_values: Dictionary = formation.get("slots", {}) if typeof(formation.get("slots", {})) == TYPE_DICTIONARY else {}
	for slot_id in ["front", "mid", "rear"]:
		var current_id: String = str(slot_values.get(slot_id, ""))
		var current: AscendedCharacter = ascension_manager.get_ascended(current_id)
		var info: String = "未安排"
		if current != null:
			info = "生命 %d ｜ 攻 %.1f ｜ 防 %.1f ｜ %s" % [
				int(current.combat_stats.get("max_hp", 0)), float(current.combat_stats.get("attack", 0.0)),
				float(current.combat_stats.get("defense", 0.0)),
				"负伤中（属性 ×%.1f）" % current.get_injury_penalty() if current.is_injured() else "健康",
			]
		slots.append({"id": slot_id, "name": str(slot_names[slot_id]), "current_id": current_id, "info": info})
	var injured_lines: Array[String] = []
	for raw in all_ascended:
		if raw is AscendedCharacter and raw.is_injured():
			var injured: AscendedCharacter = raw
			injured_lines.append("%s：%s（攻击/防御/生命按惩罚系数折算，随时间恢复；战斗中不会永久死亡）" % [
				injured.name, _ascended_status_text(injured),
			])
	var report: Dictionary = {}
	var reports: Array = ascension_manager.get_arena_reports()
	if not reports.is_empty():
		var raw_report: Dictionary = reports[reports.size() - 1]
		var result: Dictionary = raw_report.get("result", {}) if typeof(raw_report.get("result", {})) == TYPE_DICTIONARY else {}
		var lines: Array[String] = []
		var winner_team: int = int(result.get("winner_team_id", -1))
		lines.append("最近模拟战：%s ｜ 用时 %.2f 秒" % [
			"我方获胜" if winner_team == 0 else ("对方获胜" if winner_team == 1 else "平局"),
			float(result.get("duration", 0.0)),
		])
		var names: Dictionary = {}
		var record: Dictionary = raw_report.get("record", {}) if typeof(raw_report.get("record", {})) == TYPE_DICTIONARY else {}
		for fighter in record.get("combatants", []):
			if fighter != null:
				names[str(fighter.character_id)] = str(fighter.name)
		var final_hp: Dictionary = result.get("final_hp", {}) if typeof(result.get("final_hp", {})) == TYPE_DICTIONARY else {}
		for character_id in final_hp:
			var one: Dictionary = final_hp[character_id]
			lines.append("· %s：%d/%d（%s）" % [
				str(names.get(character_id, "参战者")), int(one.get("hp", 0)), int(one.get("max_hp", 1)),
				"存活" if bool(one.get("alive", true)) else ("撤离" if bool(one.get("escaped", false)) else "倒下"),
			])
		report = {"visible": true, "text": "\n".join(lines)}
	var combo: Dictionary = effects.get("combo", {}) if typeof(effects.get("combo", {})) == TYPE_DICTIONARY else {}
	return {
		"summary": "当前阵型：%s ｜ %s" % [str(effects.get("preset_name", "")), str(effects.get("preset_description", ""))],
		"effects": "组合效果：%s ｜ %s\n全队攻击 ×%.2f ｜ 全队防御 ×%.2f ｜ 结界承伤 ×%.2f ｜ 上阵 %d/3" % [
			str(combo.get("name", "无")), str(combo.get("description", "")),
			float(effects.get("attack_multiplier", 1.0)), float(effects.get("defense_multiplier", 1.0)),
			float(effects.get("barrier_damage_multiplier", 1.0)), int(effects.get("member_count", 0)),
		],
		"presets": preset_rows,
		"options": options,
		"slots": slots,
		"injury_text": "" if injured_lines.is_empty() else "负伤飞升者\n" + "\n".join(injured_lines),
		"report": report,
	}

func set_preset(preset: String) -> Dictionary:
	var result: Dictionary = ascension_manager.set_formation(preset, {})
	if bool(result.get("ok", false)):
		var config: Dictionary = ascension_manager.config.get("formation", {}) if typeof(ascension_manager.config.get("formation", {})) == TYPE_DICTIONARY else {}
		var presets: Dictionary = config.get("presets", {}) if typeof(config.get("presets", {})) == TYPE_DICTIONARY else {}
		var preset_config: Dictionary = presets.get(preset, {}) if typeof(presets.get(preset, {})) == TYPE_DICTIONARY else {}
		return {"ok": true, "message": "阵型已切换：%s" % str(preset_config.get("name", "当前阵型"))}
	return {"ok": false, "message": str(result.get("reason", ""))}

func set_slot(slot_id: String, ascended_id: String) -> Dictionary:
	var current_preset: String = str(ascension_manager.get_formation().get("preset", "custom"))
	var result: Dictionary = ascension_manager.set_formation(current_preset, {slot_id: ascended_id})
	if bool(result.get("ok", false)):
		return {"ok": true, "message": "编队已更新：%s。" % {"front":"前卫","mid":"中卫","rear":"后卫"}.get(slot_id, "该位置")}
	return {"ok": false, "message": "编队失败：%s" % str(result.get("reason", ""))}

func simulate_arena() -> Dictionary:
	var result: Dictionary = ascension_manager.simulate_arena_battle()
	if bool(result.get("ok", false)):
		var report: Dictionary = result.get("report", {}) if typeof(result.get("report", {})) == TYPE_DICTIONARY else {}
		return {"ok": true, "message": "演武场切磋已记录。",
			"record": report.get("record", {}) if typeof(report.get("record", {})) == TYPE_DICTIONARY else {}}
	return {"ok": false, "message": "无法开始模拟战：%s" % str(result.get("reason", ""))}

func barrier_view() -> Dictionary:
	var state: Dictionary = invasion_manager.get_barrier_state()
	var head_lines: Array[String] = []
	if not bool(state.get("available", false)):
		head_lines.append("尚未建造神域结界。请先建造主神殿、飞升台与演武场后建造神域结界。")
	else:
		head_lines.append("%s Lv.%d ｜ 耐久 %d/%d（%d 段 × %d）｜ 伤害减免 %.0f%% ｜ 魔气暴露倍率 ×%.2f" % [
			str(state.get("name", "神域结界")), int(state.get("level", 0)),
			int(state.get("current_hp", 0)), int(state.get("max_hp", 0)),
			int(state.get("segments", 3)), int(state.get("segment_hp", 0)),
			float(state.get("damage_reduction", 0.0)) * 100.0,
			float(state.get("corruption_exposure_multiplier", 1.0)),
		])
	var installed: Array = state.get("installed", []) if typeof(state.get("installed", [])) == TYPE_ARRAY else []
	var installed_names: Array[String] = []
	for raw in installed:
		if typeof(raw) == TYPE_DICTIONARY:
			installed_names.append(str(raw.get("name", "")))
	var installed_line: String = "嵌槽 %d/%d ｜ 已嵌入：%s%s" % [
		installed.size(), int(state.get("sockets", 2)),
		"、".join(installed_names) if not installed_names.is_empty() else "无",
		" ｜ 结界已损坏，重试防守前会修复" if bool(state.get("broken", false)) else "",
	]
	var campaigns: Array[Dictionary] = []
	for raw in invasion_manager.get_all_campaigns():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var campaign: Dictionary = raw
		var campaign_id: String = str(campaign.get("id", ""))
		var campaign_state: String = str(campaign.get("state", "locked"))
		var state_cn: String = {
			"locked": "未解锁", "warning": "预警", "preparation": "备战中",
			"in_progress": "防守进行中", "victory": "已胜利", "defeat": "防守失败", "recovery": "恢复状态",
		}.get(campaign_state, "待定")
		var lines: Array[String] = []
		lines.append("【%s】 ｜ 状态：%s ｜ 尝试 %d ｜ 胜利 %d ｜ 失败 %d" % [
			str(campaign.get("name", "入侵战役")), state_cn, int(campaign.get("attempts", 0)),
			int(campaign.get("victories", 0)), int(campaign.get("defeats", 0)),
		])
		lines.append(str(campaign.get("description", "")))
		if campaign_state == "locked":
			lines.append("解锁条件：%s" % _campaign_trigger_text(campaign_id))
		if campaign_state == "warning":
			lines.append("预警已出现（不会强制倒计时）。请先进入备战、调整编队后开始防守；玩家只能观看，不可操控战斗。")
		if campaign_state in ["defeat", "recovery"]:
			var reason: String = str(campaign.get("last_failure_reason", ""))
			if reason != "":
				lines.append("失败原因：" + reason)
			var analysis: Dictionary = campaign.get("last_analysis", {}) if typeof(campaign.get("last_analysis", {})) == TYPE_DICTIONARY else {}
			if not analysis.is_empty():
				lines.append("战报：结界 %d/%d ｜ 已出波次 %d/%d ｜ 飞升者负伤（非死亡），已进入恢复。" % [
					int(analysis.get("barrier_hp", 0)), int(analysis.get("barrier_max_hp", 0)),
					int(analysis.get("waves_spawned", 0)), int(analysis.get("waves_total", 0)),
				])
		if campaign_state == "victory":
			lines.append("首次通关奖励：信仰 +%d ｜ 首次通关时辰 %d" % [
				int(campaign.get("reward_faith", 0)), int(campaign.get("first_clear_tick", -1)),
			])
		var fallen: Dictionary = campaign.get("fallen_return", {}) if typeof(campaign.get("fallen_return", {})) == TYPE_DICTIONARY else {}
		if not fallen.is_empty():
			lines.append("特殊事件：%s 以【故人归来】姿态出现（原世界 %s / 人物 %s）。" % [
				str(fallen.get("name", "")), _world_name(str(fallen.get("world_id", ""))),
				_character_name(str(fallen.get("world_id", "")), str(fallen.get("character_id", ""))),
			])
			var story: Dictionary = fallen.get("story", {}) if typeof(fallen.get("story", {})) == TYPE_DICTIONARY else {}
			var paragraphs = story.get("paragraphs", [])
			if typeof(paragraphs) == TYPE_ARRAY:
				for paragraph in paragraphs:
					lines.append("  " + str(paragraph))
		if str(campaign.get("fallen_outcome", "")) != "":
			lines.append("故人归来结算：%s" % str(campaign.get("fallen_outcome", "")))
		var last_result: Dictionary = campaign.get("last_result", {}) if typeof(campaign.get("last_result", {})) == TYPE_DICTIONARY else {}
		var ascended_rows: Array = last_result.get("ascended", []) if typeof(last_result.get("ascended", [])) == TYPE_ARRAY else []
		for raw_ascended in ascended_rows:
			if typeof(raw_ascended) == TYPE_DICTIONARY:
				lines.append("  · %s：生命 %d/%d ｜ 伤情 %s%s" % [
					str(raw_ascended.get("name", "")), int(raw_ascended.get("hp", 0)),
					int(raw_ascended.get("max_hp", 0)),
					{"healthy":"健康","injured":"受伤","recovering":"恢复中"}.get(str(raw_ascended.get("injury_state", "healthy")), "健康"),
					" ｜ 护命触发（剩 %d 次）" % int(raw_ascended.get("life_guard_charges_left", 0))
						if bool(raw_ascended.get("life_guard_triggered", false)) else "",
				])
		var actions: Array[Dictionary] = []
		match campaign_state:
			"locked":
				actions.append({"kind": "locked", "label": "尚未解锁", "enabled": false})
			"warning":
				actions.append({"kind": "prepare", "label": "进入备战", "enabled": true})
			"preparation":
				actions.append({"kind": "start", "label": "开始防守（观看）", "enabled": true})
			"in_progress":
				actions.append({"kind": "watch", "label": "继续观战", "enabled": true})
			"defeat":
				actions.append({"kind": "ack", "label": "进入恢复", "enabled": true})
				actions.append({"kind": "retry", "label": "修复并重新挑战", "enabled": true})
			"recovery":
				actions.append({"kind": "retry", "label": "调整完成 · 重新挑战", "enabled": true})
			"victory":
				actions.append({"kind": "locked", "label": "已守住", "enabled": false})
		if campaign_state in ["preparation", "warning", "defeat", "recovery"]:
			actions.append({"kind": "formation", "label": "调整编队", "enabled": true})
		campaigns.append({"id": campaign_id, "state": campaign_state, "text": "\n".join(lines), "actions": actions})
	var fallen_lines: Array[String] = []
	for raw in invasion_manager.get_fallen_return_records():
		if typeof(raw) == TYPE_DICTIONARY:
			fallen_lines.append("%s ｜ 原世界 %s / 人物 %s ｜ 结果：%s ｜ 时辰 %d" % [
				str(raw.get("name", "")), _world_name(str(raw.get("world_id", ""))),
				_character_name(str(raw.get("world_id", "")), str(raw.get("character_id", ""))),
				str(raw.get("outcome", "")), int(raw.get("tick", 0)),
			])
	return {
		"summary": head_lines[0],
		"installed": installed_line if bool(state.get("available", false)) else "",
		"available": bool(state.get("available", false)),
		"campaigns": campaigns,
		"fallen": fallen_lines,
	}

func barrier_action(kind: String, campaign_id: String) -> Dictionary:
	match kind:
		"repair":
			invasion_manager.repair_barrier()
			return {"ok": true, "message": "神域结界已修复。"}
		"prepare":
			var prepared: Dictionary = invasion_manager.begin_preparation(campaign_id)
			return {"ok": bool(prepared.get("ok", false)),
				"message": "已进入备战：%s" % _campaign_name(campaign_id) if bool(prepared.get("ok", false)) else str(prepared.get("reason", "无法备战"))}
		"ack":
			var acknowledged: Dictionary = invasion_manager.acknowledge_defeat(campaign_id)
			return {"ok": bool(acknowledged.get("ok", false)),
				"message": "已进入恢复状态：飞升者将随时间恢复。" if bool(acknowledged.get("ok", false)) else str(acknowledged.get("reason", ""))}
		"start":
			var started: Dictionary = invasion_manager.start_defense(campaign_id)
			return {"ok": bool(started.get("ok", false)),
				"message": "神域防守开始。" if bool(started.get("ok", false)) else "无法开始防守：%s" % str(started.get("reason", "")),
				"battle_id": str(started.get("battle_id", "")), "open_battle": bool(started.get("ok", false))}
		"retry":
			var retried: Dictionary = invasion_manager.repair_and_retry(campaign_id)
			return {"ok": bool(retried.get("ok", false)),
				"message": "结界已修复，重新挑战。" if bool(retried.get("ok", false)) else "无法重新挑战：%s" % str(retried.get("reason", "")),
				"battle_id": str(retried.get("battle_id", "")), "open_battle": bool(retried.get("ok", false))}
		"watch":
			var campaign: Dictionary = invasion_manager.get_campaign(campaign_id)
			return {"ok": true, "message": "", "battle_id": str(campaign.get("active_battle_id", "")), "open_battle": true}
	return {"ok": false, "message": ""}

func _ascended_status_text(ascended: AscendedCharacter) -> String:
	var slot: String = ascension_manager.get_formation_slot(ascended.ascended_id)
	var slot_text: String = {"front":"前卫","mid":"中卫","rear":"后卫"}.get(slot, "未编队")
	var injury: String = "健康"
	if ascended.injury_state == "injured":
		injury = "受伤（还需 %d 时辰 恢复，战斗属性 ×%.1f）" % [
			maxi(0, ascended.injury_until_tick - ascension_manager.get_main_tick()), ascended.get_injury_penalty(),
		]
	elif ascended.injury_state == "recovering":
		injury = "恢复中（还需 %d 时辰，战斗属性 ×%.2f）" % [
			maxi(0, ascended.injury_until_tick - ascension_manager.get_main_tick()), ascended.get_injury_penalty(),
		]
	return "状态：%s ｜ 部署：%s ｜ 编队：%s" % [
		injury, {"idle":"待命","injured":"休养","deployed":"出战","defending":"守卫"}.get(ascended.deployment_state, "待命"), slot_text,
	]

func _count_equipped() -> int:
	var count: int = 0
	for instance in EquipmentManager.get_all_instances():
		if typeof(instance) == TYPE_DICTIONARY and str(instance.get("location", "")) == "equipped":
			count += 1
	return count

func _item_type_label(item_type: String) -> String:
	return {"weapon":"武器","relic":"法宝","seal":"印玺","orb":"宝珠","lotus":"灵莲","bow":"长弓","array":"阵盘","lamp":"灵灯"}.get(item_type, item_type if item_type != "" else "道具")

func _acquisition_source_label(source: String) -> String:
	return {
		"top_secret_realm":"顶级秘境","corrupted_boss":"污染强者战利品","world_purified":"世界净化奖励",
		"special_event":"特殊世界事件","ascension_gift":"宿主飞升携带","host_gift":"宿主主动赠予",
		"宿主主动赠予上界":"宿主主动赠予主神",
	}.get(source, source if source != "" else "其他来源")

func _history_action_label(action: String) -> String:
	return {"acquired":"获得","equipped":"装备","unequipped":"卸下",
		"installed_barrier":"嵌入结界","removed_from_barrier":"移出结界"}.get(action, "流转")

func _passive_effect_text(raw) -> String:
	if typeof(raw) != TYPE_DICTIONARY or (raw as Dictionary).is_empty():
		return "无"
	var names: Dictionary = {
		"attack_multiplier": "攻击", "defense_multiplier": "防御",
		"poison_duration_multiplier": "中毒持续时间", "poison_damage_multiplier": "中毒伤害",
		"barrier_max_hp_multiplier": "结界耐久", "barrier_damage_multiplier": "结界承伤",
		"corruption_exposure_multiplier": "魔气暴露",
	}
	var parts: Array[String] = []
	for key in raw:
		var name: String = str(key)
		var value = raw[key]
		if name in ["basic_attack_pierce", "projectile_pierce"]:
			parts.append("%s额外穿透 %d 个目标" % ["普攻" if name == "basic_attack_pierce" else "投射物", int(value)])
		elif name == "demon_damage_bonus":
			parts.append("对魔族伤害 +%d%%" % int(round(float(value) * 100.0)))
		elif names.has(name) and name.find("multiplier") >= 0:
			parts.append("%s ×%.2f" % [str(names[name]), float(value)])
		else:
			parts.append("附加效果已生效")
	return "、".join(parts) if not parts.is_empty() else "无"

func _summarize_triggers(triggers) -> String:
	if typeof(triggers) != TYPE_ARRAY or (triggers as Array).is_empty():
		return "无主动触发"
	var parts: Array[String] = []
	for raw in triggers:
		if typeof(raw) == TYPE_DICTIONARY:
			parts.append("%s（%s）" % [
				str(raw.get("name", "法器效果")),
				{"battle_start":"开战","interval":"定时","on_poison_hit":"施毒命中","lethal":"受到致命伤","barrier_passive":"结界常驻"}.get(raw.get("trigger", ""), "被动"),
			])
	return "、".join(parts)

func _world_name(world_id: String) -> String:
	if world_id == "":
		return "—"
	if world_manager != null:
		var world: WorldInstance = world_manager.get_world(world_id)
		if world != null and world.name != "":
			return world.name
	return "未知世界"

func _character_name(world_id: String, character_id: String) -> String:
	if character_id == "":
		return "—"
	if world_manager != null:
		var world: WorldInstance = world_manager.get_world(world_id)
		if world != null:
			var character: CharacterInstance = world.get_character(character_id)
			if character != null and character.name != "":
				return character.name
	return "未知人物"

func _campaign_name(campaign_id: String) -> String:
	var campaign: Dictionary = invasion_manager.get_campaign(campaign_id)
	var campaign_name: String = str(campaign.get("name", ""))
	if campaign_name != "":
		return campaign_name
	var config: Dictionary = invasion_manager.get_config_campaign(campaign_id)
	campaign_name = str(config.get("name", ""))
	return campaign_name if campaign_name != "" else "入侵战役"

func _campaign_trigger_text(campaign_id: String) -> String:
	var config: Dictionary = invasion_manager.get_config_campaign(campaign_id)
	var trigger: Dictionary = config.get("trigger", {}) if typeof(config.get("trigger", {})) == TYPE_DICTIONARY else {}
	match str(trigger.get("type", "")):
		"first_ascension":
			return "完成首次宿主飞升"
		"campaign_victory":
			var required: String = str(trigger.get("mainline_required", ""))
			var extra: String = ""
			if required != "":
				extra += " 并完成主线「%s」" % _mainline_step_label(required)
			if int(trigger.get("min_discovered_worlds", 0)) > 0:
				extra += " 且发现至少 %d 个世界" % int(trigger.get("min_discovered_worlds", 0))
			var previous_id: String = str(trigger.get("campaign", ""))
			return "击退「%s」%s" % [_campaign_name(previous_id), extra]
	return "满足对应主线与世界探索条件"

func _mainline_step_label(step_id: String) -> String:
	return {
		"repel_void_scout": "击退虚空斥候",
		"complete_second_defense": "完成第二次神域防守",
		"defeat_demon_overlord": "击退天魔统领",
	}.get(step_id, "主线任务")
