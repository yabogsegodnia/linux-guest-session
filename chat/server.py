#!/usr/bin/env python3
"""Help chat for the guest session: Claude Code in print mode with no tools and no owner settings.

Runs as the owner (systemd user unit) on 127.0.0.1 only; the guest's browser opens it as an app window.
If ~/.config/guest-chat/oauth-token exists (from `claude setup-token`), it is used with a separate
config dir, so the owner's account details never reach the model context.

Environment: GUEST_CHAT_CLAUDE (path to the claude binary), GUEST_CHAT_MODEL (default haiku),
GUEST_CHAT_PROMPT (path to the system prompt, default system-prompt.md next to this file).
"""
import json
import os
import shutil
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
PORT = 8765
ALLOWED_HOSTS = {f"127.0.0.1:{PORT}", f"localhost:{PORT}"}
CLAUDE = os.environ.get("GUEST_CHAT_CLAUDE") or shutil.which("claude") or str(Path.home() / ".local/bin/claude")
MODEL = os.environ.get("GUEST_CHAT_MODEL", "haiku")
TOKEN_FILE = Path.home() / ".config/guest-chat/oauth-token"
STATE = Path.home() / ".local/share/guest-chat"
MAX_CHARS = 4000
MAX_TURNS = 20
SYSTEM = Path(os.environ.get("GUEST_CHAT_PROMPT", HERE / "system-prompt.md")).read_text()
PAGE = (HERE / "index.html").read_bytes()


def ask(messages):
    convo = "\n\n".join(
        ("Guest: " if m["role"] == "user" else "Assistant: ") + m["text"]
        for m in messages[-MAX_TURNS:]
    )
    prompt = f"{convo}\n\nReply to the guest's last message."
    env = dict(os.environ, CLAUDE_CODE_DISABLE_AUTO_MEMORY="1")
    if TOKEN_FILE.exists():
        env["CLAUDE_CONFIG_DIR"] = str(STATE / "claude")
        env["CLAUDE_CODE_OAUTH_TOKEN"] = TOKEN_FILE.read_text().strip()
    cmd = [CLAUDE, "-p", "--model", MODEL, "--tools", "", "--setting-sources", "",
           "--strict-mcp-config", "--disable-slash-commands",
           "--no-session-persistence", "--system-prompt", SYSTEM]
    (STATE / "cwd").mkdir(parents=True, exist_ok=True)
    r = subprocess.run(cmd, input=prompt, capture_output=True, text=True,
                       timeout=180, cwd=STATE / "cwd", env=env)
    if r.returncode != 0 or not r.stdout.strip():
        print(f"claude exit {r.returncode}: {r.stderr[-500:]}", file=sys.stderr, flush=True)
        return None
    return r.stdout.strip()


def valid(messages):
    return (isinstance(messages, list) and messages
            and all(isinstance(m, dict) and m.get("role") in ("user", "assistant")
                    and isinstance(m.get("text"), str) and 0 < len(m["text"]) <= MAX_CHARS
                    for m in messages)
            and messages[-1]["role"] == "user")


class Handler(BaseHTTPRequestHandler):
    def send(self, code, body, ctype="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.headers.get("Host") not in ALLOWED_HOSTS or self.path != "/":
            return self.send(404, b"{}")
        self.send(200, PAGE, "text/html; charset=utf-8")

    def do_POST(self):
        # Host and Content-Type checks keep web pages in the guest's browser out.
        if (self.headers.get("Host") not in ALLOWED_HOSTS or self.path != "/api/chat"
                or self.headers.get("Content-Type") != "application/json"):
            return self.send(403, b"{}")
        try:
            length = int(self.headers.get("Content-Length", 0))
            messages = json.loads(self.rfile.read(min(length, 200_000)))["messages"]
        except (ValueError, KeyError, TypeError):
            return self.send(400, b'{"error":"bad request"}')
        if not valid(messages):
            return self.send(400, b'{"error":"bad request"}')
        try:
            answer = ask(messages)
        except subprocess.TimeoutExpired:
            answer = None
        if answer is None:
            return self.send(502, b'{"error":"The assistant is not available right now. Try again in a minute."}')
        self.send(200, json.dumps({"answer": answer}).encode())

    def log_message(self, fmt, *args):
        pass  # keep guest questions out of the journal


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
