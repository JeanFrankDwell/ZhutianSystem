class_name SupplierInstance
extends RefCounted
## 轻量级其他神域供应商：只模拟来源、系统归属与基础策略，
## 不展开完整神域经营（MVP 0.6 范围）。由世界存档保存。

var supplier_id: String = ""
var name: String = ""
var personality: String = ""
var alignment: String = ""
var strategy: String = ""
var deployed_system_ids: Array = []
var known_world_ids: Array = []

func to_dict() -> Dictionary:
	return {
		"supplier_id": supplier_id,
		"name": name,
		"personality": personality,
		"alignment": alignment,
		"strategy": strategy,
		"deployed_system_ids": deployed_system_ids.duplicate(),
		"known_world_ids": known_world_ids.duplicate(),
	}

static func from_dict(data: Dictionary) -> SupplierInstance:
	var s := SupplierInstance.new()
	s.supplier_id = str(data.get("supplier_id", ""))
	s.name = str(data.get("name", ""))
	s.personality = str(data.get("personality", ""))
	s.alignment = str(data.get("alignment", ""))
	s.strategy = str(data.get("strategy", ""))
	var raw_sys = data.get("deployed_system_ids", [])
	if typeof(raw_sys) == TYPE_ARRAY:
		for sid in raw_sys:
			s.deployed_system_ids.append(str(sid))
	var raw_worlds = data.get("known_world_ids", [])
	if typeof(raw_worlds) == TYPE_ARRAY:
		for wid in raw_worlds:
			s.known_world_ids.append(str(wid))
	return s

func deploy_system(system_id: String, world_id: String) -> void:
	if system_id != "" and not deployed_system_ids.has(system_id):
		deployed_system_ids.append(system_id)
	if world_id != "" and not known_world_ids.has(world_id):
		known_world_ids.append(world_id)

func knows_world(world_id: String) -> bool:
	return known_world_ids.has(world_id)

func get_strategy_label() -> String:
	return "%s（%s / %s）" % [name, personality, strategy]
