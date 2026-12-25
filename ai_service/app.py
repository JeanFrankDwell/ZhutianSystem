"""Optional AI service (FastAPI) for 《诸天系统供应商》.

Start (after installing requirements):
  pip install -r ai_service/requirements.txt
  uvicorn app:app --app-dir ai_service --host 127.0.0.1 --port 8765

Provider selection via environment variables (see README.md). API keys come from
the request header or environment variables and are never logged or returned.
This service never accesses game saves; the Godot client validates all results.
"""
from __future__ import annotations

import os
from fastapi import Body, FastAPI, Header
from fastapi.responses import JSONResponse

import service
from providers import make_provider, with_request_key

app = FastAPI(title="诸天系统供应商 AI Service", version="0.5")
_provider = make_provider(
    os.environ.get("AI_PROVIDER", "rule"),
    os.environ.get("AI_BASE_URL", ""),
    os.environ.get("AI_MODEL", ""),
    float(os.environ.get("AI_TIMEOUT", "30")),
)


def _json(code: int, data: dict) -> JSONResponse:
    return JSONResponse(status_code=code, content=data)


@app.get("/health")
def health():
    code, data = service.health(_provider)
    return _json(code, data)


@app.post("/decision")
def decision(payload: dict = Body(...), x_ai_provider_key: str = Header(default="")):
    code, data = service.handle_decision(payload, with_request_key(_provider, x_ai_provider_key))
    return _json(code, data)


@app.post("/dialogue")
def dialogue(payload: dict = Body(...), x_ai_provider_key: str = Header(default="")):
    code, data = service.handle_dialogue(payload, with_request_key(_provider, x_ai_provider_key))
    return _json(code, data)


@app.post("/narrative")
def narrative(payload: dict = Body(...), x_ai_provider_key: str = Header(default="")):
    code, data = service.handle_narrative(payload, with_request_key(_provider, x_ai_provider_key))
    return _json(code, data)


@app.post("/memory/summarize")
def memory_summarize(payload: dict = Body(...), x_ai_provider_key: str = Header(default="")):
    code, data = service.handle_memory_summarize(payload, with_request_key(_provider, x_ai_provider_key))
    return _json(code, data)


@app.post("/flavor")
def flavor(payload: dict = Body(...), x_ai_provider_key: str = Header(default="")):
    code, data = service.handle_flavor(payload, with_request_key(_provider, x_ai_provider_key))
    return _json(code, data)


@app.post("/scribe")
def scribe(payload: dict = Body(...), x_ai_provider_key: str = Header(default="")):
    code, data = service.handle_scribe(payload, with_request_key(_provider, x_ai_provider_key))
    return _json(code, data)
