# 0.9 审查截图与录像说明（图片已删除）

> 本文原先随 `screenshots_0.9/README.md` 存放，记录 2026-12-23 的 36 张截图和 3 段战斗录像。原目录共 73 个跟踪文件，其中本文已移到这里，其余 72 个图片/视频已从当前 HEAD 删除；完整文件保留在提交 `672452f`，可用 `git show 672452f:screenshots_0.9/<路径>` 查看。新截图输出到 `artifacts/screenshots/0.9/`（不入库）。

- 生成脚本：`tests/audit_screenshot_09.gd`（复制自 `tests/screenshot_runner_08.gd`，输出目录改为 `res://artifacts/screenshots/0.9`），以及 `tests/audit_battle_video_09.gd`。
- 运行方式：Godot 4.8-stable 带窗口（非 headless），`--path . --fixed-fps 60`；`SHOT_RES=1280x720` 或 `1920x1080`。
- 截图：**36 张** = 18 个场景 × 2 个分辨率，均为当前工程真实运行画面（2026-12-23）。

## 重要说明（读数前必看）

1. **截图基据（fixture）说明**：`audit_screenshot_09.gd` 沿用 0.8 截图脚本的测试夹具流程，画面中的信仰数值（如 `99999605`/`99999705`）、部分已建建筑与飞升者/战役状态是为展示新增页面而构造的**夹具**，**不是正常玩家流程的自然数值**。正常玩家 30 步的真实数据见 `tests/audit_playthrough_09.json`（未在夹具画面中呈现）。截图用于评估 UI 布局/文案/视觉，不用于经济或数值平衡结论。
2. 画面中出现的飞升者 ID（如 `asc_w_shot08_char_0011`）、战役内部 ID（`inv_void_scout_001`）、原始 JSON、英文枚举（`sword`/`healthy`/`barrier`）等均为**真实 UI 缺陷**（见 [`ui-art.md`](ui-art.md)、[`full-audit.md`](full-audit.md)），不是截图脚本添加的字幕。
3. **飞升纪事竖排**（`*_12_ascension_story_log.png`）为真实 bug（P1-01），已在报告中列为最高优先修复。
4. 战斗视频为真实主场景/BattlePanel 运行录制（Movie Maker，1280×720@60fps）：用于观察观战布局、遮挡、结算问题；每段为单场战斗，不作统计样本。

## 场景列表（720p / 1080p 同名，前缀 `720p_mvp09_` / `1080p_mvp09_`）

| # | 文件名后缀 | 画面内容 |
|---:|---|---|
| 01 | `01_main_world_new_buildings` | 主世界（含 0.8 新建筑） |
| 02 | `02_ascension_platform` | 飞升台面板 |
| 03 | `03_ascension_invitation_story` | 接引邀请故事 |
| 04 | `04_ascension_ritual` | 飞升仪式 |
| 05 | `05_ascended_list` | 飞升者名录 |
| 06 | `06_ascended_profile` | 飞升者档案 |
| 07 | `07_main_world_ascended_overlay` | 主世界飞升者层（静态标记） |
| 08 | `08_celestial_treasury` | 神庭宝库 |
| 09 | `09_training_arena_formation` | 神庭演武场编队 |
| 10 | `10_arena_simulation_report` | 演武场模拟战报告 |
| 11 | `11_divine_barrier` | 神域结界 |
| 12 | `12_ascension_story_log` | 飞升纪事（**竖排 bug**） |
| 13 | `13_building_detail_treasury` | 宝库建筑详情 |
| 14 | `14_void_scout_defense_battle` | 虚空斥候防守战斗（观战） |
| 15 | `15_void_scout_defense_result` | 虚空斥候防守结算 |
| 16 | `16_fallen_host_return_panel` | 故人归来面板 |
| 17 | `17_overlord_battle_fallen` | 天魔统领战斗 |
| 18 | `18_overlord_defense_result` | 天魔统领防守结算（**BBCode 原样/裁切**） |

## 视频（`videos/`）

| 文件 | 内容 | 录制帧数/时长 | 大小 |
|---|---|---|---:|
| `battle_duel.avi` | 1v1 宿主竞争（`bt_world_0001_0001`，温子墨 vs 顾寒烟） | 514 帧 / 8.57s | 53,658,482 字节（已删除，历史见 `672452f`） |
| `battle_3v3_black_tide.avi` | 3v3 黑潮防守（`inv_black_tide_002`） | 463 帧 / 7.43s | 67,075,610 字节（已删除，历史见 `672452f`） |
| `battle_overlord_fallen.avi` | 天魔统领防守（`inv_demon_overlord_003`，含结算等待） | 730 帧 / 12.17s | 108,117,040 字节（已删除，历史见 `672452f`） |

- 录制日志：`tests/audit_video09_duel.log`、`_3v3.log`、`_overlord.log`（均 `result_shown=true`）。
- 编码：Godot Movie Maker MJPEG AVI（1280×720@60）；可用常见播放器播放；体积较大，未转码。
- 视频脚本使用独立存档 `user://audit09_video_save.json`，并隐藏主场景 UI/World 显示后构造战斗夹具；不影响玩家存档。

## 其他截图目录

- `screenshots/`：0.6/0.7/0.8 历史截图，已从当前 HEAD 删除；完整文件见提交 `672452f`。
- `screenshots_0.9/`：本文对应的 0.9 截图与视频，已从当前 HEAD 删除；本文保留场景/夹具/视频元数据。
- 当前截图策略：生成到 `artifacts/screenshots/`，不进入版本库；`SOURCE_MANIFEST.sha256` 不再包含这些文件。
