extends "res://tests/fixtures/bound_host.gd"
## 系统自动推给宿主的任务应在持续完成后补充新任务，而不是停在最初六条。

func test_completed_auto_quests_are_replaced_and_keep_three_active() -> void:
	var qm: Node = main.get_node("QuestManager")
	var initial: Array = qm.get_quests_for_host(world.world_id, host.character_id)
	assert_eq(initial.size(), 6, "投放系统时先获得初始六条自动任务")
	host.checkin_total = 3
	host.breakthrough_count = 1
	var all_regions: Array = []
	var has_cultivation_area := false
	for region in world.regions:
		if typeof(region) != TYPE_DICTIONARY:
			continue
		var rid: String = str(region.get("region_id", ""))
		if rid != "":
			all_regions.append(rid)
		if str(region.get("type", "")) == "cultivation_area":
			has_cultivation_area = true
	assert_true(all_regions.size() >= 5, "测试世界至少包含五处可踏足区域")
	assert_true(has_cultivation_area, "测试世界含修炼区域")
	if all_regions.size() < 5 or not has_cultivation_area:
		return
	host.visited_regions = all_regions
	qm.update_quests(world, host)
	var after: Array = qm.get_quests_for_host(world.world_id, host.character_id)
	var active_custom: Array = []
	for quest in after:
		if str(quest.get("source", "")) == qm.SOURCE_SYSTEM_AUTO and str(quest.get("state", "")) == "active":
			var custom: Dictionary = quest.get("custom_def", {}) if typeof(quest.get("custom_def", {})) == TYPE_DICTIONARY else {}
			if str(custom.get("kind", "")) != "":
				active_custom.append(quest)
	assert_true(after.size() > 6, "完成初始自动任务后总任务数应继续增加")
	assert_eq(after.size(), 9, "初始六条完成后应补发三条新的循环任务")
	assert_eq(active_custom.size(), 3, "系统保持约三条新的循环任务处于进行中")
	for quest in active_custom:
		assert_true(typeof(quest.get("custom_def", null)) == TYPE_DICTIONARY)
		assert_true(str(quest.get("custom_def", {}).get("name", "")) != "", "动态任务应有可读名称")
	var before_second_refresh: int = after.size()
	qm.update_quests(world, host)
	assert_eq(qm.get_quests_for_host(world.world_id, host.character_id).size(), before_second_refresh, "重复更新不会凭空刷出额外任务")
