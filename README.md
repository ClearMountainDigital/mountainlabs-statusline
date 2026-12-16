<div align="center">

# MountainLabs Statusline

**See your model, context, and usage limits while you work in Claude Code or Codex CLI.**

[![CI](https://github.com/ClearMountainDigital/mountainlabs-statusline/actions/workflows/ci.yml/badge.svg)](https://github.com/ClearMountainDigital/mountainlabs-statusline/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-3f5147.svg)](LICENSE)
[![Shell: bash](https://img.shields.io/badge/shell-bash-8c4820.svg)](statusline.sh)
[![Platform: macOS · Linux](https://img.shields.io/badge/platform-macOS%20%C2%B7%20Linux-716a56.svg)](#requirements)
[![Codex CLI](https://img.shields.io/badge/Codex-CLI-3f5147.svg)](#codex-cli)
[![Made for Claude Code](https://img.shields.io/badge/made%20for-Claude%20Code-495b6c.svg)](https://claude.com/claude-code)
[![CodeRabbit Pull Request Reviews](https://img.shields.io/coderabbit/prs/github/ClearMountainDigital/mountainlabs-statusline?utm_source=oss&utm_medium=github&utm_campaign=ClearMountainDigital%2Fmountainlabs-statusline&labelColor=171717&color=FF570A&link=https%3A%2F%2Fcoderabbit.ai&label=CodeRabbit+Reviews)](https://coderabbit.ai)

![Claude Code’s two-line statusline and the custom Codex CLI footer showing usage and reset countdowns](assets/overview.svg)

[Quick start](#quick-start) · [Codex CLI](#codex-cli) · [Install Claude Code statusline](#install) · [Ghostty theme](#bonus--mountainlabs-ghostty-theme) · [Releases](https://github.com/ClearMountainDigital/mountainlabs-statusline/releases)

</div>

---

## Quick start

For a fresh install, clone the [v2.0.0 release](https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/v2.0.0) and enter its directory.

```sh
git clone --branch v2.0.0 --depth 1 https://github.com/ClearMountainDigital/mountainlabs-statusline.git
cd mountainlabs-statusline
```

If you already have the project, open its directory and use the v2.0.0 checkout. Choose the command for your CLI, then restart that CLI.

| CLI | Command | Requirements |
|---|---|---|
| Codex CLI with gauges and terminal title | `./install.sh --codex mountainlabs --title` | Python 3.9+, [uv](https://docs.astral.sh/uv/) or an importable `tomlkit`, and Codex with statusline providers enabled |
| Codex CLI with the built-in footer | `./install.sh --codex` | uv or Python 3 with `tomlkit` during setup |
| Claude Code | `./install.sh --claude` | Bash, Git, jq, awk, date, a SHA-256 utility and a Nerd Font for icons |

Keep the **dot** in `./install.sh`. It runs the installer in the current directory. If you see “no such file or directory,” check `pwd` and `ls -l ./install.sh`. You can also run `bash install.sh --codex mountainlabs --title`.

### Upgrading from v1

Run the installer from the new checkout. Existing Codex users can keep Essential or choose a custom mode. The custom modes install a local Python provider. Omit `--title` to keep the previous terminal title settings. Claude users can keep their palette and thresholds in the [configuration file](#customizing). Backups are saved next to the settings they replace.

## Codex CLI

To install the custom footer without changing your terminal title, run the following command.

```sh
./install.sh --codex mountainlabs
```

**MountainLabs** shows model and effort, context, five-hour and weekly limits, agent activity, cost when available, folder, Git status and reset countdowns. Percentages show **usage**. Codex supplies the context percentage and token counts separately, so the displayed percentage can differ from the raw token ratio.

[![MountainLabs footer rendered in Codex with gauges, agent state, Git and reset times](assets/codex.svg)](assets/codex.svg)

### Choose a layout

| Mode | Command | Best fit |
|---|---|---|
| MountainLabs | `./install.sh --codex mountainlabs` | Full gauges and Git. Shown at 152 columns. |
| Compact | `./install.sh --codex compact` | Split panes and laptops. Shown at 80 columns. |
| Diagnostic | `./install.sh --codex diagnostic` | Permission profile, approvals, provider, cumulative input, output and cache reads. Shown at 200 columns. |
| Essential | `./install.sh --codex` | Codex’s built-in footer. Shown at 128 columns. No provider process. |

Codex 0.178.0 clips the right side of long footers. The custom provider receives no terminal width. Choose Compact if fields disappear. Essential follows Codex’s own labels for **remaining** limits. Use `/statusline` to edit its fields.

![Compact at 80 columns](assets/codex-compact.svg)

<details>
<summary>See Diagnostic and Essential</summary>

![Diagnostic with permission profile, approval policy, provider and token counters](assets/codex-diagnostic.svg)

![Essential showing the built-in Codex fields and remaining allowances](assets/codex-essential.svg)

</details>

### What the installer changes

Automatic installation needs Python 3 with `tomlkit` or [uv](https://docs.astral.sh/uv/) to fetch it. Custom modes also need Python 3.9+ on the Codex host and a CLI with [statusline providers](https://github.com/openai/codex/blob/main/codex-rs/skills/src/assets/samples/create-statusline/SKILL.md) enabled. The previews use Codex CLI 0.178.0 with a [local test response](assets/capture-codex.py). Git is optional for Codex.

- The installer backs up changed `config.toml` files in `$CODEX_HOME` (default `~/.codex`). It records managed settings in `mountainlabs-statusline.json` for removal. It leaves unrelated configuration alone.
- A custom mode installs `mountainlabs-statusline.py` there, registers a local stdio MCP server and selects its footer. Codex sends the displayed thread’s status snapshot. The provider reads local Git state and literal palette settings. It makes no network requests and reads no transcripts. Switching to Essential removes the managed server and script.
- Add `--title` after a mode to request a spinner, project, Git branch and task progress in the terminal title when available. Reinstall without that flag to restore the prior title setting.
- Run the same command again to upgrade. Use `./install.sh --codex remove` to restore the previous managed values. A later manual change to a field survives removal. Restart Codex after changes.
- For manual Essential setup, `./install.sh --codex --print` prints TOML without writing files. Merge its entry into your existing `[tui]` section and select the default provider in `/statusline`.

### Reading the custom footer

`↑ ↓ + ✎ … !` count commits ahead and behind, staged, modified, untracked and conflicted files. Git refreshes at most once every three seconds for the current folder. Missing Git or a slow repository can hide that segment. Elevated access and disabled approval prompts get a separate warning.

A reset arrow shows time until the reported reset. MountainLabs and Diagnostic add a rough **~full in** estimate only when the observed pace would exhaust an allowance before reset. It requires at least five minutes of readings and two percentage points of growth. A falling percentage, a different reset or a gap over two minutes restarts the calculation. History stays in memory. Your other sessions can affect account usage.

Custom modes share the [configuration file](examples/statusline.conf) with Claude Code. Codex reads literal values for `SAGE`, `RUST`, `RED`, `SKY`, `CREAM`, `DIM`, `CTX_WARN_PCT` and `CTX_DANGER_PCT` on startup. The default color transitions are 70% and 90%.

## Claude Code

[![Claude Code with model, Git status, context, usage gauges and session cost](assets/preview.svg)](assets/preview.svg)

Claude Code streams live session state to your statusline command as JSON on every render. This script renders it — the numbers the app itself reports, read straight from that payload instead of scraped from log files. MountainLabs.ai palette; identity on top, telemetry below.

<!-- preview-text:begin (generated by assets/render-assets.py) -->
```
 Opus 5.5·high ▲ thinking    my-project    main ↑1 ↓2 +1 ✎1 …1 PR#48 approved
ctx █░░░░░░░░░ 68k/1.0M   5h █░░░ 23% (2h13m)   wk ██░░ 41% (3d11h)   ~$4.18 ·$3.46/h   agt 3·~$1.47 (35%)   +148 −23   72m 30s  cache warm 91% hit
```
<!-- preview-text:end -->

---

### Claude layouts

Set `ML_LAYOUT` in the [configuration file](examples/statusline.conf). The default `auto` selects `compact` below 140 reported columns and otherwise uses `full`. Set it explicitly when the terminal width is unavailable.

- **Compact** keeps model, folder, a shortened branch, PR or MR number, usage percentages and cost. It skips agent transcript processing.
- **Full** adds gauges, Git details, review state, thinking and agent labels, and cache hit ratio. All layouts show budget use and warm or cold cache state when reported.
- **Diagnostic** adds cache misses, the last reported cause, API time and Claude’s reported context percentage. That percentage can use the [auto-compaction window](https://code.claude.com/docs/en/statusline#context-window-fields). The MountainLabs gauge always uses the full model window.

## Features

**Line 1 — identity** (powerline segments)
- **Model + effort** — `high ▲`, `xhigh ▲▲`, `max ◆◆◆`; a `∞` marks a 1M-context model.
- **Folder** — the current working directory.
- **Git** — branch (or short SHA when detached), a **worktree marker** detected from git, and `↑ahead ↓behind +staged ✎modified …untracked`. A clean repo shows a single `✓`.

**Line 2 — telemetry** (green → rust → red ramp)
- **Context** shows input tokens, including cache reads and writes, against the full window. Green through 100k and red by 400k are configurable visual cues. They do not predict a model’s accuracy.
- **Usage caps** — rolling **5-hour** and **weekly** limits, each with a reset countdown in parentheses (Pro/Max plans; hidden on pay-as-you-go API billing).
- **Cost** — the model-aware session estimate, colored by size, with a `·$/h` burn rate.
- **Agent spend** — cost of Task/Agent **subagents** this session (`agt 3·~$1.94 (46%)`): subagent count, their summed cost, and the share of total spend they account for. Subagents run in their own context window, so this money never shows up in the context gauge — this segment is what explains a climbing bill next to a flat `ctx`. Appears only when the session has spawned subagents.
- **Churn** — lines added / removed this session.
- **Timer** — session wall-clock.

> [!NOTE]
> For Claude Code, almost everything is read straight from the stdin payload — no background daemon, no log parsing. The one exception is **agent spend**, which sums the session's subagent transcripts (Claude Code doesn't report subagent cost on stdin); that read is signature-gated and cached so it only re-parses when a subagent transcript actually changes.

---

## Install

The default installer targets Claude Code. For Codex CLI, use [the instructions above](#codex-cli).

From this checkout, run the installer and restart Claude Code.

```sh
./install.sh --claude
```

The installer verifies the local renderer before replacing it, saves changed settings to a private backup and records the previous status line for removal. A v1 installation that already points to the same script path is upgraded in place. Keep your original v1 backup if you need to restore pre-v1 settings.

**Manual:**

1. Copy `statusline.sh` to `~/.claude/statusline.sh` and `chmod +x` it.
2. Add the `statusLine` block from [`examples/settings.json`](examples/settings.json) to `~/.claude/settings.json`.
3. Restart Claude Code.

Set your terminal font to a [Nerd Font](https://www.nerdfonts.com/) so the glyphs render (see [Requirements](#requirements)).

---

## Requirements

These requirements apply to Claude Code. See [Quick start](#quick-start) for Codex CLI.

| Need | Why | Install (macOS) |
|---|---|---|
| `bash`, `git`, `awk`, `date` | Rendering + git state | Preinstalled |
| `shasum` or `sha256sum` | Verify the renderer during installation | Preinstalled |
| `jq` | Parse the status JSON | `brew install jq` |
| A **Nerd Font** | The branch, folder, worktree, and powerline glyphs | `brew install --cask font-jetbrains-mono-nerd-font` |

Runs on **macOS** and **Linux**, in any terminal. Set the terminal font to the installed Nerd Font (e.g. `JetBrainsMono Nerd Font`).

**Supported shells:** the script targets **bash 3.2** — the version macOS still ships — and portable BSD + GNU utilities (`awk`, `sed`, `date`, `stat`). It runs fine under newer bash too. If you're contributing, the shell floor and how to test are in [`CONTRIBUTING.md`](CONTRIBUTING.md).

---

## Anatomy

**Line 1 — identity**

| Piece | Example | Notes |
|---|---|---|
| Model + effort | `Opus 5.5·high ▲` | `∞` appears when the model name carries a `(1M context)` suffix (an opt-in 1M window; models that are 1M by default show none). `⚡` = fast mode on. Effort: `high ▲` · `xhigh ▲▲` · `max ◆◆◆`; `low`/`medium` show nothing. |
| Folder | `my-project` | Current directory name. |
| Branch | `main` | Short SHA when in detached HEAD. |
| Worktree | `my-project` | Fork glyph + parent repo — shown only inside a linked git worktree. |
| Git status | `↑2 ↓6 +1 ✎3 …4` / `✓` | ahead · behind · staged · modified · untracked. Each part appears only when non-zero; all-clean shows `✓`. |

**Line 2 — telemetry**

| Piece | Example | Notes |
|---|---|---|
| Context | `ctx ███░░░░░░░ 68k/1.0M` | Bar scaled to the full window; colored by an **absolute-token gradient** (green ≤100k, ramping to red by 400k), with configurable thresholds. Shows `ctx —` until the CLI reports usage. |
| 5h / weekly caps | `5h ░░░░ 6% (2h13m)` | Usage against your rolling caps + time to reset. Pro/Max only. |
| Cost | `~$2.62 ·$0.63/h` | Model-aware estimate (`~` = estimate) + burn rate. |
| Agent spend | `agt 3·~$1.94 (46%)` | Subagent count · their summed cost · % of session spend. Priced per each subagent's own model. Hidden until the session spawns a subagent. |
| Churn | `+5 −0` → `+5` | Lines added / removed; zero sides are hidden. |
| Timer | `4m 9s` | Session wall-clock. |

---

## Palette — MountainLabs.ai

Identity segments use brand hues. Every gauge shares one ramp: **sage → rust → red = safe → warning → danger.** Accent foregrounds are tuned for contrast — they must stay legible both on the mid-tone line-1 segment backgrounds (WCAG 1.4.11 UI ≥ 3.0) and on a dark terminal (AA ≥ 4.5), so they run brighter than the raw brand swatches.

| Role | Hex | | Role | Hex |
|---|---|---|---|---|
| Foreground | `#F2F2F2` | | Gauge · safe | `#96C8A5` sage |
| Model segment · slate | `#495B6C` | | Gauge · warning | `#E28A4A` rust |
| Folder segment · stone | `#716A56` | | Gauge · danger | `#EE6C64` red |
| Git segment · forest | `#3F5147` | | Accent · ahead | `#96B4CD` sky |
| Base / background | `#26140A` | | Accent · behind | `#D0AA68` amber |

---

## Customizing

Tune it **without editing the script** — so an upgrade (which overwrites
`statusline.sh` wholesale) never wipes your changes. Every tunable is overridable
two ways, and precedence is **environment variable → config file → built-in
default** (first one set wins).

**Config file** (recommended — survives every upgrade). For a new configuration, copy the annotated
[`examples/statusline.conf`](examples/statusline.conf) to:

```sh
mkdir -p ~/.config/mountainlabs-statusline
cp -n examples/statusline.conf ~/.config/mountainlabs-statusline/config
```

Uncomment the lines you want. (Custom path: point `$MOUNTAINLABS_STATUSLINE_CONFIG`
at any file.) It's sourced as shell, so keep it to plain `KEY=value` — and **quote
any `R;G;B` value**, or the shell reads the `;` as a command separator:

```sh
CTX_RED_TOK=250000     # numbers: no quotes needed
SAGE='120;180;140'     # R;G;B palette triples: MUST be quoted
EFFORT_MAX='★'         # glyphs
```

**Environment variable** — same names, handy for a one-off or a per-project
`.claude` env. Beats the config file:

```sh
CTX_RED_TOK=250000 claude    # warn harder, sooner, just this run
```

**What you can tune:**

- **Thresholds** — `CTX_WARN_PCT` / `CTX_DANGER_PCT` (the 5h/weekly cap bars' flat
  three-color flip), `CTX_GOOD_TOK` / `CTX_RED_TOK` (the context bar's per-cell
  gradient — raise `CTX_GOOD_TOK` if your model holds quality further, lower
  `CTX_RED_TOK` to warn sooner), `COST_WARN` / `COST_DANGER` (dollar zones).
- **Palette** — every color as an `R;G;B` triple; the ramp is `SAGE → RUST → RED`.
- **Effort flair glyphs** — `EFFORT_HIGH` / `EFFORT_XHIGH` / `EFFORT_MAX`.

See [`examples/statusline.conf`](examples/statusline.conf) for the full list with
defaults.

> [!TIP]
> Claude Code shows `⚡` when fast mode is active. Full and Diagnostic also show `thinking` when Claude reports it as enabled.

---

## Settings precedence

Claude Code merges settings in this order, later wins:

```
~/.claude/settings.json   →   <project>/.claude/settings.json   →   <project>/.claude/settings.local.json
```

A **project** `.claude/settings.json` with its own `statusLine` (e.g. `ccusage`) overrides your user-level bar in that repo. To win locally without editing the shared file, set `statusLine` in that project's `.claude/settings.local.json` (git-ignored, highest priority).

---

## Troubleshooting

| Codex CLI | Fix |
|---|---|
| Installer cannot find the provider | Run the command from a complete clone or extracted release archive. A standalone installer supports Essential only. |
| Footer missing after setup | Restart Codex. Check `/statusline` for the MountainLabs provider. If your client or administrator disables providers, use `./install.sh --codex essential`. |
| Right side cut off | Switch to `./install.sh --codex compact` and restart. |
| Limits look reversed after upgrading | Essential labels remaining allowances. The custom modes display percentages used. |

### Claude Code troubleshooting

| Symptom | Fix |
|---|---|
| Boxes / `?` where icons should be | Terminal font isn't a Nerd Font. Install one and set it as the terminal font. |
| 5h / weekly gauges missing | Expected on pay-as-you-go API billing — those fields come with Pro/Max plans. |
| Cost looks off | Update the Claude Code CLI; the estimate tracks the pricing the installed version knows. |
| `agt` segment missing | Use Full or Diagnostic. Compact skips transcript reads. A session must have spawned a Task/Agent subagent. Older CLIs that inline subagent turns (no `subagents/` dir) won't populate it. |
| `agt` cost looks off | Its per-model rates are a local estimate — sync the `agent_spend` pricing block with the [pricing page](https://platform.claude.com/docs/en/about-claude/pricing). |
| Bar is blank or errors | Run it by hand: `echo '{}' \| ~/.claude/statusline.sh` (needs `jq`). |
| A project shows a different bar | Settings precedence — see above. |

---

## Uninstall

Run the matching command from this checkout and restart that CLI.

```sh
./install.sh --codex remove
./install.sh --claude remove
```

These commands apply to managed v2 installs. For manual installations, restore your previous footer setting and remove only the script you copied.

---

## Bonus — MountainLabs Ghostty theme

Optional, not required — the statusline works in any terminal. [`examples/ghostty.config`](examples/ghostty.config) is a matching theme for [Ghostty](https://ghostty.org): the 16 ANSI colors remapped to the MountainLabs palette on a `#26140A` background, plus padding, line spacing, and a steady rust cursor. Green stays green and red stays red so diffs and errors read correctly.

![MountainLabs Ghostty theme palette](assets/ghostty-theme.svg)

Copy it to `~/.config/ghostty/config` and reload with `Cmd+Shift+,`.

---

## How it works

Claude Code invokes your `statusLine.command` on every render and pipes it a JSON object of session state on **stdin**. This script reads it with `jq`, formats two lines of ANSI-colored text, and prints them. Fields used: `model`, `effort.level`, `fast_mode`, `workspace.current_dir`, `context_window.*`, `cost.*`, `rate_limits.*`, plus `transcript_path` and `session_id` for agent spend. Git state comes from `git` run against the workspace directory, which is what makes branch and worktree detection accurate regardless of the payload.

**Agent spend** is the one piece not on stdin. Each Task/Agent subagent runs in its own context window and gets its own transcript at `<transcript_path minus .jsonl>/subagents/agent-*.jsonl`. Every assistant line there carries a `message.usage` block (`input_tokens`, `output_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens`) and its own `message.model` — subagents frequently run a cheaper model than the main thread, so each reply is priced by its own model. Claude Code writes one API reply as several lines (one per content block), each repeating the full `usage`, so lines are grouped by `message.id` and each reply is counted once. Rates follow each model's own cache-read price, Haiku 5.5's prompt-size tiers, fast mode (`usage.speed`) and US-only inference (`usage.inference_geo`). The parse is gated by a cheap `count-mtime-size` signature written to `${XDG_CACHE_HOME:-~/.cache}/mountainlabs-statusline/`, so a busy session re-parses only when a subagent transcript actually changes; steady state is one `stat()` per file. Pricing lives in the `rates()` table inside `agent_spend` — update it from the [pricing page](https://platform.claude.com/docs/en/about-claude/pricing) when rates change, and move its `pricing` date so cached totals are re-priced.

See the [statusline docs](https://code.claude.com/docs/en/statusline) for the full schema.

---

<div align="center">

**[MountainLabs.ai](https://mountainlabs.ai)** · [MIT](LICENSE)

</div>
