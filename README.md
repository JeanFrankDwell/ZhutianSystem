# 《诸天系统供应商》

Godot 4.8 单机模拟经营 / 养成项目。玩家经营神域、投放宿主系统，并观察宿主在世界中的长期人生与飞升历程。当前代码基线为 MVP 0.9.0。

## 快速开始

- 需要 Godot 4.8 stable **标准版**（非 .NET）和 Windows 64 位环境。
- 用 Godot 项目管理器导入根目录的 `project.godot`，等待首次资源导入完成。
- 按 **F5** 进入标题页 `res://scenes/title.tscn`，再选择「继续游戏」或「新游戏」；两种选择都会载入正式玩法场景 `res://scenes/main.tscn`。正常游玩不需要启动 Python 服务。
- 可选 AI 服务默认关闭（`data/ai_service.json` 为 `enabled: false` / `provider: rule`），不启动也能完整游玩。

## 目录结构

| 路径 | 内容 |
| --- | --- |
| `project.godot`、`export_presets.cfg` | 工程设置与 Windows Desktop 导出预设 |
| `scenes/`、`scripts/`、`ui/`、`resources/` | 主场景、核心逻辑、界面脚本与着色器资源 |
| `assets/`、`data/` | 像素 UI / 立绘 / 建筑素材，以及平衡与玩法配置 JSON |
| `tests/` | 自动化测试、TDD 运行器、审查/截图脚本与生成报告 |
| `tools/` | 本地测试、打包、静态审查与素材辅助脚本 |
| `ai_service/` | 可选 Python AI 服务（rule / mock / ollama / openai_compatible） |
| `docs/` | 文档：设计清单、路线图、开发指南、0.9 审查与历史报告 |
| `artifacts/` | 本地产物（截图等，不入库） |
| `build/` | 本地打包输出（不入库） |

根目录只保留工程入口、协作与版本文件。文档入口见 [`docs/README.md`](docs/README.md)。

## 文档

- 当前版本审查总览：[`docs/reports/0.9/overview.md`](docs/reports/0.9/overview.md)
- 0.9 后续开发优先级：[`docs/planning/roadmap-0.9.md`](docs/planning/roadmap-0.9.md)
- 当前游戏内容清单：[`docs/design/content-inventory-0.9.md`](docs/design/content-inventory-0.9.md)
- 0.8 历史开发交接：[`docs/development/handoff-0.8.md`](docs/development/handoff-0.8.md)
- GitHub Actions 指南：[`docs/development/github-actions.md`](docs/development/github-actions.md)
- 更新日志：[`CHANGELOG.md`](CHANGELOG.md)

## 测试与打包

在仓库根目录运行：

```powershell
.\tools\run_tests.ps1                            # TDD + 四组原有回归
.\tools\run_tests.ps1 -Filter integration/world  # 只跑指定模块
.\tools\build_windows.ps1                        # 全量测试并打包到 build/
.\tests\test_windows_package.ps1                 # 单独复验生成的包
```

0.9.0 测试基线（2026-12-25 全量实测）：`test_runner` 940、`test_mvp06` 154、`test_mvp07` 105、`test_mvp08` 150，均零失败；TDD 131 项通过。

## 截图与产物

仓库**不跟踪截图**。截图是验收产物，脚本输出到 `artifacts/screenshots/`，该目录已在 `.gitignore` 中忽略，并由 `artifacts/.gdignore` 阻止 Godot 导入。

0.9 及更早的历史截图曾保存在 `screenshots/` 和 `screenshots_0.9/`，已从当前版本库删除；完整证据保留在提交 `672452f`，可用 `git show 672452f:screenshots/...` 查看。`docs/reports/0.9/screenshot-notes.md` 保留了 0.9 截图的夹具与视频说明。

## 可选 AI

需要联调时，在根目录启动标准库服务：

```powershell
python ai_service/server_stdlib.py --host 127.0.0.1 --port 8765 --provider mock
```

接口与环境变量见 [`ai_service/README.md`](ai_service/README.md)。API Key 只通过服务端环境变量提供，不要提交到仓库。
