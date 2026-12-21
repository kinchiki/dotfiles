"""固定ダミー差分の検証だけを公開するローカル stdio MCP サーバー。"""

import json
import subprocess
import sys


WRAPPER = "/Users/akito.naito/.codex-review/bin/claude-review-smoke"
EXPECTED = "SMOKE_OK: STATUS_CHANGE: draft -> ready"
TOOL = {
    "name": "claude_review_smoke",
    "description": "Run Claude Code once with a fixed synthetic diff. No repository input.",
    "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
}


def smoke():
    try:
        result = subprocess.run(
            [WRAPPER, "--smoke"],
            cwd="/", env={"PATH": "/usr/bin:/bin"},
            stdin=subprocess.DEVNULL, capture_output=True, timeout=120,
        )
    except subprocess.TimeoutExpired:
        return "SMOKE_FAILED: timeout"
    except OSError:
        return "SMOKE_FAILED: cannot start wrapper"
    # Claude の応答や任意の診断出力は MCP に転送しない。
    if result.returncode == 0 and result.stdout.strip() == EXPECTED.encode():
        return EXPECTED
    if b"Not logged in" in result.stderr:
        return "SMOKE_FAILED: Not logged in"
    return f"SMOKE_FAILED: wrapper exit {result.returncode}"


def dispatch(method, params):
    if method == "initialize":
        version = params.get("protocolVersion")
        if version not in ("2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"):
            version = "2025-11-25"
        return {"result": {
            "protocolVersion": version,
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "claude-review-smoke", "version": "0.1.0"},
        }}
    if method == "ping":
        return {"result": {}}
    if method == "tools/list":
        return {"result": {"tools": [TOOL]}}
    if method == "tools/call":
        if (params.get("name") != TOOL["name"] or params.get("arguments", {}) != {}
                or params.keys() - {"name", "arguments", "_meta"}):
            return {"error": {"code": -32602, "message": "Expected claude_review_smoke without arguments"}}
        message = smoke()
        return {"result": {
            "isError": message != EXPECTED,
            "content": [{"type": "text", "text": message}],
        }}
    return {"error": {"code": -32601, "message": "Method not found"}}


def main():
    for line in sys.stdin.buffer:
        try:
            request = json.loads(line)
        except ValueError:
            request = None
        if not isinstance(request, dict) or request.get("jsonrpc") != "2.0":
            continue
        if type(request.get("id")) not in (int, str):
            continue
        params = request.get("params", {})
        if not isinstance(params, dict):
            reply = {"error": {"code": -32602, "message": "Expected object params"}}
        else:
            reply = dispatch(request.get("method"), params)
        print(json.dumps({"jsonrpc": "2.0", "id": request["id"], **reply}), flush=True)


if __name__ == "__main__":
    main()
