# 《诸天系统供应商》UI 一次性重构实施方案

**状态**　已实施并完成验收。基于 `4a1eb62`、`VERSION 0.9.0` 和 Godot 4.8 stable。配套的 [TDD 验收清单](ui-refactor-tdd-0.9.md) 包含红灯、修复过程、复测记录和验收命令。

**最终实施结果**

- 主 HUD、建筑卡片、管理行、设置、详情、快捷入口、教程与新引导均为独立场景。建筑列表按 `building_id` 复用卡片，资源变化只更新绑定内容，不重建正在交互的控件。
- `WorldPanels` 只保存固定窗口壳、导航、生命周期和状态提示。24 个页面标识全部挂载固定场景，共用 `world_view_panel` 的世界观察与全图模式。旧版 83 个页面构建与回调函数已删除，固定页面也不再调用壳层的 `_make_*`。
- 各世界页由 Presenter 读取管理器数据和可见情报。静态标题、筛选器、表单、主操作与容器由 `.tscn` 持有，按记录数量变化的文本和按钮由 `UiElements` 在固定列表容器中生成。玩家任务编辑、系统通讯和 AI 设置只原地更新数据，保留草稿、焦点、光标、类型与参数。
- `AscensionRitual`、战斗面板、战果卡、参战者卡和 `encounter_stage` 已拆为固定场景。`BattlePlayback` 统一处理普通战、神域防守与只读回放，完整固定步进、暂停、倍速、跳过和结算去重由独立行为测试保护。
- 飞升档案的关系快照改为显示人物姓名与数量，查不到人物时显示“故人”，不再泄漏内部 ID。
- 已修复世界观察重复退出通知、后台刷新销毁固定页、已结算战斗 ID 修剪后的存档校验、引导遮罩与旧专项夹具不匹配，以及流程审查无条件接受污染世界的问题。

**验收结果**

- 默认全量：新增 TDD 106 项通过，既有四组依次为 940、154、105、150 项通过，均为零失败、零脚本错误。
- 专项：v0.9.1 新手流程、建造入口、实时 UI、行旅、浮生录、v0.9.2 与反馈测试全部通过。图形模式行旅分支生成 4 张交互截图并通过。
- 流程与存档：隔离工程完成 30 步与 23/23 主线，生成 3 名飞升者。存档加载、同状态保存和三类引用完整性检查全部通过。
- 视觉：1280×720 与 1920×1080 各生成 18 张常规截图和 9 张引导截图，共 54 张。旧页面图形脚本另生成 34 张。已人工检查固定页、战斗、战果、表单、时间线、AI 设置、原始 ID 清理与遮挡。
- AI：本机 Python mock 服务完成 health、dialogue、decision、narrative、memory_summarize 五类通信，4 个异步业务请求均成功。真实模型未配置密钥，未调用付费服务。

**目标**　用编辑器调整建筑卡片、世界窗口、任务表单和战斗布局时，设计者能在独立场景中看到控件层级和尺寸。运行时由脚本填充内容，玩家的操作只提交一次，时辰推进不打断输入。

一次合并交付，开发中按下表逐步验证。允许拆分 [主界面](../../ui/main_ui.gd)、[世界面板](../../ui/world_panels.gd) 和 [战斗面板](../../scripts/ui/battle_panel.gd)。本次授权只调整[原路线图](roadmap-0.9.md)中限制 UI 大重构的部分。保留游戏文案、入口、像素风格、模拟规则、经济数值、存档 v8 与 v1–v7 迁移，不升级引擎或版本号。

## 1. 实施顺序

| 顺序 | 交付单元 | 通过条件，编号对应验收清单 |
| --- | --- | --- |
| 0 | 校准两份交互脚本的开局前提和流程审查的资源等待，记录改动前截图与回归 | B1–B5。引导开启和完整 HUD 分别验证，保留原断言，复核流程生成的存档 |
| 1 | 先修世界观察的重复退出通知 | N1。只改通知来源，单例转绿后再动场景 |
| 2 | 用信仰熔炉走通卡片、建造面板、地图确认和刷新 | H。预览、取消不扣费，合法确认只扣一次 |
| 3 | 拆主界面、图鉴和引导，保留标题页 | H、G。引导进度、暂停恢复、建筑入口和读档都通过 |
| 4 | 提取世界窗口和导航，先接世界观察、全图和人物档案 | N、W。校验返回路径、打开次数、滚动和已知情报 |
| 5 | 按第 4 节逐组迁移其余页面，先表单，再探索投放、情报和神庭 | F、W、D、A。每迁一页即移除旧构建分支 |
| 6 | 拆接引仪式、战斗、剧情与结算显示 | C。普通战、入侵、回放各自验证推进和结算 |
| 7 | 清理过渡调用，复查场景导入、所有页面、存档和双分辨率截图 | R。全部验收后一次合并，交付时只有一套界面 |

每个单元在测试通过时保留可回退的提交。某页失败时只回退该页尚未通过的迁移，保留已验证单元。整批上线后若需撤回，回退本次 UI 合并，游戏存档沿用原格式。迁移中同一页面只启用一个实现，禁止让两套窗口同时响应同一信号。

## 2. 谁负责什么

| 位置 | 具体职责 |
| --- | --- |
| `.tscn` + 同名 View 脚本 | 固定控件、容器、布局、焦点、按钮反馈和文字显示。脚本挂在场景根节点，内部引用用 `%节点名` 或短相对路径，按实际用途声明信号 |
| `ui/presenters/` | 复杂页面使用独立 `RefCounted`。接收显式传入的管理器，查询可见数据、整理文字、接收操作、调用已有接口、请求刷新。一个页面组共用协调逻辑，简单卡片无需专属 Presenter |
| `ui/main_ui.gd`、`ui/world_panels.gd`、`scripts/ui/battle_panel.gd` | 保留原场景入口，负责装配、页面切换、生命周期和输入。逐步移出批量控件构建、文案拼接和业务判断 |
| 原有管理器 | 继续持有存档、世界、建筑、任务、装备和战斗状态，执行校验与结算。UI 仅保存当前选择、草稿、滚动和动效状态 |

**场景边界。** [main.tscn](../../scenes/main.tscn) 保持 `UI/MainUI`、`UI/MainUI/WorldPanels`、`UI/AscensionRitual`、`BattleLayer/BattlePanel` 和 `World/BuildModeController` 路径。将对应子树换成同名场景实例，保留 UI 层 10、战斗层 30 和现有遮挡关系。[飞升者地图入口](../../scripts/world/ascended_overlay.gd)仍能找到世界窗口。`TickManager.tick` 到三个管理器的连接原样保留，HUD 只更新显示。

**装配。** 由常驻入口获取管理器，子场景的 `_ready()` 只准备控件和本地事件。父节点就绪后连接意图信号、传入依赖、首次刷新。动态卡片使用 `instantiate() → add_child() → 连接一次 → bind(data)`。已有引导需要先 `configure()` 再入树，迁移时保留这个顺序，或先将其依赖订阅移到显式初始化入口并验证首次暂停。每次 `bind` 都要覆盖空图标、隐藏原因和禁用态。

**资源。** 新文件放在已被构建脚本复制的 `ui/`、`scripts/ui/` 和 `tests/` 中。保留 [PixelTheme](../../ui/pixel_theme.gd) 的字体、九宫格和回退逻辑，先由入口统一调用 `PixelTheme.build()`，可预览的通用样式逐项迁到 `ui/themes/pixel_theme.tres`，同一属性只留一个来源。沿用 [UIMotion](../../ui/ui_motion.gd)、最近邻采样与 `visual_ref`。布局以 1280×720 为基准，使用容器、尺寸标志及换行，装饰控件忽略鼠标，弹窗遮罩阻止点击穿透。

## 3. 用信仰熔炉完成第一条交互

改造前 [MainUI 的建造列表](../../ui/main_ui.gd#L542) 同时负责筛选、创建控件、绑事件和更新原因。这次沿用 [地图建筑实例化再绑定](../../scripts/world/world_map.gd#L106) 的做法，最终采用如下结构。

```text
ui/main_ui.tscn
├── TopBar                   ui/hud/top_bar.tscn
├── LeftPanel                ui/hud/build_panel.tscn
│   ├── 目标、引导披露、分类、组合
│   └── BuildScroll / BuildList
│       └── BuildingCard × 当前可见建筑种类
├── RightPanel               ui/hud/building_detail.tscn
├── BottomBar                ui/hud/bottom_bar.tscn
├── ManagePanel              ui/hud/manage_panel.tscn
├── SettingsPanel            ui/hud/settings_panel.tscn
├── ToastLabel、QuickAccess
├── WorldPanels              ui/world_panels.tscn
├── TutorialOverlay          ui/tutorial_overlay.tscn
└── OnboardingOverlay        ui/onboarding_overlay.tscn
```

1. 在 `ui/components/building_card.tscn` 做一张可独立预览的卡片。根为 `PanelContainer`，内部用上下两行放图标、名称、图鉴、建造按钮、成本与效果，附可折行的禁用原因。根脚本提供 `bind(data: Dictionary)`、`build_requested(building_id)`、`help_requested(building_id)`。只在初始化连接按钮，回调读当前 ID，重绑不会保留旧目标。
2. `ui/presenters/build_panel_presenter.gd` 读取 `BuildingManager.get_all_definitions()`、`get_build_block_reason()`、`get_preview_effect_text()` 和 `BuildingView.get_building_texture()`。给卡片传 `building_id / display_name / icon / cost / effect_text / can_build / built / reason`。`built` 对唯一建筑用 `def.unique` 和已有实例判断，去掉对“唯一建筑，已经建造过了”整句文案的比较。禁止在卡片复制价格或解锁公式。
3. 建造面板先按引导进度和分类筛选，保持定义顺序。按 `building_id` 对应一张卡片，只有成员或排序变化才增删、移动。信仰变化只更新显示。管理列表和右侧详情按 `instance_id` 定位，复用同一个建筑预览。切换分类、收起披露和新游戏时，若旧分类不可用则回到“全部”，确保当前目标可见。
4. 点击“建造”只调用 [BuildModeController.start_build](../../scripts/world/build_mode_controller.gd#L117)。地图确认仍由 `confirm_current() → GameState.request_build() → BuildingManager.build()` 完成。图鉴只打开 `open_tutorial`，移动走 `start_move`，升级走 `request_upgrade`。管理列表选中与再次点击地图建筑的行为分开。
5. 迁移 `_build_shortcuts`、`_rebuild_manage_list`、`_refresh_right_panel` 和 `_refresh_combo_list`。快捷入口放在世界遮罩下方。将 [引导披露规则](../../ui/main_ui.gd#L762) 集中给 HUD 使用，引导阶段推进与暂停恢复只保留一处。保留 `TutorialOverlay` 的建筑图鉴和 `OnboardingOverlay` 的阶段引导两种独立行为。[标题页](../../scenes/title.tscn) 已有独立场景，沿用继续、新游戏确认和 `launch_action`。

## 4. 世界窗口和 24 个页面标识

[页面分派](../../ui/world_panels.gd)中有 24 个标识。`ui/world_panels.tscn` 保存背景遮罩、窗口、标题、图标、旅程提示、状态、关闭按钮、滚动区和内容槽。保留 `is_open()`、`get_current_panel()`、`open_for_building()`、所有 `open_*`、`close_panels_for_new_game()` 和 `world_view_opened(bool)`。外部调用方不需要知道页面资源路径。

以下每项默认在 `ui/panels/` 创建同名 `<标识>_panel.tscn`，配同名脚本，已有 `class_name` 和脚本路径沿用。例外是 `atlas` 与 `world_view` 复用 `world_view_panel` 的两种显示模式，`quest_editor` 沿用 `player_quest_editor_panel`。每行只为复杂流程设置一个协调者，场景间通过事件请求跳转。

| 页面标识 | 现有入口 → 目标分工 | 必须保留 |
| --- | --- | --- |
| `world_view`、`atlas`、`chapters` | `_build_world_view_content`、`_build_chapters` 和 `WorldViewPanel` → `world_view_presenter.gd` | 区域选择、放大收回、地图移动、好友页码、奖励展开、命书、浮生录与回顾 |
| `character_profile`、`relationship_graph`、`event_timeline` | 现有三个 `setup(self)` 面板 → `character_presenter.gd` | 只展示已知人物与可见经历，保留当前选择、筛选和跳转，关系图仍自绘 |
| `system_communication`、`quest_editor` | 现有两个编辑面板 → `intervention_presenter.gd` | 保留 `refresh_live_data()` 语义，发言、建议、赠物、回应、发布及取消由 `InterventionManager` 执行 |
| `ai_settings` | `AISettingsPanel` → 独立表单，沿用 `AIServiceClient` | 不跟随世界时辰重建，保留地址变更失效、测试期间禁用、关页清空敏感输入及离线回退 |
| `observatory`、`gate` | 观测台、投射门构建函数 → `world_access_presenter.gd` | 发现、放弃、接受、容量和进入世界，候选世界遵循情报限制 |
| `lab`、`host_select` | 研究院、投放构建函数 → `system_presenter.gd` | 研发进度、闲置系统二次确认回收、随缘投放和三生司命盘三选一 |
| `artifact_collection`、`world_intel`、`world_pollution`、`world_ending` | 对应四个构建函数 → `world_intel_presenter.gd` | 神器领取、基础与深层情报、污染来源、宿主与世界终局、归档状态 |
| `ascension_platform`、`ascended_list`、`ascended_profile`、`ascension_story` | 飞升台、名录、档案、纪事 → `ascension_presenter.gd` | 邀请、暂缓、尊重与接引，名录排序、档案快照、纪事筛选 |
| `celestial_treasury`、`training_arena`、`divine_barrier` | 宝库、演武、结界 → `defense_presenter.gd` | 道具归属、编队、演武报告、修复、战役准备、重试、观战和战果 |

把重复的系统条目、人物卡、任务行、事件行、纪事和装备行按实际复用情况放入 `ui/components/`。用 `ui/presenters/display_text.gd` 汇集现有技能、流派、战役、词条和状态的中文显示映射，优先调用已有配置或实例的显示方法。保留 `WorldInstance.clean_ui` 等已有处理。按钮、提示、日志与正文都检查原始 ID、JSON 和未解析标签。

## 5. 切页、刷新与信号

### 世界导航

- [会话控制器](../../scripts/world/world_session_controller.gd)是当前世界的依据。`open_world_view(id)` 遇到不同世界只请求进入，成功后由同步的 `session_changed` 打开页面，失败留在原页并提示。已在同一个世界时可以从子页直接返回观察。关闭世界观察走 `request_return_to_main_world()`，退出通知由会话回调发出一次。关闭全图或世界内子页只回观察，主世界打开的普通窗口直接关。
- `restore_session` 后还有 `game_loaded`，后者要丢弃旧对象、重新读取同 ID 的新实例。按 HUD 当前是否处于观察状态决定是否发 `world_view_opened`，按读档批次决定是否需要重新绑定。新游戏的 `reset_state()` 可能不发会话信号，`game_loaded` 也要能恢复主界面。保留在主世界打开功能面板和投放成功后进入观察的路径。
- [当前跟随操作](../../ui/panels/world_view_panel.gd#L224)直接修改 `world_flags.focus_host`。建议在 `WorldSessionController` 增加一个小入口 `request_focus_host(world_id, host_id) -> bool`。限定本次观察的已连接世界和已有可跟随宿主，沿用已绑定、非竞争者、未飞升条件。仍写同一字段，失败保留原宿主。现有管理器方法签名不变。
- `EventManager.request_opening` 现位于投放成功和内容构建两处。放到首次进入对应宿主、切换跟随或恢复会话的处理里，利用原有事件去重，保留离线回退和失败后重新进入的重试机会。渲染、滚动和资源刷新均不发请求。

### 同页更新

| 触发 | 处理 | 禁止出现的结果 |
| --- | --- | --- |
| 玩家主动切页 | 现页解除订阅、失效旧回调、移出并释放，再挂新页，立即完成首次显示 | 旧按钮仍能提交，或 `open_*` 返回时页面未就绪 |
| 世界、系统、任务、故事、建筑和资源的后台信号 | 沿用 [现有合并刷新](../../ui/world_panels.gd#L582)，每帧至多执行一轮后台刷新，只重绘当前页受影响区域。依据实例 ID 增删列表项 | 每个时辰整页销毁重建、滚动回顶、闪动或丢失选择 |
| 按住鼠标或确认键、拖动、下拉菜单展开 | 保留待刷新标记，互动结束后再应用结构变更，执行操作前仍由管理器复核 | 松开按键点到另一行，或为了保留输入而暂停模拟 |
| 任务、通讯和 AI 表单 | 只更新可变信息，保留草稿、焦点、光标、类型与参数。更换目标时核对目标 ID。AI 设置独立刷新，沿用 `_revision` 和隐藏清理 | 旧请求回写新页，误发给另一位宿主，敏感输入进入日志、截图或存档 |
| 退出、读档、新游戏 | 解除旧 Presenter 的外部连接，取消或忽略失效的延迟回调、计时器和补间。清理旧选择、翻页和临时展开状态，按恢复后的会话重建 | 同 ID 的旧实例残留、一次点击触发多次、旧提示覆盖新窗口 |

世界页只取 [IntelManager](../../scripts/world/intel_manager.gd) 的基础信息、可见标签、异常迹象、污染视图与地图标记。深层内容先查 `is_deep_unlocked`。人物和经历按 `focus_host()`、`known_people()`、`journey_events()` 及既有已探索区域规则筛选。渲染前过滤，连提示与无障碍文本也不传未解锁的真实值。保留 [区域地图](../../ui/region_map.gd)、关系图、立绘合成与地图动效的专用绘制。

## 6. 战斗、剧情和接引

在 `scripts/ui/` 增加 `battle_panel.tscn`、`battle_result.tscn`、`fighter_card.tscn` 和 `ascension_ritual.tscn`，在 `ui/` 增加 `encounter_stage.tscn`。保留 `BattleView`、`BattleCamera`、`PortraitView` 的显示接口及自绘，接引仪式沿用 `play / close / finished`。`BattlePanel` 保留原有观战、入侵、剧情、回放、切磋、结果和关闭入口。

先在测试保护下把 [布局构建](../../scripts/ui/battle_panel.gd#L127)、参战卡、详情和战果提取成场景，保持原推进过程。再把 [播放控制](../../scripts/ui/battle_panel.gd#L916) 移入 `ui/presenters/battle_presenter.gd`，由现有面板唯一的 `_process` 驱动。保留固定步长、倍速、暂停、镜头和刷新节奏。只在累积出 **至少一步** 时调用管理器，两套 `step_active_battle` 都会把零步提升为一步。

| 模式 | 正式推进及结算 | 防重与恢复 |
| --- | --- | --- |
| 普通实战 | [CombatManager](../../scripts/combat/combat_manager.gd#L383) 的 `step_active_battle` 在结束时已结算，跳过用 `skip_active_battle` | 消费返回的结算和快照。同步 `battle_finished` 与方法返回只展示一次，禁止再调用 `settle_battle`。已结算时取既有记录 |
| 神域防守 | [InvasionManager](../../scripts/world/invasion_manager.gd#L586) 的 `step_active_battle` 返回结束后才调用一次 `settle_active_battle`。跳过用 `run_active_battle_to_end`，该方法已结算 | 结算前保留最后画面，结算后用 `get_battle_record` 读取结果。验证结界耐久、掉落和飞升者状态 |
| 回放、切磋、剧情 | 使用独立回放模拟或剧情记录，保留只有剧情的记录和完整回放的区别 | 不调用正式结算，不消耗装备和护命次数，不增加奖励。关页恢复原有暂停和速度，清掉旧邀请与异步对白 |

播放切换前分别比较快照、战果和存档。读档恢复进行中战斗的自动打开逻辑在无头模式会提前返回，需图形模式复验。历史审查的飞升纪事和战斗遮挡列入[视觉验收](ui-refactor-tdd-0.9.md)，具体缺陷以本次基线截图为准。

## 7. 收尾结果

- 新页面通过局部信号请求导航和提示。生产代码中已无 `sp._make_*`、`panel_host._make_*`、`_with_host_content()` 或页面级 `_refresh_content()` 构建调用。保留现有入口脚本，没有新增全局事件总线或自动加载项。
- 流水线、状态字段和导航仍归管理器与会话控制器所有。固定页面只持有当前选择、筛选、草稿和展示状态，不改模拟规则、经济数值或存档格式。
- 已按验收清单迁移旧测试、截图和流程脚本，并保留 `.uid`、既有资源引用与必要的 `.import`。没有新增顶层资源目录，构建复制清单无需调整。
- 截图只写入隔离产物的 `artifacts/screenshots/`，不进入版本库。源码清单在交付前统一更新。
