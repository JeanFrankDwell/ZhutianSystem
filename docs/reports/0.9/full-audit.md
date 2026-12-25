# 《诸天系统供应商》MVP 0.9.0 全工程审查报告

> 审查日期：2026-12-23（UTC 记录见各 `tests/audit_*_09.json` 的 `run_utc`）
> 审查性质：**只读审查 + 独立存档实测**。未新增玩法系统、未做大规模重构、未改动既有玩法数值与美术资源、未覆盖玩家存档、未修改 0.6/0.7/0.8 备份。
> 审查执行：Godot 4.8-stable 无头/带窗口实测、Movie Maker 录屏、Python 3.13 静态统计、独立 `user://audit09_*` 存档、本地 rule/mock AI 服务联调。
> 本报告为总报告；专项细节见 `docs/reports/0.9/` 同目录报告与 `docs/design/`、`docs/planning/` 相关文档。
> 截图说明：`screenshots/` 与 `screenshots_0.9/` 已从当前版本库删除（371 个跟踪文件），完整文件见提交 `672452f`；本文保留截图路径作为历史证据，不代表工作区仍有文件。

---

## 0. 结论摘要（先看这一段）

1. **工程可运行、主流程可通关、无 P0 级阻断**：按正常玩家操作（无 `add_faith`、无直接改境界、无强制飞升/塞装备）从 0 信仰开局，**349 个主世界 tick（4× 速真实 174.5 秒 / 1× 速 698 秒，68 次 UI 操作）走完 23/23 主线**，三次神域防守全部一次通过，存读档完整恢复。12 名宿主 × 100 年真实模拟、10×1000 压力测试、战斗矩阵（85 秒真实模拟）、mock/rule AI 联调均未崩溃、无数据损坏、无不可推进死锁。
2. **但“测试通过 ≠ 可玩”**：当前最伤体验的不是崩溃，而是**内容真实性与表现层**——
   - **P1-01 飞升纪事文本逐字竖排、完全不可读**（`ui/world_panels.gd:2362-2365`，已复现截图 `screenshots_0.9/720p_mvp09_12_ascension_story_log.png` / `1080p_*`）。
   - **P1-02 NPC 人生退化**：12 名宿主中 5 名 100% 时间只做系统专属动作（`system_quest` / `combat_patrol` / `seek_treasure`），签到宿主 100 年只签到 **3 次**；100 年 12 人 **0 死亡、0 任务失败**；单名宿主历史事件膨胀到 **14,405 条**，重要记忆 120 条中同一句重复 114 次。作为“真实人生模拟”卖点尚不成立。
   - **P1-03 玩家建议近乎无效**：同一存档快照对照实验显示，低信任宿主收到建议后 6 天行为增量与对照组 **完全相同（+0）**；`pending_advice` 过期后从不清理（100 年时仍留着 day 10779 的建议）。
   - **P1-04 存档膨胀与重复**：349 tick 的存档 **2.07 MB**；10 份演武场战报追加 **+730 KB**；3 份入侵回放 **442 KB**；10×1000 压力场景存档 **88.6 MB**、保存 5.7 秒。20/60 角色有重复重要记忆。
   - **P1-05 AI 仅完成 rule/mock 联调**：环境无 Ollama、无本地 11434 服务、无 API Key 环境变量，**真实 LLM 未联调**（不下载模型、不调用付费 API），文中不会把 mock/规则结果冒充 LLM。
   - **P1-06 微体验/表现层缺失**：主世界是静态像素建筑 + 浮岛绘制（仅有云气/浮石缓慢自绘微动效、飞升仪式光柱粒子），无道路/装饰/居民/建筑动画/音频（0 个音频文件）；世界观察是区域节点示意图（矩形 + 连线 + 光点）+ 文字面板，看不到宿主移动、对话、战斗过程；飞升者只是叠在地图上的静态标记。
   - **P1-07 终局战斗观感遮挡**：右侧信息面板遮住右侧敌人/天魔统领（0.8 已知问题仍存在），结界参与者使用通用头像；结算面板 `BBCode` 标记原样显示 `[color=#9fd8ff]…[/color]` 且底部内容被裁切。
3. **平衡现状（不改数值，仅给证据）**：2A 对黑潮/天魔统领胜率 0%；3A 对天魔统领仅 48%（无装备/无护命）；3S 98%、3SS 100% → 2A→3A→3S 存在明显难度断崖。流派中毒/法师显著强于体修/剑修；1v1 中毒对剑修 100% 胜；阵型“强攻”最优，防守阵未优于均衡阵；单件超品中镇岳鼎/破魔弓显著强，长明灯/万毒珠/星河阵盘在单前卫测试下收益近 0（星河阵盘/长明灯的真实收益需装进结界，测试方法有 caveat）。
4. **可玩时长（估算，非精确）**：当前 23 步主线 + 一次完整防守链约 **30 分钟–1 小时**阅读体验；全收集/多周目约 **2–5 小时**；10 小时以上需要 NPC 生活、AI、微体验、装备/神器获取链补强，当前**不支持长期留存**。
5. **P0 级问题：0 项**（经正常流程、存读档、100 年模拟、压力测试、战斗矩阵、AI 联调验证）。P1 级 7 项，P2 级 8 项，P3 级 4 项，详见 §5。

---

## 1. 基线确认与审查方法

### 1.1 版本与文档

| 项目 | 结果 | 证据 |
|---|---|---|
| 引擎 | Godot 4.8-stable (official) | 各 `tests/audit_*_09.json` `engine` |
| 工程基线 | MVP 0.8 功能基线（0.9 为审查轮，未新增功能）；存档 `save_version = 7` | `docs/development/handoff-0.8.md`、`docs/reports/archive/mvp-0.8.md`、`tests/audit_save_09.json` |
| `project.godot` | 未设置 `config/version` 字段；主场景 `res://scenes/main.tscn`；1280×720，stretch `canvas_items` | `project.godot` |
| `docs/development/handoff-0.8.md` | 存在（0.8 交接说明；测试数量、命令、6/7/8 结构；现位于 `docs/development/`） | `docs/development/handoff-0.8.md` |
| `docs/reports/archive/mvp-0.8.md` | 存在（0.8 数据流、已知问题） | `docs/reports/archive/mvp-0.8.md` |
| `SOURCE_MANIFEST.sha256` | 审查开始前 822 行；审查结束时曾重算并纳入 0.9 脚本/报告/截图；2026-12-25 仓库整理后改由 `tools/update_source_manifest.ps1` 按 Git 文件重算，不含截图/视频 | `SOURCE_MANIFEST.sha256` |
| “完整游戏策划书” | **未找到**。工程内仅有交接/交付文档与 `ai_service/README.md`，无完整策划书 | 全盘 `*.md/*.txt` 检索 |
| Git 仓库 | **不是 Git 仓库**（无 `.git`） | 目录检查 |
| 备份 | 0.6：`C:\Users\admin\AppData\Local\Temp\ZhutianSystem_v0.6.0_source_backup`（642 文件，未动）；0.7：`C:\Users\admin\Desktop\ZhutianSystem_v0.7.0_source_backup`（721 文件，未动）；0.8：`C:\Users\admin\Desktop\ZhutianSystem_v0.8.0_source_backup`（823 文件不含 `.godot`，未动） | 目录检查 |
| 玩家存档 | 全程使用 `user://audit09_*.json` 独立存档；未写默认 `user://savegame.json` | 各审计脚本 `save_path` |
| 测试回归（0.9 重跑） | `test_runner` 939/939；`test_mvp06` 154/154；`test_mvp07` 105/105；`test_mvp08` 147/147 | `tests/audit_regress_*_09.log` |

> 说明：0.6 原始工程仍在临时目录备份中，工作目录 `ZhutianSystem_v0.6.0_source` 是持续升级的工作副本；0.7/0.8 独立备份可恢复。

### 1.2 审查证据文件（全部真实运行产生，可复核）

| 证据 | 内容 |
|---|---|
| `tools/audit_static_09.py` → `tests/audit_static_09.json` | 文件/行数/函数/信号/管理器/依赖边/JSON/资源统计 |
| `tests/audit_playthrough_09.gd` → `.json` | 30 步正常玩家流程（真实 tick、真实 UI/API、独立存档） |
| `tests/audit_npc_life_09.gd` → `.json` | 4 世界 × 3 宿主 × 100 年真实模拟（573,962 ms CPU 时间） |
| `tests/audit_advice_09.gd` → `.json` | 同一存档快照重放的玩家建议对照实验 |
| `tests/audit_balance_09.gd` → `.json` | 40/60 seeds 战斗矩阵（85,339 ms） |
| `tests/audit_save_09.gd` → `.json` | 存档大小、耗时、内存、重复、引用、安全扫描 |
| `tests/perf_runner.gd` → `tests/audit_perf09_*.log` | 1×20×100y、5×100×10y、10×100×10y、10×1000×10y |
| `tests/ai_integration_runner.gd` → `tests/audit_ai09_mock.log` / `_rule.log` | 本地 stdlib AI 服务 rule/mock 真实 HTTP 联调 |
| `tests/audit_screenshot_09.gd` → `screenshots_0.9/*.png` | 18 场景 × 720p/1080p 共 36 张新截图 |
| `tests/audit_battle_video_09.gd` → `screenshots_0.9/videos/*.avi` | 3 段真实战斗视频（1v1、3v3 黑潮、天魔统领） |
| `tests/audit_video09_*.log`、`tests/audit_regress_*_09.log` | 录屏与回归日志 |

> 环境：Windows 11，Godot 4.8 console，Python 3.13（`-I` 运行），无 Git；所有“真实耗时”为墙钟测量；压力用例超出 40 秒上限的明确标 `capped`，其全量耗时由吞吐量估算（报告内均标“估算”）。

---

## 2. 工程规模与架构

### 2.1 规模统计（`tests/audit_static_09.json`）

| 指标 | 数值 |
|---|---|
| 文件总数（不含 `.godot`） | 824（审查开始时；0.9 产物加入后见文末） |
| GDScript | 99 个（生产 82，测试 17） |
| GDScript 总行数 / 代码行 | 46,822 / 41,659 |
| 生产代码行 / 测试代码行 | 30,932 / 10,727 |
| Python | 6 个文件，1,017 行（AI 服务） |
| JSON | 34 个（`data/` 24 个数据文件 + 画像配置 + 测试报告） |
| 场景 `.tscn` | 3（`scenes/main.tscn`、`scenes/buildings/building_view.tscn`、`scenes/world/main_world.tscn`） |
| 资产文件 | 306（PNG 304、TTF 0、音频 0） |
| 信号 | 声明 52、`connect` 100、`emit` 128 |
| 依赖边（静态 import/类引用） | 519 |
| 管理器/核心类（静态统计口径） | 25 个（见 §2.2） |

### 2.2 体量最大的文件（生产）

| 文件 | 行数 | 说明 |
|---|---:|---|
| `ui/world_panels.gd` | 2,381 | 约 30 个面板的构建/刷新/事件处理，单文件 120 函数，最大 UI 膨胀点 |
| `scripts/save_manager.gd` | 1,836 | v1–v7 迁移 + 全部存档段读写 |
| `scripts/world/corruption_manager.gd` | 1,503 | 污染世界状态机 |
| `scripts/world/competition_manager.gd` | 1,442 | 竞争系统（静态/RefCounted 大模块） |
| `scripts/world/world_simulation.gd` | 1,346 | 世界日循环、宿主行动、结算 |
| `scripts/ui/battle_panel.gd` | 1,278 | 观战、回放、结算、入侵战斗 |
| `scripts/world/ascension_manager.gd` | 1,208 | 飞升、阵型、演武场、飞升纪事 |
| `scripts/combat/combat_simulation.gd` | 1,202 | 唯一战斗内核（竞技场/入侵/竞争共用） |
| `scripts/world/invasion_manager.gd` | 805 | 入侵战役/防守/故人归来 |
| `scripts/building_manager.gd` | 807 | 主世界建造/升级/组合 |
| 测试：`tests/test_runner.gd` | 4,871 | 151 函数，最大单测文件 |

体量最大的函数：`tests/screenshot_runner.gd::_run`（459 行）、`screenshot_runner_07::_run`（275）、`screenshot_runner_08::_run`（270）、`batch_battle::_initialize`（234）、`battle_panel::_build_ui`（231）、`character_instance::to_dict`（230）、`panels::character_profile refresh`（205）、`decision_manager::_execute_decision`（182）、`system_communication::refresh`（179）、`player_quest_editor::refresh`（176）。

**判断**：0.8 新增功能没有另起炉灶，全部接入既有管理器；没有出现第二个战斗引擎（`CombatSimulation` 被竞技场/入侵/竞争共用）；但 **UI 与存档管理器已明显膨胀**，`world_panels.gd` 一个文件承担 ~30 个面板的构建与逻辑，是后续维护和 UI 修改的主要风险点（不是当前 P0，列为 P2 结构债）。

### 2.3 管理器与核心类清单（`audit_static_09.json::managers`）

**节点级（场景树，随主场景常驻/自动加载）**：`GameState`、`BuildingManager`、`TickManager`、`SaveManager`、`EventManager`、`WorldManager`、`QuestManager`、`SystemManager`、`WorldSimulation`（Simulation）、`WorldSessionController`、`MainLineManager`、`DecisionManager`、`InterventionManager`、`AIServiceClient`、`CombatManager`、`AscensionManager`(Node)、`InvasionManager`(Node)、`MainUI`/`WorldPanels`/`BattlePanel`。

**RefCounted/静态数据管理器**：`BuildingInstance`、`CombatSimulation`、`ProjectileSimulation`、`StatusEffectManager`、`EquipmentManager`、`TreasureManager`、`ArtifactManager`、`CharacterInstance`、`CompetitionManager`、`CorruptionEventManager`、`CorruptionManager`、`CorruptionStoryManager`、`FallenHostReturnManager`、`GoalManager`、`IntelManager`、`LifeSimulation`、`MemoryManager`、`RelationshipManager`、`StoryManager`、`SupplierInstance`、`SystemInstance`、`WorldInstance`。

### 2.4 依赖图（静态依赖，简化）

```
                        ┌──────────────────────── 场景树 (scenes/main.tscn) ───────────────────────┐
                        │                                                                          │
                     MainUI ── WorldPanels(2381行, ~30面板) ── BattlePanel(1278行)                │
                        │            │                              │                              │
                        │            ▼                              ▼                              │
                        │      GameState ◄── TickManager ──► CombatManager                      │
                        │       │   │           │                 │                               │
                        │       │   │           ├──► Simulation(WorldSimulation)                │
                        │       │   │           ├──► AscensionManager(Node, 自增 _main_tick)     │
                        │       │   │           └──► InvasionManager(Node, 自增 _main_tick)      │
                        │       │   ▼                                                            │
                        │       │ BuildingManager ── BuildingInstance/BuildingView                │
                        │       ▼                                                                │
                        │  WorldManager ── WorldInstance ──┬─ CharacterInstance ─ MemoryManager   │
                        │       │                          ├─ RelationshipManager                 │
                        │       │                          ├─ GoalManager / LifeSimulation        │
                        │       │                          ├─ StoryManager / IntelManager         │
                        │       │                          └─ Corruption/Competition/Decision      │
                        │       ▼                                                                │
                        │  SystemManager ── SystemInstance                                       │
                        │  QuestManager / EventManager / MainLineManager / SaveManager(1836行)   │
                        │  EquipmentManager / TreasureManager / ArtifactManager / FallenReturn   │
                        │  AIServiceClient ──HTTP──► ai_service (Python, 默认关闭, rule fallback) │
                        └──────────────────────────────────────────────────────────────────────────┘
```

- 依赖入度最高的文件：`ui/world_panels.gd`(26)、`world_simulation.gd`(15)、`ui/panels/world_view_panel.gd`(14)、`save_manager.gd`(12)、`ascension_manager.gd`(12)、`battle_panel.gd`(11)。
- 数据管理器（RefCounted）直接接收 `WorldInstance`/`CharacterInstance` 并就地修改，没有独立仓储层；这是轻量 Godot 项目的合理取舍，但意味着“状态写入口”分散在各 Manager 方法中，而不是集中在一处。
- **UI 直接写状态检查**：静态正则扫描 `ui/`、`scripts/ui/` 对 `GameState`/管理器状态字段的直接赋值，命中 **0**；UI 通过 `GameState.request_*`、`asc.*`、`inv.*`、`EquipmentManager.equip` 等命令方法操作，未发现 UI 绕过管理器直接改 `faith`/`worlds`/`characters`。审计脚本中的正常流程也全部走这些入口。

### 2.5 数据流（一次主世界 tick 与一次世界日推进）

```
TickManager._physics_process(delta)
  └─ 累计 delta*speed (1/2/4) ≥ tick_interval(2.0s) → emit tick
       ├─ GameState.on_tick()            → 建筑信仰产出、组合效果、主神殿/任务状态
       ├─ SystemManager.on_main_tick()   → 研发进度（5 tick，神慧词条 4 tick）
       ├─ WorldSimulation.on_main_tick() → 每个连接世界 advance_world_days(days_per_tick)
       │      ├─ 世界日循环: 需求/年龄/寿命/突破检查/事件抽取/污染/竞争/目标
       │      ├─ 宿主行动选择 HostBehavior.choose_action（含 pending_advice 修正）
       │      ├─ 执行行动: checkin / cultivate / rest / seek_treasure / system_quest /
       │      │            combat_patrol / interact / move / use_item / idle
       │      ├─ 任务/战斗/贡献/信仰回流 → QuestManager / CombatManager / GameState.add_faith
       │      └─ MemoryManager.record_event_memories → recent / important（上限 120/30）
       ├─ AscensionManager.on_main_tick() → _main_tick += 1, 冷却、伤势恢复、邀请状态
       ├─ InvasionManager.on_main_tick()  → _main_tick += 1, 战役 warning/prep/recovery
       └─ MainUI._on_tick() → 刷新 HUD/面板（无 _process 轮询数据）
```

**时间源检查**：主时间只来自 `TickManager`；`AscensionManager` 与 `InvasionManager` 各自连接 `tm.tick` 并维护**各自的 `_main_tick` 副本**（`ascension_manager.gd:22/41-42/1135`，`invasion_manager.gd:24/41-42/332-333`），两者与 `GameState.tick_count` 三处计数会在读档/测试夹具构造 `force_decision`/`ignore_cooldown` 时出现不同步风险（当前实测一致，不是已发生 bug，但属于结构隐患 P2/P3）。战斗面板用真实 `_process` 做观战动画时间轴，与主 tick 解耦；`tests` 中通过 `advance_world_days` 直接推进世界日，不经过主 tick（仅测试用）。

### 2.6 结算幂等/重复发放检查

| 结算点 | 幂等键/机制 | 审查结果 |
|---|---|---|
| 飞升 | `settlement_id = ascend:world_id:char_id` | 读档后重复确认无效（`audit_save_09.json` 无重复飞升者） |
| 飞升赠礼 | `host_gift:ascension_gift:world_id:char_id` | 每宿主仅一次 |
| 任务奖励 | `QuestManager` 任务状态 `rewarded` + `settlement_id` | 读档后无重复发奖（回归用例通过） |
| 入侵/防守 | `active_battle_id`、`settled_battle_ids`、`defense_results` | 实测 3 场战役各 1 条记录，无重复 |
| 演武场 | 只读报告，不写真实战斗历史（上限 10） | 15 次模拟后仍 10 份，`arena_cap_test` 通过 |
| 战斗回放 | 回放只读不结算（回归用例通过） | 通过 |
| 神器/宝库 | 唯一归属 + `pending_gift_claim` | 未发现重复；正常 349 tick 流程未触达神器领取 |

**结论**：未发现重复发放/重复结算导致的数据损坏。

---

## 3. 架构专项检查结果（对照审查要求 II）

| 检查项 | 结果 | 说明 |
|---|---|---|
| 文件/行数统计 | 已完成 | §2.1 |
| 管理器清单 | 已完成 | §2.3（25 个） |
| 管理器依赖关系 | 已完成 | 519 条边，入度最高为 `world_panels.gd` |
| 信号连接关系 | 已完成 | 声明 52 / 连接 100 / 发出 128；集中在 `main_ui`、`world_panels`、`main_line_manager` |
| 体量膨胀文件 | 已定位 | `world_panels.gd`(2381)、`save_manager.gd`(1836)、`corruption_manager.gd`(1503)、`competition_manager.gd`(1442)、`world_simulation.gd`(1346)、`battle_panel.gd`(1278)、`ascension_manager.gd`(1208)、`combat_simulation.gd`(1202) |
| 重复管理器/重复数据 | 部分存在 | ① `AscensionManager`/`InvasionManager` 各持 `_main_tick` 副本；② `world_stars.json` 的 `ascension_mapping` 与 `ascension.json` 的 `ranks` 两处定义（当前值一致，改一处易漏另一处）；③ `systems.json.reserved_system_types` 与实现矛盾（见 §3.2）；④ `data/worlds.json` 3 模板共用同构结构，事件模板各 109 条但文本结构相同 |
| 信号/连接可维护性 | 可接受 | 无悬空连接导致的错误；`_exit_tree`/断开逻辑未逐条审计 |
| UI 直接改状态 | 未发现 | 正则命中 0；UI 全部走 `request_*`/管理器命令 |
| 时间源 | 基本单一 | 主时间 `TickManager`；战斗观战为真实 `_process`；`AscensionManager`/`InvasionManager` 自增 `_main_tick` 为冗余时间源 |
| 结算重复 | 未发现 | §2.6 |
| 死代码/未触发功能 | 存在 | §3.2 |
| 硬编码叙事 | 存在但集中 | 面板文案硬编码在 `world_panels.gd`（约 30 个面板），故事/事件文本主要在 `data/*.json`；`main_line_manager.gd` 23 步标题/描述硬编码在脚本中（未在 JSON），可维护性一般 |
| 测试专用逻辑 | 未见生产分支 | 测试夹具通过直接调用管理器/设置字段构造；生产代码未见 `if OS.has_feature("test")` 或类似分支（静态检索未发现） |
| 不可达/未触发功能 | 见 §3.2 | 部分为预留，部分为正常流程未命中 RNG |

### 3.1 架构判定

- **优点**：单战斗内核、单主循环入口、读档统一走 `SaveManager`、结算有幂等键、没有第二个 Godot 工程或第二套战斗代码；0.8 内容接入方式保守，没有破坏 0.6/0.7 存档结构（v1–v7 迁移在回归测试中全部通过）。
- **风险**：`world_panels.gd` 与 `save_manager.gd` 两个“上帝文件”继续膨胀；`AscensionManager`/`InvasionManager` 两套 tick 副本；`world_simulation.gd` 中行动选择/执行/记忆/事件耦合在一个日循环内；`WorldPanels` 直接调用多个管理器做结算/装备/战斗入口，缺少统一命令层。以上均为**结构债**，不是当前不可玩的原因，不建议在 0.9 大重构（按约束不做大重构）。

### 3.2 死代码、预留与“配置存在但未实证触发”清单

| 项目 | 配置/代码 | 状态 | 证据 |
|---|---|---|---|
| `systems.json.reserved_system_types` 含 `quest_system`/`treasure_system`/`combat_aux_system` | `data/systems.json` | **标记过期**：三个类型在代码与测试中已实现并可触发（0.8 起），`reserved_system_types` 未清理，且 `implemented:false` 类标记误导 | `audit_static_09.json` `systems.json` 解析失败（UTF-8 BOM）；脚本读取用 `utf-8-sig` 正常 |
| 预留词条 `near_death_protection` | `data/systems.json.reserved_affixes` | 预留，未实现 | 代码无消费点 |
| `future_artifacts` 6 个 | `data/artifacts.json` | 预留，无实现 | `ArtifactManager` 仅处理 2 个现有神器 |
| 6★ 世界 | `data/world_stars.json` `count_stars=6` | 扩展预留（disabled/extension_only），当前最高可用 5★ | 配置/UI 有说明 |
| 世界模板的“6★”与“特殊终局”标志 `is_six_star_special` | `world_instance.gd` | 仅字段，未在正常流程触发 | 正常 30 步只生成 1★ 世界 |
| `ai_service.json.max_context_tokens=1200` | `data/ai_service.json` | **已定义未使用**：客户端未按 token 裁剪上下文 | `ai_service_client.gd` 检索无使用 |
| 普通装备数值 | `CharacterInstance.equipment` 仅名称 | 无攻击/防御/生命/暴击字段 → 战斗中等价于无装备 | `audit_balance_09.json::common_equipment_note` |
| 神器“圣天眼/诸天镜” | `data/artifacts.json` + `artifact_manager.gd` | 已实现/可领取，但正常 349 tick 流程未触达（需遗迹任务链与信仰成本） | 见可玩性/经济报告 |
| 污染净化、竞争、4★/5★ 世界 | `corruption_manager.gd`、`competition_manager.gd`、`world_stars.json` | 已实现；正常 349 tick 流程因 RNG 未生成污染/竞争世界，仅在 NPC 100 年实验（强制污染 5★）与既有 0.7 测试中验证 | `audit_npc_life_09.json`、0.7 回归 105/105 |
| 动态事件 14 条 / 决策 3 类 / 特殊故事 1 条 | `data/dynamic_events.json`、`decisions.json`、`story_events.json` | 已配置；触发频率不均（见 NPC 报告：`last_ferry` 少、`master_injured` 重复 118 次） | NPC 报告 §3 |

### 3.3 代码质量/工程卫生问题

1. `data/systems.json` 带 UTF-8 BOM：Godot `FileAccess.get_as_text()` + `JSON.parse_string` 若未剥离 BOM 会解析失败（Python 需 `utf-8-sig`；静态工具已因此专门处理）。0.8 测试通过说明加载路径剥离了 BOM，但这是脆弱点（P3）。
2. `AscensionManager` 与 `InvasionManager` 各自维护 `_main_tick`（`ascension_manager.gd:22,1135`；`invasion_manager.gd:24,332`），读档时各自恢复；当前一致，但若某个入口直接调用 `on_main_tick()`（例如 `invasion_manager.gd:349` 在 reset 时手动调用）会造成 tick 偏差（P3 结构隐患）。
3. `issues`: `ascension_manager.gd:1080-1094` 演武场报告上限 10 但每份是完整 simulation report（含 action/damage 事件），导致 +730 KB/10 份（P1-04）。
4. 无 Git：无法用 diff 追踪 0.8/0.9 变更，只能靠 `SOURCE_MANIFEST.sha256` 与备份对比；审查期间新增文件已纳入清单（P3 流程建议）。
5. 文档缺口：无“完整游戏策划书”；`docs/development/handoff-0.8.md` 仍为 0.8 版本，未写入 0.9 审查结果；0.8 交付报告的已知问题列表与本报告 P1 对应但未修复。建议 0.9 后续把本审查报告作为基线文档更新交接与文档索引。

---

## 4. 各专项实测结果速览（细节见专项报告）

| 专项 | 关键实测 | 报告 |
|---|---|---|
| 正常流程可玩性 | 30 步 / 349 tick / 23/23 主线 / 3 次防守一次过 / 68 次 UI 操作 / 4× 174.5s、1× 698s / 存档 2.07 MB 读档恢复完整 / 唯一“blocker”是脚本自己先接受世界后建投射门的顺序错误，非游戏缺陷 | [`playability.md`](playability.md) |
| 主世界管理体验 | 建筑 9 种可建/可升级/可移动；浮岛像素建筑 + 组合连线高亮；无道路、无装饰、无居民小人、无建筑动画；扩建只是网格内摆位 + 浮岛固定边界；“飞升者层”是静态标记/头像（可点开档案） | [`playability.md`](playability.md)、[`ui-art.md`](ui-art.md) |
| 微体验 | 区域节点图（5 节点/世界，矩形+连线+宿主光点+污染“污”标）可点击；宿主移动只在区域间瞬移（数据层 location_id），无地图内行走；NPC 对话/秘聊/宗门生活仅事件文本；无内景；势力地理以区域归属/控制标签+文字表达；外观靠 32×32×16×3 组合头像；除主世界环境微动效与飞升仪式光柱粒子外，无角色/建筑动画 | [`playability.md`](playability.md) §4、[`ui-art.md`](ui-art.md) |
| NPC 人生真实性 | 12 宿主 × 100 年：0 死亡（年龄 119–137，寿命 420–880，经历 15 次延寿）、目标完成 15/失败 27、关系边 2–13、仅 1 人师徒、5 人 100% 系统专属动作、签到总次数 9（全 12 人）、历史事件 28,890 中 28,800 为两类刷屏事件、4/12 重要记忆 120 条中 ≥85% 同一重复 | [`npc-life.md`](npc-life.md) |
| 玩家建议 | 同快照对照：建议写入 `pending_advice`，但 6 天行为增量 +0；过期建议不清理 | [`npc-life.md`](npc-life.md) §5 |
| AI 服务 | 真实 HTTP 联调：rule/mock 各 4/4 成功、健康检查通过；无真实 LLM 可用（`OLLAMA_NOT_FOUND`、`OLLAMA_API_NOT_RUNNING`、无 API Key 环境变量）→ **真实 LLM 未测**；上下文案内记忆数量上限、无多轮、token 预算未用；AI 结果只写入显示文本/摘要/合法决策，不改核心数值 | [`ai-integration.md`](ai-integration.md) |
| 战斗 | 4 流派/16 玩家技能（配置 28 含敌人技）；40–60 seeds 矩阵；3 段真实视频；平均时长 5–23s；2A→3A→3S 难度断崖；7 个已知观战/UI 问题 | [`combat-economy.md`](combat-economy.md)、[`ui-art.md`](ui-art.md) |
| 平衡与经济 | 全部矩阵与里程碑见报告；正常流程 1002 总信仰中约 688（68.7%）来自建筑、约 314（31.3%）来自宿主/防守；后期单 tick +72/+122 通胀；无循环依赖/无永久 RNG 死锁 | [`combat-economy.md`](combat-economy.md) |
| UI/美术 | 36 张 720p/1080p 新截图逐页核对；24 类页面的可用性/问题见报告；飞升纪事竖排、BBCode 原样、原始 ID/英文/JSON/浮点泄漏、720p 小字与折叠 | [`ui-art.md`](ui-art.md) |
| 性能与存档 | 1×20×100y：62.5s，avg 1.71ms，max 12.06ms，188MB/243.5MB，存档 2.74MB/156ms；10×100×10y：avg 38.5ms，max 85.6ms，17.3MB/1114ms；10×1000×10y：avg 440ms，max 876ms，2.64GB，估算全量 26.8 分钟，存档 88.6MB/5.7s；存档安全扫描全 false | [`performance-save.md`](performance-save.md) |
| 内容规模 | 4 系统 / 9 建筑 / 8 词条 / 8 超品 / 2+6 神器 / 3 模板×5 区域×10 角色模板 / 8 境界 / 6 星级（5 可用）/ 14 动态事件 / 3 决策类 / 1 特殊故事 / 4 流派 28 技能 / 5 敌人单位 / 3 战役 / 23 主线；音频 0 | [`content-inventory-0.9.md`](../../design/content-inventory-0.9.md) |

---

## 5. 问题清单（P0–P3）

> 分类口径：**P0** 崩溃/数据损坏/无法推进/资源重复/严重逻辑错误；**P1** 缺失核心玩法/AI 未接入/宿主人生重复/严重 UX；**P2** UI 打磨/内容深度/战斗手感/数值；**P3** 装饰/细节/扩展。
> 每条包含：描述、证据、文件/函数、复现、玩家影响、建议修复、优先级、预估工作量。

### P0（0 项）

**未发现已确认的 P0 问题。** 已验证项：

- 正常玩家 30 步流程无崩溃、无软锁（唯一 `blockers` 条目是审查脚本第 6 步自身顺序错误：未建投射门先点接受世界，游戏正确拒绝并提示“未建投射门或容量不足”；随后建门通过）。
- 存读档完整（`save_ok=true/load_ok=true/restored=true`，23 主线、3 飞升者、3 世界、486 信仰、3 件装备全部恢复）。
- 12 宿主 × 100 年 + 4 世界模拟无崩溃、无数据损坏。
- 10×1000×10y 压力未崩溃（受 40 秒上限截断，数据未损坏）。
- 战斗矩阵 85 秒 / 16 类对局无异常结果。
- 资源重复检查：仅发现 16 个**透明 1×1 占位 PNG**（配饰/发片 back 层）哈希相同，属美术占位，不是功能资源重复。
- 存档安全检查：不含 `api_key`/`OPENAI_API_KEY`/`sk-`/`ai_service` 字符串。

> 残余 P0 风险提示（未证实，需后续关注）：① 超大规模（10 世界×1000 人）内存峰值 2.64 GB，若玩家机器内存 ≤8 GB 且同时开其他程序可能触发 OOM/系统换页（性能报告 P2-05）；② 世界数无硬上限 + 每世界 100 角色，极端多世界存档可能使单次存档 JSON 达到数十 MB、save/load 卡顿数秒（实测 88.6 MB/5.7s）。当前均不构成“已发生 P0”，故不列入 P0，但应在 0.9 后续处理。

---

### P1（7 项）

#### P1-01 飞升纪事面板文本逐字竖向换行，核心剧情不可读

- **描述**：打开“飞升纪事”后，每条记录的标题文字被渲染为每行 1 个字（如“【 / m / e / e / t - / a / s / c / e / n / d / e / d / 】”），整页不可阅读。原因：`_build_ascension_story_content` 把 `wrap=true` 的 Label 放进 `HBoxContainer`（`header.add_child(_make_label(..., true))`），未给 `size_flags_horizontal = SIZE_EXPAND_FILL`/`custom_minimum_size`，HBox 按最小宽度分配导致自动换行按 1 字符折行。
- **证据**：`screenshots_0.9/720p_mvp09_12_ascension_story_log.png`、`screenshots_0.9/1080p_mvp09_12_ascension_story_log.png`（0.8 的 `720p_mvp08_12_ascension_story_log.png` 同样存在）。
- **文件/函数**：`ui/world_panels.gd:2346-2381` `_build_ascension_story_content()`（标题行 `2362-2365`）。
- **复现**：正常流程进入飞升台 → 完成一次飞升 → 点击“飞升纪事”即可。
- **玩家影响**：0.8 的核心叙事奖励（飞升纪事）完全无法阅读，玩家失去飞升动机与故事反馈。
- **建议修复**：标题 Label 改为 `VBox` 两行（标题一行、元信息一行）或设置 `size_flags_horizontal = Control.SIZE_EXPAND_FILL`、`custom_minimum_size.x = 400`；同时给 `header` 内第二段元信息标签设置 `autowrap_mode=OFF` + `size_flags_vertical`。修复后在 720p/1080p 重新截图验收。
- **预估工作量**：S（0.5–1 小时 + 截图复核）。

#### P1-02 NPC 人生模拟退化：系统专属动作占满、签到失效、事件/记忆刷屏、无死亡与失败

- **描述**：
  - 12 名宿主 100 年中，5 名（`楚问天`、`萧子墨`、`萧疏影`、`沈星河`、`沈清羽`）**100% 天数只执行单一系统动作**（`system_quest` 36,000 / `combat_patrol` 36,000 / `seek_treasure` 34,616），`routine_ratio=0/1`，`social_goal_ratio=0/1`，完全没有修炼、休息、社交或目标行动。另有 2 名宿主 100% 由 cultivate/rest 组成（`陆知行`、`白逸尘`、`苏晚晴`、`陆青云`），实际只有 4 种“主导动作”覆盖 12 人。
  - 签到系统宿主（4 人）100 年每人只签到 **3 次**（总计 9 次）；`HostBehavior.choose_action` 第 50 行按 `checkin_streak * 6` 扣分，连续签到后 checkin 分数被扣到低于 cultivate(46)，导致“签到系统宿主不签到”的反直觉循环（`host_behavior.gd:45-54`，`world_simulation.gd:756-797`）。
  - 100 年 12 人 **0 死亡**（年龄 119–137，寿命 420–880，经历 15 次 `lifespan_extended`），**0 任务失败**（无玩家发任务时系统任务不失败），目标完成 15 / 失败 27，但失败集中于固定的 3 个短期目标；12 人仅 1 人有师徒关系。
  - 历史事件总量 28,890，其中 `competition_cooperate` 14,400 + `opportunity_claimed` 14,400 = **99.7%** 为两个刷屏事件；`苏晚晴` 个人历史 7,205 条、`沈清羽` 14,405 条、`沈星河` 7,207 条（4★/5★ 世界）。重要记忆中同一句重复：`陆知行` “重伤垂危…向同道求助” 86 次、“暂离寻找药材” 21 次、“以自身资源救治师父” 11 次（120 条里 118 条同一事件）；`柳青云` “对系统产生怀疑” 118 次；`萧灵儿` 《最后一渡》 114 次。
- **证据**：`tests/audit_npc_life_09.json`（`year30`、`year100`、`summary`）；摘要：`deaths_recorded=0`、`hosts_with_failed_quests=0`、`history_events_total=28890`、`routine_ratio_max=1.0`、`routine_ratio_min=0.0`、`routine_ratio_avg=0.526`、`distinct_action_signatures` 仅 4 种。
- **文件/函数**：`scripts/world/host_behavior.gd:26-196` `choose_action()`（第 45–54 行签到评分与 streak 惩罚；第 178–186 行建议加分）；`scripts/world/world_simulation.gd:668`（系统专属动作分支）、`:756-797`（签到与连续签到）；`scripts/world/memory_manager.gd:84-125`（重要记忆按事件追加，`_add_important` 仅按 event_id 去重，不按文本/类型合并）；`scripts/world/competition_manager.gd`/`corruption_manager.gd`（`competition_cooperate`/`opportunity_claimed` 每次触发写历史）。
- **复现**：`godot --headless --fixed-fps 60 --path . --script res://tests/audit_npc_life_09.gd`（约 9.4 分钟；夹具投放系统后真实 `advance_world_days` 到 100 年）。
- **玩家影响**：玩家在世界观察面板看到的是同一句话刷屏、同一个动作循环、没有生老病死；核心卖点“观察宿主真实一生”不成立，4★/5★ 世界反而更严重（历史/重复事件更多）。
- **建议修复**（不改变玩法规则，仅修正行为权重与记录策略，建议作为 0.9 最高优先专项）：
  1. 签到 streak 惩罚改为只影响“连续签到奖励”或设上限（例如 `min(score, 46 - streak*6)` 不得低于 cultivate 基础分的一半），保证签到系统宿主日常签到率 >80%；在 `HostBehavior` 加冷却/多样性权重，避免单一动作 100% 占满。
  2. 系统专属动作（`system_quest`/`combat_patrol`/`seek_treasure`）改为“有冷却/有进度目标时才高权重”，其余日子回到通用行动池；验证 12 宿主行为分布（top action 占比 ≤60%）。
  3. `MemoryManager._add_important` 增加“同类型/同文本在 N 天内合并为计数”的规则；`personal_history` 对重复事件按日聚合或设上限；`competition_cooperate`/`opportunity_claimed` 只有状态变化才记录。
  4. 给 4★/5★ 世界加“寿命压力/战斗风险/失败概率”参数，确保 100 年样本中至少出现自然死亡、任务失败、堕落/净化分支；同时补“宿主死亡后接替/世界延续”规则（未验证，需先确认设计）。
  5. 复跑 `audit_npc_life_09.gd` 验收：100 年至少 1–2 例死亡、0 个 100% 单动作宿主、签到次数与 streaks 正常、重要记忆重复率 <20%。
- **预估工作量**：L（3–5 天：行为权重 + 记忆去重 + 死亡/失败验证 + 复跑 10 分钟模拟）。

#### P1-03 玩家建议几乎不产生可观察影响，且 `pending_advice` 过期后不清理

- **描述**：对同一存档快照（1★ 青云界 `顾子墨`，签到宿主，信任 11，健康 67，第 15 天，`sect_hall` 支持签到）分别执行 control / 建议 cultivate / rest / system_task，读档后推进 6 天（建议有效期 3 天）：**四个分支的 6 天行为增量完全相同** `{checkin:+0, cultivate:+6, move:+0}`，健康 67→55、境界不变；`advice_given` 事件为空。原因：`HostBehavior.choose_action` 仅在信任 ≥20 时给 +12 分（<20 只给 +2），而宿主待选动作分差远大于 2；且建议只对已存在的候选动作加分，没有改变候选集合。另：100 年模拟中 3 名宿主的 `pending_advice` 仍停留在 `day=10779, expires_day=10782`（世界日 36,000 时），说明过期建议**从未被清理**；`world_simulation.gd` 中检索 `pending_advice` 无任何清理点。
- **证据**：`tests/audit_advice_09.json`（`baseline_actions`、`comparisons_vs_control` 全部 `advised_action_delta_extra=0`、`pending_advice_after` 未清）；`tests/audit_npc_life_09.json` `year100.hosts[*].pending_advice`。
- **文件/函数**：`scripts/world/intervention_manager.gd:165-190` `give_advice()`（写 `pending_advice`、`expires_day = day+3`）；`scripts/world/host_behavior.gd:178-186`（+12/+2 加分）；`scripts/world/world_simulation.gd`（无过期清理、无 `advice_given` 事件记录）。
- **复现**：`godot --headless --fixed-fps 60 --path . --script res://tests/audit_advice_09.gd`（使用独立 `user://audit09_advice_save.json`）。
- **玩家影响**：玩家在宿主界面点“建议”得到回复，但 6 天后宿主行为、健康、修为与不点建议完全一样；面板上过期建议还会一直显示，造成“系统在骗我/按钮没用”的强烈负面反馈。
- **建议修复**：
  1. 建议生效机制改为“3 天内将对应动作权重设为强制优先/大幅加权（例如 +60，或直接注入候选）”并对高信任/低信任分级；若宿主拒绝，明确生成一条事件/对话说明拒绝原因（当前无）。
  2. `world_simulation` 每日清理 `expires_day < world_time` 的 `pending_advice`，并在宿主面板显示“建议生效中/已过期”。
  3. 增加至少 4 组不同信任（<20 / ≥20 / 高好感 / 低好感）的对照单测，断言建议分支与对照组存在可量化差异。
- **预估工作量**：M（1–2 天，含回归测试）。

#### P1-04 存档体积膨胀、历史/记忆重复与全量回放内嵌

- **描述**：
  - 正常 349 tick 流程存档 **2,066,628 字节**；存档段构成（Python 拆分）：`worlds` 1,437,938（每世界 `event_history` 600 条 ≈180 KB，角色 20 人 ≈256 KB）；`invasion` 470,851（其中 `battle_records` 441,776 = 3 份完整回放 ≈147 KB/份）；`ascension` 126,486（`arena_reports` 43,748）；其余 <10 KB。
  - 再跑 15 次演武场模拟后存档 2,834,460 字节（**+730,541 字节 / 10 份报告** = 每份 ~73 KB 完整 simulation report）。
  - 压力 10×1000×10y 存档 **88,596,453 字节**，保存 5.7 秒。
  - 重复：`audit_save_09.json` 中 20/60 角色存在重复重要记忆（`陆听雨` 62 条中 35 唯一、`许星河` 68/42、`苏星河` 53/32、`柳寒烟` 62/41 等）；`personal_history` 在 4★/5★ 世界单角色 7,199–14,405 条（见 P1-02）。
  - `invasion.defense_results` 无上限（实测 3 条），`world.battle_history` 无上限（实测 0 条）；`arena_reports` 有 10 条上限但仍保存全量回放数据。
- **证据**：`tests/audit_save_09.json`（`source_save_copy_bytes`、`save_same_state`、`save_after_arena.delta_bytes`、`state.worlds[*]`、`duplicate_important_hosts`）；`tests/audit_npc_life_09.json` `history.count`；`tests/audit_perf09_stress.log` `save_bytes=88596453, save_ms=5733`。
- **文件/函数**：`scripts/save_manager.gd:1-1836`（全段 `to_dict`）；`scripts/world/ascension_manager.gd:1080-1094,1171,1202-1203`（`_arena_reports` 存完整 report，`pop_front` 上限 10）；`scripts/world/invasion_manager.gd:32,122`（`_battle_records` 字典与 `defense_results` 数组）；`scripts/world/memory_manager.gd:107-125`（重要记忆重复追加）；`scripts/world/world_simulation.gd`（`personal_history` 追加无上限）；`scripts/world/competition_manager.gd`（`competition_cooperate` 写历史）。
- **复现**：正常流程 30 步后看 `user://audit09_playthrough_save.json` 大小；或在存档上跑 `tests/audit_save_09.gd` 的 arena 循环。
- **玩家影响**：长局存档读写变慢（实测 88 MB/5.7 s；10×100×10y 17 MB/1.1 s 已接近可感知卡顿）；世界面板“重要记忆/事件”被重复文本淹没，等于没有记忆；后续 0.9 若加入更多回放/战报，体积增长线性叠加。
- **建议修复**：
  1. `MemoryManager` 重要记忆/个人历史按 `(type, text, participants)` 做时间窗合并（同日/同周计数），或在写入时跳过相同文本；验收：20/60 重复清零。
  2. 演武场报告只存摘要（结果、队伍、时长、关键事件 top-N），不存完整 actions/damage events；或把完整回放留在内存会话而非存档。
  3. 入侵 `battle_records` 只保留最近 1–2 份完整回放，其余压缩为摘要（保留 settlement_id 与结果）；`defense_results`/`battle_history` 设上限（如 50）。
  4. `event_history` 每世界 600 条上限已有，但 600 条 JSON 占 180 KB；可只存必要字段或按事件类型聚合。
  5. 验收标准：正常 349 tick 存档 <1 MB；10×100×10y <5 MB；10×1000×10y 估算 <30 MB 且保存 <2 s。
- **预估工作量**：M（2–3 天，含存档迁移/兼容旧 v7 的读档测试）。

#### P1-05 AI 服务未完成真实 LLM 联调，仅有 rule/mock；多轮与上下文预算缺失

- **描述**：本地 `ai_service/server_stdlib.py`（stdlib）与 Godot `AIServiceClient` 真实 HTTP 联调通过：mock/rule 两个 provider 各 4 次调用全部成功（health/dialogue/decision/narrative/memory_summarize），失败 0。**但环境中没有 Ollama 二进制（`OLLAMA_NOT_FOUND`）、没有本地 11434 API（`OLLAMA_API_NOT_RUNNING`）、没有 `OPENAI_API_KEY`/`AI_PROVIDER_API_KEY` 等环境变量**，因此 `ollama` 与 `openai_compatible` 两条真实 LLM 路径未做联调；未下载模型、未调用付费 API。默认 `ai_service.enabled=false`、`allow_in_observation=false`，正常 30 步流程 0 次 AI 请求。代码审查：对话无多轮历史（每次 `/dialogue` 单轮）；`max_context_tokens=1200` 已配置但客户端未使用，记忆上下文仅按条数（决策 8 / 对话 6 / 摘要 12 / 关系 12）裁剪；AI 返回仅影响显示文本、`ai_narrative`、记忆摘要与从合法候选中选 `action_id`，**不改核心数值**；观察世界默认 rule+fallback。
- **证据**：`tests/audit_ai09_mock.log`、`tests/audit_ai09_rule.log`（`RESULT=PASS`、`received=4 failed=0`）；`data/ai_service.json`；`ai_service/providers.py`；`scripts/world/ai_service_client.gd`；`scripts/world/decision_manager.gd`/`intervention_manager.gd` 的 AI 回调。
- **文件/函数**：`ai_service/server_stdlib.py`（启动/路由）；`ai_service/providers.py`（`RuleProvider`/`MockProvider`/`OllamaProvider`/`OpenAICompatibleProvider`）；`scripts/world/ai_service_client.gd`（HTTPRequest 池、并发 2、队列 32、预算 60、超时 4s、重试 1、`max_context_tokens` 未用）；`scripts/world/decision_manager.gd`（AI 决策校验）；`ui/panels/ai_settings_panel.gd`（开关/Provider/测试连接/降级提示/密钥说明）。
- **复现**：`python ai_service/server_stdlib.py --host 127.0.0.1 --port 8792 --provider mock`（或 `rule`）+ `godot --headless --fixed-fps 60 --path . --script res://tests/ai_integration_runner.gd`；真实 LLM 需自行提供 Ollama 或设置环境变量后复跑。
- **玩家影响**：玩家若开启 AI 且未配置本地模型/Key，只能得到规则/模板文本；开启真实 LLM 时没有多轮对话、上下文可能超长或截断不受控；FPS 影响未实测真实 LLM（因为未联调）。
- **建议修复**：
  1. 在可提供模型/Key 的环境补测 `ollama`（qwen2.5 等小模型）与 `openai_compatible`（若可用），记录首 token/总耗时、FPS、失败率、上下文长度；不要提交 Key。
  2. 实现 `max_context_tokens` 预算裁剪（按字符/估算 token 截断记忆与关系）；对话增加最近 N 轮历史（带上限）。
  3. 把所有 AI 回调集中到 `DecisionManager`/`InterventionManager` 白名单校验（已有），并加单测覆盖“AI 返回非法 action / 改数值字段 → 被拒绝/回落”。
  4. 在 README/设置面板明确“当前仅完成 rule/mock 联调，真实 LLM 未验证”。
- **预估工作量**：M（代码 1–2 天；真实 LLM 联调依赖外部环境，另计）。

#### P1-06 世界微体验/表现层缺失：无移动、无内景、无生活演出、无角色/建筑动画与音频

- **描述**：
  - **主世界**：`main_world.tscn` 只有 `World` 绘制节点、`GridOverlay`、`Buildings`、`TopOverlay`、`AscendedOverlay`、`PreviewLayer`、`Camera2D`、`BuildModeController`。`world_map.gd` 的 `_draw` 绘制浮岛、云、浮石，并有缓慢环境动画（云气漂移、浮石/能量微粒，`world_map.gd:28-31,140-152`）；建筑是像素贴图（`assets/buildings` 9 张，贴图本身静态），无道路/装饰/居民/行人；`ascended_overlay.gd` 仅 `_draw` 静态标记（位置由 `_get_display_position` 固定偏移）并可点击，**无寻路/行走/动画**。全工程无 `AnimationPlayer`/`Tween`/粒子节点/音频调用（`audio_files=0`、`ttf_files=0`）；仅两处自绘动画：主世界环境微动效与飞升仪式金色光柱/上升粒子（`scripts/ui/ascension_ritual.gd:77-96`）。
  - **世界观察**：`RegionMapControl`（`ui/region_map.gd`）用矩形 + 连线绘制 5 个区域节点，显示区域名/类型/宿主数量/宿主光点/污染徽标，可点击；宿主 `location_id` 变化只体现为光点换位置（数据层瞬移），**没有地图内移动轨迹、进入宗门/修炼/对话/秘境的画面**，这些全部以文本事件行呈现（`world_view_panel.gd` 的宿主卡 + 任务行 + 事件行）。
  - **“看见宿主的一生”**：可看到宿主头像（组合头像 32 基座×32 发型×16 配饰×3 边框，实际用固定随机种子组合）、所在区域文字、当前动作文字、事件列表、目标/关系/记忆面板；**无法直接观看**其进入宗门、打坐、与 NPC 对话、进入秘境的过程；没有内景、没有镜头跟随、没有 NPC 可追踪视图（关系图面板是节点连线图，不是场景）。
  - **后端值变化 vs 玩家可见**：后端确实记录了 location、action、关系、目标、记忆、战斗、污染；玩家可见的是文字/数值面板与区域光点；直接可“看”的只有主世界建筑与战斗观战（2D 小舞台）。
- **证据**：`scenes/world/main_world.tscn`；`scripts/world/world_map.gd:28-31,140-152`（云/浮石缓动 `_process/_draw`）；`scripts/ui/ascension_ritual.gd:77-96`（飞升光柱/粒子自绘动画）；`scripts/world/ascended_overlay.gd`；`ui/region_map.gd`；`ui/panels/world_view_panel.gd`；`screenshots_0.9/720p_mvp09_01_main_world_new_buildings.png`、`07_main_world_ascended_overlay.png`；`audit_static_09.json` 资源统计（`audio_files=0`、`ttf_files=0`）；全仓检索：无 `AnimationPlayer`/`Tween`/`AudioStream`/`GPUParticles`/`CPUParticles` 命中（生产脚本；`replay`/`play()` 为方法名非动画）。
- **文件/函数**：`scripts/world/world_map.gd::_draw*/_process`；`scripts/world/ascended_overlay.gd::_draw/_get_display_position`；`ui/region_map.gd::_draw/_hit_test`；`ui/panels/world_view_panel.gd::_build_host_card_children/_build_event_row`。
- **复现**：运行游戏，观察主世界与进入任一世界后的观察面板；对照 `screenshots_0.9` 系列。
- **玩家影响**：玩家是“看表格”而不是“看世界”；0.8 新增的飞升者、演武场、结界在主世界仅是静态图标/面板入口；玩家难以对宿主产生情感连接，导致 P1-02 的重复文本问题被放大。
- **建议修复（分阶段，不要求 0.9 全部实现）**：
  1. **低成本（0.9 内可做，1–2 周）**：宿主在区域地图上以平滑移动光点 + 移动轨迹动画（基于 `location_id` 变化的 0.6s 补间）；主世界建筑加 2–4 帧待机动画/升烟粒子与选中高亮；补环境音/点击音（需新增 3–5 个 CC0/自制音频文件）；世界观察的事件行加图标与时间轴。
  2. **中成本（1–2 个月）**：区域节点图升级为“手绘/像素微缩地图”：每个区域有背景图/地标、宿主小人与 NPC 点、点击建筑/人物弹出小场景；数据层用 `location_id + action` 驱动小人位置与动作状态。工作量估算：**3–6 人周**（不含美术外包）+ 新增约 20–40 张区域/人物小图与 1 套行走序列帧。
  3. **高成本（长期）**：区域微地图内可进入内景（宗门大殿/修炼洞府/秘境）与实时观看宿主行为（像素演出/短动画），相当于新增一套场景表现层；估算 **2–3 人月** 以上，不建议 0.9 启动。
  - 上述成本为估算（基于现有 `world_panels.gd`/`region_map.gd` 结构与美术资产缺口），非承诺工期。
- **预估工作量**：XL（低成本阶段 S–M；完整视觉微地图 L–XL）。

#### P1-07 终局战斗观感：Boss/敌人被右侧信息面板遮挡、结界通用头像、结算文本损坏

- **描述**：
  - 1280×720 与 1920×1080 实机截图均显示：战斗场景右侧“战斗信息/神域结界”面板覆盖战场右缘；`void_scout` 战斗中最右侧敌人被遮住一部分；`demon_overlord` 战斗中 Boss 位于最右，身体大部分被面板遮挡（0.8 已知 overlord 遮挡问题仍在）。
  - 结界参与者使用通用人物头像（`神域结界 · barrier`，攻击/防御 0），未区分“结界”与“角色”的视觉。
  - 结算面板：`battle_panel.gd:507` 生成 `[color=#9fd8ff]神域防守结算：…[/color]` 并拼进 `_result_label`，但该 Label 未开启 `bbcode_enabled`，实机显示原始标签；结算底部“关闭”按钮压住最后几行文字，内容被裁切。
  - 战斗日志/顶栏显示原始 ID：`inv_void_scout_001`、`inv_demon_overlord_003`、技能 id `wandu_shixin`/`shigu_mist`、`barrier`/`team0` 等。
- **证据**：`screenshots_0.9/720p_mvp09_14_void_scout_defense_battle.png`、`17_overlord_battle_fallen.png`、`18_overlord_defense_result.png` 及对应 1080p；`screenshots/720p_mvp07_*` 对照；`scripts/ui/battle_panel.gd:280,295,335,342,507,749-846`。
- **文件/函数**：`scripts/ui/battle_panel.gd::_build_ui()`（`:119-231` 布局，右侧面板位置/宽度）；`_finish_invasion_settlement()`（`:749-846`）；`:507`（BBCode 拼接）；`scripts/combat/battle_view.gd`/`battle_camera.gd`（镜头边界/角色站位）；`data/invasion.json`（Boss 站位/体型）。
- **复现**：正常流程进入入侵战役 → 观战（或运行 `tests/audit_battle_video_09.gd` 录制）。
- **玩家影响**：终局 Boss 战与防守战是 0.8 最主要的“可看”内容，Boss 被面板遮住 + 结算乱码/裁切直接破坏高潮体验；玩家看不懂谁在打谁、结界为何是个人。
- **建议修复**：
  1. 战斗舞台改为“左/中战场 + 右侧可折叠信息栏”，或把右侧面板改为半透明/底部抽屉；Boss 战自动把镜头/站位左移，确保敌方单位完整可见（可用现有 `BattleCamera` 调整 `arena` 可视矩形）。
  2. 结界改为绘制专属屏障/法阵图标（已有像素素材可复用 `assets/buildings` 的结界图），不放入人物头像槽。
  3. 结算 Label 开启 `bbcode_enabled=true`（或移除 `[color]` 用 `push_color`），并给结算 ScrollContainer 底部留出按钮高度；`_result_label` 使用 Clamp 宽度 + 自动换行。
  4. 把 `inv_*`、技能 id、`barrier` 等替换为中文名；日志保留内部 id 仅用于调试。
- **预估工作量**：M（2–3 天，含两分辨率截图回归）。

---

### P2（8 项）

#### P2-01 界面原始 ID、英文枚举、JSON 与浮点泄漏（多处）

- **描述**：多个面板直接显示内部值：
  - 飞升者名录 `asc_w_shot08_char_0011`、`战斗流派: sword`；
  - 飞升者档案 `流派: sword`、护命配置原样 JSON `{ "type": "combat_life_guard", ... }`、技能 id `qingfeng_qi, liuguang_3, taying_step, wanjian_chaos`、`char_0011`；
  - 神庭宝库：万毒珠效果原样 `{"poison_duration_multiplier": 1.25, ...}`；
  - 神域结界：`[虚空斥候] void_scout`、主线 id `repel_void_scout`、`complete_second_defense`；
  - 战斗界面：`伤情 healthy`、`神域结界 · barrier`、`inv_*`、技能 id、`team0`；
  - 0.7 角色档案：`warmth_shift: -11.5361957550049`、`aggression_shift: 13.8434349060059`。
- **证据**：`screenshots_0.9/720p_mvp09_04/05/06/08/11/14/17/18*.png`；`screenshots/720p_mvp07_09_character_corruption_profile.png`；`ui/world_panels.gd` 对应 `_build_*`；`battle_panel.gd`。
- **文件/函数**：`ui/world_panels.gd::_build_ascended_list_content/_build_ascended_profile_content/_build_celestial_treasury_content/_build_divine_barrier_content/_build_ascension_platform_content`；`scripts/ui/battle_panel.gd::_build_ui/_refresh_*`；`ui/panels/character_profile_panel.gd`；`data/systems.json`/`equipment.json`（效果字段名即英文）。
- **复现**：打开对应面板即可。
- **玩家影响**：破坏沉浸感，玩家看不懂“sword/healthy/poison_duration_multiplier”；看起来像开发者调试界面。
- **建议修复**：建立显示名映射表（流派/技能/道具/状态/战役/条目 id → 中文），所有面板统一走 `DisplayNames`；效果用“中毒持续时间 +25% / 中毒伤害 +15%”之类文案模板；浮点数统一 `%.2f` 或转为修正值；保留内部 id 仅用于 tooltip/调试模式。工作量 S–M（约 2 天）。
- **预估工作量**：M（1–2 天，跨面板统一替换 + 截图回归）。

#### P2-02 720p 信息密度、关键内容折叠与主线目标裁剪

- **描述**：1280×720 下多处小字 11–13px、密集卡片：飞升者档案底部“原世界人生·记忆·关系·目标”需滚动才可见；神庭宝库一屏塞满 8 件道具与效果 JSON；主线 HUD 左侧目标文本过长时被左栏/边界裁切（`720p_mvp08_01/09_*.png`：`主线目标：升级信仰熔炉至 2 级——在左侧「建造/建筑」…` 后半截不可见）；战斗面板文字小且右侧遮挡（见 P1-07）。
- **证据**：`screenshots_0.9/720p_mvp09_01/06/08/09/10/11/18*.png`；`ui/main_ui.gd` HUD 布局；`ui/world_panels.gd::_apply_panel_size`。
- **文件/函数**：`ui/main_ui.gd::_refresh_goal/_compute_goal`、`scenes/main.tscn` 的 `TopBar`/`LeftPanel` 布局；`ui/world_panels.gd::_apply_panel_size`；`ui/pixel_theme.gd` 字号定义。
- **复现**：1280×720 窗口运行。
- **玩家影响**：新手在 720p 下找不到主线下一步、看不到档案下半部分；文本阅读疲劳。
- **建议修复**：主线目标拆成“标题 + 一行短描述 + 下一步按钮”；关键面板正文最小字号 13–14px，长内容用分页/Tab（“概览/人生/关系/记忆”）而非整页滚动；1080p 可保留紧凑布局。工作量 S–M。
- **预估工作量**：S–M（1–2 天）。

#### P2-03 战斗数值/流派/装备/阵型偏斜与难度断崖

- **描述**（详见 [`combat-economy.md`](combat-economy.md)）：
  - 等级矩阵（无装备/无护命/默认均衡+三人阵）：对黑潮 1A 0%、2A 0%、3A 92%、3S 100%、3SS 100%、3SSR 100%、3UR 100%；对天魔统领 1A 0%、2A 0%、3A 48%、3S 98%、3SS 100%、3SSR 100%、3UR 100%。**2A→3A→3S 断崖**；1A/2A 完全无法通过黑潮/统领。
  - 流派（3A）：法师/毒系对黑潮 100% 且平均 14–15s；剑修 92%/19.4s、体修 87.5%/22.9s；对统领：法师 100%、毒 92.5%、剑 47.5%、体修 7.5%。混合队 `mixed_sword_body_mage` 仅 65%，`mixed_body_mage_poison` 100%。1v1：毒克剑 100%、克法 62%；剑对法 2%、对体 17%；体对剑 50%、对法 62%。
  - 阵型（3A 剑修）：强攻 96.7%/73.3%（黑潮/统领），均衡 93.3%/56.7%，防守 91.7%/51.7%，自定义 91.7%/51.7% → **强攻严格优于防守**，防守阵未体现“结界保护”定位（防守阵的 barrier 减伤 10% 收益不抵失去的输出/防御）。
  - 装备（单件前卫）：对黑潮（2A 基线 0%）镇岳鼎 38%、破魔弓 27%、九霄雷印 10%、斩星剑 10%；长明灯/万毒珠/星河阵盘/回生莲 0–2%。对统领（3A 基线 47.5%）镇岳鼎 87%、破魔弓 83%、九霄雷印 67%、斩星剑 63%、回生莲 53%、其余 47%。普通装备无任何数值字段（等价无装备）。
  - 护命（3A）：对统领 48%→68%，对黑潮 92%→98%；1A 对黑潮仍 0%。
  - 结论：当前存在**主导流派（法师/毒）**、**明显弱势流派（体修/剑修 duel）**、**装备价值两极**、**阵型单一最优**、**2A→3A 战力悬崖**；但 3 人编队可通关且正常流程一次过，未阻断主线。
- **证据**：`tests/audit_balance_09.json`；`screenshots_0.9/videos/*.avi`；`data/combat.json`、`equipment.json`、`ascension.json`。
- **文件/函数**：`scripts/combat/combat_simulation.gd`、`damage_resolver.gd`、`combat_ai.gd`；`scripts/equipment/equipment_manager.gd::get_barrier_bundle`；`scripts/world/ascension_manager.gd`（阵型/合阵/属性）；`data/*.json`。
- **复现**：`godot --headless --fixed-fps 60 --path . --script res://tests/audit_balance_09.gd`（85 秒）。
- **玩家影响**：玩家若练了体修/剑修会明显吃力；2A 阵容打不过黑潮会产生“必须刷 3 个 A 阶”的硬门槛；装备选择被镇岳鼎/破魔弓支配；防守阵名义定位与实际强度不符；1v1 宿主竞争几乎被毒系支配，竞猜无悬念。
- **建议（仅建议，不改数值）**：提高体修/剑修在持续战/单体 Boss 的倍率或生存；把 2A 对黑潮的胜率从 0% 提到 10–25%（或明确提示需 3 人）；拉平装备（提升长明灯/万毒珠/星河阵盘在对应场景的效果，或把阵盘/灯的结界收益纳入统一口径测试）；给防守阵更高结界减伤或反击；调整 AI 站位/技能循环减少同质化。需在设计确认后单独开平衡轮。工作量 M。
- **预估工作量**：M（1–3 天数值/技能调整 + 复跑矩阵）。

#### P2-04 经济节奏偏短/后期通胀、探索内容重复、若干系统正常流程未触达

- **描述**：正常流程 349 tick（4× 174.5s、1× 698s，不含阅读/思考）完成 23/23 主线；信仰总获得 1002：建筑产出约 688（68.7%，1★ 熔炉 Lv.2 = 2/tick + 初始 10），宿主任务/回流/防守奖励约 314（31.3%）。后期单 tick 爆发：黑潮 +72（含 2 产出 + 70 奖励）、天魔统领 +122（+120 奖励）。主线需求节奏：10 tick→熔炉，25 tick→观测台，40 tick→投射门，55 tick→研究院，65 tick→首次投放/回流，94 tick→飞升台，135 tick→首次飞升，159 tick→演武场，199 tick→结界，200 tick→虚空斥候，266 tick→第二飞升者，347 tick→第三飞升者，348 tick→黑潮，349 tick→天魔统领。**从首次飞升到主线结束只用了 214 tick（4× 107 秒）**。6 次升门/探索/升级的选择基本是“攒钱→点下一项”。探索固定 1 候选（无神器时），费用 10（星门共鸣 8），模板 3 个循环使用，无免费刷新漏洞（每次探索都扣费，放弃候选 `abandon_candidate_round` 也扣费），但重复发现同模板世界缺少新鲜感。神器 2 件、污染净化、竞争世界、5★ 世界在 349 tick 正常流程中均未出现（RNG/成本/需升级观测台）；不是缺失，而是**正常单周目不会遇到**。无循环依赖、无永久 RNG 死锁。
- **证据**：`tests/audit_playthrough_09.json`（`steps[*]`、`final`、`total_ticks`、`real_seconds_1x/4x`、`ui_ops=68`）；`data/world_stars.json`、`game_config.json`；`scripts/world/world_manager.gd`；`scripts/building_manager.gd`；`scripts/main_line_manager.gd`。
- **文件/函数**：`scripts/world/world_manager.gd`（`explore_world`、候选生成、模板循环）；`scripts/building_manager.gd`（成本/等级/产量）；`scripts/main_line_manager.gd`（23 STEP）；`scripts/world/invasion_manager.gd`（战役奖励）；`scripts/world/artifact_manager.gd`。
- **复现**：`godot --headless --fixed-fps 60 --path . --script res://tests/audit_playthrough_09.gd`（真实 tick，约 3 秒 CPU/若干墙钟秒）。
- **玩家影响**：首周目约 30 分钟–1 小时即可“通关”，之后缺少明确目标；后期信仰溢出（486 结余且每 tick 2+ 奖励）让建筑升级/探索成本不再构成选择；首次游玩看不到污染/竞争/神器/5★，内容利用率低。
- **建议修复**：调整主线/奖励节奏（例如防守奖励改为分阶段/降低一次性信仰、增加后期信仰消耗口：神器/结界维修/升星/征召）；提高探索候选多样性（模板轮换 + 事件变体，或展示已探索世界）；在主线中段引导 4★/5★、污染、竞争、神器（例如首次进入世界概率保底或观测台任务链）；给出“继续游玩目标”提示（收集/净化/竞技）。工作量 M–L，需策划确认。
- **预估工作量**：M–L（2–5 天，取决于是否改动主线与数值）。

#### P2-05 大规模性能压力：10×1000×10y 估算 26.8 分钟、峰值 2.64 GB

- **描述**（详见 [`performance-save.md`](performance-save.md)）：
  - 1×20×100y：sim 62.5 s，avg 1.71 ms/tick，P95 2.26 ms，max 12.06 ms，静态 188 MB / 峰值 243.5 MB，存档 2.74 MB/156 ms。
  - 5×100×10y：40 s 上限内模拟 9,935/18,250 天（54%），avg 20.14 ms，P95 27.93 ms，max 43.04 ms，估算全量 73.5 s；峰值 444.9 MB；存档 10.42 MB/692 ms。
  - 10×100×10y：40 s 内 10,400/36,500 天（28.5%），avg 38.48 ms，P95 54.10 ms，max 85.63 ms，估算全量 140.4 s；峰值 638.6 MB；存档 17.30 MB/1,114 ms。
  - 10×1000×10y：40 s 内仅 920/36,500 天（2.5%），avg **439.9 ms**，P95 534.7 ms，max 876.2 ms，估算全量 **1,605,682 ms（26.8 分钟）**；静态 585 MB / 峰值 **2,639 MB**；存档 88.6 MB/5,733 ms。
  - 说明：`perf_runner.gd` 为加速直接把 `advance_world_days` 放到单线程；实际游戏里世界按每个主 tick 推进，10 世界×1000 人时一个主 tick 内要跑完所有世界，会阻塞 UI 主线程 ~440 ms（若每 tick 1 天）→ 卡顿。
- **证据**：`tests/audit_perf09_one.log`、`_five.log`、`_ten.log`、`_stress.log`。
- **文件/函数**：`scripts/world/world_simulation.gd::advance_world_days`、`on_main_tick`；`scripts/world/competition_manager.gd`、`corruption_manager.gd`；`tests/perf_runner.gd`。
- **复现**：`godot --headless --fixed-fps 60 --path . --script res://tests/perf_runner.gd`（通过环境/参数选择场景，日志见上）。
- **玩家影响**：正常 1–3 世界体验流畅（avg <2 ms）；但后期多世界（5–10 个）在 4× 速下会出现主线程卡顿，10×100 世界已 avg 38 ms（约 26 FPS 的 tick 耗时）；1000 人/世界基本不可玩，且存档 88.6 MB/5.7 s。
- **建议修复**：① 世界数量/每世界人口设软上限或按需模拟（离屏世界按天/按大 tick 聚合）；② `advance_world_days` 内将竞争/污染/关系/记忆等非关键系统降频（每 N 天一次）；③ 存档写入异步化（后台线程）或二进制/分片；④ 世界事件和记忆增量写入而非全量序列化。工作量 M–L。
- **预估工作量**：M–L（3–7 天，视优化深度）。

#### P2-06 无音频资源、无字体文件、通用动画/动效几乎缺失

- **描述**：`audit_static_09.json`：`audio_files=0`、`ttf_files=0`；全仓生产脚本无 `AudioStream`/`AnimationPlayer`/`Tween`/粒子节点调用；`project.godot` 未配置音频总线；UI 依赖引擎默认字体（中文依赖系统字体回退，`ttf=0` 意味着导出到无中文字体的机器可能显示方块——未在干净机器验证，标注为风险）。自绘动效仅 2 处：主世界云气/浮石缓动与飞升仪式光柱粒子（非 Tween/AnimationPlayer，纯 `_draw`+`_time`）；建筑、角色、面板切换无动画；截图 36 张均为静帧，动效缺失由代码检索佐证。
- **证据**：`audit_static_09.json::counts/asset_counts_by_dir`；`project.godot`；截图 36 张均无动态元素（静帧只能证明静态，动画缺失由代码检索佐证）。
- **文件/函数**：`scenes/main.tscn`、`scenes/world/main_world.tscn`；`ui/pixel_theme.gd`（主题字体设置）。
- **复现**：静态统计 + 运行观察。
- **玩家影响**：游戏完全无声；点击/建造/战斗/飞升无听觉反馈，沉浸感弱；导出分发依赖目标机器中文字体（风险）。
- **建议修复**：随包附带 1 个开源中文字体（如 OFL 许可的像素/黑体，需确认授权，禁止使用未授权 IP 素材）；补 6–10 个基础音效（点击/建造/升级/攻击/胜利/失败/飞升）与 1–2 首循环 BGM；主世界建筑加待机动画。工作量 M。
- **预估工作量**：M（美术/音频素材另计）。

#### P2-07 玩家竞争/污染等“观察世界特殊状态”在正常首周目几乎不可见

- **描述**：世界生成时竞争概率（`competition.json` chance 0.3 normal / 0.7?）与污染 `world_stage` 仅按星级/模板概率抽取；`audit_playthrough_09.json` 3 个世界全是 `normal` 1★，0 次竞争/污染；normal 世界里的 `_build_competition_section` 也不出现。`audit_npc_life_09` 中仅强制 5★ 污染世界出现净化（`萧疏影` 40 条 corruption_history、`purified`），其余世界 `world_state=normal`。0.7 回归用例覆盖了污染/竞争逻辑，但玩家正常首周目大概率看不到 0.7 的核心内容。另有 `world_view_panel.gd::_open_demo_battle` 疑似“演示战斗”入口（需确认是否对玩家可见）。
- **证据**：`data/competition.json`、`data/corruption.json`、`scripts/world/world_instance.gd` 初始化随机；`audit_playthrough_09.json::final`；`audit_npc_life_09.json::world_specs/year100.worlds`。
- **文件/函数**：`scripts/world/world_manager.gd`（世界生成 flag 抽取）；`scripts/world/world_instance.gd`；`scripts/world/corruption_manager.gd`；`scripts/world/competition_manager.gd`。
- **复现**：多次新游戏 30 步流程 / 查看 `audit_playthrough_09.json`。
- **玩家影响**：0.7 主打内容在首周目被 RNG 隐藏；宣传/交付报告 vs 玩家实际见闻落差大。
- **建议**：主线推进到一定阶段后保底触发一次污染/竞争事件（或让观测台可“探查异常世界”）；将 `_open_demo_battle` 若为测试/演示入口则从玩家 UI 移除或明确标注。工作量 S–M。
- **预估工作量**：S–M（1 天代码 + 测试）。

#### P2-08 存档结构/读档迁移与资源引用核查（通过，但有边界）

- **描述**：虽然未发现损坏，`audit_save_09.json` 显示：`archived_worlds=0`、`dead_characters_retained_in_worlds=0`、`ascended_origin_missing_world=[]`、`formation_invalid_refs=[]`、`equipment_invalid_owner_refs=[]`、`duplicate_event_worlds=[]`、`world_battle_history_total=0`、`active_battle_present=false`。存档安全扫描全 false。但：`defense_results` 无上限、`world.battle_history` 无上限、`active_battle` 若读档时正处于入侵战斗中会怎样（`invasion_battle_records_present=3`，无进行中战斗恢复测试）——**读档时“正在进行的入侵战斗/观战”恢复未在本次审查验证**（不确定项，建议补测）。
- **证据**：`tests/audit_save_09.json::state`；`tests/audit_save_09.gd`。
- **文件/函数**：`scripts/save_manager.gd`；`scripts/world/invasion_manager.gd`。
- **复现**：`godot --headless --fixed-fps 60 --path . --script res://tests/audit_save_09.gd`。
- **玩家影响**：当前无；若玩家在战斗中途退出/读档，可能丢失该场防守状态或得到空白战斗（未验证）。
- **建议修复**：补“战斗中存档/读档”测试与恢复逻辑（重开当前波次或按 `defense_results` 已结算处理）；给 `defense_results`/`battle_history` 加上限。
- **预估工作量**：S（0.5–1 天）。

---

### P3（4 项）

#### P3-01 预留内容与配置/标记不一致

- 6★ 世界（extension_only）、`future_artifacts` 6 个、`near_death_protection` 预留词条、`systems.json.reserved_system_types` 过时标记、`systems.json` UTF-8 BOM、`ascension_mapping` 与 `ascension.json.ranks` 双处维护。
- **影响**：开发者误判“未实现”；BOM 造成工具解析失败。**建议**：清理/标注 reserved 列表、统一映射源、JSON 去 BOM 并在加载处做 strip。工作量 S。

#### P3-02 角色/世界重名与文本细节

- 同一游戏内不同世界可出现同名角色（`温子墨`/`白逸尘`/`许星河`/`柳青云` 等重复）；跨世界关系/事件文本引用重名易混淆。UI 文案小错（`伤情 healthy` 等见 P2-01）。
- **影响**：轻微困惑。**建议**：出生名池按世界加姓/字区分，或显示“世界·姓名”。工作量 S。

#### P3-03 美术占位与截图目录卫生

- 16 个透明 1×1 PNG（`acc_*/wig` back 层）哈希相同——占位正常，但建议清理或注释来源；审查时 `screenshots/` 旧目录 244 个文件与 `screenshots_0.9/` 并存。
- **后续处理（2026-12-25 仓库整理）**：两个截图目录已从 HEAD 删除（371 个跟踪文件），历史文件保留在提交 `672452f`；截图改为 `artifacts/screenshots/` 本地产物，导出预设排除 `artifacts`、`docs`、`tests`、`tools`。
- **影响**：包体略大、目录混乱。**建议**：不要再把截图提交到版本库；需要对照时从 `672452f` 取历史文件或重新运行截图脚本。工作量 S。

#### P3-04 文档与交付流程

- 交接文档仍写 0.8；无“完整策划书”；`SOURCE_MANIFEST.sha256` 原先未含 0.9 产物（本次已重算）；0.9 审查脚本位于 `tests/audit_*_09.*`，未加入任何自动测试入口（有意不改玩法/测试框架）。
- **后续处理（2026-12-25 仓库整理）**：文档已迁入 `docs/` 并新增索引；`SOURCE_MANIFEST.sha256` 改由 `tools/update_source_manifest.ps1` 按 Git 跟踪文件重算。
- **建议**：把 `audit_*_09` 作为可重复审查工具列入文档/脚本说明；后续版本继续在审查后重算 manifest。工作量 S。

---

## 6. 不确定性与限制声明

1. **真实 LLM 未验证**：无 Ollama/本地 API/API Key，`ollama` 与 `openai_compatible` 的真实延迟、FPS 影响、失败率、上下文长度均未测；报告中所有“AI 通过”仅指 rule/mock 本地服务联调，不代表 LLM 质量。
2. **战斗平衡测试口径**：矩阵用真实 `CombatSimulation` 但以固定队伍/装备/默认阵型直接构造，未覆盖所有技能循环与位置；星河阵盘/长明灯的结界被动在“单件前卫”口径下被低估（真实 `get_barrier_bundle` 仅在装入结界时生效），装备结论需以实际装备管线复测；普通装备无属性字段已核实；护命测试为 3A/1A 固定样本。
3. **NPC 模拟为夹具投放**：`audit_npc_life_09.gd` 中信仰/建筑/系统研发/投放用测试夹具（非正常玩家经济限制），人物属性、行动、事件、关系、目标、死亡、污染全部真实模拟；第 4 世界为强制污染 5★；“正常玩家 100 年”需要玩家实际挂机 100 年不现实，因此结论适用于“系统长期运行真实性”，不代表正常玩家一定见到全部状态。
4. **NPC JSON 中 `advice_control` 字段作废**：该字段按 `character_id` 跨世界聚合存在碰撞，数字不可用；玩家建议结论以 `tests/audit_advice_09.json` 的同快照对照实验为准。
5. **压力场景 40 秒上限**：5×/10×/10×1000 场景未跑完全量，全量耗时由吞吐量线性估算（报告标注“估算”），实际可能受内存增长/GC 影响偏差 ±20–30%。
6. **性能数据为单机单次**：Windows 11 本机、Godot 4.8 debug/console 模式、无渲染（headless）或软件渲染；真实显卡帧率未做专门 benchmark（截图运行 Movie Maker 时约 100–114% 实时）；UI 在 10 世界下的帧率未测。
7. **未重跑 0.8 之前的迁移全矩阵**：本次只重跑了四套回归（939/154/105/147 全过），v1–v6 迁移逐版本回归在 0.8 测试中已覆盖；0.9 未修改存档结构。
8. **未验证项**：战斗进行中存档/读档恢复、导出到无中文字体机器、多显示器/高 DPI 缩放、真实 LLM 长时间运行内存/FPS、超过 10 世界后的表现。
9. **未发现“完整游戏策划书”**：所有“设计意图”判断均基于现有报告/代码/配置反推，可能与原设计不一致，报告中标注为“建议/推测”。

---

## 7. 审查产物与清单

- 本报告 + 9 份专项报告（见同目录）。
- `screenshots_0.9/`（已删除，历史见 `672452f`）：36 张 0.9 实机截图（720p/1080p 各 18 场景）+ `videos/` 3 段真实战斗 AVI + `README.md`（现文档为 [`screenshot-notes.md`](screenshot-notes.md)）。
- `tests/audit_*_09.*`、`tools/audit_static_09.py`：可复现审查脚本与原始数据。
- `SOURCE_MANIFEST.sha256`：审查结束时已重算；2026-12-25 仓库整理后由 `tools/update_source_manifest.ps1` 重算，不含截图/视频。
- 既有备份：0.6（Temp）、0.7、0.8（Desktop）均未改动；未覆盖玩家存档（`user://savegame.json` 未触碰）。
