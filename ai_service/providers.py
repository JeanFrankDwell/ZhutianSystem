"""AI service providers for 《诸天系统供应商》 (stdlib only).

Security notes:
- Request keys override environment variables (OPENAI_API_KEY / AI_PROVIDER_API_KEY).
- Keys are never logged, echoed in responses, or written to any file/save.
- This service never reads or writes game saves. The Godot client owns all game state.
"""
from __future__ import annotations

import copy
import json
import os
import re
import time
import urllib.error
import urllib.request
from typing import Any, Dict, List


class ProviderError(Exception):
    pass


def _legal_actions(payload: Dict[str, Any]) -> List[Dict[str, Any]]:
    legal = payload.get("legal_actions", [])
    if not isinstance(legal, list) or not legal:
        raise ProviderError("legal_actions must be a non-empty list")
    out: List[Dict[str, Any]] = []
    for item in legal:
        if isinstance(item, dict) and str(item.get("action_id", "")) != "":
            out.append(item)
        elif isinstance(item, str) and item != "":
            out.append({"action_id": item, "label": item})
    if not out:
        raise ProviderError("legal_actions contains no action_id")
    return out


def _persona_style(personality: str) -> str:
    p = str(personality or "")
    if "冷漠" in p or "机械" in p:
        return "冷淡而简洁地"
    if "严厉" in p or "导师" in p:
        return "严肃而直接地"
    if "功利" in p or "交易" in p:
        return "以利害得失为尺度地"
    return "温和耐心地"


def _clean_seed_list(raw_seeds) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    if not isinstance(raw_seeds, list):
        return out
    kinds = ("opportunity", "peril", "windfall", "insight", "reunion")
    items = ("spirit_herb", "healing_pill", "cultivation_pill")
    for raw in raw_seeds[:3]:
        if not isinstance(raw, dict):
            continue
        text = str(raw.get("text", "")).strip()
        if not text:
            continue
        title = str(raw.get("title", "")).strip()[:24] or "际遇"
        kind = str(raw.get("kind", "opportunity"))
        if kind not in kinds:
            kind = "opportunity"
        eff = raw.get("effect", {}) if isinstance(raw.get("effect", {}), dict) else {}
        clean_eff: Dict[str, Any] = {}
        try:
            if "cultivation" in eff:
                clean_eff["cultivation"] = max(0, min(25, int(eff["cultivation"])))
            if "health" in eff:
                clean_eff["health"] = max(-20, min(20, int(eff["health"])))
            if "trust" in eff:
                clean_eff["trust"] = max(-8, min(8, int(eff["trust"])))
        except (TypeError, ValueError):
            pass
        item = str(eff.get("item", ""))
        if item in items:
            clean_eff["item"] = item
            try:
                clean_eff["item_count"] = max(1, min(2, int(eff.get("item_count", 1))))
            except (TypeError, ValueError):
                clean_eff["item_count"] = 1
        out.append({"kind": kind, "title": title, "text": text[:120], "effect": clean_eff})
    return out


class BaseProvider:
    name = "base"

    def decide(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        raise NotImplementedError

    def dialogue(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        raise NotImplementedError

    def narrative(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        raise NotImplementedError

    def summarize(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        raise NotImplementedError

    def flavor(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        raise NotImplementedError

    def scribe(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        raise NotImplementedError


class RuleBasedProvider(BaseProvider):
    """Deterministic rule provider: always chooses a legal action."""
    name = "rule"

    def decide(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        legal = _legal_actions(payload)
        ids = [str(a["action_id"]) for a in legal]
        # Rule: avoid 'leave' when another legal action exists; otherwise first legal.
        choice = next((a for a in legal if str(a["action_id"]) != "leave"), legal[0])
        aid = str(choice["action_id"])
        label = str(choice.get("label", aid))
        reason = "规则服务：综合当前状态与合法候选，选择「%s」" % label
        dialogue = "（%s）我决定了：%s。" % (_persona_style(payload.get("personality", "")), label)
        return {"decision_id": str(payload.get("decision_id", "")), "action_id": aid, "reason": reason, "dialogue": dialogue, "provider": self.name}

    def dialogue(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        msg = str(payload.get("message", "")).strip()
        style = _persona_style(payload.get("personality", ""))
        trust = int(payload.get("trust", 0) or 0)
        if trust < 20:
            reply = "%s%s（我仍有些疑虑，但会自行判断。）" % (style, "你的话我记下了。")
        else:
            reply = "%s%s" % (style, ("我听到了：" + msg[:40]) if msg else "我在听。")
        return {"reply": reply, "order": "none", "provider": self.name}

    def narrative(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        et = str(payload.get("event_type", "事件"))
        text = str(payload.get("fallback_text", "") or "")
        if not text:
            text = "%s 在世界中留下了新的痕迹。" % et
        return {"text": text[:300], "provider": self.name}

    def summarize(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        memories = payload.get("memories", [])
        texts: List[str] = []
        if isinstance(memories, list):
            for m in memories[:4]:
                if isinstance(m, dict) and str(m.get("text", "")):
                    texts.append(str(m["text"])[:36])
        if str(payload.get("mode", "")) == "autobiography":
            return {"summary": "这些年我一路走到今天，见过的人与事都记在心里，前路仍在脚下。", "provider": self.name}
        name = str(payload.get("character_name", "此人"))
        summary = "%s 的人生轨迹：%s。" % (name, "；".join(texts) if texts else "仍在修行途中")
        return {"summary": summary[:500], "provider": self.name}

    def flavor(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        subject = payload.get("subject", {}) if isinstance(payload.get("subject"), dict) else {}
        mode = str(payload.get("mode", "region"))
        if mode == "relationship":
            text = "%s望着%s，心里盘算着彼此的情分与隔阂。" % (str(subject.get("视角人物", "此人")), str(subject.get("对象", "对方")))
        elif mode == "battle":
            text = "看招！|来得好，正合我意。"
        else:
            text = "%s近来人来人往，酒肆里流传着山野灵气的闲话。" % str(subject.get("name", "此地"))
        return {"text": text[:120], "provider": self.name}

    def scribe(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        return {"summary": "风平浪静的日子里，修士们各自修行，偶有小事发生。", "seeds": [], "provider": self.name}


class MockProvider(BaseProvider):
    """Deterministic mock provider for tests / offline E2E; never calls network."""
    name = "mock"

    def decide(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        legal = _legal_actions(payload)
        ids = [str(a["action_id"]) for a in legal]
        # Deterministic pick based on request_id hash: stays within legal actions.
        seed = sum(ord(c) for c in str(payload.get("request_id", payload.get("decision_id", ""))))
        choice = legal[seed % len(legal)]
        aid = str(choice["action_id"])
        label = str(choice.get("label", aid))
        did = str(payload.get("decision_id", ""))
        return {
            "decision_id": did,
            "action_id": aid,
            "reason": "mock-provider[%s]：从合法候选 [%s] 中选择 %s" % (self.name, ",".join(ids), aid),
            "dialogue": "【MOCK】面对抉择，我选择「%s」。" % label,
            "provider": self.name,
        }

    def dialogue(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        msg = str(payload.get("message", ""))
        style = _persona_style(payload.get("personality", ""))
        return {"reply": "【MOCK·%s】%s回应：%s" % (payload.get("personality", ""), style, msg[:60] or "……"), "order": "none", "provider": self.name}

    def narrative(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        et = str(payload.get("event_type", "事件"))
        return {"text": "【MOCK叙事】%s：%s" % (et, str(payload.get("fallback_text", ""))[:200]), "provider": self.name}

    def summarize(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        name = str(payload.get("character_name", "某人"))
        mems = payload.get("memories", [])
        cnt = len(mems) if isinstance(mems, list) else 0
        return {"summary": "【MOCK摘要】%s 的经历被凝练为 %d 条记忆要点。" % (name, cnt), "provider": self.name}

    def flavor(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        subject = payload.get("subject", {}) if isinstance(payload.get("subject"), dict) else {}
        if str(payload.get("mode", "")) == "battle":
            return {"text": "【MOCK对白】看你也敢应战？|废话少说，手底下见真章。", "provider": self.name}
        name = str(subject.get("name", subject.get("对象", "此地")))
        return {"text": "【MOCK风闻】%s：雾起时有人听见山道尽头传来钟声。" % name, "provider": self.name}

    def scribe(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        return {"summary": "【MOCK书记官】近日诸事如常，暗流未息。", "seeds": [
            {"kind": "windfall", "title": "崖畔拾遗", "text": "【MOCK】山雨初歇，崖畔露出一角旧木匣，里面静静躺着几枚丹丸。", "effect": {"cultivation": 0, "health": 0, "trust": 0, "item": "healing_pill", "item_count": 1}},
        ], "provider": self.name}


def _http_json(url: str, payload: Dict[str, Any], headers: Dict[str, str], timeout: float) -> Dict[str, Any]:
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(url, data=body, headers={"Content-Type": "application/json", **headers}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
    except Exception as exc:  # never include headers/keys in message
        raise ProviderError("upstream request failed: %s" % type(exc).__name__) from exc
    try:
        data = json.loads(raw)
    except Exception as exc:
        raise ProviderError("upstream returned invalid JSON") from exc
    if not isinstance(data, dict):
        raise ProviderError("upstream returned non-object JSON")
    return data


def _extract_json_block(text: str) -> Dict[str, Any]:
    text = text.strip()
    text = re.sub(r"^```(?:json)?\s*", "", text)
    text = re.sub(r"\s*```$", "", text)
    try:
        obj = json.loads(text)
    except Exception:
        m = re.search(r"\{.*\}", text, flags=re.S)
        if not m:
            raise ProviderError("model output was not JSON")
        try:
            obj = json.loads(m.group(0))
        except Exception as exc:
            raise ProviderError("model output JSON parse failed") from exc
    if not isinstance(obj, dict):
        raise ProviderError("model output JSON was not an object")
    return obj


class OllamaProvider(BaseProvider):
    name = "ollama"

    def __init__(self, base_url: str = "", model: str = "", timeout: float = 30.0):
        self.base_url = (base_url or os.environ.get("OLLAMA_BASE_URL") or "http://127.0.0.1:11434").rstrip("/")
        self.model = model or os.environ.get("OLLAMA_MODEL") or os.environ.get("AI_MODEL") or "qwen2.5:3b"
        self.timeout = timeout

    def _chat(self, system: str, user: str) -> str:
        url = self.base_url + "/api/chat"
        data = _http_json(url, {"model": self.model, "stream": False, "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}, {}, self.timeout)
        msg = data.get("message", {})
        content = str(msg.get("content", "")) if isinstance(msg, dict) else ""
        if not content.strip():
            raise ProviderError("ollama returned empty content")
        return content

    def decide(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        legal = _legal_actions(payload)
        ids = [str(a["action_id"]) for a in legal]
        system = "你是角色扮演决策器。只能从合法 action_id 中选择，只输出 JSON：{\"action_id\":\"...\",\"reason\":\"...\",\"dialogue\":\"...\"}。不得选择列表外行动。"
        user = json.dumps({"decision_id": payload.get("decision_id"), "personality": payload.get("personality"), "goals": payload.get("goals"), "relevant_memories": payload.get("relevant_memories"), "relationships": payload.get("relationships"), "legal_actions": legal}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        aid = str(obj.get("action_id", ""))
        if aid not in ids:
            raise ProviderError("model selected illegal action")
        return {"decision_id": str(payload.get("decision_id", "")), "action_id": aid, "reason": str(obj.get("reason", ""))[:300], "dialogue": str(obj.get("dialogue", ""))[:300], "provider": self.name}

    def dialogue(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '你是修仙世界中绑定系统的宿主，用简短中文回应玩家/系统，只输出 JSON {"reply":"...","order":"none"}。order 只在玩家明确要求你行动时填 cultivate/rest/system_task/pause_pursuit，否则 none。'
        user = json.dumps({"message": payload.get("message"), "history": payload.get("history"), "personality": payload.get("personality"), "trust": payload.get("trust"), "relevant_memories": payload.get("relevant_memories")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        reply = str(obj.get("reply", "")).strip()
        if not reply:
            raise ProviderError("empty dialogue reply")
        order = str(obj.get("order", "none")).strip().lower()
        if order not in ("none", "cultivate", "rest", "system_task", "pause_pursuit"):
            order = "none"
        return {"reply": reply[:400], "order": order, "provider": self.name}

    def narrative(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '只输出 JSON {"text":"..."}。用小说笔法写一章 180 至 260 字的《境界纪事》，写突破当天的场景、心境与变化，不预判之后、不写具体数值。' if str(payload.get("mode", "")) == "realm_log" else "你是仙侠世界叙事者，只做氛围描写，不得改变事实或数值；使用人物姓名与地名，不要输出 char_/evt_ 等内部编号。只输出 JSON {\"text\":\"...\"}。"
        user = json.dumps({"event_type": payload.get("event_type"), "fallback_text": payload.get("fallback_text"), "facts": payload.get("facts")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        text = str(obj.get("text", "")).strip()
        if not text:
            raise ProviderError("empty narrative")
        return {"text": text[:500], "provider": self.name}

    def summarize(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        if str(payload.get("mode", "")) == "autobiography":
            system = '用第一人称“我”写一段 120 至 220 字的年记自述，语气克制，不虚构事实。只返回 JSON {"summary":"..."}。'
        else:
            system = '你是记忆整理器，将人物经历压缩为不超过 300 字的中文人生摘要，不得虚构事实。只输出 JSON {"summary":"..."}。'
        user = json.dumps({"character_name": payload.get("character_name"), "memories": payload.get("memories")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        summary = str(obj.get("summary", "")).strip()
        if not summary:
            raise ProviderError("empty summary")
        return {"summary": summary[:600], "provider": self.name}

    def flavor(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '只返回 JSON {"text":"..."}。mode=region 时写一句 30 至 60 字的当地风闻；mode=relationship 时从视角人物立场写一句人物评语；mode=battle 时写两句对战交锋对白，第一句对手说、第二句宿主说，用 | 分隔，不带姓名与旁白。'
        user = json.dumps({"mode": payload.get("mode"), "subject": payload.get("subject")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        text = str(obj.get("text", "")).strip()
        if not text:
            raise ProviderError("empty flavor")
        return {"text": text[:160], "provider": self.name}

    def scribe(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '你是修仙世界书记官，只返回 JSON {"summary":"...","seeds":[{"kind":"opportunity|peril|windfall|insight|reunion","title":"4至8字","text":"20至50字小事","effect":{"cultivation":0,"health":0,"trust":0,"item":"","item_count":1}}]}。只写可能发生的小事，数值有界。'
        user = json.dumps({"hosts": payload.get("hosts"), "recent_events": payload.get("recent_events"), "regions": payload.get("regions")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        summary = str(obj.get("summary", "")).strip()
        if not summary:
            raise ProviderError("empty scribe summary")
        return {"summary": summary[:200], "seeds": _clean_seed_list(obj.get("seeds", [])), "provider": self.name}


class OpenAICompatibleProvider(BaseProvider):
    name = "openai_compatible"

    def __init__(self, base_url: str = "", model: str = "", timeout: float = 30.0):
        self.base_url = (base_url or os.environ.get("OPENAI_BASE_URL") or "https://api.openai.com/v1").rstrip("/")
        self.model = model or os.environ.get("OPENAI_MODEL") or os.environ.get("AI_MODEL") or "gpt-4o-mini"
        self.timeout = timeout
        # Default key for requests without a session key.
        self._api_key = os.environ.get("AI_PROVIDER_API_KEY") or os.environ.get("OPENAI_API_KEY") or ""

    def _chat(self, system: str, user: str) -> str:
        if not self._api_key:
            raise ProviderError("missing API key")
        url = self.base_url + "/chat/completions"
        data = _http_json(url, {"model": self.model, "temperature": 0.4, "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}, {"Authorization": "Bearer " + self._api_key}, self.timeout)
        choices = data.get("choices", [])
        if not isinstance(choices, list) or not choices:
            raise ProviderError("openai-compatible response has no choices")
        msg = choices[0].get("message", {}) if isinstance(choices[0], dict) else {}
        content = str(msg.get("content", "")) if isinstance(msg, dict) else ""
        if not content.strip():
            raise ProviderError("empty model content")
        return content

    def decide(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        legal = _legal_actions(payload)
        ids = [str(a["action_id"]) for a in legal]
        system = "你是角色扮演决策器。只能从合法 action_id 中选择，只输出 JSON：{\"action_id\":\"...\",\"reason\":\"...\",\"dialogue\":\"...\"}。不得选择列表外行动。"
        user = json.dumps({"decision_id": payload.get("decision_id"), "personality": payload.get("personality"), "goals": payload.get("goals"), "relevant_memories": payload.get("relevant_memories"), "relationships": payload.get("relationships"), "legal_actions": legal}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        aid = str(obj.get("action_id", ""))
        if aid not in ids:
            raise ProviderError("model selected illegal action")
        return {"decision_id": str(payload.get("decision_id", "")), "action_id": aid, "reason": str(obj.get("reason", ""))[:300], "dialogue": str(obj.get("dialogue", ""))[:300], "provider": self.name}

    def dialogue(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '你是修仙世界中绑定系统的宿主，用简短中文回应，只输出 JSON {"reply":"...","order":"none"}。order 只在玩家明确要求你行动时填 cultivate/rest/system_task/pause_pursuit，否则 none。'
        user = json.dumps({"message": payload.get("message"), "history": payload.get("history"), "personality": payload.get("personality"), "trust": payload.get("trust"), "relevant_memories": payload.get("relevant_memories")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        reply = str(obj.get("reply", "")).strip()
        if not reply:
            raise ProviderError("empty dialogue reply")
        order = str(obj.get("order", "none")).strip().lower()
        if order not in ("none", "cultivate", "rest", "system_task", "pause_pursuit"):
            order = "none"
        return {"reply": reply[:400], "order": order, "provider": self.name}

    def narrative(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '只输出 JSON {"text":"..."}。用小说笔法写一章 180 至 260 字的《境界纪事》，写突破当天的场景、心境与变化，不预判之后、不写具体数值。' if str(payload.get("mode", "")) == "realm_log" else "你是仙侠世界叙事者，只做氛围描写，不得改变事实或数值；使用人物姓名与地名，不要输出 char_/evt_ 等内部编号。只输出 JSON {\"text\":\"...\"}。"
        user = json.dumps({"event_type": payload.get("event_type"), "fallback_text": payload.get("fallback_text"), "facts": payload.get("facts")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        text = str(obj.get("text", "")).strip()
        if not text:
            raise ProviderError("empty narrative")
        return {"text": text[:500], "provider": self.name}

    def summarize(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        if str(payload.get("mode", "")) == "autobiography":
            system = '用第一人称“我”写一段 120 至 220 字的年记自述，语气克制，不虚构事实。只返回 JSON {"summary":"..."}。'
        else:
            system = '你是记忆整理器，将人物经历压缩为不超过 300 字的中文人生摘要，不得虚构事实。只输出 JSON {"summary":"..."}。'
        user = json.dumps({"character_name": payload.get("character_name"), "memories": payload.get("memories")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        summary = str(obj.get("summary", "")).strip()
        if not summary:
            raise ProviderError("empty summary")
        return {"summary": summary[:600], "provider": self.name}

    def flavor(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '只返回 JSON {"text":"..."}。mode=region 时写一句 30 至 60 字的当地风闻；mode=relationship 时从视角人物立场写一句人物评语；mode=battle 时写两句对战交锋对白，第一句对手说、第二句宿主说，用 | 分隔，不带姓名与旁白。'
        user = json.dumps({"mode": payload.get("mode"), "subject": payload.get("subject")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        text = str(obj.get("text", "")).strip()
        if not text:
            raise ProviderError("empty flavor")
        return {"text": text[:160], "provider": self.name}

    def scribe(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        system = '你是修仙世界书记官，只返回 JSON {"summary":"...","seeds":[{"kind":"opportunity|peril|windfall|insight|reunion","title":"4至8字","text":"20至50字小事","effect":{"cultivation":0,"health":0,"trust":0,"item":"","item_count":1}}]}。只写可能发生的小事，数值有界。'
        user = json.dumps({"hosts": payload.get("hosts"), "recent_events": payload.get("recent_events"), "regions": payload.get("regions")}, ensure_ascii=False)
        obj = _extract_json_block(self._chat(system, user))
        summary = str(obj.get("summary", "")).strip()
        if not summary:
            raise ProviderError("empty scribe summary")
        return {"summary": summary[:200], "seeds": _clean_seed_list(obj.get("seeds", [])), "provider": self.name}


def with_request_key(provider: BaseProvider, api_key: str) -> BaseProvider:
    """Return a provider view using a per-request key when the provider supports it.

    The key is held only in memory for the duration of this request; it is never
    logged, echoed in responses, or written to disk. Falls back to the provider's
    own environment-variable key when no request key is supplied.
    """
    key = str(api_key or "").strip()
    if not key or not isinstance(provider, OpenAICompatibleProvider):
        return provider
    try:
        clone = copy.copy(provider)
        clone._api_key = key
        return clone
    except Exception:
        return provider


def make_provider(name: str = "", base_url: str = "", model: str = "", timeout: float = 30.0) -> BaseProvider:
    provider = (name or os.environ.get("AI_PROVIDER") or "rule").strip().lower()
    if provider == "mock":
        return MockProvider()
    if provider == "ollama":
        return OllamaProvider(base_url, model, timeout)
    if provider in ("openai", "openai_compatible", "openai-compatible"):
        return OpenAICompatibleProvider(base_url, model, timeout)
    return RuleBasedProvider()


def provider_info(provider: BaseProvider) -> Dict[str, Any]:
    info = {"status": "ok", "provider": provider.name, "time": int(time.time())}
    if isinstance(provider, (OllamaProvider, OpenAICompatibleProvider)):
        info["model"] = provider.model
        info["base_url"] = provider.base_url
    else:
        info["model"] = "deterministic"
    return info
