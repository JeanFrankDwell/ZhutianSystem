extends "res://tests/helpers/test_case.gd"

var main: Node
var world_manager: Node
var game_state: Node
var panels: Node

func before_each() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	world_manager = main.get_node("WorldManager")
	game_state = main.get_node("GameState")
	panels = main.get_node("UI/MainUI/WorldPanels")
	main.get_node("TickManager").set_physics_process(false)

func after_each() -> void:
	if main != null:
		main.queue_free()
		await tree.process_frame

func test_cultivation_systems_are_diverse_and_persisted() -> void:
	var systems: Array = StarConfig.get_all_cultivation_systems()
	assert_true(systems.size() >= 7, "应配置至少 7 套修行体系")
	var soul: Dictionary = StarConfig.get_cultivation_system("soul_lantern")
	var soul_names: Array = []
	for raw in soul.get("realm_definitions", []):
		if typeof(raw) == TYPE_DICTIONARY:
			soul_names.append(str(raw.get("name", "")))
	assert_eq(soul_names.slice(0, 7), ["灵动", "开灵", "魂丹", "凝魄", "炼魂", "归虚", "大乘"])
	var def: WorldDefinition = world_manager.get_definition("qingyun_world")
	var paths_seen: Dictionary = {}
	var alternate_world: WorldInstance = null
	for i in range(1, 81):
		var w: WorldInstance = WorldGenerator.generate(def, 1000 + i * 37, "w_diverse_%d" % i, 3, {"competition": false, "corruption": false})
		var path_id: String = w.get_cultivation_path_id()
		paths_seen[path_id] = true
		if path_id != "spirit_qi" and alternate_world == null:
			alternate_world = w
		WorldInstance.from_dict(w.to_dict())
	assert_true(paths_seen.size() >= 3, "同一世界模板多次抽取应出现至少 3 套修行体系")
	assert_true(alternate_world != null)
	if alternate_world != null:
		var persisted: WorldInstance = WorldInstance.from_dict(alternate_world.to_dict())
		assert_eq(persisted.get_cultivation_path_id(), alternate_world.get_cultivation_path_id())
		var runtime_def: WorldDefinition = world_manager.get_world_definition(alternate_world)
		assert_eq(runtime_def.get_realm_name(0), alternate_world.get_realm_name(0))
		assert_true(runtime_def.get_realm_name(0) != "")

func test_skill_pools_expand_loadouts_per_character() -> void:
	for school in ["sword", "body", "mage", "poison"]:
		var pool: Array = SkillDefinition.get_school_skill_pool(school)
		assert_true(pool.size() >= 16, "%s 技能池至少 16 个" % school)
		var grades: Dictionary = {}
		for sid in pool:
			var sk: Dictionary = SkillDefinition.get_skill(str(sid))
			assert_false(sk.is_empty())
			grades[SkillDefinition.get_skill_grade(str(sid))] = true
		for grade_name in ["凡阶", "黄阶", "玄阶", "地阶", "天阶"]:
			assert_true(grades.has(grade_name), "%s 应包含 %s 技能" % [school, grade_name])
		var loadouts: Dictionary = {}
		for i in range(16):
			var picked: Array = SkillDefinition.pick_character_skills(school, 500 + i * 53, 6)
			assert_eq(picked.size(), 6)
			for sid in picked:
				assert_false(SkillDefinition.get_skill(str(sid)).is_empty())
			loadouts[",".join(picked)] = true
		assert_true(loadouts.size() >= 2, "%s 流派不同人物应产生不同技能组合" % school)
	for realm_case in [[0, 4], [1, 5], [3, 8], [5, 12], [7, 16]]:
		var c := CharacterInstance.new()
		c.character_id = "skill_tester_%d" % int(realm_case[0])
		c.world_id = "w_skill"
		c.realm = int(realm_case[0])
		c.ensure_extended_defaults(0)
		assert_eq(c.combat_skills.size(), int(realm_case[1]), "境界 %d 应习得对应数量技能" % int(realm_case[0]))
		if int(realm_case[0]) == 7:
			var has_top: bool = false
			for sid in c.combat_skills:
				if SkillDefinition.get_skill_grade(str(sid)) == "天阶":
					has_top = true
			assert_true(has_top, "最高境界应掌握天阶强力技能")
			var colored: String = SkillDefinition.format_skill_list_bbcode(c.combat_skills)
			assert_true(colored.find("[color=#") >= 0 and colored.find("【天阶】") >= 0)

func test_items_add_combat_power_and_appear_in_inventory_ui() -> void:
	var categories: Dictionary = {}
	for raw in ItemCatalog.get_definitions():
		if typeof(raw) == TYPE_DICTIONARY:
			categories[str(raw.get("category", ""))] = true
	for expected in ["丹药", "符箓", "功法", "法宝"]:
		assert_true(categories.has(expected), "道具目录应包含 %s" % expected)
	var c := CharacterInstance.new()
	c.character_id = "power_tester"
	c.world_id = "w_power"
	c.ensure_extended_defaults(0)
	c.inventory.clear()
	var before: int = CombatPowerCalculator.get_total(c)
	c.add_item("green_edge_flying_sword", 1)
	var after: int = CombatPowerCalculator.get_total(c)
	assert_eq(after - before, ItemCatalog.get_power_bonus("green_edge_flying_sword"))
	var breakdown: Dictionary = CombatPowerCalculator.get_breakdown(c)
	assert_eq(int(breakdown.get("items", 0)), ItemCatalog.get_power_bonus("green_edge_flying_sword"))
	var def: WorldDefinition = world_manager.get_definition("qingyun_world")
	assert_false(def.get_resource_definition("green_edge_flying_sword").is_empty())
	var lines: Array[String] = ItemCatalog.format_inventory_lines(c.inventory, def)
	assert_true(lines.size() >= 1 and lines[0].find("青锋飞剑") >= 0)
	var colored_bag: String = ItemCatalog.format_inventory_bbcode(c.inventory, def)
	assert_true(colored_bag.find("青锋飞剑") >= 0 and colored_bag.find("[color=#ffd76a]") >= 0)
	assert_eq(ItemCatalog.get_power_bonus("spirit_herb"), 0, "普通材料不应制造虚假的道具战力")
	var found_new_item: bool = false
	for seed_i in range(5731, 5741):
		var world: WorldInstance = WorldGenerator.generate(def, seed_i, "w_item_%d" % seed_i, 1, {"competition": false, "corruption": false})
		for ch in world.characters:
			for raw_id in ch.inventory:
				if int(ch.inventory[raw_id]) > 0 and ItemCatalog.get_definition(str(raw_id)).get("category", "") in ["丹药", "符箓", "功法", "法宝"]:
					found_new_item = true
					break
			if found_new_item:
				break
		if found_new_item:
			break
	assert_true(found_new_item, "世界生成的角色背包应出现丹药/符箓/功法/法宝")

func test_existing_relations_never_mix_in_stranger_tag() -> void:
	var world := WorldInstance.new()
	world.world_id = "w_rel"
	var a := CharacterInstance.new()
	a.character_id = "rel_a"
	a.world_id = world.world_id
	a.name = "甲"
	a.faction_id = "qingyun_sect"
	var b := CharacterInstance.new()
	b.character_id = "rel_b"
	b.world_id = world.world_id
	b.name = "乙"
	b.faction_id = "qingyun_sect"
	a.ensure_extended_defaults(0)
	b.ensure_extended_defaults(0)
	world.characters = [a, b]
	var rec: Dictionary = RelationshipManager.make_record(a.character_id, b.character_id, 5, 6, 2, 0, 0, [], [], 0)
	assert_false((rec.get("relationship_tags", []) as Array).has(RelationshipManager.TAG_STRANGER))
	a.relations[b.character_id] = rec
	RelationshipManager.refresh_tags(world, a.character_id, b.character_id)
	var tags: Array = a.relations[b.character_id].get("relationship_tags", [])
	assert_true(tags.has(RelationshipManager.TAG_SAME_SECT))
	assert_false(tags.has(RelationshipManager.TAG_STRANGER))
	var blank: Dictionary = RelationshipManager.make_record(a.character_id, b.character_id, 0, 0, 0, 0, 0, [], [], 0)
	assert_true((blank.get("relationship_tags", []) as Array).has(RelationshipManager.TAG_STRANGER))

func test_life_identities_vary_and_change_over_time() -> void:
	var def: WorldDefinition = world_manager.get_definition("qingyun_world")
	var professions: Dictionary = {}
	for seed_i in range(9100, 9112):
		var world: WorldInstance = WorldGenerator.generate(def, seed_i, "w_identity_%d" % seed_i, 1, {"competition": false, "corruption": false})
		for c in world.characters:
			professions[str(c.profession_id)] = true
	assert_true(professions.size() >= 4, "初始人生身份应有多样分布")
	var world2: WorldInstance = WorldGenerator.generate(def, 9201, "w_identity_change", 1, {"competition": false, "corruption": false})
	var actor: CharacterInstance = world2.characters[5]
	var old_id: String = actor.profession_id
	var before_history: int = actor.identity_history.size()
	var changed: bool = false
	for step in range(1, 25):
		world2.world_time = step * 1080
		if LifeIdentity.maybe_transition(world2, actor, {}):
			changed = true
			break
	assert_true(changed, "人物经过多年后应有机会转变人生身份")
	assert_true(actor.profession_id != "" and actor.identity_history.size() > before_history)
	assert_true(actor.identity_history[actor.identity_history.size() - 1].get("to", "") == actor.profession_id)
	var roundtrip: CharacterInstance = CharacterInstance.from_dict(actor.to_dict())
	assert_eq(roundtrip.profession_id, actor.profession_id)
	assert_eq(roundtrip.profession_name, actor.profession_name)
	assert_true(roundtrip.identity_history.size() == actor.identity_history.size())
	if old_id == actor.profession_id:
		assert_true(false, "身份变化应产生新的 profession_id")

func test_portrait_power_badge_renders_text() -> void:
	var c := CharacterInstance.new()
	c.character_id = "badge_tester"
	c.world_id = "w_badge"
	c.ensure_extended_defaults(0)
	var pv := PortraitView.new()
	pv.custom_minimum_size = Vector2(108, 126)
	pv.set_character(c)
	var power: int = CombatPowerCalculator.get_total(c)
	pv.show_power_badge(power)
	assert_true(pv._badge_panel.visible)
	assert_eq(pv._badge_label.text, "战力 %d" % power)
	pv.free()

func test_late_building_costs_scale_and_competition_cadence_is_slower() -> void:
	var def := BuildingDefinition.from_dict({
		"id": "cost_probe", "name": "成本测试", "max_level": 5, "base_cost": 10,
		"upgrade_cost": {"type": "level_multiplier", "factor": 15, "late_start_level": 3, "late_growth": 2.0},
	})
	assert_eq(def.get_upgrade_cost(1), 15)
	assert_eq(def.get_upgrade_cost(2), 30)
	assert_eq(def.get_upgrade_cost(3), 75)
	assert_eq(def.get_upgrade_cost(4), 180)
	var sched = CompetitionManager.get_config().get("event_scheduler", {})
	assert_true(typeof(sched) == TYPE_DICTIONARY and int(sched.get("success_interval_min_days", 0)) >= 12)
	var gc = JSON.parse_string(FileAccess.get_file_as_string("res://data/game_config.json"))
	assert_true(float(gc.get("ai", {}).get("modifiers", {}).get("npc_feud_chance", 1.0)) <= 0.005)
