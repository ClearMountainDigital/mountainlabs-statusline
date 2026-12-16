"""Local MountainLabs statusline provider. No transcript or account-file access."""

import argparse
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import time

URI = "ui://mountainlabs/footer"
STATE = "com.openai/codex-statusline-state"
MODES = ("compact", "mountainlabs", "diagnostic")
COLORS = dict(
    SAGE="#96c8a5",
    RUST="#e28a4a",
    RED="#ee6c64",
    SKY="#96b4cd",
    CREAM="#f2f2f2",
    DIM="#9e9e96",
)


def settings():
    # Read literal assignments only. Never execute a shell in the MCP process.
    path = Path(
        os.getenv("MOUNTAINLABS_STATUSLINE_CONFIG")
        or Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config")
        / "mountainlabs-statusline/config"
    )
    values = {}
    try:
        for line in path.read_text().splitlines():
            key, _, value = line.partition("=")
            values[key.strip()] = value.split("#", 1)[0].strip().strip("\"'")
    except (OSError, UnicodeError):
        pass
    palette = COLORS.copy()
    for key in palette:
        value = os.getenv(key, values.get(key, ""))
        if re.fullmatch(r"\d{1,3};\d{1,3};\d{1,3}", value):
            rgb = tuple(map(int, value.split(";")))
            if max(rgb) <= 255:
                palette[key] = "#%02x%02x%02x" % rgb
    try:
        warn, danger = [
            int(os.getenv(k, values.get(k, d)))
            for k, d in [("CTX_WARN_PCT", 70), ("CTX_DANGER_PCT", 90)]
        ]
        if 0 <= warn < danger <= 100:
            return palette, warn, danger
    except ValueError:
        pass
    return palette, 70, 90


def short(s, size=18):
    s = "".join(c for c in str(s or "") if c.isprintable())
    return s if len(s) <= size else s[: size - 1] + "…"


def git_summary(cwd):
    if not cwd or not os.path.isabs(cwd):
        return ""
    try:
        out = subprocess.check_output(
            [
                "git",
                "--no-optional-locks",
                "-C",
                cwd,
                "status",
                "--porcelain=v2",
                "--branch",
                "--untracked-files=all",
            ],
            stderr=subprocess.DEVNULL,
            timeout=0.6,
            text=True,
            errors="replace",
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    head = oid = ""
    counts = [0] * 6
    for line in out.splitlines():
        if line.startswith("# branch.head "):
            head = line[14:]
        elif line.startswith("# branch.oid "):
            oid = line[13:20]
        elif line.startswith("# branch.ab "):
            counts[:2] = [abs(int(x)) for x in line.split()[2:4]]
        elif line.startswith(("1 ", "2 ")):
            counts[2] += line[2] != "."
            counts[3] += line[3] != "."
        elif line.startswith("? "):
            counts[4] += 1
        elif line.startswith("u "):
            counts[5] += 1
    branch = oid if head == "(detached)" else head
    stats = " ".join(f"{k}{v}" for k, v in zip("↑↓+✎…!", counts) if v)
    return f"⑂ {short(branch)} {stats or '✓'}" if branch else ""


def duration(seconds):
    m = max(1, math.ceil(seconds / 60))
    return (
        f"{m // 1440}d{m % 1440 // 60}h"
        if m >= 1440
        else (f"{m // 60}h{m % 60:02}m" if m >= 60 else f"{m}m")
    )


def tokens(n):
    return (
        f"{n / 1e6:g}M"
        if n >= 1000000
        else (f"{n / 1000:.1f}k".replace(".0k", "k") if n >= 1000 else str(n))
    )


class Footer:
    def __init__(self, mode):
        self.mode = mode
        self.colors, self.warn, self.danger = settings()
        self.repo = (None, 0, "")
        self.samples = {}

    def forecast(self, key, used, reset, now):
        # Estimate only within a single observed rolling window. A falling
        # percentage, reset change, or idle gap invalidates the baseline.
        start, base, last, prev = self.samples.get(key, (now, used, now, used))
        if now - last > 120 or now < last or used < prev:
            start, base = now, used
        self.samples = {
            k: v for k, v in self.samples.items() if k[-1] > now and now - v[2] <= 120
        }
        self.samples[key] = (start, base, now, used)
        if now - start >= 300 and used - base >= 2 and used < 100:
            eta = (100 - used) * (now - start) / (used - base)
            if now + eta < reset:
                return " ~full in " + duration(eta)
        return ""

    def render(self, state, now=None):
        now = time.time() if now is None else now
        t = state.get("thread") or {}
        model = t.get("model") or {}
        usage = t.get("usage") or {}
        ctx = usage.get("context") or {}
        cwd = (t.get("workspace") or {}).get("cwd")
        compact = self.mode == "compact"
        diag = self.mode == "diagnostic"
        fields = []

        def add(value, color="CREAM"):
            if value:
                fields.append(
                    dict(
                        type="text",
                        props=dict(color=self.colors[color]),
                        children=[value],
                    )
                )

        def gauge(label, pct, width, extra=""):
            color = (
                "RED" if pct >= self.danger else "RUST" if pct >= self.warn else "SAGE"
            )
            filled = min(width, max(int(pct > 0), round(width * pct / 100)))
            bar = "" if compact or diag else "█" * filled + "░" * (width - filled) + " "
            amount = f"{pct:.1f}".rstrip("0").rstrip(".")
            add(f"{label} {bar}{amount}%" + extra, color)

        name = short(model.get("display_name") or model.get("id") or "Codex")
        effort = short(model.get("reasoning_level"), 8)
        add(("▲ " + name + " " + effort).rstrip(), "SKY")
        perms = t.get("permissions") or {}
        policy = (t.get("approval") or {}).get("policy")
        if (
            perms.get("type") == "disabled"
            or (perms.get("file_system") or {}).get("type") == "unrestricted"
        ):
            add(
                "! full access"
                if perms.get("type") == "disabled"
                else "! unrestricted FS",
                "RED",
            )
        elif diag:
            add(short(perms.get("display_name")), "RUST")
        if policy == "never" or (policy and diag):
            add("approval:" + short(policy), "RUST")
        if diag:
            add(short(model.get("provider")), "DIM")
            total = usage.get("total") or {}
            for label, key in [
                ("in", "total_input_tokens"),
                ("out", "output_tokens"),
                ("cached", "cache_read_input_tokens"),
            ]:
                if total.get(key) is not None:
                    add(label + " " + tokens(total[key]), "SKY")
        pct = ctx.get("used_percentage")
        size = ctx.get("context_window_size")
        used = ctx.get("used_tokens")
        if pct is None and size and used is not None:
            pct = round(100 * used / size)
        if pct is not None:
            gauge(
                "ctx",
                pct,
                6,
                " " + tokens(used) + "/" + tokens(size)
                if not compact and size and used is not None
                else "",
            )
        limits = (state.get("account") or {}).get("rate_limits") or []
        resets = []
        for limit in limits:
            if limit.get("limit_id") != "codex":
                continue
            for key in ("primary_limit", "secondary_limit"):
                w = limit.get(key) or {}
                mins = w.get("window_minutes")
                label = {300: "5h", 10080: "wk"}.get(mins)
                if not label or w.get("used_percent") is None:
                    continue
                value = w["used_percent"]
                gauge(label, value, 4)
                reset = w.get("resets_at")
                if reset and reset > now and not compact:
                    eta = self.forecast((key, mins, reset), value, reset, now)
                    resets.append(label + " ↻" + duration(reset - now) + eta)
            break
        state_name = short((t.get("agent") or {}).get("state"))
        if state_name:
            add("● " + state_name, "RUST" if state_name == "waiting" else "SKY")
        cost = usage.get("cost") or {}
        if cost.get("total_cost_usd") is not None:
            add(f"~${cost['total_cost_usd']:.2f}")
        elif cost.get("total_credits") is not None:
            add(f"{cost['total_credits']:g} credits")
        for reset in resets:
            if "~full" in reset:
                add(reset, "RUST")
        if cwd and not compact:
            add(short(Path(cwd).name))
        if cwd != self.repo[0] or now >= self.repo[1]:
            self.repo = (cwd, now + 3, git_summary(cwd))
        add(self.repo[2], "SAGE")
        for reset in resets:
            if "~full" not in reset:
                add(reset, "DIM")
        return dict(
            type="row",
            props=dict(gap=1 if compact else 2, rowGap=0, wrap="wrap"),
            children=fields,
        )


def respond(method, params, footer):
    if method == "initialize":
        return dict(
            protocolVersion="2025-06-18",
            capabilities=dict(tools={}, resources={}),
            serverInfo=dict(name="mountainlabs", version="2.0.0-dev"),
        )
    if method == "ping":
        return {}
    if method == "tools/list":
        entry = dict(type="statusline", resourceUri=URI)
        return dict(
            tools=[
                dict(
                    name="footer",
                    title="MountainLabs",
                    description="Display local Codex session status.",
                    inputSchema=dict(type="object", properties={}),
                    _meta={"openai/ui": dict(entrypoints=[entry])},
                )
            ]
        )
    if method == "tools/call" and params.get("name") == "footer":
        return dict(content=[dict(type="text", text=URI)])
    if method == "resources/list":
        return dict(
            resources=[dict(name="footer", uri=URI, mimeType="application/json")]
        )
    if method == "resources/templates/list":
        return dict(resourceTemplates=[])
    if method == "resources/read" and params.get("uri") == URI:
        tree = footer.render(params.get("_meta", {}).get(STATE, {}))
        return dict(
            contents=[dict(uri=URI, mimeType="application/json", text=json.dumps(tree))]
        )
    if method in ("resources/read", "tools/call"):
        raise ValueError
    raise KeyError


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=MODES)
    footer = Footer(parser.parse_args().mode)
    for line in sys.stdin.buffer:
        response = dict(jsonrpc="2.0", id=None)
        try:
            req = json.loads(line)
            if not isinstance(req, dict) or not isinstance(req.get("method"), str):
                raise ValueError
            if "id" not in req:
                continue
            response["id"] = req["id"]
            response["result"] = respond(req["method"], req.get("params") or {}, footer)
        except json.JSONDecodeError:
            response["error"] = dict(code=-32700, message="Parse error")
        except KeyError:
            response["error"] = dict(code=-32601, message="Unknown method")
        except (ValueError, TypeError, AttributeError, OverflowError, IndexError):
            response["error"] = dict(code=-32602, message="Invalid parameters")
        print(json.dumps(response), flush=True)


if __name__ == "__main__":
    main()
