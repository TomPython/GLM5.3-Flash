#!/usr/bin/env python3
"""Smoke-test direct answers, GLM tool parsing, SSE tool calls and tool results."""

from __future__ import annotations

import argparse
import json
import urllib.request
from typing import Any


MODEL = "GLM-5.3-Flash"
TOOL = {
    "type": "function",
    "function": {
        "name": "get_current_time",
        "description": "Return the current time for one timezone.",
        "parameters": {
            "type": "object",
            "properties": {"timezone": {"type": "string"}},
            "required": ["timezone"],
            "additionalProperties": False,
        },
    },
}


def post(port: int, payload: dict[str, Any]) -> dict[str, Any]:
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json; charset=utf-8"},
    )
    with urllib.request.urlopen(request, timeout=900) as response:
        return json.load(response)


def base(messages: list[dict[str, Any]]) -> dict[str, Any]:
    return {
        "model": MODEL,
        "messages": messages,
        "temperature": 0.0,
        "max_tokens": 256,
        "stream": False,
        "chat_template_kwargs": {"enable_thinking": False},
    }


def parse_tool_call(message: dict[str, Any]) -> tuple[bool, dict[str, Any] | None]:
    calls = message.get("tool_calls") or []
    if not calls:
        return False, None
    function = calls[0].get("function") or {}
    raw = function.get("arguments") or "{}"
    arguments = json.loads(raw) if isinstance(raw, str) else raw
    valid = function.get("name") == "get_current_time" and arguments.get("timezone") == "UTC"
    return valid, calls[0]


def stream_tool(port: int, payload: dict[str, Any]) -> dict[str, Any]:
    payload = dict(payload)
    payload["stream"] = True
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    names: dict[int, str] = {}
    arguments: dict[int, str] = {}
    events = 0
    reasoning = ""
    finish_reason = None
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
            choice = (event.get("choices") or [{}])[0]
            delta = choice.get("delta") or {}
            reasoning += delta.get("reasoning_content") or ""
            finish_reason = choice.get("finish_reason") or finish_reason
            for call in delta.get("tool_calls") or []:
                index = call.get("index", 0)
                function = call.get("function") or {}
                names[index] = names.get(index, "") + (function.get("name") or "")
                arguments[index] = arguments.get(index, "") + (function.get("arguments") or "")
    parsed = json.loads(arguments.get(0, "{}"))
    valid = names.get(0) == "get_current_time" and parsed.get("timezone") == "UTC" and not reasoning
    return {"valid": valid, "events": events, "name": names.get(0), "arguments": parsed, "finish_reason": finish_reason}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=30000)
    args = parser.parse_args()

    direct_payload = base([
        {"role": "system", "content": "你是工作代理，不输出思考过程。"},
        {"role": "user", "content": "只回答：42"},
    ])
    direct_result = post(args.port, direct_payload)
    direct_message = direct_result["choices"][0]["message"]
    direct_ok = "42" in (direct_message.get("content") or "") and not (direct_message.get("reasoning_content") or "")

    tool_payload = base([
        {"role": "system", "content": "需要工具时必须调用工具，不要猜测结果，不输出思考过程。"},
        {"role": "user", "content": "必须调用 get_current_time 查询 UTC 时间。"},
    ])
    tool_payload.update({"tools": [TOOL], "tool_choice": "auto"})
    tool_result = post(args.port, tool_payload)
    tool_message = tool_result["choices"][0]["message"]
    tool_ok, call = parse_tool_call(tool_message)
    tool_ok = tool_ok and not (tool_message.get("reasoning_content") or "")
    stream_result = stream_tool(args.port, tool_payload)

    roundtrip_messages = list(tool_payload["messages"])
    roundtrip_messages.append(tool_message)
    roundtrip_messages.append({
        "role": "tool",
        "tool_call_id": call.get("id") if call else "missing",
        "name": "get_current_time",
        "content": json.dumps({"timezone": "UTC", "time": "12:34"}),
    })
    roundtrip = post(args.port, base(roundtrip_messages))
    roundtrip_message = roundtrip["choices"][0]["message"]
    roundtrip_ok = "12:34" in (roundtrip_message.get("content") or "") and not (roundtrip_message.get("reasoning_content") or "")

    report = {
        "direct": {"valid": direct_ok, "content": direct_message.get("content")},
        "tool_nonstream": {"valid": tool_ok, "tool_calls": tool_message.get("tool_calls")},
        "tool_stream": stream_result,
        "tool_roundtrip": {"valid": roundtrip_ok, "content": roundtrip_message.get("content")},
    }
    report["passed"] = all((direct_ok, tool_ok, stream_result["valid"], roundtrip_ok))
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if report["passed"] else 2


if __name__ == "__main__":
    raise SystemExit(main())
