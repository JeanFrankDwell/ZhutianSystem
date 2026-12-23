class_name CorruptionEventManager
extends RefCounted
## 污染与竞争宿主联动动态事件（≥9 种）。均由真实世界条件/概率/冷却驱动，
## 结果真实写入关系、人物、污染源、物品与战斗结算；不伪造结果。

const EVENT_TYPES := [
	"both_discover_source",
	"compete_unique_purification_item",
	"former_enemies_cooperate",
	"competitor_asks_player_help",
	"competitor_polluted",
	"corrupted_strong_attacks_hosts",
	"competitor_hides_pollution",
	"joint_purification_success",
	"betrayal_in_crisis",
	"evacuation_assistance",
]

const EVENT_NAMES := {
	"both_discover_source": "双方同时发现污染源",
	"compete_unique_purification_item": "争夺唯一净化物",
	"former_enemies_cooperate": "昔日宿敌暂释前嫌",
	"competitor_asks_player_help": "竞争宿主向玩家宿主求助",
	"competitor_polluted": "竞争宿主遭魔气侵蚀",
	"corrupted_strong_attacks_hosts": "被侵蚀强者袭击诸宿主",
	"competitor_hides_pollution": "竞争宿主隐瞒污染",
	"joint_purification_success": "联手净化成功",
	"betrayal_in_crisis": "危机中的背叛",
	"evacuation_assistance": "撤离互助",
}

static func _state(world: WorldInstance) -> Dictionary:
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	if typeof(cst.get("event_state", null)) != TYPE_DICTIONARY:
		cst["event_state"] = {"cooldowns": {}, "history": [], "last_day": -1}
	return cst["event_state"]

static func _emit(world: WorldInstance, key: String, participants: Array, location_id: String, changes: Dictionary, params: Dictionary, ctx: Dictionary, template = null) -> Dictionary:
	var merged_changes: Dictionary = changes.duplicate(true)
	merged_changes["competition_event_type"] = key
	merged_changes["event_name"] = str(EVENT_NAMES.get(key, key))
	var merged_params: Dictionary = params.duplicate(true)
	merged_params["event_name"] = str(EVENT_NAMES.get(key, key))
	merged_params["world_name"] = world.name
	merged_params["region_name"] = world.get_region_name(location_id)
	var tpl: WorldDefinition = template if template is WorldDefinition else CorruptionManager._resolve_template(world, ctx)
	var ev: Dictionary = CorruptionManager._emit_event(world, "competition_pollution_event", participants, location_id, merged_changes, merged_params, ctx, tpl)
	return ev

static func _alive_competitors(world: WorldInstance) -> Array[CharacterInstance]:
	var out: Array[CharacterInstance] = []
	for c in world.get_competitor_hosts():
		if c != null and c.alive:
			out.append(c)
	return out

static func _active_source(world: WorldInstance, prefer_region: String = "") -> CorruptionSource:
	var list: Array[CorruptionSource] = CorruptionManager.get_active_sources(world)
	if list.is_empty():
		return null
	if prefer_region != "":
		for s in list:
			if s.region_id == prefer_region:
				return s
	return list[0]

static func _find_source_id(world: WorldInstance) -> String:
	var s: CorruptionSource = _active_source(world)
	return s.source_id if s != null else ""

static func _ensure_comp_state(world: WorldInstance) -> void:
	if typeof(world.competition_state) != TYPE_DICTIONARY:
		world.competition_state = {}
	if typeof(world.competition_state.get("cooperations", null)) != TYPE_ARRAY:
		world.competition_state["cooperations"] = []
	if typeof(world.competition_state.get("unique_claims", null)) != TYPE_DICTIONARY:
		world.competition_state["unique_claims"] = {}

static func _record_history(world: WorldInstance, key: String, outcome: String, actors: Array, detail: Dictionary = {}) -> void:
	var es: Dictionary = _state(world)
	var hist: Array = es.get("history", []) if typeof(es.get("history", [])) == TYPE_ARRAY else []
	hist.append({"day": int(world.world_time), "event_type": key, "outcome": outcome, "actors": actors.duplicate(), "detail": detail.duplicate(true)})
	while hist.size() > 100:
		hist.pop_front()
	es["history"] = hist
	es["last_day"] = int(world.world_time)

static func _set_cooldown(world: WorldInstance, key: String, until_day: int) -> void:
	var es: Dictionary = _state(world)
	var cds: Dictionary = es.get("cooldowns", {}) if typeof(es.get("cooldowns", {})) == TYPE_DICTIONARY else {}
	cds[key] = until_day
	es["cooldowns"] = cds

static func _on_cooldown(world: WorldInstance, key: String) -> bool:
	var es: Dictionary = _state(world)
	var cds: Dictionary = es.get("cooldowns", {}) if typeof(es.get("cooldowns", {})) == TYPE_DICTIONARY else {}
	return int(cds.get(key, -1)) > int(world.world_time)

static func on_pollution_tick(world: WorldInstance, template = null, rng: RandomNumberGenerator = null, ctx: Dictionary = {}) -> void:
	if world == null:
		return
	if not world.is_competition_world():
		return
	var comps: Array[CharacterInstance] = _alive_competitors(world)
	if comps.is_empty():
		return
	if str(CorruptionManager.ensure_state(world).get("world_outcome", "")) == "collapsed":
		return
	var r: RandomNumberGenerator = rng if rng != null else world.make_rng()
	var cfg: Dictionary = CorruptionManager.get_config()
	var ecfg: Dictionary = cfg.get("events", {}) if typeof(cfg.get("events", {})) == TYPE_DICTIONARY else {}
	var chance: float = float(ecfg.get("competition_event_chance", 0.45))
	if r.randf() > chance:
		return
	# 候选事件（排除冷却中，按是否有宿主/污染源/被侵蚀强者过滤）
	var candidates: Array = []
	for key in EVENT_TYPES:
		if _on_cooldown(world, key):
			continue
		if key == "competitor_asks_player_help" and world.get_host() == null:
			continue
		if key == "corrupted_strong_attacks_hosts" and _find_corrupted_strong(world) == null:
			continue
		if key == "joint_purification_success" and CorruptionManager.get_active_sources(world).is_empty():
			continue
		if key == "competitor_polluted":
			var polluted_one: bool = false
			for c in comps:
				if c.corruption_stage < 5:
					polluted_one = true
					break
			if not polluted_one:
				continue
		candidates.append(key)
	if candidates.is_empty():
		return
	var start_idx: int = r.randi_range(0, candidates.size() - 1)
	for attempt in range(mini(3, candidates.size())):
		var key2: String = str(candidates[(start_idx + attempt) % candidates.size()])
		var res: Dictionary = trigger_event(world, key2, ctx, {"rng": r, "template": template, "from_tick": true})
		if bool(res.get("ok", false)):
			return

static func _find_corrupted_strong(world: WorldInstance) -> CharacterInstance:
	for s in CorruptionManager.get_active_sources(world):
		if s != null and s.source_type == "corrupted_strong" and s.host_id != "":
			var ch: CharacterInstance = world.get_character(s.host_id)
			if ch != null and ch.alive and not ch.in_battle and ch.corruption_stage >= 3:
				return ch
	return null

static func _pick_competitor(world: WorldInstance, rng: RandomNumberGenerator, exclude: Array = [], prefer_polluted: bool = false) -> CharacterInstance:
	var pool: Array[CharacterInstance] = []
	for c in _alive_competitors(world):
		if exclude.has(c.character_id):
			continue
		if prefer_polluted and c.corruption_stage < 1:
			continue
		pool.append(c)
	if pool.is_empty() and prefer_polluted:
		for c2 in _alive_competitors(world):
			if not exclude.has(c2.character_id) and c2.corruption_stage < 5:
				pool.append(c2)
	if pool.is_empty():
		return null
	return pool[rng.randi_range(0, pool.size() - 1)]

## 统一触发入口（on_pollution_tick 与测试/调试共同使用）。
static func trigger_event(world: WorldInstance, key: String, ctx: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	if world == null or not EVENT_TYPES.has(key):
		return {"ok": false, "reason": "unknown_event"}
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	if str(cst.get("world_outcome", "")) == "collapsed":
		return {"ok": false, "reason": "collapsed"}
	var rng: RandomNumberGenerator = options.get("rng", null) if options.get("rng", null) is RandomNumberGenerator else world.make_rng()
	var template = options.get("template", null)
	var comps: Array[CharacterInstance] = _alive_competitors(world)
	if comps.is_empty():
		return {"ok": false, "reason": "no_competitor"}
	_ensure_comp_state(world)
	var player_host: CharacterInstance = world.get_host()
	if options.has("host_id"):
		var oh: CharacterInstance = world.get_character(str(options["host_id"]))
		if oh != null and oh.alive:
			player_host = oh
	var comp0: CharacterInstance = comps[0]
	var comp1: CharacterInstance = comps[1] if comps.size() > 1 else null
	var res: Dictionary = {}
	match key:
		"both_discover_source":
			res = _ev_both_discover(world, player_host, comp0, rng, ctx, template)
		"compete_unique_purification_item":
			res = _ev_compete_item(world, player_host, comp0, rng, ctx, template)
		"former_enemies_cooperate":
			res = _ev_cooperate(world, player_host, comp0, comp1, rng, ctx, template)
		"competitor_asks_player_help":
			res = _ev_ask_help(world, player_host, comp0, rng, ctx, template)
		"competitor_polluted":
			res = _ev_competitor_polluted(world, comp0, comp1, rng, ctx, template)
		"corrupted_strong_attacks_hosts":
			res = _ev_strong_attacks(world, player_host, comps, rng, ctx, template)
		"competitor_hides_pollution":
			res = _ev_hide_pollution(world, comp0, rng, ctx, template)
		"joint_purification_success":
			res = _ev_joint_purification(world, player_host, comp0, rng, ctx, template)
		"betrayal_in_crisis":
			res = _ev_betrayal(world, player_host, comp0, comp1, rng, ctx, template)
		"evacuation_assistance":
			res = _ev_evacuation_assist(world, player_host, comp0, rng, ctx, template)
		_:
			return {"ok": false, "reason": "unknown_event"}
	if bool(res.get("ok", false)):
		if bool(options.get("from_tick", false)):
			_set_cooldown(world, key, int(world.world_time) + 60)
		_record_history(world, key, str(res.get("outcome", "")), res.get("actors", []), res.get("detail", {}))
	return res

static func _ev_both_discover(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var sources: Array[CorruptionSource] = CorruptionManager.get_active_sources(world)
	if sources.is_empty():
		return {"ok": false, "reason": "no_source"}
	var src: CorruptionSource = sources[rng.randi_range(0, sources.size() - 1)]
	src.discovered = true
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	var disc: Dictionary = cst.get("discovered_sources", {}) if typeof(cst.get("discovered_sources", {})) == TYPE_DICTIONARY else {}
	disc[src.source_id] = true
	cst["discovered_sources"] = disc
	CorruptionManager._touch_region(world, src.region_id, 0.0, src.source_id, true)
	IntelManager.record_source_discovery(world, src)
	var actors: Array = [comp.character_id]
	var parts: Array = [comp.character_id]
	if host != null:
		actors.append(host.character_id)
		parts.append(host.character_id)
		RelationshipManager.apply_directed_delta(world, host.character_id, comp.character_id, {"trust": 4, "familiarity": 6, "hostility": -2}, "", [], [])
		RelationshipManager.apply_directed_delta(world, comp.character_id, host.character_id, {"trust": 4, "familiarity": 6, "hostility": -2}, "", [], [])
	var ev: Dictionary = _emit(world, "both_discover_source", parts, src.region_id, {
		"source_id": src.source_id, "region_id": src.region_id, "outcome": "discovered",
		"discovered_by": actors.duplicate(), "confidence": "suspected", "source": "双方修士目击",
	}, {"competitor_name": comp.name, "host_name": host.name if host != null else "无", "detail": "双方同时发现%s的污染源" % world.get_region_name(src.region_id)}, ctx, template)
	comp.add_memory(int(world.world_time), "competition_pollution_discover", "我与对手同时发现了%s的污染源。" % world.get_region_name(src.region_id), 30, str(ev.get("event_id", "")))
	if host != null:
		host.add_memory(int(world.world_time), "competition_pollution_discover", "我与竞争宿主同时发现了%s的污染源。" % world.get_region_name(src.region_id), 30, str(ev.get("event_id", "")))
	IntelManager.add_known_fact(world, "source_notes", {"kind": "source_discovered", "source_id": src.source_id, "region_id": src.region_id, "text": "双方修士在%s发现污染源" % world.get_region_name(src.region_id), "confidence": "suspected", "source": "修士目击"})
	return {"ok": true, "outcome": "discovered", "event_id": str(ev.get("event_id", "")), "actors": actors, "source_id": src.source_id, "region_id": src.region_id}

static func _ev_compete_item(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var uid: String = "unique_purify_%s" % world.world_id
	var claims: Dictionary = world.competition_state.get("unique_claims", {}) if typeof(world.competition_state.get("unique_claims", {})) == TYPE_DICTIONARY else {}
	if claims.has(uid):
		return {"ok": false, "reason": "already_claimed"}
	var contender: CharacterInstance = host if host != null else comp
	var actors: Array = [comp.character_id, contender.character_id]
	# 修为 + 气运 + 随机决定归属；胜者获得唯一净化物（真实入背包，唯一归属记录）
	var score_comp: float = float(comp.realm) * 10.0 + float(comp.cultivation_progress) * 0.01 + rng.randf_range(0.0, 12.0)
	var score_host: float = float(contender.realm) * 10.0 + float(contender.cultivation_progress) * 0.01 + rng.randf_range(0.0, 12.0) + (2.0 if host != null else 0.0)
	var winner: CharacterInstance = comp if score_comp >= score_host else contender
	var loser: CharacterInstance = contender if winner == comp else comp
	winner.add_item(uid, 1)
	claims[uid] = {
		"unique_item_id": uid, "name": "唯一净化灵物", "claimed_by": winner.character_id,
		"source": "competition_pollution_event", "world_day": int(world.world_time),
		"purification_power": 25.0, "claimed_by_name": winner.name,
	}
	world.competition_state["unique_claims"] = claims
	RelationshipManager.apply_directed_delta(world, winner.character_id, loser.character_id, {"hostility": 12, "familiarity": 8, "respect": 4}, "", [RelationshipManager.TAG_COMPETITOR], [])
	RelationshipManager.apply_directed_delta(world, loser.character_id, winner.character_id, {"hostility": 16, "affection": -6, "familiarity": 8}, "", [RelationshipManager.TAG_COMPETITOR], [])
	var ev: Dictionary = _emit(world, "compete_unique_purification_item", actors, winner.location_id, {
		"unique_item_id": uid, "winner_id": winner.character_id, "loser_id": loser.character_id, "outcome": "competed",
	}, {"competitor_name": comp.name, "host_name": host.name if host != null else "无", "detail": "争夺唯一净化灵物，%s获胜并取得%s" % [winner.name, uid]}, ctx, template)
	winner.add_memory(int(world.world_time), "competition_pollution_item", "我夺得唯一净化灵物。", 30, str(ev.get("event_id", "")))
	loser.add_memory(int(world.world_time), "competition_pollution_item", "唯一净化灵物被%s夺走。" % winner.name, 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": "competed", "winner_id": winner.character_id, "loser_id": loser.character_id, "unique_item_id": uid, "event_id": str(ev.get("event_id", "")), "actors": actors}

static func _ev_cooperate(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, comp1: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var a: CharacterInstance = comp
	var b: CharacterInstance = comp1 if comp1 != null else host
	if b == null or b == a:
		b = host
	if b == null or b == a:
		return {"ok": false, "reason": "need_two_hosts"}
	var src: CorruptionSource = _active_source(world)
	var region_id: String = src.region_id if src != null else a.location_id
	world.competition_state["cooperations"].append({"a": a.character_id, "b": b.character_id, "a_name": a.name, "b_name": b.name, "until_day": int(world.world_time) + 60, "source": "corruption_crisis", "created_day": int(world.world_time)})
	RelationshipManager.apply_directed_delta(world, a.character_id, b.character_id, {"trust": 8, "familiarity": 10, "hostility": -10, "affection": 4}, "", [], [RelationshipManager.TAG_ENEMY])
	RelationshipManager.apply_directed_delta(world, b.character_id, a.character_id, {"trust": 8, "familiarity": 10, "hostility": -10, "affection": 4}, "", [], [RelationshipManager.TAG_ENEMY])
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	cst["cooperation_count"] = int(cst.get("cooperation_count", 0)) + 1
	cst["resistance_strength"] = float(cst.get("resistance_strength", 0.0)) + 4.0
	var ev: Dictionary = _emit(world, "former_enemies_cooperate", [a.character_id, b.character_id], region_id, {
		"outcome": "cooperated", "a_id": a.character_id, "b_id": b.character_id, "cooperation_until": int(world.world_time) + 60,
	}, {"competitor_name": a.name, "host_name": b.name, "detail": "面对天魔污染，%s与%s暂释前嫌联手抗敌" % [a.name, b.name]}, ctx, template)
	a.add_memory(int(world.world_time), "competition_pollution_cooperate", "大敌当前，我与%s暂时联手。" % b.name, 30, str(ev.get("event_id", "")))
	b.add_memory(int(world.world_time), "competition_pollution_cooperate", "大敌当前，我与%s暂时联手。" % a.name, 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": "cooperated", "event_id": str(ev.get("event_id", "")), "actors": [a.character_id, b.character_id], "cooperation_until": int(world.world_time) + 60}

static func _ev_ask_help(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	if host == null or not host.alive:
		return {"ok": false, "reason": "no_player_host"}
	var comp_name: String = comp.name
	var req_text: String = "竞争宿主%s请求协助净化污染" % comp_name
	var request_id: String = "creq_%s_%d" % [world.world_id, world.host_requests.size() + 1]
	world.host_requests.append({"request_id": request_id, "host_id": host.character_id, "from_id": comp.character_id, "request_type": "corruption_help", "text": req_text, "status": "pending", "created_day": int(world.world_time)})
	if not world.system_communications.is_empty() or true:
		world.system_communications.append({"day": int(world.world_time), "speaker": "system", "text": "竞争宿主%s发来求助：共同应对污染。" % comp_name, "kind": "competition_pollution"})
	# 玩家宿主是否答应：高信任/高温柔/高秩序会出手；否则婉拒；这是真实关系结果
	var ctrust: float = float(RelationshipManager.get_record(world, host.character_id, comp.character_id).get("trust", 0))
	var warmth: float = float(host.personality_traits.get("warmth", 0))
	var integrity: float = float(host.personality_traits.get("integrity", 0))
	var will_help: bool = (ctrust + warmth + integrity) > 20.0 or host.corruption_stage >= 2 and ctrust > -10.0
	var outcome: String = "refused"
	var gave_item: bool = false
	if will_help:
		outcome = "helped"
		if host.get_item_count("purification_crystal") > 0:
			host.add_item("purification_crystal", -1)
			comp.add_item("purification_crystal", 1)
			gave_item = true
		RelationshipManager.apply_directed_delta(world, comp.character_id, host.character_id, {"trust": 14, "affection": 8, "hostility": -8}, "", [], [])
		RelationshipManager.apply_directed_delta(world, host.character_id, comp.character_id, {"trust": 6, "familiarity": 6}, "", [], [])
	else:
		RelationshipManager.apply_directed_delta(world, comp.character_id, host.character_id, {"trust": -6, "hostility": 5}, "", [], [])
	# 更新请求状态
	for req in world.host_requests:
		if typeof(req) == TYPE_DICTIONARY and str(req.get("request_id", "")) == request_id:
			req["status"] = outcome
			req["gave_item"] = gave_item
	var ev: Dictionary = _emit(world, "competitor_asks_player_help", [comp.character_id, host.character_id], host.location_id, {
		"outcome": outcome, "request_id": request_id, "gave_purification_item": gave_item, "competitor_id": comp.character_id, "host_id": host.character_id,
	}, {"competitor_name": comp_name, "host_name": host.name, "detail": "%s向%s求助，结果：%s" % [comp_name, host.name, outcome]}, ctx, template)
	host.add_memory(int(world.world_time), "competition_pollution_help", "竞争宿主%s向我求助，我选择了%s。" % [comp_name, outcome], 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": outcome, "event_id": str(ev.get("event_id", "")), "actors": [comp.character_id, host.character_id], "gave_item": gave_item, "request_id": request_id}

static func _ev_competitor_polluted(world: WorldInstance, comp: CharacterInstance, comp1: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var target: CharacterInstance = comp
	if target == null or target.corruption_stage >= 5 or not target.alive:
		target = comp1
	if target == null or target.corruption_stage >= 5 or not target.alive:
		return {"ok": false, "reason": "no_target"}
	var src: CorruptionSource = _active_source(world, target.location_id)
	var src_id: String = src.source_id if src != null else _find_source_id(world)
	var before: float = target.corruption_value
	var apply_res: Dictionary = CharacterCorruption.apply(world, target, rng.randf_range(26.0, 44.0), src_id, ctx)
	if apply_res.is_empty():
		return {"ok": false, "reason": "apply_failed"}
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	cst["competitor_polluted_ids"] = (cst.get("competitor_polluted_ids", []) as Array) + [target.character_id] if typeof(cst.get("competitor_polluted_ids", [])) == TYPE_ARRAY else [target.character_id]
	var ev: Dictionary = _emit(world, "competitor_polluted", [target.character_id], target.location_id, {
		"outcome": "polluted", "competitor_id": target.character_id, "value_before": before,
		"value_after": target.corruption_value, "stage": target.corruption_stage,
	}, {"competitor_name": target.name, "host_name": target.name, "detail": "竞争宿主%s遭魔气侵蚀（%d）" % [target.name, int(round(target.corruption_value))]}, ctx, template)
	target.add_memory(int(world.world_time), "competition_pollution_eroded", "我遭魔气侵蚀，意识开始模糊。", 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": "polluted", "event_id": str(ev.get("event_id", "")), "actors": [target.character_id], "target_id": target.character_id, "corruption_value": target.corruption_value, "stage": target.corruption_stage}

static func _ev_strong_attacks(world: WorldInstance, host: CharacterInstance, comps: Array[CharacterInstance], rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	if not world.active_battle.is_empty():
		return {"ok": false, "reason": "active_battle"}
	var strong: CharacterInstance = _find_corrupted_strong(world)
	if strong == null or strong.in_battle:
		return {"ok": false, "reason": "no_strong"}
	# 目标：玩家宿主（若存在且存活）与竞争宿主，按距离优先，最多 2 名
	var targets: Array[CharacterInstance] = []
	if host != null and host.alive and not host.in_battle and host.character_id != strong.character_id:
		targets.append(host)
	for c in comps:
		if targets.size() >= 2:
			break
		if c != null and c.alive and not c.in_battle and c.character_id != strong.character_id and not targets.has(c):
			targets.append(c)
	if targets.is_empty():
		return {"ok": false, "reason": "no_target"}
	var cm = ctx.get("combat_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	var temp_cm: CombatManager = null
	if cm == null:
		temp_cm = CombatManager.new()
		cm = temp_cm
	var results: Array = []
	var fights: int = 0
	for t in targets:
		if not strong.alive or strong.in_battle or t == null or not t.alive or t.in_battle:
			continue
		if not world.active_battle.is_empty():
			break
		var seed_value: int = rng.randi_range(1, 2000000000)
		var info: Dictionary = cm.start_battle(world, [strong.character_id], [t.character_id], {
			"seed": seed_value, "defer_resolution": false,
			"source": {"type": "corruption_strong_attack", "world_id": world.world_id, "attacker_id": strong.character_id, "target_id": t.character_id},
		})
		fights += 1
		if bool(info.get("ok", false)):
			results.append({"target_id": t.character_id, "target_name": t.name, "battle_id": str(info.get("battle_id", "")), "winner_id": str(info.get("winner_id", "")), "loser_id": str(info.get("loser_id", "")), "battle_outcome": str(info.get("battle_outcome", ""))})
			if not t.alive:
				pass
		else:
			results.append({"target_id": t.character_id, "error": str(info.get("reason", ""))})
	if temp_cm != null:
		temp_cm.free()
	if fights == 0:
		return {"ok": false, "reason": "no_battle"}
	var actors: Array = [strong.character_id]
	for t2 in targets:
		actors.append(t2.character_id)
	var ev: Dictionary = _emit(world, "corrupted_strong_attacks_hosts", actors, strong.location_id, {
		"outcome": "attacked", "attacker_id": strong.character_id, "results": results.duplicate(true),
	}, {"competitor_name": strong.name, "host_name": strong.name, "detail": "被侵蚀的强者%s袭击了多名宿主" % strong.name}, ctx, template)
	return {"ok": true, "outcome": "attacked", "event_id": str(ev.get("event_id", "")), "actors": actors, "results": results, "attacker_id": strong.character_id}

static func _ev_hide_pollution(world: WorldInstance, comp: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var target: CharacterInstance = comp
	if target == null or not target.alive:
		return {"ok": false, "reason": "no_target"}
	if target.corruption_stage <= 0:
		# 可能刻意接近污染源隐瞒轻症
		CharacterCorruption.apply(world, target, 8.0, _find_source_id(world), ctx)
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	var hiders: Array = cst.get("hidden_pollution_by", []) if typeof(cst.get("hidden_pollution_by", [])) == TYPE_ARRAY else []
	if not hiders.has(target.character_id):
		hiders.append(target.character_id)
	cst["hidden_pollution_by"] = hiders
	cst["hidden_pollution_extra_growth"] = 2.0
	var extra: float = float(CorruptionManager.get_config().get("events", {}).get("hidden_pollution_extra_growth", 2.0))
	CorruptionManager.apply_pollution_change(world, extra, "competitor_hides_pollution", ctx, "%s隐瞒污染，污染扩散" % target.name)
	var ev: Dictionary = _emit(world, "competitor_hides_pollution", [target.character_id], target.location_id, {
		"outcome": "hidden", "competitor_id": target.character_id, "extra_growth": extra,
	}, {"competitor_name": target.name, "host_name": target.name, "detail": "竞争宿主%s隐瞒自身污染，导致污染扩散加剧" % target.name}, ctx, template)
	target.add_memory(int(world.world_time), "competition_hide_pollution", "不能让其他宿主知道我已被魔气侵蚀。", 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": "hidden", "event_id": str(ev.get("event_id", "")), "actors": [target.character_id], "extra_growth": extra}

static func _ev_joint_purification(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var src: CorruptionSource = _active_source(world, comp.location_id)
	if src == null:
		src = _active_source(world)
	if src == null:
		return {"ok": false, "reason": "no_source"}
	if host == null:
		host = comp
	if host == null or comp == null or not host.alive or not comp.alive:
		return {"ok": false, "reason": "no_actors"}
	var item_used: int = 0
	if host.get_item_count("purification_crystal") > 0:
		host.add_item("purification_crystal", -1)
		item_used += 1
	if comp.get_item_count("purification_crystal") > 0:
		comp.add_item("purification_crystal", -1)
		item_used += 1
	var trust_sum: float = float(RelationshipManager.get_record(world, host.character_id, comp.character_id).get("trust", 0))
	var chance: float = clampf(0.45 + item_used * 0.18 + (host.realm + comp.realm) * 0.02 + trust_sum / 400.0, 0.05, 0.95)
	if rng.randf() > chance:
		var ev_fail: Dictionary = _emit(world, "joint_purification_success", [comp.character_id, host.character_id], src.region_id, {
			"outcome": "failed", "source_id": src.source_id, "items_used": item_used,
		}, {"competitor_name": comp.name, "host_name": host.name, "detail": "联手净化失败，%s的污染源仍在" % world.get_region_name(src.region_id)}, ctx, template)
		return {"ok": true, "outcome": "failed", "event_id": str(ev_fail.get("event_id", "")), "actors": [comp.character_id, host.character_id], "source_id": src.source_id}
	var seal_res: Dictionary = CorruptionManager.seal_source(world, src.source_id, null, ctx, "joint_purification_success")
	if not bool(seal_res.get("success", false)):
		return {"ok": false, "reason": str(seal_res.get("reason", "seal_failed"))}
	RelationshipManager.apply_directed_delta(world, comp.character_id, host.character_id, {"trust": 14, "affection": 10, "hostility": -12, "familiarity": 10}, "", [], [])
	RelationshipManager.apply_directed_delta(world, host.character_id, comp.character_id, {"trust": 14, "affection": 10, "hostility": -12, "familiarity": 10}, "", [], [])
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	cst["cooperation_count"] = int(cst.get("cooperation_count", 0)) + 2
	cst["joint_resistance_achieved"] = true
	world.competition_state["cooperations"].append({"a": host.character_id, "b": comp.character_id, "a_name": host.name, "b_name": comp.name, "until_day": int(world.world_time) + 120, "source": "joint_purification", "created_day": int(world.world_time)})
	var ev: Dictionary = _emit(world, "joint_purification_success", [comp.character_id, host.character_id], src.region_id, {
		"outcome": "purified_success", "source_id": src.source_id, "items_used": item_used,
		"reduction": float(seal_res.get("reduction", 0.0)), "relation_trust_gain": 14,
	}, {"competitor_name": comp.name, "host_name": host.name, "detail": "%s与%s联手净化了%s的污染源" % [comp.name, host.name, world.get_region_name(src.region_id)]}, ctx, template)
	host.add_memory(int(world.world_time), "joint_purification", "我与%s联手封印了%s的污染源。" % [comp.name, world.get_region_name(src.region_id)], 30, str(ev.get("event_id", "")))
	comp.add_memory(int(world.world_time), "joint_purification", "我与%s联手封印了%s的污染源。" % [host.name, world.get_region_name(src.region_id)], 30, str(ev.get("event_id", "")))
	# 联手净化成功后如条件满足则进入"联合抵抗"结局
	CorruptionManager._evaluate_world_outcome(world, ctx)
	return {"ok": true, "outcome": "purified_success", "event_id": str(ev.get("event_id", "")), "actors": [comp.character_id, host.character_id], "source_id": src.source_id, "reduction": float(seal_res.get("reduction", 0.0)), "items_used": item_used}

static func _ev_betrayal(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, comp1: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	var betrayer: CharacterInstance = comp
	var victim: CharacterInstance = host if host != null else comp1
	if victim == null or victim == betrayer:
		victim = comp1 if comp1 != null and comp1 != betrayer else null
	if victim == null:
		return {"ok": false, "reason": "need_two_hosts"}
	var stolen: Array = []
	# 偷走净化灵晶 / 唯一净化物；若无则抢夺普通资源
	for item_id in ["purification_crystal"]:
		if victim.get_item_count(item_id) > 0:
			victim.add_item(item_id, -1)
			betrayer.add_item(item_id, 1)
			stolen.append(item_id)
	if stolen.is_empty():
		for item_id2 in ["spirit_stone", "healing_pill", "cultivation_pill"]:
			if victim.get_item_count(item_id2) > 0:
				var cnt: int = victim.get_item_count(item_id2)
				victim.add_item(item_id2, -cnt)
				betrayer.add_item(item_id2, cnt)
				stolen.append(item_id2)
				break
	# 移除合作关系并提升敌意
	var coops: Array = world.competition_state.get("cooperations", []) if typeof(world.competition_state.get("cooperations", [])) == TYPE_ARRAY else []
	var new_coops: Array = []
	for co in coops:
		if typeof(co) == TYPE_DICTIONARY:
			var a_id: String = str(co.get("a", ""))
			var b_id: String = str(co.get("b", ""))
			if (a_id == betrayer.character_id and b_id == victim.character_id) or (a_id == victim.character_id and b_id == betrayer.character_id):
				continue
		new_coops.append(co)
	world.competition_state["cooperations"] = new_coops
	RelationshipManager.apply_directed_delta(world, victim.character_id, betrayer.character_id, {"hostility": 18, "trust": -25, "affection": -15}, "", [RelationshipManager.TAG_ENEMY], [RelationshipManager.TAG_COMPETITOR])
	RelationshipManager.apply_directed_delta(world, betrayer.character_id, victim.character_id, {"hostility": 8, "trust": -10}, "", [RelationshipManager.TAG_COMPETITOR], [])
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	cst["cooperation_count"] = maxi(0, int(cst.get("cooperation_count", 0)) - 1)
	cst["resistance_strength"] = maxf(0.0, float(cst.get("resistance_strength", 0.0)) - 3.0)
	var ev: Dictionary = _emit(world, "betrayal_in_crisis", [betrayer.character_id, victim.character_id], betrayer.location_id, {
		"outcome": "betrayed", "betrayer_id": betrayer.character_id, "victim_id": victim.character_id, "stolen": stolen.duplicate(),
	}, {"competitor_name": betrayer.name, "host_name": victim.name, "detail": "危机之中，%s背叛了%s" % [betrayer.name, victim.name]}, ctx, template)
	victim.add_memory(int(world.world_time), "competition_betrayal", "%s在危机中背叛了我。" % betrayer.name, 30, str(ev.get("event_id", "")))
	betrayer.add_memory(int(world.world_time), "competition_betrayal", "危机之中，我选择了背叛%s。" % victim.name, 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": "betrayed", "event_id": str(ev.get("event_id", "")), "actors": [betrayer.character_id, victim.character_id], "betrayer_id": betrayer.character_id, "victim_id": victim.character_id, "stolen": stolen}

static func _ev_evacuation_assist(world: WorldInstance, host: CharacterInstance, comp: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary, template) -> Dictionary:
	if host == null:
		host = comp
	if comp == null or host == null:
		return {"ok": false, "reason": "no_actors"}
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	var regs: Dictionary = cst.get("corrupted_regions", {}) if typeof(cst.get("corrupted_regions", {})) == TYPE_DICTIONARY else {}
	var from_region: String = ""
	for rid in regs.keys():
		if regs[rid] is Dictionary and float((regs[rid] as Dictionary).get("value", 0.0)) >= 30.0:
			from_region = str(rid)
			break
	if from_region == "":
		from_region = comp.location_id
	var safe: String = CorruptionManager._pick_safe_region(world, from_region, regs)
	if safe == "":
		safe = host.location_id
	var moved: Array = []
	for c in [comp]:
		if c.location_id == from_region and c.alive:
			c.location_id = safe
			cst["evacuated_count"] = int(cst.get("evacuated_count", 0)) + 1
			moved.append(c.character_id)
	# 撤离互助：玩家宿主若与竞争宿主关系不太差，提供撤离路线并提升信任
	RelationshipManager.apply_directed_delta(world, comp.character_id, host.character_id, {"trust": 8, "familiarity": 6, "hostility": -4}, "", [], [])
	var ev: Dictionary = _emit(world, "evacuation_assistance", [comp.character_id, host.character_id], safe, {
		"outcome": "evacuated_together", "from_region": from_region, "to_region": safe, "moved": moved.duplicate(),
	}, {"competitor_name": comp.name, "host_name": host.name, "detail": "%s协助%s撤离污染区域" % [host.name, comp.name]}, ctx, template)
	host.add_memory(int(world.world_time), "competition_evacuation", "我与%s互相协助撤出污染区。" % comp.name, 30, str(ev.get("event_id", "")))
	comp.add_memory(int(world.world_time), "competition_evacuation", "%s协助我撤出污染区。" % host.name, 30, str(ev.get("event_id", "")))
	return {"ok": true, "outcome": "evacuated_together", "event_id": str(ev.get("event_id", "")), "actors": [comp.character_id, host.character_id], "from_region": from_region, "to_region": safe, "moved": moved}
