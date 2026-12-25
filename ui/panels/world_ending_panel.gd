extends WorldPageView
class_name WorldEndingPageView
## 世界终局：结局摘要固定显示，关键人物、势力与奖励明细只在深层情报解锁后绑定。

var _presenter: RefCounted

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/world_intel_presenter.gd").new(panel_host.world_manager)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.ending_view(panel_host._view_world_id)
	var valid: bool = bool(data.get("valid", false))
	%EndingContent.visible = valid
	%InvalidLabel.visible = not valid
	if not valid:
		return
	%EndingTitle.text = str(data.get("title", ""))
	%WorldOutcome.text = str(data.get("world_outcome", ""))
	%HostOutcome.text = str(data.get("host_outcome", ""))
	var deep: bool = bool(data.get("deep", false))
	%LockedNote.visible = not deep
	%DeepReport.visible = deep
	if not deep:
		return
	var people: Array = data.get("key_people", [])
	var factions: Array = data.get("factions", [])
	var history: Array = data.get("history", [])
	var rewards: Array = data.get("rewards", [])
	%KeyPeopleBody.text = "\n".join(people) if not people.is_empty() else "暂无关键人物记录"
	%FactionBody.text = "\n".join(factions) if not factions.is_empty() else "暂无势力状态"
	%HistoryBody.text = "\n".join(history) if not history.is_empty() else "暂无终局与污染记录"
	%RewardBody.text = "\n".join(rewards) if not rewards.is_empty() else "暂无奖励记录"
