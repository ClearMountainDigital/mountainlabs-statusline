#!/usr/bin/env bash
# ============================================================================
# MountainLabs statusline — installer
# https://github.com/ClearMountainDigital/mountainlabs-statusline
#
# Copies statusline.sh into your Claude Code config dir and wires up the
# statusLine setting (backing up anything it replaces). Safe to re-run.
#
# From a clone:   ./install.sh (Claude Code) or ./install.sh --codex mountainlabs (local provider)
# One-liner:      curl -fsSL https://raw.githubusercontent.com/ClearMountainDigital/mountainlabs-statusline/main/install.sh | bash
# ============================================================================
set -euo pipefail

REPO="ClearMountainDigital/mountainlabs-statusline"
# Pin downloads to a released tag so the installer and the script it fetches move
# together — a given installer version lands a matching, checksum-verified script.
# Override to another version or bleeding-edge main via env:
#   MOUNTAINLABS_STATUSLINE_REF=main ./install.sh
# The release step bumps this default in lockstep with the tag (see RELEASING.md).
REF="${MOUNTAINLABS_STATUSLINE_REF:-v2.0.0}"
RAW="https://raw.githubusercontent.com/$REPO/$REF"
# Codex renders its own footer. Keep the preset usable without Python or a clone.
codex_status='status_line = ["model-with-reasoning", "current-dir", "git-branch", "context-used", "five-hour-limit", "weekly-limit", "estimated-thread-cost", "branch-changes"]'

install_codex(){
  local settings="${CODEX_HOME:-$HOME/.codex}/config.toml"
  local mode="${1:-essential}" title="${2:-}" source=""
  local -a runner
  if [ "$mode" != essential ] && [ "$mode" != remove ]; then
    command -v python3 >/dev/null || { echo "Custom modes require python3." >&2; exit 1; }
    python3 -I -c 'import sys; sys.exit(sys.version_info < (3, 9))' || { echo "Custom modes require Python 3.9+." >&2; exit 1; }
    source="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/codex_statusline.py"
    [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "$source" ] || { echo "Install custom modes from a clone." >&2; exit 1; }
  fi
  if python3 -I -c 'import tomlkit' 2>/dev/null; then
    runner=(python3 -I)
  elif command -v uv >/dev/null 2>&1; then
    runner=(uv run --no-config --no-project --isolated --with tomlkit==0.13.3 python -I)
  else
    echo "Install uv or Python 3 with tomlkit, or use --codex --print for manual setup." >&2
    exit 1
  fi

  "${runner[@]}" - "$settings" "$codex_status" "$mode" "$title" "$source" <<'PYTHON'
import hashlib
import json
import os
import sys
import tempfile
from pathlib import Path

import tomlkit

path = Path(sys.argv[1])
items = tomlkit.parse(sys.argv[2])["status_line"].unwrap()
if path.is_symlink():
    sys.exit(
        f"Refusing to replace symlink {path}. Use --codex --print for manual setup."
    )

original = path.read_bytes() if path.exists() else None
try:
    config = tomlkit.parse((original or b"").decode("utf-8"))
except ValueError as error:
    sys.exit(f"Cannot parse {path}: {error}")

mode, title, source = sys.argv[3:]
name = "mountainlabs-statusline"
selection = {"server": name, "tool": "footer"}
destination = path.parent / "mountainlabs-statusline.py"
record = path.parent / "mountainlabs-statusline.json"
path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)


def save(target, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        staged = Path(f.name)
        try:
            f.write(data)
            f.close()
            os.replace(staged, target)
        finally:
            if staged.exists():
                staged.unlink()


def table(parent, key):
    if key not in parent:
        parent[key] = tomlkit.table()
    if not isinstance(parent[key], dict):
        sys.exit(f"Expected a table at {key}.")
    return parent[key]


if record.is_symlink() or destination.is_symlink():
    sys.exit("Refusing to replace a symlink in the provider installation.")
try:
    prior = json.loads(record.read_text()) if record.exists() else {}
except ValueError:
    sys.exit(f"Cannot read installer state at {record}.")
if record.exists() and (
    not isinstance(prior, dict)
    or not {"managed", "original", "hash", "server"}.issubset(prior)
):
    sys.exit(f"Unrecognized file at {record}.")
if mode == "remove" and not prior:
    sys.exit("No managed Codex installation to remove.")
had_tui = "tui" in config
tui = table(config, "tui")
before = config.unwrap()
old = prior.get("original", {})
managed = prior.get("managed", {})
if not set(managed).issubset({"status_line", "terminal_title", "status_line_provider"}):
    sys.exit(f"Unexpected managed keys in {record}.")
if prior:
    for key, value in list(managed.items()):
        if tui.get(key) != value:
            # A later /statusline or /title selection belongs to the user.
            managed.pop(key)
            old.pop(key, None)
servers = config.get("mcp_servers", {})
if not isinstance(servers, dict) or servers.get(name) != prior.get("server"):
    sys.exit(f"Conflicting MCP server {name}. No changes made.")
if destination.exists() and hashlib.sha256(
    destination.read_bytes()
).hexdigest() != prior.get("hash"):
    sys.exit(f"Refusing to overwrite an unmanaged or modified {destination}.")

desired = {}
server = None
payload = None
if mode != "remove":
    desired["status_line"] = items
    if source:
        payload = Path(source).read_bytes()
        sums = Path(source).with_name("checksums.txt").read_text().splitlines()
        if f"{hashlib.sha256(payload).hexdigest()}  codex_statusline.py" not in sums:
            sys.exit("Provider checksum mismatch. Nothing installed.")
        server = {"command": "python3", "args": ["-I", "-u", str(destination), mode]}
        desired["status_line_provider"] = selection
    elif "status_line_provider" in tui:
        desired["status_line_provider"] = "default"
    if title:
        desired["terminal_title"] = [
            "spinner",
            "project",
            "git-branch",
            "task-progress",
        ]
for key in set(managed) - set(desired):
    if key in old:
        tui[key] = old[key]
    else:
        del tui[key]
for key, value in desired.items():
    if key not in managed and key in tui:
        old[key] = before["tui"][key]
    if tui.get(key) != value:
        tui[key] = value
if server:
    if servers.get(name) != server:
        table(config, "mcp_servers")[name] = server
elif prior.get("server"):
    del servers[name]
    if not servers and not prior.get("had_servers"):
        del config["mcp_servers"]
if mode == "remove" and not tui and not prior.get("had_tui", True):
    del config["tui"]
expected = config.unwrap()
for key in before:
    if key not in ("tui", "mcp_servers") and expected.get(key) != before[key]:
        sys.exit(f"Unexpected change to {key}.")
updated = tomlkit.dumps(config)
if tomlkit.parse(updated).unwrap() != expected:
    sys.exit("Cannot safely update tui.status_line. Use --codex --print.")

encoded = updated.encode("utf-8")
if original != encoded and original is not None:
    with tempfile.NamedTemporaryFile(
        dir=path.parent, prefix="config.toml.bak-statusline-", delete=False
    ) as backup:
        backup.write(original)
    print(f"Backup saved to {backup.name}")
if path.is_symlink() or (path.read_bytes() if path.exists() else None) != original:
    sys.exit(f"{path} changed during installation. Please retry.")
if payload is not None and (
    not destination.exists() or destination.read_bytes() != payload
):
    save(destination, payload)
if original != encoded:
    save(path, encoded)
if payload is None and prior.get("hash") and destination.exists():
    destination.unlink()
if mode == "remove":
    record.unlink()
else:
    state = dict(
        original=old,
        managed=desired,
        server=server,
        had_servers=prior.get("had_servers", "mcp_servers" in before),
        had_tui=prior.get("had_tui", had_tui),
        hash=hashlib.sha256(payload).hexdigest() if payload else None,
    )
    data = json.dumps(state, sort_keys=True).encode()
    if not record.exists() or record.read_bytes() != data:
        save(record, data)
PYTHON
  echo "Codex footer updated in $settings. Restart Codex CLI to see it."
}

usage(){
  echo "Usage: install.sh [--claude [remove] | --codex [essential|compact|mountainlabs|diagnostic] [--title] | --codex remove | --codex --print]" >&2
  exit 2
}

case "${1---claude}" in
  --claude) [ "$#" -le 1 ] || { [ "$#" -eq 2 ] && [ "$2" = remove ]; } || usage ;;
  --codex)
    if [ "$#" -le 3 ] && { [ "$#" -lt 3 ] || [ "$3" = --title ]; } && [ "${2:-}" != --print ]; then
      case "${2:-essential}" in
        essential|mountainlabs|compact|diagnostic) install_codex "${2:-essential}" "${3:-}" ;;
        remove) [ "$#" -eq 2 ] || usage; install_codex remove ;;
        *) usage ;;
      esac
    elif [ "$#" -eq 2 ] && [ "$2" = --print ]; then
      printf '[tui]\n%s\n' "$codex_status"
    else
      usage
    fi
    exit 0 ;;
  *) usage ;;
esac

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST="$CLAUDE_DIR/statusline.sh"
SETTINGS="$CLAUDE_DIR/settings.json"

c(){ printf '\033[38;2;%sm%s\033[0m' "$1" "$2"; }        # color helper
# The installer's own small, cosmetic palette — deliberately separate from the
# runtime statusline palette in statusline.sh (which is user-overridable, #0007).
# Named UI_* so the two never masquerade as one shared source: this is installer
# chrome, not the statusline's colors.
UI_ACCENT='63;81;71'   # ▲ progress arrow
UI_ALERT='140;72;32'   # heading + warnings
UI_OK='110;150;120'    # ✓ success
UI_MUTE='120;120;115'  # secondary / footnote text
say(){ printf '%s %s\n' "$(c "$UI_ACCENT" '▲')" "$1"; }
ok(){  printf '%s %s\n' "$(c "$UI_OK" '✓')" "$1"; }
warn(){ printf '%s %s\n' "$(c "$UI_ALERT" '!')" "$1"; }

# sha256 of a file via whichever tool is present (BSD shasum on macOS, GNU
# sha256sum on Linux). Prints the bare hash, or returns non-zero if neither exists.
sha256(){
  if   command -v shasum   >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum   "$1" | awk '{print $1}'
  else return 127; fi
}

# Verify the staged renderer before changing any existing installation.
verify(){
  local sums="$1" want have
  want="$(awk '$2 ~ /^\*?statusline\.sh$/ {print $1; exit}' "$sums")"
  have="$(sha256 "$2")" || { warn "Install shasum or sha256sum."; exit 1; }
  if [ "$want" != "$have" ]; then
    warn "Checksum mismatch for $DEST"
    echo "   expected $want"
    echo "   got      $have"
    echo "   Refusing to install a script that doesn't match its published checksum."
    exit 1
  fi
  ok "Verified checksum (sha256)"
}

printf '\n%s\n\n' "$(c "$UI_ALERT" 'MountainLabs statusline')"

# --- dependency check -------------------------------------------------------
missing=""
for dep in jq git awk; do command -v "$dep" >/dev/null 2>&1 || missing="$missing $dep"; done
if [ -n "$missing" ]; then
  warn "Missing required tools:$missing"
  echo "   Install them first, e.g.  brew install$missing"
  exit 1
fi

mkdir -p "$CLAUDE_DIR"

# Stage changes beside their destinations. A failed checksum or JSON parse
# leaves the installed script and the user's settings untouched.
state="$CLAUDE_DIR/.mountainlabs-statusline.json"
for target in "$DEST" "$SETTINGS" "$state"; do
  [ ! -L "$target" ] || { warn "Refusing to replace symlink $target"; exit 1; }
done
stage="$(mktemp -d "$CLAUDE_DIR/.mlsl.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
current="$SETTINGS"
if [ ! -f "$current" ]; then
  current="$stage/empty"
  echo '{}' > "$current"
fi
if ! jq -se 'length == 1 and (.[0] | type == "object")' "$current" >/dev/null; then
  warn "Expected one JSON object in $SETTINGS"
  exit 1
fi
if [ -f "$state" ]; then
  jq -e 'has("previous") and has("installed") and has("sha256")' "$state" >/dev/null
  if [ -f "$DEST" ] && [ "$(sha256 "$DEST")" != "$(jq -r .sha256 "$state")" ]; then
    warn "Preserving modified $DEST. Review it before changing the installation."
    exit 1
  fi
fi
if [ "${2:-}" = remove ]; then
  [ -f "$state" ] || { warn "No managed Claude installation."; exit 1; }
  jq --slurpfile saved "$state" '
    if .statusLine == $saved[0].installed then
      del(.statusLine) + $saved[0].previous
    else . end' "$current" > "$stage/settings"
else
  if [ -f "$DEST" ] && [ ! -f "$state" ] && ! grep -q '^# MountainLabs .*Claude Code statusline' "$DEST"; then
    warn "Preserving unrelated $DEST. Move it before installing."
    exit 1
  fi
  src="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
  if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "$src/statusline.sh" ]; then
    cp "$src/statusline.sh" "$stage/statusline.sh"
    cp "$src/checksums.txt" "$stage/checksums.txt"
  else
    curl -fsSL "$RAW/statusline.sh" -o "$stage/statusline.sh"
    curl -fsSL "$RAW/checksums.txt" -o "$stage/checksums.txt"
  fi
  verify "$stage/checksums.txt" "$stage/statusline.sh"
  chmod 700 "$stage/statusline.sh"
  printf -v cmd '%q' "$DEST"
  jq --arg cmd "$cmd" '.statusLine={type:"command",command:$cmd,padding:0}' "$current" > "$stage/settings"
  prior="${state}"
  [ -f "$prior" ] || prior="$stage/none"
  echo '{}' > "$stage/none"
  jq --slurpfile old "$prior" --slurpfile updated "$stage/settings" \
    --arg hash "$(sha256 "$stage/statusline.sh")" --arg legacy "$DEST" '
    {sha256:$hash,installed:$updated[0].statusLine,
     previous:(if .statusLine==$old[0].installed and ($old[0]|has("previous")) then $old[0].previous
       elif .statusLine.command==$legacy or .statusLine.command==$updated[0].statusLine.command then {}
       elif has("statusLine") then {statusLine} else {} end)}' "$current" > "$stage/state"
  if [ -f "$DEST" ] && [ ! -f "$state" ]; then
    backup="$(mktemp "$DEST.bak-statusline.XXXXXXXX")"
    cp "$DEST" "$backup"
    say "Original script saved to $backup"
  fi
fi
if ! cmp -s "$current" "$stage/settings"; then
  if [ -f "$SETTINGS" ]; then
    backup="$(mktemp "$SETTINGS.bak-statusline.XXXXXXXX")"
    cp "$SETTINGS" "$backup"
    say "Settings saved to $backup"
  fi
  chmod 600 "$stage/settings"
  mv "$stage/settings" "$SETTINGS"
fi
if [ "${2:-}" = remove ]; then
  rm -f "$DEST" "$state"
  ok "Removed Claude statusline. Restart Claude Code."
  exit 0
fi
chmod 600 "$stage/state"
mv "$stage/statusline.sh" "$DEST"
mv "$stage/state" "$state"
ok "Installed $DEST and configured $SETTINGS"

# --- done -------------------------------------------------------------------
printf '\n%s\n' "$(c "$UI_OK" 'Done.')"
c "$UI_MUTE" 'Next:'; printf '\n'
echo "  1. Install a Nerd Font for the glyphs, e.g.  brew install --cask font-jetbrains-mono-nerd-font"
echo "     then set your terminal font to it (JetBrainsMono Nerd Font)."
echo "  2. Restart Claude Code (or start a new session) to see the bar."
echo "  3. Optional MountainLabs terminal theme: examples/ghostty.config"
printf '\n%s\n\n' "$(c "$UI_MUTE" 'Note: a project .claude/settings.json can override the user-level statusLine — see the README.')"
