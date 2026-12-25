# 《诸天系统供应商》项目协作指南

适用于整个仓库。默认用中文沟通，保留现有中文术语和玩家文案风格。

## 仓库结构与文档入口

- 根目录只保留工程入口与协作文件：`README.md`、`AGENTS.md`、`CHANGELOG.md`、`VERSION`、`project.godot`、`export_presets.cfg`、`SOURCE_MANIFEST.sha256`。不要再向根目录新增报告或策划文档。
- 文档统一放在 `docs/`：`docs/design/`（内容清单）、`docs/planning/`（路线图）、`docs/development/`（交接与 CI 指南）、`docs/reports/0.9/`（当前审查）、`docs/reports/archive/`（历史交付）。总入口是 [docs/README.md](docs/README.md)。
- `docs/` 有 `.gdignore`，Godot 不扫描本目录；不要在这里放运行资源。
- 截图是验收产物，不进入版本库。截图脚本输出到 `artifacts/screenshots/`，该目录被 Git 忽略，并由 `artifacts/.gdignore` 阻止导入。历史截图见提交 `672452f`。
- 新增审查报告按版本建目录（`docs/reports/<版本>/`），文件名使用英文小写短横线；历史交付放 `docs/reports/archive/`。

## 开始前

- 先看 `git status --short`，保留已有改动。按任务阅读相关实现、配置和测试，避免顺手重排大文件或调整经济数值。
- 项目使用 Godot 4.8 stable 标准版、GDScript、Forward Plus。用编辑器导入 `project.godot`，按 F5 进入标题页 `res://scenes/title.tscn`，选择继续或新游戏后载入 `res://scenes/main.tscn`。正常游玩无需启动 Python 服务。
- `docs/development/handoff-0.8.md` 记录的是 0.8 交接流程。查 0.9 的已知问题、复现方法和建议验收指标，先看 `docs/reports/0.9/overview.md` 和 `docs/planning/roadmap-0.9.md`。以当前代码、配置和复测结果判断现状，按本次任务确定范围。

## 找到改动入口

| 领域 | 入口与约定 |
| --- | --- |
| 启动、主场景与时间 | `scenes/title.tscn` 负责继续/新游戏入口，`scenes/main.tscn` 装配各管理器。许多脚本通过相对路径找兄弟节点，改名或移动时检查调用方、场景连接和测试。`TickManager.tick` 已连接到 `GameState`、`SystemManager`、`WorldSimulation`，避免再次连接或在 UI 中重复推进。 |
| 世界与人物 | 从 `scripts/world/world_simulation.gd` 的 `on_main_tick` → `advance_world_days` → `_simulate_day` 追踪。宿主和普通 NPC 分别由 `HostBehavior` 和 `CharacterBehavior` 选择行动。已连接世界在观察时继续推进，候选世界冻结。 |
| 战斗与装备 | `scripts/combat/` 中的 `CombatSimulation` 负责固定步长模拟，`CombatManager` 管理战斗与结算。观看、加速、跳过和后台模拟应得到一致结果，回放不得重复发奖。`scripts/equipment/` 管理超品道具，保持每件道具只有一个归属。 |
| 界面与美术 | 主界面和世界面板在 `ui/main_ui.gd`、`ui/world_panels.gd`、`ui/panels/`。战斗、立绘和接引仪式在 `scripts/ui/`。沿用 `ui/pixel_theme.gd`、最近邻采样及 `data/buildings.json` 的 `visual_ref` 映射。 |

## 修改时要保持的行为

- **代码与配置**：沿用相邻 GDScript 的 Tab 缩进、类型标注和命名。先查 `data/` 下的 JSON 与读取它的脚本。改配置 ID 时查清跨表引用、存档和测试，显示名称与内部 ID 分开。界面通过管理器执行操作，玩家可见情报遵循 `IntelManager` 的可见性规则。
- **模拟可复现**：世界日内使用传入的随机数生成器，保留 `world.make_rng()` 和 `world.set_rng_state_from(rng)` 的读取与回写流程。避免用系统时间、全局随机数或绘制帧率决定模拟结果。
- **存档兼容**：`scripts/save_manager.gd` 当前写入 v8，支持 v1–v7 迁移。新增持久化字段时一起检查实例序列化、`_collect_state`、版本解析与校验、`_apply_state` 和旧档默认值。保留临时文件校验、备份恢复和迁移前备份。验证读写往返、旧档迁移及坏档拒绝，校验失败不能污染运行状态。
- **测试隔离**：仿照 `tests/test_runner.gd`，在任何存读档操作前将 `SaveManager.save_path` 指向独立的 `user://` 测试文件。只清理该测试的文件和备份，勿触碰玩家的 `user://savegame.json`。
- **可选 AI**：`data/ai_service.json` 默认关闭并使用 `rule`。保留离线玩法和失败回退。Python 服务仅提供建议或文本，Godot 负责校验状态版本、合法行动和重复执行。密钥只交给服务端环境变量，禁止写入仓库、日志和存档。调用付费服务或下载模型需明确授权。

## 测试驱动开发（TDD）

- 新功能、规则变化和缺陷修复一次只处理一个行为。先通过公共接口写一个测试，单独运行，确认它因预期行为缺失而失败（红）。解析错误、夹具失败和未匹配用例都不能作为红灯证据。
- 做足以通过该测试的最小改动（绿），再在测试保护下重构。每步复跑相关用例。禁止删除测试或放宽断言来掩盖回归。交付时说明失败原因、修复结果和全量回归情况。
- 纯逻辑测试放在 `tests/unit/<模块>/`，跨管理器和存读档测试放在 `tests/integration/<模块>/`。使用 `test_*.gd` 文件和无参的 `test_*` 方法。按行为命名，通过 `assert_true`、`assert_false`、`assert_eq(实际值, 期望值, 可选说明)` 验证结果。
- 继承 `res://tests/helpers/test_case.gd`。每例单独实例化，依次执行 `before_each()`、测试方法、`after_each()`，支持 `await`。测试方法本身至少执行一次断言。固定随机种子，清理自行创建的节点和测试文件。可复用 `tests/fixtures/bound_host.gd` 创建已绑定签到系统的宿主。
- 运行器只发现上述两个目录下的新用例。省略 `--` 和后续参数可运行全部新用例。退出码 0 表示通过，1 表示有失败或引擎错误，2 表示参数错误或未匹配。保留原有回归与专项审查，视觉效果和长期平衡还需看截图或统计结果。

完成首次导入后，在项目根目录按需选择目录、文件或单个方法。

```powershell
$godot = '..\Godot_v4.8-stable_win64_console.exe'
& $godot --headless --fixed-fps 60 --path . --script res://tests/run_tests.gd -- unit/combat
& $godot --headless --fixed-fps 60 --path . --script res://tests/run_tests.gd -- integration/world/test_advice.gd
& $godot --headless --fixed-fps 60 --path . --script res://tests/run_tests.gd -- integration/world/test_advice.gd::test_advice_expires_after_three_days
```

## 验证

Windows 本地优先使用下列入口。脚本会创建临时项目副本、导入资源并隔离用户目录。打包前必须通过全部测试，打包后自动验证 EXE 版本、ZIP 内容和 SHA-256。安装和参数见 [docs/development/handoff-0.8.md](docs/development/handoff-0.8.md)。

```powershell
.\tools\run_tests.ps1                            # TDD 和四组回归
.\tools\run_tests.ps1 -Filter integration/world  # 只运行指定 TDD 模块
.\tools\build_windows.ps1                        # 全量验证并生成 build/ 下的 Windows 包
.\tests\test_windows_package.ps1                 # 独立复验生成的包
```

本地构建版本由 `VERSION` 控制。发版时同步更新 `project.godot` 和 `CHANGELOG.md`，不要将构建产物或模板提交到 Git。新增顶层游戏资源目录时，检查 `tools/local_build.ps1` 的项目复制清单；`docs/` 和 `artifacts/` 是文档/产物目录，不需要加入构建复制清单。

### 直接运行 Godot

从仓库根目录运行 PowerShell。下面采用本机的引擎相对路径，其他安装位置只需改第一行。首次检出或资源、全局类缓存需要刷新时先执行导入。

```powershell
$godot = '..\Godot_v4.8-stable_win64_console.exe'
& $godot --headless --path . --import
if ($LASTEXITCODE -ne 0) { throw 'Godot 导入失败' }

foreach ($suite in 'run_tests', 'test_runner', 'test_mvp06', 'test_mvp07', 'test_mvp08') {
    & $godot --headless --fixed-fps 60 --path . --script "res://tests/$suite.gd"
    if ($LASTEXITCODE -ne 0) { throw "$suite 失败" }
}
```

改动游戏逻辑、配置、场景或资源后跑全部新用例和原有四组回归。核对退出码、脚本错误和各组汇总。本次整理后全量实测四组依次为 940、154、105、150 项通过，均为零失败；TDD 29 项通过。纯文档改动可只核对引用、命令和差异。

按影响范围补做以下验证。无头脚本可替换上面 `--script` 的路径。

- **流程与存档**：先跑 `tests/audit_playthrough_09.gd`，再在同一用户目录跑 `tests/audit_save_09.gd`。后者依赖前者生成的 `user://audit09_playthrough_save.json`。
- **人物与平衡**：人生模拟、玩家建议和战斗平衡分别用 `tests/audit_npc_life_09.gd`、`tests/audit_advice_09.gd`、`tests/audit_balance_09.gd`。对比输出指标，说明行为变化。
- **界面**：分别设置 `$env:SHOT_RES` 为 `1280x720` 和 `1920x1080`，各执行一次 `& $godot --path . --fixed-fps 60 --script res://tests/audit_screenshot_09.gd`；涉及新手引导时再执行 `tests/audit_onboarding_screenshot_09.gd`。截图写入 `artifacts/screenshots/0.9/`（不入库）。使用图形模式，查看实际截图中的换行、遮挡、裁切和原始 ID 泄漏。
- **AI 联调**：在另一个终端用 Python 3.10+ 运行 `python ai_service/server_stdlib.py --host 127.0.0.1 --port 8792 --provider mock`，再跑 `tests/ai_integration_runner.gd`。该脚本固定使用 8792，游戏默认端口为 8765。分别说明 mock 和真实模型的验证情况。

审查脚本可能覆盖 Git 已跟踪的 `tests/` 报告；截图只写 `artifacts/screenshots/`，不会改动版本库。需要保留基线时在副本中运行。交付前复查 `git status --short` 和差异，排除无关产物，保留与新资源对应的 `.import`、`.uid` 文件。说明实际验证结果、未验证项及原因。
