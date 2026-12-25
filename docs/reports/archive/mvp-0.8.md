# 《诸天系统供应商》MVP 0.8 交付报告

> 截图说明：本文引用的 `screenshots/` 已从当前版本库删除；完整历史文件见提交 `672452f`。0.9 起截图改为 `artifacts/screenshots/` 本地产物，不再入库。

- 工程目录：`ZhutianSystem_v0.6.0_source`（0.7 B 工程直接升级，未重建项目、未更换引擎/语言）
- 引擎：Godot 4.8 stable（Windows x64，无 C#/.NET）
- 存档版本：`SAVE_VERSION = 7`，兼容读取 v1–v6 并写回 v7
- 自动化测试：`test_runner.gd` 939/939、`test_mvp06.gd` 154/154、`test_mvp07.gd` 105/105、`test_mvp08.gd` 147/147（全部通过）
- 验收截图：18 个真实场景 × 2 分辨率（1280×720 与 1920×1080），原位于 `screenshots/720p_mvp08_*.png` 与 `screenshots/1080p_mvp08_*.png`；现已删除，历史见 `672452f`

---

## 一、交付范围与保留项

### 1. 0.8 新增内容

| 模块 | 实现 |
| --- | --- |
| 宿主飞升 | 资格评估、邀请与宿主自主决定、接引仪式、原世界冻结、系统解绑、任务/预留安全处理、赠礼与携带、幂等结算 |
| 飞升者管理 | `AscendedCharacter` 完整快照（身份/原世界/评级/属性/记忆/关系/目标/立绘/污染/护命/装备/位置/态度/伤情） |
| 飞升剧情 | 邀请、告别、登神长阶、初见主神、系统起源、结识先飞升者；全部由真实记忆/关系/污染/世界数据拼装 |
| 神庭编队 | 前卫/中卫/后卫 3 席、均衡/突击/守护/自由 4 阵型、三才合阵/同心阵列组合、编队战斗快照 |
| 神庭演武场 | 只读模拟战（真实 `CombatSimulation`），不写入生命/伤情/护命/装备/历史，仅保留最近 10 份战报 |
| 超品道具 | 8 件原创道具、单一归属、获取渠道幂等、装备/卸下/结界嵌槽、流转历史、存档一致性修复 |
| 战斗扩展 | 穿透、破魔、友方护盾、周期雷击、毒强化与蔓延、回生莲、结界减伤、目标权重 AI、波次与防守目标 |
| 天外之魔入侵 | 3 场战役状态机（locked→warning→preparation→in_progress→victory/defeat→recovery）、结界耐久与修复、失败/重试 |
| 故人归来 | 堕魔宿主作为特殊 Boss 参战，战前真实记忆剧情，战后按真实状态结算（击败/封印/净化/逃脱），不删除人物 |
| 建筑与视觉 | 飞升台、神庭宝库、神庭演武场、神域结界（像素贴图、解锁链、面板、特殊按钮、建造动画） |
| 主世界飞升者层 | `AscendedOverlay` 真实绘制飞升者，可点击打开档案；`AscensionRitual` 接引演出层 |
| 主线 | 23 步（原 10 步 + 0.8 的 13 步），全部由真实状态推导 |
| 存档 | v7 新段 `ascension` / `equipment` / `invasion`，含进行中防守战斗原始状态；v1–v6 迁移保留原始 `.vN.bak.json` |

### 2. 0.6/0.7 保留项（未删除、未替换）

- 0.6 像素 UI：`ui/pixel_theme.gd`、`assets/ui/`、`assets/fonts/`、`project.godot` 最近邻采样。
- 人物立绘：`scripts/ui/portrait_view.gd`、`portrait_composer.gd`、`assets/portraits/`；新面板与飞升仪式、飞升者世界层、战斗面板均复用该立绘管线。
- 建筑视觉：`scripts/buildings/building_view.gd`、`data/buildings.json` 的 `visual_ref`、`assets/buildings/`；4 座新建筑全部使用同一 `BuildingView` 管线。
- 0.7 系统：星级/模板、污染与净化、人物腐化、竞争、原创剧情、神器、情报隔离、终局等全部保留；既有测试未删除，仅将断言中的存档版本号与主线步数更新到 0.8 的真实值。
- `export_presets.cfg` 未改动；未重建 Godot 项目、未迁移引擎、未改动 0.6/0.7 备份目录。

---

## 二、数据流

```
主世界 TickManager.tick
  ├─ AscensionManager.on_main_tick()  → _main_tick++ / 伤病恢复 / 状态信号
  ├─ InvasionManager.on_main_tick()   → _main_tick++ / defeat→recovery / 刷新战役触发
  └─ 原有系统（建筑产出、研发、世界模拟、竞争、污染…）

WorldManager / SystemManager / QuestManager（真实世界、系统、任务、预留信仰）
  │  evaluate_host(world_id, host_id)
  ▼
AscensionManager._check_eligibility()
  - 宿主存活且未飞升 / 是玩家宿主 / 世界已连接未崩溃
  - 系统绑定有效且处于 deployed
  - 未完全堕魔 / 不在未结算战斗
  - 达到世界最高境界且圆满
  - 完成重要人生目标，或满足合法替代目标（突破≥1 / 声望≥15 / 世界信仰贡献≥5）
  → world.ascension_state.qualified_ids/ranks、host.ascension_eligible/rank、通知记忆/历史/主事件（仅一次）

invite_host()
  - 确定性 RNG（世界种子+人物+邀请次数+salt）
  - 信任、感激（真实帮助/净化/任务记录）、疑虑（高风险/拒绝建议）、抱负、牵挂（关系阈值）→ 接受/暂缓/婉拒
  - 写入 _candidates、_invitations、宿主 personal_history、飞升纪事（invitation_*）

confirm_ascension()
  - 结算 ID：ascend:<world_id>:<character_id>（重复调用返回 already_granted）
  - AscendedCharacter.create_from_host()（保留真实人物、记忆、关系、目标、系统词条、护命次数、立绘）
  - host.ascended=true / 行动冻结 / 系统解绑并写 bind_history / QuestManager.handle_host_ascension()
  - TreasureManager.grant_host_gift()（事件键 host_gift:ascension_gift:<world>:<char>）
  - 可选 carry_items → TreasureManager.grant_ascension_carry() 自动装备给飞升者
  - 写入 world.ascension_state.ascended_ids、主事件 ascension_complete、世界事件 host_ascended
  - 发出 ascension_completed → InvasionManager.on_ascension_completed() → 首次飞升解锁虚空斥候预警
```

### 战斗数据流（扩展后仍为同一套 `CombatSimulation`）

```
World/InvasionManager 参与者字典
  → CombatSimulation.setup() 识别 _custom 参与者 → CombatantState.from_custom()
     - 合并 EquipmentManager.get_equipment_bundle_for(owner) / get_barrier_bundle()
     - 应用攻击/防御倍率、穿透、破魔、毒倍率、暴露倍率、回生莲、触发列表
     - 固定位置（结界/编队）与目标权重
  → 波次：wave 0 在 setup 生成，其余按 delay 在 _update_waves() 生成
  → step():
      冷却/状态 → AI 选目标（权重：距离/低血/高蓝/法系/威胁/前卫/结界/粘性）
      → 技能/普攻（投射物穿透、普攻穿透、多目标、友方护盾、毒蔓延）
      → 装备触发（开局护盾、间隔护盾/雷击）
      → 波次更新 → 结束条件（defend_barrier：结界毁/防线清空/波次清空/超时）
  → settle_active_battle()：结算 ID inv_settle:<battle_id>，只结算一次
```

---

## 三、装备（超品道具）归属规则

- 8 件道具：斩星剑、镇岳鼎、九霄雷印、万毒珠、回生莲、破魔弓、星河阵盘、长明灯（`data/equipment.json`，全部为原创名称与描述）。
- 每件道具只有一个 `location`：`treasury`（宝库）/ `equipped`（装备给某飞升者）/ `barrier`（嵌入结界）/ `carried`（携带）。
- 装备/卸下/嵌入/移出都记录 `history`（acquired / equipped / unequipped / installed_barrier / removed_from_barrier）。
- 获取幂等：`EquipmentManager.grant_instance()` 以 `acquisition_event_id` 去重；重复事件返回 `already_granted` 与既有实例，不新增、不重复计入。
- 6 条获取渠道：顶级秘境、污染强者战利品、世界净化奖励、特殊世界事件、飞升携带、宿主赠礼；宿主飞升赠礼每个宿主仅一次。
- 结界嵌槽上限 2，仅 `barrier_socket_allowed=true`（星河阵盘、长明灯）可嵌入；结界效果只由 `passive_effects` 结算一次（修复了被动与触发同源重复乘算的问题）。
- 读档一致性修复：`equipped` 但无持有者的道具回到宝库；非法位置回到宝库；`barrier` 强制归属结界。

---

## 四、战斗扩展说明

| 扩展 | 位置 | 行为 |
| --- | --- | --- |
| 自定义参与者 | `combatant_state.gd` `from_custom` | 结界/飞升者/恶魔/训练假人标记、固定位置、装备 bundle、目标权重、护命配置 |
| 伤害减免 | `damage_resolver.gd` | 护盾吸收之后、扣血之前按 `damage_reduction` 折算（结界、前卫） |
| 破魔 | `damage_resolver.gd` | 对 `is_demon` 或带 `demon` 标签目标乘 `1 + demon_damage_bonus`，事件记录 `demon_bonus_applied` |
| 保命顺序 | `damage_resolver.gd` `_apply_hp_loss` | 致命伤：回生莲（35% 复活，禁用本场护命）→ 系统护命（1 血撤离）→ 死亡；两者互斥 |
| 普攻穿透 | `combat_simulation.gd` `perform_basic_attack` | 斩星剑：对附近额外 1 名敌人追加 60% 伤害 |
| 投射物穿透 | `combat_simulation.gd` `_projectile_skill_for` | 装备 `projectile_pierce` 叠加到技能 `pierce` |
| 友方护盾 | `_apply_equipment_ally_shield` | 镇岳鼎开局与每 12 秒为自身与友方施加护盾（不含结界） |
| 周期雷击 | `_trigger_periodic_lightning` | 九霄雷印每 4.5 秒对最近敌人及 90 范围造成伤害并眩晕 0.35 秒 |
| 毒强化与蔓延 | `_apply_skill_hit` / `_spread_poison` | 万毒珠：毒持续 ×1.25、DoT ×1.15，命中后向 140 范围另一敌人蔓延 |
| 魔气暴露 | `_apply_skill_hit` | `corruption_on_hit × corruption_exposure_multiplier`；长明灯嵌入结界后全队暴露 ×0.5 |
| 波次与防守目标 | `_spawn_wave_internal` / `_update_waves` / `_check_end_condition` | 波次延迟生成；结界毁→barrier_destroyed；防线全灭→defenders_wiped；波次清空→waves_cleared；超时→timeout |
| 目标权重 AI | `combat_ai.gd` `_select_target` | 距离、低血、高蓝、法系、威胁、前卫、结界权重、`prefer_barrier`、当前目标粘性、guard 角色、假人 |
| 技能 | `data/combat.json` | 新增 `void_slash`、`spirit_drain`、`rift_charge`、`iron_bash`、`demon_bulwark`、`overlord_cleave`、`overlord_roar`、`overlord_phase`（阶段切换追加技能） |

---

## 五、入侵状态机

```
locked ──(触发满足)──▶ warning ──(玩家进入备战)──▶ preparation ──(开始防守)──▶ in_progress
                          ▲                                                     │
                          │                                              真实战斗结算
                          │                                      ┌──────────────┴──────────────┐
                          │                                      ▼                             ▼
                          │                                  victory                        defeat
                          │                               (首通奖励一次)                (记录失败原因/战报)
                          │                                      │                             │
                          │                              刷新后续触发                   tick 或确认
                          │                                      │                             ▼
                          └──────────────────────────────────────┘                        recovery ──(修复并重试)──▶ preparation/in_progress
```

- 触发条件：
  - `void_scout`：首次宿主飞升完成（`AscensionManager.get_all_ascended().size() >= 1`）。
  - `black_tide`：`void_scout` 胜利 + 主线步骤 `repel_void_scout` 已完成。
  - `demon_overlord`：`black_tide` 胜利 + 主线步骤 `complete_second_defense` 已完成 + 已发现世界数 ≥ 2。
- 结界：3 段 × (140 + 45×(建筑等级−1)) 耐久，可嵌入 2 件道具改变耐久/承伤/魔气暴露；`repair_barrier()` 修复；失败后 `repair_and_retry()` 修复并重新挑战。
- 防守失败处理：结界受损保留；参战飞升者负伤（不永久死亡），进入恢复；失败原因区分结界被击破 / 防线全灭 / 超时 / 僵持。
- 胜利处理：战役 `victory`（终态，不可重打）；首通奖励只发一次；写入 `invasion_victory` 主事件；刷新后续战役触发与主线。
- 结算幂等：`_settlement_ids[battle_id]` 与 `inv_settle:<battle_id>`；重复调用不会二次发奖。
- 回放：仅保留最近 10 场完整回放记录，`defense_results` 与战役历史不删除。
- 玩家只能观看：`BattlePanel.open_invasion_battle()` 为观战模式，禁用玩家操控；`_skip_battle()` 仅以相同固定步长快进到结束再走正式结算。

---

## 六、存档 v7 与迁移

- `SAVE_VERSION = 7`；根节点新增：
  - `ascension`：`main_tick`、候选记录、通知集合、飞升者字典与顺序、邀请、飞升纪事、结算 ID、编队、演武战报、首次飞升标记、待领取赠礼。
  - `equipment`：实例字典、已领取事件键、序号。
  - `invasion`：战役状态、结界、进行中战斗原始状态（`CombatSimulation.serialize_state()`）与元数据、结算 ID、日志、故人归来记录、回放记录。
- 写入：`SaveManager._collect_state()` 写入三段；`new_game()` 重置 `EquipmentManager` / `AscensionManager` / `InvasionManager`。
- 读取：`_parse_state_v7()` 先复用 `_parse_state_v6()`，再解析三段；读档后恢复飞升者、装备、入侵、进行中防守战斗，并刷新资格与战役触发。
- 旧版迁移：v1–v6 均通过原有解析路径读取后写回 v7，旧文件保留 `.vN.bak.json` 原始备份；旧存档没有 0.8 数据时使用安全默认值（无飞升者、无道具、战役 locked、结界满耐久）。
- 进行中防守战斗读档：恢复 `CombatSimulation.from_state()`，时间/步数/波次/装备触发状态不重置，读档后可继续推进并正常结算。
- 存档文本不包含任何 AI 密钥/配置（测试检查 `api_key`、`OPENAI_API_KEY`、`sk-` 均为空）。

---

## 七、主世界与 UI

- 4 座新建筑（`data/buildings.json`，分类「飞升」）：
  - 飞升台 2×2（主神殿 Lv.2 解锁，Lv.1 容量 3，每级 +1）
  - 神庭宝库 2×2（飞升台 Lv.1 解锁）
  - 神庭演武场 3×3（飞升台 Lv.1 解锁）
  - 神域结界 2×2（演武场 Lv.1 解锁）
- 像素贴图：`assets/buildings/{ascension_platform,celestial_treasury,training_arena,divine_barrier}.png`，由 `BuildingView` 加载并带待机特效；`visual_ref` 与导出预设保持原机制。
- 面板（`ui/world_panels.gd`，全部使用 `PixelTheme`）：飞升台、飞升者名录（筛选/排序）、飞升者档案（属性/继承/装备/人生记忆/污染历史）、神庭宝库、神庭演武场、神域结界、飞升纪事；右侧建筑详情对 4 座新建筑显示对应特殊按钮。
- 接引仪式层：`scripts/ui/ascension_ritual.gd`（`scenes/main.tscn` 中 `UI/AscensionRitual`），显示真实立绘、评级、来源、赠礼与剧情。
- 飞升者世界层：`scripts/world/ascended_overlay.gd`（`scenes/world/main_world.tscn` 中 `World/AscendedOverlay`），按真实飞升者位置绘制并支持点击打开档案。
- 战斗观战：顶部 HUD 显示结界耐久与波次进度；`battle_view.gd` 绘制结界、恶魔与飞升者；结算面板标题「神域防守结果」，显示结界/飞升者状态与故人归来结算，禁用回放按钮。

---

## 八、命令与验证结果

### 自动化测试

```powershell
$g = 'C:\Users\admin\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe'
& $g --headless --fixed-fps 60 --path . --script res://tests/test_runner.gd
& $g --headless --fixed-fps 60 --path . --script res://tests/test_mvp06.gd
& $g --headless --fixed-fps 60 --path . --script res://tests/test_mvp07.gd
& $g --headless --fixed-fps 60 --path . --script res://tests/test_mvp08.gd
```

| 测试 | 结果 |
| --- | --- |
| `test_runner.gd`（0.1–0.5 基础与回归） | 939 / 939 通过 |
| `test_mvp06.gd`（竞争/实时战斗/回放/UI） | 154 / 154 通过 |
| `test_mvp07.gd`（星级/污染/剧情/神器/情报） | 105 / 105 通过 |
| `test_mvp08.gd`（0.8 全部功能） | 147 / 147 通过 |

`test_mvp08.gd` 覆盖：配置与像素资产、资格评估（含反例）、邀请决定/冷却/尊重选择、接引与幂等、任务与预留退回、赠礼、剧情阶段、三位飞升者与组合阵型、只读演武场、伤病恢复、装备单一归属/嵌槽/8 件效果/6 渠道幂等、战斗扩展（穿透/破魔/护盾/雷击/毒蔓延/回生莲与护命顺序/减伤/目标权重）、入侵状态机/波次/失败恢复重试/三战役/奖励幂等、故人归来（规则/替换 Boss/剧情/结算）、23 步主线、7 个新面板/特殊按钮/仪式/世界层点击、存档 v7 往返与进行中战斗恢复、v1–v6 迁移与继续游玩、AI 关闭、飞升者脱离原世界模拟、性能冒烟。

### 批量模拟与性能

```powershell
& $g --headless --fixed-fps 60 --path . --script res://tests/batch_mvp08_balance.gd
```

输出：`tests/mvp08_balance_report.json`（真实 `CombatSimulation`，种子基数 20261223）。本次结果摘要：

| 项目 | 结果 |
| --- | --- |
| 评级 1v1（200 场/评级） | A/S/SS/SSR/UR 胜率均 100%，平均用时 2.69 / 2.54 / 2.31 / 2.26 / 2.05 秒 |
| 虚空斥候 1000 场（1 名 A 级 + 结界） | 胜率 100%，平均 8.47 秒，178 场/秒（5607ms / 1000 场） |
| 黑潮来袭 300 场（3 名 A 级 + 结界） | 突击 98.0%（结界余 243）、均衡 94.7%（218）、守护 93.3%（236）、自由 92.0%（212） |
| 装备对比 100 场（2 名 A 级 + 结界 vs 黑潮，基准胜率 4%） | 镇岳鼎 36%、破魔弓 12%、九霄雷印 9%、斩星剑 6%、星河阵盘 4%（结界余 448 vs 291）、回生莲 4%、长明灯 4%、万毒珠 4% |
| 触发与护命 100 场（3 名 A 级 + 回生莲/护命/镇岳鼎/九霄雷印/破魔弓 vs 天魔统领） | 胜率 98%，镇岳护盾触发 297 次，九霄雷击 225 次，回生莲 0 次（无致命伤） |
| 存档 v7 示例体积 | 约 3144 字节（3 名飞升者 × 20 条记忆 + 5 条重要记忆 + 新段示例） |
| 完整批量脚本耗时 | 约 73 秒（含 1000 场虚空斥候 + 1200 场阵型 + 900 场装备 + 100 场天魔统领） |

说明：虚空斥候定位为首次飞升后的入门战役，1 名 A 级飞升者可稳定通过；黑潮按约 3 名 A 级设计，2 名 A 级时装备差异明显；天魔统领需要 3 名成建制飞升者与装备/护盾支撑。

### 截图

```powershell
$env:SHOT_RES = "1280x720"
& $g --path . --script res://tests/screenshot_runner_08.gd --fixed-fps 60
$env:SHOT_RES = "1920x1080"
& $g --path . --script res://tests/screenshot_runner_08.gd --fixed-fps 60
```

18 个场景（双分辨率各 18 张，共 36 张）：主世界新建筑、飞升台、飞升邀请剧情、接引仪式、飞升者名录、飞升者档案、飞升者世界层、神庭宝库、演武场编队、演武场模拟战报、神域结界、飞升纪事、宝库建筑详情、虚空斥候防守战斗、虚空斥候防守结果、故人归来剧情卡、天魔统领战斗（故人归来 Boss 参战）、天魔统领防守结果。截图均由真实主场景与真实数据驱动。

### 静态检查

对全部新增/修改脚本执行 `--headless --path . --check-only --script res://...`，均无解析错误。

---

## 九、已知问题与后续建议

1. **难度曲线**：虚空斥候 1 名 A 级胜率 100%（入门定位）；黑潮 3 名 A 级约 92–98%，2 名 A 级仅约 4%（装备镇岳鼎可到 36%）。如需更平滑的中期曲线，可在后续版本为 2–3 名飞升者增加等级/训练成长，或微调黑潮波次数量。
2. **批量触发样本**：回生莲/护命在 100 场天魔统领样本中未触发致命伤（3 名 A 级 + 护盾阵容胜率 98%），触发次数为 0 是真实结果而非未接入；单元测试已覆盖致命伤触发顺序与互斥规则。
3. **结界战斗面板头像**：结界作为特殊参战单位在右侧详情中沿用通用人物立绘占位，后续可替换为结界像素图标。
4. **故人归来 Boss 站位**：截图 17 中 Boss 随第 2 波在右侧刷出，可能被右侧详情面板部分遮挡；逻辑与结算正常（结算面板与日志可见其技能、狂暴与结局）。
5. **旧版 v1/v2 存档**：历史格式不包含已连接世界段，迁移后世界列表按原逻辑为空（测试已按版本区分预期）；v3–v6 迁移保留世界/宿主/任务/事件。
6. **装备数量限制**：当前一名飞升者可装备多件超品道具（未限制槽位数），与任务书的「单一归属」不冲突；如需更严格 Build 取舍，可在后续版本增加装备槽上限。
7. **备份与清理**：0.6 原始备份（`%LOCALAPPDATA%\Temp\ZhutianSystem_v0.6.0_source_backup`）与 0.7 独立备份（`Desktop\ZhutianSystem_v0.7.0_source_backup`）未做任何修改；临时精灵生成脚本已删除；测试存档位于 `user://`，未写入工程目录。
