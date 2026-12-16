#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export CLAUDE_CONFIG_DIR="$scratch/Claude Code"
mkdir "$CLAUDE_CONFIG_DIR"
settings="$CLAUDE_CONFIG_DIR/settings.json"
echo '{"statusLine":{"command":"original"},"theme":"dark"}' > "$settings"
bash install.sh --claude >/dev/null
bash install.sh >/dev/null
cmd="$(jq -r .statusLine.command "$settings")"
echo '{}' | bash -c "$cmd" > "$scratch/result"
grep -q Claude "$scratch/result"
jq '.theme="light"' "$settings" > "$scratch/new"
mv "$scratch/new" "$settings"
bash install.sh --claude remove >/dev/null
jq -e '.statusLine.command=="original" and .theme=="light"' "$settings" >/dev/null
[ ! -e "$CLAUDE_CONFIG_DIR/statusline.sh" ]
cp install.sh statusline.sh checksums.txt "$scratch"
echo broken >> "$scratch/statusline.sh"
if bash "$scratch/install.sh" >/dev/null; then exit 1; fi
[ ! -e "$CLAUDE_CONFIG_DIR/statusline.sh" ]
echo 'PASS Claude installer'
