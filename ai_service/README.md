# 可选 AI 服务（MVP 0.5 M5.5）

本服务是《诸天系统供应商》的可选外部推理侧，仅生成决策建议/对话/叙事/摘要文本；**所有游戏状态、校验、执行与存档均由 Godot 客户端掌控**，服务不读写任何存档，也不能修改核心状态。

## 启动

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

## Provider 与环境变量

| Provider | 说明 | 环境变量 |
| --- | --- | --- |
| `rule` | 默认，纯规则确定性推理，不访问网络 | - |
| `mock` | 固定 Mock 响应，用于离线联调/测试 | - |
| `ollama` | 调用本机 Ollama `/api/chat` | `OLLAMA_BASE_URL`（默认 `http://127.0.0.1:11434`）、`OLLAMA_MODEL`/`AI_MODEL` |
| `openai_compatible` | 调用 OpenAI 兼容 `/chat/completions` | `OPENAI_BASE_URL`、`OPENAI_MODEL`/`AI_MODEL`、`OPENAI_API_KEY` 或 `AI_PROVIDER_API_KEY` |

- **密钥仅从环境变量读取**（或本机被 `.gitignore` 忽略的本地配置），不会写入 Git、日志、响应或游戏存档。
- 服务端日志不记录请求体/密钥；上游错误只返回异常类型名。
- 模型若返回非法行动，服务端与客户端均会校验并回退到规则结果。

## 接口

- `GET /health` → `{status, provider, model, time}`
- `POST /decision`  
  请求：`request_id, world_id, character_id, decision_id, state_revision, personality, goals, relevant_memories, relationships, legal_actions`  
  响应：`{decision_id, action_id, reason, dialogue}`，`action_id` 必须属于 `legal_actions`
- `POST /dialogue`  
  请求：`request_id, world_id, character_id, message, personality, trust, relevant_memories`  
  响应：`{reply}`
- `POST /narrative`  
  请求：`request_id, world_id, event_type, fallback_text, facts`  
  响应：`{text}`
- `POST /memory/summarize`  
  请求：`request_id, world_id, character_id, character_name, memories`  
  响应：`{summary}`

## 安全边界
- 客户端异步（HTTPRequest 非阻塞）调用，带并发上限、超时、重试上限、调用预算与队列上限。
- 仅重大人生决策、玩家主动发起的宿主对话、重要人物对话、重大事件叙事、周期人生摘要可能调用 AI；普通 NPC 日常行动与宿主普通修炼/签到/移动不调用。
- 观察型世界默认只用规则；进入世界的干预型世界才可能对重大事件使用 AI。
- 响应返回时客户端重新校验：世界/人物存活、状态版本未变化、行动仍在合法候选、未重复执行；不合法即丢弃并规则兜底。
- 读档/新游戏后不自动重放未完成的 AI 请求。
