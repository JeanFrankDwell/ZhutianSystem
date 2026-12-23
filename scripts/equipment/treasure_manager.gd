class_name TreasureManager
extends RefCounted
## 超品道具获取渠道（MVP 0.8）。所有渠道均通过真实世界/人物数据结算，并以事件键保证只结算一次。

const ALL_ITEMS := ["star_slayer_sword", "zhenyue_ding", "jiuxiao_leiyin", "wandu_zhu", "huisheng_lian", "pomo_gong", "xinghe_zhenpan", "changming_deng"]
const CHANNELS := ["top_secret_realm", "polluted_strong_loot", "world_purification_reward", "special_world_event", "ascension_carry", "host_gift"]

static func get_channels() -> Array:
	return CHANNELS.duplicate()

static func pick_item_for_key(pool: Array, key: String) -> String:
	var arr: Array = pool if not pool.is_empty() else ALL_ITEMS
	if arr.is_empty():
		return ""
	var idx: int = absi(hash(key)) % arr.size()
	return str(arr[idx])

static func grant_top_secret_realm(world_id: String, character_id: String, reward_key: String, tick: int = 0) -> Dictionary:
	var pool: Array = ["pomo_gong", "xinghe_zhenpan", "changming_deng", "star_slayer_sword"]
	var def_id := pick_item_for_key(pool, reward_key)
	return EquipmentManager.grant_instance(def_id, {
		"acquisition_source": "顶级秘境探索", "acquisition_event_id": "secret_realm:" + reward_key,
		"origin_world_id": world_id, "origin_character_id": character_id, "tick": tick,
	})

static func grant_polluted_strong_loot(world_id: String, character_id: String, reward_key: String, tick: int = 0) -> Dictionary:
	var pool: Array = ["wandu_zhu", "huisheng_lian", "zhenyue_ding"]
	var def_id := pick_item_for_key(pool, reward_key)
	return EquipmentManager.grant_instance(def_id, {
		"acquisition_source": "污染强者战利品", "acquisition_event_id": "polluted_loot:" + reward_key,
		"origin_world_id": world_id, "origin_character_id": character_id, "tick": tick,
	})

static func grant_world_purification_reward(world_id: String, reward_key: String, tick: int = 0, star: int = 1) -> Dictionary:
	var pool: Array = ["changming_deng", "xinghe_zhenpan", "jiuxiao_leiyin", "huisheng_lian"]
	var def_id := pick_item_for_key(pool, reward_key)
	return EquipmentManager.grant_instance(def_id, {
		"acquisition_source": "世界净化奖励", "acquisition_event_id": "purify_reward:" + reward_key,
		"origin_world_id": world_id, "origin_character_id": "", "tick": tick,
	})

static func grant_special_world_event(world_id: String, event_id: String, tick: int = 0, def_id: String = "") -> Dictionary:
	var chosen: String = def_id if def_id != "" else pick_item_for_key(ALL_ITEMS, "event:" + event_id)
	return EquipmentManager.grant_instance(chosen, {
		"acquisition_source": "特殊世界事件", "acquisition_event_id": "world_event:" + event_id,
		"origin_world_id": world_id, "origin_character_id": "", "tick": tick,
	})

static func grant_ascension_carry(ascended_id: String, origin_world_id: String, origin_character_id: String, carried_items: Array, tick: int = 0) -> Array:
	var results: Array = []
	var idx: int = 0
	for raw in carried_items:
		idx += 1
		var def_id: String = ""
		if typeof(raw) == TYPE_DICTIONARY:
			def_id = str(raw.get("definition_id", raw.get("id", "")))
		else:
			def_id = str(raw)
		if EquipmentManager.get_definition(def_id).is_empty():
			continue
		var res := EquipmentManager.grant_instance(def_id, {
			"acquisition_source": "宿主飞升携带", "acquisition_event_id": "ascend_carry:%s:%d:%s" % [ascended_id, idx, def_id],
			"origin_world_id": origin_world_id, "origin_character_id": origin_character_id, "tick": tick,
		})
		if bool(res.get("ok", false)) and str(res.get("instance_id", "")) != "":
			EquipmentManager.equip(str(res.get("instance_id", "")), ascended_id)
		results.append(res)
	return results

static func grant_host_gift(character_or_id, def_id: String, reward_key: String, tick: int = 0, origin_world_id: String = "") -> Dictionary:
	var cid: String = ""
	var ch: CharacterInstance = null
	if character_or_id is CharacterInstance:
		ch = character_or_id
		cid = ch.character_id
		if origin_world_id == "" and ch.world_id != "":
			origin_world_id = ch.world_id
	elif character_or_id != null:
		cid = str(character_or_id)
	var chosen: String = def_id if def_id != "" else pick_item_for_key(ALL_ITEMS, "gift:" + reward_key)
	return EquipmentManager.grant_instance(chosen, {
		"acquisition_source": "宿主主动赠予主神", "acquisition_event_id": "host_gift:" + reward_key,
		"origin_world_id": origin_world_id, "origin_character_id": cid, "tick": tick,
	})
