extends "res://tests/fixtures/bound_host.gd"
## 验证主场景、战斗、飞升与界面语义音效的真实触发点。

var _played_sfx: Array[String] = []

func _record_sfx(sound: String) -> void:
	_played_sfx.append(sound)

func before_each() -> void:
	await super.before_each()
	AudioManager.stop_bgm(0.0)
	AudioManager.set_base_bgm("world", 0.0)
	_played_sfx.clear()
	AudioManager.sfx_played.connect(_record_sfx)

func after_each() -> void:
	if AudioManager.sfx_played.is_connected(_record_sfx):
		AudioManager.sfx_played.disconnect(_record_sfx)
	AudioManager.stop_bgm(0.0)
	AudioManager.stop_all_sfx()
	await super.after_each()

func _victory_record(battle_id: String) -> Dictionary:
	return {
		"battle_id": battle_id,
		"battle_seed": 456,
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

func test_main_scene_selects_world_bgm() -> void:
	assert_eq(AudioManager.get_current_bgm(), "world", "主场景就绪后应播放世界曲")

func test_battle_result_switches_bgm_and_restores_world_on_close() -> void:
	var panel: BattlePanel = main.get_node("BattleLayer/BattlePanel")
	var bid: String = "audio_wiring_battle"
	var rec: Dictionary = _victory_record(bid)
	world.battle_history.append(rec)
	assert_true(panel.show_result_for(WORLD_ID, bid), "应能展示普通战报")
	assert_eq(AudioManager.get_current_bgm(), "battle", "展示战报应切到战斗曲")
	if panel.visible:
		panel.close_panel()
	world.battle_history.erase(rec)
	assert_eq(AudioManager.get_current_bgm(), "world", "关闭战斗面板后应恢复世界曲")

func test_ascension_ritual_pushes_bgm_and_stages_cast_ascend_sfx() -> void:
	var ritual: Control = main.get_node("UI/AscensionRitual")
	var ascended := AscendedCharacter.new()
	ascended.ascended_id = "asc_test_audio"
	ascended.name = "测试飞升者"
	ascended.origin_world_name = "青云界"
	ascended.original_realm_name = "金丹"
	ascended.original_system_id = "sys_test"
	ascended.combat_school = "sword"
	ascended.ascension_rank = "S"
	ascended.ascension_title = "S级飞升者"
	_played_sfx.clear()
	ritual.play(ascended)
	assert_eq(AudioManager.get_current_bgm(), "ascension", "飞升仪式应叠加飞升曲")
	assert_true(_played_sfx.has("cast"), "仪式开场应立即播放开场音")
	assert_false(_played_sfx.has("ascend"), "进入音不应与开场音同时播放")
	await tree.create_timer(0.45).timeout
	assert_true(_played_sfx.has("ascend"), "仪式进入阶段应播放进入音")
	ritual.close()
	assert_eq(AudioManager.get_current_bgm(), "world", "关闭仪式后应恢复世界曲")

func test_main_ui_plays_semantic_sfx_for_actions_and_panels() -> void:
	var main_ui: Control = main.get_node("UI/MainUI")
	var bottom_bar: Control = main_ui.get_node("BottomBar")
	var settings_panel: Control = main_ui.get_node("SettingsPanel")
	main_ui.controller.action_succeeded.emit("move", "移动完成")
	assert_true(_played_sfx.has("ui_confirm"), "移动完成应播放确认音")
	_played_sfx.clear()
	bottom_bar.manage_button.pressed.emit()
	assert_true(_played_sfx.has("ui_open"), "打开管理面板应播放打开音")
	_played_sfx.clear()
	settings_panel.settings_close_button.pressed.emit()
	assert_true(_played_sfx.has("ui_back"), "关闭设置面板应播放返回音")
	_played_sfx.clear()
	settings_panel.grid_check.toggled.emit(true)
	assert_true(_played_sfx.has("ui_toggle"), "切换网格应播放开关音")
