# 《诸天系统供应商》MVP 0.5.1 + 0.6 交付报告

> 截图说明：本文引用的 `screenshots/` 已从当前版本库删除；完整历史文件见提交 `672452f`。0.9 起截图改为 `artifacts/screenshots/` 本地产物，不再入库。

交付日期：2026-12-23  
工程目录：`C:\Users\admin\Desktop\game`  
运行引擎：Godot 4.8 stable

## 1. 交付状态总览

| 范围 | 状态 | 验证方式 |
|---|---|---|
| MVP 0.5.1 性能优化（M0） | 已完成 | 性能场景 A–D、完整回归测试 |
| MVP 0.6 竞争宿主与自主实时战斗 | 已完成 | 0.6 专项测试、1000 场批量战斗、双分辨率实机截图 |
| 可玩版本 | 可启动运行 | 主场景 `scenes/main.tscn` |

启动方式（图形模式）：

```powershell
& 'C:\Users\admin\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe' --path 'C:\Users\admin\Desktop\game'
```

也可用 Godot 编辑器打开 `project.godot` 后按 F5 运行。

## 2. MVP 0.5.1 性能优化

MVP 0.5.1 已完成运行时索引、稀疏关系网络、分层人生模拟与事件调度、存档压缩、性能剖析工具及性能场景 A–D。最终版本复测结果如下（均为真实运行 `tests/perf_runner.gd`，AI 关闭走规则）：

| 场景 | 规模 | 优化前/基线 | 最终版本 | 说明 |
|---|---|---|---|---|
| A `one` | 1 世界 × 20 NPC × 100 年（36,500 日） | 168.76s，216.28 日/秒，平均 tick 4.623ms，P95 8.728ms，存档 3,185,262B | **62.48s，584.17 日/秒，平均 tick 1.711ms，P95 2.247ms，存档 2,312,103B** | 完整跑完；耗时约降至 37%，存档约 -27% |
| B `five` | 5 世界 × 100 NPC × 10 年（每世界 3,650 日） | 99.10s，184.16 日/秒，平均 tick 27.149ms，P95 34.396ms，存档 12,549,108B | **71.28s，256.02 日/秒，平均 tick 19.529ms，P95 27.184ms，存档 12,471,939B** | 完整跑完；耗时约 -28% |
| C `ten` | 10 世界 × 100 NPC × 10 年 | 149.30s，244.48 日/秒，平均 tick 40.903ms，P95 56.842ms，存档 24,764,051B | **148.77s，245.35 日/秒，平均 tick 40.757ms，P95 56.721ms，存档 25,184,921B** | 完整跑完；基本持平（该规模关系/事件量已受控，存档增量来自 v5 新增竞争/战斗字段） |
| D `stress` | 10 世界 × 1000 NPC × 10 年（36,500 世界日/世界） | 120s 上限内 3,610 日，30.03 日/秒，平均 tick 333.03ms，P95 479.08ms，存档 102.43MB，静态内存 654MB / 峰值 2,894.7MB | **120s 上限内 3,660 日，30.43 日/秒，平均 tick 328.66ms，P95 474.48ms，存档 106.84MB，静态内存 1021.1MB / 峰值 3,360.7MB** | 压力场景按 120s 截断；预估完整约 1,200s；峰值内存较基线上升，见“已知事项” |

结论：A/B 场景性能与存档体积明显改善；C 保持稳定；D 在 1 万 NPC 规模下仍为压力上限测试，非完整 10 年跑完，内存峰值上升已如实记录。

## 3. MVP 0.6 功能实现

### 3.1 竞争世界与竞争宿主
- 新世界生成 70% 普通 / 30% 竞争概率，概率与参数读取 `data/competition.json`；支持强制探索/强制竞争调试入口。
- 竞争世界包含 1–2 名其他系统供应商主；候选宿主与竞争宿主真实取自世界 NPC，保留并继承真实属性、关系、目标、境界、背包、装备、成长历史。
- 新增 `SupplierInstance`；竞争宿主拥有独立系统、任务、记忆、供应商与知识，不共享玩家系统状态；竞争任务完成不给玩家信仰。
- 新增真实系统：寻宝系统、任务系统、战斗辅助系统；保留签到系统。
- 已知限制：竞争世界上的天魔力污染保持关闭。

### 3.2 竞争事件与决策
- 实现 9 类竞争事件，复用关系网络、DynamicEventManager、DecisionManager、MemoryManager 与事件时间线。
- 支持合作、交易、谈判、放弃、威胁、逃离、战斗 7 类行动；行动需通过合法性校验，事件结果与关系/记忆/唯一物品状态真实写回。
- 修复了竞争事件叙事模板中 `{event_name}` / `{action_label}` 未填充的问题，时间线不再显示原始占位符。

### 3.3 自主实时 2D 战斗
主要代码位于 `scripts/combat/`：
- `combat_manager.gd`：开战、战前安排、延迟/即时统一、结算、活动战斗恢复、跳过、回放读取。
- `combat_simulation.gd`：固定步长 0.05s（20 步/秒），最长 40s，按 battle_seed 确定性随机数；保存初始状态支持只读回放。
- `combatant_state.gd`：从真实人物映射生命/灵力/攻防/速度/闪避/暴击/技能/学校/词条/健康比例/性格偏好/历史仇恨。
- `combat_ai.gd`：FSM + Utility AI，带反应延迟与决策间隔，不使用未来随机数、不读取未来结果、不逐帧调用 LLM。
- `skill_definition.gd`、`damage_resolver.gd`、`projectile_simulation.gd`、`status_effect_manager.gd`：4 流派 × 4 技能；技能类型覆盖投射物、多投射物、近战、自身范围、区域、突进、增益；状态覆盖中毒、减速、护盾、眩晕。
- 伤害公式全部来自 `data/combat.json`：`攻击 × 技能倍率 × 100 / (100 + 防御)`，依次处理命中/闪避、暴击、防御减伤、取整与最小伤害、护盾吸收、扣血、护命触发/死亡。
- 系统战争词条：护命、知险、迅捷、嗜战、孤注，与研究院战斗辅助系统联动。
- 护命：战前预留消耗真实 `healing_pill` 与 1 次永久护命次数；致命伤害保留 1 点生命并脱离；战斗中不可购买/恢复；触发写入战斗日志与事件。

### 3.4 观战界面与回放
主要代码位于 `scripts/ui/`、`ui/panels/`：
- `battle_panel.gd`：暂停、1×/2×/4×、跳过、镜头跟随、参战者切换、属性/技能/状态检查、战斗日志、结果面板、回放按钮、自动观战开关。
- `battle_view.gd`：程序化 2D 战斗场景（竞技场、区域、投射物、学校徽记、血蓝条、施法条、状态、护命标记、飘字）。
- `battle_camera.gd`：只读镜头跟随/缩放/平移。
- 玩家仅观战，不能手动操作战斗角色。
- 回放从保存的初始状态按固定步长确定性重建，只读，不再次结算、不重复发奖。
- 战斗记录：最多保留 8 条完整记录，早于上限的仅保留摘要；历史不清空。

### 3.5 战后结算与叙事
- 结果处理：受伤/死亡、脱离、战利品与唯一物品转移、系统任务进度、关系变化、势力声望/贡献、三层记忆、复仇/合作状态。
- 结算具备幂等保护（settled 标记 + 结算 ID + 唯一物品 claim 状态），重复调用不会二次发奖。
- 死亡人物退出模拟；AI 叙事仅用于展示，不写回核心状态；AI 关闭时使用本地模板叙事。

### 3.6 存档 v5
- `SaveManager.SAVE_VERSION = 5`；兼容并迁移 v1–v4 存档。
- v5 新增并校验：竞争世界标记、供应商、竞争宿主、竞争系统、竞争状态、唯一物品归属、进行中战斗、战斗历史/摘要、已结算 ID、设置与回放只读字段。
- 支持战斗中途存档读档恢复，不重置生命/不重生成对手/不重复结算。

## 4. 自动化验证结果

| 测试 | 结果 |
|---|---|
| `tests/test_runner.gd`（完整回归） | **通过 939 项，失败 0 项** |
| `tests/test_mvp06.gd`（MVP 0.6 专项） | **通过 154 项，失败 0 项** |
| `tests/batch_battle.gd -- --count 1000 --seed 20261223` | **1000 场完成，0 超时，确定性复检 20 场 0 不一致** |

### 4.1 1000 场固定种子批量战斗
- 用时：约 4.2 秒（约 240.8 场/秒）
- 结果分布：`victory` 583、`retreat` 417、`draw` 0、`timeout` 0
- 阵亡场次 58.3%，脱离场次 41.7%
- 平均时长 5.78 秒，P95 9.00 秒
- 流派非平局胜率：
  - 剑修：44.7%（501 场，阵亡率 27.3%，脱离率 27.9%）
  - 体修：53.4%（500 场，阵亡率 42.8%，脱离率 3.8%）
  - 法修：47.6%（500 场，阵亡率 13.4%，脱离率 39.0%）
  - 毒修：54.3%（499 场，阵亡率 33.1%，脱离率 12.6%）
- 报告文件：`tests/battle_balance_report.json`

说明：该批量测试按默认宿主配置（未额外装配护命词条）运行，因此 `battles_with_life_guard_trigger` 为 0；护命预留与触发已由专项测试及实机截图覆盖。

## 5. 截图交付

`screenshots/` 下共 68 张 PNG：
- 1280×720：34 张（`01_*` 至 `34_*`，含既有 01–22 与 0.6 新增 23–34）
- 1920×1080：34 张（`1080p_*` 前缀，同一流程验证 UI 自适应）

0.6 新增截图：
- 23 竞争世界发现（观测台，显示 30% 概率与竞争世界信息）
- 24 其他系统宿主档案
- 25 两名宿主争夺同一机缘（事件时间线）
- 26 战前信息（暂停的观战面板）
- 27 剑修战斗（投射物）
- 28 体修近战
- 29 法修范围技能
- 30 毒修持续伤害
- 31 护命词条触发（HP 保留 1、脱离、护命飘字与日志）
- 32 战斗结果（正式结算、结算 ID、唯一奖励）
- 33 只读回放
- 34 战后剧情与记忆（人物档案三层记忆/人生摘要）

全部截图均由真实主场景、真实 UI 与真实固定步长战斗模拟运行产生；1280×720 与 1920×1080 运行日志均输出 `[screenshot] all done`，无脚本错误。

## 6. 主要新增/修改文件

新增：
- `scripts/combat/combat_manager.gd`
- `scripts/combat/combat_simulation.gd`
- `scripts/combat/combatant_state.gd`
- `scripts/combat/combat_ai.gd`
- `scripts/combat/skill_definition.gd`
- `scripts/combat/damage_resolver.gd`
- `scripts/combat/projectile_simulation.gd`
- `scripts/combat/status_effect_manager.gd`
- `scripts/combat/battle_recorder.gd`
- `scripts/ui/battle_view.gd`
- `scripts/ui/battle_camera.gd`
- `scripts/ui/battle_panel.gd`
- `scripts/world/competition_manager.gd`
- `scripts/world/supplier_instance.gd`
- `data/competition.json`
- `data/combat.json`
- `tests/test_mvp06.gd`
- `tests/batch_battle.gd`
- `tests/battle_balance_report.json`

修改：
- `scenes/main.tscn`（挂载 CombatManager、BattleLayer/BattlePanel）
- `scripts/save_manager.gd`（v5 存档与迁移/校验）
- `scripts/world/world_instance.gd`
- `scripts/world/world_generator.gd`
- `scripts/world/decision_manager.gd`
- `scripts/world/system_manager.gd`
- `scripts/world/character_instance.gd`
- `scripts/world/memory_manager.gd`、`relationship_manager.gd`、`dynamic_event_manager.gd`、`world_simulation.gd`、`event_manager.gd` 等（0.5.1/0.6 相关配套）
- `ui/panels/world_view_panel.gd`
- `ui/world_panels.gd`
- `tests/test_runner.gd`
- `tests/screenshot_runner.gd`
- `tests/perf_runner.gd`
- `data/worlds.json`（竞争事件模板）

## 7. 已知事项与说明

1. **流派平衡**：当前配置下体修（53.4%）与毒修（54.3%）非平局胜率略高于剑修（44.7%）与法修（47.6%），存在流派克制与脱离/阵亡率差异；所有数值集中在 `data/combat.json`，可继续调参，不影响功能正确性。
2. **压力场景 D**：受工具 120 秒上限截断，未完整跑完 10 世界 × 1000 NPC × 10 年；预估完整耗时约 20 分钟。最终版本峰值内存高于早期基线（3.36GB vs 2.89GB），静态内存也明显上升，属于已实测结果，未做隐瞒或伪造。
3. **场景 C**：吞吐与基线基本持平；存档体积略增（24.76MB → 25.18MB），与 v5 新增竞争/战斗字段有关，未通过删除历史数据换取性能。
4. **护命**：默认批量战斗不带护命词条；护命预留/触发/不恢复/仅一次已在专项测试与 31–33 截图验证。1v1 中护命触发即脱离，战斗当步结束，这是规则结果。
5. **AI 叙事**：AI 服务为可选且仅展示用途，不读写存档、不参与核心结算；本次测试均在 AI 关闭的规则/模板模式下验证。
6. **API 密钥**：未写入代码、Git、日志或存档；使用环境变量或本地安全配置的既有约束未改变。
7. **既有核心经济规则**：未改已确认规则（例如预审 #5 熔炉上限 10 与实际有效 6 的既有状态保持不动）。

## 8. 可复现命令

```powershell
$G = 'C:\Users\admin\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe'
$P = 'C:\Users\admin\Desktop\game'

# 完整回归
& $G --headless --path $P --script res://tests/test_runner.gd --fixed-fps 60 --quit-after 60000

# MVP 0.6 专项
& $G --headless --path $P --script res://tests/test_mvp06.gd --fixed-fps 60 --quit-after 60000

# 1000 场批量战斗
& $G --headless --path $P --script res://tests/batch_battle.gd -- --count 1000 --seed 20261223

# 性能场景 A–D
$env:PERF_SCENARIO='all'; $env:PERF_MAX_SECONDS='120'; $env:PERF_SAVE='1'
& $G --headless --path $P --script res://tests/perf_runner.gd --fixed-fps 60

# 截图（1280×720 与 1920×1080）
& $G --path $P --script res://tests/screenshot_runner.gd --fixed-fps 60 --quit-after 6000
$env:SHOT_RES='1920x1080'; & $G --path $P --script res://tests/screenshot_runner.gd --fixed-fps 60 --quit-after 6000
```
