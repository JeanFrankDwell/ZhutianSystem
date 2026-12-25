"""Request routing/validation core shared by FastAPI app and stdlib fallback server."""
from __future__ import annotations

from typing import Any, Dict, Tuple

from providers import BaseProvider, ProviderError, RuleBasedProvider, _legal_actions, _persona_style, provider_info


def _error(msg: str, code: int = 400) -> Tuple[int, Dict[str, Any]]:
    return code, {"error": msg}


def health(provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    return 200, provider_info(provider)


def _require(payload: Any, keys) -> str:
    if not isinstance(payload, dict):
        return "request body must be a JSON object"
    for k in keys:
        if k not in payload:
            return "missing field: %s" % k
    return ""


def _with_fallback(provider: BaseProvider, fn_name: str, payload: Dict[str, Any]) -> Tuple[int, Dict[str, Any]]:
    try:
        fn = getattr(provider, fn_name)
        result = fn(payload)
        if not isinstance(result, dict):
            raise ProviderError("provider returned non-object")
        return 200, result
    except ProviderError as exc:
        # fallback rule provider; never leak keys/headers in errors
        try:
            result = getattr(RuleBasedProvider(), fn_name)(payload)
        except ProviderError as exc2:
            return _error(str(exc2), 400)
        result["fallback"] = True
        result["fallback_reason"] = str(exc)[:120]
        return 200, result
    except Exception as exc:
        try:
            result = getattr(RuleBasedProvider(), fn_name)(payload)
        except ProviderError as exc2:
            return _error(str(exc2), 400)
        result["fallback"] = True
        result["fallback_reason"] = type(exc).__name__
        return 200, result


def handle_decision(payload: Any, provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    err = _require(payload, ["request_id", "world_id", "character_id", "decision_id", "state_revision", "personality", "goals", "relevant_memories", "relationships", "legal_actions"])
    if err:
        return _error(err, 422)
    try:
        _legal_actions(payload)
    except ProviderError as exc:
        return _error(str(exc), 422)
    code, result = _with_fallback(provider, "decide", payload)
    if code == 200:
        # Service output must always be a legal action.
        try:
            legal_ids = [str(a["action_id"]) for a in _legal_actions(payload)]
        except ProviderError:
            legal_ids = []
        if str(result.get("action_id", "")) not in legal_ids:
            fallback = RuleBasedProvider().decide(payload)
            fallback["fallback"] = True
            fallback["fallback_reason"] = "illegal_action_from_provider"
            result = fallback
        result["decision_id"] = str(payload.get("decision_id", ""))
        result["action_id"] = str(result.get("action_id", ""))
        result["reason"] = str(result.get("reason", ""))[:400]
        result["dialogue"] = str(result.get("dialogue", ""))[:400]
        if payload.get("targets"):
            result["target_id"] = str(result.get("target_id", ""))[:64]
            result["goal"] = str(result.get("goal", ""))[:60]
    return code, result


def handle_dialogue(payload: Any, provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    err = _require(payload, ["request_id", "world_id", "character_id", "message"])
    if err:
        return _error(err, 422)
    code, result = _with_fallback(provider, "dialogue", payload)
    if code == 200:
        result["reply"] = str(result.get("reply", "") or ("（%s）我在听。" % _persona_style(payload.get("personality", ""))))[:500]
        order = str(result.get("order", "none") or "none").strip().lower()
        result["order"] = order if order in ("none", "cultivate", "rest", "system_task", "pause_pursuit") else "none"
        result["request_id"] = str(payload.get("request_id", ""))
    return code, result


def handle_narrative(payload: Any, provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    err = _require(payload, ["request_id", "world_id", "event_type"])
    if err:
        return _error(err, 422)
    code, result = _with_fallback(provider, "narrative", payload)
    if code == 200:
        result["text"] = str(result.get("text", ""))[:600]
        result["request_id"] = str(payload.get("request_id", ""))
    return code, result


def handle_memory_summarize(payload: Any, provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    err = _require(payload, ["request_id", "world_id", "character_id", "memories"])
    if err:
        return _error(err, 422)
    code, result = _with_fallback(provider, "summarize", payload)
    if code == 200:
        result["summary"] = str(result.get("summary", ""))[:800]
        result["request_id"] = str(payload.get("request_id", ""))
    return code, result


def handle_flavor(payload: Any, provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    err = _require(payload, ["request_id", "world_id", "mode", "subject"])
    if err:
        return _error(err, 422)
    code, result = _with_fallback(provider, "flavor", payload)
    if code == 200:
        result["text"] = str(result.get("text", ""))[:160]
        result["request_id"] = str(payload.get("request_id", ""))
    return code, result


def handle_scribe(payload: Any, provider: BaseProvider) -> Tuple[int, Dict[str, Any]]:
    err = _require(payload, ["request_id", "world_id"])
    if err:
        return _error(err, 422)
    code, result = _with_fallback(provider, "scribe", payload)
    if code == 200:
        from providers import _clean_seed_list
        result["summary"] = str(result.get("summary", ""))[:200]
        result["seeds"] = _clean_seed_list(result.get("seeds", []))
        result["request_id"] = str(payload.get("request_id", ""))
    return code, result
