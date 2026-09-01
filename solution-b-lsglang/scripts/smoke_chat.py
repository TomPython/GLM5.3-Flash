#!/usr/bin/env python3
"""Smoke-test Chinese answers, multi-turn continuity and SSE output."""

from __future__ import annotations

import argparse
import json
import urllib.request
from typing import Any


MODEL = "GLM-5.3-Flash"


def payload(messages: list[dict[str, str]], stream: bool = False) -> dict[str, Any]:
    return {
        "model": MODEL,
        "messages": messages,
        "temperature": 0.0,
        "max_tokens": 256,
        "stream": stream,
        "chat_template_kwargs": {"enable_thinking": False},
    }


def post(port: int, body: dict[str, Any]) -> dict[str, Any]:
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json; charset=utf-8"},
    )
    with urllib.request.urlopen(request, timeout=900) as response:
        return json.load(response)


def stream(port: int, body: dict[str, Any]) -> tuple[str, int, str]:
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json; charset=utf-8"},
    )
    content = ""
    reasoning = ""
    events = 0
    with urllib.request.urlopen(request, timeout=900) as response:
        for raw_line in response:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line.startswith("data: "):
                continue
            data = line[6:]
            if data == "[DONE]":
                break
            event = json.loads(data)
            events += 1
            delta = (event.get("choices") or [{}])[0].get("delta") or {}
            content += delta.get("content") or ""
            reasoning += delta.get("reasoning_content") or ""
    return content, events, reasoning


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=30001)
    args = parser.parse_args()

    direct = post(args.port, payload([
        {"role": "system", "content": "请用简洁自然的中文回答，不输出思考过程。"},
        {"role": "user", "content": "用一句话解释为什么雨后空气更清新。"},
    ]))
    direct_message = direct["choices"][0]["message"]
    direct_ok = bool(direct_message.get("content")) and not (direct_message.get("reasoning_content") or "")

    continuity = post(args.port, payload([
        {"role": "system", "content": "记住对话中的事实，不输出思考过程。"},
        {"role": "user", "content": "我的代号是青岚。"},
        {"role": "assistant", "content": "好的，我记住了。"},
        {"role": "user", "content": "我的代号是什么？只回答代号。"},
    ]))
    continuity_message = continuity["choices"][0]["message"]
    continuity_ok = "青岚" in (continuity_message.get("content") or "") and not (continuity_message.get("reasoning_content") or "")

    stream_body = payload([
        {"role": "system", "content": "请用中文回答，不输出思考过程。"},
        {"role": "user", "content": "列出三种常见的云。"},
    ], stream=True)
    stream_content, events, stream_reasoning = stream(args.port, stream_body)
    stream_ok = bool(stream_content) and events > 1 and not stream_reasoning

    report = {
        "direct": {"valid": direct_ok, "content": direct_message.get("content")},
        "continuity": {"valid": continuity_ok, "content": continuity_message.get("content")},
        "stream": {"valid": stream_ok, "events": events, "content": stream_content},
        "passed": direct_ok and continuity_ok and stream_ok,
    }
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report["passed"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
