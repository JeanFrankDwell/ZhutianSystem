extends "res://tests/helpers/test_case.gd"

const AIPresence := preload("res://scripts/world/ai_presence.gd")

func _world(day: int = 10) -> WorldInstance:
	var w := WorldInstance.new()
	w.world_id = "unit_world"
	w.world_time = day
	return w

func test_thought_round_trip_and_expiry() -> void:
	var w := _world(10)
	AIPresence.set_thought(w, "char_a", "想为师父寻一味灵草", 10, "为师父寻药")
	var t := AIPresence.get_thought(w, "char_a")
	assert_true(bool(t.get("visible", false)))
	assert_eq(str(t.get("text", "")), "想为师父寻一味灵草")
	assert_eq(str(t.get("goal", "")), "为师父寻药")
	w.world_time = 22
	assert_true(bool(AIPresence.get_thought(w, "char_a").get("visible", false)), "12 天内仍显示")
	w.world_time = 23
	assert_false(bool(AIPresence.get_thought(w, "char_a").get("visible", false)), "超时不再显示")

func test_thought_rejects_payload_and_blank() -> void:
	var w := _world(10)
	AIPresence.set_thought(w, "char_a", "{\"action_id\":\"seek_herb\"}", 10)
	assert_false(bool(AIPresence.get_thought(w, "char_a").get("visible", false)), "JSON 载荷被拒绝")
	AIPresence.set_thought(w, "char_a", "   ", 10)
	assert_false(bool(AIPresence.get_thought(w, "char_a").get("visible", false)), "空文本被拒绝")
	AIPresence.set_thought(w, "char_a", "r".repeat(200), 10)
	assert_eq(str(AIPresence.get_thought(w, "char_a").get("text", "")).length(), 80, "超长心声被截断")

func test_rumor_note_autobiography_and_scribe_round_trip() -> void:
	var w := _world(10)
	AIPresence.set_region_rumor(w, "region_a", "雾起时山道尽头传来钟声。", 10)
	var rumor := AIPresence.get_region_rumor(w, "region_a")
	assert_true(bool(rumor.get("visible", false)))
	assert_true(str(rumor.get("text", "")).contains("钟声"))
	w.world_time = 41
	assert_false(bool(AIPresence.get_region_rumor(w, "region_a").get("visible", false)), "风闻 30 天后过期")
	w.world_time = 10
	AIPresence.set_relationship_note(w, "char_a", "char_b", "此人嘴上刻薄，心里却总记着我。", 10)
	var note := AIPresence.get_relationship_note(w, "char_a", "char_b")
	assert_true(bool(note.get("visible", false)))
	assert_true(str(note.get("text", "")).contains("嘴上刻薄"))
	AIPresence.set_autobiography(w, "char_a", "这些年我一路走到今天。", 10)
	var auto := AIPresence.get_autobiography(w, "char_a")
	assert_true(bool(auto.get("visible", false)) and str(auto.get("text", "")).contains("一路走到今天"))
	AIPresence.set_scribe(w, "近日诸事如常", [{"kind": "windfall", "title": "崖畔拾遗", "text": "捡到丹丸", "effect": {}}], 10)
	assert_true(bool(AIPresence.get_scribe_summary(w).get("visible", false)))
	var seed := AIPresence.pop_scribe_seed(w)
	assert_eq(str(seed.get("title", "")), "崖畔拾遗")
	assert_true(AIPresence.pop_scribe_seed(w).is_empty(), "种子弹出后队列为空")

func test_pending_order_and_pause_window() -> void:
	var w := _world(10)
	AIPresence.set_pending_order(w, "char_a", "pause_pursuit", "好，听你的", "先别去冒险")
	var pending := AIPresence.get_pending_order(w, "char_a")
	assert_eq(str(pending.get("order", "")), "pause_pursuit")
	w.world_time = 13
	assert_false(AIPresence.get_pending_order(w, "char_a").is_empty(), "3 天内有效")
	w.world_time = 14
	assert_true(AIPresence.get_pending_order(w, "char_a").is_empty(), "超过 3 天自动作废")
	AIPresence.set_pause_pursuit(w, "char_a", 19)
	assert_true(AIPresence.is_pause_pursuit(w, "char_a"))
	w.world_time = 20
	assert_false(AIPresence.is_pause_pursuit(w, "char_a"))

func test_latest_decision_reads_last_history_entry() -> void:
	var c := CharacterInstance.new()
	assert_true(AIPresence.latest_decision(c).is_empty())
	c.decision_history.append({"world_day": 3, "action_label": "先救人", "reason": "不忍见死不救", "source": "ai"})
	c.decision_history.append({"world_day": 8, "action_label": "暂离寻药", "reason": "寻药救治师父", "source": "ai"})
	var latest := AIPresence.latest_decision(c)
	assert_eq(str(latest.get("label", "")), "暂离寻药")
	assert_eq(int(latest.get("day", 0)), 8)
	assert_true(str(latest.get("reason", "")).contains("寻药"))