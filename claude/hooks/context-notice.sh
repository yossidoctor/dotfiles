#!/bin/bash
# Stop + PostToolUse hook: tells the user, never Claude, when a main session's
# or a subagent's context passes $FIRST tokens, and again at every further
# $STEP, once per mark per session or agent. It only informs: whether to move
# the work to a new session or a fresh agent is the user's call, so it blocks
# nothing and writes nothing into the conversation.
#
# Two channels, so it is seen both in the window and away from it: a
# systemMessage under the turn that crossed the mark, and a macOS banner
# naming the session (terminal-notifier; a click brings Ghostty forward).
#
# Every call of a session re-reads its whole context, so a turn at 500k costs
# about 2.5x one at 200k, and a context near the 1M window ends in "Prompt is
# too long" (hit at 975k–991k). Claude Code gives hooks no context figure; the
# transcript's last main-thread usage does: input + cache reads + cache
# writes, the sum the statusline's context_window.used_percentage uses.
FIRST=${CLAUDE_CONTEXT_NOTICE_TOKENS:-500000}
STEP=100000

set -u
in=$(cat)
eval "$(printf '%s' "$in" | jq -r '
  "ev=" + (.hook_event_name // "" | @sh),
  "sid=" + (.session_id // "" | @sh),
  "tp=" + (.transcript_path // "" | @sh),
  "agent=" + (.agent_id // "" | @sh)' 2>/dev/null)"
: "${ev=}" "${sid=}" "${tp=}" "${agent=}"
[ -n "$sid" ] && [ -f "$tp" ] || exit 0

# A subagent has no Stop of its own, so it is read on each of its tool calls
# (PostToolUse); its payload carries the parent's session and transcript, and
# its own transcript sits beside the parent's at
# <parent>/subagents/agent-<agent_id>.jsonl, every entry a sidechain one.
session_title=$(grep '"custom-title"' "$tp" | tail -n 1 | jq -r '.customTitle // empty' 2>/dev/null)
session_title=${session_title:-${sid:0:8}}
if [ -n "$agent" ]; then
  [ "$ev" = PostToolUse ] || exit 0
  tp="${tp%.jsonl}/subagents/agent-$agent.jsonl"
  [ -f "$tp" ] || exit 0
  key="$sid/$agent" sidechain=true
  name=$(jq -r '.description // empty' "${tp%.jsonl}.meta.json" 2>/dev/null)
  title="${name:-agent ${agent:0:8}} (in $session_title)"
  advice="consider stopping it and sending its work to a fresh agent."
else
  [ "$ev" = Stop ] || exit 0
  key="$sid" sidechain=false title=$session_title
  advice="consider moving this work to a new session."
fi

used=$(tail -n 60 "$tp" | grep '"usage"' | jq -s --argjson side "$sidechain" '
  [.[] | select(.type == "assistant" and ((.isSidechain // false) == $side) and .message.model != "<synthetic>") | .message.usage]
  | last // {} | (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)' 2>/dev/null)
[ "${used:-0}" -ge "$FIRST" ] || exit 0

mark=$(( FIRST + (used - FIRST) / STEP * STEP ))
state="$HOME/.claude/state/context-notice/$key"
mkdir -p "$state"
[ -e "$state/$mark" ] && exit 0
touch "$state/$mark"

msg="Context of $title at $(( used / 1000 ))k tokens. Every call now re-reads all of it; $advice"
terminal-notifier -title "Context $(( used / 1000 ))k" -subtitle "$title" -message "$advice" \
  -group "context-notice-$key" -activate com.mitchellh.ghostty >/dev/null 2>&1
jq -cn --arg m "$msg" '{systemMessage: $m}'
