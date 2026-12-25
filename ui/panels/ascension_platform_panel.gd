extends WorldPageView
class_name AscensionPlatformPageView
## 飞升台：固定摘要、名册入口与候选容器；邀请和接引仍由 AscensionManager 校验。

var _presenter: RefCounted
var _bound: bool = false

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/ascension_presenter.gd").new(
			panel_host.ascension_manager, panel_host.system_manager
		)
	if not _bound:
		_bound = true
		%AllAscendedButton.pressed.connect(panel_host.open_ascended_list)
		%StoryButton.pressed.connect(func() -> void: panel_host.open_ascension_story(""))
		%TreasuryButton.pressed.connect(panel_host.open_celestial_treasury)
		%ArenaButton.pressed.connect(panel_host.open_training_arena)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null:
		return
	var data: Dictionary = _presenter.platform_view()
	%PlatformSummary.text = str(data.get("summary", ""))
	%PlatformDescription.text = str(data.get("platform_line", ""))
	%AllAscendedButton.text = "查看全部飞升者（%d）" % int(data.get("ascended_count", 0))
	%CandidateEmptyLabel.visible = bool(data.get("candidate_empty", false))
	_rebuild_candidates(data.get("candidates", []))
	_rebuild_invitations(data.get("invitations", []))

func _rebuild_candidates(rows: Array) -> void:
	var list: VBoxContainer = %CandidateList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var card_box := VBoxContainer.new()
		card_box.add_theme_constant_override("separation", 5)
		var rank_label := Label.new()
		rank_label.text = "◆ %s ｜ %s" % [str(row.get("rank_symbol", "")), str(row.get("rank_title", ""))]
		rank_label.add_theme_font_size_override("font_size", 13)
		rank_label.add_theme_color_override("font_color", Color.from_string(str(row.get("rank_color", "#ffd76a")), Color(0.96, 0.82, 0.46)))
		card_box.add_child(rank_label)
		var body := Label.new()
		body.text = "\n".join(row.get("lines", []))
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_theme_font_size_override("font_size", 12)
		body.add_theme_color_override("font_color", Color(0.88, 0.90, 0.86))
		card_box.add_child(body)
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 6)
		for raw_action in row.get("actions", []):
			if typeof(raw_action) != TYPE_DICTIONARY:
				continue
			var action: Dictionary = raw_action
			var button: Button = ui_button(str(action.get("label", "")),
				_on_candidate_action.bind(row, str(action.get("kind", ""))), 124, 30)
			button.disabled = not bool(action.get("enabled", true))
			actions.add_child(button)
		card_box.add_child(actions)
		list.add_child(ui_card([card_box], 8))

func _rebuild_invitations(lines: Array) -> void:
	var list: VBoxContainer = %InvitationList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	%InvitationHeader.visible = not lines.is_empty()
	if lines.is_empty():
		return
	var label := Label.new()
	label.text = "\n".join(lines)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.84, 0.88, 0.92))
	list.add_child(ui_card([label], 8))

func _on_candidate_action(row: Dictionary, kind: String) -> void:
	var world_id: String = str(row.get("world_id", ""))
	var host_id: String = str(row.get("host_id", ""))
	match kind:
		"invite":
			_apply_result(_presenter.invite(world_id, host_id))
		"defer":
			_apply_result(_presenter.defer(world_id, host_id))
		"respect":
			_apply_result(_presenter.respect(world_id, host_id))
		"confirm":
			var result: Dictionary = _presenter.confirm(world_id, host_id)
			_apply_result(result)
			var ascended: AscendedCharacter = result.get("ascended", null)
			var ritual = panel_host._get_ritual()
			if bool(result.get("ok", false)) and ritual != null and ascended != null:
				ritual.play(ascended)
				panel_host._selected_ascended_id = ascended.ascended_id
		"profile":
			for raw in row.get("actions", []):
				if typeof(raw) == TYPE_DICTIONARY and str(raw.get("kind", "")) == "profile":
					panel_host.open_ascended_profile(str(raw.get("ascended_id", "")))
					return
		"host_profile":
			panel_host.open_character_profile(world_id, host_id)
		"story":
			panel_host.open_ascension_story(host_id)
	refresh_live_data()

func _apply_result(result: Dictionary) -> void:
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
