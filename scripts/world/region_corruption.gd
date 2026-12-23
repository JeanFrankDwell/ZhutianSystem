class_name RegionCorruption
extends RefCounted
## 区域污染状态（只保存被污染/被调查过的区域，避免全量保存所有区域）。

var region_id: String = ""
var value: float = 0.0
var stage: int = 0
var corrupted: bool = false
var source_ids: Array = []
var purification_progress: float = 0.0
var resistance: float = 0.0
var last_update_day: int = 0
var discovered: bool = false

static func from_dict(data: Dictionary) -> RegionCorruption:
	var r := RegionCorruption.new()
	r.region_id = str(data.get("region_id", ""))
	r.value = clampf(float(data.get("value", 0.0)), 0.0, 100.0)
	r.stage = int(data.get("stage", CorruptionManager.stage_for_value(r.value)))
	r.corrupted = bool(data.get("corrupted", r.stage > 0))
	var raw_s = data.get("source_ids", [])
	if typeof(raw_s) == TYPE_ARRAY:
		for sid in raw_s:
			if not r.source_ids.has(str(sid)):
				r.source_ids.append(str(sid))
	r.purification_progress = maxf(0.0, float(data.get("purification_progress", 0.0)))
	r.resistance = maxf(0.0, float(data.get("resistance", 0.0)))
	r.last_update_day = int(data.get("last_update_day", 0))
	r.discovered = bool(data.get("discovered", false))
	return r

static func from_any(raw) -> RegionCorruption:
	if raw is RegionCorruption:
		return raw
	if typeof(raw) == TYPE_DICTIONARY:
		return from_dict(raw)
	return null

func to_dict() -> Dictionary:
	return {
		"region_id": region_id, "value": value, "stage": stage, "corrupted": corrupted,
		"source_ids": source_ids.duplicate(), "purification_progress": purification_progress,
		"resistance": resistance, "last_update_day": last_update_day, "discovered": discovered,
	}
