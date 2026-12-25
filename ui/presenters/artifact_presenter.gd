extends RefCounted
## 神器收藏的只读模型与领取操作。领取原子性继续由 GameState / ArtifactManager 持有。

const ABILITY_DESC := {
	"choose_host": "在投射门查看三位候选人的立绘与身世，并自主选择。",
	"world_deep_intel": "解锁世界深层情报：主要势力、势力关系、控制区域、观测到的强者、已识别其他宿主、世界污染等级、已发现污染区域、被侵蚀强者线索与特殊机缘线索。",
	"triple_candidate_exploration": "每次探索世界显现 3 个固定候选世界（均满足观测台星级上限）；仅可择一连接，关闭界面/切换/读档均不刷新候选；放弃整轮后方可重新探索。",
}

var game_state: Node
var world_manager: Node

func _init(state: Node, worlds: Node) -> void:
	game_state = state
	world_manager = worlds

func collection_view() -> Dictionary:
	var available: Array = ArtifactManager.get_available_ruin_quests(game_state, world_manager)
	var quest_names: Array[String] = []
	for raw in available:
		if typeof(raw) == TYPE_DICTIONARY:
			quest_names.append("%s（%s）" % [str(raw.get("name", "")), str(raw.get("quest_name", ""))])
	var items: Array[Dictionary] = []
	for raw in ArtifactManager.get_collection():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var artifact_id: String = str(raw.get("artifact_id", ""))
		var owned: bool = bool(raw.get("owned", false))
		var item: Dictionary = {
			"id": artifact_id,
			"title": "%s ［%s］" % [str(raw.get("name", artifact_id)), "已获得" if owned else "未获得"],
			"owned": owned,
			"description": str(raw.get("description", "")),
			"lore": "神器故事：%s" % str(raw.get("lore", "")),
			"ability": "固定能力：%s" % str(ABILITY_DESC.get(str(raw.get("ability_id", "")), str(raw.get("ability_id", "")))),
			"icon_path": str(raw.get("icon_path", "")),
			"detail": "",
			"block": "",
			"button_text": "",
		}
		if owned:
			var record: Dictionary = raw.get("owned_record", {}) if typeof(raw.get("owned_record", {})) == TYPE_DICTIONARY else {}
			item["detail"] = "获得于 %s · %s" % [str(record.get("acquired_at", "")).replace("T", " "), str(record.get("acquired_from", ""))]
		else:
			var conditions: Dictionary = raw.get("unlock_conditions", {}) if typeof(raw.get("unlock_conditions", {})) == TYPE_DICTIONARY else {}
			var parts: Array[String] = []
			if str(conditions.get("quest_name", "")) != "":
				parts.append("遗迹任务：%s" % str(conditions.get("quest_name", "")))
			if bool(conditions.get("requires_first_faith_return", false)):
				parts.append("完成首次信仰回流%s" % ("（已达成）" if bool(game_state.first_faith_return_done) else "（未达成）"))
			var required_worlds: int = int(conditions.get("requires_connected_worlds", 0))
			if required_worlds > 0:
				parts.append("成功连接 %d 个不同世界（当前 %d）" % [required_worlds, world_manager.get_distinct_connected_world_count()])
			item["detail"] = "解锁条件：%s\n固定能力效果为主游戏流程提供永久加成；不提供升级/升星/随机词条/复制/分解/强化/觉醒。" % " ｜ ".join(parts)
			item["block"] = ArtifactManager.get_claim_block_reason(artifact_id, game_state, world_manager)
			item["button_text"] = "完成遗迹任务并领取 %s" % str(raw.get("name", artifact_id))
		items.append(item)
	return {"available": quest_names, "items": items}

func claim(artifact_id: String) -> Dictionary:
	var result: Dictionary = game_state.request_claim_artifact(artifact_id)
	if bool(result.get("ok", false)):
		return {"ok": true, "message": "已获得神器「%s」（遗迹任务完成，奖励仅结算一次）" % str(result.get("name", artifact_id))}
	return {"ok": false, "message": "无法领取：%s" % str(result.get("reason", "条件不满足"))}
