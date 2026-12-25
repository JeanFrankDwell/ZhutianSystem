extends WorldPageView
class_name WorldPollutionPageView
## 世界污染面板：未知时只显示锁态；解锁后才绑定数值、来源与变化记录。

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
	var data: Dictionary = _presenter.pollution_view(panel_host._view_world_id)
	%PollutionTitle.text = str(data.get("title", ""))
	var locked: bool = bool(data.get("locked", true))
	%LockedCard.visible = locked
	%Report.visible = not locked
	if locked:
		%LockedConfidence.text = str(data.get("confidence_line", ""))
		%LockedMessage.text = str(data.get("message", ""))
		return
	%StatsLine.text = str(data.get("stats_line", ""))
	%CrisisLine.text = str(data.get("crisis_line", ""))
	%CrisisLine.visible = str(data.get("crisis_line", "")) != ""
	var sources: Array = data.get("sources", [])
	var regions: Array = data.get("regions", [])
	var changes: Array = data.get("changes", [])
	%SourceHeader.text = "已发现污染源（%d）" % sources.size()
	%SourcesBody.text = "\n".join(sources) if not sources.is_empty() else "未发现污染源"
	%RegionHeader.text = "受污染区域（%d）" % regions.size()
	%RegionsBody.text = "\n".join(regions) if not regions.is_empty() else "暂无受污染区域"
	%ChangeBody.text = "\n".join(changes) if not changes.is_empty() else "暂无变化记录"
