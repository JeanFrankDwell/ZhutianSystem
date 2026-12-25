extends "res://tests/fixtures/bound_host.gd"

func test_load_accepts_settled_ids_pruned_from_battle_history() -> void:
	var recorder_script = load("res://scripts/combat/battle_recorder.gd")
	for i in range(201):
		var bid := "bt_save_cap_%03d" % i
		recorder_script.append_to_world(world, {
			"battle_id": bid, "final_result": {}, "record_type": "brief",
			"summary": "旧战报", "read_only": true, "settled": true,
		})
		world.settled_battle_ids.append("settle_" + bid)
	assert_eq(world.battle_history.size(), 200, "战斗历史只保留最近 200 条")
	assert_eq(world.settled_battle_ids.size(), 201, "已结算 ID 不会被裁剪")
	assert_false(world.battle_history.any(func(rec: Dictionary) -> bool: return rec.battle_id == "bt_save_cap_000"), "最早战报已移出历史")
	assert_true(saves.save_game(), "保存含裁剪战报的世界")
	assert_true(saves.load_game(), "读档应接受已裁剪历史对应的结算 ID")
	assert_eq(main.get_node("WorldManager").get_connected_world(WORLD_ID).settled_battle_ids.size(), 201, "结算去重集合在读档后完整恢复")
