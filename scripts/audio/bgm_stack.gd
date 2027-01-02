extends RefCounted
class_name BgmStack
## 背景音乐叠加层纯逻辑：基础曲之上可压入带 owner 的临时曲，关闭时按层恢复。

var _base_track: String = ""
var _layers: Array[Dictionary] = []

func set_base(track: String) -> bool:
	if track == _base_track:
		return false
	_base_track = track
	_layers.clear()
	return true

func get_base_track() -> String:
	return _base_track

func push(track: String, owner: StringName) -> bool:
	if track == "" or owner == &"":
		return false
	var layers: Array[Dictionary] = []
	for layer in _layers:
		if StringName(layer.get("owner", &"")) != owner:
			layers.append(layer)
	layers.append({"track": track, "owner": owner})
	_layers = layers
	return true

func pop(owner: StringName) -> bool:
	if owner == &"":
		return false
	for index in range(_layers.size() - 1, -1, -1):
		if StringName(_layers[index].get("owner", &"")) == owner:
			_layers.remove_at(index)
			return true
	return false

func stop_all() -> void:
	_base_track = ""
	_layers.clear()

func get_active_track() -> String:
	if not _layers.is_empty():
		return str(_layers[_layers.size() - 1].get("track", ""))
	return _base_track

func has_owner(owner: StringName) -> bool:
	for layer in _layers:
		if StringName(layer.get("owner", &"")) == owner:
			return true
	return false

func get_layers() -> Array[Dictionary]:
	return _layers.duplicate(true)
