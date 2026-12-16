"""Capture a real Codex TUI against a local, deterministic Responses fixture.
Run from the clone with uv run --no-project --with pyte==0.8.2 assets/capture-codex.py.
"""

import argparse
import hashlib
import fcntl
import http.server
import json
import os
import pty
import select
import shutil
import signal
import struct
import subprocess
import tempfile
import termios
import threading
import time
from pathlib import Path

import pyte

parser = argparse.ArgumentParser()
parser.add_argument(
    "mode",
    nargs="?",
    default="mountainlabs",
    choices=["essential", "compact", "mountainlabs", "diagnostic"],
)
mode = parser.parse_args().mode
root = Path(__file__).resolve().parents[1]
os.chdir(root)
preset = subprocess.check_output(
    ["bash", "install.sh", "--codex", "--print"], text=True
)
cli = shutil.which("codex")
if not cli:
    raise SystemExit("Install Codex CLI to refresh the terminal capture.")


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        for name, mins, used in [("primary", 300, 23), ("secondary", 10080, 41)]:
            self.send_header("x-codex-" + name + "-used-percent", str(used))
            self.send_header("x-codex-" + name + "-window-minutes", str(mins))
            self.send_header(
                "x-codex-" + name + "-reset-at",
                str(int(time.time()) + (7980 if mins == 300 else 298800)),
            )
        self.end_headers()
        msg = dict(
            type="message",
            id="msg_demo",
            role="assistant",
            content=[dict(type="output_text", text="Ready.")],
        )
        for event in [
            dict(type="response.created", response=dict(id="resp_demo")),
            dict(type="response.output_item.done", item=msg),
            dict(
                type="response.completed",
                response=dict(
                    id="resp_demo",
                    usage=dict(
                        input_tokens=64000, output_tokens=100, total_tokens=64100
                    ),
                ),
            ),
        ]:
            self.wfile.write(("data: " + json.dumps(event) + "\n\n").encode())


server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with tempfile.TemporaryDirectory(dir=root) as tmp:
    home = Path(tmp).resolve()
    work = home / "my-project"
    work.mkdir()
    env = dict(
        HOME=str(home),
        CODEX_HOME=str(home / ".codex"),
        PATH=os.environ["PATH"],
        TERM="xterm-256color",
        COLORTERM="truecolor",
        LANG="en_US.UTF-8",
    )
    for args in (
        ["init", "-q", "-b", "main"],
        [
            "-c",
            "user.name=Demo",
            "-c",
            "user.email=demo@example.com",
            "commit",
            "--allow-empty",
            "-qm",
            "base",
        ],
        ["checkout", "-qb", "feature/footer"],
    ):
        subprocess.run(["git", *args], cwd=work, env=env, check=True)
    (work / "README.md").write_text("Demo\n" * 18)
    subprocess.run(["git", "add", "README.md"], cwd=work, env=env, check=True)
    subprocess.run(
        [
            "git",
            "-c",
            "user.name=Demo",
            "-c",
            "user.email=demo@example.com",
            "commit",
            "-qm",
            "demo",
        ],
        cwd=work,
        env=env,
        check=True,
    )
    config = home / ".codex/config.toml"
    config.parent.mkdir()
    config.write_text(
        f'''model = "gpt-6.1-sol"
model_provider = "fixture"
model_reasoning_effort = "high"
check_for_update_on_startup = false
[model_providers.fixture]
name = "Fixture"
base_url = "http://127.0.0.1:{server.server_port}/v1"
wire_api = "responses"
[projects."{work}"]
trust_level = "trusted"
[tui]
screen_reader_detection_done = true
'''
    )
    subprocess.run(
        ["bash", "install.sh", "--codex", mode, "--title"],
        check=True,
        env={**env, **{k: v for k, v in os.environ.items() if k.startswith("UV_")}},
    )
    cols, rows = (
        {"compact": 80, "essential": 128, "mountainlabs": 152, "diagnostic": 200}[mode],
        24,
    )
    screen = pyte.Screen(cols, rows)
    stream = pyte.ByteStream(screen)
    pid, fd = pty.fork()
    if not pid:
        os.chdir(work)
        fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
        os.execve(cli, [cli, "--no-daemon", "--no-alt-screen", "Ready?"], env)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        start = time.monotonic()
        while time.monotonic() - start < 7:
            if not select.select([fd], [], [], 0.1)[0]:
                continue
            buf = os.read(fd, 65536)
            if not buf:
                break
            stream.feed(buf)
            if b"\x1b[6n" in buf:
                os.write(
                    fd, f"\x1b[{screen.cursor.y + 1};{screen.cursor.x + 1}R".encode()
                )
            if b"\x1b[c" in buf:
                os.write(fd, b"\x1b[?1;2c")
        print("\n".join(line.rstrip() for line in screen.display).strip())
        index = next(
            (
                i
                for i, line in enumerate(screen.display)
                if ("Context " in line and "weekly " in line)
                or ("ctx " in line and "wk " in line)
            ),
            None,
        )
        if index is None or index < 3 or "Ask Codex" not in screen.display[index - 2]:
            raise SystemExit(
                "Expected Codex prompt and footer missing. Capture unchanged."
            )
        print("Title:", screen.title)
        line = screen.display[index].rstrip()
        expected = {
            "compact": "feature/footer",
            "mountainlabs": "↻",
            "diagnostic": "approval:",
            "essential": "weekly ",
        }
        if expected[mode] not in line or line.endswith("…"):
            raise SystemExit("Missing or truncated footer. Capture unchanged.")
        capture = dict(
            version=subprocess.check_output(
                [cli, "--version"], text=True, env=env
            ).strip(),
            mode=mode,
            provider_sha256=hashlib.sha256(
                (root / "codex_statusline.py").read_bytes()
            ).hexdigest()
            if mode != "essential"
            else None,
            preset=json.loads(preset.split("=", 1)[1]),
            rows=[],
        )
        for y in range(index - 3, index + 2):
            runs = []
            for x, char in enumerate(screen.display[y].rstrip()):
                cell = screen.buffer[y][x]
                if not runs or runs[-1][:2] != [cell.fg, cell.bold]:
                    runs.append([cell.fg, cell.bold, ""])
                runs[-1][2] += char
            capture["rows"].append(runs)
        (root / f"assets/codex-{mode}.json").write_text(
            json.dumps(capture, ensure_ascii=False, indent=2) + "\n"
        )
    finally:
        server.shutdown()
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
        os.close(fd)
