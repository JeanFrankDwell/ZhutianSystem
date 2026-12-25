extends "res://tests/fixtures/bound_host.gd"

const AIPresence := preload("res://scripts/world/ai_presence.gd")

func _others(exclude: Array = []) -> Array[CharacterInstance]:
	var out: Array[CharacterInstance] = []
	for c in world.characters:
		if c is CharacterInstance and c != host and c.alive and not c.in_battle and not exclude.has(c):
			out.append(c)
	return out

func test_story_death_battle_is_lethal_and_writes_aftermath() -> void:
	var others := _others()
	assert_true(others.size() >= 1)
	if others.is_empty():
		return
	var other: CharacterInstance = others[0]
	var cm: Node = main.get_node("CombatManager")
	var found_seed := 0
	for sd in range(1, 120):
		var probe := CombatSimulation.new()
		probe.setup(world, [{"character_id": host.character_id, "team_id": 0}, {"character_id": other.character_id, "team_id": 1}], {"battle_id": "probe_story", "seed": sd, "world_id": world.world_id, "source": {"type": "death_encounter", "encounter": "story"}})
		probe.run_to_end()
		var res: Dictionary = probe.result
		if str(res.get("outcome", "")) == "victory" and not (res.get("dead", []) as Array).is_empty():
			found_seed = sd
			break
	assert_true(found_seed > 0, "找到剧情死战出现倒地的种子")
	if found_seed == 0:
		return
	var scene: Dictionary = {"title": "宿怨", "cast": [host.character_id, other.character_id], "names": [host.name, other.name], "day": int(world.world_time), "place": world.get_region_name(host.location_id), "lines": [[-1, "两人狭路相逢。"], [1, "今日做个了断。"], [0, "正合我意。"]], "ends": ["", ""], "index": 6}
	var info: Dictionary = cm.start_battle(world, [host.character_id], [other.character_id], {"seed": found_seed, "source": {"type": "death_encounter", "label": "宿怨", "encounter": "story", "scene": scene}})
	assert_true(bool(info.get("ok", false)))
	var afters: Array = info.get("record", {}).get("aftermath", [])
	assert_true(afters.size() >= 1, "剧情死战不能走不死的约战分支，必须产生战后处置")
	if not afters.is_empty():
		var entry: Dictionary = afters[0]
		var loser: CharacterInstance = world.get_character(str(entry.get("loser_id", "")))
		assert_true(loser != null)
		if loser != null:
			assert_eq(loser.alive, not bool(entry.get("executed", false)), "被斩杀者必须标记死亡（不能仍显示存活）")
			if bool(entry.get("executed", false)):
				assert_false(loser.alive, "剧情死战斩杀后败者已故")
				assert_false(world.get_alive_characters_in_region(loser.location_id).has(loser), "死亡后不再出现在存活名单")

func test_ascension_requires_being_the_sole_peak_cultivator() -> void:
	var asc: Node = main.get_node("AscensionManager")
	var template: WorldDefinition = main.get_node("WorldManager").get_world_definition(world)
	var limit: int = world.get_realm_limit()
	host.realm = limit
	host.cultivation_progress = template.get_realm_required_progress(limit)
	host.breakthrough_count = 1
	host.reputation = 20
	world.faith_contribution = 5
	var others := _others()
	assert_true(others.size() >= 1)
	if others.is_empty():
		return
	var other: CharacterInstance = others[0]
	for c in world.characters:
		if c is CharacterInstance and c != host and c != other and c.alive:
			c.realm = mini(int(c.realm), limit - 1)
	other.realm = limit
	other.alive = true
	var blocked: Dictionary = asc._check_eligibility(world, host)
	assert_false(bool(blocked.get("checks", {}).get("sole_peak", true)), "有其他最高境界修行者时不能飞升")
	var has_reason := false
	for r in blocked.get("reasons", []):
		if str(r).contains("最高境界修行者"):
			has_reason = true
	assert_true(has_reason, "飞升原因列出“尚有其他最高境界修行者”")
	other.alive = false
	var passed: Dictionary = asc._check_eligibility(world, host)
	assert_true(bool(passed.get("checks", {}).get("sole_peak", false)), "成为唯一最高境界修行者后通过 sole_peak")
	assert_true(bool(passed.get("eligible", false)), "满足其余条件后获得飞升资格")

func test_peak_hunt_absorbs_power_loots_and_turns_friends_hostile() -> void:
	var template: WorldDefinition = main.get_node("WorldManager").get_world_definition(world)
	var limit: int = world.get_realm_limit()
	host.realm = limit
	host.cultivation_progress = 0
	var others := _others()
	assert_true(others.size() >= 3)
	if others.size() < 3:
		return
	var target: CharacterInstance = others[0]
	var friend: CharacterInstance = others[1]
	var target2: CharacterInstance = others[2]
	target.realm = limit
	target2.realm = limit
	target.inventory.clear()
	target.add_item("healing_pill", 2)
	target.add_item("cultivation_pill", 1)
	RelationshipManager.apply_directed_delta(world, friend.character_id, target.character_id, {"affection": 22, "trust": 18}, "")
	var power_before: int = CombatPowerCalculator.get_total(host)
	var pill_before: int = host.get_item_count("healing_pill")
	var cult_before: int = host.get_item_count("cultivation_pill")
	simulation._resolve_peak_hunt(world, host, target, "poison", "", 0.0, 0.0)
	assert_false(target.alive, "下毒成功，目标身亡")
	assert_true(int(host.absorbed_power) > 0, "系统吞噬修为，absorbed_power 增加")
	assert_true(CombatPowerCalculator.get_total(host) > power_before, "吞噬后战力提高")
	assert_true(str(CombatPowerCalculator.get_detail_text(host)).contains("系统吞噬"), "战力说明显示系统吞噬")
	assert_eq(host.get_item_count("healing_pill"), pill_before + 2, "夺取目标的疗伤丹")
	assert_eq(host.get_item_count("cultivation_pill"), cult_before + 1, "夺取目标的修炼丹")
	assert_true(int(RelationshipManager.get_record(world, friend.character_id, host.character_id).get("hostility", 0)) > 0, "败露后目标好友对宿主产生仇恨")
	var found := false
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "peak_hunt" and str(ev.get("state_changes", {}).get("target_id", "")) == target.character_id:
			found = true
			assert_true(bool(ev.get("state_changes", {}).get("success", false)))
			assert_true(bool(ev.get("state_changes", {}).get("discovered", false)))
	assert_true(found, "巅峰猎杀写入 peak_hunt 事件")
	# 未被发现的下毒：不招致仇恨
	var friend2: CharacterInstance = null
	for c in world.characters:
		if c is CharacterInstance and c != host and c != target and c != target2 and c.alive and not c.in_battle:
			friend2 = c
			break
	var before2 := 0
	if friend2 != null:
		RelationshipManager.apply_directed_delta(world, friend2.character_id, target2.character_id, {"affection": 25, "trust": 20}, "")
		before2 = int(RelationshipManager.get_record(world, friend2.character_id, host.character_id).get("hostility", 0))
	simulation._resolve_peak_hunt(world, host, target2, "poison", "", 0.0, 0.99)
	assert_false(target2.alive, "未被发现的下毒同样可以得手")
	if friend2 != null:
		assert_eq(int(RelationshipManager.get_record(world, friend2.character_id, host.character_id).get("hostility", 0)), before2, "未被发现时不招致仇恨")

func test_romance_story_progresses_through_four_stages() -> void:
	var others := _others()
	assert_true(others.size() >= 1)
	if others.is_empty():
		return
	var partner: CharacterInstance = others[0]
	for c in others:
		if c.gender != host.gender:
			partner = c
			break
	RelationshipManager.apply_directed_delta(world, host.character_id, partner.character_id, {"affection": 50, "trust": 40, "familiarity": 40}, "")
	RelationshipManager.apply_directed_delta(world, partner.character_id, host.character_id, {"affection": 50, "trust": 40, "familiarity": 40}, "")
	var day := int(world.world_time)
	simulation._maybe_romance(world, host, day)
	var st: Dictionary = world.world_flags.get("romance_" + host.character_id, {})
	assert_eq(int(st.get("stage", 0)), 1, "进入心动阶段")
	assert_eq(str(st.get("partner_id", "")), partner.character_id)
	# 心动 → 表白（恋人）
	st["day"] = day - 10
	world.world_flags["romance_" + host.character_id] = st
	simulation._maybe_romance(world, host, day)
	st = world.world_flags.get("romance_" + host.character_id, {})
	assert_eq(int(st.get("stage", 0)), 2, "表白后进入恋人阶段")
	assert_true(RelationshipManager.has_tag(world, host.character_id, partner.character_id, "恋人"), "宿主获得恋人标签")
	assert_true(RelationshipManager.has_tag(world, partner.character_id, host.character_id, "恋人"), "对方获得恋人标签")
	# 恋人 → 同游
	st["day"] = day - 12
	world.world_flags["romance_" + host.character_id] = st
	simulation._maybe_romance(world, host, day)
	st = world.world_flags.get("romance_" + host.character_id, {})
	assert_eq(int(st.get("stage", 0)), 3, "进入同游定情阶段")
	# 同游 → 道侣
	st["day"] = day - 18
	world.world_flags["romance_" + host.character_id] = st
	simulation._maybe_romance(world, host, day)
	st = world.world_flags.get("romance_" + host.character_id, {})
	assert_eq(int(st.get("stage", 0)), 4, "最终结为道侣")
	var romance_events := 0
	var saw_scene := false
	for ev in world.event_history:
		if typeof(ev) == TYPE_DICTIONARY and str(ev.get("event_type", "")) == "romance":
			romance_events += 1
			var scene = ev.get("state_changes", {}).get("scene", {})
			if typeof(scene) == TYPE_DICTIONARY and (scene.get("lines", []) as Array).size() >= 4 and str(scene.get("image", "")) == "encounters/reunion.png":
				saw_scene = true
	assert_true(romance_events >= 4, "四段恋爱剧情都有事件记录")
	assert_true(saw_scene, "恋爱剧情带 galgame 对话场景与配图")
	var battle: Node = main.get_node("BattleLayer/BattlePanel")
	var rev: Dictionary = {"event_type": "romance", "world_id": WORLD_ID, "world_time": day, "participants": [host.character_id, partner.character_id], "location_id": host.location_id, "state_changes": {"stage": 2, "stage_label": "表白·结为恋人"}}
	assert_true(battle._can_popup_encounter(world, rev, host), "恋爱剧情可触发弹窗")

func test_duel_encounter_battle_creates_intro_dialogue_scene() -> void:
	var others := _others()
	if others.is_empty():
		assert_true(false, "需要对手")
		return
	var other: CharacterInstance = others[0]
	other.location_id = host.location_id
	other.realm = host.realm
	simulation._execute_encounter(world, host, "duel")
	assert_true(world.battle_history.size() >= 1, "切磋产生战斗记录")
	var rec: Dictionary = world.battle_history[world.battle_history.size() - 1]
	var scene = rec.get("source", {}).get("scene", {})
	assert_true(typeof(scene) == TYPE_DICTIONARY and not (scene as Dictionary).is_empty(), "对战记录带开场对话场景")
	if typeof(scene) == TYPE_DICTIONARY:
		var lines: Array = scene.get("lines", [])
		assert_true(lines.size() >= 3, "对战开场有多句对白")
		assert_true(str(scene.get("image", "")) in ["encounters/duel.png", "encounters/rival.png"], "对战开场有对应配图")