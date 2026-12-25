# 《诸天系统供应商》v0.8.0 开发者源码交接（新 UI + 人物头像版）

> 本文是 0.8.0 的历史交接文档，路径与命令均以仓库根目录为基准；仓库管理员请参阅 [GitHub Actions 自动测试、Windows 打包与发布草稿操作指南](github-actions.md)。当前文档入口见 [docs/README.md](../README.md)。前 3 步可完成首次手动打包和验收。

本包在 `ZhutianSystem_v0.6.0_source`（像素风新 UI、人物立绘系统、建筑像素立绘）基础上完整升级到 **MVP 0.8**，并保留 0.6/0.7 的全部界面美术、系统与本机素材。它可由 Godot 编辑器直接导入，是完整源码工程，不是导出的游戏可执行文件。

## 环境要求

- **Godot 4.8 stable 标准版**（Windows 64 位）。项目未使用 C# / .NET。
- **Python 3.10+**：仅运行可选的外部 AI 服务时需要；不启动 AI 服务也能以规则模式完整游玩。

## 快速开始

1. 将压缩包完整解压到一个可写目录。
2. 打开 Godot 4.8 stable，在项目管理器中点击「导入」，选择本目录的 `project.godot`。
3. 首次导入时 Godot 会重新生成 `.godot/` 缓存并导入素材，请等待导入完成。
4. 在编辑器中按 **F5** 会进入标题页 `res://scenes/title.tscn`；选择继续或新游戏后载入正式玩法场景 `res://scenes/main.tscn`。

> 源码包不包含 `.godot/`、`build/` 或已导出的 EXE。它们属于本机缓存或发布产物，可由引擎重新生成。

## 0.8 升级内容与保留项

- 完整合入 0.8：宿主飞升（资格/邀请/自主决定/接引/原世界冻结/系统解绑/任务预留安全/赠礼/幂等）、飞升者管理与剧情、神庭编队（3 席/4 阵型/组合）、只读演武场、8 件超品道具（单一归属/6 渠道/装备与结界嵌槽/战斗触发）、神域结界与 3 场天外之魔入侵战役（状态机/波次/失败恢复重试）、故人归来（堕魔宿主 Boss/真实剧情/四类结算）、23 步主线、存档 v7 与 v1–v6 迁移。
- 完整保留 0.6 新 UI 与美术：`ui/pixel_theme.gd`（像素主题/描边字体）、`scripts/ui/portrait_view.gd` / `portrait_composer.gd`（1:1 模块化立绘）、`scripts/buildings/building_view.gd`（像素建筑贴图与待机特效）、`data/buildings.json` 的 `visual_ref`、`project.godot` 的最近邻采样设置，以及 `assets/` 下全部建筑/头像/UI/字体资源。
- 保留 0.7 全部系统与测试（星级/模板、污染与净化、人物腐化、竞争、原创剧情、神器、情报隔离、终局、AI 关闭）。
- 0.8 新增 4 座建筑（飞升台/神庭宝库/神庭演武场/神域结界）、7 个新面板（飞升台/飞升者名录/飞升者档案/宝库/演武场/结界/飞升纪事）、接引仪式层与主世界飞升者层，全部套用像素主题并复用立绘/建筑视觉管线。
- 详细功能、数据流、测试、统计与已知问题见 [0.8.0 交付报告](../reports/archive/mvp-0.8.md)。

## 目录说明

| 路径 | 内容 |
| --- | --- |
| `project.godot`、`export_presets.cfg` | 工程设置与 Windows Desktop 导出预设 |
| `scenes/`、`scripts/`、`ui/`、`resources/` | 主场景、核心逻辑、UI 与着色器资源 |
| `assets/`、`data/` | 0.6 像素 UI / 立绘 / 建筑素材，以及 0.7/0.8 平衡与配置 JSON（`ascension.json`、`equipment.json`、`invasion.json` 等） |
| `ai_service/` | 可选的 Python AI 服务（rule / mock / ollama / openai_compatible） |
| `tests/` | 自动化测试、批量统计与截图运行脚本 |
| `tools/` | 美术资产生成辅助脚本 |
| `screenshots/`、`screenshots_0.9/` | 历史验收截图目录，已从当前版本库删除；完整文件见提交 `672452f` |
| `../reports/archive/mvp-0.8.md` | 0.8.0 交付说明（数据流、装备归属、战斗扩展、入侵状态机、存档 v7、测试与统计） |
| `../reports/archive/mvp-0.7.md` | 0.7 交付说明（历史记录） |
| `../reports/archive/mvp-0.6.md` | 0.6 原交付说明（历史记录） |

## 可选 AI 服务

客户端默认 `data/ai_service.json` 为 `enabled: false`、`provider: rule`，不访问外部服务。需要联调 AI 时，在工程根目录执行：

```powershell
pip install -r ai_service/requirements.txt
$env:AI_PROVIDER = "rule"   # rule | mock | ollama | openai_compatible
uvicorn app:app --app-dir ai_service --host 127.0.0.1 --port 8765
```

也可用无第三方依赖的标准库服务：

```powershell
python ai_service/server_stdlib.py --host 127.0.0.1 --port 8765 --provider mock
```

详细接口与 Provider 配置见 [`ai_service/README.md`](../../ai_service/README.md)。云模型密钥只通过 `OPENAI_API_KEY` 或 `AI_PROVIDER_API_KEY` 等环境变量提供；不要提交 `.env` 或 `local_config.json`。

## 自动化测试

在工程根目录使用 Godot 4.8 stable 的控制台程序运行。建议带 `--fixed-fps 60`，保证无头模式下的观战推进时序稳定：

```powershell
& '<Godot控制台程序>' --headless --fixed-fps 60 --path . --script res://tests/test_runner.gd
& '<Godot控制台程序>' --headless --fixed-fps 60 --path . --script res://tests/test_mvp06.gd
& '<Godot控制台程序>' --headless --fixed-fps 60 --path . --script res://tests/test_mvp07.gd
& '<Godot控制台程序>' --headless --fixed-fps 60 --path . --script res://tests/test_mvp08.gd
& '<Godot控制台程序>' --headless --fixed-fps 60 --path . --script res://tests/batch_mvp08_balance.gd
```

图形模式验收（立绘 / 建筑 / 0.8 双分辨率截图）：

```powershell
& '<Godot控制台程序>' --path . --script res://tests/portrait_ui_shot.gd --fixed-fps 60
& '<Godot控制台程序>' --path . --script res://tests/building_ui_shot.gd --fixed-fps 60
& '<Godot控制台程序>' --path . --script res://tests/screenshot_runner_07.gd --fixed-fps 60
& '<Godot控制台程序>' --path . --script res://tests/screenshot_runner_08.gd --fixed-fps 60
$env:SHOT_RES = "1920x1080"
& '<Godot控制台程序>' --path . --script res://tests/screenshot_runner_08.gd --fixed-fps 60
```

测试使用独立的 `user://` 存档文件，不会覆盖正式存档。更多测试脚本见 `tests/` 内文件头注释。

## 本地一键测试与 Windows 打包

在项目根目录打开 Windows PowerShell 5.1 或 PowerShell 7，按需执行下列命令。只需要游戏包时，直接执行打包命令，它会先跑全部测试。

```powershell
# 运行 TDD 和四组原有回归
.\tools\run_tests.ps1

# 只跑一个模块，也可以指定相对 tests/ 的文件或 文件::方法名
.\tools\run_tests.ps1 -Filter unit/combat

# 全量测试、Windows x64 导出、压缩、校验
.\tools\build_windows.ps1

# 单独复查当前版本的打包结果
.\tests\test_windows_package.ps1
```

- 引擎按 `-GodotPath`、环境变量 `GODOT`、`..\Godot_v4.8-stable_win64_console.exe`、PATH 中的 `godot` 依次查找。请使用 Godot 4.8 stable 标准版。
- 打包另需 4.8 stable 导出模板。可在 Godot 编辑器的导出模板管理器中安装，也可用 `python -I tools/install_export_templates.py` 安装 Windows 模板。脚本优先读取 `%APPDATA%\Godot\export_templates\4.8.stable`，其次查找 `build\.cache\Godot\export_templates\4.8.stable`。可用 `-TemplateDir` 指定含 `version.txt` 和两个 Windows x64 release 模板的目录。
- 脚本在 `build/` 的临时副本中导入、测试和导出，使用隔离的用户目录，结束时清理副本。若新增顶层资源目录，请同步更新 `tools/local_build.ps1` 的复制清单。出现脚本错误、缺少成功汇总或测试失败时会停止，终端返回非零退出码。
- 本地包的版本来自 [VERSION](../../VERSION)，格式为 `主版本.次版本.修订号`。脚本在临时副本中写入工程版本，Windows 文件版本和产品版本从工程继承。发版时同步更新源工程 `project.godot` 的 `config/version` 以及 [CHANGELOG.md](../../CHANGELOG.md)，使编辑器直接导出也使用同一版本。
- 成品位于 `build/`。可直接启动 `ZhutianSystem.exe`，或分发 `ZhutianSystem-v<版本>-Windows-x64.zip`。外部 `SHA256SUMS.txt` 包含 EXE 和 ZIP 校验值，压缩包内只有 EXE 和它的校验文件。重建同一版本会替换同名产物。不要提交成品、缓存或导出模板。

## 交接与安全说明

- 压缩包不包含 API 密钥、`.env`、`local_config.json`、编辑器缓存、本机用户设置、玩家存档或已导出的 EXE。
- `data/ai_service.json` 仅含默认本地地址 `http://127.0.0.1:8765` 与非敏感运行参数。
- [`SOURCE_MANIFEST.sha256`](../../SOURCE_MANIFEST.sha256) 列出仓库内每个文件的 SHA-256，可用于核对传输完整性。
- 开发前建议初始化自己的 Git 仓库，并把 `.godot/`、`build/`、`__pycache__/`、`.env`、`local_config.json` 排除。
