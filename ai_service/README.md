# 可选 AI 服务（MVP 0.5 M5.5）

本服务是《诸天系统供应商》的可选外部推理侧，仅生成决策建议/对话/叙事/摘要文本；**所有游戏状态、校验、执行与存档均由 Godot 客户端掌控**，服务不读写任何存档，也不能修改核心状态。

## 游戏内直连（推荐）

本机已有 OpenAI 兼容服务时，无需启动本目录的 Python 程序。在「设置 → AI 设置」填写包含 `/v1` 的地址，例如 `http://127.0.0.1:8788/v1`，输入 API Key，点「测试连接」。游戏使用 `GET /models` 读取模型，选择后勾选「启用 AI 服务」，点击「保存并应用」。游戏通过 `POST /chat/completions` 调用所选模型。模型列表读取成功只代表接口鉴权与列表可用，不保证每个模型都支持对话。

设置保存在 `user://ai_settings.json`，密钥用 Windows 当前账户的 DPAPI 加密并绑定到接口地址。下次启动自动恢复。关闭 AI 开关并保存可暂时停用，「清除密钥」会立即移除保存的密钥并停用 AI。不要把密钥放在地址、模型名或项目文件中。

## 旧版适配服务（可选）

如需保留原工作流，在高级设置中切换 Provider，地址使用适配服务的根地址。模型由服务启动参数指定。
 
### 方式 A：FastAPI（推荐，需安装依赖）
```powershell
pip install -r ai_service/requirements.txt
$env:AI_PROVIDER = "rule"   # rule | mock | ollama | openai_compatible
uvicorn app:app --app-dir ai_service --host 127.0.0.1 --port 8765
```

### 方式 B：标准库 HTTP 服务（无额外依赖，适合本机快速体验/联调）
```powershell
python ai_service/server_stdlib.py --host 127.0.0.1 --port 8765 --provider mock
```

在游戏内打开「AI设置」面板，启用 AI 并将服务地址设为 `http://127.0.0.1:8765`，Provider 选择与启动时一致（或在 `data/ai_service.json` 调整默认值）。也可仅使用 Godot 客户端内置的规则/Mock 降级，不启动 Python 服务即可完整游玩。

### 在游戏中输入 API Key

从项目根目录启动适配服务，保持窗口打开。默认使用 OpenAI 的兼容接口，其他兼容服务请通过启动参数 `--base-url` 和 `--model` 指定上游地址和模型。

```powershell
python ai_service/server_stdlib.py --provider openai_compatible
```

打开「设置 → AI 设置」，勾选启用，Provider 选择 `openai_compatible`，适配服务地址填 `http://127.0.0.1:8765`。在 API Key 框粘贴密钥，点击「保存并应用」。适配模式下「测试连接」仅检查适配服务及 Provider，不向上游发送请求。

## Provider 与环境变量

| Provider | 说明 | 环境变量 |
| --- | --- | --- |
| `rule` | 默认，纯规则确定性推理，不访问网络 | - |
| `mock` | 固定 Mock 响应，用于离线联调/测试 | - |
| `ollama` | 调用本机 Ollama `/api/chat` | `OLLAMA_BASE_URL`（默认 `http://127.0.0.1:11434`）、`OLLAMA_MODEL`/`AI_MODEL` |
| `openai_compatible` | 调用 OpenAI 兼容 `/chat/completions` | `OPENAI_BASE_URL`、`OPENAI_MODEL`/`AI_MODEL`、`OPENAI_API_KEY` 或 `AI_PROVIDER_API_KEY` |

- 优先使用本次请求的 `X-AI-Provider-Key` 请求头，未填写时使用服务端环境变量。密钥不写入设置或存档。
- 服务端日志不记录请求体/密钥；上游错误只返回异常类型名。
- 模型若返回非法行动，服务端与客户端均会校验并回退到规则结果。

## 接口

- `GET /health` → `{status, provider, model, time}`
- `POST /decision`  
  请求：`request_id, world_id, character_id, decision_id, state_revision, personality, goals, relevant_memories, relationships, legal_actions`（AI 意图请求另带 `targets`）  
  响应：`{decision_id, action_id, reason, dialogue}`，`action_id` 必须属于 `legal_actions`；有 `targets` 时可回 `target_id, goal`，由客户端规则层校验与执行
- `POST /dialogue`  
  请求：`request_id, world_id, character_id, message, personality, trust, relevant_memories, history, goals, relationships`  
  响应：`{reply, order}`，`order` 仅限 `none/cultivate/rest/system_task/pause_pursuit`，需玩家确认后才改变宿主行为
- `POST /narrative`  
  请求：`request_id, world_id, event_type, fallback_text, facts`（`mode=realm_log` 时写小说体《境界纪事》：《境界纪事》突破大境界日志）  
  响应：`{text}`
- `POST /memory/summarize`  
  请求：`request_id, world_id, character_id, character_name, memories`（`mode=autobiography` 时改用第一人称年记提示词）  
  响应：`{summary}`
- `POST /flavor`  
  请求：`request_id, world_id, mode, subject`（`mode=region` 地区风闻 / `mode=relationship` 关系评语 / `mode=battle` 对战交锋对白，两句用 `|` 分隔）  
  响应：`{text}`
- `POST /scribe`  
  请求：`request_id, world_id, hosts, recent_events, regions`  
  响应：`{summary, seeds}`；`seeds` 最多 3 个，效果仅允许有界 `cultivation/health/trust/item/item_count`（客户端再做白名单校验）

## 安全边界
- 客户端异步（HTTPRequest 非阻塞）调用，带并发上限、超时、重试上限、调用预算与队列上限。
- 仅重大人生决策、玩家主动发起的宿主对话、重要人物对话、重大事件叙事、周期人生摘要可能调用 AI；普通 NPC 日常行动与宿主普通修炼/签到/移动不调用。
- 观察型世界默认只用规则；进入世界的干预型世界才可能对重大事件使用 AI。
- 响应返回时客户端重新校验：世界/人物存活、状态版本未变化、行动仍在合法候选、未重复执行；不合法即丢弃并规则兜底。
- 读档/新游戏后不自动重放未完成的 AI 请求。
