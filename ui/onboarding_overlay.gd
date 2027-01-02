class_name OnboardingOverlay
extends Control
## 新手引导卡：只呈现当前一步，阶段推进由真实建造、投放与首次回流状态驱动。
## 打开期间暂停时钟；关闭时恢复打开前的暂停状态。跳过只影响呈现，不锁玩法。

signal primary_action_requested(stage: String)
signal reveal_all_requested

const STAGE_CONTENT := {
	"welcome": {
		"progress": "序章",
		"title": "神域初醒",
		"body": "三道命星在神域中亮起。你手里只有一套签到系统，愿将它交给谁？\n\n看看他们的天赋与心愿。初次结缘不耗信仰，宿主完成任务后，信仰便会回流神域。",
		"objective": "目标：从三位有缘人中选定首位宿主",
		"action": "挑选宿主",
	},
	"build_furnace": {
		"progress": "第 1 / 4 步",
		"title": "点燃信仰熔炉",
		"body": "左侧建造列表现在只亮起「信仰熔炉」。\n\n建造需要 30 信仰，正好是神域给你的全部启动资源。熔炉会每时辰产出信仰。",
		"objective": "目标：花费 30 信仰，建造信仰熔炉",
		"action": "去建造熔炉",
	},
	"upgrade_furnace": {
		"progress": "第 2 / 4 步",
		"title": "让神火稳定燃烧",
		"body": "熔炉建成后，信仰会随时间自行增长。\n\n选中熔炉，积累 15 信仰并升至 Lv.2。升级后每时辰产出会提高，左侧目标也会同步更新。",
		"objective": "目标：积累 15 信仰，将熔炉升至 Lv.2",
		"action": "查看熔炉",
	},
	"deploy_system": {
		"progress": "第 3 / 4 步",
		"title": "第一次投下系统",
		"body": "神域已赠送一个初始世界与一个待投放的签到系统。\n\n打开投射门，把系统交给一位宿主。你们会从此结缘，他的行动也会开始影响神域。",
		"objective": "目标：把签到系统投放给宿主",
		"action": "前往投射门",
	},
	"watch_host": {
		"progress": "初次结缘",
		"title": "观察命运流转",
		"body": "进入宿主所在的世界，看看他如何生活、行动与完成任务。\n\n当首次信仰回流抵达神域，你会解锁正常的长期经营节奏。阅读故事时游戏会自动暂停。",
		"objective": "目标：等待首次宿主信仰回流",
		"action": "观察宿主",
	},
	"return_build": {
		"progress": "信仰回流",
		"title": "以信仰点燃神火",
		"body": "宿主的第一份信仰已抵达神域。用留下的 30 信仰建造熔炉，即使宿主闭关，你也能积累信仰。\n\n选中空地安放熔炉。",
		"objective": "目标：建造信仰熔炉",
		"action": "返回神域建造",
	},
	"return_upgrade": {
		"progress": "经营神域",
		"title": "让神火长明",
		"body": "每时辰熔炉都会产出信仰。积累 15 信仰后，选中熔炉升至 Lv.2，产出将翻倍。",
		"objective": "目标：升级熔炉，供养宿主",
		"action": "查看熔炉",
	},
	"complete": {
		"progress": "引导完成",
		"title": "诸天已经展开",
		"body": "首次信仰回流已抵达。神域、宿主、系统与诸天世界之间的循环开始运转。\n\n之后可自由经营。想回看完整建筑图鉴，可随时打开「设置 → 新手教程 / 建筑图鉴」。",
		"objective": "从下一步开始，选择属于你的经营节奏",
		"action": "进入诸天",
	},
}

var game_state: Node
var building_manager: Node
var system_manager: Node
var tick_manager: Node

@onready var _dim: ColorRect = %Dim
@onready var _panel: PanelContainer = %Panel
@onready var _objective_box: PanelContainer = %ObjectiveBox
@onready var _progress_label: Label = %ProgressLabel
@onready var _title_label: Label = %TitleLabel
@onready var _body_label: RichTextLabel = %BodyLabel
@onready var _objective_label: Label = %ObjectiveLabel
@onready var _primary_button: Button = %PrimaryButton
@onready var _later_button: Button = %LaterButton
@onready var _skip_button: Button = %SkipButton
@onready var _reveal_button: Button = %RevealButton

var _visible_stage: String = ""
var _shown_stage: String = ""
var _dismissed_stage: String = ""
var _sync_queued: bool = false
var _guide_paused_tick: bool = false
var _tick_was_paused: bool = false

func configure(state_node: Node, buildings_node: Node, systems_node: Node, ticks_node: Node) -> void:
	game_state = state_node
	building_manager = buildings_node
	system_manager = systems_node
	tick_manager = ticks_node

func _ready() -> void:
	name = "OnboardingOverlay"
	z_index = 120
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_bind_scene()
	_connect_signals()
	_queue_sync()

func _connect_signals() -> void:
	if game_state != null:
		game_state.onboarding_changed.connect(_queue_sync)
		game_state.main_progress_changed.connect(_queue_sync)
		game_state.game_loaded.connect(_on_game_loaded)
	if building_manager != null:
		building_manager.building_changed.connect(_queue_sync)
		building_manager.combos_changed.connect(func(_ids: Array): _queue_sync())
	if system_manager != null:
		system_manager.systems_changed.connect(_queue_sync)

func _on_game_loaded() -> void:
	# 新游戏/读档会整体替换时钟状态，旧卡片的暂停标记不能继续沿用。
	_guide_paused_tick = false
	_tick_was_paused = false
	_shown_stage = ""
	_dismissed_stage = ""
	_queue_sync()

func _queue_sync() -> void:
	if _sync_queued:
		return
	_sync_queued = true
	call_deferred("_sync_state")

func _sync_state() -> void:
	_sync_queued = false
	if game_state == null or building_manager == null or system_manager == null:
		return
	if not bool(game_state.is_onboarding_active()):
		if visible:
			_hide_guide(false)
		return
	var derived: String = _derive_stage()
	if _stage_index(derived) > _stage_index(str(game_state.onboarding_stage)):
		game_state.set_onboarding_stage(derived)
	var stage: String = str(game_state.onboarding_stage)
	if stage == "choose_host":
		if visible:
			_hide_guide(false)
		return
	if stage == _dismissed_stage:
		return
	if stage != _shown_stage or not visible:
		show_stage(stage)

func _derive_stage() -> String:
	var current: String = str(game_state.onboarding_stage)
	if bool(game_state.first_faith_return_done):
		var hearth: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
		if hearth == null:
			return "return_build"
		return "return_upgrade" if hearth.level < 2 else "complete"
	if bool(system_manager.has_deployed_system()):
		return "watch_host"
	var furnace: BuildingInstance = building_manager.get_instance_by_building_id("faith_furnace")
	if furnace != null and furnace.level >= 2:
		return "deploy_system"
	if furnace != null:
		return "upgrade_furnace"
	if current in ["welcome", "choose_host", "build_furnace"]:
		return current
	return "build_furnace"

func _stage_index(stage: String) -> int:
	if game_state == null:
		return -1
	return game_state.ONBOARDING_STAGES.find(stage)

func show_stage(stage: String) -> void:
	if not STAGE_CONTENT.has(stage):
		return
	_visible_stage = stage
	_shown_stage = stage
	var content: Dictionary = STAGE_CONTENT[stage]
	_progress_label.text = str(content["progress"])
	_title_label.text = str(content["title"])
	_body_label.text = str(content["body"])
	if stage == "watch_host" or stage == "return_build":
		for world: WorldInstance in system_manager.world_manager.get_connected_worlds():
			var host := world.focus_host()
			if stage == "watch_host" and host != null and host.alive:
				var line := "「前辈，接下来我该如何修行？」"
				match host.personality:
					"谨慎", "多疑", "孤僻":
						line = "「你是谁？怎会听得见我的心声？」"
					"好奇", "活泼":
						line = "「每日签到就有机缘？我这就试试！」"
					"好胜", "野心", "勇敢":
						line = "「有你相助，我倒要看看自己能走多远！」"
				_title_label.text = "与%s结契" % host.name
				_body_label.text = "%s · %s，%s\n%s：%s\n\n宿主会自行行动。留意第一笔信仰回流，以及稍后的来信。" % [world.name, host.identity_name(), host.personality, host.name, line]
				break
			var report = world.world_flags.get("first_return")
			if stage == "return_build" and report is Dictionary:
				_body_label.text = "%s · 「%s」 · 信仰 +%d\n\n%s" % [report.get("name", "宿主"), report.get("task", "首次任务"), int(report.get("faith", 0)), content.body]
				break
	_objective_label.text = str(content["objective"])
	_primary_button.text = str(content["action"])
	_later_button.visible = stage != "complete"
	_skip_button.visible = stage != "complete"
	_reveal_button.visible = stage != "complete"
	visible = true
	_pause_tick()
	if DisplayServer.get_name() != "headless":
		UIMotion.fade_in(_dim, 0.0, 0.12)
		UIMotion.pop_in(_panel, 0.0, 0.965, 0.16)
		_primary_button.grab_focus()

func close_guide() -> void:
	_hide_guide(true)
	if _visible_stage == "welcome":
		game_state.set_onboarding_stage("choose_host")
		_dismissed_stage = "choose_host"

func _hide_guide(mark_dismissed: bool) -> void:
	if not visible:
		_resume_tick()
		return
	if mark_dismissed:
		_dismissed_stage = _visible_stage
	_resume_tick()
	if DisplayServer.get_name() == "headless":
		visible = false
		return
	UIMotion.fade_out(_dim, 0.0, 0.13)
	UIMotion.dismiss(_panel, _finish_hide, 0.0, 0.965, 0.13)

func _finish_hide() -> void:
	UIMotion.hide_now(_dim)
	visible = false

func is_open() -> bool:
	return visible

func get_current_stage() -> String:
	return _visible_stage

func press_primary() -> void:
	var stage: String = _visible_stage
	if stage == "":
		return
	if stage == "welcome":
		close_guide()
		primary_action_requested.emit("deploy_system")
		return
	if stage == "complete":
		game_state.complete_onboarding()
		_hide_guide(false)
		return
	_hide_guide(true)
	primary_action_requested.emit(stage)

func _on_skip_pressed() -> void:
	game_state.skip_onboarding()
	_hide_guide(false)

func _on_reveal_pressed() -> void:
	_hide_guide(true)
	reveal_all_requested.emit()

func _pause_tick() -> void:
	if tick_manager == null or _guide_paused_tick:
		return
	_tick_was_paused = bool(tick_manager.is_paused())
	if not _tick_was_paused:
		tick_manager.set_paused(true)
		_guide_paused_tick = true

func _resume_tick() -> void:
	if tick_manager == null or not _guide_paused_tick:
		return
	tick_manager.set_paused(_tick_was_paused)
	_guide_paused_tick = false

func _bind_scene() -> void:
	_panel.add_theme_stylebox_override("panel", PixelTheme.panel_box())
	_objective_box.add_theme_stylebox_override("panel", PixelTheme.card_box(10, true))
	_reveal_button.pressed.connect(_on_reveal_pressed)
	_later_button.pressed.connect(close_guide)
	_skip_button.pressed.connect(_on_skip_pressed)
	_primary_button.pressed.connect(press_primary)
	UIMotion.bind_buttons(self)
