#!/bin/bash
# Stop hook: tells the user, never Claude, when a main session's context
# passes $FIRST tokens, and again at every further $STEP, once per mark per
# session. It only informs: whether to move the work to a new session is the
# user's call, so it blocks nothing and writes nothing into the conversation.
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
  "sid=" + (.session_id // "" | @sh),
  "tp=" + (.transcript_path // "" | @sh),
  "agent=" + (.agent_id // "" | @sh)' 2>/dev/null)"
: "${sid=}" "${tp=}" "${agent=}"
[ -z "$agent" ] && [ -n "$sid" ] && [ -f "$tp" ] || exit 0

used=$(tail -n 60 "$tp" | grep '"usage"' | jq -s '
  [.[] | select(.type == "assistant" and (.isSidechain | not) and .message.model != "<synthetic>") | .message.usage]
  | last // {} | (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)' 2>/dev/null)
[ "${used:-0}" -ge "$FIRST" ] || exit 0

mark=$(( FIRST + (used - FIRST) / STEP * STEP ))
state="$HOME/.claude/state/context-notice/$sid"
mkdir -p "$state"
[ -e "$state/$mark" ] && exit 0
touch "$state/$mark"

title=$(grep '"custom-title"' "$tp" | tail -n 1 | jq -r '.customTitle // empty' 2>/dev/null)
title=${title:-${sid:0:8}}
msg="Context at $(( used / 1000 ))k tokens. Every turn now re-reads all of it; consider moving this work to a new session."
terminal-notifier -title "Context $(( used / 1000 ))k" -subtitle "$title" -message "Consider moving to a new session." \
  -group "context-notice-$sid" -activate com.mitchellh.ghostty >/dev/null 2>&1
jq -cn --arg m "$msg" '{systemMessage: $m}'
