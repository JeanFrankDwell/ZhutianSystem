extends WorldPageView
class_name ArtifactCollectionPageView
## 神器收藏：固定收藏容器，条目按神器 ID 绑定；重复刷新不触发领取。

var _presenter: RefCounted

func build_page() -> void:
	if panel_host == null:
		return
	if _presenter == null:
		_presenter = load("res://ui/presenters/artifact_presenter.gd").new(
			panel_host.game_state, panel_host.world_manager
		)
	refresh_live_data()

func handles_live_refresh() -> bool:
	return true

func refresh_live_data() -> void:
	if _presenter == null or not is_inside_tree():
		return
	var data: Dictionary = _presenter.collection_view()
	var items: Array = data.get("items", [])
	var owned_count: int = 0
	for raw in items:
		if typeof(raw) == TYPE_DICTIONARY and bool(raw.get("owned", false)):
			owned_count += 1
	%CollectionSummary.text = "已获得 %d / %d 件神器 ｜ 每件奖励仅结算一次" % [owned_count, items.size()]
	var available: Array = data.get("available", [])
	%AvailableCard.visible = not available.is_empty()
	%AvailableLabel.text = "可进行的遗迹任务：%s" % "、".join(available)
	_rebuild_collection(items)

func _rebuild_collection(items: Array) -> void:
	var list: VBoxContainer = %CollectionList
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		var children: Array = []
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 12)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(96, 96)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var icon_path: String = str(data.get("icon_path", ""))
		if icon_path != "" and ResourceLoader.exists(icon_path):
			icon.texture = load(icon_path)
		head.add_child(icon)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 4)
		var owned: bool = bool(data.get("owned", false))
		info.add_child(ui_label(str(data.get("title", "")), 18,
			Color(0.98, 0.86, 0.50) if owned else Color(0.78, 0.82, 0.88)))
		info.add_child(ui_label(str(data.get("description", "")), 13, Color(0.88, 0.88, 0.84)))
		info.add_child(ui_label(str(data.get("lore", "")), 12, Color(0.74, 0.82, 0.90)))
		info.add_child(ui_label(str(data.get("ability", "")), 12, Color(0.76, 0.92, 0.82)))
		head.add_child(info)
		children.append(head)
		var detail: String = str(data.get("detail", ""))
		if detail != "":
			children.append(ui_label(detail, 12, Color(0.84, 0.84, 0.80)))
		if not owned:
			var artifact_id: String = str(data.get("id", ""))
			var block: String = str(data.get("block", ""))
			var claim: Button = ui_button(str(data.get("button_text", "")), _on_claim_pressed.bind(artifact_id), 240, 34)
			claim.disabled = block != ""
			children.append(claim)
			if block != "":
				children.append(ui_label("暂不可领取：%s" % block, 12, Color(0.94, 0.66, 0.54)))
		list.add_child(ui_card(children, 10))

func _on_claim_pressed(artifact_id: String) -> void:
	var result: Dictionary = _presenter.claim(artifact_id)
	panel_host._set_status(str(result.get("message", "")), not bool(result.get("ok", false)))
	refresh_live_data()
