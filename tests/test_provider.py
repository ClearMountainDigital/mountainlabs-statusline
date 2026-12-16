"""Run with python3 -B -m unittest discover -s tests."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import codex_statusline as ml


class ProviderTests(unittest.TestCase):
    def setUp(self):
        clean = patch.dict(
            os.environ,
            {"PATH": os.environ["PATH"], "MOUNTAINLABS_STATUSLINE_CONFIG": "/dev/null"},
            clear=True,
        )
        clean.start()
        self.addCleanup(clean.stop)
        self.window = {"window_minutes": 300, "used_percent": 23, "resets_at": 7200}
        self.thread = {
            "model": {"display_name": "Sol", "reasoning_level": "high"},
            "usage": {
                "context": {
                    "used_percentage": 11,
                    "used_tokens": 64100,
                    "context_window_size": 475000,
                }
            },
            "agent": {"state": "waiting"},
        }
        self.state = {
            "thread": self.thread,
            "account": {
                "rate_limits": [
                    {
                        "limit_id": "codex",
                        "secondary_limit": self.window,
                        "primary_limit": {"window_minutes": 10080, "used_percent": 41},
                    }
                ]
            },
        }
        self.footer = ml.Footer("mountainlabs")

    def line(self, now=0):
        row = self.footer.render(self.state, now)
        return " ".join(c["children"][0] for c in row["children"])

    def test_usage(self):
        self.assertIn("ctx █░░░░░ 11% 64.1k/475k", self.line())
        self.assertIn("5h █░░░ 23%", self.line())
        self.assertIn("wk ██░░ 41%", self.line())
        self.assertIn("5h ↻2h00m", self.line())
        self.window.update(used_percent=107)
        self.assertIn("5h ████ 107%", self.line())
        self.assertNotIn("↻", self.line(7200))

    def test_compact(self):
        self.footer = ml.Footer("compact")
        self.assertNotIn("█", self.line())
        self.assertLess(len(self.line()), 76)
        self.assertIn("wk 41%", self.line())
        self.thread["permissions"] = {"type": "disabled"}
        self.thread["approval"] = {"policy": "never"}
        self.assertIn("! full access approval:never", self.line())

    def test_diagnostic_and_missing(self):
        self.footer = ml.Footer("diagnostic")
        self.thread["usage"].update(
            total={
                "total_input_tokens": 12000,
                "cache_read_input_tokens": 0,
                "output_tokens": 54,
            },
            cost={"total_cost_usd": 1.23},
        )
        self.assertIn("in 12k out 54 cached 0", self.line())
        self.assertIn("~$1.23", self.line())
        self.state = {}
        self.assertEqual(self.line(), "▲ Codex")

    def test_forecast(self):
        for ts in range(0, 301, 60):
            self.window["used_percent"] = 30 + ts // 30
            line = self.line(ts)
            if ts < 300:
                self.assertNotIn("~full", line)
        self.assertIn("~full in 30m", line)
        self.window["used_percent"] = 2
        self.assertNotIn("~full", self.line(301))
        self.window.update(resets_at=8000, used_percent=98)
        self.assertNotIn("~full", self.line(302))

    def test_repo(self):
        with tempfile.TemporaryDirectory() as folder:

            def git(*args):
                subprocess.run(
                    ["git", "-C", folder, *args], check=True, stdout=subprocess.DEVNULL
                )

            git("init", "-q", "-b", "test")
            path = Path(folder) / "file"
            path.write_text("1")
            git("add", "file")
            path.write_text("12")
            (Path(folder) / "other").touch()
            self.assertEqual(ml.git_summary(folder), "⑂ test +1 ✎1 …1")
            git(
                "-c",
                "user.name=test",
                "-c",
                "user.email=test@example.com",
                "commit",
                "-qm",
                "base",
            )
            git("checkout", "-q", "--detach")
            self.assertRegex(ml.git_summary(folder), r"^⑂ [0-9a-f]{7} ✎1 …1$")

    def test_palette(self):
        with patch.dict(os.environ, {"CTX_WARN_PCT": "20", "RUST": "10;12;14"}):
            row = ml.Footer("compact").render(self.state, 0)
            self.assertEqual(row["children"][2]["props"]["color"], "#0a0c0e")

    def test_protocol(self):
        methods = [
            "initialize",
            "tools/list",
            "resources/list",
            "resources/read",
            "unknown",
            "ping",
        ]
        params = {"uri": ml.URI, "_meta": {ml.STATE: self.state}}
        messages = [
            dict(jsonrpc="2.0", method=method, id=n, params=params)
            for n, method in enumerate(methods)
        ]
        data = 'bad\n{"method":"notifications/initialized"}\n' + "".join(
            json.dumps(m) + "\n" for m in messages
        )
        result = subprocess.check_output(
            [sys.executable, "-I", ml.__file__, "compact"], input=data, text=True
        )
        replies = list(map(json.loads, result.splitlines()))
        self.assertEqual(len(replies), 7)
        self.assertEqual(replies[0]["error"]["code"], -32700)
        tool = replies[2]["result"]["tools"][0]
        self.assertEqual(
            tool["_meta"]["openai/ui"]["entrypoints"][0]["resourceUri"], ml.URI
        )
        self.assertEqual(
            json.loads(replies[4]["result"]["contents"][0]["text"])["type"], "row"
        )
        self.assertEqual(replies[5]["error"]["code"], -32601)
        self.assertEqual(replies[6]["result"], {})
