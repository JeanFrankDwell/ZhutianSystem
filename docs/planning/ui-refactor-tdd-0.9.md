# UI 重构 TDD 验收清单

配套 [UI 一次性重构实施方案](ui-refactor-0.9.md)。本页保留改动前基线、红灯复现、逐项行为与最终验收结果。勾选项均已在本次交付中执行。

## 本次交付记录

### TDD 红灯与修复

- 飞升档案关系快照先新增断言，期望显示“人物姓名(+3)”并禁止 `host.character_id`。红灯为原始 ID 被直接拼进正文，修复为按原世界和人物 ID 查询姓名，缺失时显示“故人”。
- 战斗播放控制分别以最小用例确认四类缺口：不足一步仍触发保底推进、普通战结果发放两次、神域防守结束再结算一次、只读回放触发正式记录。`BattlePlayback` 随后接入固定步长、暂停、倍速、跳过与结算消费，单例逐个转绿。
- 战斗场景归属先要求固定节点存在，再验证面板跳过、同帧信号与跳过、后台对照和存读档续战。固定 `.tscn` 与独立组件补齐后，全部行为通过。
- `encounter_stage` 先以场景与翻页测试确认仍由运行时创建控件，迁移为固定 `.tscn` 后保留“返回”“跳过剧情”和翻页语义。
- 固定世界页在删除旧构建器后曾出现 10 项失败和 10 个引擎错误，均为后台刷新仍销毁整页。刷新入口先按页面能力保留实例，修复后为 74 项通过、3 项失败。剩余人物档案、关系图和时间线的红灯原因是它们直接继承 `VBoxContainer`，被仅限 `WorldPageView` 的分支漏掉。改为继承统一固定页基类并原地刷新后，`integration/ui` 为 77 项通过。
- 最终结构审计把各页反向调用 `panel_host._make_*` 的 118 处动态控件创建收口到 `UiElements`，删除 `WorldPanels` 的 `_make_*`，并把只负责绑定场景的战斗 `_build_ui()` 改名为 `_bind_scene()`。这是绿灯保护下的行为保持重构。
- 公共标签新增普通英文回归用例，红灯为 `"model ready"` 被无条件清洗成 `"未详 未详"`。恢复只在文本包含内部标记时清洗后通过，普通文本和 AI 表单文案保持原样。
- 通讯与任务编辑器分别新增切换宿主用例，红灯为旧草稿继续留在固定控件中。目标变化时清理旧草稿和旧结果，同宿主后台刷新仍保留输入、焦点与光标。
- 会话聚焦新增第二个已连接世界用例，红灯为非当前世界仍被改写 `focus_host`。接口收紧为只允许当前观察世界，失败保留原跟随目标。
- 读档路径删除 `game_loaded` 中重复的开场请求。事件管理器原有去重保证外部效果不变，这一步在现有存读档用例保护下收口调用责任。
- 新增 UI 用例改用 `WorldPanels.get_current_page()`、场景节点、`get_build_rows()` 和 `get_ghost()` 等公开入口，不再读取 `_content`、`_build_rows`、`_selected_category` 或私有输入字段。

### 最终实测

- 默认全量退出码 0：新增 TDD 123 项通过，`test_runner`、`test_mvp06`、`test_mvp07`、`test_mvp08` 依次为 940、154、105、150 项通过，全部零失败。
- `integration/ui` 85 项、`integration/save` 5 项全部通过。固定页面后台刷新不再销毁实例，同目标表单草稿、光标、筛选和选区在实时更新后保持，切换目标不沿用旧草稿。
- 七份独立专项全部通过。隔离流程完成 30 步与 23/23 主线并生成 3 名飞升者。两条阻塞记录分别是投射门建立前的预期拒绝，以及魔尊首次防守失败后的公开重试，两者都不是未完成步骤。
- `audit_save_09.gd` 的 `load.ok` 与 `save_same_state.ok` 均为真，装备归属、飞升来源和编队引用错误数组均为空。
- 1280×720 与 1920×1080 各生成 18 张常规场景图和 9 张引导图，共 54 张。旧页面图形脚本生成 34 张，图形模式 `test_journey.gd` 生成 4 张，均无脚本错误。人工复核覆盖战斗、战果、飞升、宝库、演武、结界、引导、人物档案、关系图、时间线、通讯、任务编辑器和 AI 设置。
- 本机 Python mock 服务完成 health 与四类异步业务请求，`RESULT=PASS`。规则模式由默认配置与单测覆盖。真实模型没有密钥，未调用付费服务。

## B　先校准基线

2026-12-25 在 `4a1eb62`、Godot `4.8.stable.official.6b1d9928d` 上，使用临时工程、隔离的 `APPDATA` 和无头固定 60 帧运行。未设置 `UI_TEST_URL`，没有连接真实模型。

| 入口 | 改动前实测 | 实施时如何处理 |
| --- | --- | --- |
| `.\tools\run_tests.ps1` | 退出码 0。TDD 29 个通过、0 失败、0 引擎错误。`test_runner / test_mvp06 / test_mvp07 / test_mvp08` 分别为 940 / 154 / 105 / 150 项通过，合计 1,349 项 | 保留原有用例和断言，新加用例逐项计数。不能只看通过总数 |
| `tests/test_v091_starter.gd` | 27 项通过 | 正式开局、建筑图鉴、独立存读档 |
| `test_journey.gd`、`test_encounter_ui.gd`、`test_v092.gd`、`test_feedback_v2.gd` | 4 个独立脚本仅跑无头分支，均退出 0，无失败 | 行旅、浮生录、切磋、可见文案和本地假响应 |
| [test_building_entry.gd](../../tests/test_building_entry.gd) | 原脚本失败 23 项。临时副本只关闭新引导仍失败 6 项，完成引导后失败 0 项 | 完整 HUD 夹具在 `new_game(true)` 后调用 `GameState.complete_onboarding()`，等待界面同步并断言分类可见，再点地图与分类 |
| [test_live_ui.gd](../../tests/test_live_ui.gd) | 原脚本失败 1 项，按下后跨时辰松开未进入档案。临时副本调用 `OnboardingOverlay.close_guide()` 后失败 0 项 | 在点击前关闭当次引导并等待界面同步，断言遮罩已关闭、引导仍在进行，再测试跨时辰输入 |

后两例原脚本只隐藏了 `TutorialOverlay`，新的 `OnboardingOverlay` 仍挡住输入，且引导阶段隐藏分类栏。临时副本只调整这两处开局前提后，R 节的七个专项均通过，游戏实现和原有断言未改。这两组失败反映夹具与开局状态不匹配，**不能记作功能红灯**。七份独立脚本均不在默认五组内。

- [x] B1 在 `root.add_child(main)` 前设置每个夹具自己的 `SaveManager.save_path`。完成两份夹具校准，原操作和断言保留，补独立用例验证引导未关时点击不会穿透。设置 `complete_onboarding()` 只用于完整 HUD 测试。
- [x] B2 用同一版夹具拍改前基线、核查七份脚本，记录脚本名、种子、分辨率、输出摘要和退出码。历史报告中的数字只供参考。
- [x] B3 建立私有依赖清单。在仓库根运行下面的搜索，检查生产调用方、专项和截图脚本。改名或移动一个节点前先验证相应行为。

```powershell
rg -n 'UI/MainUI|BattleLayer/BattlePanel|UI/AscensionRitual|World/BuildModeController' scripts ui tests scenes
rg -n '_build_rows|_content\b|_scroll\b|_world_view_panel|_refresh_content|_on_close_pressed|_skip_battle|_detail_preview|_selected_region_id|_host_select_system_id' tests
```

### 先修流程夹具，再取基线

**当前阻塞项。** 本轮在临时副本运行 [audit_playthrough_09.gd](../../tests/audit_playthrough_09.gd#L364)，第 4 步只等到 30 信仰，[观测台实际成本](../../data/buildings.json#L65) 为 40。未创建世界，随后第 458 行访问空对象的 `world_time`，本次已停止该挂起的无头进程。没有生成前置存档，未执行 [audit_save_09.gd](../../tests/audit_save_09.gd)。这不能用于判定游戏无法通关或存档有故障。

- [x] B4 在改游戏前单独校准旧流程审查。保留 `new_game()` 的兼容开局，并用 G 组覆盖 `new_game(true)` 正式开局。步骤 4、7、8、13、18、20、23 的建筑等待值从 `BuildingManager.get_definition(id).base_cost` 读取，探索、研发、投放、升级和时辰长度分别查询现有接口。第 6 步保留无投射门拒绝连接的检查，第 7 步验证建门后能连接。随缘投放后按 `SystemInstance.bound_host_id` 重新取实际宿主。必要前提缺失时打印步骤与原因并以非零码退出，不能继续访问空对象。禁止改经济配置、直接加资源或沿用旧报告凑通过。
- [x] B5 在干净副本里复跑校准后的流程，要求生成本次报告、前置存档和最后一步读写结果。先处理任何新暴露的夹具问题，真实玩法问题独立登记。记录改前能达到的主线步骤、结算、信仰、装备和阻塞原因，改后按相同条件对照。历史的 349 tick 不作硬性指标。

## N1　可复现的第一个红灯

**操作**　在世界观察点击一次“关闭”。期望只发一次 `world_view_opened(false)`。下面代码已在独立副本中单例运行，返回码 1，实际为 `[false, false]`，通过 0、失败 1、引擎错误 0。会话与面板都正常关闭，唯一失败是通知次数。

实施时把以下内容保存到 `tests/integration/ui/test_world_navigation.gd`。[bound_host.gd](../../tests/fixtures/bound_host.gd) 已固定种子、隔离存档并通过真实系统进入青云界。

```gdscript
extends "res://tests/fixtures/bound_host.gd"

func test_close_world_emits_once() -> void:
	var panels := main.get_node("UI/MainUI/WorldPanels")
	assert_eq(panels.get_current_panel(), "world_view")
	var events: Array[bool] = []
	panels.world_view_opened.connect(func(opened: bool): events.append(opened))
	var buttons := panels.find_children("*", "Button", true, false).filter(
		func(b: Button) -> bool: return b.is_visible_in_tree() and b.text == "关闭"
	)
	assert_eq(buttons.size(), 1, "世界观察应有一个可见的关闭按钮")
	if buttons.size() != 1:
		return
	buttons[0].pressed.emit()
	await tree.process_frame
	assert_false(session.is_in_world())
	assert_false(panels.is_open())
	assert_eq(events, [false], "关闭一次只通知一次")
```

```powershell
.\tools\run_tests.ps1 -Filter 'integration/ui/test_world_navigation.gd::test_close_world_emits_once'
```

- [x] **红**　核对仅上述用例匹配，失败信息为通知重复。PowerShell 包装器会因非零退出码抛错，检查它打印的 Godot 原始汇总。
- [x] **绿**　[`_close_all`](../../ui/world_panels.gd#L512) 请求返回主世界时，[会话控制器](../../scripts/world/world_session_controller.gd) 同步发出 `session_changed`，[`_on_session_changed`](../../ui/world_panels.gd#L531) 已通知 HUD。让这条观察退出路径只保留一次通知，先检查其他调用场景。此步不搬节点。重跑同一命令，要求恰好 1 例通过。
- [x] **重构**　补上子页返回、确认 HUD 恢复和读档状态的行为保护后再提取窗口。重复运行 N1 及相关用例。相同信号只连接一次，退出时清除旧页面订阅。

## 每一项的执行规则

以下清单定义行为和优先级。每个勾选项中有多个场景时逐个写、逐个跑。**一次只把一个未满足的行为写成测试**，不要批量建立空测试或预先实现所有接口。

1. 现有正确行为先补特征测试，当前代码已绿就如实记录，然后在绿灯保护下移动代码。不要破坏实现制造红灯。缺陷修复、新组件的新增行为或规则改变先以可加载的最小接口重现行为失败，再写足以通过该例的实现。
2. 新用例继承 [test_case.gd](../../tests/helpers/test_case.gd) 或其夹具，使用无参 `test_*`、`assert_true / assert_false / assert_eq(实际, 期望)`。每例独立入树、固定种子、关闭外部 AI。必要时 `await tree.process_frame` 等待布局和延迟更新。用例自身必须有断言。退出码 2、解析失败、夹具失败、未执行断言或引擎错误均不能证明预期行为缺失。
3. 每个循环保留一行记录，填写“用例选择器｜改前实际与期望｜最小修改｜单例结果｜相关组结果｜截图或日志”。先跑单例，改完再跑关联文件或目录。每个交付单元跑默认全量，最后按 R 复核。

## 逐项行为验收

新文件默认在 `tests/integration/ui/`，纯数据筛选和格式化在 `tests/unit/ui/`，存读档在 `tests/integration/save/`。括号中的文件为拟新增或扩展的入口。同一编号下的不同操作分别命名为 `test_*` 方法，按风险顺序推进。

### H　建筑与 HUD（`test_build_panel.gd`、`test_hud.gd`）

- [x] H1 正式开局关闭欢迎卡，点信仰熔炉“建造”。`World/BuildModeController.is_in_build_mode()` 为真、预览存在，信仰仍为 30，正式熔炉数为 0。取消后预览消失，资源不变。
- [x] H2 用 `set_debug_hover()` 选已有建筑占用格并确认，失败且不扣费。另例用 `get_build_block_reason_at()` 为空的格确认，信仰从 30 到 0，熔炉出现一次并选中。再确认无新增实例或扣款，清理调试悬停。
- [x] H3 多次资源变更后只点一次建造，公开的 `mode_changed` 只进入一次 BUILD。卡片从 A 绑定到 B，再点帮助只出现 B 的图鉴，不触发建造。信仰不足和已建成状态各自显示正确，刷新后旧原因消失。
- [x] H4 多次切换分类、地图选中、管理列表选中、预览点击、再次点击地图，验证同一实例的名称、图片与入口一致。普通建筑无特殊入口，移动取消保留原格，升级成功按管理器返回成本扣一次。
- [x] H5 暂停、1×、2×、4× 下核对时辰、信仰和产量。与同种子同 tick 的对照比较，打开或重绘 HUD 不增加产出。资源变化不清空分类，不替换正在交互的控件。

### G　标题、引导与读档（沿用已有用例，补 `test_guide_interaction.gd`）

- [x] G1 复跑 [标题页](../../tests/unit/ui/test_title_screen.gd)、[启动动作](../../tests/integration/save/test_startup_action.gd)、[引导进度](../../tests/unit/ui/test_onboarding_state.gd)、[动效](../../tests/unit/ui/test_ui_motion.gd)。无档禁用继续，有档新游戏须确认，取消不覆盖文件，继续只消费一次启动动作。
- [x] G2 复跑 [披露](../../tests/unit/ui/test_onboarding_disclosure.gd) 和 [流程](../../tests/integration/ui/test_onboarding_flow.gd)。正式开局在“全部”分类下，欢迎、建造、升级只显示熔炉，投放阶段增加投射门和研究院，观察阶段再增加观测台。展开全部不跳过引导，收起恢复当前目标。
- [x] G3 点击主行动分别进入建造、选中熔炉、打开投放和观察宿主。首次信仰回流才出现完成卡，确认后恢复完整 HUD。验证原本暂停、原本运行、关闭后重开、读档时已有卡片四种暂停恢复。
- [x] G4 复跑 [引导存档](../../tests/integration/save/test_onboarding_save.gd)。覆盖 v8 往返、旧档默认值、坏档拒绝。加载失败时信仰、当前世界和引导阶段不变。成功加载或新游戏后旧选中、建造预览和旧草稿失效。

### N　导航与持续交互（`test_world_navigation.gd`、`test_panel_refresh.gd`）

- [x] N2 从主世界进入有效世界、打开档案、关闭档案、关闭观察。通知序列恰为 `[true, false]`，中途仍在原世界，最后 HUD 可见。无效世界进入失败不改变会话。全图选择区域不退出，关闭回到小地图。
- [x] N3 4× 下实际发送鼠标按下，推进一个时辰后再松开，进入一次人物档案。对下拉、拖动、键盘确认分别验证操作不会中断，结束后能看到最新数据。用真实输入验证遮罩与命中，不能仅发 `pressed` 信号替代这些测试。
- [x] N4 重复打开关闭同一面板 20 次，再提交一次操作。用公开信号次数与资源差额检查无重复响应。切页前安排延迟刷新、旧消息或旧回调，再切页或读档，确认新页面未被覆盖。
- [x] N5 存档中有同 ID 的世界，读档后页面使用恢复的数据。世界内读档、主世界读档、世界内重开游戏三条路径分别核对 HUD、活动页、选区和操控状态。已连接世界继续推进，候选世界时间与随机数状态不变。

### W　人物、情报与世界（`test_world_view.gd`、`test_visible_intel.gd`）

- [x] W1 用固定种子的已绑定宿主与另一名未结识者。档案、关系、时间线只含可见人物与经历，未涉足区域不露详情。结识后可见，切换跟随时页码和选择不会串到另一宿主，非法目标被拒绝。
- [x] W2 对照 [0.7 回归](../../tests/test_mvp07.gd#L854) 的已锁与已解锁夹具，给隐藏污染来源设置唯一可识别名称。检查观测台、标签、情报、污染、终局、档案、地图和提示均不泄漏。解锁后核对允许的字段，再切回未解锁世界验证没有残留。
- [x] W3 打开好友第二页、筛选重大事件、展开已领奖励和滚动长列表，各推进时辰后保持原选择。最新事件、任务状态仍会更新，绑定故事刷新多次不重复请求或写历史。

### F　输入表单（`test_panel_inputs.gd`、`test_ai_settings.gd`）

- [x] F1 任务编辑器写入“测试任务”，光标放在第 2 位，改变类型和参数。资源变化再推进一个时辰，焦点、草稿、光标和参数保持，宿主信息更新。发布一次只生成一条任务，取消后状态正确。
- [x] F2 系统通讯未发送草稿跨时辰保留。分别验证对话、建议、赠物和回应请求提交给当前宿主且只生效一次，无可用宿主时不误投。
- [x] F3 在 1×、2×、4× 下编辑 AI 表单，输入不丢失，敏感框保持遮蔽。更换地址、关闭窗口后再收到旧结果，不能覆盖新状态。默认关闭、`rule`、离线回退有效，使用假标记验证密钥不出现在玩家存档、公开状态或日志。不要填入真实凭据。

### D　探索、研发和投放（`test_system_panels.gd`）

- [x] D1 探索、容量已满时尝试连接、腾出名额后接受、放弃候选轮。检查可用按钮、信仰差额与已连接数量，拒绝时无多余消耗。
- [x] D2 研究院按时辰显示真实进度，刷新后只存在一个进行中的研发项目。对闲置系统点一次回收只询问，再次确认只返还一次。已绑定系统无法回收。
- [x] D3 无三生司命盘时，投放前不出现候选姓名，提交空宿主 ID 让 `GameState.request_deploy_system` 选择。获得神器后用足够候选的夹具，只展示 `SystemManager.host_pool` 返回的三人。各路径核对实际宿主、一次扣费和一次进入世界。重复领取神器不重复生效。

### A　飞升、宝库和演武（`test_ascension_ui.gd`、`test_equipment_ui.gd`）

- [x] A1 复用 [0.8 回归](../../tests/test_mvp08.gd) 的可飞升条件，覆盖暂缓、尊重、确认和重复确认。成功后接引仪式只播放一次，档案和来源一致，原世界该人物不继续行动。
- [x] A2 用两位飞升者验证名录筛选、排序、查看档案、纪事筛选与“查看全部”。无记录时有空态，长标题、来源、正文分别可读。
- [x] A3 装备、卸下、嵌入、移出各走真实按钮，通过 `EquipmentManager.get_owner_location()` 与所属列表同时核对一件道具只有一个归属。重复操作、无可用槽、读档恢复不产生副本。
- [x] A4 更换阵型及三席，核对实际编队。一次演武只增加一份报告，查看报告不改生命、护命次数和装备。结界页面按真实准备状态显示修复、战役、重试和观战操作。

### C　战斗和剧情（`test_battle_ui.gd`、`test_battle_resume.gd`）

- [x] C1 从同一固定种子、同一开战快照分别运行正常观看、加速、跳过和后台模拟。比较胜者、最终 HP、角色状态、奖励和结算 ID 集合。暂停时模拟不前进，恢复后小于一步的累积时间不能产生额外一步。
- [x] C2 普通战结束信号和跳过操作同帧到达，结果只出现一次。防守战分别走逐步结束和跳过，核对一次结算、结界耐久、奖励和装备。关闭后重新查看只展示已有结果。
- [x] C3 从浮生录打开纯剧情与完整战斗记录，分别看完、跳过和关闭。对比前后信仰、记录数、结算 ID、道具归属不变。切磋不污染原世界，关闭恢复此前暂停状态。
- [x] C4 进行中战斗存读档后续战，与相同快照直接结束对照。无头测状态和结算，图形模式测自动观战、实际邀请、关闭、战果滚动和镜头交互。复跑 `test_journey.gd` 的图形分支。

## 旧断言如何保留

| 现有依赖 | 迁移办法 |
| --- | --- |
| `test_onboarding_disclosure.gd` 读 `ui._build_rows` | 先在当前列表用可见卡片名称、数量、图鉴跳转和点击目标验证同一组建筑。原 ID 断言接到按屏幕顺序返回的实际可见建筑 ID 查询，证实两组结果一致后再移除旧字段 |
| `test_runner.gd`、`test_mvp06.gd`、`test_mvp07.gd`、`test_mvp08.gd` 读 `_content`、标题和按钮 | 先保留窗口标题与滚动容器引用。逐步收集当前可见页文案及可操作按钮，继续检查原本要求显示和禁止显示的内容。隐藏敏感内容另查传给 View 的数据 |
| `test_live_ui.gd` 假设 `get_child(0)` 是编辑器，`test_encounter_ui.gd` 按直属子节点数判断浮生录 | 在实际激活页寻找输入和选择控件，仍测真实焦点、光标、选项、即时数据。浮生录改核对夹具里各记录的可见条目、标题和回顾操作，不能只测面板打开 |
| 流程与截图脚本调用 `_on_close_pressed`、`_skip_battle`、`_refresh_content`，演武调用 `_play_record` | 提取正式关闭、跳过、展示记录和刷新入口，玩家按钮也走同一入口。涉及点击命中的专项保留实际输入。逐个调整调用方并复跑，最后才删过渡方法 |

原测试方法和语义都保留，不因层级变化减少断言或跳过场景。隔离夹具中只清理本例文件及 `.tmp`、`.bak` 和实际创建的迁移备份，释放根节点并等待退出树。不要触碰玩家存档。

## R　回归与交付

### 命令

在仓库根用 PowerShell 执行。N1 的命令仅在新增测试文件后有效。默认入口会复制工程，`-Filter` 一次只接受一个选择器。

```powershell
.\tools\run_tests.ps1 -Filter unit/ui
.\tools\run_tests.ps1 -Filter integration/ui
.\tools\run_tests.ps1 -Filter integration/save
.\tools\run_tests.ps1
```

下段在完成 B1–B4 后使用，既可记录 B5 基线，也可做最终复验。单独开一个 PowerShell 窗口运行，副本留在被忽略的 `build/`。每次运行新建目录，七个专项各用独立数据目录，最后两个审查共用另一目录。脚本备份副本内的历史 JSON 并核对修改时间，防止误读旧报告。任一步异常先检查该步日志。

```powershell
$ErrorActionPreference = 'Stop'
. .\tools\local_build.ps1
$exe = Resolve-GodotConsole ''
$work = Join-Path $BuildRoot ('ui-check-' + [guid]::NewGuid().ToString('N'))
$project = (New-Item -ItemType Directory -Path "$work/project" -Force).FullName
foreach ($item in 'project.godot','export_presets.cfg','assets','data','resources','scenes','scripts','ui','tests') {
    Copy-Item -LiteralPath "$ProjectRoot/$item" -Destination $project -Recurse
}
$oldData = $env:APPDATA
$oldUrl = $env:UI_TEST_URL
try {
    $env:UI_TEST_URL = ''
    $env:APPDATA = (New-Item -ItemType Directory -Path "$work/import").FullName
    Invoke-CheckedGodot $exe $project @('--import')
    $checks = [ordered]@{
        test_v091_starter = '通过 [1-9]\d* 项，失败 0 项'
        test_building_entry = 'ENTRY failures=0'
        test_live_ui = 'UI failures: 0'
        test_journey = 'JOURNEY failures=0'
        test_encounter_ui = 'PASS 浮生录'
        test_v092 = 'V092 failures=0'
        test_feedback_v2 = 'FEEDBACK failures=0'
    }
    foreach ($suite in $checks.Keys) {
        $env:APPDATA = (New-Item -ItemType Directory -Path "$work/$suite").FullName
        Write-Host $suite
        Invoke-CheckedGodot $exe $project @('--fixed-fps','60','--quit-after','3600','--script',"res://tests/$suite.gd") $checks[$suite]
    }
    $env:APPDATA = (New-Item -ItemType Directory -Path "$work/audit").FullName
    foreach ($suite in 'audit_playthrough_09','audit_save_09') {
        $report = "$project/tests/$suite.json"
        if (Test-Path -LiteralPath $report) {
            Copy-Item -LiteralPath $report -Destination "$work/$suite.previous.json"
            $before = (Get-Item -LiteralPath $report).LastWriteTimeUtc
        } else { $before = [datetime]::MinValue }
        $summary = if ($suite -eq 'audit_playthrough_09') { 'DONE .*mainline=23/23 .*completed=true' } else { 'load_ok=true' }
        Invoke-CheckedGodot $exe $project @('--fixed-fps','60','--quit-after','3600','--script',"res://tests/$suite.gd") $summary
        if ((Get-Item -LiteralPath $report).LastWriteTimeUtc -le $before) { throw "$suite 未生成新报告" }
    }
    Write-Host "审查输出位于 $project/tests"
} finally {
    $env:APPDATA = $oldData
    $env:UI_TEST_URL = $oldUrl
}
```

- [x] R1 默认全量零失败、零引擎错误，七份独立脚本全部通过。流程 JSON 的 `final.mainline_completed` 为 23，`final.completed_30_steps` 为真，并检查每个阻塞原因。存档审查中 `load.ok` 和 `save_same_state.ok` 均为真，`state` 中的 `formation_invalid_refs`、`ascended_origin_missing_world`、`equipment_invalid_owner_refs` 均为空数组。未修复 B4 前不得标注通过。
- [x] R2 图形模式运行以下命令。使用上一步生成的 `$project` 和 `$exe`，改前、改后各取一份独立工程副本。退出后恢复 `SHOT_RES` 和 `APPDATA`。运行前同样确保截图夹具使用独立存档。

```powershell
$oldRes = $env:SHOT_RES
$oldData = $env:APPDATA
try {
    $env:APPDATA = (New-Item -ItemType Directory -Path "$work/screens" -Force).FullName
    foreach ($res in '1280x720','1920x1080') {
        $env:SHOT_RES = $res
        foreach ($suite in 'audit_screenshot_09','audit_onboarding_screenshot_09') {
            & $exe --path $project --fixed-fps 60 --script "res://tests/$suite.gd"
            if ($LASTEXITCODE -ne 0) { throw "$suite $res 失败" }
        }
    }
    Write-Host "截图位于 $project/artifacts/screenshots/0.9"
} finally {
    $env:SHOT_RES = $oldRes
    $env:APPDATA = $oldData
}
```

- [x] R3 每个分辨率应有常规 18 张、标题与引导 9 张，合计 **54 张**。检查实际像素尺寸、每次保存 `err=0`、无脚本错误。另用图形模式运行 `test_journey.gd` 并手动走一遍 F5 标题 → 新游戏 → 引导 → 建造 → 投放 → 观察 → 存档 → 继续。补看未被截图脚本覆盖的任务输入、全图、AI 设置与关闭弹窗。
- [x] R4 对照改前和改后截图，重点查 720p 主线换行、卡片原因、详情与移动按钮、长名称、飞升纪事横向可读、敌人未被侧栏挡住、结界头像、结算滚动、无原始 ID 或 BBCode 外露。检查键盘焦点、鼠标穿透、窗口缩放和动效结束位置。两套截图不能代替 24 个页面逐项开关验证。
- [x] R5 如变更 AI 交互链，在隔离环境按 [仓库指南](../../AGENTS.md) 跑本机 mock 联调，分别报告规则模式、假响应、mock 与未验证的真实模型。检查 `git status --short` 和 `git diff --check`，确认报告、截图、临时存档未进版本库，执行 `.\tools\update_source_manifest.ps1` 复核清单。
