#!/usr/bin/env bash
# ============================================================================
# MountainLabs — Claude Code statusline          v2.0.0-dev · MIT · MountainLabs.ai
# https://github.com/ClearMountainDigital/mountainlabs-statusline
#
# A two-line live dashboard rendered above the Claude Code prompt:
#   Line 1 (identity):  model+effort · folder · git branch/worktree/status
#   Line 2 (telemetry): context · 5h/weekly caps · cost+burn · agent spend · churn · timer
#
# Reads the native status JSON Claude Code streams on stdin — no log scraping
# and no estimates of our own; the same numbers the app itself reports.
#
# Requires: bash, jq, git, awk, date — plus a Nerd Font for the  branch /
#  folder /  worktree / powerline separator glyphs.
set -o pipefail
input="$(cat)"
# ------------------------------------------------------------------ data ----
# One jq pass reads every field as a single delimited row (fixed
# order) instead of forking jq once per field. The `// ""` / `// 0` / literal
# defaults preserve the same graceful fallbacks the per-field reads had (an
# absent field reads empty/zero). If jq is missing or the input is unparseable,
# every variable reads empty — the same degradation as before.
#   The delimiter is the ASCII unit separator (\x1f), NOT a tab: `read` treats
#   tab as IFS-whitespace and would collapse consecutive empty fields, shifting
#   every later column. \x1f is non-whitespace, so empty columns are preserved.
#   Notes: fast mode is the boolean .fast_mode. It must be tested with `== true`,
#   not `//`, because jq's `//` treats false as missing. .speed/.fast are older
#   undocumented spellings, still honored but only when they really say fast.
#   .transcript_path/.session_id locate this session's subagents.
IFS=$'\037' read -r \
  MODEL EFFORT DIR WT COST DUR_MS ADDED REMOVED \
  CTX_PCT IN_TOK CTX_SIZE FIVE_H SEVEN_D FIVE_RESET SEVEN_RESET \
  FAST TRANSCRIPT SESSION PR REVIEW THINKING AGENT CACHE HIT MISSES CAUSE BUDGET API_MS < <(printf '%s' "$input" | jq -r '
    [ (.model.display_name // "Claude"),
      (.effort.level // ""),
      (.workspace.current_dir // .cwd // ""),
      (.workspace.git_worktree // .worktree.name // ""),
      (.cost.total_cost_usd // 0),
      (.cost.total_duration_ms // 0),
      (.cost.total_lines_added // 0),
      (.cost.total_lines_removed // 0),
      (.context_window.used_percentage // ""),
      (.context_window.total_input_tokens // 0),
      (.context_window.context_window_size // 200000),
      (.rate_limits.five_hour.used_percentage // ""),
      (.rate_limits.seven_day.used_percentage // ""),
      (.rate_limits.five_hour.resets_at // ""),
      (.rate_limits.seven_day.resets_at // ""),
      (if .fast_mode == true or .speed == "fast" or .fast == true then "fast" else "" end),
      (.transcript_path // ""),
      (.session_id // ""),
      (if .pr.number then (if .pr.kind=="mr" then "MR" else "PR" end)+"#"+(.pr.number|tostring) else "" end),
      (.pr.review_state // ""),
      (if .thinking.enabled == true then "thinking" else "" end),
      (.agent.name // "" | .[0:24]),
      (if .prompt_cache.caching_observed then (if .prompt_cache.warm then "warm" else "cold" end) else "" end),
      (if .prompt_cache.hit_ratio != null then (.prompt_cache.hit_ratio * 100 | round) else "" end),
      (.prompt_cache.misses // ""),
      (.prompt_cache.last_miss_cause // "" | if type=="string" then .[0:32] else "" end),
      (.rate_limits.spend_limit.used_percentage // ""),
      (.cost.total_api_duration_ms // "") ] | map(tostring | gsub("[[:cntrl:]]"; "")) | join("\u001f")' 2>/dev/null)

# detect + strip a "(1M context)" suffix; mark it so line 1 shows a compact ∞ glyph
HAS_1M=""; case "$MODEL" in *"(1M context)"*) HAS_1M=1; MODEL="${MODEL/ (1M context)/}";; esac

# ---------------------------------------------------------------- config ----
# Update-safe configuration (#0007). Every tunable below (thresholds, palette,
# effort glyphs) is overridable, so re-installing or upgrading — which overwrites
# this whole script — never clobbers a user's tweaks. Precedence, highest first:
#   1. environment variable   e.g.  CTX_RED_TOK=250000
#   2. config file            KEY=value lines, sourced as shell
#   3. built-in default       the `: "${VAR:=...}"` fallbacks below
# Config file: $MOUNTAINLABS_STATUSLINE_CONFIG if set, else
#   ${XDG_CONFIG_HOME:-~/.config}/mountainlabs-statusline/config  (absent = no-op).
# It's a plain KEY=value file you own — same trust as this script; keep it to
# assignments (it's sourced). See examples/statusline.conf.
_ml_config="${MOUNTAINLABS_STATUSLINE_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/mountainlabs-statusline/config}"
if [ -r "$_ml_config" ]; then
  # Snapshot any tunable already set in the environment so it outranks the file
  # (env > file). printf %q keeps values re-eval-safe; only env-set names are
  # captured, so with no env overrides this builds nothing and the eval is skipped.
  _ml_snap=""
  for _v in ML_LAYOUT CTX_WARN_PCT CTX_DANGER_PCT CTX_GOOD_TOK CTX_RED_TOK COST_WARN COST_DANGER \
            CREAM FOREST RUST STONE SLATE RED SAGE DIM SKY AMBER TRACK \
            EFFORT_HIGH EFFORT_XHIGH EFFORT_MAX; do
    [ -n "${!_v+x}" ] && _ml_snap+="$(printf '%s=%q; ' "$_v" "${!_v}")"
  done
  # shellcheck disable=SC1090  # user config path is intentionally dynamic
  . "$_ml_config"
  [ -n "$_ml_snap" ] && eval "$_ml_snap"   # re-apply env values so env beats file
fi

# -------------------------------------------------------------- tunables ----
# Defaults only — each is overridable via env var or the config file above.
# The 5h/weekly cap bars flip in three zones, as % of the cap:
: "${ML_LAYOUT:=auto}"
# Claude reserves four columns. No reported width keeps the full renderer.
if [ "$ML_LAYOUT" = auto ]; then
  case "${COLUMNS:-}" in
    ""|*[!0-9]*) ML_LAYOUT=full ;;
    *) if [ "$COLUMNS" -lt 140 ]; then ML_LAYOUT=compact; else ML_LAYOUT=full; fi ;;
  esac
fi
: "${CTX_WARN_PCT:=70}"     # caps: sage -> rust at this % of the cap
: "${CTX_DANGER_PCT:=90}"   # caps: rust -> red  at this %
# The context bar is a smooth gradient keyed on ABSOLUTE tokens (not % of window):
# quality degrades past ~100k regardless of a 1M window, so color follows tokens.
: "${CTX_GOOD_TOK:=100000}" # end of the "smart zone" — pure sage up to here
: "${CTX_RED_TOK:=400000}"  # tokens at which the bar hits full red, then clamps (dumb zone)
: "${COST_WARN:=5}"         # session cost:   sage -> rust at this many dollars
: "${COST_DANGER:=20}"      # ...             rust -> red  at this many dollars

# --------------------------------------------------------------- palette ----
# MountainLabs.ai / Clear Mountain Provisions. Defaults only — override any hue
# via env var or config file (each an `R;G;B` triple).
# Accent hues are tuned for contrast: FOREST/STONE/SLATE are line-1 segment
# BACKGROUNDS; the rest are FOREGROUNDS that must stay legible both on those
# mid-tone backgrounds (WCAG 1.4.11 UI ≥3.0) and on a dark terminal (AA ≥4.5).
: "${CREAM:=242;242;242}"
: "${FOREST:=63;81;71}";  : "${RUST:=226;138;74}"; : "${STONE:=113;106;86}"
: "${SLATE:=73;91;108}";  : "${RED:=238;108;100}";  : "${SAGE:=150;200;165}"
: "${DIM:=158;158;150}"
: "${SKY:=150;180;205}";  : "${AMBER:=208;170;104}"; : "${TRACK:=64;64;60}"   # readable accents + bar track

# effort flair glyphs — overridable; their colors come from the palette above
: "${EFFORT_HIGH:=▲}"
: "${EFFORT_XHIGH:=▲▲}"
: "${EFFORT_MAX:=◆◆◆}"

# Precompute the ANSI escapes once instead of forking a subshell per color.
# `$(fg "$SAGE")` used to fork on every call — dozens per render, and once per
# cell inside bar(). Here we build the escape strings at startup: RS is the
# reset, and FG_<NAME> holds the truecolor foreground escape for each palette
# entry used as a foreground. The three segment BACKGROUNDS (FOREST/STONE/SLATE)
# stay as raw triplets and are built inline as "${ESC}[48;2;${rgb}m"; dynamic
# foregrounds (gradient/threshold results) likewise as "${ESC}[38;2;${rgb}m".
# Bytes are identical to the old functions — the golden tests strip ANSI, so a
# raw capture guards the escape sequences (see issue #0005).
ESC=$'\033'
RS="${ESC}[0m"
FG_CREAM="${ESC}[38;2;${CREAM}m"; FG_SAGE="${ESC}[38;2;${SAGE}m"
FG_RUST="${ESC}[38;2;${RUST}m";   FG_RED="${ESC}[38;2;${RED}m"
FG_DIM="${ESC}[38;2;${DIM}m";     FG_SKY="${ESC}[38;2;${SKY}m"
FG_AMBER="${ESC}[38;2;${AMBER}m"; FG_TRACK="${ESC}[38;2;${TRACK}m"
SEP=$''   # powerline right-facing separator
GBR=$''   # git branch glyph
FLD=$''   # folder glyph
WTG=$''   # git-fork glyph (worktree)

# zone color for a 0-100 percentage
pct_color(){ p=${1%.*}; if [ "$p" -ge "$CTX_DANGER_PCT" ]; then printf '%s' "$RED";
             elif [ "$p" -ge "$CTX_WARN_PCT" ]; then printf '%s' "$RUST";
             else printf '%s' "$SAGE"; fi; }

fmt_tokens(){ awk -v t="$1" 'BEGIN{
  if(t>=1000000)printf "%.1fM",t/1000000;
  else if(t>=1000)printf "%dk",int(t/1000+0.5);
  else printf "%d",t }'; }

# zone color for a dollar amount (float-safe via awk): sage / rust / red by thresholds
cost_col(){ awk -v c="$1" -v w="$COST_WARN" -v d="$COST_DANGER" \
  -v sage="$SAGE" -v rust="$RUST" -v red="$RED" \
  'BEGIN{ if(c+0>=d)print red; else if(c+0>=w)print rust; else print sage }'; }

# compact "time until epoch $1" -> e.g. 3d11h, 2h13m, 47m, now
until_reset(){ local now diff d h m; now="$(date +%s)"; diff=$(( $1 - now ))
  [ "$diff" -le 0 ] && { printf 'now'; return; }
  d=$(( diff/86400 )); h=$(( (diff%86400)/3600 )); m=$(( (diff%3600)/60 ))
  if   [ "$d" -gt 0 ]; then printf '%dd%dh' "$d" "$h"
  elif [ "$h" -gt 0 ]; then printf '%dh%dm' "$h" "$m"
  else printf '%dm' "$m"; fi; }

# portable stat: BSD (-f) then GNU (-c); emits "<mtime> <size>" per file
_stat_ms(){ stat -f '%m %z' "$@" 2>/dev/null || stat -c '%Y %s' "$@" 2>/dev/null; }

# Subagent spend. Task/Agent subagents run in their OWN context window, so their
# work never lands in the ctx gauge above — but Claude Code still bills it. Each
# subagent gets its own transcript at <session>/subagents/agent-*.jsonl; we sum
# message.usage across them, priced per each line's own model (agents often run a
# cheaper model than the main thread). Emits "<count> <cost_usd>".
#
# Claude Code writes ONE API reply as several transcript lines (one per content
# block: thinking, text, tool_use), and every one repeats the reply's full usage.
# Summing lines would bill a reply two or three times, so lines are keyed by
# message.id and each reply is priced once (the last line wins).
#
# Pricing lives in the `rates()` table below — the single source; no other copy
# exists. Per MTok: bi = base input, bo = output, cr = cache-read multiple of bi
# (0.1 on most models, 0.05 on Opus 5.5 / Sonnet 5.5, 0.025 on Fable / Mythos
# 5.1+). Cache writes are bi ×1.25 (5m) and ×2 (1h) on every model.
# fm = fast-mode multiple, applied when usage.speed is "fast". Every published
# fast price is 2× (Opus 5.5, Opus 5, Fable / Mythos 5.2), so 2× is the default.
# Opus 4.6-4.8 once had fast mode too, but their fast prices are no longer
# published; they also get 2×, which may under-report them. Give a model its own
# fm in its row if a different fast price is published.
# usage.inference_geo "us" adds ×1.1. The price follows the request's US-only
# setting; with default routing the field reads "global" (checked on 17,844 real
# subagent replies, 2026-12-11), so "us" means the request asked for US-only.
# Haiku 5.5 alone is priced by prompt size: a request whose prompt (input + cache
# read + cache write) is over 100k tokens pays the higher row.
# Each row names its exact versions through ver(): a version matches only when the
# ID ends there, or goes on with a date (-2025xxxx), a Bedrock -v1, -latest, the
# -0 of an alias such as claude-opus-4-0, or a non-version suffix (@ [ : .),
# so opus-5 can't swallow a future opus-5-6. An ID no row names is priced like the
# newest model of its family and tagged "fallback"; tests/check-models.sh lists
# those, which is how a new model gets noticed.
# Sync with https://platform.claude.com/docs/en/about-claude/pricing and move
# `pricing` to the sync date: it is part of the cache key, so a rate change
# re-prices old transcripts instead of serving a stale cached total.
# Parsing is gated by a cheap file signature + on-disk cache so a busy session
# doesn't re-parse every render — steady state is one stat() per file.
agent_spend(){ # $1 subagents dir  $2 cache file
  local dir="$1" cache="$2" sig cached_sig cached_val val n; local files
  local pricing=2026-12-11   # last synced with the pricing page
  sig="$(_stat_ms "$dir"/*.jsonl 2>/dev/null | awk '{m=($1>m)?$1:m;s+=$2;n++}END{print n"-"m"-"s}')"
  case "$sig" in ''|0-*) printf '0 0'; return;; esac
  sig="$pricing-$sig"
  if [ -r "$cache" ]; then IFS='|' read -r cached_sig cached_val < "$cache"; fi
  if [ "$sig" = "$cached_sig" ] && [ -n "$cached_val" ]; then printf '%s' "$cached_val"; return; fi
  # the sig guard above guarantees at least one .jsonl, so the glob never stays literal
  files=( "$dir"/*.jsonl ); n=${#files[@]}
  val="$(
    for f in "${files[@]}"; do
      jq -rc 'select(.type=="assistant") | .message as $m | [
          ($m.id // ""), ($m.model // "unknown"),
          ($m.usage.input_tokens // 0), ($m.usage.output_tokens // 0),
          ($m.usage.cache_read_input_tokens // 0),
          ($m.usage.cache_creation.ephemeral_5m_input_tokens // 0),
          ($m.usage.cache_creation.ephemeral_1h_input_tokens // 0),
          ($m.usage.cache_creation_input_tokens // 0),
          ($m.usage.speed // ""), ($m.usage.inference_geo // "")] | @tsv' "$f" 2>/dev/null
    done | awk -F'\t' -v n="$n" '
      # rates-begin: tests/check-models.sh runs the lines down to rates-end.
      function ver(m, b){ return m ~ (b "($|-20[0-9][0-9][0-9][0-9][0-9][0-9]|-v[0-9]|-latest|-0($|[^-0-9])|[^-0-9])") }
      function rates(mo, prompt){
        cr=0.1; fm=2; hit="row"
        if(ver(mo,"haiku-5-5")){ if(prompt>100000){bi=0.5;bo=2.5} else {bi=0.1;bo=0.5} }
        else if(ver(mo,"haiku-4-5")){bi=1;bo=5}
        else if(ver(mo,"3-5-haiku")){bi=0.8;bo=4}                           # retired
        else if(ver(mo,"3-haiku")){bi=0.25;bo=1.25}                         # retired
        else if(ver(mo,"fable-5-2") || ver(mo,"mythos-5-2")){bi=8;bo=40;cr=0.025}
        else if(ver(mo,"fable-5-1") || ver(mo,"mythos-5-1")){bi=10;bo=50;cr=0.025}
        else if(ver(mo,"fable-5") || ver(mo,"mythos-5")){bi=10;bo=50}
        else if(ver(mo,"opus-5-5")){bi=4;bo=20;cr=0.05}
        else if(ver(mo,"opus-5") || ver(mo,"opus-4-8") || ver(mo,"opus-4-7") ||
                ver(mo,"opus-4-6") || ver(mo,"opus-4-5")){bi=5;bo=25}
        else if(ver(mo,"opus-4-1") || ver(mo,"opus-4") || ver(mo,"3-opus")){bi=15;bo=75}
        else if(ver(mo,"sonnet-5-5")){bi=2;bo=10;cr=0.05}
        else if(ver(mo,"sonnet-5")){bi=2;bo=10}
        else if(ver(mo,"sonnet-4-6") || ver(mo,"sonnet-4-5") || ver(mo,"sonnet-4") ||
                ver(mo,"3-7-sonnet") || ver(mo,"3-5-sonnet")){bi=3;bo=15}
        else { hit="fallback"                       # no row names this ID: newest of its family
          if(mo ~ /haiku/){ if(prompt>100000){bi=0.5;bo=2.5} else {bi=0.1;bo=0.5} }
          else if(mo ~ /fable|mythos/){bi=8;bo=40;cr=0.025}
          else if(mo ~ /opus/){bi=4;bo=20;cr=0.05}
          else {bi=2;bo=10;cr=0.05} } }                                     # Sonnet + unknown
      # rates-end
      { k=($1!="") ? $1 : "line" NR; row[k]=$0 }
      END{
        for(k in row){
          split(row[k], f, "\t")
          mo=f[2]; inp=f[3]; out=f[4]; rd=f[5]; c5=f[6]; c1=f[7]; cctot=f[8]
          if(c5==0 && c1==0) c5=cctot             # fallback: treat unknown cache as 5m
          rates(mo, inp+rd+c5+c1)
          mul=1; if(f[9]=="fast") mul*=fm; if(f[10]=="us") mul*=1.1
          tot+=mul*(inp*bi+rd*bi*cr+c5*bi*1.25+c1*bi*2+out*bo)/1e6 }
        printf "%d %.2f", n+0, tot+0 }'
  )"
  [ -z "$val" ] && val="0 0"
  mkdir -p "$(dirname "$cache")" 2>/dev/null
  printf '%s|%s\n' "$sig" "$val" > "$cache" 2>/dev/null
  printf '%s' "$val"; }

bar(){ # $1 fill(0..width) $2 width $3 fill-color
  local f=$1 w=$2 c=$3 i out=""
  local fillc="${ESC}[38;2;${c}m"   # escapes built once, not per cell
  for((i=0;i<w;i++)); do
    if (( i<f )); then out+="${fillc}█"; else out+="${FG_TRACK}░"; fi
  done
  printf '%s%s' "$out" "$RS"; }

# ramp color for an absolute token count -> "R;G;B": pure sage <= CTX_GOOD_TOK,
# then sage->rust->red across [CTX_GOOD_TOK, CTX_RED_TOK], clamped to red beyond.
grad_color(){ # $1 tokens
  awk -v t="$1" -v good="$CTX_GOOD_TOK" -v redt="$CTX_RED_TOK" \
      -v sage="$SAGE" -v rust="$RUST" -v red="$RED" 'BEGIN{
    split(sage,s,";");split(rust,u,";");split(red,r,";"); if(redt<=good)redt=good+1;
    if(t<=good){printf "%d;%d;%d",s[1],s[2],s[3];exit}
    fr=(t-good)/(redt-good); if(fr>1)fr=1; if(fr<0)fr=0;
    if(fr<=0.5){k=fr/0.5; printf "%d;%d;%d",s[1]+(u[1]-s[1])*k+.5,s[2]+(u[2]-s[2])*k+.5,s[3]+(u[3]-s[3])*k+.5}
    else       {k=(fr-0.5)/0.5; printf "%d;%d;%d",u[1]+(r[1]-u[1])*k+.5,u[2]+(r[2]-u[2])*k+.5,u[3]+(r[3]-u[3])*k+.5} }'; }

# gradient bar: each filled cell is colored by the token position IT represents,
# so a partly-full bar visibly warms as it reaches into the dumb zone. One awk call.
bar_grad(){ # $1 fill(0..width) $2 width $3 scale-tokens (context window size)
  awk -v f="$1" -v w="$2" -v mx="$3" -v good="$CTX_GOOD_TOK" -v redt="$CTX_RED_TOK" \
      -v sage="$SAGE" -v rust="$RUST" -v red="$RED" -v track="$TRACK" 'BEGIN{
    split(sage,s,";");split(rust,u,";");split(red,r,";"); esc=sprintf("%c[",27); if(redt<=good)redt=good+1;
    for(i=0;i<w;i++){
      if(i<f){
        tok=(i*mx)/w + (mx/w)/2;                       # tokens at the center of this cell
        if(tok<=good){R=s[1];G=s[2];B=s[3]}
        else{ fr=(tok-good)/(redt-good); if(fr>1)fr=1; if(fr<0)fr=0;
          if(fr<=0.5){k=fr/0.5; R=s[1]+(u[1]-s[1])*k;G=s[2]+(u[2]-s[2])*k;B=s[3]+(u[3]-s[3])*k}
          else       {k=(fr-0.5)/0.5; R=u[1]+(r[1]-u[1])*k;G=u[2]+(r[2]-u[2])*k;B=u[3]+(r[3]-u[3])*k} }
        printf "%s38;2;%d;%d;%dm█", esc, R+.5,G+.5,B+.5;
      } else printf "%s38;2;%sm░", esc, track;
    }
    printf "%s0m", esc; }'; }

# ============================================================ LINE 1 ========
model_txt="${MODEL}"
[ -n "$HAS_1M" ] && model_txt="${model_txt} ${FG_SKY}∞${FG_CREAM}"
[ -n "$EFFORT" ] && model_txt="${model_txt}·${EFFORT}"
case "$EFFORT" in
  high)  model_txt="${model_txt} ${FG_SAGE}${EFFORT_HIGH}${FG_CREAM}" ;;
  xhigh) model_txt="${model_txt} ${FG_RUST}${EFFORT_XHIGH}${FG_CREAM}" ;;
  max)   model_txt="${model_txt} ${FG_RED}${EFFORT_MAX}${FG_CREAM}" ;;
esac
[ -n "$FAST" ] && model_txt="${model_txt} ${FG_RUST}⚡${FG_CREAM}"

dir_txt="${FLD}  $(basename "${DIR:-?}")"

git_txt=""
if [ -n "$DIR" ] && git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1; then
  BRANCH="$(git -C "$DIR" branch --show-current 2>/dev/null)"
  [ -z "$BRANCH" ] && BRANCH="$(git -C "$DIR" rev-parse --short HEAD 2>/dev/null)"
  git_txt="${GBR}  ${BRANCH}"
  # worktree marker — Claude Code doesn't send a worktree field, so detect from git:
  # a linked worktree's private git-dir differs from the shared common git-dir.
  if [ -z "$WT" ]; then
    _gd="$(git -C "$DIR" rev-parse --git-dir 2>/dev/null)"
    _cd="$(git -C "$DIR" rev-parse --git-common-dir 2>/dev/null)"
    [ -n "$_gd" ] && [ "$_gd" != "$_cd" ] && WT="$(basename "$(dirname "$_cd")")"
  fi
  [ -n "$WT" ] && git_txt="${git_txt} ${FG_DIM}${WTG} ${WT}${FG_CREAM}"
  # One `git status --porcelain=v2 --branch` replaces five git spawns (rev-list
  # for ahead/behind, diff --cached, diff, ls-files). One awk pass reads the
  # counts from its output:
  #   "# branch.ab +A -B"  -> A ahead, B behind (line is absent with no upstream,
  #                           so ahead/behind stay 0 — same as @{u} failing before)
  #   "1"/"2" <XY> ...     -> X = index (staged) status, Y = worktree (modified)
  #                           status; each non-'.' char counts that file. A file
  #                           that's both staged and re-modified (e.g. "MM") counts
  #                           in both, matching the old diff --cached + diff pair.
  #   "? ..."              -> an untracked file
  # --untracked-files=all lists every untracked file individually; without it,
  # git status collapses an untracked directory to ONE "?" entry, which would
  # undercount vs the old `ls-files --others` (that listed each file).
  read -r ahead behind staged modified untracked < <(
    git -C "$DIR" status --porcelain=v2 --branch --untracked-files=all 2>/dev/null | awk '
      $1=="#" && $2=="branch.ab" { ahead=$3+0; behind=-($4+0) }
      $1=="1" || $1=="2" { if(substr($2,1,1)!=".")s++; if(substr($2,2,1)!=".")m++ }
      $1=="?" { u++ }
      END { printf "%d %d %d %d %d", ahead+0, behind+0, s+0, m+0, u+0 }')
  [ "${ahead:-0}" -gt 0 ]     && git_txt="${git_txt} ${FG_SKY}↑${ahead}${FG_CREAM}"
  [ "${behind:-0}" -gt 0 ]    && git_txt="${git_txt} ${FG_AMBER}↓${behind}${FG_CREAM}"
  [ "${staged:-0}" -gt 0 ]    && git_txt="${git_txt} ${FG_SAGE}+${staged}${FG_CREAM}"
  [ "${modified:-0}" -gt 0 ]  && git_txt="${git_txt} ${FG_RUST}✎${modified}${FG_CREAM}"
  [ "${untracked:-0}" -gt 0 ] && git_txt="${git_txt} ${FG_DIM}…${untracked}${FG_CREAM}"
  if [ "${ahead:-0}${behind:-0}${staged:-0}${modified:-0}${untracked:-0}" = "00000" ]; then
    git_txt="${git_txt} ${FG_SAGE}✓${FG_CREAM}"
  fi
fi

if [ "$ML_LAYOUT" = compact ]; then
  dir_txt="${DIR##*/}"
  dir_txt="${dir_txt:0:16}"
  [ -z "$git_txt" ] || git_txt="${GBR} ${BRANCH:0:16}"
else
  [ -z "$THINKING" ] || model_txt+=" ${FG_SKY}thinking${FG_CREAM}"
  [ -z "$AGENT" ] || model_txt+=" ·$AGENT"
fi
if [ -n "$PR" ]; then
  review_color="$FG_SKY"
  case "$REVIEW" in
    approved) review_color="$FG_SAGE" ;;
    changes_requested) review_color="$FG_RED" ;;
  esac
  git_txt+=" ${review_color}$PR"
  if [ "$ML_LAYOUT" != compact ] && [ -n "$REVIEW" ]; then git_txt+=" ${REVIEW//_/ }"; fi
fi

seg_txt=("$model_txt" "$dir_txt"); seg_bg=("$SLATE" "$STONE")
if [ -n "$git_txt" ]; then seg_txt+=("$git_txt"); seg_bg+=("$FOREST"); fi

line1=""; n=${#seg_txt[@]}
for ((i=0;i<n;i++)); do
  b="${seg_bg[i]}"
  line1+="${ESC}[48;2;${b}m${FG_CREAM} ${seg_txt[i]} "
  if ((i<n-1)); then
    line1+="${ESC}[48;2;${seg_bg[i+1]}m${ESC}[38;2;${b}m${SEP}"
  else
    line1+="${RS}${ESC}[38;2;${b}m${SEP}${RS}"
  fi
done

# ============================================================ LINE 2 ========
# context
if [ -n "$CTX_PCT" ] && [ "${CTX_SIZE:-0}" -gt 0 ]; then
  # bar scales to the FULL context window (rounded so small usage still shows a sliver);
  # color is an absolute-token gradient — green in the smart zone, warming into the dumb zone.
  fill=$(( (IN_TOK * 10 + CTX_SIZE / 2) / CTX_SIZE )); [ "$fill" -gt 10 ] && fill=10
  # floor: any nonzero usage shows at least a 1-cell sliver (never an empty bar next to a live number)
  [ "$fill" -lt 1 ] && [ "${IN_TOK:-0}" -gt 0 ] && fill=1
  col="$(grad_color "$IN_TOK")"
  ctx="${FG_DIM}ctx${RS} $(bar_grad "$fill" 10 "$CTX_SIZE") ${ESC}[38;2;${col}m$(fmt_tokens "$IN_TOK")${FG_DIM}/$(fmt_tokens "$CTX_SIZE")${RS}"
else
  ctx="${FG_DIM}ctx —${RS}"
fi

# same 1-cell floor as the context bar: a live percentage never shows an empty gauge
cap_fill(){ f=$(( (${1%.*} * 4 + 50) / 100 )); [ "$f" -le 4 ] || f=4; [ "$f" -lt 1 ] && [ "${1%.*}" -gt 0 ] && f=1; printf '%s' "$f"; }
caps=""
if [ -n "$FIVE_H" ]; then
  c="$(pct_color "$FIVE_H")"
  caps+="   ${FG_DIM}5h${RS} $(bar "$(cap_fill "$FIVE_H")" 4 "$c") ${ESC}[38;2;${c}m${FIVE_H%.*}%${RS}"
  [ -n "$FIVE_RESET" ] && caps+="${FG_DIM} ($(until_reset "$FIVE_RESET"))${RS}"
fi
if [ -n "$SEVEN_D" ]; then
  c="$(pct_color "$SEVEN_D")"
  caps+="   ${FG_DIM}wk${RS} $(bar "$(cap_fill "$SEVEN_D")" 4 "$c") ${ESC}[38;2;${c}m${SEVEN_D%.*}%${RS}"
  [ -n "$SEVEN_RESET" ] && caps+="${FG_DIM} ($(until_reset "$SEVEN_RESET"))${RS}"
fi

cost="   ${ESC}[38;2;$(cost_col "$COST")m$(printf '~$%.2f' "$COST")${RS}"
if [ "${DUR_MS:-0}" -gt 0 ]; then
  rate="$(awk -v c="$COST" -v ms="$DUR_MS" 'BEGIN{ printf "%.2f", c/(ms/3600000) }')"
  cost+="${FG_DIM} ·\$${rate}/h${RS}"
fi

# agent spend — cost of Task/Agent subagents this session. It lives here next to
# cost (not context) on purpose: agents burn dollars but almost nothing lands in
# the ctx gauge, so this segment is what explains a rising bill beside a flat ctx.
agents=""
if [ -n "$TRANSCRIPT" ] && [ "$ML_LAYOUT" != compact ]; then
  _subdir="${TRANSCRIPT%.jsonl}/subagents"
  if [ -d "$_subdir" ]; then
    _cache="${XDG_CACHE_HOME:-$HOME/.cache}/mountainlabs-statusline/${SESSION:-default}.agents"
    read -r acount acost < <(agent_spend "$_subdir" "$_cache")
    if [ "${acount:-0}" -gt 0 ]; then
      acol="${ESC}[38;2;$(cost_col "$acost")m"
      agents="   ${FG_DIM}agt${RS} ${acol}${acount}${FG_DIM}·${acol}$(printf '~$%.2f' "$acost")${RS}"
      # share of total session spend the agents account for — the "invisible" cost
      pctspend="$(awk -v a="$acost" -v c="$COST" 'BEGIN{ if(c+0>0){p=a/c*100; if(p>100)p=100; printf "%d",p+0.5} else print 0 }')"
      [ "${pctspend:-0}" -gt 0 ] && agents+="${FG_DIM} (${pctspend}%)${RS}"
    fi
  fi
fi

churn=""
if [ "${ADDED:-0}" -gt 0 ] || [ "${REMOVED:-0}" -gt 0 ]; then
  churn="   "
  [ "${ADDED:-0}" -gt 0 ]   && churn+="${FG_SAGE}+${ADDED}${RS} "
  [ "${REMOVED:-0}" -gt 0 ] && churn+="${FG_RED}−${REMOVED}${RS} "
  churn="${churn% }"
fi

secs=$(( DUR_MS / 1000 )); mins=$(( secs / 60 )); secs=$(( secs % 60 ))
timer="   ${FG_DIM}${mins}m ${secs}s${RS}"

if [ "$ML_LAYOUT" = compact ]; then
  ctx="${FG_DIM}ctx${RS} —"
  if [ -n "$CTX_PCT" ] && [ "${CTX_SIZE:-0}" -gt 0 ]; then
    ctx="${FG_DIM}ctx${RS} $(( (IN_TOK * 100 + CTX_SIZE / 2) / CTX_SIZE ))%"
  fi
  caps=""
  [ -z "$FIVE_H" ] || caps+="  5h ${FIVE_H%.*}%"
  [ -z "$SEVEN_D" ] || caps+="  wk ${SEVEN_D%.*}%"
  line2="${ctx}${caps}  $(printf '~$%.2f' "$COST")"
else
  line2="${ctx}${caps}${cost}${agents}${churn}${timer}"
fi
if [ -n "$BUDGET" ]; then
  line2+="  ${ESC}[38;2;$(pct_color "$BUDGET")mbudget ${BUDGET%.*}%${RS}"
fi
if [ -n "$CACHE" ]; then
  cache_color="$FG_SAGE"
  [ "$CACHE" != cold ] || cache_color="$FG_RUST"
  line2+="  ${cache_color}cache ${CACHE}${RS}"
  if [ "$ML_LAYOUT" != compact ] && [ -n "$HIT" ]; then line2+=" ${HIT}% hit"; fi
fi
if [ "$ML_LAYOUT" = diagnostic ]; then
  [ -z "$MISSES" ] || line2+="  misses $MISSES"
  [ -z "$CAUSE" ] || line2+=" ($CAUSE)"
  [ -z "$API_MS" ] || line2+="  API $((API_MS / 1000))s"
  [ -z "$CTX_PCT" ] || line2+="  reported ctx ${CTX_PCT%.*}%"
fi

printf '%s\n%s\n' "$line1" "$line2"
