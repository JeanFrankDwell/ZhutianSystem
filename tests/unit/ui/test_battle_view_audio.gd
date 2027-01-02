extends "res://tests/helpers/test_case.gd"
## 战斗视图打击音只跟随新增伤害事件：重复快照不重播，换战斗或时间回退时重置。

func _snapshot(battle_id: String, time: float, total: int, events: Array) -> Dictionary:
	return {"battle_id": battle_id, "time": time, "damage_event_total": total, "damage_events": events}

func _hit(damage: float = 5.0, crit: bool = false) -> Dictionary:
	return {"dodged": false, "dot": false, "final_damage": damage, "crit": crit}

func test_duplicate_snapshot_does_not_replay_damage_sfx() -> void:
	var view := BattleView.new()
	var events: Array = [_hit()]
	view.set_snapshot(_snapshot("battle_a", 0.1, 1, events))
	assert_true(view._last_hit_sfx_msec >= 0, "首次出现伤害事件应播放打击音")
	view._last_hit_sfx_msec = -1000
	view.set_snapshot(_snapshot("battle_a", 0.2, 1, events))
	assert_eq(view._last_hit_sfx_msec, -1000, "重复快照不应重播同一伤害事件")
	view.free()

func test_new_battle_resets_throttle_and_plays_first_hit() -> void:
	var view := BattleView.new()
	var events: Array = [_hit()]
	view.set_snapshot(_snapshot("battle_a", 0.1, 1, events))
	view._last_hit_sfx_msec = Time.get_ticks_msec() + 10000
	view.set_snapshot(_snapshot("battle_b", 0.3, 1, events))
	assert_true(view._last_hit_sfx_msec < Time.get_ticks_msec() + 1000, "换战斗后首击不应被上一场节流吞掉")
	view.free()

func test_ignored_damage_events_do_not_play_sfx() -> void:
	var view := BattleView.new()
	var events: Array = [
		{"dodged": true, "dot": false, "final_damage": 5.0, "crit": false},
		{"dodged": false, "dot": true, "final_damage": 5.0, "crit": false},
		{"dodged": false, "dot": false, "final_damage": 0.0, "crit": false},
	]
	view.set_snapshot(_snapshot("battle_a", 0.1, 3, events))
	assert_eq(view._last_hit_sfx_msec, -1000, "闪避、持续伤害和零伤害不应触发打击音")
	view.free()

func test_appended_damage_event_plays_after_previous_snapshot() -> void:
	var view := BattleView.new()
	view.set_snapshot(_snapshot("battle_a", 0.1, 1, [_hit()]))
	view._last_hit_sfx_msec = -1000
	view.set_snapshot(_snapshot("battle_a", 0.2, 2, [_hit(), _hit(8.0, true)]))
	assert_true(view._last_hit_sfx_msec >= 0, "新增伤害事件应再次播放打击音")
	view.free()
