#!/usr/bin/env bash
# ============================================================================
# MountainLabs statusline — golden-output test harness  (issue #0001)
#
#   tests/run.sh                 run all fixtures, diff against goldens
#   tests/run.sh <name>          run a single fixture (e.g. git-dirty)
#   tests/run.sh --update        regenerate all goldens
#   tests/run.sh --update <name> regenerate one golden
#
# Each fixture in tests/fixtures/*.json is piped through statusline.sh; the
# output has ANSI stripped and is diffed against tests/golden/<name>.txt.
# The environment is frozen (clock, git identity/dates, HOME/XDG, git config)
# so output is deterministic on any machine. See tests/README.md.
# ============================================================================
set -u

# Clear every inherited GIT_* variable before any git call. A git hook runs this
# script with GIT_DIR / GIT_INDEX_FILE pointing at the real repo, and the fixture
# builders' git calls then act on it instead of their temp repos: a pre-commit run
# once renamed the working branch to main and set core.bare=true. The harness sets
# its own GIT_CONFIG_* further down.
for _v in $(compgen -e | grep '^GIT_'); do unset "$_v"; done

SELF="${BASH_SOURCE[0]:-$0}"
TESTS_DIR="$(cd "$(dirname "$SELF")" && pwd)"
ROOT="$(dirname "$TESTS_DIR")"
STATUSLINE="$ROOT/statusline.sh"
FIXDIR="$TESTS_DIR/fixtures"
GOLDDIR="$TESTS_DIR/golden"

UPDATE=0
if [ "${1:-}" = "--update" ]; then UPDATE=1; shift; fi
# --raw <name>: print that fixture's output with its color escapes kept and compare
# nothing. assets/render-assets.py draws the README preview from it.
RAW=0
if [ "${1:-}" = "--raw" ]; then RAW=1; shift; fi
if [ "$RAW" = 1 ] && [ -z "${1:-}" ]; then echo "usage: tests/run.sh --raw <fixture-name>" >&2; exit 2; fi
ONLY="${1:-}"

# ---- deterministic environment --------------------------------------------
NOW=1767225600                       # 2026-01-01T00:00:00Z — the frozen "now"
export LC_ALL=C
export GIT_AUTHOR_NAME='MountainLabs Test' GIT_AUTHOR_EMAIL='test@mountainlabs.test'
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
export GIT_AUTHOR_DATE='2026-01-01T00:00:00 +0000'
export GIT_COMMITTER_DATE='2026-01-01T00:00:00 +0000'
# ignore the developer's global/system git config so object format (sha1),
# gpgsign, aliases, etc. can't leak into the goldens
export GIT_CONFIG_SYSTEM=/dev/null

TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/mlsl-tests.XXXXXX")"
trap 'rm -rf "$TMPROOT"' EXIT

# Pin init.defaultBranch instead of nulling global config: with /dev/null we
# inherited git's *compiled* default, which is `main` on some builds and
# `master` on others. mk_repo_dirty clones a bare whose HEAD follows that
# default, so `master` left the remote clone with a broken checkout (r1/r2
# commits silently failed → no "behind" count). A controlled config file keeps
# the isolation while making the branch name deterministic everywhere.
export GIT_CONFIG_GLOBAL="$TMPROOT/gitconfig"
printf '[init]\n\tdefaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
# stop git from discovering any real repo above the temp workspaces
export GIT_CEILING_DIRECTORIES="$TMPROOT"
# isolate the agent-spend on-disk cache
export XDG_CACHE_HOME="$TMPROOT/cache"
# isolate user config (#0007) so a real ~/.config file can't leak into goldens;
# per-fixture <name>.env files may point MOUNTAINLABS_STATUSLINE_CONFIG at a
# committed sample conf, referenced via the exported $ROOT.
export XDG_CONFIG_HOME="$TMPROOT/config"
unset MOUNTAINLABS_STATUSLINE_CONFIG COLUMNS
# Clear every tunable the script reads from the environment (env > file > default),
# so a palette or threshold in the developer's shell can't reach a golden or the
# README pictures. The names come from the script's own `: "${NAME:=...}"` lines.
# shellcheck disable=SC2016  # the ${ in the patterns is literal text to match
while read -r _t; do unset "$_t"; done < <(grep -v '^[[:space:]]*#' "$ROOT/statusline.sh" \
  | grep -o ': "\${[A-Z_][A-Z0-9_]*:=' | sed 's/^: "\${//; s/:=$//' | sort -u)
export ROOT

# Freeze `date +%s` via a PATH shim so the 5h/weekly reset countdowns are stable.
# statusline.sh calls `date` only as `date +%s`; anything else falls through.
REALDATE="$(command -v date)"
mkdir -p "$TMPROOT/bin"
cat > "$TMPROOT/bin/date" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = "+%s" ]; then echo $NOW; exit 0; fi
exec "$REALDATE" "\$@"
EOF
chmod +x "$TMPROOT/bin/date"
export PATH="$TMPROOT/bin:$PATH"

ESC=$'\033'
strip_ansi(){ LC_ALL=C sed "s/${ESC}\[[0-9;]*m//g"; }

# ---- git fixture builders --------------------------------------------------
# Each silences all git chatter and echoes ONLY the workspace path to render.
ginit(){ git -C "$1" init -q >/dev/null 2>&1; }

mk_repo_clean(){
  local d="$TMPROOT/git-clean/my-project"; mkdir -p "$d"
  ginit "$d"
  printf 'base\n' > "$d/README.md"
  git -C "$d" add -A >/dev/null 2>&1
  git -C "$d" commit -qm base >/dev/null 2>&1
  git -C "$d" branch -M main >/dev/null 2>&1
  echo "$d"
}

mk_repo_detached(){
  local d="$TMPROOT/git-detached/my-project"; mkdir -p "$d"
  ginit "$d"
  printf 'a\n' > "$d/README.md"
  git -C "$d" add -A >/dev/null 2>&1
  git -C "$d" commit -qm a >/dev/null 2>&1
  printf 'b\n' >> "$d/README.md"
  git -C "$d" commit -aqm b >/dev/null 2>&1
  git -C "$d" branch -M main >/dev/null 2>&1
  git -C "$d" checkout -q HEAD~1 >/dev/null 2>&1   # detach at first commit
  echo "$d"
}

mk_repo_worktree(){
  local main="$TMPROOT/git-worktree/my-project" wt="$TMPROOT/git-worktree/feature-wt"
  mkdir -p "$main"
  ginit "$main"
  printf 'base\n' > "$main/README.md"
  git -C "$main" add -A >/dev/null 2>&1
  git -C "$main" commit -qm base >/dev/null 2>&1
  git -C "$main" branch -M main >/dev/null 2>&1
  git -C "$main" worktree add -q -b feature "$wt" >/dev/null 2>&1
  echo "$wt"
}

mk_repo_rename(){
  # a STAGED rename — porcelain v2 emits a type "2" (R.) entry, which no other
  # fixture produces; guards the v2 parser added in #0006. Counts as staged=1.
  local d="$TMPROOT/git-rename/my-project"; mkdir -p "$d"
  ginit "$d"
  printf 'contents\n' > "$d/oldname.txt"
  git -C "$d" add -A >/dev/null 2>&1
  git -C "$d" commit -qm base >/dev/null 2>&1
  git -C "$d" branch -M main >/dev/null 2>&1
  git -C "$d" mv oldname.txt newname.txt >/dev/null 2>&1
  echo "$d"
}

mk_repo_untracked_dir(){
  # a clean repo plus an untracked DIRECTORY holding 3 files. Guards #0006's use
  # of --untracked-files=all: git status would otherwise collapse the dir to one
  # "?" entry (=> "…1"), while the old `ls-files --others` counted each file
  # (=> "…3"). The expected render is "…3", so this fixture fails if the flag is dropped.
  local d="$TMPROOT/git-untracked-dir/my-project"; mkdir -p "$d"
  ginit "$d"
  printf 'base\n' > "$d/README.md"
  git -C "$d" add -A >/dev/null 2>&1
  git -C "$d" commit -qm base >/dev/null 2>&1
  git -C "$d" branch -M main >/dev/null 2>&1
  mkdir -p "$d/notes"
  printf 'a\n' > "$d/notes/a.txt"; printf 'b\n' > "$d/notes/b.txt"; printf 'c\n' > "$d/notes/c.txt"
  echo "$d"
}

mk_repo_dirty(){  # $1 optional folder name, so two fixtures can each build one
  local root="$TMPROOT/${1:-git-dirty}"
  local bare="$root/origin.git" work="$root/my-project" rc="$root/remoteclone"
  mkdir -p "$root"
  git init -q --bare "$bare" >/dev/null 2>&1
  git clone -q "$bare" "$work" >/dev/null 2>&1
  printf 'base\n' > "$work/f.txt"
  git -C "$work" add -A >/dev/null 2>&1
  git -C "$work" commit -qm base >/dev/null 2>&1
  git -C "$work" branch -M main >/dev/null 2>&1
  git -C "$work" push -q -u origin main >/dev/null 2>&1
  # two remote-only commits (local will be 2 behind after fetch)
  git clone -q "$bare" "$rc" >/dev/null 2>&1
  printf 'r1\n' >> "$rc/f.txt"; git -C "$rc" commit -aqm r1 >/dev/null 2>&1
  printf 'r2\n' >> "$rc/f.txt"; git -C "$rc" commit -aqm r2 >/dev/null 2>&1
  git -C "$rc" push -q origin main >/dev/null 2>&1
  # one local-only commit (1 ahead)
  printf 'localextra\n' > "$work/g.txt"
  git -C "$work" add g.txt >/dev/null 2>&1
  git -C "$work" commit -qm local >/dev/null 2>&1
  git -C "$work" fetch -q >/dev/null 2>&1
  # working-tree state: 1 modified (tracked), 1 staged (new), 1 untracked
  printf 'modified\n' >> "$work/f.txt"
  printf 'staged\n' > "$work/staged.txt"; git -C "$work" add staged.txt >/dev/null 2>&1
  printf 'x\n' > "$work/untracked.txt"
  echo "$work"
}

mk_agent_transcript(){
  local base="$TMPROOT/agent-spend/session.jsonl"
  local sub="$TMPROOT/agent-spend/session/subagents"
  mkdir -p "$sub"
  {
    printf '%s\n' '{"type":"assistant","message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":1000,"output_tokens":2000,"cache_read_input_tokens":5000,"cache_creation_input_tokens":3000}}}'
    printf '%s\n' '{"type":"assistant","message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":500,"output_tokens":800}}}'
  } > "$sub/agent-1.jsonl"
  echo "$base"
}

mk_agent_transcript_fable(){
  # Locks the Fable 5 / Mythos 5 rate ($10 in / $50 out per MTok). One assistant
  # line at 1M in + 1M out prices to exactly $10 + $50 = $60.00, so the golden is
  # a clean check that agent_spend's `fable|mythos` branch is hit and not shadowed
  # by the opus/sonnet branches below it.
  local base="$TMPROOT/agent-spend-fable/session.jsonl"
  local sub="$TMPROOT/agent-spend-fable/session/subagents"
  mkdir -p "$sub"
  printf '%s\n' '{"type":"assistant","message":{"model":"claude-fable-5","usage":{"input_tokens":1000000,"output_tokens":1000000}}}' > "$sub/agent-1.jsonl"
  echo "$base"
}

mk_agent_transcript_opus5(){
  # Locks the Opus 5 rate ($5 in / $25 out per MTok). One assistant line at 1M in
  # + 1M out prices to exactly $5 + $25 = $30.00. Opus 5's ID (claude-opus-5) is
  # NOT matched by the opus-4-(5|6|7|8) branch, so this guards that agent_spend
  # routes it to the $5/$25 tier and not the $15/$75 opus fallback (which would
  # render ~$90.00).
  local base="$TMPROOT/agent-spend-opus5/session.jsonl"
  local sub="$TMPROOT/agent-spend-opus5/session/subagents"
  mkdir -p "$sub"
  printf '%s\n' '{"type":"assistant","message":{"model":"claude-opus-5","usage":{"input_tokens":1000000,"output_tokens":1000000}}}' > "$sub/agent-1.jsonl"
  echo "$base"
}

# ---- payload assembly ------------------------------------------------------
# Sibling <name>.agents*.jsonl files become that fixture's subagent transcripts,
# one agent per file, so a pricing case is plain files, not a new mk_* function.
# They live outside the workspace: inside a git fixture they'd count as untracked.
attach_agents(){  # $1 fixture name  $2 workspace (unused)  $3 payload -> payload on stdout
  local f i=0 sub="$TMPROOT/agents-$1/session/subagents"
  for f in "$FIXDIR/$1".agents*.jsonl; do
    [ -f "$f" ] || continue
    i=$((i + 1)); mkdir -p "$sub"; cp "$f" "$sub/agent-$i.jsonl"
  done
  if [ "$i" -gt 0 ]; then printf '%s' "$3" | jq --arg tp "$TMPROOT/agents-$1/session.jsonl" '.transcript_path=$tp'
  else printf '%s' "$3"; fi
}

build_payload(){  # $1 fixture name -> final JSON on stdout
  local name="$1" base ws tp
  base="$(cat "$FIXDIR/$name.json")"
  case "$name" in
    empty)         printf '%s' "$base"; return 0 ;;
    git-clean)     ws="$(mk_repo_clean)" ;;
    git-dirty)     ws="$(mk_repo_dirty)" ;;
    git-detached)  ws="$(mk_repo_detached)" ;;
    git-worktree)  ws="$(mk_repo_worktree)" ;;
    git-rename)    ws="$(mk_repo_rename)" ;;
    git-untracked-dir) ws="$(mk_repo_untracked_dir)" ;;
    agent-spend)
        ws="$TMPROOT/agent-spend"; mkdir -p "$ws"
        tp="$(mk_agent_transcript)"
        base="$(printf '%s' "$base" | jq --arg tp "$tp" '.transcript_path=$tp')"
        ;;
    agent-spend-fable)
        ws="$TMPROOT/agent-spend-fable"; mkdir -p "$ws"
        tp="$(mk_agent_transcript_fable)"
        base="$(printf '%s' "$base" | jq --arg tp "$tp" '.transcript_path=$tp')"
        ;;
    agent-spend-opus5)
        ws="$TMPROOT/agent-spend-opus5"; mkdir -p "$ws"
        tp="$(mk_agent_transcript_opus5)"
        base="$(printf '%s' "$base" | jq --arg tp "$tp" '.transcript_path=$tp')"
        ;;
    readme-preview) ws="$(mk_repo_dirty readme-preview)"; base="$(attach_agents "$name" "$ws" "$base")" ;;
    *)             ws="$TMPROOT/$name"; mkdir -p "$ws"; base="$(attach_agents "$name" "$ws" "$base")" ;;
  esac
  printf '%s' "$base" | jq --arg d "$ws" '.workspace.current_dir=$d'
}

# ---- run -------------------------------------------------------------------
mkdir -p "$GOLDDIR"
pass=0; fail=0; upd=0; skip=0
for fx in "$FIXDIR"/*.json; do
  name="$(basename "$fx" .json)"
  [ -n "$ONLY" ] && [ "$ONLY" != "$name" ] && continue
  gold="$GOLDDIR/$name.txt"
  # An optional <name>.env is sourced (exported) only for that fixture, so a case
  # can exercise env-var / config-file overrides (#0007). Absent = plain run.
  envfile="$FIXDIR/$name.env"
  raw="$(build_payload "$name" | (
    # shellcheck disable=SC1090  # per-fixture override file, path is dynamic
    [ -f "$envfile" ] && { set -a; . "$envfile"; set +a; }
    exec "$STATUSLINE"
  ))"; rc=$?
  # --raw passes a statusline failure on, so render-assets.py stops instead of
  # drawing an empty picture.
  if [ "$RAW" = 1 ]; then printf '%s\n' "$raw"; exit "$rc"; fi
  out="$(printf '%s\n' "$raw" | strip_ansi)"

  if [ "$UPDATE" = 1 ]; then
    printf '%s\n' "$out" > "$gold"
    printf 'UPDATED  %s\n' "$name"; upd=$((upd + 1)); continue
  fi
  if [ ! -f "$gold" ]; then
    printf 'MISSING  %s  (run: tests/run.sh --update %s)\n' "$name" "$name"
    fail=$((fail + 1)); continue
  fi
  if [ "$out" = "$(cat "$gold")" ]; then
    printf 'PASS     %s\n' "$name"; pass=$((pass + 1))
  else
    printf 'FAIL     %s\n' "$name"
    diff <(cat "$gold") <(printf '%s\n' "$out") | sed 's/^/         /'
    fail=$((fail + 1))
  fi
done

# check-models self-test: a model with a row passes, one without is flagged. It
# reads the live price table, so a lost rates-begin/end marker fails here too.
if [ "$UPDATE" = 0 ] && { [ -z "$ONLY" ] || [ "$ONLY" = check-models ]; }; then
  cm="$TMPROOT/check-models/p/s/subagents"; mkdir -p "$cm"
  # The first line is cut short, like a transcript a live session is still
  # writing: the lines after it must still be read.
  printf '%s\n' '{"type":"assistant","message":{"mod' \
                '{"type":"assistant","message":{"model":"claude-opus-5-5"}}' \
                '{"type":"assistant","message":{"model":"claude-opus-9-9"}}' > "$cm/agent-1.jsonl"
  cmout="$("$TESTS_DIR/check-models.sh" "$TMPROOT/check-models" 2>&1)"; cmrc=$?
  if [ "$cmrc" -eq 1 ] && printf '%s\n' "$cmout" | grep -q '^ok  *claude-opus-5-5$' \
     && printf '%s\n' "$cmout" | grep -q '^NO ROW  *claude-opus-9-9$'; then
    printf 'PASS     check-models\n'; pass=$((pass + 1))
  else
    printf 'FAIL     check-models  (exit %s)\n' "$cmrc"
    printf '%s\n' "$cmout" | sed 's/^/         /'; fail=$((fail + 1))
  fi
fi

# readme-images: the README pictures and text example are drawn from the
# readme-preview fixture and examples/ghostty.config. A change to either, or to
# what the script prints, fails here until assets/render-assets.py is re-run.
# It needs python3. On a contributor's machine without it the test is skipped. In
# CI (CI=true) a missing python3 fails, so the check can't switch itself off there.
if [ "$UPDATE" = 0 ] && { [ -z "$ONLY" ] || [ "$ONLY" = readme-images ]; }; then
  if ! command -v python3 >/dev/null 2>&1 && [ "${CI:-}" = true ]; then
    printf 'FAIL     readme-images  (needs python3; CI must run this check)\n'; fail=$((fail + 1))
  elif ! command -v python3 >/dev/null 2>&1; then
    printf 'SKIP     readme-images  (needs python3)\n'; skip=$((skip + 1))
  elif riout="$(python3 "$ROOT/assets/render-assets.py" --check 2>&1)"; then
    printf 'PASS     readme-images\n'; pass=$((pass + 1))
  else
    printf 'FAIL     readme-images\n'
    printf '%s\n' "$riout" | sed 's/^/         /'; fail=$((fail + 1))
  fi
fi

if [ -n "$ONLY" ] && [ "$((pass + fail + upd + skip))" -eq 0 ]; then
  printf 'No fixture named "%s" in %s\n' "$ONLY" "$FIXDIR"; exit 2
fi
if [ "$UPDATE" = 1 ]; then printf '\nUpdated %d golden(s).\n' "$upd"; exit 0; fi
printf '\n%d passed, %d failed.\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
