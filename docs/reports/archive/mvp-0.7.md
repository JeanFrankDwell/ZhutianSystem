# 《诸天系统供应商》MVP 0.7 交付报告

> 截图说明：本文引用的 `screenshots/` 已从当前版本库删除；完整历史文件见提交 `672452f`。0.9 起截图改为 `artifacts/screenshots/` 本地产物，不再入库。

> 本包为 `ZhutianSystem_v0.6.0_source`（0.6 像素风新 UI + 人物立绘 + 建筑像素立绘）升级到 MVP 0.7 的版本：完整合入 0.7 玩法/数据/UI，并保留 0.6 的像素主题、模块化立绘、建筑贴图及全部素材。合并后的 0.7 面板（神器收藏、世界情报、污染面板、世界终局、3 候选列表）均使用像素主题；宿主选择、世界观察、人物档案、系统通讯与战斗观战均显示人物立绘。
>
> 交付范围：世界星级 1–5★、三大原创模板、世界竞争/天魔污染独立状态、污染传播与净化、人物腐化与真实战斗联动、NPC/势力自主抗污染、竞争宿主污染联动事件、《师门魔影》原创剧情、宿主腐化与堕魔、世界终局与崩溃归档、固定神器（圣天眼/诸天镜）、三层 UI 与情报隔离、存档 v6 与 v1–v5 兼容、批量统计与实机截图。
> 所有数据来自真实模拟与真实 UI；未写死结果，未伪造截图，未引入未授权 IP，未新增外部 AI 调用。

---

## 1. 交付结论与里程碑

| 里程碑 | 内容 | 状态 |
|---|---|---|
| M7.0 | 10 项预审查、批量战斗/护命/交叉矩阵、性能复核 | 完成 |
| M7.1 | 1–5★ 世界星级、观测台星级上限、飞升资格/评级记录、6★ 扩展接口 | 完成 |
| M7.2 | 青云界 / 苍玄界 / 赤渊界三原创模板与独立状态 | 完成 |
| M7.3 | 圣天眼 / 诸天镜神器、唯一奖励、收集 UI、3 候选抽取 | 完成 |
| M7.4 | 污染模块、传播节律、封印/净化、污染面板、地图标记 | 完成 |
| M7.5 | 人物腐化状态、身份保留、战斗四效果、腐化战斗表现 | 完成 |
| M7.6 | NPC/势力自主抗污染、竞争+污染 ≥9 联动事件（实现 10 种） | 完成 |
| M7.7 | 《师门魔影》四幕六选择、宿主堕魔、世界/宿主终局、崩溃归档与预留退款 | 完成 |
| M7.8 | 存档 v6、v5 旧档迁移、AI 关闭全流程、批量统计、双分辨率截图、全量回归 | 完成 |

自动化测试（真实 Godot 4.8 无头运行）：
- 既有回归：`tests/test_runner.gd` **939 / 939 通过**；`tests/test_mvp06.gd` **154 / 154 通过**（保留 1093 项）
- 新增 0.7 测试：`tests/test_mvp07.gd` **105 / 105 通过**（要求 ≥35）
- 工程导入/解析：`--headless --import --quit` 无脚本解析错误

---

## 2. 预审查 10 项结论（M7.0）

1. **平均战斗时长 5.78s 的来源**：是真实模拟 + 1× 观战回放时长，不是 CPU 卡顿。0.7 当前 1000 场批测：模拟总耗时 3.65s（约 274 场/秒），单场平均时长 4.86s、P95 7.95s。未在 0.7 调整流派平衡。
2. **四流派交叉胜率矩阵**：`tests/battle_balance_report.json` 增加 `cross_matrix`，覆盖 4 流派全部 12 个有序对位；对位明细修复：`avg_duration` 在写文件前完成均值归一（此前写在文件之后导致报告里出现总时长）。
3. **批量战斗装配护命词条**：`tests/batch_battle.gd --life-guard` 为全体参战人物挂载带真实 `life_guard` 词条的系统并激活护命；1000 场结果写入 `tests/battle_balance_report_life_guard.json`。见第 7 节。
4. **短战斗观看体验**：战斗面板已有 1×/2×/4×、暂停、跳过、自动观战、镜头跟随、战前信息、结果与只读回放；P95 7.95s 在可接受范围，未改规则。
5. **峰值内存增长原因**：主要来自世界人物、事件历史、三层记忆与战斗记录（预览/归档/回放快照）随世界数与人物数线性增长；0.7 未通过删除历史换性能。10 世界×1000 NPC 压力场景（预审查）峰值约 3360.7MB、存档约 106.84MB；0.7 污染索引只维护区域/被污染人物/来源/队列，不做全量扫描。
6. **10 世界×1000 NPC 性能**：预审查数据为平均全局 tick 328.66ms、P95 474.48ms、约 30.43 世界日/秒；0.7 新增污染性能对比见第 8 节（10 世界×100 NPC×30 天，污染额外开销约 1.06×）。
7. **世界生成是否仍只 1★**：不再只 1★。探索星级由观测台等级（`BuildingManager.get_max_world_star()`）决定 1–5★；拥有诸天镜时 3 候选均满足当前观测台上限。见第 3 节 10000 次抽取统计。
8. **竞争宿主保留目标/系统任务/历史**：保持。竞争宿主使用真实人物扩展、独立系统与供应商；测试与回归覆盖目标、系统任务、人生事件/关系/记忆保留。
9. **竞争宿主任务奖励不计入玩家信仰**：保持。竞争宿主/供应商系统结算不增加玩家信仰与玩家任务结算。
10. **战中存档/读档、回放、后台结算一致性**：保持。v6 存档保存 `active_battle` 原始模拟状态并重新锁定参战者；读档后可续战；回放只读不重新发奖；批量确定性抽检 20/20 一致。

---

## 3. 世界星级与配置（M7.1）

配置：`data/world_stars.json`；代码：`scripts/world/star_config.gd`。

| 星级 | 境界上限 | 飞升评级 | 信仰倍率 | 资源倍率 | 初始境界分布 | 势力强度范围 | 竞争宿主强度范围 | 污染强度 | 抽取 |
|---|---|---|---|---|---|---|---|---|---|
| 1★ | 元婴 | A | 1.0 | 1.0 | [0.55,0.28,0.13,0.04] | 0.65–0.95 | 0.65–0.95 | 1.0 | 观测台 Lv1 可探索，基础 `draw_weight=100` |
| 2★ | 化神 | S | 1.5 | 1.2 | [0.36,0.28,0.20,0.12,0.04] | 0.80–1.10 | 0.80–1.10 | 1.25 | Lv2 及以上 |
| 3★ | 合体 | SS | 2.2 | 1.5 | [0.24,0.26,0.24,0.16,0.08,0.02] | 1.00–1.35 | 1.00–1.35 | 1.55 | Lv3 及以上 |
| 4★ | 大乘 | SSR | 3.5 | 1.9 | [0.14,0.20,0.24,0.22,0.12,0.06,0.02] | 1.20–1.60 | 1.20–1.60 | 1.90 | Lv4 及以上 |
| 5★ | 渡劫 | UR | 5.0 | 2.4 | [0.08,0.14,0.20,0.24,0.18,0.10,0.05,0.01] | 1.50–2.00 | 1.50–2.00 | 2.30 | Lv5 及以上 |
| 6★ | 渡劫（预留） | UR | 8.0 | 3.0 | [0.05,0.10,0.15,0.22,0.22,0.16,0.10] | 2.00–2.80 | 2.00–2.80 | 3.00 | `enabled=false`，`draw_chance=0.0`，恒不抽取 |

- 星级在生成时固定写入世界 `stars / star_config_id / world_flags`，后续不可变。
- 星等字段：`stars / realm_limit / ascension_rank / faith_multiplier / resource_multiplier / initial_realm_distribution / faction_strength_range / rival_host_strength_range / corruption_strength / special_item_pool`。
- 飞升：`WorldSimulation.apply_cultivation` 受 `world.get_realm_limit()` 限制，达到上限时只记录 `ascension_state{qualified_ids, ranks, updated_day}`，不执行真正飞升（0.8 范围）。
- 6★：配置、`star_config_id=star_6`、预留下载结构与接口在位；禁用且概率恒 0。

---

## 4. 三大原创模板与独立世界状态（M7.2）

`data/worlds.json` 三个原创模板（每模板 5 区域，按类型原型 `sect/town/village/cultivation_area/secret_realm` 生成，并向旧测试兼容别名解析）：

| 模板 | 区域与规则特色 | 事件池 | 状态支持 |
|---|---|---|---|
| 青云界 `qingyun_world` | 宗门考核、师徒关系、秘境资源 | 宗门/师徒/秘境/资源类事件模板 | 正常 / 竞争 / 污染 / 同时 |
| 苍玄界 `cangxuan_world` | 多方势力灵井、领地、贸易、竞争、结盟、背叛 | 势力/灵井/贸易/联盟/竞争类事件模板 | 正常 / 竞争 / 污染 / 同时 |
| 赤渊界 `chiyuan_world` | 天魔裂隙、灯塔、危险探索、魔染与净化 | 裂隙/灯塔/探索/污染/净化类事件模板 | 正常 / 竞争 / 污染 / 同时 |

- 模板与星级、世界状态相互独立；模板按发现顺序轮换（不消耗探索 RNG，旧种子/旧测试首世界模板保持兼容）。
- 世界真实状态：`world_flags{system_competition, demon_corruption, world_disaster}`；`world_disaster` 由污染阶段派生，不是独立标签。
- 竞争 30% 与污染 20% 独立判定（`WorldGenerator.roll_competition_world / roll_corruption_world`），理论四态 56/24/14/6；真实状态与玩家可见情报分离，`IntelManager` 负责无圣天眼/有圣天眼的信息差，未知情报在 UI/提示/debug 字段均不泄露。

### 10000 次世界抽取概率统计（真实 `WorldManager.explore_world`）

| 模式 | 世界数 | 1★ | 2★ | 3★ | 4★ | 5★ | 6★ | normal | competition | corruption | both | 模板分布（青云/苍玄/赤渊） |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 普通探索（观测台 Lv1–5 平均轮换，10000 次） | 10000 | 2000 | 2000 | 2000 | 2000 | 2000 | 0 | 5606 (56.06%) | 2361 (23.61%) | 1457 (14.57%) | 576 (5.76%) | 3334 / 3333 / 3333 |
| 诸天镜探索（每次 3 候选，3334 次探索） | 10002 | 1329 | 1329 | 1354 | 1331 | 4659 | 0 | 5592 (55.91%) | 2421 (24.21%) | 1343 (13.43%) | 646 (6.46%) | 3334 / 3334 / 3334 |

- 报告：`tests/world_draw_stats_plain.json`、`tests/world_draw_stats_mirror.json`。
- 普通探索星级严格等于当前观测台上限（1★ 视野只能发现 1★）；诸天镜时首候选固定为上限星级、其余 2 个在 1..当前上限随机，故 5★ 观测台下 5★ 占比更高，且 3 候选来自不同模板。
- 6★ 抽取数 0，配置抽取概率 0.0。

---

## 5. 污染传播、人物腐化与战斗联动（M7.4–M7.5）

### 5.1 污染模块
- 代码：`scripts/world/corruption_manager.gd`、`corruption_source.gd`、`region_corruption.gd`、`character_corruption.gd`、`corruption_event_manager.gd`、`corruption_story.gd`。
- 配置：`data/corruption.json`（概率、tick 间隔、来源定义、世界/人物阶段阈值、宿主/剧情/事件/自主抵抗/战斗参数）。
- 世界污染状态：`corruption_value` 0–100、阶段（0 正常，1–19 渗透，20–49 侵蚀，50–79 扩散，80–99 灾变，100 沦陷）、`active_sources / sealed_sources / corrupted_regions / corrupted_characters / purification_progress / resistance_strength / last_update_day / crisis_state / world_outcome`、`change_log / settled_event_ids / rng_state / endings_history / rescue_interface / archive_snapshot`。
- 来源字段：`source_id / source_type / region_id / strength / active / sealed / purification_requirements / next_update_day`。
- 传播规则（每 10 世界日 tick）：活跃来源按 `base_growth × strength × 星级强度` 增长，受单次上限 `max_growth_per_tick × 星级强度` 约束；天魔裂隙封印即时 -12、净化阵每座 -3，抵抗强度提供有限恢复；无活跃来源且存在净化阵/余毒/封印时可逐步恢复；正常世界绝不自动污染且不消耗污染随机数；所有变化记录真实原因与详情；通过区域索引/被污染人物索引/来源列表/调度周期工作，避免全量扫描。

### 5.2 人物腐化
- `CharacterInstance` 新增：`corruption_value / corruption_stage / corruption_source_id / corruption_resistance / consciousness / corrupted_traits / corrupted_skills / original_alignment / purification_state / corruption_history / demon_fallen / system_suspended / host_corruption_refused_advice`。
- 影响行动评分/情绪/态度/敌意/技能/势力忠诚/自控；保留原 `character_id / name / faction_id / personality / personality_traits / relationships / personal_history / memories`；不删除替换为怪物；支持净化/封印/压制/完全堕落；净化后保留历史与记忆。

### 5.3 战斗联动（复用原战斗引擎，未新增第二套引擎）
- 4 个真实效果：
  1. **魔气侵蚀**：`demon_qi_strike` 投射物命中叠加 `demon_qi` 状态并累积 `corruption_exposure`，DoT 持续伤害与暴露增长；战后按暴露阈值回写真实人物污染。
  2. **魔化狂暴**：`demon_berserk` 被动，生命低于阈值一次性触发攻击提升/防御下降并写状态与日志。
  3. **污染领域**：`demon_domain` 区域先显示危险预警（`danger_warning / warning_color`），再持续伤害与叠加魔气。
  4. **天魔附体**：`demon_possession` 每场一次阶段变化，追加魔气技能并提升攻击。
- 玩家仅观战不能操作；战斗浮字/日志/状态图标/紫色黑魔气领域与危险预警接入 `battle_view.gd / battle_panel.gd`；护命词条战前预留与自动触发逻辑保持不变。

---

## 6. NPC 自主抗污染、竞争联动与剧情/终局（M7.6–M7.7）

- 自主抵抗动作：发现/调查/撤离/搜集净化资源/救治被侵蚀者/封印危险秘境/联合势力/讨伐被侵蚀强者/放弃污染领地/建立净化阵/倒向天魔等，由性格、关系、风险、目标、势力利益驱动，后台持续执行并写 `response_log` 与真实 `corruption_auto_response` 事件。
- 污染 × 竞争宿主联动：`CorruptionEventManager.EVENT_TYPES` 共 10 种（≥9）：双方发现来源、争夺唯一净化物、前敌临时合作、竞争者请求玩家宿主帮助、竞争者被污染、被侵蚀强者袭击多名宿主、竞争者隐瞒污染、联合净化、危机背叛、撤离协助；真实结果（合作/交易/拒绝/背叛/战斗/逃离/死亡/净化成功）写入关系、物品、战斗与事件历史。
- 原创剧情《师门魔影》：触发要求真实师徒关系、师父存活、师父区域存在活跃污染源、师父污染达阈值；四幕（师父失踪 → 宗门异常 → 发现师父被腐化 → 宿主自主选择）；六种合法选择（寻净化物/求助宗门/尝试封印/与师父战斗/放弃/请求其他宿主帮助）；结果包括师父获救/部分净化/被封印/陨落，宿主受伤/陨落/污染加深，竞争者成为盟友；无合法师徒关系时触发兜底污染事件；战斗使用真实战斗模拟；AI 叙事只基于已发生事实（默认关闭 AI）。
- 宿主腐化/堕魔：高危警告、行为偏差、拒绝主神建议、净化任务；完全堕魔进入失控状态，暂停正常系统任务奖励，保留人物/记忆/系统绑定历史，提供后续解救/净化扩展接口与敌方角色接口准备（0.7 不实现堕魔宿主进攻主世界或神战）。
- 世界终局：成功净化 / 暂时封印 / 成功撤离 / 世界崩溃 / 联合抵抗；宿主结局独立（获救/被封印/战死/堕魔/受污染）。世界崩溃：停止正常收益与污染 tick、未完成任务按规则失败并退回预留资源、归档最终快照、释放投射门名额、保留救援接口，不造成永久软锁。

---

## 7. 神器、情报与 UI（M7.3）

- 固定神器：`data/artifacts.json` 仅实现 `heavenly_eye`（圣天眼）与 `heavenly_mirror`（诸天镜）；其余 6 件在 `future_artifacts` 预留；无等级/品质/随机词条/复制/分解/强化/觉醒；运行态 `owned / acquired_at / acquired_from / acquisition_event_id / reward_id / quest_id`。
- 圣天眼：首次信仰回流完成后开放旧神庭观测遗迹，完成并领取后解锁深层情报；未持有时只显示基础信息/星级/公开修炼概况/有限异常迹象，深层势力、关系、控制区域、强者、污染数值/来源与污染区域全部隔离；情报带 `confidence confirmed/suspected/unknown`、来源与观测日；不展示未来/隐藏目标。
- 诸天镜：成功连接 2 个不同世界并完成遗迹后领取；一次探索生成 3 个固定候选（ID/种子/星级/模板/RNG 固定），只允许连接 1 个，其余关闭；关闭界面/切换/读档不刷新，放弃整轮后方可重新探索；圣天眼对 3 候选全部生效；6★ 抽取概率恒 0；两件神器均使用唯一奖励 ID，重复领取拒绝且不新增历史。
- UI：神器收藏、3 候选卡片（含回看截图）、世界情报面板、世界污染面板、地图污染/裂隙/封印/魔化强者标记、人物腐化档案（污染值/精神/净化/魔化特质/技能/历史/身份保留）、腐化战斗表现、世界终局面板；全部绑定真实模拟数据，未知情报不通过 UI/提示/debug 字段泄露。

---

## 8. 批量模拟与性能结果

### 8.1 100 个污染世界演化统计（真实 WorldSimulation，`tests/batch_corruption_evolution.gd`）
报告：`tests/polluted_world_evolution_stats.json`（180 天）与 `tests/polluted_world_evolution_stats_365d.json`（365 天）。

| 指标 | 180 天（100 世界） | 365 天（100 世界） |
|---|---|---|
| 成功净化 purified | 12 (12.0%) | 17 (17.0%) |
| 联合抵抗 joint_resistance | 20 (20.0%) | 31 (31.0%) |
| 暂时封印 sealed | 14 (14.0%) | 0 (0.0%，封印后余毒继续净化转为成功结局) |
| 世界崩溃 collapsed | 41 (41.0%) | 43 (43.0%) |
| 成功撤离 evacuated | 0 (0.0%，撤离需玩家/系统主动触发，自动演化不主动撤离) | 0 |
| 未终局 unresolved | 13 (13.0%) | 9 (9.0%) |
| 宿主获救 host_saved | 10 | 18 |
| 宿主受污染 host_polluted | 1 | 1 |
| 宿主战死 host_dead | 0 | 0 |
| 宿主堕魔 host_fallen | 0 | 0 |
| 平均终局污染值 | 54.16 | 44.43 |
| 平均事件数/世界 | 550.5 | 550.5 |
| 平均自主抵抗记录/世界 | 35.2 | 57.0 |
| 平均结束日 | 74.9 | 81.5 |

说明：宿主战死/堕魔为真实抽样 0 例（该批自动演化中追踪宿主未走到死亡/完全堕落），对应强制污染/宿主堕魔/剧情死亡路径已有专项自动化测试覆盖；统计未人为填充。

### 8.2 污染对世界模拟性能影响（`tests/batch_corruption_perf.gd`）
主报告：`tests/pollution_perf_report_10x100_30d.json`（10 世界×100 NPC×30 天，共 1000 人物，同种子同模板，竞争配置一致）；补充：`tests/pollution_perf_report.json`（10 世界×20 NPC×180 天，含崩溃提前停止效应）。

| 场景 | 模拟耗时 | 平均世界日 | P95 全局 tick | 事件总数 | 自主抵抗记录 | 存活/人物 | 峰值内存 |
|---|---|---|---|---|---|---|---|
| 基线正常世界（10×100×30d） | 1358ms | 4.5249ms | 74.58ms | 5851 | 0 | 1000/1000 | 126.6MB |
| 污染世界（10×100×30d） | 1438ms | 4.7934ms | 77.69ms | 5913 | 99 | 995/1000 | 172.6MB |
| 开销 | 1.059× | +0.2685ms（1.059×） | +3.11ms | 1.011× | +99 | -5 | +46.0MB |

- 30 天窗口内污染额外模拟开销约 **6%**；180 天窗口中污染世界崩溃/终局后不再继续推进，模拟总耗时反而为基线的 0.833×（结果提前终止，不代表计算更快）。
- 真实主场景、真实 WorldSimulation、AI 关闭规则模式。

---

## 9. 批量战斗、护命与交叉矩阵（M7.0）

脚本：`tests/batch_battle.gd`（真实 `CombatSimulation`，固定步长 0.05s，最大 40s，固定种子；确定性抽检 20 场完全一致；无错误）。

### 9.1 默认 1000 场（`tests/battle_balance_report.json`）
- 结果：victory 787 / retreat 213 / draw 0 / timeout 0；阵亡场次 78.7%，脱离场次 21.3%；平均 4.86s，P95 7.95s；计算耗时 3.65s（约 274 场/秒）。
- 流派：剑修 63.9%、体修 30.8%、法修 36.2%、毒修 69.1%（非平胜率）。
- 交叉矩阵（左侧流派对右侧流派，左胜/右胜/平/均时）：

| 对位 | 场次 | 左胜 | 右胜 | 平 | 均时 |
|---|---|---|---|---|---|
| 剑 vs 体 | 84 | 81 | 3 | 0 | 4.33s |
| 体 vs 剑 | 83 | 36 | 47 | 0 | 5.74s |
| 剑 vs 法 | 84 | 55 | 29 | 0 | 4.82s |
| 法 vs 剑 | 83 | 10 | 73 | 0 | 4.89s |
| 剑 vs 毒 | 84 | 28 | 56 | 0 | 3.95s |
| 毒 vs 剑 | 83 | 47 | 36 | 0 | 4.16s |
| 体 vs 法 | 84 | 52 | 32 | 0 | 6.81s |
| 法 vs 体 | 83 | 27 | 56 | 0 | 6.61s |
| 体 vs 毒 | 83 | 7 | 76 | 0 | 4.54s |
| 毒 vs 体 | 83 | 83 | 0 | 0 | 3.35s |
| 法 vs 毒 | 83 | 49 | 34 | 0 | 4.57s |
| 毒 vs 法 | 83 | 49 | 34 | 0 | 4.60s |

### 9.2 装配护命词条 1000 场（`tests/battle_balance_report_life_guard.json`，`--life-guard`）
- 每名参战人物挂真实 `combat_aux_system` + `life_guard` 词条并在模拟中激活；触发护命 903 场（90.3%）。
- 结果：retreat 1000（100%），阵亡 0；平均 4.68s，P95 7.60s；计算耗时 3.60s；确定性 20/20。
- 流派胜率：剑 63.5%、体 27.8%、法 37.2%、毒 71.5%，与默认矩阵方向一致。
- 说明：1v1 中护命触发即保留 1 点生命并脱离，按既有规则战斗当步结束，因此全部为 retreat；该结果与 0.6 规则一致，未改规则。

---

## 10. 存档 v6 与迁移方案（M7.8）

- `SaveManager.SAVE_VERSION = 6`，严格逐段校验，任意段失败整份不替换；支持 v1–v5 旧档按版本链迁移。
- v6 新增/保存：世界 `star_config_id / ascension_state / intel_state / corruption_state`（污染值、阶段、来源、区域/人物污染、净化阵、变化日志、结算事件 ID、RNG、结局、归档快照、救援接口）、人物腐化全套字段、神器 `owned/history/claimed_rewards/completed_ruins`、候选世界固定数据、候选轮次 `candidate_round`、连接历史 `connection_history`、归档世界、进行中战斗 `active_battle`（原始模拟状态）。
- 迁移原则：v5/v4/v3 旧档只补默认字段；不强制污染正常旧世界；不重生成世界；不修改旧宿主 ID、系统绑定、人物关系、历史与装备；旧档中缺失 `corruption_state` 由运行时默认补全；迁移前保留 `.v5.bak.json` 等原始备份，迁移成功后写回 v6。
- 安全：存档与日志不包含 AI API Key/配置；AI 服务不访问存档。读档后神器/任务/奖励/历史不重复发放，回放不重新结算。

---

## 11. 实际截图（真实图形模式）

脚本：`tests/screenshot_runner_07.gd`（非 headless，真实主场景/UI/渲染）；默认 1280×720，`SHOT_RES=1920x1080` 输出 `1080p_` 前缀 1920×1080 版本。每个分辨率 18 张（共 36 张）：

| 序号 | 内容 | 1280×720 | 1920×1080 |
|---|---|---|---|
| 01 | 1–5★ 世界发现 | `mvp07_01_discovery_1star.png` … `5star.png` | `1080p_mvp07_01_discovery_1star.png` … `5star.png` |
| 02 | 神器收藏 | `mvp07_02_artifact_collection.png` | `1080p_mvp07_02_artifact_collection.png` |
| 03 | 获得圣天眼（已获得/获取历史/唯一奖励） | `mvp07_03_obtain_holy_eye.png` | `1080p_mvp07_03_obtain_holy_eye.png` |
| 04 | 圣天眼势力/世界情报 | `mvp07_04_holy_eye_faction_intel.png` | `1080p_mvp07_04_holy_eye_faction_intel.png` |
| 05 | 获得诸天镜（双神器已获得） | `mvp07_05_obtain_heavenly_mirror.png` | `1080p_mvp07_05_obtain_heavenly_mirror.png` |
| 06/06b | 诸天镜 3 候选抽取（候选 1/3 与候选 2/3、3/3） | `mvp07_06_three_candidate_draw.png`、`mvp07_06b_three_candidate_draw_list.png` | `1080p_mvp07_06_*.png` |
| 07 | 竞争 + 天魔污染共存候选 | `mvp07_07_competition_corruption_coexist.png` | `1080p_mvp07_07_competition_corruption_coexist.png` |
| 08 | 污染世界地图（区域紫色污染/标记） | `mvp07_08_polluted_world_map.png` | `1080p_mvp07_08_polluted_world_map.png` |
| 09 | 人物腐化档案 | `mvp07_09_character_corruption_profile.png` | `1080p_mvp07_09_character_corruption_profile.png` |
| 10 | 被侵蚀强者战斗（危险预警领域/紫黑魔气/状态） | `mvp07_10_corrupted_strong_battle.png` | `1080p_mvp07_10_corrupted_strong_battle.png` |
| 11 | 原创剧情《师门魔影》 | `mvp07_11_story_master_shadow.png` | `1080p_mvp07_11_story_master_shadow.png` |
| 12 | 世界成功净化 | `mvp07_12_world_purified.png` | `1080p_mvp07_12_world_purified.png` |
| 13 | 世界崩溃归档 | `mvp07_13_world_collapse.png` | `1080p_mvp07_13_world_collapse.png` |

截图均由真实操作/真实状态产生，无概念图；截图验证了 720p 与 1080p 下新像素 UI、人物立绘与 0.7 功能同屏可读。此外 0.6 原有立绘/建筑验收脚本也已在本包重新运行通过并更新截图：
- `tests/portrait_ui_shot.gd` → `screenshots/portraits_v8/01_host_select_portraits.png` … `06_battle_spectator_portraits.png`（6 张，20 名角色立绘 zero missing）
- `tests/building_ui_shot.gd` → `screenshots/buildings_v1/01_island_all_buildings.png` … `03_build_preview_observatory.png`（3 张）

> 说明：为适配立绘档案卡与 0.7 新增的腐化信息行，`screenshot_runner_07.gd` 调整了人物档案（滚动到顶部以展示立绘+腐化区）与 3 候选列表（滚动至候选 2/3 与 3/3）的截图滚动位置；`battle_panel.gd` 在立绘标题区展示姓名/队伍/境界/HP/MP 后，正文不再重复姓名与 HP 行，保证 0.7 状态/技能信息在观战右侧可读。

---

## 12. 主要改动/新增文件

### 新增
- 数据：`data/world_stars.json`、`data/corruption.json`、`data/artifacts.json`
- 世界/污染/神器/情报：`scripts/world/star_config.gd`、`corruption_manager.gd`、`corruption_source.gd`、`region_corruption.gd`、`character_corruption.gd`、`corruption_event_manager.gd`、`corruption_story.gd`、`intel_manager.gd`、`artifact_manager.gd`
- 测试/工具：`tests/test_mvp07.gd`、`tests/batch_draw_stats.gd`、`tests/batch_corruption_evolution.gd`、`tests/batch_corruption_perf.gd`、`tests/screenshot_runner_07.gd`
- 统计/报告输出：`tests/world_draw_stats_plain.json`、`tests/world_draw_stats_mirror.json`、`tests/polluted_world_evolution_stats.json`、`tests/polluted_world_evolution_stats_365d.json`、`tests/pollution_perf_report_10x100_30d.json`、`tests/pollution_perf_report.json`、`tests/battle_balance_report_life_guard.json`、`tests/battle_balance_report.json`（更新）
- 截图：`screenshots/mvp07_*.png`（18 张）与 `screenshots/1080p_mvp07_*.png`（18 张）

### 主要修改
- 核心/世界：`scripts/save_manager.gd`、`scripts/game_state.gd`、`scripts/world/world_instance.gd`、`world_generator.gd`、`world_manager.gd`、`world_simulation.gd`、`host_behavior.gd`、`character_behavior.gd`、`competition_manager.gd`、`faction_manager.gd`、`story_manager.gd`、`decision_manager.gd`、`event_manager.gd`、`quest_manager.gd`、`character_instance.gd`
- 战斗：`scripts/combat/combat_simulation.gd`、`combat_manager.gd`、`combatant_state.gd`、`combat_ai.gd`、`scripts/ui/battle_view.gd`、`battle_panel.gd`
- UI：`ui/world_panels.gd`、`ui/panels/world_view_panel.gd`、`ui/panels/character_profile_panel.gd`、`ui/region_map.gd`
- 数据：`data/worlds.json`、`data/combat.json`、`data/artifacts.json`、`data/corruption.json`、`data/world_stars.json`（部分为新增）
- 测试：`tests/test_runner.gd`、`tests/test_mvp06.gd`（版本号/星级/技能断言适配）、`tests/batch_battle.gd`（交叉矩阵均值归一、护命模式、4×4 矩阵）

### 0.6 新 UI / 立绘保留与合并
- 原样保留：`ui/pixel_theme.gd`、`scripts/ui/portrait_view.gd`、`scripts/ui/portrait_composer.gd`、`scripts/buildings/building_view.gd`、`ui/main_ui.gd`、`ui/panels/system_communication_panel.gd`、`ui/pixel_theme.gd.uid`、`tests/portrait_ui_shot.gd`、`tests/building_ui_shot.gd`、`tools/gen_ui_assets.py`、`assets/`（建筑/头像/UI/字体）、`project.godot`（最近邻纹理过滤）、`data/buildings.json` 的 `visual_ref`（在 0.7 建筑数据上恢复）、`export_presets.cfg`。
- 合并保留：`ui/world_panels.gd`（0.7 全部面板 + `PixelTheme.card_box` 卡片主题 + 宿主选择立绘行）、`ui/panels/character_profile_panel.gd`（立绘档案头 + 0.7 腐化状态/历史）、`ui/panels/world_view_panel.gd`（0.7 情报/污染/终局入口与地图 + 宿主/竞争宿主立绘卡）、`ui/region_map.gd`（像素方框/星点样式 + 0.7 污染/裂隙/封印/侵蚀强者标记）、`scripts/ui/battle_panel.gd`（观战参战者与详情立绘 + 0.7 腐化状态/日志）、`scripts/world/character_instance.gd`（0.7 腐化字段 + 0.6 `gender` / `infer_gender()` 供立绘使用）。
- `ui/main_ui.gd` 与 0.7 无冲突，保留 0.6 版本；`scripts/ui/battle_view.gd` 使用 0.7 版本（含紫黑魔气领域/魔气弹/状态图标/浮字）；`data/worlds.json`、`data/combat.json`、`data/game_config.json` 使用 0.7 超集。
- `tests/test_mvp06.gd` 修正无头模式观战推进检查：以 `create_timer(0.1)` 等待真实帧时间跨过 timestep，避免无渲染头模式下帧间隔过短导致偶发 `t=0.000`；`--fixed-fps 60` 下同样通过。

---

## 13. 运行方式

```powershell
$godot = "C:\Users\admin\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
cd C:\Users\admin\Desktop\ZhutianSystem_v0.6.0_source

# 自动化测试（建议 --fixed-fps 60 保证无头模式观战时序稳定；不使用 --fixed-fps 时 test_mvp06 也已改为真实计时等待）
& $godot --headless --path . --script res://tests/test_runner.gd --fixed-fps 60
& $godot --headless --path . --script res://tests/test_mvp06.gd --fixed-fps 60
& $godot --headless --path . --script res://tests/test_mvp07.gd --fixed-fps 60

# 0.6 立绘 / 建筑验收截图
& $godot --path . --script res://tests/portrait_ui_shot.gd --fixed-fps 60
& $godot --path . --script res://tests/building_ui_shot.gd --fixed-fps 60

# 批量统计
& $godot --headless --path . --script res://tests/batch_draw_stats.gd --fixed-fps 60 -- --mode plain --count 10000 --out tests/world_draw_stats_plain.json
& $godot --headless --path . --script res://tests/batch_draw_stats.gd --fixed-fps 60 -- --mode mirror --count 10000 --out tests/world_draw_stats_mirror.json
& $godot --headless --path . --script res://tests/batch_corruption_evolution.gd --fixed-fps 60 -- --count 100 --days 180 --out tests/polluted_world_evolution_stats.json
& $godot --headless --path . --script res://tests/batch_corruption_perf.gd --fixed-fps 60 -- --worlds 10 --npcs 100 --days 30 --out tests/pollution_perf_report_10x100_30d.json
& $godot --headless --path . --script res://tests/batch_battle.gd --fixed-fps 60 -- --count 1000 --seed 20261223
& $godot --headless --path . --script res://tests/batch_battle.gd --fixed-fps 60 -- --count 1000 --seed 20261223 --life-guard

# 截图（720p / 1080p）
& $godot --path . --script res://tests/screenshot_runner_07.gd --fixed-fps 60
$env:SHOT_RES="1920x1080"; & $godot --path . --script res://tests/screenshot_runner_07.gd --fixed-fps 60
```

---

## 14. 已知问题与 0.7 不做项

- **范围外（按任务书不实现）**：真正宿主飞升（0.8）、完整超品装备、主世界天魔入侵战斗、主世界军团管理、其余 6 件神器（已预留 `future_artifacts`）、6★世界实际抽取（恒 0）、完整主神外交、多人联机、堕魔宿主进攻主世界/完整神战。
- 100 个污染世界自动演化抽样中 `host_dead/host_fallen/evacuated` 为 0：死亡/堕魔/撤离均有确定性测试或剧情/系统触发路径覆盖，批量演化未人为制造；180 天到 365 天时 `sealed` 会因封印后余毒缓慢自然净化转为 purified/joint_resistance，是规则结果。
- 护命词条批量 1v1 全部 retreat、阵亡 0，是护命触发即脱离的既有规则结果，不是统计错误。
- 180 天污染性能对比中污染侧耗时更低，是因为崩溃/终局世界提前停止推进（基线仍全程模拟）；污染开销请以 30 天 10×100 报告（约 +6%）为准。
- 《师门魔影》通过世界事件时间线展示剧情事件与结局；玩家侧的选择由宿主自主/合法选择流程驱动（0.7 规格），未新增独立剧情弹窗面板。
- AI 默认关闭且不发起外部请求；所有批量统计与截图均在 AI 关闭、规则模式完成。
