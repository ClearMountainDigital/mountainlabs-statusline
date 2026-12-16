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

# Exercise upgrade, mode switches and removal with an existing third-party provider.
export CODEX_HOME="$scratch/v2"
mkdir "$CODEX_HOME"
config="$CODEX_HOME/config.toml"
cat > "$config" <<'TOML'
[tui]
status_line = ["model"]
status_line_provider = {server = "other", tool = "footer"}
terminal_title = ["project"]
[mcp_servers.other]
command = "other"
TOML
cp "$config" "$scratch/initial"
bash install.sh --codex mountainlabs --title
grep -q task-progress "$config"
grep -q mountainlabs-statusline "$config"
cmp codex_statusline.py "$CODEX_HOME/mountainlabs-statusline.py"
cp "$config" "$scratch/installed"
bash install.sh --codex mountainlabs --title
cmp "$config" "$scratch/installed"
bash install.sh --codex compact
grep -q '"compact"' "$config"
grep -Fq 'terminal_title = ["project"]' "$config"
bash install.sh --codex diagnostic
grep -q '"diagnostic"' "$config"
bash install.sh --codex essential
[ ! -f "$CODEX_HOME/mountainlabs-statusline.py" ]
grep -q 'status_line_provider = "default"' "$config"
bash install.sh --codex remove
grep -Fq 'status_line = ["model"]' "$config"
grep -q 'server = "other"' "$config"
grep -q 'command = "other"' "$config"
[ ! -f "$CODEX_HOME/mountainlabs-statusline.json" ]
echo "unmanaged" > "$CODEX_HOME/mountainlabs-statusline.py"
if bash install.sh --codex compact 2>/dev/null; then exit 1; fi
grep -qx unmanaged "$CODEX_HOME/mountainlabs-statusline.py"
echo "PASS Codex provider lifecycle"
