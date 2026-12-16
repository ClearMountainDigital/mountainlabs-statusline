# Changelog

All notable changes to this project are documented here. Format loosely follows
[Keep a Changelog](https://keepachangelog.com/); versions follow [SemVer](https://semver.org/).

## [2.0.0] — 2026-12-16

- Added local MountainLabs, Compact and Diagnostic providers for Codex CLI.
  Essential retains the built-in footer. Optional terminal titles and a removal
  command make it possible to try a mode and restore the previous configuration.
- Added Claude Code layouts, PR and MR reviews, thinking and agent labels,
  prompt-cache health, budget usage and diagnostics. Both installers now verify
  renderer checksums before replacing installed code.
- Added real terminal captures for four Codex modes and updated Claude fixtures.

### Upgrade notes

- Custom Codex modes require a complete checkout and Python 3.9+. The default
  `--codex` option still installs Essential. Custom gauges show percentages used,
  while Essential reports remaining allowances.
- Claude Code automatically selects Compact below 140 reported columns. Choose
  `ML_LAYOUT=full` to keep the two-line dashboard with subagent costs.
- The installer now requires jq for Claude Code and refuses to replace modified
  managed scripts. See the [installation guide](README.md#quick-start).

## [1.5.0] — 2026-12-16

- Added a native Codex CLI footer preset with `./install.sh --codex` and a
  read-only `--codex --print` option. The default install still targets Claude Code.
- The Codex installer backs up existing settings, preserves other TOML values,
  and skips unchanged installs. New tests cover these behaviors on macOS and Linux.
- The README now shows both CLIs together. A new capture script runs Codex
  CLI with a local test response. CI checks the captured preset and both renders.

## [1.4.1] — 2026-12-11

The README pictures now come from the script, and the release steps and CI guard are
tighter. `statusline.sh` behaves exactly as in 1.4.0.

### Changed
- **The README pictures are drawn from the script.** `assets/render-assets.py` draws
  `assets/preview.svg` and the README text example from the statusline's real output for
  the new `readme-preview` fixture, and `assets/ghostty-theme.svg` from
  `examples/ghostty.config`. The old pictures were drawn by hand and still showed
  Opus 4.8. The new `readme-images` test fails when a picture no longer matches, so the
  pictures change with the script.
- **CI can't skip the picture check.** Without `python3` the `readme-images` test is
  skipped on a contributor's machine, but fails in CI (`CI=true`).
- **`RELEASING.md` says what to do with `[Unreleased]`:** rename it to the new version
  and point its link at the tag.

[2.0.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v2.0.0
[1.5.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.5.0
[1.4.1]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.4.1

## [1.4.0] — 2026-12-11

Brings agent spend and the fast-mode flag up to date with the current Claude models:
Opus 5.5, Sonnet 5.5, Haiku 5.5, Fable 5.2 / 5.1 and Mythos 5.2 / 5.1. On a real
118-subagent session the `agt` total drops from `~$689.63` to `~$207.47` — the old
figure was about 3.3× too high.

### Fixed
- **Each subagent reply is counted once.** Claude Code writes one API reply as
  several transcript lines (one per content block), and each repeats the reply's
  full `usage`. `agent_spend` summed every line, so most replies were billed two or
  three times. Lines are now grouped by `message.id`.
- **Current models are priced at their own rates.** Re-synced against the
  [pricing page](https://platform.claude.com/docs/en/about-claude/pricing)
  (last synced 2026-12-11):
  - Opus 5.5 `$4/$20` (was matched as Opus 5, `$5/$25`).
  - Fable 5.2 / Mythos 5.2 `$8/$40` (was `$10/$50`).
  - Haiku 5.5 `$0.10/$0.50`, or `$0.50/$2.50` when a request's prompt is over 100k
    tokens (was Haiku 4.5's `$1/$5`, 10× too high).
  - Cache reads now use each model's own multiple of base input: `0.05×` on Opus 5.5
    and Sonnet 5.5, `0.025×` on Fable / Mythos 5.1 and 5.2, `0.1×` elsewhere (was
    `0.1×` everywhere).
  - Sonnet 5 stays `$2/$10`: its introductory price became the standard price.
  - Haiku 3 / 3.5 IDs (`claude-3-haiku`, `claude-3-5-haiku`) now match their row;
    the old `haiku-3` pattern never matched a real ID.
- **The `⚡` fast-mode flag shows.** Claude Code sends fast mode as the boolean
  `fast_mode`; the script read `.speed // .fast`, so the flag never appeared.
  `.speed` / `.fast` are still honored, but only when they really say fast.

### Added
- **Fast mode and US-only inference in agent spend.** A subagent reply with
  `usage.speed: "fast"` is priced at the model's fast multiple, set per row in
  `rates()`: 2× on every model with a published fast price (Opus 5.5, Opus 5,
  Fable / Mythos 5.2). Opus 4.6–4.8 fast prices are no longer published; they use
  2× too, which may under-report them. `usage.inference_geo: "us"` adds ×1.1.
- **Cached totals follow the price table.** The table's sync date is part of the
  agent-spend cache key, so an upgrade re-prices old transcripts instead of showing
  a total cached under the old rates.
- **`tests/check-models.sh`** lists every model in recent subagent transcripts that the
  price table has no row for, and exits 1 when it finds one. It is a release step
  (`RELEASING.md`). Each price row now names its exact versions, so a new model such
  as `opus-5-6` can no longer slip into the `opus-5` row; an unnamed ID is priced like
  the newest model of its family and listed by the check. Bedrock (`-v1`), `-latest`
  and `-0` alias IDs (`claude-opus-4-0`) still reach their own rows. The check reads
  each transcript on its own and skips a half-written line, so a live session can't
  hide later files.
- **Pre-commit hook** (`.githooks/pre-commit`) runs the tests and the linter before
  every commit. Turn it on once per clone: `git config core.hooksPath .githooks`.
  `tests/run.sh` now clears every inherited `GIT_*` variable first: git passes
  `GIT_DIR` / `GIT_INDEX_FILE` to hooks, and without the clear the fixture builders
  acted on the real repo (renamed the branch, set `core.bare`).
- **Golden coverage:** `agent-spend-current`, `agent-spend-haiku55`,
  `agent-spend-fast-geo`, `model-fast`, `model-fast-off`. A fixture can now carry
  its subagent transcript as a sibling `<name>.agents.jsonl`.

[1.4.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.4.0

## [1.3.0] — 2026-07-28

Adds pricing support for **Claude Opus 5** (`claude-opus-5`), released June 2026 and now
Anthropic's recommended model for agentic coding.

### Fixed
- **Opus 5 subagent spend is priced correctly.** The `agent_spend` rate table matched
  the `$5/$25` Opus tier with `opus-4-(5|6|7|8)`, which does not match `claude-opus-5` —
  so Opus 5 subagents fell through to the `opus` fallback and were billed at the old
  `$15/$75` Opus-4.1 rate, a 3× overestimate. The pattern is now `opus-(4-(5|6|7|8)|5)`,
  routing Opus 5 to the `$5/$25` tier. Rate table re-synced against
  [claude.com/pricing](https://claude.com/pricing) (last synced 2026-07-28); all other
  current models were already correct.

### Added
- **Golden coverage for Opus 5.** `agent-spend-opus5` prices a 1M-in + 1M-out Opus 5
  subagent to exactly `~$30.00`, asserting the `$5/$25` rate is applied and not shadowed
  by the `$15/$75` opus fallback (which would render `~$90.00`).

[1.3.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.3.0

## [1.2.1] — 2026-07-02

Test-only release — no change to the rendered output. Locks in Fable 5 / Mythos 5
support that was already present in the code but previously uncovered.

### Added
- **Golden coverage for Fable 5 / Mythos 5.** `model-fable` asserts the Fable 5
  identity render — its `high ▲` effort glyph and 1M window shown **without** the
  `∞` glyph, since 1M is Fable's default (its display name carries no
  `(1M context)` suffix, unlike an opt-in 1M model). `agent-spend-fable` prices a
  1M-in + 1M-out Fable subagent to exactly `~$60.00`, asserting the `fable|mythos`
  rate ($10/$50 per MTok) is applied and not shadowed by the opus/sonnet branches.

[1.2.1]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.2.1

## [1.2.0] — 2026-07-02

Infrastructure and hardening release — no change to the rendered output. The render
is now covered by tests, faster per redraw, tunable without editing the script, and
installable from a verified, version-pinned source.

### Added
- **Golden-output test harness** (`tests/run.sh`) with fixtures for every render
  branch — no-git / clean / dirty / detached / worktree, each effort level, caps
  present/absent, 1M vs standard model, agent-spend, and the empty `{}` payload.
  `--update` regenerates goldens; goldens strip ANSI so they diff cleanly.
- **Lint** (`tests/lint.sh`) runs `shellcheck` over every shell script, and **CI**
  runs lint + tests on push and PR across `ubuntu-latest` and `macos-latest` (the
  bash-3.2 / BSD-utility path most users actually run on).
- **Update-safe configuration.** Every threshold, palette color, and effort glyph is
  overridable by environment variable or an optional config file
  (`$MOUNTAINLABS_STATUSLINE_CONFIG`, else `${XDG_CONFIG_HOME:-~/.config}/mountainlabs-statusline/config`),
  precedence env > file > built-in default. Upgrading — which overwrites the whole
  script — no longer clobbers a user's tweaks. Ships a commented `examples/statusline.conf`.
- **Hardened installer.** `install.sh` pins downloads to a release tag (not `main`)
  and verifies the fetched script against a published SHA-256 in `checksums.txt`,
  aborting on mismatch. `RELEASING.md` documents the release process that keeps the
  tag, CHANGELOG, script header, and checksum in lockstep.
- **Contributor scaffolding:** `CONTRIBUTING.md`, `.editorconfig`, GitHub issue and
  PR templates, and a stated **bash 3.2** support floor.

### Changed
- **Faster per-render** (~230 ms → ~120 ms on a real git repo): field extraction is
  one `jq` pass instead of 18; ANSI escapes are precomputed once at startup instead
  of a subshell per color per cell; and the git block is a single
  `git status --porcelain=v2 --branch --untracked-files=all` instead of 5+ `git`
  spawns. Output is byte-for-byte identical (guarded by a raw-bytes capture, since
  goldens strip ANSI).
- **Single-sourced constants.** The installer's cosmetic colors are renamed `UI_*`
  so they can't masquerade as the runtime palette (which is now the one definition,
  and user-overridable). The agent-spend pricing table is marked as the single
  source with a `claude.com/pricing` pointer and a last-synced date.
- **Shellcheck-clean** across `statusline.sh` and `install.sh`, with justified,
  inline-documented disables only where a warning is a deliberate, safe choice.

[1.2.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.2.0

## [1.1.0] — 2026-07-01

### Added
- **Agent spend** segment on line 2 (`agt 3·~$1.94 (46%)`): count of Task/Agent
  **subagents** this session, their summed cost, and the share of total session
  spend they represent. Subagents run in their own context window, so their cost
  never appears in the context gauge — this segment surfaces that otherwise
  invisible spend.
- Cost is summed from each subagent's transcript (`<session>/subagents/agent-*.jsonl`)
  and priced **per each line's own model** (subagents often run a cheaper model
  than the main thread), including the cache-write/read multipliers.
- The subagent parse is gated by a `count-mtime-size` signature and cached under
  `${XDG_CACHE_HOME:-~/.cache}/mountainlabs-statusline/`, so a busy session
  re-parses only when a subagent transcript changes — steady state is one
  `stat()` per file.

### Changed
- **Context bar is now an absolute-token gradient** instead of a percentage-zone
  flat fill. Each cell is colored by the tokens it represents: pure sage through
  the ~100k "smart zone" (`CTX_GOOD_TOK`), then a smooth sage → rust → red ramp
  that reaches full red by 400k (`CTX_RED_TOK`) and clamps. This flags context
  degradation on large windows where a percentage bar can't — 600k on a 1M window
  is only 60% but is deep in the "dumb zone." The 5h/weekly cap bars are unchanged
  (still the three-zone `_PCT` flip).
- **Accent palette re-tuned for contrast (a11y pass).** The old muted accents
  (`rust #8C4820`, `red #AD0000`, `sage #6E9678`, `dim`) were nearly unreadable
  as text/glyphs — the git status counts on the forest segment and the cost figure
  on a dark terminal both fell below WCAG minimums (e.g. `✎modified` measured a
  1.2:1 ratio). Brightened to `sage #96C8A5`, `rust #E28A4A`, `red #EE6C64`,
  `amber #D0AA68`, `dim #9E9E96`. Every informational element now clears its target
  — line-2 telemetry at AA (≥ 4.5:1) on the dark background, line-1 git counts and
  glyphs at the UI-component threshold (≥ 3.0:1) on their segment backgrounds. Hues
  are unchanged, so the sage → rust → red semantics and brand feel carry over.

### Fixed
- **Gauges never show an empty bar next to a live number.** Both the context bar
  and the 5h/weekly cap bars now floor to a 1-cell sliver whenever their value is
  above zero — previously any usage that rounded below one cell (e.g. 68k on a 1M
  window, or a 6% cap) drew an all-empty track, which read as broken. Zero still
  renders empty.

### Notes
- Agent-spend rates are a local estimate; keep the `agent_spend` pricing block in
  sync with [claude.com/pricing](https://claude.com/pricing).

[1.1.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.1.0

## [1.0.0] — 2026-07-01

First public release.

### Added
- Two-line dashboard driven entirely by Claude Code's native status JSON (no log scraping).
- **Line 1 — identity:** model + effort (with escalating flare `▲ / ▲▲ / ◆◆◆`), a compact
  `∞` glyph for 1M-context models, current folder, and a full git segment.
- **Git segment:** branch (or short SHA when detached), a fork-glyph **worktree marker**
  auto-detected from git, and `↑ahead ↓behind +staged ✎modified …untracked`, collapsing to
  a green `✓` when clean.
- **Line 2 — telemetry:** context gauge scaled to the full window, 5-hour and weekly usage
  caps with reset countdowns, model-aware cost with a `·$X/h` burn-rate, line churn,
  and a session timer.
- Shared green→rust→red semantic ramp across every gauge, with tunable flip points.
- `install.sh` one-command installer (backs up any existing config), and an optional
  MountainLabs Ghostty theme in `examples/`.

[1.0.0]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v1.0.0
