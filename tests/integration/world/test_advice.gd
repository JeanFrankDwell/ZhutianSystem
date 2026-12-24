extends "res://tests/fixtures/bound_host.gd"

func test_advice_expires_after_three_days() -> void:
	var result: Dictionary = intervention.give_advice(WORLD_ID, host.character_id, "cultivate")
	assert_true(result.ok, "发送修炼建议")
	assert_eq(simulation.advance_world_days(WORLD_ID, 3), 3)
	assert_eq(host.pending_advice.get("action"), "cultivate", "到期日当天建议仍有效")
	assert_eq(simulation.advance_world_days(WORLD_ID, 1), 1)
	assert_eq(host.pending_advice, {}, "第 4 天应清除过期建议")

func test_advice_expires_during_battle() -> void:
	assert_true(intervention.give_advice(WORLD_ID, host.character_id, "rest").ok)
	var opponent: CharacterInstance = world.characters[0]
	if opponent == host:
		opponent = world.characters[1]
	var battle: Dictionary = main.get_node("CombatManager").start_battle(
		world, [host.character_id], [opponent.character_id], {"defer_resolution": true})
	assert_true(battle.ok, "创建待结算战斗")
	assert_eq(simulation.advance_world_days(WORLD_ID, 4), 4)
	assert_true(host.in_battle, "参战宿主暂停日常行动")
	assert_eq(host.pending_advice, {}, "建议随世界日到期，不应等宿主恢复行动")

func test_replacing_advice_refreshes_expiry() -> void:
	assert_true(intervention.give_advice(WORLD_ID, host.character_id, "rest").ok)
	simulation.advance_world_days(WORLD_ID, 2)
	assert_true(intervention.give_advice(WORLD_ID, host.character_id, "cultivate").ok)
	session.return_to_main_world()
	assert_false(intervention.give_advice(WORLD_ID, host.character_id, "rest").ok, "观察时不能改写建议")
	simulation.advance_world_days(WORLD_ID, 3)
	assert_eq(host.pending_advice.get("action"), "cultivate", "新建议有独立的有效期")
	simulation.advance_world_days(WORLD_ID, 1)
	assert_eq(host.pending_advice, {}, "观察中的世界照常推进有效期")

func test_save_load_preserves_remaining_advice_days() -> void:
	assert_true(intervention.give_advice(WORLD_ID, host.character_id, "rest").ok)
	simulation.advance_world_days(WORLD_ID, 2)
	assert_true(saves.save_game(), "保存尚余一天的建议")
	simulation.advance_world_days(WORLD_ID, 2)
	assert_eq(host.pending_advice, {})
	assert_true(saves.load_game(), "读取独立测试存档")
	var restored: WorldInstance = main.get_node("WorldManager").get_connected_world(WORLD_ID)
	var restored_host := restored.get_character(host.character_id)
	simulation.advance_world_days(WORLD_ID, 1)
	assert_eq(restored_host.pending_advice.get("action"), "rest", "读档后保留原建议")
	simulation.advance_world_days(WORLD_ID, 1)
	assert_eq(restored_host.pending_advice, {}, "读档不能重置有效期")
