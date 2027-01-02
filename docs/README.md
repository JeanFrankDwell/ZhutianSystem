# 文档索引

本目录归档设计、规划、开发与审查文档。仓库根目录只保留 `README.md`、`AGENTS.md`、`CHANGELOG.md`、`VERSION` 等入口文件。

## 建议阅读顺序

1. [`design/content-inventory-0.9.md`](design/content-inventory-0.9.md) — 当前内容清单与可触发状态。
2. [`reports/0.9/overview.md`](reports/0.9/overview.md) — 0.9 审查总览、关键数字与 P0–P3 问题。
3. [`reports/0.9/full-audit.md`](reports/0.9/full-audit.md) — 全工程审查总报告（含证据与工时）。
4. [`planning/roadmap-0.9.md`](planning/roadmap-0.9.md) — 后续优先级、阶段计划与验收指标。
5. [UI 一次性重构方案](planning/ui-refactor-0.9.md) 与 [TDD 验收清单](planning/ui-refactor-tdd-0.9.md) — 场景拆分、页面迁移、红灯修复、全量回归与图形验收；最终交付范围与实测结果见文首状态。
6. [`design/ui-style-proposal.md`](design/ui-style-proposal.md) — UI 视觉风格研究归档（云阙素白 · 像素卷宗，未用于当前实现；含概念稿 [`assets/ui-style-mockup.png`](design/assets/ui-style-mockup.png)）。

## 0.9 审查报告

| 文件 | 内容 |
| --- | --- |
| [`overview.md`](reports/0.9/overview.md) | 总览：关键实测数字、问题数量、报告索引 |
| [`full-audit.md`](reports/0.9/full-audit.md) | 全工程审查：架构、数据流、P0–P3 问题与不确定性 |
| [`playability.md`](reports/0.9/playability.md) | 30 步可玩性流程、主世界体验、微体验与升级成本 |
| [`npc-life.md`](reports/0.9/npc-life.md) | 12 宿主 100 年人生模拟、重复性、建议与死亡分析 |
| [`combat-economy.md`](reports/0.9/combat-economy.md) | 战斗矩阵、流派/阵型/装备、经济节奏与通胀 |
| [`ui-art.md`](reports/0.9/ui-art.md) | 24 类页面、720p/1080p 对比、UI 问题清单 |
| [`ai-integration.md`](reports/0.9/ai-integration.md) | rule/mock 联调结果、真实 LLM 未测声明与安全审查 |
| [`performance-save.md`](reports/0.9/performance-save.md) | 性能档位、存档大小/构成/引用与安全 |
| [`screenshot-notes.md`](reports/0.9/screenshot-notes.md) | 0.9 截图与录像说明（图片已删除，保留夹具/场景/视频元数据） |

## 历史交付

| 文件 | 内容 |
| --- | --- |
| [`reports/archive/mvp-0.8.md`](reports/archive/mvp-0.8.md) | 0.8.0 交付说明（飞升、神庭、结界、存档 v7） |
| [`reports/archive/mvp-0.7.md`](reports/archive/mvp-0.7.md) | 0.7 交付说明（污染、竞争、神器、剧情） |
| [`reports/archive/mvp-0.6.md`](reports/archive/mvp-0.6.md) | 0.6 交付说明（像素 UI、立绘、建筑） |

## 开发与构建

| 文件 | 内容 |
| --- | --- |
| [`development/handoff-0.8.md`](development/handoff-0.8.md) | 0.8.0 源码交接、目录说明、测试与打包入口 |
| [`development/github-actions.md`](development/github-actions.md) | GitHub Actions Windows 构建、验收与发布草稿指南 |
| [`planning/roadmap-0.9.md`](planning/roadmap-0.9.md) | 0.9 后续开发优先级与阶段验收 |
| [`design/content-inventory-0.9.md`](design/content-inventory-0.9.md) | 当前内容配置、实现与可触发性清单 |
| [`design/audio-assets.md`](design/audio-assets.md) | 背景音乐与音效素材来源、授权、触发时机与接入方式 |

## 截图与证据

- 截图不进入版本库。通用截图由 `tests/audit_screenshot_09.gd` 输出；标题页、渐进式引导、软披露 HUD 与完成后 HUD 由 `tests/audit_onboarding_screenshot_09.gd` 输出。文件统一写入 `artifacts/screenshots/`；`artifacts/` 有 `.gdignore`，Godot 不会导入。
- `screenshots/` 与 `screenshots_0.9/` 已从当前 HEAD 删除，共 371 个跟踪文件。完整历史证据在提交 `672452f`：
  - `git show 672452f:screenshots/1080p_01_initial_island.png`
  - `git show 672452f:screenshots_0.9/1080p_mvp09_01_main_world_new_buildings.png`
- 历史报告中的 `screenshots/` 路径按原文保留，只是历史证据描述，不代表当前工作区存在对应文件。
- 0.9 截图的夹具说明、场景列表与视频信息见 [`reports/0.9/screenshot-notes.md`](reports/0.9/screenshot-notes.md)。

## 文档约定

- 根目录不再新增报告或策划文档；新文档放入 `docs/` 下对应目录。
- 新版本审查报告放 `docs/reports/<版本>/`，历史交付放 `docs/reports/archive/`。
- 文件名使用英文小写短横线；正文保留中文术语和玩家文案风格。
- `docs/.gdignore` 阻止 Godot 扫描本目录。这里只放 Markdown 等文档，不放运行资源。
- 文档间链接使用相对路径；移动文件时同步更新引用。

## 旧文件名迁移

| 旧路径 | 新路径 |
| --- | --- |
| `HANDOFF.md` | [`development/handoff-0.8.md`](development/handoff-0.8.md) |
| `GITHUB_ACTIONS.md` | [`development/github-actions.md`](development/github-actions.md) |
| `0.9后续开发优先级.md` | [`planning/roadmap-0.9.md`](planning/roadmap-0.9.md) |
| `当前游戏内容清单.md` | [`design/content-inventory-0.9.md`](design/content-inventory-0.9.md) |
| `MVP_0.9.0_审查总览.md` | [`reports/0.9/overview.md`](reports/0.9/overview.md) |
| `MVP_0.9.0_全工程审查报告.md` | [`reports/0.9/full-audit.md`](reports/0.9/full-audit.md) |
| `游戏完整可玩性测试报告.md` | [`reports/0.9/playability.md`](reports/0.9/playability.md) |
| `NPC人生模拟真实性报告.md` | [`reports/0.9/npc-life.md`](reports/0.9/npc-life.md) |
| `战斗与经济平衡报告.md` | [`reports/0.9/combat-economy.md`](reports/0.9/combat-economy.md) |
| `UI与美术质量审查.md` | [`reports/0.9/ui-art.md`](reports/0.9/ui-art.md) |
| `AI服务真实联调报告.md` | [`reports/0.9/ai-integration.md`](reports/0.9/ai-integration.md) |
| `性能与存档审查报告.md` | [`reports/0.9/performance-save.md`](reports/0.9/performance-save.md) |
| `MVP_0.6_交付报告.md` | [`reports/archive/mvp-0.6.md`](reports/archive/mvp-0.6.md) |
| `MVP_0.7_交付报告.md` | [`reports/archive/mvp-0.7.md`](reports/archive/mvp-0.7.md) |
| `MVP_0.8_交付报告.md` | [`reports/archive/mvp-0.8.md`](reports/archive/mvp-0.8.md) |
| `screenshots_0.9/README.md` | [`reports/0.9/screenshot-notes.md`](reports/0.9/screenshot-notes.md) |
| `screenshots/`、`screenshots_0.9/` | 从 HEAD 删除；历史文件见提交 `672452f` |
