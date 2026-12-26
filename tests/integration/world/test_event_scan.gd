extends "res://tests/fixtures/bound_host.gd"

func test_event_scans_each_region_at_most_once_per_evaluation() -> void:
	world.world_time = 3
	world.profile_counters_enabled = true
	world.profile_counters.clear()
	DynamicEventManager.trigger_event_now(world, "encounter_same_sect")
	var scanned := int(world.profile_counters.get("get_characters_in_region_scanned", 0))
	assert_true(scanned > 0 and scanned <= world.characters.size(), "扫描 %d，人口 %d" % [scanned, world.characters.size()])
