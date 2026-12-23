class_name CorruptionSource
extends RefCounted
## 天魔污染源（裂隙 / 污染秘境 / 被侵蚀的强者 / 污染道具）。

var source_id: String = ""
var source_type: String = "demon_rift"
var region_id: String = ""
var strength: float = 1.0
var active: bool = true
var sealed: bool = false
var purification_requirements: Dictionary = {}
var next_update_day: int = 0
var host_id: String = ""
var item_id: String = ""
var created_day: int = 0
var sealed_day: int = -1
var discovered: bool = false

static func from_dict(data: Dictionary) -> CorruptionSource:
	var s := CorruptionSource.new()
	s.source_id = str(data.get("source_id", ""))
	s.source_type = str(data.get("source_type", "demon_rift"))
	s.region_id = str(data.get("region_id", ""))
	s.strength = maxf(0.1, float(data.get("strength", 1.0)))
	s.active = bool(data.get("active", true))
	s.sealed = bool(data.get("sealed", false))
	s.purification_requirements = (data.get("purification_requirements", {}) as Dictionary).duplicate(true) if typeof(data.get("purification_requirements", {})) == TYPE_DICTIONARY else {}
	s.next_update_day = int(data.get("next_update_day", 0))
	s.host_id = str(data.get("host_id", ""))
	s.item_id = str(data.get("item_id", ""))
	s.created_day = int(data.get("created_day", 0))
	s.sealed_day = int(data.get("sealed_day", -1))
	s.discovered = bool(data.get("discovered", false))
	return s

static func from_any(raw) -> CorruptionSource:
	if raw is CorruptionSource:
		return raw
	if typeof(raw) == TYPE_DICTIONARY:
		return from_dict(raw)
	return null

func to_dict() -> Dictionary:
	return {
		"source_id": source_id, "source_type": source_type, "region_id": region_id,
		"strength": strength, "active": active, "sealed": sealed,
		"purification_requirements": purification_requirements.duplicate(true),
		"next_update_day": next_update_day, "host_id": host_id, "item_id": item_id,
		"created_day": created_day, "sealed_day": sealed_day, "discovered": discovered,
	}

func is_effective() -> bool:
	return active and not sealed

func get_definition() -> Dictionary:
	var defs: Dictionary = CorruptionManager.get_config().get("source_defs", {})
	var d = defs.get(source_type, {})
	return d if typeof(d) == TYPE_DICTIONARY else {}
