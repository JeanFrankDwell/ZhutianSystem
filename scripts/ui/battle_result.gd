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
