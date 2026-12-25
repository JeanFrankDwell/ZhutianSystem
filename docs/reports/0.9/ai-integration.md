# AI 服务真实联调报告（MVP 0.9.0）

> 证据：`tests/ai_integration_runner.gd`、`tests/audit_ai09_mock.log`、`tests/audit_ai09_rule.log`；配置 `data/ai_service.json`；服务端 `ai_service/server_stdlib.py`、`ai_service/providers.py`、`ai_service/app.py`；客户端 `scripts/world/ai_service_client.gd`、`scripts/world/decision_manager.gd`、`intervention_manager.gd`。
> **结论先行**：本轮完成了**本地 rule 与 mock 两种 provider 的真实 HTTP 端到端联调（全部成功）**；**没有任何真实 LLM（Ollama 本地模型或 OpenAI-compatible API）被调用或验证**——环境无 Ollama 可执行文件、无本地 11434 服务、无 API Key 环境变量；按要求未下载模型、未调用付费 API。下文所有“通过”均指 rule/mock，不代表真实 LLM 的质量、延迟或稳定性。**属于 P1-05。**

---

## 1. 环境检查（真实执行）

| 检查项 | 结果 | 说明 |
|---|---|---|
| Ollama 可执行文件 | **未找到**（`OLLAMA_NOT_FOUND`） | `Get-Command ollama` 无结果 |
| 本地 Ollama API `127.0.0.1:11434` | **未运行**（`OLLAMA_API_NOT_RUNNING`） | HTTP 探测失败 |
| 环境变量 `OPENAI_API_KEY` / `AI_PROVIDER_API_KEY` / `OLLAMA_*` / `AI_*` | **均未设置** | 不读取/不打印任何密钥值；密钥只从环境读（`providers.py` 文档与代码），不会写入仓库/日志/存档 |
| 本地 Python | 3.13（`ai_service/server_stdlib.py` 仅用标准库；`app.py` 为可选 FastAPI 版，未依赖） | 未安装额外依赖 |
| 下载模型/付费 API | **未做**（按审查约束） | 真实 LLM 状态 = 未测 |

---

## 2. 服务端与客户端实现审查

### 2.1 服务端 `ai_service/`

- `server_stdlib.py`：标准库 HTTP 服务，可在无 FastAPI 环境运行；`providers.py` 定义 4 个 provider：
  - `rule`：确定性规则，从合法候选选 action，生成模板化对话/叙事/摘要；不访问网络。
  - `mock`：确定性离线 mock（用于测试/离线端到端），不访问网络，输出带 `【MOCK…】` 前缀。
  - `ollama`：调用 `OLLAMA_BASE_URL`（默认 `http://127.0.0.1:11434`）与 `OLLAMA_MODEL`/`AI_MODEL`（默认 `qwen2.5:3b`）；**未运行验证**。
  - `openai_compatible`：读取 `OPENAI_API_KEY` 或 `AI_PROVIDER_API_KEY` 环境变量；**未运行验证**。
- 端点：`/health`、`/decision`、`/dialogue`、`/narrative`、`/memory/summarize`。
- 密钥：仅环境变量；不在日志/响应/存档中输出（代码审查；本次日志无 Key）。
- 本地启动方式（本次实测）：`python ai_service/server_stdlib.py --host 127.0.0.1 --port 8792 --provider mock`（rule 同理；runner 默认连接 8792）。

### 2.2 客户端 `scripts/world/ai_service_client.gd`

| 配置（`data/ai_service.json`，默认值） | 值 | 实际使用情况 |
|---|---|---|
| `enabled` | `false` | 默认关闭；正常 30 步流程 0 次 AI 请求 |
| `provider` | `rule` | 可选 rule/mock/ollama/openai_compatible |
| `base_url` | `http://127.0.0.1:8765` | 设置面板/配置可改；本次联调用 8792 |
| `timeout_sec` | 4.0 | 实际使用（HTTP 超时） |
| `max_concurrent_requests` | 2（代码 clamp 1..4） | 实际使用（HTTPRequest 池） |
| `max_queue_size` | 32 | 实际使用（超出拒绝并 fallback） |
| `max_context_tokens` | 1200 | **已定义但代码中未使用**（上下文按“条数”裁剪：决策 8、对话 6、摘要 12、关系 12；无 token 预算） |
| `max_retries` | 1 | 实际使用 |
| `budget_limit` | 60 | 实际使用（请求预算上限，超出 fallback） |
| `narrative_min_importance` | 70 | 用于判断是否请求 AI 叙事（低重要度用本地文本） |
| `allow_in_observation` | false | 默认观察世界不走 AI（rule 已足够/防刷请求） |
| `decision_kinds` | 2（`data/ai_service.json`） | 决策类型白名单 |

- 队列/并发：`_enqueue` 检查 enabled、队列上限、预算；`_dispatch_available` 维持 ≤ `max_concurrent_requests`；失败按 `max_retries` 重试；最终失败计入 `fallbacks` 并回退规则文本/规则决策。
- 观察世界：`_world_allows_ai(world)` 对观察世界默认返回 false（`allow_in_observation=false`）。
- 请求载荷（真实代码 `ai_service_client.gd:244-321`）：
  - **决策**：`world_id`、`character_id`、`decision_id`、`state_revision`、`personality`（系统人格 + 角色 traits 字典）、`goals`、`relevant_memories`（`MemoryManager.get_context_for_ai(character, world, 8)`）、`relationships`（序列化关系，最多 12）、`legal_actions`（合法候选）。
  - **对话**：`world_id`、`character_id`、`message`、`personality`（字符串：系统人格/角色性格）、`trust`、`relevant_memories`（6 条）、`fallback_reply`。**无对话历史（无多轮）**、无 goals/traits 字典、无关系。
  - **叙事**：`event_type`、`fallback_text`、`facts`（event_id、participants、location_id）。不传记忆/人格。
  - **记忆摘要**：`character_id`、`character_name`、`memories`（12 条）。
- **飞升者记忆 / 污染记忆**：客户端与 handler 中未见专门把“飞升者记忆/污染记忆/飞升纪事/污染档案”作为独立字段注入 AI 的代码；通用 `relevant_memories` 取的是角色记忆上下文（不确定：本次未逐字段核对 `MemoryManager.get_context_for_ai` 是否包含污染/飞升事件，需后续确认）。
- **提示词内容**：`providers.py` 中 Ollama/OpenAI 的 prompt 会拼入 personality、relevant_memories、goals/relationships（按端点）等；rule/mock 也读取这些字段生成模板文本。**AI 输出只允许**：决策 `action_id`（必须是 `legal_actions` 之一）、对话 `reply` 文本、叙事 `text`、摘要 `summary`；handler（`decision_manager.gd`、`intervention_manager.gd`、`event_manager.gd`、`combat_manager.gd`）只追加显示文本 / `ai_narrative` / 记忆摘要 / 合法决策，不改角色属性、信仰、装备、战斗数值。**核心数值改动：未发现通路。**

---

## 3. 真实联调结果（rule / mock）

| 项目 | mock | rule |
|---|---|---|
| 服务启动 | `server_stdlib.py --port 8792 --provider mock` 成功 | 同端口 `--provider rule` 成功 |
| `/health` | `ok=true, provider=mock, model=deterministic` | `ok=true, provider=rule, model=deterministic` |
| 客户端 | `ai_integration_runner.gd`（headless fixed-fps 60，3000 帧退出） | 同左 |
| 调用数/收到/失败 | **4 / 4 / 0** | **4 / 4 / 0** |
| 对话 | `【MOCK·温和引导型】温和耐心地回应：你好，系统`（fallback=false） | `温和耐心地我听到了：你好，系统`（fallback=false；规则模板语病，中文略生硬） |
| 决策 | `action_id=leave`（从合法候选 `[save_person, leave]` 中选），`fallback=false` | `action_id=save_person`，`fallback=false` |
| 叙事 | `【MOCK叙事】realm_breakthrough：突破至练气。` | `突破至练气。` |
| 记忆摘要 | `【MOCK摘要】测试宿主 的经历被凝练为 1 条记忆要点。` | `测试宿主 的人生轨迹：与系统绑定。` |
| 总结果 | `RESULT=PASS` | `RESULT=PASS` |

日志原文：`tests/audit_ai09_mock.log`、`tests/audit_ai09_rule.log`。

**未测试的路径**：`ollama`、`openai_compatible` 的真实请求；真实网络延迟/首 token；真实 LLM 输出的 JSON 解析失败率与重试；长上下文/超 token；并发压力；AI 请求对游戏 FPS 的影响（rule/mock 是本地即时响应，参考意义有限）。

---

## 4. 逐项回答审查要求 VII

| 检查项 | 结果 | 依据 |
|---|---|---|
| 规则/模板/本地模型/真实 LLM 现状 | rule、mock 可用并联调通过；ollama/openai_compatible 代码存在但**未验证** | §1–3 |
| 是否调用了真实 LLM | **否**（无环境/无 Key/未下载模型） | §1 |
| 提示词是否包含性格/记忆等 | 决策含 personality+traits+goals+memories(8)+relationships+legal_actions；对话含 personality+trust+memories(6)；叙事仅事件事实；摘要 memories(12) | `ai_service_client.gd:244-321`、`providers.py` |
| 记忆检索/上下文增长 | 按条数截断（8/6/12），**无 token 预算**（`max_context_tokens` 未使用）；关系无截断上限？序列化关系最多 12（代码 `_serialize_relationships` 未见上限？本次看到注释为 12，未逐行确认）；历史记录不会持续增长进 prompt | 同上 |
| 重复对话 | 对话无多轮历史 → 不会重复历史，但也没有连续对话能力；同一句玩家消息每次得到独立回复（rule/mock 模板下可重复） | `request_dialogue` 载荷 |
| 信息泄漏 | 本次日志/存档无 Key；载荷包含 world_id/character_id 等内部 ID（传给本地服务，不出本机；若配置远端服务会外发这些 ID 与记忆文本——需要注意隐私/合规） | §1、§2 |
| AI 编造事件 | AI 只能生成叙事文本（`text`）与对话文本；不能创建事件对象/写入世界历史。真实 LLM 是否会写出与 facts 不符的叙事**未测**（潜在幻觉风险） | handler 审查 |
| AI 是否改变核心数值 | 未发现：决策仅选合法 action_id，回调只写文本/摘要/决策结果；无属性/信仰/装备写入 | `decision_manager.gd:301`、`intervention_manager.gd:158-159`、`event_manager.gd:56`、`combat_manager.gd:344-345` |
| AI 失败影响 | 队列满/预算耗尽/超时/解析失败 → fallback（规则文本/规则决策），不阻断主流程；`ai_settings_panel` 显示降级提示。真实网络超时率未测 | 代码 + 0.6 回归（AI 设置降级） |
| FPS 影响 | **未测真实 LLM**；rule/mock 本地无感 | 不确定项 |
| 多轮对话 | **不支持**（无历史字段） | 载荷 |
| 飞升者记忆 | 未见专用注入（不确定） | 代码检索 |
| 污染记忆 | 未见专用注入；依赖通用角色记忆（不确定） | 代码检索 |
| 默认开关 | `enabled=false`、`provider=rule`、`allow_in_observation=false`；正常流程 0 请求 | `data/ai_service.json` |
| 密钥安全 | 仅环境变量读取；不写存档/日志/Git；`audit_save_09` 安全扫描全 false | `providers.py`、`tests/audit_save_09.json` |
| 是否把 mock 当真实 LLM | 否——本报告与总报告均明确区分 | — |

---

## 5. 结论与建议

**当前状态**：AI 子系统是“可选增强层 + 规则兜底”。规则/模板路径是安全、可离线运行、失败可回退的；**真实 LLM 接入代码存在但零实测**。默认关闭意味着普通玩家全程看不到 AI 内容；开启后若未配置真实服务，则等同于规则文本（mock 仅用于测试，不应面向玩家开启）。

**建议（P1-05）**：

1. **在具备条件的环境补测真实 LLM**：安装 Ollama + 小模型（如 qwen2.5:3b/7b，按机器显存）或配置 OpenAI-compatible 端点；复跑 `ai_integration_runner.gd` 并把结果写入本报告附录；记录健康检查、4 端点各 20 次的成功率/首 token/总耗时/超时率/fallback 率/JSON 解析失败率，以及请求期间游戏 FPS（用 Godot `Performance.get_monitor(Performance.TIME_FPS)` 或帧时间采样）。
2. **实现 `max_context_tokens`**：按估算 token（中文约 1 字≈1 token/英文 4 字符≈1 token）截断 memories/relationships，避免长文本超限或费用失控。
3. **多轮对话**：对话载荷增加最近 N 轮（如 6 轮）`history`（角色/文本/时间），由 `SystemCommunicationPanel` 维护并在新会话/过期时裁剪；注意长度预算。
4. **提示词安全/一致性**：叙事/对话 prompt 明确“只能基于 facts，不得编造未提供的数值/事件”；对输出做轻量校验（长度、禁改数值字段）；记录 provider/model 到 UI 状态栏，避免玩家误以为模板文本是 LLM。
5. **明确状态展示**：AI 设置面板增加“当前已验证：rule/mock；ollama/openai 需自行配置”的说明；`/health` 返回 provider 与 model 供面板显示。
6. **隐私**：若允许远端 `base_url`，在设置面板提示“角色记忆/关系文本会发送到该服务”；默认仅 `127.0.0.1`。
7. **规则回复润色**：rule 对话“温和耐心地我听到了：你好，系统”语法生硬，建议模板改为“（温和耐心地）我听到了：……”。

---

## 6. 可复现命令（本次实际使用）

```powershell
# 终端 A（mock）
python ai_service/server_stdlib.py --host 127.0.0.1 --port 8792 --provider mock
# 终端 B
Godot_v4.8-stable_win64_console.exe --headless --fixed-fps 60 --path . --script res://tests/ai_integration_runner.gd
# 日志：tests/audit_ai09_mock.log（rule 同理，把 provider 换成 rule，日志 audit_ai09_rule.log）
```

> 密钥安全提醒：不要将任何 API Key 写入命令历史/脚本/仓库；真实 LLM 测试仅用环境变量注入，并在测试后清除。
