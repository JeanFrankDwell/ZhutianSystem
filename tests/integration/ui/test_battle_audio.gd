extends "res://tests/fixtures/bound_host.gd"
## 战斗结果音频：普通战报开始前清掉上一场入侵结果，胜利音按战报去重。

func _victory_record(battle_id: String) -> Dictionary:
	return {
		"battle_id": battle_id,
		"battle_seed": 123,
		"settlement_id": "settle_" + battle_id,
		"final_result": {
			"outcome": "victory", "winner_id": host.character_id, "loser_id": "npc_enemy",
			"duration": 1.0, "final_hp": {}, "dead": [], "escaped": [],
		},
		"combatants": [{"character_id": host.character_id, "name": host.name}],
		"source": {"type": "npc_feud"},
		"record_type": "full",
		"actions": [], "damage_events": [], "battle_log": [],
	}

func _cleanup_result(panel: BattlePanel, rec: Dictionary) -> void:
	world.battle_history.erase(rec)
	if panel.visible:
		panel._finish_close()

func test_normal_result_clears_previous_invasion_state_and_dedupes_victory_sfx() -> void:
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	var bid: String = "audio_test_normal"
	var rec: Dictionary = _victory_record(bid)
	world.battle_history.append(rec)
	panel._is_invasion = true
	panel._host_id = ""
	panel._invasion_result = {"outcome": "victory"}
	panel._victory_sfx_played.clear()
	assert_true(panel.show_result_for(WORLD_ID, bid), "应能展示普通战报")
	assert_false(panel._is_invasion, "普通战报应清掉上一场入侵结果标记")
	assert_eq(panel._host_id, host.character_id, "普通战报展示前应恢复玩家宿主")
	var key: String = "%s|%s|123|settle_%s" % [WORLD_ID, bid, bid]
	assert_true(panel._victory_sfx_played.has(key), "玩家获胜的普通战报应播放一次胜利音")
	assert_true(panel.show_result_for(WORLD_ID, bid), "同一战报应能重复打开")
	assert_eq(panel._victory_sfx_played.size(), 1, "同一战报重复展示不应再次播放胜利音")
	_cleanup_result(panel, rec)

func test_stale_invasion_victory_does_not_make_normal_defeat_play_victory_sfx() -> void:
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	var bid: String = "audio_test_defeat"
	var rec: Dictionary = _victory_record(bid)
	rec["final_result"]["outcome"] = "defeat"
	rec["final_result"]["winner_id"] = "npc_enemy"
	rec["final_result"]["loser_id"] = host.character_id
	world.battle_history.append(rec)
	panel._is_invasion = true
	panel._host_id = host.character_id
	panel._invasion_result = {"outcome": "victory"}
	panel._victory_sfx_played.clear()
	assert_true(panel.show_result_for(WORLD_ID, bid), "应能展示普通战报")
	assert_false(panel._is_invasion, "普通战报应清掉上一场入侵结果标记")
	assert_true(panel._victory_sfx_played.is_empty(), "普通战报失败时不得沿用上一场入侵的胜利状态播放胜利音")
	_cleanup_result(panel, rec)
