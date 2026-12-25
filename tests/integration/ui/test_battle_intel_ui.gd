extends "res://tests/fixtures/bound_host.gd"

const AIPresence := preload("res://scripts/world/ai_presence.gd")

func _labels(root: Node) -> Array[String]:
	var out: Array[String] = []
	for node in root.find_children("*", "Label", true, false):
		out.append((node as Label).text)
	return out

func test_world_view_and_profile_show_realm_log() -> void:
	AIPresence.add_realm_log(world, host.character_id, {"realm": 2, "realm_name": world.get_realm_name(2), "day": int(world.world_time), "text": "【境界纪事】山风穿堂，他于石上睁眼，气息已不同往昔。"})
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_view(WORLD_ID)
	await tree.process_frame
	var view_text: String = "\n".join(_labels(panels.get_current_page()))
	assert_true(view_text.contains("境界纪事"), "宿主卡展示最近一条境界纪事")
	panels.open_character_profile(WORLD_ID, host.character_id)
	await tree.process_frame
	var prof_text: String = "\n".join(_labels(panels.get_current_page().get_node("%Body")))
	assert_true(prof_text.contains("境界纪事") and prof_text.contains("山风穿堂"), "人物档案展示完整境界纪事")

func test_world_intel_shows_worldwide_cultivators() -> void:
	var panels: Control = main.get_node("UI/MainUI/WorldPanels")
	panels.open_world_intel(WORLD_ID)
	await tree.process_frame
	var page: Node = panels.get_current_page()
	var text: String = "\n".join(_labels(page))
	assert_true(text.contains("全界修士约"), "世界情报展示全界修士规模")
	assert_true(text.contains("名册在册"), "世界情报说明名册在册人物数")