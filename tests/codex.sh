#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch" CLAUDE_CONFIG_DIR="$scratch/claude" CODEX_HOME="$scratch/custom home"
config="$CODEX_HOME/config.toml"

bash install.sh --codex --print > "$scratch/preset"
[ ! -e "$CODEX_HOME" ]
grep -Fq '"model-with-reasoning", "current-dir", "git-branch", "context-used", "five-hour-limit", "weekly-limit", "estimated-thread-cost", "branch-changes"' "$scratch/preset"
bash install.sh --codex
cmp "$scratch/preset" "$config"
bash install.sh --codex
! compgen -G "$config.bak-statusline-*" >/dev/null || exit 1

cat > "$config" <<'TOML'
# user settings
[tui]
status_line = [
  "model"
] # footer
animations = false

[tui.child]
name = "keep"
TOML
cp "$config" "$scratch/original"
bash install.sh --codex
cmp "$scratch/original" "$config".bak-statusline-*
grep -Fq '"branch-changes"] # footer' "$config"
diff <(tail -n 4 "$scratch/original") <(tail -n 4 "$config")
grep -q '^# user settings' "$config"

printf '[broken\n' > "$config"
if bash install.sh --codex 2>/dev/null; then exit 1; fi
cmp <(printf '[broken\n') "$config"
if bash install.sh --codex --typo 2>/dev/null; then exit 1; fi
[ ! -e "$CLAUDE_CONFIG_DIR" ]
[ ! -e "$HOME/.codex" ]
echo "PASS Codex installer"
