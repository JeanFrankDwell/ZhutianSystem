class_name BattleResultCard
extends PanelContainer
## 战果卡：固定标题、摘要、详情、叙事和操作；BattlePanel 只负责绑定与流程。

@onready var title_label: Label = %BattleResultTitle
@onready var summary_label: Label = %BattleResultSummary
@onready var detail_text: RichTextLabel = %BattleResultDetails
@onready var narrative_text: RichTextLabel = %BattleResultNarrative
@onready var replay_button: Button = %BattleReplayButton
@onready var close_button: Button = %BattleResultCloseButton

func bind_result(title: String, summary: String, details: String, narrative: String) -> void:
	title_label.text = title
	summary_label.text = summary
	detail_text.text = details
	narrative_text.text = narrative
	bind_defense_review({})

func defense_timeline(record: Dictionary) -> String:
	var defenders := {}
	for unit in record.get("combatants", []):
		if unit is Dictionary and int(unit.get("team_id", -1)) == 0:
			defenders[unit.get("character_id", "")] = unit.get("name", "守卫")
	var lines: Array[String] = []
	for entry in record.get("battle_log", []):
		if not entry is Dictionary or entry.get("kind") not in ["death", "defeated", "life_guard_triggered", "equipment_revive"]:
			continue
		var id := str(entry.get("character_id", ""))
		var time := float(entry.get("time", 0))
		if id == "__barrier__":
			lines.append("%.2f 秒　神域结界破碎" % time)
		elif defenders.has(id):
			var event := "失去战斗力"
			if entry.kind == "life_guard_triggered":
				event = "触发护命，撤离战场"
			elif entry.kind == "equipment_revive":
				event = "触发装备复生"
			lines.append("%.2f 秒　%s%s" % [time, defenders[id], event])
	return "\n".join(lines)

func bind_defense_review(result: Dictionary) -> void:
	var failed := not result.is_empty() and str(result.get("outcome", "")) in ["defeat", "draw"]
	%AdjustDefense.visible = failed
	%DefenseTreasury.visible = failed
	if not failed:
		return
	var analysis: Dictionary = result.get("analysis", {})
	var reason := str(result.get("failure_reason", ""))
	var tip := "防线失守 · 查看战报，再到演武场验证新阵容。"
	match reason:
		"barrier_broken", "神域结界被击破":
			tip = "结界被击破 · 试用守御阵型保护结界，或升级结界。"
		"all_defenders_down", "防线飞升者全部失去战斗力":
			tip = "全员失去战力 · 等待伤势恢复，检查前卫装备与护命效果。"
		"timeout", "waves_not_cleared", "防守超时，未能清除全部魔潮", "战斗陷入僵持":
			tip = "未能清除魔潮 · 到演武场比较不同输出阵容。"
	summary_label.text = tip
	if analysis.has("waves_total"):
		summary_label.text += "  魔潮 %d/%d" % [analysis.get("waves_spawned", 0), analysis.waves_total]
