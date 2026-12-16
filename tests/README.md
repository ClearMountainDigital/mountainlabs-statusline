# Tests

Run these commands from the project root. Use isolated homes and synthetic
session data for both CLIs.

| Command | Coverage |
|---|---|
| `python3 -B -m unittest discover -s tests` | Codex MCP protocol, Git, forecasts, permissions, modes and colors |
| `bash tests/codex.sh` | TOML preservation, mode changes, uninstall, backups and conflict handling |
| `bash tests/claude.sh` | Install, upgrade, a path containing spaces, restoration and checksum failure |
| `tests/run.sh` | Claude renderer fixtures, pricing harness and README images |
| `tests/lint.sh` | ShellCheck |

Codex installer tests require uv or Python with tomlkit. uv may download tomlkit.
For real Codex TUI captures, see [Contributing](../CONTRIBUTING.md#refresh-checksums-and-previews).

## Claude golden files

Each fixture in `fixtures/*.json` is a stdin payload. The harness pipes it through
`statusline.sh`, strips ANSI color codes, and diffs the result against the matching
`golden/<name>.txt`. Because the rendered bar is a pure function of its input, this
catches any accidental change to the `jq` / `awk` / `git` render logic.

## Running

```sh
tests/run.sh                    # run every fixture; non-zero exit on any drift
tests/run.sh git-dirty          # run one fixture
tests/run.sh --update           # regenerate all goldens (after an intended change)
tests/run.sh --update git-dirty # regenerate one golden
```

Dependencies: `bash`, `jq`, `git`, `awk`, `sed`. The golden harness runs offline. `python3` for the
`readme-images` test only; without it that test prints `SKIP`, except in CI
(`CI=true`), where it fails.

## Linting

```sh
tests/lint.sh          # shellcheck over every shell script (needs shellcheck)
```

Run it before committing a shell change; CI runs the same command. The scripts are
kept shellcheck-clean — any `# shellcheck disable=...` directive must carry a one-line
justification.

## Workflow

1. Change `statusline.sh`.
2. Run `tests/run.sh`. A `FAIL` prints a diff of golden (`<`) vs. current (`>`).
3. If the change was **intended**, run `tests/run.sh --update` and **review the
   golden diff in your commit** — that diff is the human-readable record of what your
   change did to the output. If it was a regression, fix the code instead.

## How determinism is guaranteed

The bar embeds a clock, git state, and cost math, so the harness freezes everything
that would otherwise vary per machine or per run (see the environment block in
`run.sh`):

- **Clock** — a `date` PATH shim pins `date +%s` to `2026-01-01T00:00:00Z`, so the
  5h/weekly reset countdowns (`(2h13m)`, `(3d11h)`) are stable. Reset epochs in the
  cap fixtures are chosen relative to that instant.
- **Git** — git fixtures (`git-*`) build real repos in a temp dir with a fixed
  identity and fixed author/committer dates, so even the detached-HEAD short SHA is
  reproducible. `GIT_CONFIG_GLOBAL`/`GIT_CONFIG_SYSTEM` are neutered so the
  developer's own git config (default branch, object format, signing) can't leak in;
  `GIT_CEILING_DIRECTORIES` stops git from discovering a real repo above the temp
  workspace.
- **Paths** — only directory *basenames* appear in the output, and the temp repos use
  fixed names (`my-project`, `feature-wt`), so no absolute path reaches a golden.
- **Agent spend** — a synthetic subagent transcript with fixed token counts; the cost
  cache is redirected to a temp `XDG_CACHE_HOME`. Each sibling `<name>.agents*.jsonl` (for example
  `<name>.agents.jsonl`, `<name>.agents-2.jsonl`) becomes one subagent transcript of that
  fixture — no harness change needed.
  Use synthetic messages with the same structure as Claude Code events. Never commit real transcripts. Keep `message.id`,
  `usage.speed` and `usage.inference_geo`, and write a reply with several content
  blocks as several lines that share one `message.id` and repeat the same `usage`.
  A hand-made one-line-per-reply shape hid a double count from v1.2 to v1.3.

Assumption: git uses its default **SHA-1** object format (only the `git-detached`
short SHA depends on this). Neutering the global config makes that the effective
default on essentially every git build.

## Coverage

| Fixture | Exercises |
|---|---|
| `compact` | 80-column layout, budget and cache state |
| `diagnostic` | Review status, agent, cache misses, API duration and reported context |
| `empty` | Empty `{}` payload — graceful degradation (`Claude`, `ctx —`, no git) |
| `no-git` | Folder segment present, git segment absent |
| `model-1m` | 1M-context `∞` glyph + `high ▲` |
| `model-fable` | Fable 5 name + `high ▲`; 1M window **without** `∞` (1M is Fable's default, name lacks the suffix) |
| `model-standard` | Standard model name |
| `model-fast` / `model-fast-off` | `fast_mode: true` shows `⚡`; `false` shows nothing (jq's `//` would read false as missing) |
| `effort-high` / `-xhigh` / `-max` | Effort glyphs `▲` / `▲▲` / `◆◆◆` |
| `effort-medium` | Effort text with **no** glyph (low/medium branch) |
| `caps-present` | 5h/weekly bars in warn + danger zones, with reset countdowns |
| `caps-absent` | No `rate_limits` (API billing); cost in the danger zone |
| `context-dumb-zone` | 620k/1.0M — token gradient warmed into the "dumb zone" |
| `agent-spend` | Subagent transcript → `agt N·~$X (Y%)` segment |
| `agent-spend-fable` | Fable 5 subagent (1M in + 1M out) → `~$60.00`; locks the `fable\|mythos` rate ($10/$50 per MTok) |
| `agent-spend-opus5` | Opus 5 subagent (1M in + 1M out) → `~$30.00`; locks the Opus 5 rate ($5/$25 per MTok), guarding that `claude-opus-5` routes to the $5/$25 tier and not the $15/$75 opus fallback |
| `agent-spend-current` | Opus 5.5 + Fable 5.2 + Sonnet 5.5, 1M in / out / cache read each → `~$84.50`; locks each model's own cache-read rate (0.05× / 0.025× / 0.05×) and counts a reply written as two lines (same `message.id`) once |
| `agent-spend-haiku55` | Haiku 5.5 at 100k prompt (lower row) and 1M prompt (upper row) → `~$3.24`; locks the 100k prompt-size threshold |
| `agent-spend-fast-geo` | Opus 5.5 with `usage.speed` fast (×2) + Sonnet 5.5 with `inference_geo` us (×1.1) → `~$61.60`; plus `⚡` from `fast_mode` |
| `readme-preview` | The README example: a dirty repo, rate limits, lines changed and three subagents (Opus 5.5, Sonnet 5.5, Haiku 5.5). `assets/render-assets.py` draws `assets/preview.svg` and the README text example from its output |
| `readme-images` | Not a fixture: runs `assets/render-assets.py --check`. Checks all generated SVGs, README example, Codex preset and captured provider hashes. See the refresh instructions in CONTRIBUTING.md. |
| `check-models` | Not a fixture: runs `tests/check-models.sh` on a temp transcript that starts with a half-written line; the lines after it are still read, a model with a row prints `ok`, an unknown one prints `NO ROW` and exits 1 |
| `agent-spend-aliases` | Bedrock (`anthropic.…-v1`, `us.anthropic.…-v1:0`), `-0` alias (`claude-opus-4-0`, `claude-sonnet-4-0`) and `-latest` IDs reach their own rows → `~$172.80`, not the newest-family fallback |
| `git-clean` | Clean repo → `✓` |
| `git-dirty` | `↑1 ↓2 +1 ✎1 …1` (ahead/behind + staged/modified/untracked) |
| `git-detached` | Detached HEAD → short SHA |
| `git-worktree` | Linked worktree → fork marker + parent repo name |
| `git-rename` | Staged rename → porcelain-v2 type `2` (`R.`) entry → `+1` |
| `git-untracked-dir` | Untracked directory of 3 files → `…3` (guards `--untracked-files=all`) |
| `config-file-override` | Config file honored → `high cfg` (via `MOUNTAINLABS_STATUSLINE_CONFIG`) |
| `config-env-precedence` | Env var beats the config file → `high env` (precedence env > file) |

### Per-fixture overrides (`<name>.env`)

An optional `fixtures/<name>.env` is sourced (exported) **only** for that fixture,
so a case can exercise the update-safe config (#0007): environment variables and a
config file (`MOUNTAINLABS_STATUSLINE_CONFIG`, resolved via the exported `$ROOT`).
Absence is a plain run. The harness isolates `XDG_CONFIG_HOME` to a temp dir so a
real `~/.config` file can never leak into a golden.

Note: goldens strip ANSI, so only overrides that change **text** (e.g. an effort
glyph) show up. Threshold/palette overrides change color only — verify those with a
raw-bytes capture using `tests/run.sh --raw readme-preview`.
