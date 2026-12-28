extends "res://tests/fixtures/bound_host.gd"

func test_location_follows_host_and_preserves_map_mode() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	host.location_id = "town"
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var page: WorldViewPanel = panels.get_current_page()
	var view = page.get_node("%LocationView")
	assert_true(view.visible and not view._danger)
	assert_eq(view._location, "town")
	view.get_node("Inspect").pressed.emit()
	page.refresh()
	assert_eq(view._spot, 1)
	host.location_id = "secret_realm"
	page.refresh()
	assert_true(view._danger)
	assert_eq(view._spot, 0)
	assert_eq(page.selected_region_id, host.location_id)
	view.get_node("Map").pressed.emit()
	page.refresh()
	assert_true(page.get_node("%MapSlot").visible and not view.visible)
	host.location_id = "cultivation_area"
	host.sync_action("cultivate")
	page.get_node("%MapSlot/WorldMap/ReturnScene").pressed.emit()
	assert_true(view.visible and not view._danger)
	assert_eq(page.selected_region_id, host.location_id)
	host.sync_action("explore")
	page.refresh()
	assert_true(view._danger)
	assert_eq(view._art, "cultivation_area")
	assert_false(view.observe(world, null))

func test_all_templates_and_frontier_sites_have_art() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var view = panels.get_current_page().get_node("%LocationView")
	var templates: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/worlds.json")).templates
	for template in templates:
		for region in template.region_templates:
			assert_true(view.DETAILS.has(region.region_id))
			assert_true(ResourceLoader.exists("res://assets/ui/locations/%s.png" % region.region_id))
	for i in 55:
		host.visited_regions = world.regions.map(func(r): return r.region_id)
		if world.grow_frontier(host) == "":
			break
	assert_eq(world.regions.size(), 54)
	for region in world.regions:
		host.location_id = region.region_id
		assert_true(view.observe(world, host), region.name)
		assert_eq(view._title, region.name)
		assert_eq(view._danger, region.type == "secret_realm")
