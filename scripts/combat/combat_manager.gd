class_name CombatManager
extends Node
## 战斗管理器：创建/推进/恢复战斗，战前词条预留，战后一次性正式结算与回放存档。
## 挂在主场景 Main 下，节点名 CombatManager。

signal battle_started(battle_info: Dictionary)
signal battle_finished(battle_info: Dictionary)

@onready var world_manager: Node = get_node_or_null("../WorldManager")
@onready var system_manager: Node = get_node_or_null("../SystemManager")
@onready var event_manager: Node = get_node_or_null("../EventManager")
@onready var quest_manager: Node = get_node_or_null("../QuestManager")
@onready var ai_service: Node = get_node_or_null("../AIServiceClient")

var _active_sims: Dictionary = {}   # battle_id -> CombatSimulation（延迟结算/前台观看）
var _last_results: Dictionary = {}  # battle_id -> settled summary
## 交互模式下由观看界面开启：竞争遭遇战选择“战斗”时延迟到观看界面/跳过结算
var auto_defer_competition_battles: bool = false

var ask_before_danger := false
const AIDS := {
	"watch": ["静观其变", 0], "heal": ["回满气血", 10], "mana": ["灵力上限 +30", 8],
	"attack": ["攻击 +15%", 15], "defense": ["防御 +15%", 15],
	"shield": ["护盾 25%", 25], "guard": ["护命一次", 50], "leave": ["避开死战", 80]
}

func rescue_price(hero: CharacterInstance) -> int:
	return [80, 120, 180][mini(2, int(hero.divine_help.get("rescues", 0)))]

func _release_pending(hero: CharacterInstance, foe: CharacterInstance, id: String) -> void:
	for fighter in [hero, foe]:
		if fighter != null and fighter.in_battle_id == id:
			fighter.in_battle = false
			fighter.in_battle_id = ""

func resolve_danger(world: WorldInstance, battle_id: String, choice: String) -> Dictionary:
	var p: Dictionary = world.world_flags.get("danger", {})
	var invalid := {"ok": false, "reason": "战况已变。"}
	if p.is_empty() or p.id != battle_id or world_manager.get_connected_world(world.world_id) != world:
		return invalid
	var hero := world.get_character(p.hero)
	var foe := world.get_character(p.foe)
	if hero == null or foe == null or not hero.alive or not foe.alive or hero.system_id != p.system:
		_release_pending(hero, foe, battle_id)
		world.world_flags.erase("danger")
		return invalid
	if p.has("finished"):
		if choice not in ["rescue", "accept"]:
			return invalid
		var sim := CombatSimulation.from_state(p.finished)
		if sim.battle_id != p.id or sim.settled or sim.result.get("loser_id") != hero.character_id:
			return invalid
		if choice == "rescue":
			if not get_node("../GameState").spend_faith(rescue_price(hero)):
				return {"ok": false, "reason": "信仰不足。"}
			sim.source["rescue_cost"] = rescue_price(hero)
			hero.divine_help.rescues = int(hero.divine_help.get("rescues", 0)) + 1
		world.world_flags.erase("danger")
		return _finish_encounter(world, sim, p.info)
	if not AIDS.has(choice) or hero.in_battle_id != battle_id or foe.in_battle_id != battle_id:
		return invalid
	if choice == "heal" and hero.health >= 100:
		return invalid
	var cost: int = AIDS[choice][1]
	if cost > 0 and not get_node("../GameState").spend_faith(cost):
		return {"ok": false, "reason": "信仰不足。"}
	world.world_flags.erase("danger")
	_release_pending(hero, foe, battle_id)
	if choice == "leave":
		hero.add_memory(world.world_time, "host_encounter", "系统示警，避开了一场死战。", 65)
		return {"ok": true, "text": "已脱险，消耗 80 信仰。"}
	p.source["aid"] = choice
	p.source["aid_host"] = hero.character_id
	p.source["aid_cost"] = cost
	return start_battle(world, [p.hero], [p.foe], {"source": p.source, "seed": int(p.seed), "battle_id": p.id, "confirmed": true})

func _ready() -> void:
	pass

func reset_runtime_state() -> void:
	_active_sims.clear()
	_last_results.clear()

func _make_ctx() -> Dictionary:
	return {
		"event_manager": event_manager,
		"system_manager": system_manager,
		"world_manager": world_manager,
		"world_simulation": get_node_or_null("../WorldSimulation"),
		"decision_manager": get_node_or_null("../DecisionManager"),
		"quest_manager": quest_manager,
		"combat_manager": self,
	}

# ---------------------------------------------------------------------------
# 战斗开始
# ---------------------------------------------------------------------------

## 通用入口：team0_ids 对 team1_ids（支持 1v1 与 2v2）。返回 {ok, battle_id, ...}。
func start_battle(world: WorldInstance, team0_ids: Array, team1_ids: Array, options: Dictionary = {}) -> Dictionary:
	if world == null:
		return {"ok": false, "reason": "无效世界"}
	var participants: Array = []
	var host_involved := false
	var seen: Dictionary = {}
	for entry in [{"team": 0, "ids": team0_ids}, {"team": 1, "ids": team1_ids}]:
		for raw_id in entry["ids"]:
			var cid: String = str(raw_id)
			if cid == "" or seen.has(cid):
				continue
			var ch: CharacterInstance = world.get_character(cid)
			if ch == null:
				return {"ok": false, "reason": "参战人物不存在：%s" % cid}
			if not ch.alive:
				return {"ok": false, "reason": "人物已死亡：%s" % ch.name}
			if ch.in_battle:
				return {"ok": false, "reason": "人物正在另一场战斗中：%s" % ch.name}
			if ch.system_id != "" and not ch.is_competitor and not ch.ascended:
				host_involved = true
			seen[cid] = true
			participants.append({"character_id": cid, "team_id": int(entry["team"])})
	if team0_ids.is_empty() or team1_ids.is_empty() or participants.size() < 2:
		return {"ok": false, "reason": "至少需要双方各一名参战者"}
	# 频繁的旁人私斗不应无限延长宿主的 90 日剧情冷却。
	var ex_src = options.get("source", {})
	if not ex_src is Dictionary or (ex_src.get("encounter") != "training" and (host_involved or ex_src.get("type") != "npc_feud")):
		world.world_flags["last_battle_day"] = int(world.world_time)
	if not options.get("confirmed", false):
		world.next_battle_seq = int(world.next_battle_seq) + 1
	var battle_id: String = str(options.get("battle_id", "bt_%s_%04d" % [world.world_id, int(world.next_battle_seq)]))
	var seed_value: int = int(options.get("seed", 0))
	if seed_value == 0:
		seed_value = absi(int(world.seed) * 31 + int(world.world_time) * 17 + int(world.next_battle_seq) * 131 + 7)
		if seed_value == 0:
			seed_value = 1
	if ask_before_danger and host_involved and participants.size() == 2 and ex_src is Dictionary and ex_src.get("type") == "death_encounter" and not options.get("confirmed", false):
		var hero := world.get_character(participants[0].character_id)
		var foe := world.get_character(participants[1].character_id)
		if hero.system_id == "" or hero.is_competitor:
			var swap := hero
			hero = foe
			foe = swap
		if world.world_flags.has("danger"):
			return {"ok": false, "reason": "有待处理的死战。"}
		for fighter in [hero, foe]:
			fighter.in_battle = true
			fighter.in_battle_id = battle_id
		world.world_flags.danger = {"id": battle_id, "hero": hero.character_id, "system": hero.system_id, "foe": foe.character_id, "seed": str(seed_value), "source": ex_src.duplicate(true)}
		return {"ok": true, "deferred": true, "battle_id": battle_id}
	# 战前护命预留：必须消耗真实资源与永久护命次数；战斗中不可购买/恢复
	var exhibition:bool = typeof(ex_src) == TYPE_DICTIONARY and str(ex_src.get("encounter", "")) in ["story", "training"] and str(ex_src.get("type", "")) == "spar"
	var life_guard_flags: Dictionary = {}
	var reservations: Array = []
	for p in participants:
		var cid2: String = str(p["character_id"])
		var ch2: CharacterInstance = world.get_character(cid2)
		var purchased: bool = ex_src is Dictionary and ex_src.get("aid") == "guard" and ex_src.get("aid_host") == cid2
		var reserved: bool = not purchased and not exhibition and _reserve_life_guard(world, ch2, battle_id)
		life_guard_flags[cid2] = reserved
		if reserved:
			reservations.append({"character_id": cid2, "item": "healing_pill", "charges_after": ch2.get_combat_affix_charge("life_guard")})
	# 锁定参战人物：战斗中不能同时修炼/签到/移动/其他排他行动
	for p2 in participants:
		var ch3: CharacterInstance = world.get_character(str(p2["character_id"]))
		if ch3 != null:
			ch3.in_battle = true
			ch3.in_battle_id = battle_id
	var source: Dictionary = (options.get("source", {}) as Dictionary).duplicate(true) if typeof(options.get("source", {})) == TYPE_DICTIONARY else {}
	if not reservations.is_empty():
		source["protection_reservations"] = reservations
	var sim := CombatSimulation.new()
	sim.setup(world, participants, {
		"battle_id": battle_id,
		"world_id": world.world_id,
		"seed": seed_value,
		"world_day": int(world.world_time),
		"source": source,
		"system_manager": system_manager,
		"life_guard_active": life_guard_flags,
		"timestep": options.get("timestep", -1.0) if options.has("timestep") else -1.0,
		"max_seconds": options.get("max_seconds", -1.0) if options.has("max_seconds") else -1.0,
		"objective": str(options.get("objective", "defeat_all_enemies")),
	})
	var defer: bool = bool(options.get("defer_resolution", false))
	var info: Dictionary = {"ok": true, "battle_id": battle_id, "world_id": world.world_id, "seed": seed_value, "deferred": defer, "participants": participants, "source": source}
	if defer:
		world.active_battle = sim.serialize_state()
		_active_sims[battle_id] = sim
		info["state"] = "running"
		info["snapshot"] = sim.get_snapshot_for_view()
		battle_started.emit(info)
		return info
	sim.run_to_end()
	if options.get("confirmed", false) and sim.result.get("loser_id") == source.aid_host:
		var hero := world.get_character(source.aid_host)
		var foe := world.get_character(str(sim.result.get("winner_id", "")))
		var victor := sim.get_combatant(str(sim.result.get("winner_id", "")))
		if foe != null and victor != null and not sim.get_combatant(hero.character_id).alive:
			var hp := clampi(roundi(victor.hp_ratio() * 100.0), 5, 100)
			if _will_execute(foe, hero, source, battle_id, hp):
				world.world_flags.danger = {"id": battle_id, "hero": hero.character_id, "foe": foe.character_id, "system": hero.system_id, "finished": sim.serialize_state(), "info": info}
				return {"ok": true, "deferred": true, "rescue": true}
	return _finish_encounter(world, sim, info)

func _finish_encounter(world: WorldInstance, sim: CombatSimulation, info: Dictionary) -> Dictionary:
	info.source = sim.source
	var record: Dictionary = BattleRecorder.build_record(sim, "")
	var settled: Dictionary = settle_battle(world, sim, record)
	info["deferred"] = false
	info["result"] = settled.get("result", sim.result)
	info["record"] = settled.get("record", record)
	info["settlement_id"] = settled.get("settlement_id", "")
	info["battle_outcome"] = str(sim.result.get("outcome", ""))
	info["winner_id"] = str(sim.result.get("winner_id", ""))
	info["loser_id"] = str(sim.result.get("loser_id", ""))
	battle_started.emit(info)
	return info

func start_competition_battle(world: WorldInstance, actor: CharacterInstance, other: CharacterInstance, context: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	if world == null or actor == null or other == null:
		return {"ok": false, "reason": "参战者无效"}
	var defer: bool = bool(ctx.get("defer_battles", auto_defer_competition_battles)) if typeof(ctx) == TYPE_DICTIONARY else auto_defer_competition_battles
	var source: Dictionary = {
		"type": "competition",
		"competition_event": str(context.get("competition_event", "")),
		"opportunity_id": str(context.get("opportunity_id", "")),
		"decision_id": str(context.get("decision_id", "")),
		"context": context.duplicate(true),
	}
	var info: Dictionary = start_battle(world, [actor.character_id], [other.character_id], {"source": source, "defer_resolution": defer})
	if not bool(info.get("ok", false)):
		return info
	if defer:
		info["outcome"] = "fight_started"
		return info
	var res: Dictionary = info.get("result", {}) if typeof(info.get("result", {})) == TYPE_DICTIONARY else {}
	return {
		"ok": true, "battle_id": str(info.get("battle_id", "")), "outcome": "fought",
		"winner_id": str(res.get("winner_id", "")), "loser_id": str(res.get("loser_id", "")),
		"battle_outcome": str(res.get("outcome", "")), "settlement_id": str(info.get("settlement_id", "")),
		"result": res.duplicate(true), "record": info.get("record", {}),
	}

func _get_system_for_character(world: WorldInstance, ch: CharacterInstance) -> SystemInstance:
	if world == null or ch == null or ch.system_id == "":
		return null
	var csys := world.get_competitor_system(ch.system_id)
	if csys != null:
		return csys
	if system_manager != null and system_manager.has_method("get_system"):
		return system_manager.get_system(ch.system_id)
	return null

## 战前护命预留：消耗真实疗伤丹与 1 次永久护命次数。次数不足/无资源则不生效。
func _reserve_life_guard(world: WorldInstance, ch: CharacterInstance, battle_id: String) -> bool:
	if world == null or ch == null or ch.system_id == "":
		return false
	var sys := _get_system_for_character(world, ch)
	if sys == null or not sys.affixes.has("life_guard"):
		return false
	if ch.get_combat_affix_charge("life_guard") <= 0:
		return false
	var adef := CompetitionManager.get_system_affix_def("life_guard")
	var eff: Dictionary = adef.get("effect", {}) if typeof(adef.get("effect", {})) == TYPE_DICTIONARY else {}
	var reserve_item: String = str(eff.get("reserve_item", "healing_pill"))
	var reserve_count: int = maxi(1, int(eff.get("reserve_count", 1)))
	if ch.get_item_count(reserve_item) < reserve_count:
		return false
	ch.add_item(reserve_item, -reserve_count)
	ch.add_combat_affix_charges("life_guard", -1)
	ch.personal_history.append({"world_day": int(world.world_time), "type": "life_guard_reserved", "battle_id": battle_id, "item": reserve_item, "text": "战前预留护命资源，护命剩余次数 %d" % ch.get_combat_affix_charge("life_guard")})
	return true

# ---------------------------------------------------------------------------
# 正式结算（每场战斗只执行一次）
# ---------------------------------------------------------------------------

func settle_battle(world: WorldInstance, sim: CombatSimulation, record: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	if world == null or sim == null:
		return {"ok": false, "reason": "无效战斗"}
	var battle_id: String = str(sim.battle_id)
	var settlement_id: String = "settle_" + battle_id
	if world.settled_battle_ids.has(settlement_id) or world.settled_battle_ids.has(battle_id) or sim.settled:
		var existing_rec: Dictionary = {}
		for rec in world.battle_history:
			if typeof(rec) == TYPE_DICTIONARY and str(rec.get("battle_id", "")) == battle_id:
				existing_rec = rec
				break
		return {"ok": true, "already_settled": true, "settlement_id": str(existing_rec.get("settlement_id", settlement_id)), "result": existing_rec.get("final_result", sim.result), "record": existing_rec}
	sim.settled = true
	var result: Dictionary = sim.result.duplicate(true)
	result["settlement_id"] = settlement_id
	result["settled"] = true
	record["settlement_id"] = settlement_id
	record["final_result"] = result.duplicate(true)
	record["state"] = "finished"
	record["read_only"] = true
	record["settled"] = true
	var sctx: Dictionary = _make_ctx()
	if not ctx.is_empty():
		sctx.merge(ctx, true)
		sctx["combat_manager"] = self
	var template = world_manager.get_world_definition(world) if world_manager != null else null
	var winner_id: String = str(result.get("winner_id", ""))
	var loser_id: String = str(result.get("loser_id", ""))
	var winner: CharacterInstance = world.get_character(winner_id) if winner_id != "" else null
	var loser: CharacterInstance = world.get_character(loser_id) if loser_id != "" else null
	var outcome: String = str(result.get("outcome", ""))
	var participants: Array = []
	for cs in sim.combatants:
		participants.append(cs.character_id)
	var deaths: Array = []
	var escaped_ids: Array = []
	var character_states: Dictionary = {}
	var source_dict: Dictionary = record.get("source", {}) if typeof(record.get("source", {})) == TYPE_DICTIONARY else {}
	var source_type: String = str(source_dict.get("type", ""))
	var spar: bool = source_type in ["spar", "npc_feud", "practice"]
	var death_battle: bool = source_type == "death_encounter"
	# 只有“切磋类剧情战”才走不死的约战结算；剧情死战（death_encounter）要正常进入战后处置
	var story_duel: bool = str(source_dict.get("encounter", "")) in ["story", "training"] and spar
	var defeated_ids: Array = []
	var aftermath_log: Array = []
	var loot: Dictionary = {"items": {}, "unique_items": []}
	# 1) 生命/死亡/逃离写回真实人物；死者退出世界模拟
	for cs in sim.combatants:
		var ch: CharacterInstance = world.get_character(cs.character_id)
		if ch == null:
			continue
		character_states[cs.character_id] = {"hp_before": ch.health, "hp_after": cs.current_hp, "alive": cs.alive, "escaped": cs.escaped, "realm": ch.realm, "school": ch.combat_school, "corruption_exposure": cs.corruption_exposure}
		# 0.7：战斗中魔气侵蚀累积写回真实人物污染（保留人物身份/记忆/历史）
		if ch.alive and cs.corruption_exposure >= 0.5:
			var src_id: String = ""
			var raw_src = record.get("source", {})
			if typeof(raw_src) == TYPE_DICTIONARY:
				src_id = str(raw_src.get("source_id", ""))
			var corr_before: float = ch.corruption_value
			CharacterCorruption.apply(world, ch, clampf(cs.corruption_exposure * 0.35, 0.5, 20.0), src_id, sctx)
			character_states[cs.character_id]["corruption_before"] = corr_before
			character_states[cs.character_id]["corruption_after"] = ch.corruption_value
		if story_duel:
			# 约战不消耗护命，避免每日模拟将切磋落败误作重伤或死亡。
			ch.health = maxi(1,ch.health-(6 if ch.character_id==loser_id else 2))
			var line := "赴约参加%s，%s。" % [record.source.label, "小胜一场" if ch.character_id==winner_id else ("惜败收招" if ch.character_id==loser_id else "未分高下")]
			ch.personal_history.append({"world_day":world.world_time,"type":"host_encounter","battle_id":battle_id,"text":line})
			ch.add_memory(world.world_time,"host_encounter",line,45)
			character_states[cs.character_id].hp_after = ch.health
			character_states[cs.character_id].alive = true
		elif not cs.alive and spar:
			# 点到为止：倒地即落败，不写死亡
			ch.health = 8
			ch.personal_history.append({"world_day": int(world.world_time), "type": "battle_lost", "battle_id": battle_id, "text": "切磋落败，休息几日便好"})
		elif not cs.alive and death_battle:
			# 死战：倒地不立即判死，先记待处置，由胜者战后决定杀或放
			ch.health = 1
			defeated_ids.append(ch.character_id)
			ch.personal_history.append({"world_day": int(world.world_time), "type": "battle_defeated", "battle_id": battle_id, "text": "在死战中力竭倒地，生死系于胜者一念"})
			character_states[cs.character_id]["alive"] = true
			character_states[cs.character_id]["hp_after"] = 1
		elif not cs.alive:
			deaths.append(ch.character_id)
			ch.health = 0
			if ch.alive:
				LifeSimulation.kill_character(world, ch, "战败身亡", sctx)
			ch.personal_history.append({"world_day": int(world.world_time), "type": "battle_death", "battle_id": battle_id, "text": "在战斗中败亡"})
			if ch.is_competitor:
				var csys := world.get_competitor_system(ch.system_id)
				if csys != null:
					csys.deployment_state = SystemInstance.DEPLOYMENT_LOST_CONTACT
		elif cs.escaped:
			escaped_ids.append(ch.character_id)
			ch.health = clampi(int(round(cs.hp_ratio() * 100.0)), 10, 80)
			ch.personal_history.append({"world_day": int(world.world_time), "type": "battle_retreat", "battle_id": battle_id, "text": "在战斗中脱离险境（剩余生命 %d）" % ch.health})
		else:
			ch.health = clampi(int(round(cs.hp_ratio() * 100.0)), 5, 100)
			if ch.character_id == winner_id:
				ch.personal_history.append({"world_day": int(world.world_time), "type": "battle_won", "battle_id": battle_id, "opponent_id": loser_id, "text": "在战斗中击败 %s（剩余生命 %d）" % [loser.name if loser != null else "对手", ch.health]})
			elif ch.character_id == loser_id:
				ch.personal_history.append({"world_day": int(world.world_time), "type": "battle_lost", "battle_id": battle_id, "opponent_id": winner_id, "text": "在战斗中败给 %s，侥幸存活" % (winner.name if winner != null else "对手")})
		ch.in_battle = false
		ch.in_battle_id = ""
	# 1b) 死战战后处置：胜者综合性格、恩怨与战况决定杀或放，并留下处置事件
	if death_battle and not defeated_ids.is_empty():
		for raw_did in defeated_ids:
			var lch: CharacterInstance = world.get_character(str(raw_did))
			if lch == null or not lch.alive:
				continue
			var wch: CharacterInstance = winner
			if wch == null or wch == lch or not wch.alive:
				for cs_w in sim.combatants:
					if cs_w.alive and not cs_w.escaped and cs_w.character_id != lch.character_id:
						wch = world.get_character(cs_w.character_id)
						if wch != null:
							break
			if wch == null or wch == lch:
				lch.health = 10
				continue
			var after: Dictionary = _resolve_death_aftermath(world, wch, lch, record, result, battle_id, sctx, template)
			if bool(after.get("executed", false)):
				deaths.append(lch.character_id)
				character_states[lch.character_id]["alive"] = false
				character_states[lch.character_id]["hp_after"] = 0
			else:
				character_states[lch.character_id]["alive"] = true
				character_states[lch.character_id]["hp_after"] = int(lch.health)
			aftermath_log.append(after)
	if not aftermath_log.is_empty():
		record["aftermath"] = aftermath_log.duplicate(true)
	# 2) 战利品：唯一物品只转移不复制；败者死亡时归胜者
	if winner != null and loser != null and not loser.alive and winner.alive:
		var claims = world.competition_state.get("unique_claims", {})
		if typeof(claims) != TYPE_DICTIONARY:
			claims = {}
			world.competition_state["unique_claims"] = claims
		for item_id in loser.inventory.keys().duplicate():
			var iid: String = str(item_id)
			var is_unique: bool = iid.begins_with("unique_") or claims.has(iid)
			if not is_unique:
				continue
			var cnt: int = int(loser.inventory.get(iid, 0))
			if cnt <= 0:
				continue
			loser.add_item(iid, -cnt)
			winner.add_item(iid, cnt)
			loot["items"][iid] = cnt
			loot["unique_items"].append(iid)
			if claims.has(iid):
				claims[iid]["claimed_by"] = winner.character_id
				claims[iid]["transferred_from"] = loser.character_id
				claims[iid]["transferred_day"] = int(world.world_time)
			else:
				claims[iid] = {"unique_item_id": iid, "name": iid, "claimed_by": winner.character_id, "source": "battle_loot", "world_day": int(world.world_time)}
	# 3) 关系与势力声望
	if winner != null and loser != null:
		RelationshipManager.apply_directed_delta(world, winner.character_id, loser.character_id, {"hostility": 8, "familiarity": 8, "respect": 4}, "", [RelationshipManager.TAG_COMPETITOR], [])
		RelationshipManager.apply_directed_delta(world, loser.character_id, winner.character_id, {"hostility": 25, "affection": -12, "trust": -8, "respect": 5, "familiarity": 8}, "", [RelationshipManager.TAG_ENEMY, RelationshipManager.TAG_COMPETITOR], [])
		if winner.faction_id != "":
			FactionManager.add_contribution(world, winner, 2)
		if loser.faction_id != "" and loser.alive:
			FactionManager.add_contribution(world, loser, 0)
	# 4) 系统任务结果（玩家/竞争宿主都通过真实状态推进；不向玩家发放信仰）
	var quest_results: Array = []
	for cs2 in sim.combatants:
		var ch2: CharacterInstance = world.get_character(cs2.character_id)
		if ch2 == null or not ch2.alive:
			continue
		var sys := _get_system_for_character(world, ch2)
		if sys != null and sys.system_type_id == "quest_system":
			CompetitionManager.update_system_quests(world, ch2, sys, template, sctx, ch2.is_competitor)
			quest_results.append({"character_id": ch2.character_id, "system_id": sys.system_id, "updated": true})
		if not ch2.is_competitor and quest_manager != null and quest_manager.has_method("update_quests"):
			quest_manager.update_quests(world, ch2)
	# 5) 事件与重要记忆（模板叙事；AI 叙事只展示，不能改变战斗事实）
	var outcome_labels: Dictionary = {"victory": "决出胜负", "defeat": "决出胜负", "draw": "双方战平", "timeout": "超时未分胜负", "retreat": "一方脱离战斗"}
	var state_changes: Dictionary = {
		"battle_id": battle_id, "settlement_id": settlement_id, "winner_id": winner_id, "loser_id": loser_id,
		"winner_team_id": int(result.get("winner_team_id", -1)), "outcome": outcome,
		"duration": float(result.get("duration", 0.0)), "steps": int(result.get("steps", 0)),
		"deaths": deaths, "escaped": escaped_ids, "loot": loot, "character_states": character_states, "aftermath": aftermath_log,
		"system_quest_results": quest_results, "simulation_version": str(result.get("simulation_version", "")),
		"source": record.get("source", {}),
		"winner_faction_id": winner.faction_id if winner != null else "",
		"loser_faction_id": loser.faction_id if loser != null else "",
	}
	var narrative_params: Dictionary = {
		"winner_name": winner.name if winner != null else "无人",
		"loser_name": loser.name if loser != null else "无人",
		"region_name": world.get_region_name((winner.location_id if winner != null else (loser.location_id if loser != null else ""))),
		"outcome_label": str(outcome_labels.get(outcome, outcome)),
		"duration": "%.1f" % float(result.get("duration", 0.0)),
		"battle_id": battle_id,
	}
	var arena_id:String = winner.location_id if winner!=null else (loser.location_id if loser!=null else "")
	if record.get("source",{}).get("encounter","")=="story":
		var tale:Dictionary=record.source.scene
		var lead:=world.get_character(tale.cast[0])
		if lead!=null: arena_id=lead.location_id
		narrative_params.region_name=tale.place
	var battle_event: Dictionary = {}
	if event_manager != null:
		battle_event = event_manager.record_event(world, "battle_result", participants, arena_id, state_changes, narrative_params, template)
		var ev_id: String = str(battle_event.get("event_id", ""))
		if ev_id != "":
			state_changes["event_id"] = ev_id
			record["battle_event_id"] = ev_id
	# 6) 后续复仇/合作条件与竞争知识
	if world.is_competition_world():
		CompetitionManager.on_battle_settled(world, record, result, sctx)
	# 7) 正式记录、结算 ID 与回放（只读）
	world.settled_battle_ids.append(settlement_id)
	BattleRecorder.append_to_world(world, record)
	if str(world.active_battle.get("battle_id", "")) == battle_id:
		world.active_battle = {}
	_active_sims.erase(battle_id)
	_last_results[battle_id] = {"settlement_id": settlement_id, "result": result.duplicate(true), "record": record}
	# 8) AI 战后叙事（仅展示文本，不改变战斗事实/奖励）
	if ai_service != null and event_manager != null and not battle_event.is_empty() and world.focus_host() != null and world.focus_host().character_id in participants:
		if ai_service.has_method("should_use_ai_for_event") and bool(ai_service.should_use_ai_for_event(world, "battle_result", 82)):
			if ai_service.has_method("request_narrative"):
				ai_service.request_narrative(world, battle_event, str(battle_event.get("narrative_text", "")))
	var summary: Dictionary = {"ok": true, "battle_id": battle_id, "settlement_id": settlement_id, "result": result, "record": record, "deaths": deaths, "escaped": escaped_ids, "loot": loot}
	battle_finished.emit(summary)
	return summary

## 死战战后处置：胜者综合性格、恩怨与战况决定杀或放；AI 叙事只展示，不改处置结果。
func _will_execute(winner: CharacterInstance, loser: CharacterInstance, source: Dictionary, battle_id: String, hp: int) -> bool:
	var traits: Dictionary = winner.personality_traits if typeof(winner.personality_traits) == TYPE_DICTIONARY else {}
	var score := 0.0
	score += float(traits.get("warmth", 0)) * 0.07
	score += float(traits.get("integrity", 0)) * 0.06
	score -= float(traits.get("ambition", 0)) * 0.06
	score -= float(traits.get("bravery", 0)) * 0.03
	var rec = winner.relations.get(loser.character_id, {})
	if typeof(rec) == TYPE_DICTIONARY:
		score -= float(rec.get("hostility", 0)) * 0.045
		score += float(rec.get("affection", 0)) * 0.035
		score += float(rec.get("trust", 0)) * 0.025
	if str(source.get("encounter", "")) == "rival":
		score -= 0.28
	elif str(source.get("encounter", "")) == "story":
		var scene = source.get("scene", {})
		if typeof(scene) == TYPE_DICTIONARY and int(scene.get("index", 0)) >= 6:
			score -= 0.12
	if hp < 30:
		score -= 0.08
	score += (float(absi(hash(str(battle_id) + "|" + loser.character_id)) % 100) / 100.0 - 0.5) * 0.5
	# 分数越高越偏向饶恕（仁厚/情谊），越低越偏向斩杀（狠辣/旧怨）
	return score < 0.0

func _resolve_death_aftermath(world: WorldInstance, winner: CharacterInstance, loser: CharacterInstance, record: Dictionary, _result: Dictionary, battle_id: String, sctx: Dictionary, template) -> Dictionary:
	var source: Dictionary = record.get("source", {})
	var rec = winner.relations.get(loser.character_id, {})
	var rescued: bool = source.has("rescue_cost") and source.get("aid_host") == loser.character_id
	var execute := not rescued and _will_execute(winner, loser, source, battle_id, winner.health)
	var reason := ""
	if execute:
		reason = "旧怨难消，斩草除根" if typeof(rec) == TYPE_DICTIONARY and int(rec.get("hostility", 0)) >= 10 else "胜负已分，不留后患"
		LifeSimulation.kill_character(world, loser, "死战落败，被%s斩杀" % winner.name, sctx)
		loser.personal_history.append({"world_day": int(world.world_time), "type": "battle_death", "battle_id": battle_id, "text": "死战力竭，被%s斩杀" % winner.name})
	elif rescued:
		loser.health = 8
		reason = "系统消耗 %d 信仰，护住宿主最后一息" % source.rescue_cost
		loser.personal_history.append({"world_day": world.world_time, "type": "battle_rescue", "battle_id": battle_id, "text": reason})
	else:
		reason = "念在同门旧谊，留他一命" if typeof(rec) == TYPE_DICTIONARY and int(rec.get("affection", 0)) >= 10 else "胜负已分，不愿多造杀孽"
		loser.health = maxi(8, int(loser.health))
		loser.personal_history.append({"world_day": int(world.world_time), "type": "battle_spared", "battle_id": battle_id, "text": "死战落败，被%s饶过一命" % winner.name})
		loser.add_memory(int(world.world_time), "battle_spared", "死战落败，被%s饶过一命。" % winner.name, MemoryManager.recent_limit())
		RelationshipManager.apply_directed_delta(world, loser.character_id, winner.character_id, {"affection": 6, "trust": 5, "hostility": -12, "familiarity": 5}, "")
		RelationshipManager.apply_directed_delta(world, winner.character_id, loser.character_id, {"familiarity": 4, "hostility": -4}, "")
	var label := "救下" if rescued else ("斩杀" if execute else "饶恕")
	var region_name := world.get_region_name(loser.location_id)
	var scene_lines: Array = []
	if execute:
		scene_lines = [
			[-1, "烟尘落定，%s力竭倒地。%s提剑走近，剑尖停在他喉前半寸。" % [loser.name, winner.name]],
			[0, "胜负已分。你我的恩怨，今日做个了断。"],
			[1, "……成王败寇，动手吧。"],
			[-1, "%s（%s）没有留手——手起刀落，%s就此殒命。" % [winner.name, reason, loser.name]],
		]
	else:
		scene_lines = [
			[-1, "烟尘落定，%s力竭倒地，闭上了眼。" % loser.name],
			[0, "够了。你走吧——别让我再看见你。"],
			[1, "……今日不杀之恩，我记下了。"],
			[-1, "%s（%s）收手，留了%s一命。" % [winner.name, reason, loser.name]],
		]
	if rescued:
		scene_lines = [[-1, "%s力竭倒地。%s，重伤脱险。" % [loser.name, reason]]]
	var scene: Dictionary = {
		"title": "死战 · 处置", "cast": [winner.character_id, loser.character_id],
		"names": [winner.name, loser.name], "day": int(world.world_time), "place": region_name,
		"lines": scene_lines, "ends": ["", ""], "index": 0, "image": "encounters/rival.png",
	}
	var changes: Dictionary = {
		"battle_id": battle_id, "winner_id": winner.character_id, "loser_id": loser.character_id,
		"winner_name": winner.name, "loser_name": loser.name,
		"disposition": "rescue" if rescued else ("execute" if execute else "spare"), "disposition_label": label, "reason": reason,
		"executed": execute, "loser_alive": not execute, "scene": scene,
	}
	var narrative := ""
	if execute:
		narrative = "%s在死战中击败了%s。%s没有留手——手起刀落，%s就此殒命。（%s）" % [winner.name, loser.name, winner.name, loser.name, reason]
	elif rescued:
		narrative = "%s死战落败，%s，重伤脱险。" % [loser.name, reason]
	else:
		narrative = "%s在死战中击败了%s。%s最终收手，留了%s一命。（%s）" % [winner.name, loser.name, winner.name, loser.name, reason]
	if event_manager != null:
		var ev: Dictionary = event_manager.record_event(world, "battle_aftermath", [winner.character_id, loser.character_id], loser.location_id, changes, {"_narrative": narrative}, template)
		if str(ev.get("event_id", "")) != "":
			changes["event_id"] = str(ev.get("event_id", ""))
	return changes

# ---------------------------------------------------------------------------
# 进行中的战斗：步进 / 快进 / 读档恢复（同一步长模拟，结果一致）
# ---------------------------------------------------------------------------

func get_active_simulation(world: WorldInstance, battle_id: String) -> CombatSimulation:
	if _active_sims.has(battle_id):
		return _active_sims[battle_id]
	if world != null and typeof(world.active_battle) == TYPE_DICTIONARY and str(world.active_battle.get("battle_id", "")) == battle_id:
		var sim := CombatSimulation.from_state(world.active_battle)
		_active_sims[battle_id] = sim
		return sim
	return null

func step_active_battle(world: WorldInstance, battle_id: String, steps: int = 1, dt: float = -1.0) -> Dictionary:
	var sim := get_active_simulation(world, battle_id)
	if sim == null:
		return {"ok": false, "reason": "战斗不存在或已结束"}
	for i in range(maxi(1, steps)):
		if sim.state != "running":
			break
		sim.step(dt)
	world.active_battle = sim.serialize_state()
	if sim.state == "finished":
		var record: Dictionary = BattleRecorder.build_record(sim, "")
		var settled: Dictionary = settle_battle(world, sim, record)
		return {"ok": true, "finished": true, "battle_id": battle_id, "snapshot": sim.get_snapshot_for_view(), "settlement": settled}
	return {"ok": true, "finished": false, "battle_id": battle_id, "snapshot": sim.get_snapshot_for_view()}

func run_active_battle_to_end(world: WorldInstance, battle_id: String) -> Dictionary:
	var sim := get_active_simulation(world, battle_id)
	if sim == null:
		return {"ok": false, "reason": "战斗不存在或已结束"}
	sim.run_to_end()
	world.active_battle = sim.serialize_state()
	var record: Dictionary = BattleRecorder.build_record(sim, "")
	var settled: Dictionary = settle_battle(world, sim, record)
	return {"ok": true, "finished": true, "battle_id": battle_id, "snapshot": sim.get_snapshot_for_view(), "settlement": settled}

func skip_active_battle(world: WorldInstance, battle_id: String) -> Dictionary:
	return run_active_battle_to_end(world, battle_id)

func get_active_battle_snapshot(world: WorldInstance, battle_id: String) -> Dictionary:
	var sim := get_active_simulation(world, battle_id)
	if sim == null:
		return {}
	return sim.get_snapshot_for_view()

## 读档后恢复进行中的战斗：从 world.active_battle 重建模拟器与参战锁定；不重置 HP/不重新生成对手。
func restore_active_battles() -> int:
	var restored: int = 0
	if world_manager == null:
		return 0
	var worlds: Array = []
	if world_manager.has_method("get_connected_worlds"):
		worlds.append_array(world_manager.get_connected_worlds())
	if world_manager.has_method("get_candidate_worlds"):
		worlds.append_array(world_manager.get_candidate_worlds())
	for w in worlds:
		if w == null or typeof(w.active_battle) != TYPE_DICTIONARY or w.active_battle.is_empty():
			continue
		var bid: String = str(w.active_battle.get("battle_id", ""))
		if bid == "" or w.settled_battle_ids.has("settle_" + bid):
			w.active_battle = {}
			continue
		var sim := CombatSimulation.from_state(w.active_battle)
		_active_sims[bid] = sim
		for cs in sim.combatants:
			var ch: CharacterInstance = w.get_character(cs.character_id)
			if ch != null and cs.is_active():
				ch.in_battle = true
				ch.in_battle_id = bid
		restored += 1
	return restored

func get_battle_history(world: WorldInstance) -> Array:
	return world.battle_history if world != null else []

func get_replay(world: WorldInstance, battle_id: String) -> Dictionary:
	return BattleRecorder.get_replay_copy(world, battle_id)

## 回放只读：返回记录副本，不触发任何结算/奖励/HP 修改。
func get_replay_text(world: WorldInstance, battle_id: String) -> String:
	return BattleRecorder.get_replay_text(get_replay(world, battle_id))

func get_last_result(battle_id: String) -> Dictionary:
	return _last_results.get(battle_id, {})
