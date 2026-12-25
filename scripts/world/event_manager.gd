extends Node
## EventManager：领域事件与人物人生记录。
## 结构化事件写入 world.event_history 与人物 memories；叙事文本只由模板生成，
## 不反向修改核心状态（为未来大模型叙事预留 narrative 接口）。
## 挂在主场景 Main 下，节点名 EventManager。

signal event_recorded(event: Dictionary)
signal story_updated()

# 进入人物记忆的重要事件类型
const IMPORTANT_EVENT_TYPES := [
	"world_discovered", "world_connected", "system_researched", "system_bound",
	"host_checkin", "special_checkin", "realm_breakthrough", "character_meeting",
	"quest_completed", "faith_return",
]
const MAX_WORLD_EVENTS := 600
const MAX_MEMORIES := 30

@onready var world_manager: Node = get_node("../WorldManager")

var _next_event_seq: int = 1
# 主世界领域事件（world_id = "main"，例如系统研发完成）
var main_world_events: Array = []

## 新游戏 / 重置。
func reset_state() -> void:
	_next_event_seq = 1
	main_world_events.clear()
	_opening_pending.clear()

func collect_save_state() -> Dictionary:
	return {
		"next_event_seq": _next_event_seq,
		"main_events": main_world_events.duplicate(true),
	}

func restore_state(seq: int, main_events: Array) -> void:
	_opening_pending.clear()
	_next_event_seq = maxi(1, seq)
	main_world_events = main_events.duplicate(true)

## 在指定世界记录一个领域事件。
func record_event(world: WorldInstance, event_type: String, participants: Array, location_id: String, state_changes: Dictionary, narrative_params: Dictionary = {}, template: WorldDefinition = null) -> Dictionary:
	if world == null:
		return {}
	world.profile_inc("record_event_calls")
	var def: WorldDefinition = template if template != null else world_manager.get_world_definition(world)
	var norm_params: Dictionary = _normalize_07_params(world, event_type, participants, location_id, state_changes, narrative_params)
	var event: Dictionary = _build_event(world.world_id, world.world_time, event_type, participants, location_id, state_changes, norm_params, def)
	if event_type == "system_bound" and not participants.is_empty():
		var hero := world.get_character(str(participants[0]))
		if hero != null and not hero.is_competitor:
			event.narrative_text = "【%s】宿主，可愿与我同行？\n%s按住发烫的掌心：“你先告诉我，若我不愿，又会怎样？”\n【系统】那我便等你自己选。绑定后，第一份任务就在你眼前。" % [str(narrative_params.get("system_name", "系统")), hero.name]
			world.system_communications.append({"speaker":"system","text":event.narrative_text,"day":world.world_time,"kind":"binding","event_id":event.event_id,"host_id":hero.character_id})
	world.event_history.append(event)
	world.remember_encounter(event)
	while world.event_history.size() > MAX_WORLD_EVENTS:
		world.event_history.pop_front()
	# 三层记忆（M5.5）：近期 memories / 重要长期 important_memories / 人生摘要 separate
	MemoryManager.record_event_memories(world, event, def)
	event_recorded.emit(event)
	# 重大事件叙事（仅干预型世界且 AI 启用时异步请求；默认规则模式不调用）
	var ai := get_node_or_null("../AIServiceClient")
	if ai != null and ai.can_use_ai_in_world(world):
		for id in participants:
			var actor := world.get_character(str(id))
			if actor == null or actor.system_id == "" or actor.is_competitor:
				continue
			var important := event_type in ["realm_breakthrough","apprenticeship","battle_finished","battle_result","character_death","special_checkin","host_encounter","host_peak_realm","battle_aftermath","peak_hunt","romance"]
			var last := int(world.world_flags.get("last_scene_" + actor.character_id, -10))
			if event_type not in ["system_bound","battle_result"] and (ai.get_config().provider == "openai_direct" or ai.should_use_ai_for_event(world,event_type,MemoryManager._importance_for(event_type))) and (important or ((event_type in ["character_meeting","host_move","quest_completed","host_intent","npc_encounter"] or MemoryManager._importance_for(event_type) >= 50) and world.world_time - last >= 2)):
				if ai.request_narrative(world, event).get("queued", false):
					world.world_flags["last_scene_" + actor.character_id] = world.world_time
			break
	return event

## 记录主世界领域事件（不隶属于任何已连接世界，例如系统研发完成）。
func record_main_event(event_type: String, participants: Array, state_changes: Dictionary, narrative_params: Dictionary = {}, template: WorldDefinition = null) -> Dictionary:
	var def: WorldDefinition = template if template != null else world_manager.get_default_definition()
	var event: Dictionary = _build_event("main", 0, event_type, participants, "", state_changes, narrative_params, def)
	main_world_events.append(event)
	while main_world_events.size() > MAX_WORLD_EVENTS:
		main_world_events.pop_front()
	event_recorded.emit(event)
	return event

func _build_event(world_id: String, world_time: int, event_type: String, participants: Array, location_id: String, state_changes: Dictionary, narrative_params: Dictionary, def: WorldDefinition) -> Dictionary:
	var event_id: String = "evt_%06d" % _next_event_seq
	_next_event_seq += 1
	var narrative: String = _format_narrative(def, event_type, narrative_params)
	return {
		"event_id": event_id,
		"world_id": world_id,
		"world_time": world_time,
		"event_type": event_type,
		"participants": participants.duplicate(),
		"location_id": location_id,
		"state_changes": state_changes.duplicate(true),
		"narrative_text": narrative,
	}

## 模板化叙事文本（只读参数，不修改状态）。
func _format_narrative(def: WorldDefinition, event_type: String, params: Dictionary) -> String:
	# MVP 0.8：允许调用方（如飞升/入侵模块）提供基于真实数据的完整叙事文本
	if params.has("_narrative") and str(params.get("_narrative", "")) != "":
		return str(params.get("_narrative", ""))
	var template_text: String = ""
	if def != null:
		template_text = def.get_event_template(event_type)
	if template_text == "":
		var who := str(params.get("host_name", params.get("character_name", "旅人")))
		return "%s记下了这一天的见闻。" % who
	# 自定义占位符替换：仅替换存在的参数，避免 String.format 遇到未提供键时报错
	var re := RegEx.new()
	re.compile("\\{([a-zA-Z0-9_]+)\\}")
	var out: String = ""
	var cursor: int = 0
	for m in re.search_all(template_text):
		out += template_text.substr(cursor, m.get_start() - cursor)
		var key: String = m.get_string(1)
		# 缺失参数不得把占位符暴露给玩家（正常由 _normalize_07_params 或调用方提供）
		out += str(params.get(key, ""))
		cursor = m.get_end()
	out += template_text.substr(cursor)
	return out

func _char_name_by_id(world: WorldInstance, cid: String) -> String:
	if world == null or cid == "":
		return ""
	var c: CharacterInstance = world.get_character(cid)
	return c.name if c != null else cid

func _first_participant_name(world: WorldInstance, participants: Array) -> String:
	for raw in participants:
		var n: String = _char_name_by_id(world, str(raw))
		if n != "":
			return n
	return ""

## MVP 0.7：补齐腐化/故事/神器/竞争污染事件叙事参数（仅影响展示文本，不改状态）。
func _normalize_07_params(world: WorldInstance, event_type: String, participants: Array, location_id: String, changes: Dictionary, raw_params: Dictionary) -> Dictionary:
	var p: Dictionary = raw_params.duplicate(true) if typeof(raw_params) == TYPE_DICTIONARY else {}
	if world == null:
		return p
	if not p.has("world_name"):
		p["world_name"] = world.name
	if not p.has("region_name"):
		p["region_name"] = world.get_region_name(location_id) if location_id != "" else ""
	var host: CharacterInstance = world.get_host()
	var first_name: String = _first_participant_name(world, participants)
	match event_type:
		"faction_task_completed":
			if not p.has("character_name"):
				p["character_name"] = first_name if first_name != "" else str(changes.get("character_name", "修士"))
			if not p.has("faction_name"):
				var fid_t: String = str(changes.get("faction_id", ""))
				p["faction_name"] = world.get_faction_name(fid_t) if fid_t != "" else str(p.get("faction_name", "势力"))
			if not p.has("contribution"):
				p["contribution"] = int(changes.get("contribution", p.get("contribution", 0)))
		"host_corruption_warning":
			if not p.has("host_name"):
				p["host_name"] = first_name if first_name != "" else (host.name if host != null else "宿主")
			if not p.has("value"):
				p["value"] = int(round(float(changes.get("value", p.get("value", 0.0)))))
			if not p.has("warning"):
				p["warning"] = "行为可能出现偏差，可能拒绝主神建议；请尽快安排净化或压制。"
		"purification_quest":
			if not p.has("host_name"):
				p["host_name"] = first_name if first_name != "" else (host.name if host != null else "宿主")
			if not p.has("value"):
				var hv: float = host.corruption_value if host != null else 0.0
				if first_name != "" and participants.size() > 0:
					var c0: CharacterInstance = world.get_character(str(participants[0]))
					if c0 != null:
						hv = c0.corruption_value
				p["value"] = int(round(hv))
		"host_fallen":
			if not p.has("host_name"):
				p["host_name"] = first_name if first_name != "" else (host.name if host != null else "宿主")
		"host_purified":
			if not p.has("host_name"):
				p["host_name"] = first_name if first_name != "" else (host.name if host != null else "宿主")
			if not p.has("value"):
				p["value"] = int(round(float(changes.get("after", changes.get("value", 0.0)))))
		"corruption_stage_changed":
			if not p.has("stage_name"):
				p["stage_name"] = CorruptionManager.stage_name(int(changes.get("stage", changes.get("new_stage", 0))))
			if not p.has("value"):
				p["value"] = int(round(float(changes.get("value", changes.get("after", 0.0)))))
			if not p.has("reason"):
				p["reason"] = str(changes.get("reason", "污染变化"))
		"corruption_source_sealed":
			if not p.has("actor_name"):
				p["actor_name"] = first_name if first_name != "" else str(changes.get("actor_name", "义士"))
			if not p.has("source_name"):
				var stype: String = str(changes.get("source_type", "demon_rift"))
				var sdef: Dictionary = CorruptionManager.get_config().get("source_defs", {}).get(stype, {})
				p["source_name"] = str(sdef.get("name", stype))
			if not p.has("reduction"):
				p["reduction"] = int(round(float(changes.get("reduction", 0.0))))
		"corruption_purified":
			p["region_name"] = world.get_region_name(location_id) if location_id != "" else str(p.get("region_name", ""))
		"corruption_spread":
			if not p.has("amount"):
				p["amount"] = int(round(float(changes.get("delta", changes.get("amount", 0.0)))))
		"corruption_auto_response":
			if not p.has("character_name"):
				p["character_name"] = first_name if first_name != "" else "修士"
			if not p.has("response_label"):
				p["response_label"] = str(changes.get("response_label", changes.get("action_label", changes.get("action", "采取行动"))))
		"corruption_character_eroded":
			if not p.has("character_name"):
				p["character_name"] = first_name if first_name != "" else "修士"
			if not p.has("source_name"):
				var c: CharacterInstance = world.get_character(str(participants[0])) if participants.size() > 0 else null
				var diff: float = c.corruption_value if c != null else float(changes.get("value", 0.0))
				p["source_name"] = "天魔污染源"
			if not p.has("value"):
				p["value"] = int(round(float(changes.get("value", changes.get("value_after", 0.0)))))
			if not p.has("stage_name"):
				p["stage_name"] = CharacterCorruption.stage_name(int(changes.get("stage", 0)))
		"world_endings":
			var wo: String = str(changes.get("world_outcome", ""))
			var ho: String = str(changes.get("host_outcome", ""))
			if not p.has("ending_name"):
				p["ending_name"] = str(p.get("world_ending", CorruptionManager.world_ending_name(wo)))
			if not p.has("summary"):
				var summary_parts: Array[String] = []
				if str(p.get("world_ending", "")) != "":
					summary_parts.append("世界结局：%s" % str(p.get("world_ending", "")))
				if str(p.get("host_ending", "")) != "":
					summary_parts.append("宿主结局：%s" % str(p.get("host_ending", "")))
				if str(changes.get("reason", "")) != "":
					summary_parts.append(str(changes.get("reason", "")))
				p["summary"] = "；".join(summary_parts) if not summary_parts.is_empty() else "命运已定"
		"competition_pollution_event", "corruption_pollution_event":
			var event_name: String = str(p.get("event_name", changes.get("event_name", "污染事件")))
			if not p.has("event_name"):
				p["event_name"] = event_name
			if not p.has("actor_name"):
				p["actor_name"] = str(p.get("competitor_name", first_name if first_name != "" else "修士"))
			if not p.has("other_name"):
				if p.has("host_name") and str(p.get("host_name", "")) != str(p.get("actor_name", "")):
					p["other_name"] = str(p.get("host_name", ""))
				elif participants.size() >= 2:
					p["other_name"] = _char_name_by_id(world, str(participants[1]))
				else:
					p["other_name"] = str(p.get("host_name", "另一名宿主"))
			if not p.has("action_label"):
				p["action_label"] = event_name
			if not p.has("outcome"):
				var out_raw: String = str(changes.get("outcome", ""))
				var out_map := {"discovered": "发现污染源", "competed": "竞争取得净化物", "cooperated": "暂时合作", "helped": "提供援助", "refused": "拒绝求助", "polluted": "遭到侵蚀", "attacked": "袭击诸宿主", "hidden": "隐瞒污染", "purified_success": "联手净化成功", "failed": "净化失败", "betrayed": "背叛", "evacuated_together": "共同撤离"}
				p["outcome"] = str(out_map.get(out_raw, out_raw if out_raw != "" else "互动"))
		"corruption_combat_phase":
			if not p.has("actor_name"):
				p["actor_name"] = first_name if first_name != "" else "修士"
			if not p.has("phase_name"):
				p["phase_name"] = str(changes.get("phase_name", "天魔之力"))
		"story_master_shadow_started":
			if not p.has("character_name"):
				p["character_name"] = first_name if first_name != "" else (host.name if host != null else "弟子")
			if not p.has("master_name"):
				p["master_name"] = _char_name_by_id(world, str(participants[1])) if participants.size() >= 2 else "师父"
		"story_master_shadow_node":
			var act: int = int(changes.get("act", p.get("act", 1)))
			p["act"] = act
			if not p.has("title"):
				p["title"] = "师父失踪" if act <= 1 else ("宗门异象" if act == 2 else "师父被魔气侵蚀")
			if not p.has("detail"):
				p["detail"] = "师门上下暗流涌动，异常灵气在宗门内外蔓延。" if act != 3 else "师父仍认得弟子，但魔气正在侵蚀他的神智。"
		"story_master_shadow_outcome":
			if not p.has("outcome_name"):
				var okey: String = str(p.get("outcome_label", changes.get("outcome", "结局")))
				var omap := {"master_recovered": "师父获救", "master_partially_purified": "师父被部分净化", "master_sealed": "师父被封印", "master_died": "师父陨落", "master_died_by_abandon": "师父陨落", "host_died": "宿主陨落", "host_abandoned": "放弃救援", "find_item_failed": "寻宝未果", "sect_help_failed": "求援未果", "seal_failed": "封印失败", "fought_master": "与师父一战", "abandoned": "放弃救援", "no_helper_available": "无人可援", "request_refused": "求助被拒"}
				p["outcome_name"] = str(omap.get(okey, okey))
			if not p.has("detail"):
				var mmap := {"recovered": "获救", "partial": "部分净化", "purified": "已净化", "sealed": "被封印", "died": "陨落", "dead": "陨落"}
				var hmap := {"host_alive": "存活", "host_injured": "受伤", "host_dead": "陨落", "host_polluted": "受污染", "host_polluted_more": "污染加深", "host_sealed": "被封印"}
				p["detail"] = "师父结果：%s；宿主结果：%s" % [str(mmap.get(str(changes.get("master_outcome", "")), changes.get("master_outcome", ""))), str(hmap.get(str(changes.get("host_outcome", "")), changes.get("host_outcome", "")))]
		"story_master_shadow_fallback":
			if not p.has("character_name"):
				p["character_name"] = first_name if first_name != "" else (host.name if host != null else "修士")
			if not p.has("detail"):
				p["detail"] = "未发现有效的师徒关系，污染异常转而袭击了当地修士。"
		"artifact_ruin_discovered":
			if not p.has("ruin_name"):
				p["ruin_name"] = "旧神庭遗迹"
	return p

func get_all_events_for_world(world: WorldInstance) -> Array:
	return world.event_history if world != null else []

func request_opening(world: WorldInstance, hero: CharacterInstance) -> void:
	var ai := get_node_or_null("../AIServiceClient")
	if ai == null or hero == null or not ai.can_use_ai_in_world(world) or ai.get_config().provider != "openai_direct":
		return
	for ev in world.journey_events(hero):
		if ev.event_type != "system_bound" or ev.has("ai_narrative") or _opening_pending.has(ev.event_id):
			continue
		var res: Dictionary = ai.request_narrative(world, ev)
		if res.get("queued", false):
			_opening_pending[ev.event_id] = true
		break

var _opening_pending := {}
