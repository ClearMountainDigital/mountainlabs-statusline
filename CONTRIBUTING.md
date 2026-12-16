# Contributing

Claude Code uses the Bash renderer in `statusline.sh`. Codex CLI uses either the
built-in Essential preset or the local MCP provider in `codex_statusline.py`.
Keep both installation paths working when changing `install.sh`.

## Setup

You need `bash`, `git`, `awk`, `date`, and [`jq`](https://jqlang.github.io/jq/). On
macOS everything but `jq` is preinstalled (`brew install jq`). [`shellcheck`](https://www.shellcheck.net/)
is needed for the lint step (`brew install shellcheck`). `python3` runs the `readme-images`
test and redraws the README pictures; without it that one test is skipped (CI fails it instead).

Use Python 3.9+ and [uv](https://docs.astral.sh/uv/) for provider tests and captures. Use `shasum` or `sha256sum` for the installer checks.

Turn on the optional pre-commit hook once per clone. It runs the golden tests, image check and shell linter before
every commit and stops the commit if either fails:

```sh
git config core.hooksPath .githooks
```

## Run the tests and the linter

Run the following checks from the repository root. CI runs the test suites on Linux and macOS. The local model check is for release maintainers with Claude transcripts.

```sh
python3 -B -m unittest discover -s tests
bash tests/claude.sh
bash tests/codex.sh
tests/run.sh                     # run all golden tests
tests/run.sh git-dirty           # run one test by name
tests/lint.sh                    # shellcheck every shell script
tests/check-models.sh            # list subagent models the price table has no row for
python3 assets/render-assets.py --check
echo '{}' | ./statusline.sh      # render once by hand with a payload
```

## Keep the goldens updated

Each `tests/fixtures/*.json` is a fake stdin payload; the harness pipes it in, strips
color codes, and diffs the text against `tests/golden/<name>.txt`. If your change alters
the output **on purpose**, regenerate the goldens and review the diff — it's the record
of what your change did:

```sh
tests/run.sh --update            # regenerate all goldens
tests/run.sh --update git-dirty  # regenerate one
```

Goldens strip ANSI, so they check layout and text, not color bytes. If you change
coloring, verify the escapes separately (see `tests/README.md`). If a test fails and the
change was **not** intended, fix the code, not the golden.

## Supported shells and utilities

- **bash 3.2** is the floor. macOS still ships bash 3.2, so avoid bash-4-isms:
  no associative arrays (`declare -A`), no `${var^^}`/`${var,,}` case conversion,
  no `|&`, no `mapfile`/`readarray`, no negative array indexing. Plain arrays,
  `${var/x/y}` substitution, and `(( ))` arithmetic are fine — they work in 3.2.
- **Portable utilities.** Assume both BSD (macOS) and GNU (Linux) `awk`, `sed`, `date`,
  and `stat`. Where the flags differ (e.g. `stat -f` vs `stat -c`), try one then fall
  back to the other, as `statusline.sh` already does.
- Keep it `shellcheck`-clean. If you must suppress a check, add a scoped
  `# shellcheck disable=` with a one-line reason.

## Comments

Comment the **why**, not the **what** — the purpose of a block and any non-obvious
gotcha, in plain prose. Skip comments that just restate the code. Use synthetic data in examples and fixtures.

## Commits and PRs

- Keep commits focused; write a clear subject line.
- Describe what changed and how you verified it (tests, lint, a manual render).
- Filing a bug or a feature idea instead? Use the issue forms — they'll prompt you for
  the details we need (your OS, bash version, terminal/font, and a payload to reproduce).

## Refresh checksums and previews

Regenerate checksums after editing either renderer. Recapture Codex modes after changing the provider or preset. For Claude-only visual changes, redraw the images directly.

Run these commands with Codex CLI on your PATH (v0.178.0 for the initial capture).

```sh
shasum -a 256 statusline.sh codex_statusline.py > checksums.txt
for mode in essential compact mountainlabs diagnostic; do
  uv run --no-project --with pyte==0.8.2 assets/capture-codex.py "$mode"
done
python3 assets/render-assets.py
python3 assets/render-assets.py --check
```

The capture uses a temporary home and Git repository, a loopback Responses fixture,
and a pseudo-terminal at 80, 128, 152 or 200 columns. Review the screen against
the corresponding SVG and overview. Commit each `assets/codex-<mode>.json` with
the generated SVGs. CI checks the preset and custom provider hashes against those
captures. Refresh the README alt text when visible values change.
