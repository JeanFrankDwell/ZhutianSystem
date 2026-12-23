class_name CorruptionStoryManager
extends RefCounted
## 原创污染剧情《师门魔影》与兜底污染事件。
## 触发：宿主拥有真实师徒关系、师父存活、师父所在区域存在活跃污染源、师父污染达到阈值。
## 四幕：师父失踪 -> 宗门异常 -> 发现师父被污染 -> 宿主自主选择（六种合法选择，真实结果）。
## 若不存在合法师徒关系，提供另一件污染相关事件保证可玩性；不强制玩家宿主拥有师父。

const STORY_ID := "master_shadow"
const FALLBACK_EVENT := "story_master_shadow_fallback"

const CHOICES := [
	"find_purification_item",
	"seek_sect_help",
	"seal_master",
	"fight_master",
	"abandon",
	"request_other_host_help",
]

static func _cfg() -> Dictionary:
	var st: Dictionary = CorruptionManager.get_config().get("story", {})
	return st if typeof(st) == TYPE_DICTIONARY else {}

static func _story_root(world: WorldInstance) -> Dictionary:
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	if typeof(cst.get("story", null)) != TYPE_DICTIONARY:
		cst["story"] = {}
	return cst["story"]

static func get_story(world: WorldInstance) -> Dictionary:
	if world == null:
		return {}
	var root: Dictionary = _story_root(world)
	var st = root.get(STORY_ID, {})
	return (st as Dictionary).duplicate(true) if typeof(st) == TYPE_DICTIONARY else {}

static func is_active(world: WorldInstance) -> bool:
	return bool(get_story(world).get("active", false))

static func _players_host(world: WorldInstance) -> CharacterInstance:
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	return CorruptionManager._tracked_host(world, cst)

static func find_valid_master(world: WorldInstance, host: CharacterInstance) -> CharacterInstance:
	if world == null or host == null or not host.alive:
		return null
	if host.master_id != "":
		var m: CharacterInstance = world.get_character(host.master_id)
		if m != null and m.alive and m.character_id != host.character_id:
			return m
		return null
	# 兼容：关系记录中存在师徒标签/学徒列表
	for cid in host.relationships.keys():
		var cand: CharacterInstance = world.get_character(str(cid))
		if cand == null or not cand.alive or cand.character_id == host.character_id:
			continue
		if cand.apprentices.has(host.character_id):
			return cand
		var rec: Dictionary = RelationshipManager.get_record(world, host.character_id, cand.character_id)
		if typeof(rec.get("relationship_tags", null)) == TYPE_ARRAY and (rec.get("relationship_tags", []) as Array).has("master"):
			return cand
	return null

static func _active_source_in_region(world: WorldInstance, region_id: String) -> CorruptionSource:
	if region_id == "":
		return null
	for s in CorruptionManager.get_active_sources(world):
		if s != null and s.region_id == region_id:
			return s
	# 师父本人可能就是被侵蚀强者污染源
	for s2 in CorruptionManager.get_active_sources(world):
		if s2 != null and s2.source_type == "corrupted_strong" and s2.host_id != "":
			var ch: CharacterInstance = world.get_character(s2.host_id)
			if ch != null and ch.location_id == region_id:
				return s2
	return null

static func can_trigger_master_shadow(world: WorldInstance, host: CharacterInstance = null) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "invalid_world"}
	var h: CharacterInstance = host if host != null else _players_host(world)
	if h == null or not h.alive:
		return {"ok": false, "reason": "no_host"}
	var master: CharacterInstance = find_valid_master(world, h)
	if master == null:
		return {"ok": false, "reason": "no_master"}
	var src: CorruptionSource = _active_source_in_region(world, master.location_id)
	if src == null:
		return {"ok": false, "reason": "no_source_in_master_region"}
	var threshold: float = float(_cfg().get("master_shadow_trigger_value", 20.0))
	if master.corruption_value < threshold:
		return {"ok": false, "reason": "master_below_threshold", "master_id": master.character_id, "value": master.corruption_value, "threshold": threshold}
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	if str(cst.get("world_outcome", "")) == "collapsed":
		return {"ok": false, "reason": "collapsed"}
	return {"ok": true, "reason": "", "host_id": h.character_id, "master_id": master.character_id, "source_id": src.source_id, "region_id": master.location_id}

static func on_pollution_tick(world: WorldInstance, template = null, rng: RandomNumberGenerator = null, ctx: Dictionary = {}) -> void:
	if world == null:
		return
	var r: RandomNumberGenerator = rng if rng != null else world.make_rng()
	var story: Dictionary = get_story(world)
	if story.is_empty():
		var can: Dictionary = can_trigger_master_shadow(world)
		if bool(can.get("ok", false)):
			start_master_shadow(world, ctx)
		else:
			# 兜底：不存在合法师徒关系时，提供另一件污染相关事件保证可玩性
			var host: CharacterInstance = _players_host(world)
			if host != null and host.alive and not bool(_story_root(world).get("fallback_done", false)) and CorruptionManager.is_polluted(world):
				trigger_fallback_event(world, ctx)
		return
	if bool(story.get("active", false)):
		advance_story(world, ctx)

## 开始《师门魔影》第一幕：师父失踪。
static func start_master_shadow(world: WorldInstance, ctx: Dictionary = {}) -> Dictionary:
	var can: Dictionary = can_trigger_master_shadow(world)
	if not bool(can.get("ok", false)):
		return can
	var host: CharacterInstance = world.get_character(str(can["host_id"]))
	var master: CharacterInstance = world.get_character(str(can["master_id"]))
	var root: Dictionary = _story_root(world)
	var story: Dictionary = {
		"story_id": STORY_ID, "title": "师门魔影", "active": true, "stage": 1, "act": 1,
		"host_id": host.character_id, "master_id": master.character_id, "started_day": int(world.world_time),
		"trigger_source_id": str(can["source_id"]), "master_region_id": master.location_id,
		"choices": [], "outcome": "", "master_outcome": "", "host_outcome": "", "competitor_ally_id": "",
		"battle_id": "", "resolved_day": -1, "acts_seen": [1],
	}
	root[STORY_ID] = story
	var ev: Dictionary = CorruptionManager._emit_event(world, "story_master_shadow_started", [host.character_id, master.character_id], master.location_id, {
		"story_id": STORY_ID, "act": 1, "host_id": host.character_id, "master_id": master.character_id,
	}, {"host_name": host.name, "master_name": master.name, "region_name": world.get_region_name(master.location_id)}, ctx, CorruptionManager._resolve_template(world, ctx))
	host.add_memory(int(world.world_time), "master_shadow", "师父%s突然失踪，宗门上下都在找他。" % master.name, 30, str(ev.get("event_id", "")))
	return {"ok": true, "story": story.duplicate(true), "event_id": str(ev.get("event_id", ""))}

## 兼容测试/调试的直接触发入口（强制 = 按现有条件触发，不伪造师徒关系）。
static func try_trigger_master_shadow(world: WorldInstance, ctx: Dictionary = {}, forced: bool = false) -> Dictionary:
	if forced and get_story(world).is_empty():
		return start_master_shadow(world, ctx)
	if get_story(world).is_empty():
		return start_master_shadow(world, ctx)
	return {"ok": false, "reason": "already_started"}

## 推进一幕：1->2（宗门异常）->3（发现师父被污染）->4（宿主自主选择并结算）。
static func advance_story(world: WorldInstance, ctx: Dictionary = {}) -> Dictionary:
	var story: Dictionary = get_story(world)
	if story.is_empty() or not bool(story.get("active", false)):
		return {"ok": false, "reason": "not_active"}
	var host: CharacterInstance = world.get_character(str(story.get("host_id", "")))
	var master: CharacterInstance = world.get_character(str(story.get("master_id", "")))
	if host == null or master == null:
		return {"ok": false, "reason": "missing_actor"}
	var root: Dictionary = _story_root(world)
	var stage: int = int(story.get("stage", 1))
	if stage == 1:
		story["stage"] = 2
		story["act"] = 2
		story["acts_seen"] = (story.get("acts_seen", []) as Array) + [2]
		root[STORY_ID] = story
		var ev2: Dictionary = CorruptionManager._emit_event(world, "story_master_shadow_node", [host.character_id, master.character_id], master.location_id, {
			"story_id": STORY_ID, "act": 2, "stage": 2,
		}, {"host_name": host.name, "master_name": master.name, "region_name": world.get_region_name(master.location_id)}, ctx, CorruptionManager._resolve_template(world, ctx))
		host.add_memory(int(world.world_time), "master_shadow_act2", "宗门近日灵气紊乱，几位师兄弟性情大变。" , 30, str(ev2.get("event_id", "")))
		return {"ok": true, "stage": 2, "event_id": str(ev2.get("event_id", ""))}
	if stage == 2:
		story["stage"] = 3
		story["act"] = 3
		story["acts_seen"] = (story.get("acts_seen", []) as Array) + [3]
		story["discovered_master_corrupted"] = true
		root[STORY_ID] = story
		# 发现真相后更新情报（有限事实）
		IntelManager.add_known_fact(world, "source_notes", {"kind": "master_corrupted", "master_id": master.character_id, "master_name": master.name, "region_id": master.location_id, "text": "师父%s身上有魔气侵蚀的痕迹" % master.name, "confidence": "suspected", "source": "宿主调查"})
		var ev3: Dictionary = CorruptionManager._emit_event(world, "story_master_shadow_node", [host.character_id, master.character_id], master.location_id, {
			"story_id": STORY_ID, "act": 3, "stage": 3, "master_corruption": master.corruption_value,
		}, {"host_name": host.name, "master_name": master.name, "region_name": world.get_region_name(master.location_id)}, ctx, CorruptionManager._resolve_template(world, ctx))
		host.add_memory(int(world.world_time), "master_shadow_act3", "我找到了师父——他被魔气侵蚀了。他还认得我。", 30, str(ev3.get("event_id", "")))
		return {"ok": true, "stage": 3, "event_id": str(ev3.get("event_id", ""))}
	if stage >= 3:
		return choose_and_resolve(world, ctx)
	return {"ok": false, "reason": "invalid_stage"}

static func get_legal_choices(world: WorldInstance) -> Array:
	if world == null:
		return []
	var out: Array = []
	for c in CHOICES:
		out.append({
			"choice_id": c,
			"label": _choice_label(c),
			"legal": true,
		})
	return out

static func _choice_label(c: String) -> String:
	match c:
		"find_purification_item": return "寻找净化道具"
		"seek_sect_help": return "求助宗门"
		"seal_master": return "尝试封印师父"
		"fight_master": return "与师父战斗"
		"abandon": return "放弃"
		"request_other_host_help": return "请求其他系统宿主帮助"
	return c

## 宿主自主选择（规则：性格/关系/风险/目标），不强制由玩家决定。
static func choose_choice(world: WorldInstance, ctx: Dictionary = {}, rng: RandomNumberGenerator = null) -> String:
	var r: RandomNumberGenerator = rng if rng != null else world.make_rng()
	var story: Dictionary = get_story(world)
	var host: CharacterInstance = world.get_character(str(story.get("host_id", "")))
	var master: CharacterInstance = world.get_character(str(story.get("master_id", "")))
	if host == null or master == null:
		return "abandon"
	var warmth: float = float(host.personality_traits.get("warmth", 0)) / 100.0
	var bravery: float = float(host.personality_traits.get("bravery", 0)) / 100.0
	var integrity: float = float(host.personality_traits.get("integrity", 0)) / 100.0
	var ambition: float = float(host.personality_traits.get("ambition", 0)) / 100.0
	var trust_master: int = int(RelationshipManager.get_record(world, host.character_id, master.character_id).get("trust", 0))
	var has_crystal: bool = host.get_item_count("purification_crystal") > 0
	var has_talisman: bool = host.get_item_count("demon_seal_talisman") > 0
	var comp: CharacterInstance = _best_helper_competitor(world, host)
	var scores: Dictionary = {
		"find_purification_item": 0.5 + warmth * 0.4 + integrity * 0.3 - bravery * 0.1,
		"seek_sect_help": 0.45 + integrity * 0.5 + warmth * 0.2,
		"seal_master": (0.35 + bravery * 0.5 + (0.3 if has_crystal or has_talisman else -0.2)),
		"fight_master": (0.25 + bravery * 0.8 + maxf(0.0, float(host.realm - master.realm)) * 0.15 - (0.2 if master.corruption_stage >= 4 else 0.0)),
		"abandon": (0.30 + maxf(0.0, -warmth) * 0.5 + maxf(0.0, -bravery) * 0.4 - trust_master / 200.0),
		"request_other_host_help": (0.28 + maxf(0.0, 0.5 - bravery) * 0.4 + (0.3 if comp != null else -1.0)),
	}
	if host.corruption_stage >= 3:
		scores["abandon"] = float(scores["abandon"]) + 0.25 * ambition
		scores["fight_master"] = float(scores["fight_master"]) + 0.15
	var best: String = "find_purification_item"
	var best_score: float = -999.0
	for c in CHOICES:
		var val: float = float(scores.get(c, 0.0)) + r.randf_range(0.0, 0.18)
		if val > best_score:
			best_score = val
			best = c
	return best

static func choose_and_resolve(world: WorldInstance, ctx: Dictionary = {}, rng: RandomNumberGenerator = null) -> Dictionary:
	var r: RandomNumberGenerator = rng if rng != null else world.make_rng()
	var choice: String = choose_choice(world, ctx, r)
	return resolve_choice(world, choice, ctx, r)

static func _normalize_choice(choice: String) -> String:
	match choice:
		"find_item", "purify_item", "find_purification_item": return "find_purification_item"
		"seek_sect", "sect_help", "seek_sect_help": return "seek_sect_help"
		"seal", "try_seal_master", "seal_master": return "seal_master"
		"fight", "fight_master": return "fight_master"
		"abandon": return "abandon"
		"request_help", "ask_other_host", "request_other_host_help": return "request_other_host_help"
	return choice

static func _best_helper_competitor(world: WorldInstance, host: CharacterInstance) -> CharacterInstance:
	var best: CharacterInstance = null
	var best_score: float = -999.0
	for c in world.get_competitor_hosts():
		if c == null or not c.alive or c.demon_fallen:
			continue
		var rec: Dictionary = RelationshipManager.get_record(world, host.character_id, c.character_id)
		var score: float = float(rec.get("trust", 0)) + float(c.realm) * 2.0
		if score > best_score:
			best_score = score
			best = c
	return best

static func _finish_story(world: WorldInstance, story: Dictionary, outcome: String, master_outcome: String, host_outcome: String, extra: Dictionary, ctx: Dictionary) -> void:
	story["stage"] = 4
	story["act"] = 4
	story["active"] = false
	story["outcome"] = outcome
	story["master_outcome"] = master_outcome
	story["host_outcome"] = host_outcome
	story["resolved_day"] = int(world.world_time)
	for k in extra:
		story[k] = extra[k]
	var root: Dictionary = _story_root(world)
	root[STORY_ID] = story
	var host_id: String = str(story.get("host_id", ""))
	var master_id: String = str(story.get("master_id", ""))
	var host: CharacterInstance = world.get_character(host_id)
	var master: CharacterInstance = world.get_character(master_id)
	var loc: String = host.location_id if host != null else (master.location_id if master != null else "")
	var params: Dictionary = {
		"host_name": host.name if host != null else "宿主", "master_name": master.name if master != null else "师父",
		"region_name": world.get_region_name(loc), "outcome_label": str(extra.get("outcome_label", outcome)),
		"world_name": world.name,
	}
	CorruptionManager._emit_event(world, "story_master_shadow_outcome", [host_id, master_id], loc, {
		"story_id": STORY_ID, "choice": str(story.get("last_choice", "")), "outcome": outcome,
		"master_outcome": master_outcome, "host_outcome": host_outcome, "competitor_ally_id": str(story.get("competitor_ally_id", "")),
	}, params, ctx, CorruptionManager._resolve_template(world, ctx))

static func _injure_host(world: WorldInstance, host: CharacterInstance, amount: int, ctx: Dictionary) -> void:
	if host == null or not host.alive:
		return
	host.health = maxi(1, host.health - maxi(1, amount))
	host.personal_history.append({"world_day": int(world.world_time), "type": "story_injured", "text": "在《师门魔影》中受伤（生命 %d）" % host.health})
	host.add_memory(int(world.world_time), "master_shadow_injured", "我受伤了，但还活着。", 30)

static func _pollute_host_more(world: WorldInstance, host: CharacterInstance, amount: float, ctx: Dictionary) -> void:
	if host == null or not host.alive:
		return
	CharacterCorruption.apply(world, host, amount, _find_story_source_id(world, host), ctx)

static func _find_story_source_id(world: WorldInstance, host: CharacterInstance) -> String:
	var story: Dictionary = get_story(world)
	var sid: String = str(story.get("trigger_source_id", ""))
	if sid != "":
		var s: CorruptionSource = CorruptionManager.get_source(world, sid)
		if s != null and s.is_effective():
			return sid
	for s2 in CorruptionManager.get_active_sources(world):
		if s2 != null:
			return s2.source_id
	return ""

static func _remove_master_source(world: WorldInstance, master: CharacterInstance, actor: CharacterInstance, ctx: Dictionary, reason: String) -> Dictionary:
	if world == null or master == null:
		return {"success": false}
	for s in CorruptionManager.get_active_sources(world):
		if s != null and s.source_type == "corrupted_strong" and s.host_id == master.character_id:
			var actor_for_cost = actor if actor != null and actor.get_item_count("purification_crystal") > 0 else null
			return CorruptionManager.seal_source(world, s.source_id, actor_for_cost, ctx, reason)
	return {"success": false, "reason": "no_source"}

## 执行第四幕选择并返回真实结果。
static func resolve_choice(world: WorldInstance, choice: String, ctx: Dictionary = {}, rng: RandomNumberGenerator = null) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "invalid_world"}
	var story: Dictionary = get_story(world)
	if story.is_empty():
		return {"ok": false, "reason": "story_not_started"}
	if not bool(story.get("active", false)):
		return {"ok": false, "reason": "already_resolved"}
	var norm: String = _normalize_choice(choice)
	if not CHOICES.has(norm):
		return {"ok": false, "reason": "illegal_choice"}
	var r: RandomNumberGenerator = rng if rng != null else world.make_rng()
	var host: CharacterInstance = world.get_character(str(story.get("host_id", "")))
	var master: CharacterInstance = world.get_character(str(story.get("master_id", "")))
	if host == null or master == null or not host.alive:
		return {"ok": false, "reason": "missing_actor"}
	if not master.alive:
		_finish_story(world, story, "master_died", "died", "host_alive", {"last_choice": norm, "outcome_label": "师父已死"}, ctx)
		return {"ok": true, "choice": norm, "outcome": "master_died", "master_outcome": "died", "host_outcome": "host_alive", "host_injured": false, "host_died": false, "host_pollution_increased": false, "competitor_ally_id": ""}
	story["last_choice"] = norm
	var result: Dictionary = {"ok": true, "choice": norm, "outcome": "", "master_outcome": "", "host_outcome": "host_alive", "host_injured": false, "host_died": false, "host_pollution_increased": false, "competitor_ally_id": "", "battle_id": "", "event_id": ""}
	match norm:
		"find_purification_item":
			var had_crystal: bool = host.get_item_count("purification_crystal") > 0
			if had_crystal:
				host.add_item("purification_crystal", -1)
			var find_chance: float = 1.0 if had_crystal else float(_cfg().get("find_item_success_chance", 0.55))
			var found: bool = r.randf() <= find_chance
			if found:
				var heal: float = r.randf_range(35.0, 50.0) if had_crystal else r.randf_range(25.0, 38.0)
				CharacterCorruption.purify(world, master, heal, "master_shadow_find_item", ctx)
				var recovered: bool = master.corruption_value < 20.0
				result["outcome"] = "master_recovered" if recovered else "master_partially_purified"
				result["master_outcome"] = "recovered" if recovered else "partial"
			else:
				result["outcome"] = "find_item_failed"
				result["master_outcome"] = "still_corrupted"
				# 寻找失败可能遭到魔气反噬
				if r.randf() < 0.5:
					_pollute_host_more(world, host, 12.0, ctx)
					result["host_pollution_increased"] = true
					result["host_outcome"] = "host_polluted_more"
				elif r.randf() < 0.4:
					_injure_host(world, host, 18, ctx)
					result["host_injured"] = true
					result["host_outcome"] = "host_injured"
		"seek_sect_help":
			var chance: float = float(_cfg().get("seek_sect_success_chance", 0.62))
			# 宗门关系/掌门支持提升成功率
			var sect_members: Array[CharacterInstance] = []
			if master.faction_id != "":
				sect_members = world.get_faction_members(master.faction_id, true)
			if sect_members.size() >= 3:
				chance += 0.1
			if r.randf() <= clampf(chance, 0.05, 0.95):
				var heal2: float = r.randf_range(30.0, 48.0)
				CharacterCorruption.purify(world, master, heal2, "master_shadow_sect_help", ctx)
				_remove_master_source(world, master, host, ctx, "sect_purification")
				var recovered2: bool = master.corruption_value < 20.0
				result["outcome"] = "master_recovered" if recovered2 else "master_partially_purified"
				result["master_outcome"] = "recovered" if recovered2 else "partial"
			else:
				result["outcome"] = "sect_help_failed"
				result["master_outcome"] = "still_corrupted"
				if r.randf() < 0.45:
					_injure_host(world, host, 16, ctx)
					result["host_injured"] = true
					result["host_outcome"] = "host_injured"
		"seal_master":
			var item_bonus: float = 0.0
			if host.get_item_count("purification_crystal") > 0:
				host.add_item("purification_crystal", -1)
				item_bonus += 0.25
			if host.get_item_count("demon_seal_talisman") > 0:
				host.add_item("demon_seal_talisman", -1)
				item_bonus += 0.2
			var seal_chance: float = clampf(float(_cfg().get("seal_min_strength", 0.35)) * 0.5 + item_bonus + float(host.realm) * 0.06 + (1.0 - master.corruption_value / 100.0) * 0.15, 0.05, 0.92)
			if r.randf() <= seal_chance:
				master.purification_state = "sealed"
				master.corruption_resistance = maxf(master.corruption_resistance, 35.0)
				_remove_master_source(world, master, host, ctx, "master_sealed")
				CharacterCorruption.purify(world, master, r.randf_range(12.0, 22.0), "master_sealed", ctx)
				if master.corruption_value > 0.0:
					master.purification_state = "sealed"
				result["outcome"] = "master_sealed"
				result["master_outcome"] = "sealed"
				var cst_after: Dictionary = CorruptionManager.ensure_state(world)
				var host_out: String = "host_sealed" if str(cst_after.get("host_tracking_id", "")) == host.character_id else str(cst_after.get("host_outcome", ""))
				if host_out == "host_sealed" and str(cst_after.get("host_outcome", "")) == "":
					cst_after["host_outcome"] = "host_sealed"
			else:
				result["outcome"] = "seal_failed"
				result["master_outcome"] = "enraged"
				_injure_host(world, host, 24, ctx)
				result["host_injured"] = true
				result["host_outcome"] = "host_injured"
				if r.randf() < 0.65:
					_pollute_host_more(world, host, 15.0, ctx)
					result["host_pollution_increased"] = true
					if not result["host_injured"]:
						result["host_outcome"] = "host_polluted_more"
		"fight_master":
			var battle_res: Dictionary = _fight_master_battle(world, host, master, r, ctx)
			if not bool(battle_res.get("ok", false)):
				return {"ok": false, "reason": str(battle_res.get("reason", "battle_failed")), "choice": norm}
			result["battle_id"] = str(battle_res.get("battle_id", ""))
			story["battle_id"] = result["battle_id"]
			if not master.alive:
				result["outcome"] = "master_died"
				result["master_outcome"] = "died"
				# 击败/杀死师父后，其污染源解除
				if bool(battle_res.get("source_sealed", false)):
					result["source_sealed"] = true
			elif not host.alive:
				result["outcome"] = "host_died"
				result["host_outcome"] = "host_dead"
				result["host_died"] = true
				result["master_outcome"] = "survived"
			else:
				result["outcome"] = "fought_master"
				result["master_outcome"] = "survived"
				result["host_outcome"] = "host_injured" if host.health < 80 else "host_alive"
				result["host_injured"] = host.health < 80
		"abandon":
			result["outcome"] = "abandoned"
			result["master_outcome"] = "still_corrupted"
			# 放弃后污染继续扩散
			CorruptionManager.apply_pollution_change(world, 2.5, "master_shadow_abandoned", ctx, "宿主放弃师父，污染扩散")
			host.emotional_state["stress"] = clampi(int(host.emotional_state.get("stress", 0)) + 20, 0, 100)
			host.add_memory(int(world.world_time), "master_shadow_abandon", "我放弃了师父。这个决定会一直跟着我。", 30)
		"request_other_host_help":
			var comp: CharacterInstance = _best_helper_competitor(world, host)
			if comp == null:
				result["outcome"] = "no_helper_available"
				result["master_outcome"] = "still_corrupted"
				result["request_refused"] = true
			else:
				var rec: Dictionary = RelationshipManager.get_record(world, host.character_id, comp.character_id)
				var trust: float = float(rec.get("trust", 0))
				var help_chance: float = clampf(0.4 + trust / 100.0 + float(host.personality_traits.get("warmth", 0)) / 300.0, 0.1, 0.95)
				if r.randf() <= help_chance:
					var heal3: float = r.randf_range(35.0, 52.0)
					CharacterCorruption.purify(world, master, heal3, "competitor_help", ctx)
					_remove_master_source(world, master, comp, ctx, "competitor_help_seal")
					RelationshipManager.apply_directed_delta(world, host.character_id, comp.character_id, {"trust": 18, "affection": 10, "hostility": -10, "familiarity": 12}, "", [], [])
					RelationshipManager.apply_directed_delta(world, comp.character_id, host.character_id, {"trust": 14, "affection": 8, "hostility": -8}, "", [], [])
					world.competition_state["cooperations"] = (world.competition_state.get("cooperations", []) as Array) + [{"a": comp.character_id, "b": host.character_id, "a_name": comp.name, "b_name": host.name, "until_day": int(world.world_time) + 240, "source": "master_shadow_ally", "created_day": int(world.world_time)}] if typeof(world.competition_state.get("cooperations", [])) == TYPE_ARRAY else []
					world.competitors[comp.character_id] = world.competitors.get(comp.character_id, {})
					var cinfo: Dictionary = world.competitors.get(comp.character_id, {}) if typeof(world.competitors.get(comp.character_id, {})) == TYPE_DICTIONARY else {}
					cinfo["ally_of_host_id"] = host.character_id
					cinfo["allied_day"] = int(world.world_time)
					world.competitors[comp.character_id] = cinfo
					result["competitor_ally_id"] = comp.character_id
					result["competitor_ally_name"] = comp.name
					var recovered3: bool = master.corruption_value < 20.0
					result["outcome"] = "master_recovered" if recovered3 else "master_partially_purified"
					result["master_outcome"] = "recovered" if recovered3 else "partial"
					result["competitor_became_ally"] = true
				else:
					result["outcome"] = "request_refused"
					result["master_outcome"] = "still_corrupted"
					result["request_refused"] = true
					RelationshipManager.apply_directed_delta(world, host.character_id, comp.character_id, {"trust": -5, "hostility": 3}, "", [], [])
					if r.randf() < 0.4:
						_injure_host(world, host, 12, ctx)
						result["host_injured"] = true
						result["host_outcome"] = "host_injured"
	# 结局整理：宿主是否死亡/进一步污染
	if result["master_outcome"] == "recovered" and master.alive and master.corruption_value > 0.0 and master.purification_state == "none":
		master.purification_state = "resisting"
	if result["master_outcome"] == "still_corrupted" and master.alive:
		master.corruption_source_id = str(story.get("trigger_source_id", ""))
	var extra_out: Dictionary = {
		"last_choice": norm,
		"outcome_label": str(result["outcome"]),
		"competitor_ally_id": str(result.get("competitor_ally_id", "")),
		"battle_id": str(result.get("battle_id", "")),
		"host_outcome": str(result["host_outcome"]),
		"master_outcome": str(result["master_outcome"]),
	}
	_finish_story(world, story, str(result["outcome"]), str(result["master_outcome"]), str(result["host_outcome"]), extra_out, ctx)
	if not host.alive:
		CorruptionManager._check_tracked_host_dead(world, CorruptionManager.ensure_state(world), ctx)
	story["event_id"] = ""
	result["story"] = get_story(world)
	result["legal_choices"] = get_legal_choices(world)
	return result

static func _fight_master_battle(world: WorldInstance, host: CharacterInstance, master: CharacterInstance, rng: RandomNumberGenerator, ctx: Dictionary) -> Dictionary:
	if world == null or host == null or master == null or not host.alive or not master.alive:
		return {"ok": false, "reason": "invalid"}
	if host.in_battle or master.in_battle or not world.active_battle.is_empty():
		return {"ok": false, "reason": "busy"}
	var src: CorruptionSource = null
	for s in CorruptionManager.get_active_sources(world):
		if s != null and s.source_type == "corrupted_strong" and s.host_id == master.character_id:
			src = s
			break
	var cm = ctx.get("combat_manager", null) if typeof(ctx) == TYPE_DICTIONARY else null
	var temp_cm: CombatManager = null
	if cm == null:
		temp_cm = CombatManager.new()
		cm = temp_cm
	var info: Dictionary = cm.start_battle(world, [host.character_id], [master.character_id], {
		"seed": rng.randi_range(1, 2000000000), "defer_resolution": false,
		"source": {"type": "master_shadow_battle", "world_id": world.world_id, "host_id": host.character_id, "master_id": master.character_id, "source_id": src.source_id if src != null else ""},
	})
	if temp_cm != null:
		temp_cm.free()
	if not bool(info.get("ok", false)):
		return {"ok": false, "reason": str(info.get("reason", "battle_failed"))}
	var out: Dictionary = {"ok": true, "battle_id": str(info.get("battle_id", "")), "winner_id": str(info.get("winner_id", "")), "loser_id": str(info.get("loser_id", "")), "battle_outcome": str(info.get("battle_outcome", "")), "source_sealed": false}
	if not master.alive and src != null and src.is_effective():
		var sr: Dictionary = CorruptionManager.seal_source(world, src.source_id, null, ctx, "master_killed")
		out["source_sealed"] = bool(sr.get("success", false))
	return out

static func trigger_fallback_event(world: WorldInstance, ctx: Dictionary = {}) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "invalid_world"}
	var root: Dictionary = _story_root(world)
	if bool(root.get("fallback_done", false)):
		return {"ok": false, "reason": "already_triggered"}
	var host: CharacterInstance = _players_host(world)
	if host == null or not host.alive:
		return {"ok": false, "reason": "no_host"}
	root["fallback_done"] = true
	host.add_item("purification_crystal", 1)
	var cst: Dictionary = CorruptionManager.ensure_state(world)
	var region_id: String = host.location_id
	var ev: Dictionary = CorruptionManager._emit_event(world, FALLBACK_EVENT, [host.character_id], region_id, {
		"story_id": FALLBACK_EVENT, "event_type": FALLBACK_EVENT, "gift_item": "purification_crystal",
	}, {"host_name": host.name, "region_name": world.get_region_name(region_id), "event_name": "污染中的机遇"}, ctx, CorruptionManager._resolve_template(world, ctx))
	host.add_memory(int(world.world_time), "corruption_fallback_event", "我在污染中捡到一枚净化灵晶，或许能派上用场。", 30, str(ev.get("event_id", "")))
	return {"ok": true, "event_id": str(ev.get("event_id", "")), "gift_item": "purification_crystal", "host_id": host.character_id}
