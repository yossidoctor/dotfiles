#!/bin/bash
# Stop + PostToolUse hook: says when a main session's or a subagent's context
# passes $FIRST tokens, and again at every further $STEP, once per mark.
#
#   the user    a systemMessage and a macOS banner for every session and agent
#               (terminal-notifier; a click brings Ghostty forward)
#   the owner   an agent's dispatcher, main session or agent, gets the same
#               fact as additionalContext on its next tool call, so the one
#               that can stop the agent and dispatch a fresh one knows
#
# It only informs: it blocks nothing, and what to do is the reader's call.
#
# Every call re-reads the whole context, so a turn at 500k costs about 2.5x
# one at 200k, and a context near the 1M window ends in "Prompt is too long"
# (hit at 975k–991k). Claude Code gives hooks no context figure; a
# transcript's last usage does: input + cache reads + cache writes, the sum
# the statusline's context_window.used_percentage uses.
#
# Layout read here: a subagent's payload carries the parent session's id and
# transcript plus its own agent_id; every agent's transcript, nested ones
# included, sits at <session>/subagents/agent-<id>.jsonl with all-sidechain
# entries, and its .meta.json's toolUseId is the Agent call in its owner's
# transcript that dispatched it.
FIRST=${CLAUDE_CONTEXT_NOTICE_TOKENS:-500000}
STEP=100000
OWNER_WINDOW_MIN=15  # an agent whose transcript moved this recently is live

set -u
in=$(cat)
eval "$(printf '%s' "$in" | jq -r '
  "ev=" + (.hook_event_name // "" | @sh),
  "sid=" + (.session_id // "" | @sh),
  "tp=" + (.transcript_path // "" | @sh),
  "agent=" + (.agent_id // "" | @sh)' 2>/dev/null)"
: "${ev=}" "${sid=}" "${tp=}" "${agent=}"
[ -n "$sid" ] && [ -f "$tp" ] || exit 0
subdir="${tp%.jsonl}/subagents"
statedir="$HOME/.claude/state/context-notice/$sid"

used_of() {  # $1=transcript $2=sidechain(true|false) -> context tokens
  # grep, not jq: this runs on every tool call, once per live agent. The first
  # match of each key is the usage object's own; its `iterations` repeat them.
  tail -n 60 "$1" | grep '"type":"assistant"' | grep "\"isSidechain\":$2" | grep '"usage"' \
    | grep -v '"model":"<synthetic>"' | tail -n 1 \
    | grep -oE '"(input_tokens|cache_read_input_tokens|cache_creation_input_tokens)":[0-9]+' \
    | awk -F: '!seen[$1]++ { s += $2 } END { print s + 0 }'
}
mark_of() { echo $(( FIRST + ($1 - FIRST) / STEP * STEP )); }
first_time() {  # $1=state file -> 0 the first time it is asked
  [ -e "$1" ] && return 1
  mkdir -p "${1%/*}" && touch "$1"
}
name_of() { jq -r '.description // empty' "${1%.jsonl}.meta.json" 2>/dev/null; }

tells_user=""
if [ -n "$agent" ]; then
  self="$subdir/agent-$agent.jsonl" side=true key="$agent"
  [ -f "$self" ] || exit 0
  advice="consider stopping it and sending its work to a fresh agent."
  [ "$ev" = PostToolUse ] && tells_user=1
else
  self="$tp" side=false key=main
  advice="consider moving this work to a new session."
  [ "$ev" = Stop ] && tells_user=1
fi

# The user: this session's or this agent's own context.
sys=""
if [ -n "$tells_user" ]; then
  used=$(used_of "$self" "$side")
  if [ "${used:-0}" -ge "$FIRST" ] && first_time "$statedir/$key/$(mark_of "$used")"; then
    session=$(grep '"custom-title"' "$tp" | tail -n 1 | jq -r '.customTitle // empty' 2>/dev/null)
    session=${session:-${sid:0:8}}
    # The banner's title row names the session, the one thing the user acts
    # on; the subtitle names what in it grew: the session itself or an agent.
    who="this session"
    [ -n "$agent" ] && { name=$(name_of "$self"); who="agent ${name:-${agent:0:8}}"; }
    sys="Context of $who in $session at $(( used / 1000 ))k tokens. Every call now re-reads all of it; $advice"
    terminal-notifier -title "$session" -subtitle "$(( used / 1000 ))k tokens · $who" -message "$advice" \
      -group "context-notice-$sid-$key" -activate com.mitchellh.ghostty >/dev/null 2>&1
  fi
fi

# The owner: every live agent this caller dispatched.
ctx=""
if [ "$ev" = PostToolUse ] && [ -d "$subdir" ]; then
  # Live agents whose transcript is past 1MB: an agent's transcript holds its
  # tool results, so one below that is far from 500k tokens (none under 3MB
  # had reached it). Their dispatching Agent calls are matched in one pass
  # over the caller's transcript.
  live=$(find "$subdir" -name 'agent-*.jsonl' -mmin "-$OWNER_WINDOW_MIN" -size +1000k 2>/dev/null)
  [ -n "$live" ] || live_ids=""
  [ -n "$live" ] && live_ids=$(printf '%s\n' "$live" | sed 's/\.jsonl$/.meta.json/' | tr '\n' '\0' \
    | xargs -0 jq -r 'select(.toolUseId) | [.toolUseId, (input_filename | sub("\\.meta\\.json$"; ".jsonl"))] | @tsv' 2>/dev/null)
  owned=$([ -n "${live_ids:-}" ] && printf '%s\n' "$live_ids" | cut -f1 | sed 's/.*/"id":"&"/' | grep -oF -f - "$self" | cut -d'"' -f4 | sort -u)
  while IFS= read -r tid; do
    [ -n "$tid" ] || continue
    child=$(printf '%s\n' "$live_ids" | grep -F "$tid" | cut -f2)
    cused=$(used_of "$child" true)
    [ "${cused:-0}" -ge "$FIRST" ] || continue
    cid=${child##*/agent-}; cid=${cid%.jsonl}
    first_time "$statedir/$cid/owner-$(mark_of "$cused")" || continue
    cname=$(name_of "$child")
    ctx+="Your agent \"${cname:-$cid}\" is at $(( cused / 1000 ))k tokens of context, and every call it makes re-reads all of it (the window ends near 975k). Whether to stop it and dispatch a fresh agent with its state in hand is your call. "
  done <<<"$owned"
fi

[ -n "$sys$ctx" ] || exit 0
jq -cn --arg s "$sys" --arg c "$ctx" --arg e "$ev" '
  (if $s != "" then {systemMessage: $s} else {} end)
  + (if $c != "" then {hookSpecificOutput: {hookEventName: $e, additionalContext: $c}} else {} end)'
