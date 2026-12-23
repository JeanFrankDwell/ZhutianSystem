class_name EquipmentManager
extends RefCounted
## 超品道具与单一归属管理（MVP 0.8）。
## 每件超品道具只允许位于一个位置：treasury / equipped / barrier / carried。
## 所有获取、装备、卸下、嵌入结界与转移均记录历史；同一获取事件只结算一次。

const CONFIG_PATH := "res://data/equipment.json"

static var _config: Dictionary = {}
static var _config_loaded: bool = false
static var _instances: Dictionary = {}
static var _claimed_keys: Dictionary = {}
static var _next_seq: int = 0

static func reset_runtime_state() -> void:
	_instances = {}
	_claimed_keys = {}
	_next_seq = 0

static func get_config() -> Dictionary:
	if not _config_loaded:
		_config_loaded = true
		_config = _load_json(CONFIG_PATH)
	return _config

static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

static func get_all_definitions() -> Array:
	var cfg := get_config()
	var out: Array = []
	var raw = cfg.get("items", [])
	if typeof(raw) == TYPE_ARRAY:
		for d in raw:
			if typeof(d) == TYPE_DICTIONARY:
				out.append(d)
	return out

static func get_definition(def_id: String) -> Dictionary:
	for d in get_all_definitions():
		if str(d.get("id", "")) == def_id:
			return d
	return {}

static func get_barrier_sockets() -> int:
	return int(get_config().get("barrier_sockets", 2))

static func grant_instance(def_id: String, options: Dictionary = {}) -> Dictionary:
	var def := get_definition(def_id)
	if def.is_empty():
		return {"ok": false, "reason": "未知道具定义：" + def_id}
	var event_key: String = str(options.get("acquisition_event_id", ""))
	if event_key != "" and _claimed_keys.has(event_key):
		var existing_id: String = str(_claimed_keys[event_key])
		return {"ok": true, "already_granted": true, "instance_id": existing_id, "instance": _instances.get(existing_id, {})}
	_next_seq += 1
	var instance_id: String = "equip_%04d" % _next_seq
	var tick: int = int(options.get("tick", 0))
	var instance: Dictionary = {
		"instance_id": instance_id,
		"definition_id": def_id,
		"name": str(def.get("name", def_id)),
		"item_type": str(def.get("item_type", "")),
		"rarity": str(def.get("rarity", "超品")),
		"origin_world_id": str(options.get("origin_world_id", "")),
		"origin_character_id": str(options.get("origin_character_id", "")),
		"acquisition_source": str(options.get("acquisition_source", "未知来源")),
		"acquisition_event_id": event_key,
		"acquired_tick": tick,
		"current_owner_id": str(options.get("current_owner_id", "treasury")),
		"location": str(options.get("location", "treasury")),
		"equipped_by": "",
		"passive_effects": (def.get("passive_effects", {}) as Dictionary).duplicate(true) if typeof(def.get("passive_effects", {})) == TYPE_DICTIONARY else {},
		"active_triggers": (def.get("active_triggers", []) as Array).duplicate(true) if typeof(def.get("active_triggers", [])) == TYPE_ARRAY else [],
		"history": [{
			"action": "acquired",
			"source": str(options.get("acquisition_source", "未知来源")),
			"event_id": event_key,
			"tick": tick,
			"world_id": str(options.get("origin_world_id", "")),
			"character_id": str(options.get("origin_character_id", "")),
		}],
	}
	_instances[instance_id] = instance
	if event_key != "":
		_claimed_keys[event_key] = instance_id
	return {"ok": true, "already_granted": false, "instance_id": instance_id, "instance": instance.duplicate(true)}

static func get_instance(instance_id: String) -> Dictionary:
	return _instances.get(instance_id, {})

static func get_all_instances() -> Array:
	var out: Array = []
	for id in _instances:
		out.append(_instances[id])
	out.sort_custom(func(a, b): return str(a.get("instance_id", "")) < str(b.get("instance_id", "")))
	return out

static func has_any_owned() -> bool:
	return not _instances.is_empty()

static func get_instances_at(location: String, owner_id: String = "") -> Array:
	var out: Array = []
	for id in _instances:
		var inst: Dictionary = _instances[id]
		if str(inst.get("location", "")) != location:
			continue
		if owner_id != "" and str(inst.get("equipped_by", "")) != owner_id and str(inst.get("current_owner_id", "")) != owner_id:
			continue
		out.append(inst.duplicate(true))
	return out

static func get_treasury_instances() -> Array:
	return get_instances_at("treasury")

static func get_equipped(owner_id: String) -> Array:
	return get_instances_at("equipped", owner_id)

static func get_barrier_instances() -> Array:
	return get_instances_at("barrier")

static func equip(instance_id: String, owner_id: String) -> Dictionary:
	if owner_id == "":
		return {"ok": false, "reason": "缺少装备者"}
	var inst: Dictionary = _instances.get(instance_id, {})
	if inst.is_empty():
		return {"ok": false, "reason": "道具不存在"}
	var loc: String = str(inst.get("location", ""))
	if loc == "equipped" and str(inst.get("equipped_by", "")) == owner_id:
		return {"ok": true, "reason": "已装备"}
	if loc != "treasury":
		return {"ok": false, "reason": "道具当前位于 " + loc + "，请先卸下或移出"}
	inst["location"] = "equipped"
	inst["equipped_by"] = owner_id
	inst["current_owner_id"] = owner_id
	(inst["history"] as Array).append({"action": "equipped", "owner_id": owner_id})
	return {"ok": true, "instance": inst.duplicate(true)}

static func unequip(instance_id: String) -> Dictionary:
	var inst: Dictionary = _instances.get(instance_id, {})
	if inst.is_empty():
		return {"ok": false, "reason": "道具不存在"}
	if str(inst.get("location", "")) != "equipped":
		return {"ok": false, "reason": "道具未处于装备状态"}
	var prev: String = str(inst.get("equipped_by", ""))
	inst["location"] = "treasury"
	inst["equipped_by"] = ""
	inst["current_owner_id"] = "treasury"
	(inst["history"] as Array).append({"action": "unequipped", "from": prev})
	return {"ok": true, "instance": inst.duplicate(true)}

static func install_barrier(instance_id: String) -> Dictionary:
	var inst: Dictionary = _instances.get(instance_id, {})
	if inst.is_empty():
		return {"ok": false, "reason": "道具不存在"}
	var def := get_definition(str(inst.get("definition_id", "")))
	if not bool(def.get("barrier_socket_allowed", false)):
		return {"ok": false, "reason": "该道具无法嵌入神域结界"}
	var loc: String = str(inst.get("location", ""))
	if loc == "barrier":
		return {"ok": true, "reason": "已嵌入结界"}
	if loc != "treasury":
		return {"ok": false, "reason": "请先将道具放回宝库"}
	if get_barrier_instances().size() >= get_barrier_sockets():
		return {"ok": false, "reason": "结界嵌槽已满（%d/%d）" % [get_barrier_instances().size(), get_barrier_sockets()]}
	inst["location"] = "barrier"
	inst["equipped_by"] = "barrier"
	inst["current_owner_id"] = "barrier"
	(inst["history"] as Array).append({"action": "installed_barrier"})
	return {"ok": true, "instance": inst.duplicate(true)}

static func remove_from_barrier(instance_id: String) -> Dictionary:
	var inst: Dictionary = _instances.get(instance_id, {})
	if inst.is_empty():
		return {"ok": false, "reason": "道具不存在"}
	if str(inst.get("location", "")) != "barrier":
		return {"ok": false, "reason": "道具未嵌入结界"}
	inst["location"] = "treasury"
	inst["equipped_by"] = ""
	inst["current_owner_id"] = "treasury"
	(inst["history"] as Array).append({"action": "removed_from_barrier"})
	return {"ok": true, "instance": inst.duplicate(true)}

static func get_owner_location(instance_id: String) -> Dictionary:
	var inst: Dictionary = _instances.get(instance_id, {})
	if inst.is_empty():
		return {}
	return {"location": str(inst.get("location", "")), "owner": str(inst.get("equipped_by", "")) if str(inst.get("location", "")) == "equipped" else str(inst.get("current_owner_id", ""))}

static func get_equipment_bundle_for(owner_id: String) -> Dictionary:
	var bundle: Dictionary = {
		"items": [], "attack_multiplier": 1.0, "defense_multiplier": 1.0,
		"basic_attack_pierce": 0.0, "projectile_pierce": 0, "demon_damage_bonus": 0.0,
		"poison_duration_multiplier": 1.0, "poison_damage_multiplier": 1.0,
		"corruption_exposure_multiplier": 1.0, "revive_once": false, "revive_hp_ratio": 0.35,
		"triggers": [],
	}
	for inst in get_equipped(owner_id):
		bundle["items"].append({"instance_id": str(inst.get("instance_id", "")), "definition_id": str(inst.get("definition_id", "")), "name": str(inst.get("name", ""))})
		var p: Dictionary = inst.get("passive_effects", {})
		bundle["attack_multiplier"] = float(bundle["attack_multiplier"]) * float(p.get("attack_multiplier", 1.0))
		bundle["defense_multiplier"] = float(bundle["defense_multiplier"]) * float(p.get("defense_multiplier", 1.0))
		bundle["basic_attack_pierce"] = maxf(float(bundle["basic_attack_pierce"]), float(p.get("basic_attack_pierce", 0.0)))
		bundle["projectile_pierce"] = int(bundle["projectile_pierce"]) + int(p.get("projectile_pierce", 0))
		bundle["demon_damage_bonus"] = float(bundle["demon_damage_bonus"]) + float(p.get("demon_damage_bonus", 0.0))
		bundle["poison_duration_multiplier"] = float(bundle["poison_duration_multiplier"]) * float(p.get("poison_duration_multiplier", 1.0))
		bundle["poison_damage_multiplier"] = float(bundle["poison_damage_multiplier"]) * float(p.get("poison_damage_multiplier", 1.0))
		bundle["corruption_exposure_multiplier"] = float(bundle["corruption_exposure_multiplier"]) * float(p.get("corruption_exposure_multiplier", 1.0))
		for trig in inst.get("active_triggers", []):
			if typeof(trig) == TYPE_DICTIONARY:
				bundle["triggers"].append(trig.duplicate(true))
				if str(trig.get("type", "")) == "revive_once":
					bundle["revive_once"] = true
					bundle["revive_hp_ratio"] = float(trig.get("hp_ratio", 0.35))
	return bundle

static func get_barrier_bundle() -> Dictionary:
	var bundle: Dictionary = {
		"max_hp_multiplier": 1.0, "damage_multiplier": 1.0, "corruption_exposure_multiplier": 1.0,
		"items": [], "triggers": [],
	}
	for inst in get_barrier_instances():
		bundle["items"].append({"instance_id": str(inst.get("instance_id", "")), "name": str(inst.get("name", ""))})
		var p: Dictionary = inst.get("passive_effects", {})
		bundle["max_hp_multiplier"] = float(bundle["max_hp_multiplier"]) * float(p.get("barrier_max_hp_multiplier", 1.0))
		bundle["damage_multiplier"] = float(bundle["damage_multiplier"]) * float(p.get("barrier_damage_multiplier", 1.0))
		bundle["corruption_exposure_multiplier"] = float(bundle["corruption_exposure_multiplier"]) * float(p.get("corruption_exposure_multiplier", 1.0))
		# 结界的触发型效果（星河加固/长明照世）与被动字段同源，数值统一由 passive_effects 结算，避免重复乘算。
		bundle["triggers"].append({"definition_id": str(inst.get("definition_id", "")), "instance_id": str(inst.get("instance_id", ""))})
	return bundle

static func collect_save_state() -> Dictionary:
	return {
		"instances": _instances.duplicate(true),
		"claimed_keys": _claimed_keys.duplicate(true),
		"next_seq": _next_seq,
	}

static func restore_save_state(data: Dictionary) -> void:
	reset_runtime_state()
	if typeof(data.get("instances", {})) == TYPE_DICTIONARY:
		for id in data["instances"]:
			if typeof(data["instances"][id]) == TYPE_DICTIONARY:
				_instances[str(id)] = (data["instances"][id] as Dictionary).duplicate(true)
	if typeof(data.get("claimed_keys", {})) == TYPE_DICTIONARY:
		_claimed_keys = (data["claimed_keys"] as Dictionary).duplicate(true)
	_next_seq = int(data.get("next_seq", _instances.size()))
	# 一致性修复：单一归属位置，防止读档后处于非法双位置
	for id in _instances:
		var inst: Dictionary = _instances[id]
		var loc: String = str(inst.get("location", "treasury"))
		if not ["treasury", "equipped", "barrier", "carried"].has(loc):
			inst["location"] = "treasury"
		if loc == "equipped" and str(inst.get("equipped_by", "")) == "":
			inst["location"] = "treasury"
			inst["current_owner_id"] = "treasury"
		if loc == "barrier":
			inst["equipped_by"] = "barrier"
			inst["current_owner_id"] = "barrier"
