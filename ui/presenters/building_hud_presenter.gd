class_name BuildingHudPresenter
extends RefCounted
## 建筑 HUD 数据协调者：管理列表、选中详情和组合只读取管理器给出的结果。

var _building_manager: Node = null

func setup(building_manager: Node) -> void:
	_building_manager = building_manager

func get_manage_items() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _building_manager == null:
		return result
	for inst: BuildingInstance in _building_manager.get_all_buildings():
		var def: BuildingDefinition = _building_manager.get_definition(inst.building_id)
		result.append({
			"instance_id": inst.instance_id,
			"label_text": "%s  Lv.%d" % [def.display_name if def != null else inst.building_id, inst.level],
		})
	return result

func get_detail_data(instance_id: String) -> Dictionary:
	if _building_manager == null or instance_id == "":
		return {"visible": false}
	var inst: BuildingInstance = _building_manager.get_building(instance_id)
	if inst == null:
		return {"visible": false}
	var def: BuildingDefinition = _building_manager.get_definition(inst.building_id)
	var reason: String = str(_building_manager.get_upgrade_block_reason(instance_id))
	var next_text: String = str(_building_manager.get_next_level_effect_text(instance_id))
	var special_names: Dictionary = {
		"observatory": "打开观测台",
		"projection_gate": "打开投射门",
		"system_lab": "打开研究院",
		"ascension_platform": "打开飞升台",
		"celestial_treasury": "打开神庭宝库",
		"training_arena": "打开神庭演武场",
		"divine_barrier": "打开神域结界",
	}
	var special_text: String = str(special_names.get(inst.building_id, ""))
	return {
		"visible": true,
		"display_name": def.display_name if def != null else inst.building_id,
		"description": def.description if def != null else "",
		"icon": BuildingView.get_building_texture(inst.building_id),
		"level_text": "等级：Lv.%d / %d" % [inst.level, def.max_level if def != null else inst.level],
		"current_text": "当前效果：%s" % str(_building_manager.get_effect_text(instance_id)),
		"next_text": "下一级效果：%s" % (next_text if next_text != "" else "已达最高等级"),
		"cost_text": "升级所需：%d 信仰" % int(_building_manager.get_upgrade_cost(instance_id)),
		"reason": reason,
		"can_upgrade": reason == "",
		"special_text": special_text,
	}

func get_combo_data() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _building_manager == null:
		return result
	for combo in _building_manager.get_active_combos():
		result.append({
			"combo_id": str(combo.get("id", "")),
			"title": "◆ %s" % str(combo.get("name", combo.get("id", ""))),
			"description": str(combo.get("description", "")),
			"color": str(combo.get("color", "#ffd166")),
		})
	return result
