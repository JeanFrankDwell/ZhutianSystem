class_name WorldInstance
extends RefCounted
## 世界运行时实例：候选世界 / 已连接世界共用。
## 世界状态使用独立标签（world_flags.world_state），为未来竞争世界 / 污染世界 / 六星世界预留。

const CONNECTION_CANDIDATE := "candidate"
const CONNECTION_CONNECTED := "connected"

const INTERACTION_OBSERVING := "observing"
const INTERACTION_INTERACTIVE := "interactive"

# 世界状态标签（0.6：normal 可游玩；0.7：竞争/污染通过独立标记叠加，world_state 仍保持 normal）
const WORLD_STATE_NORMAL := "normal"
const WORLD_STATE_CONTESTED := "contested"
const WORLD_STATE_CORRUPTED := "corrupted"
const WORLD_STATE_COLLAPSED := "collapsed"

# 世界状态标签（0.7 正式启用）
const STATE_TAG_NORMAL := "normal"
const STATE_TAG_COMPETITION := "system_competition"
const STATE_TAG_CORRUPTION := "demon_corruption"
const STATE_TAG_DISASTER := "world_disaster"

var world_id: String = ""
var template_id: String = ""
# 本世界实际采用的修行体系（不同世界可有不同境界阶梯）
var cultivation_path_id: String = "spirit_qi"
var seed: int = 0
var name: String = ""
var stars: int = 1
# 星级配置引用（一至五星固定；升级观测台不改变已生成世界）
var star_config_id: String = ""
# 飞升资格记录（0.7 仅记录，不执行飞升）：{qualified_ids: [], ranks: {cid: rank}, updated_day: int}
var ascension_state: Dictionary = {"qualified_ids": [], "ranks": {}, "updated_day": -1}
# 玩家可见情报隔离层（真实状态保存在 world_flags/corruption_state，不直接暴露给 UI）
var intel_state: Dictionary = {}
# 独立状态标签：{"world_state": "normal", "is_six_star_special": false}
var world_flags: Dictionary = {}
# 世界时间：世界天数（第 1 天 = 1）
var world_time: int = 0
# 连接状态：candidate（候选，不占正式连接名额）/ connected（已连接）
var connection_state: String = CONNECTION_CANDIDATE
# 交互模式：observing（观察型，玩家在主世界）/ interactive（玩家正在该世界内）
var interaction_mode: String = INTERACTION_OBSERVING
var regions: Array = []
var factions: Array = []
# Array[CharacterInstance]
var characters: Array = []:
	set(value):
		characters = value
		_indices_built = false
# 派生索引（不写入存档）：character_id -> CharacterInstance / region_id -> [character_id] / faction_id -> [character_id]
var _char_index: Dictionary = {}
var _region_index: Dictionary = {}
var _faction_index: Dictionary = {}
var _char_order: Dictionary = {}
var _alive_count: int = 0
var _indices_built: bool = false
# 运行时标记（不写入存档）：势力成员/贡献补齐是否已完成；人物归属变化/重建索引时失效
var _factions_initialized: bool = false
# 区域邻接图缓存（区域定义在单个世界生命周期内不变）
var _adjacency_cache: Dictionary = {}
# 当前主要剧情/重大事件核心人物 ID 集合（运行时派生；不写入存档，读档后由模块重新标记）
var _core_ids: Dictionary = {}
# 可选的性能采样计数器（默认关闭，性能测试/分析脚本开启）
var profile_counters_enabled: bool = false
var profile_counters: Dictionary = {}
# 已投放系统实例 ID
var deployed_system_ids: Array = []
var event_history: Array = []
# 天魔污染状态（0.7：CorruptionManager.ensure_state 统一规范化）
var corruption_state: Dictionary = {}
# 世界随机数状态（RandomNumberGenerator.state 的字符串形式，避免 JSON 64 位精度丢失）
var rng_state: String = ""
# 候选宿主人物 ID（从世界真实人物中预选，打开界面不会重新生成）
var candidate_host_ids: Array = []
# 累计信仰贡献（已回流到主世界的信仰）
var faith_contribution: int = 0

# ---- MVP 0.5 世界级状态 ----
# 势力运行时状态：faction_id -> {members, leader_id, resources, reputation, controlled_regions, goals, relations, contributions}
var faction_states: Dictionary = {}
# 动态事件状态：{"cooldowns": {event_type: next_day}, "pair_cooldowns": {key: next_day}, "last_day_events": int}
var dynamic_event_state: Dictionary = {}
# 剧情状态（如《最后一渡》分支结果、后续事件）
var story_state: Dictionary = {}
# 重大人生决策记录：decision_id -> decision dict（含 pending 状态）
var decisions: Dictionary = {}
var decision_order: Array = []
# 系统通讯历史：玩家/宿主/系统消息，{day, speaker, text, kind, ...}
var system_communications: Array = []
# 宿主主动请求（求助、请求物品、请求指导等）
var host_requests: Array = []
# 玩家任务预留/编号等由 QuestManager 管理；这里保留结算序号
var next_decision_seq: int = 0

# ---- MVP 0.6：竞争世界 / 供应商 / 竞争对手系统 / 战斗结算 ----
var competition_tag: String = ""
var suppliers: Dictionary = {}            # supplier_id -> SupplierInstance
var competitor_systems: Dictionary = {}  # system_id -> SystemInstance（独立于玩家系统）
var competitors: Dictionary = {}         # character_id -> {supplier_id, system_id, ...}
var competition_state: Dictionary = {}   # 机缘、唯一物品归属、竞争事件、复仇/合作条件等
# 进行中的战斗状态（由 CombatManager 写入；读档后继续原战斗，不重置）
var active_battle: Dictionary = {}
var battle_history: Array = []
var settled_battle_ids: Array = []
var next_battle_seq: int = 0

## 存档压缩：共享叙事文本/事件详情只保留在 event_history 一处，人物记忆按 event_id 引用。
## 仅当事件仍在保留窗口内时省略重复字段；被淘汰事件保留完整内容，历史不丢失。
static func _compact_character_dict(cd: Dictionary, event_map: Dictionary) -> Dictionary:
	var out: Dictionary = cd
	# 保留兼容镜像 relationships（v4 旧档迁移测试/旧读取方依赖）；它很小，主要收益来自记忆文本按 ID 引用
	# memory_ids 可由 memories / important_memories 重建（避免长期无界重复 ID 列表）
	if out.has("memory_ids"):
		out["memory_ids"] = []
	var mems = out.get("memories", [])
	if typeof(mems) == TYPE_ARRAY:
		var new_mems: Array = []
		for raw in mems:
			if typeof(raw) != TYPE_DICTIONARY:
				new_mems.append(raw)
				continue
			var eid: String = str(raw.get("event_id", ""))
			if eid != "" and event_map.has(eid) and raw.has("text"):
				var m: Dictionary = raw.duplicate()
				m.erase("text")
				m["_text_ref"] = true
				new_mems.append(m)
			else:
				new_mems.append(raw)
		out["memories"] = new_mems
	var imps = out.get("important_memories", [])
	if typeof(imps) == TYPE_ARRAY:
		var new_imps: Array = []
		for raw in imps:
			if typeof(raw) != TYPE_DICTIONARY:
				new_imps.append(raw)
				continue
			var eid2: String = str(raw.get("event_id", ""))
			if eid2 != "" and event_map.has(eid2):
				var imp: Dictionary = raw.duplicate()
				for drop_key in ["text", "event_type", "world_time", "participants", "location_id"]:
					imp.erase(drop_key)
				imp["_event_ref"] = true
				new_imps.append(imp)
			else:
				new_imps.append(raw)
		out["important_memories"] = new_imps
	return out

static func _expand_character_memories(c: CharacterInstance, event_map: Dictionary) -> void:
	var seen_ids: Array = []
	for raw in c.important_memories:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var eid: String = str(raw.get("event_id", ""))
		if eid != "" and event_map.has(eid) and (bool(raw.get("_event_ref", false)) or not raw.has("text")):
			var ev: Dictionary = event_map[eid]
			if not raw.has("text") or str(raw.get("text", "")) == "":
				raw["text"] = str(ev.get("narrative_text", ""))
			if not raw.has("event_type"):
				raw["event_type"] = str(ev.get("event_type", ""))
			if not raw.has("world_time"):
				raw["world_time"] = int(ev.get("world_time", 0))
			if not raw.has("participants"):
				raw["participants"] = (ev.get("participants", []) as Array).duplicate() if typeof(ev.get("participants", [])) == TYPE_ARRAY else []
			if not raw.has("location_id"):
				raw["location_id"] = str(ev.get("location_id", ""))
			raw.erase("_event_ref")
		if eid != "" and not seen_ids.has(eid):
			seen_ids.append(eid)
	for raw2 in c.memories:
		if typeof(raw2) != TYPE_DICTIONARY:
			continue
		var eid2: String = str(raw2.get("event_id", ""))
		if eid2 != "" and event_map.has(eid2) and (bool(raw2.get("_text_ref", false)) or not raw2.has("text")):
			var ev2: Dictionary = event_map[eid2]
			if not raw2.has("text"):
				raw2["text"] = str(ev2.get("narrative_text", ""))
			if not raw2.has("event_type"):
				raw2["event_type"] = str(ev2.get("event_type", ""))
			if not raw2.has("world_time"):
				raw2["world_time"] = int(ev2.get("world_time", 0))
			raw2.erase("_text_ref")
		if eid2 != "" and not seen_ids.has(eid2):
			seen_ids.append(eid2)
	# 重建 memory_ids（保留旧存档已有 ID 顺序，并补全记忆中引用的 ID）
	var rebuilt: Array = []
	for old_id in c.memory_ids:
		var sid: String = str(old_id)
		if sid != "" and not rebuilt.has(sid):
			rebuilt.append(sid)
	for sid2 in seen_ids:
		if not rebuilt.has(sid2):
			rebuilt.append(sid2)
	c.memory_ids = rebuilt

func to_dict() -> Dictionary:
	# 存档优化：事件叙事文本/重要记忆详情按 event_id 引用事件历史中的唯一副本；
	# 已被事件历史上限淘汰的事件则保留完整文本，确保不因性能丢失任何记忆/历史。
	var event_map: Dictionary = {}
	for ev in event_history:
		if typeof(ev) == TYPE_DICTIONARY:
			var eid: String = str(ev.get("event_id", ""))
			if eid != "":
				event_map[eid] = ev
	var chars_data: Array = []
	for c in characters:
		if c is CharacterInstance:
			chars_data.append(_compact_character_dict(c.to_dict(), event_map))
	return {
		"world_id": world_id,
		"template_id": template_id,
		"cultivation_path_id": get_cultivation_path_id(),
		"seed": seed,
		"name": name,
		"stars": stars,
		"star_config_id": star_config_id if star_config_id != "" else StarConfig.id_for(stars),
		"world_flags": world_flags.duplicate(true),
		"ascension_state": ascension_state.duplicate(true),
		"intel_state": intel_state.duplicate(true),
		"world_time": world_time,
		"connection_state": connection_state,
		"interaction_mode": interaction_mode,
		"regions": regions.duplicate(true),
		"factions": factions.duplicate(true),
		"characters": chars_data,
		"deployed_system_ids": deployed_system_ids.duplicate(),
		"event_history": event_history.duplicate(true),
		"corruption_state": corruption_state.duplicate(true),
		"rng_state": rng_state,
		"candidate_host_ids": candidate_host_ids.duplicate(),
		"faith_contribution": faith_contribution,
		"faction_states": faction_states.duplicate(true),
		"dynamic_event_state": dynamic_event_state.duplicate(true),
		"story_state": story_state.duplicate(true),
		"decisions": decisions.duplicate(true),
		"decision_order": decision_order.duplicate(),
		"system_communications": system_communications.duplicate(true),
		"host_requests": host_requests.duplicate(true),
		"next_decision_seq": next_decision_seq,
		# ---- 0.6 ----
		"competition_tag": competition_tag,
		"suppliers": _serialize_suppliers(),
		"competitor_systems": _serialize_competitor_systems(),
		"competitors": competitors.duplicate(true),
		"competition_state": competition_state.duplicate(true),
		"active_battle": active_battle.duplicate(true),
		"battle_history": battle_history.duplicate(true),
		"settled_battle_ids": settled_battle_ids.duplicate(),
		"next_battle_seq": next_battle_seq,
	}

static func from_dict(data: Dictionary) -> WorldInstance:
	var w := WorldInstance.new()
	w.world_id = str(data.get("world_id", ""))
	w.template_id = str(data.get("template_id", ""))
	w.cultivation_path_id = str(data.get("cultivation_path_id", ""))
	w.seed = int(data.get("seed", 0))
	w.name = str(data.get("name", ""))
	w.stars = int(data.get("stars", 1))
	w.star_config_id = str(data.get("star_config_id", ""))
	if w.star_config_id == "":
		w.star_config_id = StarConfig.id_for(w.stars)
	var raw_asc = data.get("ascension_state", {})
	if typeof(raw_asc) == TYPE_DICTIONARY:
		w.ascension_state = raw_asc.duplicate(true)
	var raw_intel = data.get("intel_state", {})
	if typeof(raw_intel) == TYPE_DICTIONARY:
		w.intel_state = raw_intel.duplicate(true)
	var raw_flags = data.get("world_flags", {})
	if typeof(raw_flags) == TYPE_DICTIONARY:
		w.world_flags = raw_flags.duplicate(true)
	if w.cultivation_path_id == "":
		w.cultivation_path_id = str(w.world_flags.get("cultivation_path_id", ""))
	if w.cultivation_path_id == "" or StarConfig.get_cultivation_system(w.cultivation_path_id).is_empty():
		w.cultivation_path_id = StarConfig.get_default_cultivation_system_id()
	w.world_time = int(data.get("world_time", 0))
	w.connection_state = str(data.get("connection_state", CONNECTION_CANDIDATE))
	w.interaction_mode = str(data.get("interaction_mode", INTERACTION_OBSERVING))
	var raw_regions = data.get("regions", [])
	if typeof(raw_regions) == TYPE_ARRAY:
		w.regions = raw_regions.duplicate(true)
	var raw_factions = data.get("factions", [])
	if typeof(raw_factions) == TYPE_ARRAY:
		w.factions = raw_factions.duplicate(true)
	var raw_chars = data.get("characters", [])
	if typeof(raw_chars) == TYPE_ARRAY:
		for entry in raw_chars:
			if typeof(entry) == TYPE_DICTIONARY:
				w.characters.append(CharacterInstance.from_dict(entry))
	var raw_systems = data.get("deployed_system_ids", [])
	if typeof(raw_systems) == TYPE_ARRAY:
		w.deployed_system_ids = raw_systems.duplicate()
	var raw_events = data.get("event_history", [])
	if typeof(raw_events) == TYPE_ARRAY:
		w.event_history = raw_events.duplicate(true)
	# 还原按 event_id 引用的事件文本/重要记忆详情（事件历史中已淘汰的事件本身保存了完整字段）
	var event_map: Dictionary = {}
	for ev in w.event_history:
		if typeof(ev) == TYPE_DICTIONARY:
			var eid: String = str(ev.get("event_id", ""))
			if eid != "":
				event_map[eid] = ev
	for c in w.characters:
		if c is CharacterInstance:
			_expand_character_memories(c, event_map)
	var raw_corruption = data.get("corruption_state", {})
	if typeof(raw_corruption) == TYPE_DICTIONARY:
		w.corruption_state = raw_corruption.duplicate(true)
	w.rng_state = str(data.get("rng_state", ""))
	var raw_candidates = data.get("candidate_host_ids", [])
	if typeof(raw_candidates) == TYPE_ARRAY:
		w.candidate_host_ids = raw_candidates.duplicate()
	w.faith_contribution = int(data.get("faith_contribution", 0))
	w.faction_states = _dict_or_empty(data.get("faction_states", {}))
	w.dynamic_event_state = _dict_or_empty(data.get("dynamic_event_state", {}))
	w.story_state = _dict_or_empty(data.get("story_state", {}))
	w.decisions = _dict_or_empty(data.get("decisions", {}))
	var raw_order = data.get("decision_order", [])
	if typeof(raw_order) == TYPE_ARRAY:
		w.decision_order = raw_order.duplicate()
	var raw_comms = data.get("system_communications", [])
	if typeof(raw_comms) == TYPE_ARRAY:
		w.system_communications = raw_comms.duplicate(true)
	var raw_requests = data.get("host_requests", [])
	if typeof(raw_requests) == TYPE_ARRAY:
		w.host_requests = raw_requests.duplicate(true)
	w.next_decision_seq = int(data.get("next_decision_seq", 0))
	# ---- 0.6 ----
	w.competition_tag = str(data.get("competition_tag", ""))
	var raw_suppliers = data.get("suppliers", {})
	if typeof(raw_suppliers) == TYPE_DICTIONARY:
		for sid in raw_suppliers:
			if typeof(raw_suppliers[sid]) == TYPE_DICTIONARY:
				var sup := SupplierInstance.from_dict(raw_suppliers[sid])
				if sup.supplier_id != "":
					w.suppliers[sup.supplier_id] = sup
	elif typeof(raw_suppliers) == TYPE_ARRAY:
		for raw_sup in raw_suppliers:
			if typeof(raw_sup) == TYPE_DICTIONARY:
				var sup2 := SupplierInstance.from_dict(raw_sup)
				if sup2.supplier_id != "":
					w.suppliers[sup2.supplier_id] = sup2
	var raw_csys = data.get("competitor_systems", {})
	if typeof(raw_csys) == TYPE_DICTIONARY:
		for csid in raw_csys:
			if typeof(raw_csys[csid]) == TYPE_DICTIONARY:
				var cs := SystemInstance.from_dict(raw_csys[csid])
				if cs.system_id != "":
					cs.is_competitor = true
					w.competitor_systems[cs.system_id] = cs
	elif typeof(raw_csys) == TYPE_ARRAY:
		for raw_cs in raw_csys:
			if typeof(raw_cs) == TYPE_DICTIONARY:
				var cs2 := SystemInstance.from_dict(raw_cs)
				if cs2.system_id != "":
					cs2.is_competitor = true
					w.competitor_systems[cs2.system_id] = cs2
	var raw_comp = data.get("competitors", {})
	if typeof(raw_comp) == TYPE_DICTIONARY:
		w.competitors = raw_comp.duplicate(true)
	elif typeof(raw_comp) == TYPE_ARRAY:
		for entry in raw_comp:
			if typeof(entry) == TYPE_DICTIONARY and str(entry.get("character_id", "")) != "":
				w.competitors[str(entry["character_id"])] = entry.duplicate(true)
	w.competition_state = _dict_or_empty(data.get("competition_state", {}))
	w.active_battle = _dict_or_empty(data.get("active_battle", {}))
	var raw_bhist = data.get("battle_history", [])
	if typeof(raw_bhist) == TYPE_ARRAY:
		w.battle_history = raw_bhist.duplicate(true)
	var raw_settled = data.get("settled_battle_ids", [])
	if typeof(raw_settled) == TYPE_ARRAY:
		for bid in raw_settled:
			w.settled_battle_ids.append(str(bid))
	w.next_battle_seq = int(data.get("next_battle_seq", 0))
	w.rebuild_indices()
	RelationshipManager.repair_romances(w)
	return w

static func _dict_or_empty(value) -> Dictionary:
	return value.duplicate(true) if typeof(value) == TYPE_DICTIONARY else {}

func _serialize_suppliers() -> Dictionary:
	var out: Dictionary = {}
	for sid in suppliers:
		var sup = suppliers[sid]
		if sup is SupplierInstance:
			out[str(sid)] = sup.to_dict()
		elif typeof(sup) == TYPE_DICTIONARY:
			out[str(sid)] = sup.duplicate(true)
	return out

func _serialize_competitor_systems() -> Dictionary:
	var out: Dictionary = {}
	for sid in competitor_systems:
		var sys = competitor_systems[sid]
		if sys is SystemInstance:
			out[str(sid)] = sys.to_dict()
		elif typeof(sys) == TYPE_DICTIONARY:
			out[str(sid)] = sys.duplicate(true)
	return out

func is_competition_world() -> bool:
	return competition_tag == "competition" or bool(world_flags.get("competition", false))

func get_suppliers() -> Array:
	var result: Array = []
	for sid in suppliers:
		result.append(suppliers[sid])
	return result

func get_supplier(supplier_id: String) -> SupplierInstance:
	var s = suppliers.get(supplier_id, null)
	return s if s is SupplierInstance else null

func get_competitor_systems() -> Array:
	var result: Array = []
	for sid in competitor_systems:
		result.append(competitor_systems[sid])
	return result

func get_competitor_system(system_id: String) -> SystemInstance:
	var s = competitor_systems.get(system_id, null)
	return s if s is SystemInstance else null

func get_competitor_host_ids() -> Array:
	var result: Array = []
	for c in characters:
		if c is CharacterInstance and c.is_competitor:
			result.append(c.character_id)
	return result

func get_competitor_hosts() -> Array:
	var result: Array = []
	for c in characters:
		if c is CharacterInstance and c.is_competitor:
			result.append(c)
	return result

func get_competitor_info(character_id: String) -> Dictionary:
	var info = competitors.get(character_id, {})
	return info if typeof(info) == TYPE_DICTIONARY else {}

func get_system_for_host(host: CharacterInstance) -> SystemInstance:
	if host == null or host.system_id == "":
		return null
	if competitor_systems.has(host.system_id):
		var cs = competitor_systems[host.system_id]
		return cs if cs is SystemInstance else null
	var info: Dictionary = competitors.get(host.character_id, {})
	if typeof(info) == TYPE_DICTIONARY and str(info.get("system_id", "")) == host.system_id:
		var cs2 = competitor_systems.get(host.system_id, null)
		return cs2 if cs2 is SystemInstance else null
	return null

func get_active_story_core_ids() -> Array:
	var ids: Array = []
	var active = competition_state.get("active_contests", {})
	if typeof(active) == TYPE_DICTIONARY:
		for cid in active:
			var contest = active[cid]
			if typeof(contest) == TYPE_DICTIONARY:
				for key in ["host_id", "other_host_id", "character_id", "target_id"]:
					var v := str(contest.get(key, ""))
					if v != "" and not ids.has(v):
						ids.append(v)
	return ids

# ---------------------------------------------------------------------------
# 派生索引（人物/区域/势力）：不重复保存人物对象，不写入存档
# ---------------------------------------------------------------------------

func rebuild_indices() -> void:
	_char_index.clear()
	_region_index.clear()
	_faction_index.clear()
	_char_order.clear()
	_alive_count = 0
	var order: int = 0
	for c in characters:
		if not (c is CharacterInstance):
			continue
		c._owner_world = self
		_char_index[c.character_id] = c
		_char_order[c.character_id] = order
		order += 1
		if c.alive:
			_alive_count += 1
		_index_add_ordered(_region_index, c.location_id, c.character_id)
		if c.faction_id != "":
			_index_add_ordered(_faction_index, c.faction_id, c.character_id)
	_indices_built = true
	_factions_initialized = false

func _ensure_indices() -> void:
	if not _indices_built or _char_index.size() != characters.size():
		rebuild_indices()

func _index_add(index: Dictionary, key: String, cid: String) -> void:
	if not index.has(key):
		index[key] = []
	var arr: Array = index[key]
	if not arr.has(cid):
		arr.append(cid)

## 按世界人物原始顺序插入，保证区域/势力成员遍历顺序与 characters 数组一致。
func _index_add_ordered(index: Dictionary, key: String, cid: String) -> void:
	if not index.has(key):
		index[key] = []
	var arr: Array = index[key]
	if arr.has(cid):
		return
	var ord: int = int(_char_order.get(cid, 2147483647))
	var pos: int = arr.size()
	for i in range(arr.size()):
		var other_ord: int = int(_char_order.get(str(arr[i]), 2147483647))
		if ord < other_ord:
			pos = i
			break
	arr.insert(pos, cid)

func _index_remove(index: Dictionary, key: String, cid: String) -> void:
	if not index.has(key):
		return
	var arr: Array = index[key]
	arr.erase(cid)
	if arr.is_empty():
		index.erase(key)

func _on_character_location_changed(character, old_loc: String, new_loc: String) -> void:
	if character == null or not _indices_built:
		return
	if not _char_index.has(character.character_id):
		rebuild_indices()
		return
	if old_loc != "":
		_index_remove(_region_index, old_loc, character.character_id)
	_index_add_ordered(_region_index, new_loc, character.character_id)

func _on_character_faction_changed(character, old_fid: String, new_fid: String) -> void:
	if character == null or not _indices_built:
		return
	if not _char_index.has(character.character_id):
		rebuild_indices()
		return
	if old_fid != "":
		_index_remove(_faction_index, old_fid, character.character_id)
	if new_fid != "":
		_index_add_ordered(_faction_index, new_fid, character.character_id)
	_factions_initialized = false

func _on_character_alive_changed(character, old_alive: bool, new_alive: bool) -> void:
	if character == null or not _indices_built or old_alive == new_alive:
		return
	if not _char_index.has(character.character_id):
		rebuild_indices()
		return
	_alive_count += 1 if new_alive else -1
	if _alive_count < 0:
		_alive_count = 0

func get_alive_count() -> int:
	_ensure_indices()
	return _alive_count

## 一致性校验：比较索引与实际人物字段；返回 true 表示索引一致。用于读档/测试/调试。
func validate_indices() -> bool:
	_ensure_indices()
	var seen: Dictionary = {}
	var alive_actual: int = 0
	for c in characters:
		if not (c is CharacterInstance):
			continue
		if seen.has(c.character_id):
			return false
		seen[c.character_id] = true
		if c.alive:
			alive_actual += 1
		if _char_index.get(c.character_id, null) != c:
			return false
		if not _region_index.get(c.location_id, []).has(c.character_id):
			return false
		if c.faction_id != "" and not _faction_index.get(c.faction_id, []).has(c.character_id):
			return false
	if seen.size() != _char_index.size():
		return false
	if alive_actual != _alive_count:
		return false
	for rid in _region_index:
		for cid in _region_index[rid]:
			var rc: CharacterInstance = _char_index.get(str(cid), null)
			if rc == null or rc.location_id != str(rid):
				return false
	for fid in _faction_index:
		for cid in _faction_index[fid]:
			var fc: CharacterInstance = _char_index.get(str(cid), null)
			if fc == null or fc.faction_id != str(fid):
				return false
	return true

func profile_inc(key: String, amount: int = 1) -> void:
	if profile_counters_enabled:
		profile_counters[key] = int(profile_counters.get(key, 0)) + amount

func get_character_index_size() -> int:
	_ensure_indices()
	return _char_index.size()

func get_world_state() -> String:
	return str(world_flags.get("world_state", WORLD_STATE_NORMAL))

## 0.7 组合状态标签：竞争与污染可同时存在，灾变由污染演化派生（不作为独立随机标签）。
func get_world_state_tag() -> String:
	if get_world_state() == WORLD_STATE_COLLAPSED:
		return "collapsed"
	if bool(world_flags.get("world_disaster", false)):
		return STATE_TAG_DISASTER
	if bool(world_flags.get("demon_corruption", false)) or bool(world_flags.get("tianmo_corruption", false)):
		return STATE_TAG_CORRUPTION
	if is_competition_world():
		return STATE_TAG_COMPETITION
	return STATE_TAG_NORMAL

func get_state_tags() -> Array:
	var tags: Array = []
	if get_world_state() == WORLD_STATE_COLLAPSED:
		tags.append("collapsed")
		return tags
	if is_competition_world():
		tags.append(STATE_TAG_COMPETITION)
	if bool(world_flags.get("demon_corruption", false)):
		tags.append(STATE_TAG_CORRUPTION)
	if bool(world_flags.get("world_disaster", false)):
		tags.append(STATE_TAG_DISASTER)
	if tags.is_empty():
		tags.append(STATE_TAG_NORMAL)
	return tags

func is_corrupted_world() -> bool:
	return bool(world_flags.get("demon_corruption", false)) or bool(world_flags.get("tianmo_corruption", false))

func is_disaster_world() -> bool:
	return bool(world_flags.get("world_disaster", false))

func get_star_config() -> Dictionary:
	return StarConfig.get_config(stars)

func get_cultivation_path_id() -> String:
	if cultivation_path_id != "" and not StarConfig.get_cultivation_system(cultivation_path_id).is_empty():
		return cultivation_path_id
	return StarConfig.get_default_cultivation_system_id()

func get_cultivation_system() -> Dictionary:
	return StarConfig.get_cultivation_system(get_cultivation_path_id())

func get_realm_name(realm_index: int) -> String:
	return StarConfig.get_realm_name(realm_index, get_cultivation_path_id())

func get_realm_required_progress(realm_index: int) -> int:
	return StarConfig.get_realm_required_progress(realm_index, get_cultivation_path_id())

func get_realm_limit() -> int:
	return StarConfig.get_realm_limit(stars)

func get_realm_limit_name() -> String:
	return get_realm_name(get_realm_limit())

func get_faith_multiplier() -> float:
	return StarConfig.get_faith_multiplier(stars)

func get_resource_multiplier() -> float:
	return StarConfig.get_resource_multiplier(stars)

func get_ascension_rank() -> String:
	return StarConfig.get_ascension_rank(stars)

## 本阶段：正常/竞争/污染世界均可正式游玩；灾变、沦陷或六星预留世界不可连接。
func is_playable() -> bool:
	return get_world_state() == WORLD_STATE_NORMAL and not bool(world_flags.get("is_six_star_special", false))

func is_candidate() -> bool:
	return connection_state == CONNECTION_CANDIDATE

func is_connected_world() -> bool:
	return connection_state == CONNECTION_CONNECTED

## 区域原型别名映射：跨模板（青云/苍玄/赤渊）使用统一语义区域类型
const REGION_ALIAS_TYPES := {
	"sect_hall": "sect", "town": "town", "village": "village",
	"cultivation_area": "cultivation_area", "secret_realm": "secret_realm",
}

func _get_region_exact(region_id: String) -> Dictionary:
	for region in regions:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("region_id", "")) == region_id:
			return region
	return {}

## 将通用原型 ID（如 secret_realm/cultivation_area）解析为当前模板真实区域 ID；已存在则原样返回。
func resolve_region_id(region_id: String) -> String:
	if region_id == "":
		return ""
	if not _get_region_exact(region_id).is_empty():
		return region_id
	var want: String = str(REGION_ALIAS_TYPES.get(region_id, region_id))
	for region in regions:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("type", "")) == want:
			return str(region.get("region_id", ""))
	return ""

func get_region_by_type(region_type: String) -> String:
	for region in regions:
		if typeof(region) == TYPE_DICTIONARY and str(region.get("type", "")) == region_type:
			return str(region.get("region_id", ""))
	return ""

func is_region_type(region_id: String, region_type: String) -> bool:
	var resolved: String = resolve_region_id(region_id)
	var region: Dictionary = get_region(resolved)
	return str(region.get("type", "")) == region_type

func get_region(region_id: String) -> Dictionary:
	var exact: Dictionary = _get_region_exact(region_id)
	if not exact.is_empty():
		return exact
	var resolved: String = resolve_region_id(region_id)
	if resolved != "" and resolved != region_id:
		return _get_region_exact(resolved)
	return {}

func get_region_index(region_id: String) -> Array:
	_ensure_indices()
	var rid: String = resolve_region_id(region_id)
	return _region_index.get(rid, [])

func get_faction_index(faction_id: String) -> Array:
	_ensure_indices()
	return _faction_index.get(faction_id, [])

func get_region_name(region_id: String) -> String:
	var region: Dictionary = get_region(region_id)
	return str(region.get("name", region_id))

func get_faction_name(faction_id: String) -> String:
	if faction_id == "":
		return "无门派"
	for faction in factions:
		if typeof(faction) == TYPE_DICTIONARY and str(faction.get("faction_id", "")) == faction_id:
			return str(faction.get("name", faction_id))
	return faction_id

func get_character(character_id: String) -> CharacterInstance:
	if character_id == "":
		return null
	profile_inc("get_character_calls")
	_ensure_indices()
	var c = _char_index.get(character_id, null)
	if c is CharacterInstance:
		return c
	# 兼容直接改写 characters 数组以外的旧路径：未命中时重建一次（索引失效保护）
	if not _indices_built or _char_index.size() != characters.size():
		rebuild_indices()
		c = _char_index.get(character_id, null)
		if c is CharacterInstance:
			return c
	return null

func get_host() -> CharacterInstance:
	# 玩家宿主：只返回玩家投放系统的宿主，不把竞争宿主当作玩家宿主
	for c in characters:
		if c is CharacterInstance and c.system_id != "" and not c.is_competitor and not c.ascended:
			return c
	return null

func get_characters_in_region(region_id: String, alive_only: bool = true) -> Array[CharacterInstance]:
	var result: Array[CharacterInstance] = []
	profile_inc("get_characters_in_region_calls")
	_ensure_indices()
	var ids: Array = _region_index.get(region_id, [])
	profile_inc("get_characters_in_region_scanned", ids.size())
	for raw_id in ids:
		var c: CharacterInstance = _char_index.get(str(raw_id), null)
		if c != null and (not alive_only or c.alive):
			result.append(c)
	return result

func get_alive_characters_in_region(region_id: String) -> Array[CharacterInstance]:
	return get_characters_in_region(region_id, true)

func get_faction_members(faction_id: String, alive_only: bool = true) -> Array[CharacterInstance]:
	var result: Array[CharacterInstance] = []
	if faction_id == "":
		return result
	profile_inc("get_faction_members_calls")
	_ensure_indices()
	var ids: Array = _faction_index.get(faction_id, [])
	for raw_id in ids:
		var c: CharacterInstance = _char_index.get(str(raw_id), null)
		if c != null and c.faction_id == faction_id and (not alive_only or c.alive):
			result.append(c)
	return result

func get_alive_characters() -> Array[CharacterInstance]:
	var result: Array[CharacterInstance] = []
	for c in characters:
		if c is CharacterInstance and c.alive:
			result.append(c)
	return result

func set_rng_state_from(rng: RandomNumberGenerator) -> void:
	rng_state = str(rng.state)

func make_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	if rng_state != "" and rng_state.is_valid_int():
		rng.state = int(rng_state)
	else:
		rng.seed = seed
	return rng

# 以本次投放为起点。保留宿主见闻，避免后台人物的日常记录冲掉关键经历。
func focus_host() -> CharacterInstance:
	var c := get_character(str(world_flags.get("focus_host", "")))
	if c != null and c.system_id != "" and not c.is_competitor and not c.ascended:
		return c
	return get_host()

func journey_events(host: CharacterInstance) -> Array:
	if host == null:
		return []
	var log_key := "journey_" + host.character_id
	if not world_flags.has(log_key):
		var events := []
		for event in event_history:
			if host.character_id in event.get("participants", []) and int(event.get("world_time", 0)) >= host.system_bind_day:
				events.append(event)
		world_flags[log_key] = events.slice(-120)
	return world_flags[log_key]

func remember_encounter(event: Dictionary) -> void:
	for id in event.participants:
		var c := get_character(str(id))
		if c == null or c.system_id == "" or c.is_competitor or c.ascended:
			continue
		var events := journey_events(c)
		if events.is_empty() or events.back().event_id != event.event_id:
			events.append(event)
		if events.size() > 120:
			events.pop_front()
		var key := "met_" + c.character_id
		if not world_flags.has(key):
			world_flags[key] = []
		for other in event.participants:
			if other != id and not other in world_flags[key] and get_character(str(other)) != null:
				world_flags[key].append(other)

func known_people() -> Array[CharacterInstance]:
	var people: Array[CharacterInstance] = []
	var hero := focus_host()
	if hero == null:
		return people
	people.append(hero)
	var ids: Array = world_flags.get("met_" + hero.character_id, []).duplicate()
	for ev in journey_events(hero):
		for id in ev.get("participants", []):
			if not id in ids:
				ids.append(id)
	for id in ids:
		var c := get_character(str(id))
		if c != null and c != hero:
			people.append(c)
	return people

func seen_region(id: String) -> bool:
	var hero := focus_host()
	return hero != null and (id == hero.location_id or id in hero.visited_regions)

# 旧存档和模型输出都可能含内部枚举。只格式化展示字符串，不修改数据。
static var _codes := RegEx.create_from_string(r"(?<![A-Za-z0-9])[A-Za-z][A-Za-z0-9]*(?:_[A-Za-z0-9]+)+|(?<![A-Za-z])[A-Za-z]{3,}[0-9]*(?![A-Za-z])")
static var _payload := RegEx.create_from_string(r"(?i)\x60{3}|\{[^}]*\}|[\x22'](?:text|reason|name|reply|summary|[a-z_]+_id)[\x22']\s*:|(?:action_id|decision_id|state_changes|character_id|narrative_text|request_id)\s*[:=]")
const WORDS := {"host_cultivation":"潜心修炼","cultivate":"修炼","rest":"休息","host_checkin":"签到","checkin":"签到","special_checkin":"特别签到","realm_breakthrough":"突破境界","battle_result":"交锋","host_encounter":"奇遇","character_meeting":"相识","system_bound":"系统结缘","host_intent":"心声","training":"演练","quest_completed":"任务完成","npc_social":"往来","npc_move":"游历","move":"赶路","interact":"结交","explore":"探索","consult":"请教","use_item":"使用道具","idle":"休整","pursue_goal":"追寻心愿","odd_job":"办差","quest_system":"任务系统","checkin_system":"签到系统","cultivation_system":"修炼系统","spirit_stone":"灵石","healing_pill":"疗伤丹","cultivation_pill":"修为丹","active":"进行中","completed":"已完成","failed":"未达成","expired":"已过期","rewarded":"已领奖","normal":"平稳","unknown":"尚未查明","sword":"剑修","body":"体修","mage":"法修","poison":"毒修","demon_qi":"魔气侵蚀","demon_berserk":"魔化狂暴","demon_possession":"天魔附体","settlement_tick":"魔气蔓延","tick":"时辰","child":"少年","youth":"青年","adult":"壮年","middle":"中年","elder":"暮年","friend":"友人","enemy":"仇敌","rival":"宿敌","master":"师父","disciple":"弟子","spar":"切磋","victory":"获胜","defeat":"落败","retreat":"撤离","true":"是","false":"否","null":"暂无","system":"系统","host":"宿主","npc":"修士","hero":"宿主","bravery":"勇气","discipline":"自律","integrity":"正直","ambition":"抱负","warmth":"亲和","system_reliance":"系统依赖","trust":"信任","hostility":"敌意","affection":"好感","reputation":"声望","health":"健康","cultivation":"修为","cultivation_progress":"修为进度","realm":"境界","training_arena":"神庭演武场","divine_barrier":"神域结界","ascension_platform":"飞升台","celestial_treasury":"神庭宝库","main_temple":"主神殿","system_lab":"系统研究院","projection_gate":"诸天投射门","observatory":"诸天观测台","faith_furnace":"信仰熔炉"}

static func contains_payload(text:String) -> bool:
	return _payload.search(text)!=null or text.strip_edges().begins_with("{")

static func clean_ui(text:String) -> String:
	if contains_payload(text): return "这段记录尚未整理完毕。"
	var result:=""
	var start:=0
	for hit in _codes.search_all(text):
		var code:=hit.get_string()
		var readable:=code
		if WORDS.has(code.to_lower()):
			readable=WORDS[code.to_lower()]
		elif code.begins_with("char_") or code.begins_with("npc_"):
			readable="一位修士"
		elif code.begins_with("region_"):
			readable="一处未名之地"
		elif code.begins_with("faction_"):
			readable="一方势力"
		elif "_" in code:
			var skill:=SkillDefinition.get_skill(code)
			readable=str(skill.get("name","未详"))
		elif code==code.to_lower() and code.length()>=3:
			readable="未详"
		result+=text.substr(start,hit.get_start()-start)+readable
		start=hit.get_end()
	return result+text.substr(start)

func story_text(event: Dictionary) -> String:
	var text := str(event.get("ai_narrative", "")).strip_edges()
	if text.is_empty() or contains_payload(text) or text.begins_with("{") or text.begins_with("[{") or "action_id" in text or "decision_id" in text:
		text = str(event.get("narrative_text", ""))
	if event.event_type == "quest_completed" and not "信仰" in text and int(event.state_changes.get("faith_reward", 0)) > 0:
		text += "  ·  神域信仰 +%d" % int(event.state_changes.faith_reward)
	return display_text(text)

func display_text(text: String) -> String:
	# 兼容旧摘要与简报，只在呈现时解析标识。
	var stages := {"child":"少年","youth":"青年","adult":"壮年","middle":"中年","elder":"暮年"}
	for stage in stages:
		text = text.replace("（%s）" % stage, "（%s）" % stages[stage])
	if "_" in text:
		for c in characters:
			if c.character_id != "" and c.character_id in text:
				text = text.replace(c.character_id,c.name)
		for faction in factions:
			if faction.get("faction_id","") != "":
				text = text.replace(faction.faction_id,faction.name)
	for r in regions:
		text = text.replace(str(r.region_id), str(r.name))
	for alias in REGION_ALIAS_TYPES:
		if alias in text:
			text = text.replace(alias,get_region_name(alias))
	return clean_ui(text)

# 旧存档的五处地标沿用原坐标，向外拓展时占用相邻空格。
const ATLAS_SIZE := Vector2i(9, 6)

static func map_cell(region: Dictionary) -> Vector2i:
	if region.has("atlas_cell"):
		return Vector2i(int(region.atlas_cell.x), int(region.atlas_cell.y))
	var pos: Dictionary = region.get("position", {})
	var x := int(pos.get("x", 2))
	var y := int(pos.get("y", 2))
	return Vector2i(3 if x < 2 else (5 if x > 2 else 4), 1 if y < 2 else (3 if y >= 4 else 2))

func grow_frontier(hero: CharacterInstance) -> String:
	if regions.size() >= ATLAS_SIZE.x * ATLAS_SIZE.y:
		return ""
	var occupied := {}
	for r in regions:
		occupied[map_cell(r)] = r
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/frontier/%d" % [seed, regions.size()])
	var origins := [hero.location_id]
	for rid in hero.visited_regions:
		if rid != hero.location_id:
			origins.append(rid)
	for rid in origins:
		var origin := get_region(rid)
		if origin.is_empty():
			continue
		var options := []
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var cell: Vector2i = map_cell(origin) + direction
			if Rect2i(Vector2i.ZERO, ATLAS_SIZE).has_point(cell) and not occupied.has(cell):
				options.append(cell)
		if options.is_empty():
			continue
		var at: Vector2i = options[rng.randi_range(0, options.size()-1)]
		var id := "trail_%02d" % (at.y * ATLAS_SIZE.x + at.x)
		var roots: Array = {
			"chiyuan_world":["余烬","熔沙","夜灯","断焰","玄铁","赤霜","沉星","焦土"],
			"cangxuan_world":["飞沙","龙泉","鸣石","金帐","白狼","流霞","月牙","落日"]
		}.get(template_id, ["听松","流萤","寒潭","千竹","白鹿","栖霞","望仙","落梅"])
		var sites := [
			["村","village","几缕炊烟升起，山民在此歇脚。",0.04],
			["渡","town","渡船停靠的集市，常有行商往来。",0.06],
			["观","sect","石阶尽头传来钟声，道人在此传法。",0.12],
			["泉","cultivation_area","地下灵泉涌出，适合打坐吐纳。",0.22],
			["洞天","secret_realm","古阵时隐时现，深处似有遗宝。",0.28],
			["峰","cultivation_area","峰顶云海汇聚，灵气充盈。",0.18],
			["遗府","secret_realm","断壁间残留着古修士的剑痕。",0.25]]
		var n := (at.y * ATLAS_SIZE.x + at.x + absi(seed % 56)) % 56
		var site: Array = sites[n % sites.size()]
		var title: String = roots[int(n / sites.size())] + site[0]
		var links := [rid]
		for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var other: Dictionary = occupied.get(at + d,{})
			if not other.is_empty() and other.region_id != rid and rng.randf() < 0.42:
				links.append(other.region_id)
		for link in links:
			get_region(link).connections.append(id)
		var coords := {"x":at.x, "y":at.y}
		regions.append({"region_id":id,"name":title,"type":site[1],"description":site[2],
			"position":coords,"atlas_cell":coords,"connections":links,"supports_checkin":site[1] != "secret_realm",
			"cultivation_bonus":site[3],"corruption_risk":0.08,"resource_weights":{"spirit_herb":1.0,"spirit_stone":1.0}})
		_adjacency_cache.clear()
		world_flags["last_trail_day"] = world_time
		return id
	return ""
