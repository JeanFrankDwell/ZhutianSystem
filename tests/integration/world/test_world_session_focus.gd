extends "res://tests/fixtures/bound_host.gd"

func test_focus_host_rejects_invalid_targets_without_changing_focus() -> void:
	assert_true(session.has_method("request_focus_host"), "会话控制器应统一校验跟随目标")
	if not session.has_method("request_focus_host"):
		return
	assert_eq(session.get_current_world().focus_host().character_id, host.character_id)
	assert_false(session.request_focus_host(WORLD_ID, "missing_character"), "不存在人物不可跟随")
	assert_eq(session.get_current_world().focus_host().character_id, host.character_id)
	var unbound: CharacterInstance = null
	for character: CharacterInstance in world.characters:
		if character.system_id == "" and not character.is_competitor:
			unbound = character
			break
	if unbound != null:
		assert_false(session.request_focus_host(WORLD_ID, unbound.character_id), "未绑定人物不可作为跟随宿主")
	assert_false(session.request_focus_host("missing_world", host.character_id), "未连接世界不可跟随")
	assert_eq(session.get_current_world().focus_host().character_id, host.character_id)

func test_focus_host_sets_bound_valid_host_once() -> void:
	if not session.has_method("request_focus_host"):
		assert_true(false, "会话控制器应统一校验跟随目标")
		return
	var changed: Array[String] = []
	session.session_changed.connect(func(world_id: String, _in_world: bool) -> void: changed.append(world_id))
	assert_true(session.request_focus_host(WORLD_ID, host.character_id))
	assert_eq(world.world_flags.get("focus_host", ""), host.character_id)
	assert_eq(world.focus_host().character_id, host.character_id)
	assert_eq(changed, [], "仅切换聚焦宿主不重启世界会话")

func test_focus_host_rejects_other_connected_world() -> void:
	var worlds: Node = main.get_node("WorldManager")
	var other_world: WorldInstance = WorldGenerator.generate(
		worlds.get_definition("qingyun_world"), SEED + 1, "tdd_other_world", 1,
		{"competition": false, "corruption": false, "corruption_roll": false}
	)
	worlds.restore_state([], [world, other_world], 20, "", 1)
	var selected: CharacterInstance = other_world.get_character(other_world.candidate_host_ids[0])
	var sentinel: CharacterInstance = other_world.get_character(other_world.candidate_host_ids[1])
	selected.system_id = "test_bound_system"
	other_world.world_flags["focus_host"] = sentinel.character_id

	assert_eq(session.current_world_id, WORLD_ID)
	assert_false(
		session.request_focus_host(other_world.world_id, selected.character_id),
		"非当前观察世界不可修改跟随宿主"
	)
	assert_eq(other_world.world_flags.get("focus_host", ""), sentinel.character_id)
