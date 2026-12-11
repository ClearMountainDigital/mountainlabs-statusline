#!/usr/bin/env bash
# ============================================================================
# MountainLabs statusline — model check  (issue #0011)
#
# Lists every model ID in recent subagent transcripts that the agent_spend price
# table has no row for. Such an ID is still priced, by its family's fallback row,
# but at a guessed rate: it means a new model shipped and the table needs a row.
# The table drifted for months before this check existed, because a new model
# quietly matched an old row. Run it before every release (RELEASING.md).
#
#   tests/check-models.sh                  # ~/.claude/projects, last 30 days
#   tests/check-models.sh <dir> [days]     # another transcript root / window
#
# Exit 0 = every ID has a row. Exit 1 = at least one ID uses a fallback row.
# ============================================================================
set -u

SELF="${BASH_SOURCE[0]:-$0}"
ROOT="$(cd "$(dirname "$SELF")/.." && pwd)"
DIR="${1:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects}"
DAYS="${2:-30}"

# The price table itself, cut from statusline.sh, so this check can never
# disagree with what the statusline actually charges.
fn="$(awk '/# rates-begin/{p=1} p{print} /# rates-end/{exit}' "$ROOT/statusline.sh")"
[ -n "$fn" ] || { echo "check-models: rates-begin/rates-end markers not found in statusline.sh" >&2; exit 2; }

# One jq per file, reading raw lines and skipping any that don't parse: a live
# session's transcript can end in a half-written line, and a single stream over
# every file would stop there and drop all later files — a false clean result.
# <synthetic> marks a placeholder line Claude Code writes with zero usage.
ids="$(find "$DIR" -path '*/subagents/*.jsonl' -mtime "-$DAYS" \
    -exec jq -rR 'fromjson? | select(.type=="assistant") | .message.model // empty' {} \; 2>/dev/null |
  grep -v '^<synthetic>$' | sort -u)"
[ -n "$ids" ] || { echo "check-models: no subagent transcripts in $DIR from the last $DAYS days"; exit 0; }

printf '%s\n' "$ids" | awk "$fn"'
  { rates($0, 0); printf "%-9s %s\n", (hit=="row" ? "ok" : "NO ROW"), $0; if(hit!="row") bad=1 }
  END { if(bad){ print "\nAdd a row for each NO ROW model in agent_spend rates() (statusline.sh)."; exit 1 } }'
