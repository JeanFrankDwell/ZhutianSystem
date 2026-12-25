"""Stdlib-only HTTP server exposing the same AI service endpoints as app.py.

Useful when FastAPI is not installed yet. Supports rule/mock providers and
ollama/openai_compatible providers using urllib (see providers.py).

Usage:
  python ai_service/server_stdlib.py --host 127.0.0.1 --port 8765 --provider mock
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import service  # noqa: E402
from providers import make_provider, with_request_key  # noqa: E402

MAX_BODY = 256 * 1024


class Handler(BaseHTTPRequestHandler):
    provider = None
    server_version = "ZhutianAIService/0.5"

    def log_message(self, fmt, *args):  # suppress default access log spam; never log payloads/keys
        return

    def _send(self, code: int, data: dict):
        raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(raw)
        self.close_connection = True

    def do_GET(self):
        if os.environ.get("AI_VERBOSE"):
            print("GET", self.path, flush=True)
        if self.path.split("?")[0] == "/health":
            code, data = service.health(self.provider)
            self._send(code, data)
        else:
            self._send(404, {"error": "not found"})

    def do_POST(self):
        path = self.path.split("?")[0]
        if os.environ.get("AI_VERBOSE"):
            print("POST", path, flush=True)
        routes = {
            "/decision": service.handle_decision,
            "/dialogue": service.handle_dialogue,
            "/narrative": service.handle_narrative,
            "/memory/summarize": service.handle_memory_summarize,
            "/flavor": service.handle_flavor,
            "/scribe": service.handle_scribe,
        }
        handler = routes.get(path)
        if handler is None:
            self._send(404, {"error": "not found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0") or "0")
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_BODY:
            self._send(413 if length > MAX_BODY else 400, {"error": "invalid body length"})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception:
            self._send(400, {"error": "invalid JSON"})
            return
        # 游戏内「AI 设置」输入的密钥只经请求头传入并在本次请求内存中使用，不打印、不落盘。
        request_key = self.headers.get("X-AI-Provider-Key", "") or ""
        provider = with_request_key(self.provider, request_key)
        code, data = handler(payload, provider)
        self._send(code, data)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=int(os.environ.get("AI_PORT", "8765")))
    parser.add_argument("--provider", default=os.environ.get("AI_PROVIDER", "rule"))
    parser.add_argument("--base-url", default=os.environ.get("AI_BASE_URL", ""))
    parser.add_argument("--model", default=os.environ.get("AI_MODEL", ""))
    args = parser.parse_args()
    Handler.provider = make_provider(args.provider, args.base_url, args.model, float(os.environ.get("AI_TIMEOUT", "30")))
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print("AI service listening on http://%s:%d provider=%s" % (args.host, args.port, Handler.provider.name), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
