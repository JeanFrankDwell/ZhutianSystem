class_name BuildPanelPresenter
extends RefCounted
## 建造面板协调者：只读取管理器状态并整理卡片显示数据，不复制价格或解锁规则。

var _building_manager: Node = null

func setup(building_manager: Node) -> void:
	_building_manager = building_manager

func get_card_data(building_id: String) -> Dictionary:
	if _building_manager == null:
		return {}
	var def: BuildingDefinition = _building_manager.get_definition(building_id)
	if def == null:
		return {}
	var existing: BuildingInstance = _building_manager.get_instance_by_building_id(building_id)
	var built: bool = bool(def.unique) and existing != null
	var reason: String = str(_building_manager.get_build_block_reason(building_id))
	return {
		"building_id": def.id,
		"display_name": def.display_name,
		"icon": BuildingView.get_building_texture(def.id),
		"cost": int(def.base_cost),
		"effect_text": str(_building_manager.get_preview_effect_text(def.id)),
		"can_build": reason == "" and not built,
		"built": built,
		"reason": reason,
	}

func get_visible_building_ids(selected_category: String, is_disclosed: Callable = Callable()) -> Array[String]:
	var result: Array[String] = []
	if _building_manager == null:
		return result
	for def in _building_manager.get_all_definitions():
		if selected_category != "all" and def.category != selected_category:
			continue
		if is_disclosed.is_valid() and not bool(is_disclosed.call(def.id)):
			continue
		result.append(def.id)
	return result
