#!/bin/bash
# Prompt-cache keep-warm. A Claude subscription session caches its conversation
# for 1 hour (settings `promptCacheTtl`, unset = 1h on a subscription), and
# every use of that cache restarts the hour. A session left idle past it pays
# the cache-write price for its whole conversation on the next message, about
# 40x the price of reading it warm (Opus: $8 vs $0.20 per 1M tokens), so a
# 700k-token session costs ~$5.50 cold against ~$0.14 for one warm ping.
#
# Each run (every 4 minutes, from the LaunchAgent cache-warm-agent.sh installs)
# reads the live sessions from `claude agents --json`, and for each one idle
# finds its last model call in its transcript. A session whose last call is
# $warm_from..$warm_until seconds old gets one ping: late enough that a
# session in use is never pinged, early enough to land before the hour ends.
# A session older than the band is already cold, and a ping would pay the very
# rebuild this job exists to avoid, so it is left alone. The band is wider
# than the timer interval, so a run that slips still catches it once; the
# ping's own reply resets the age, so a session is pinged once per hour.
#
# Only the main conversation is kept warm: subagents cache for 5 minutes
# (`subagentPromptCacheTtl`), too short for any timer.
#
# The ping goes through the documented peer path: one `claude -p` on Haiku in
# the empty $workdir (no project instructions to load), which calls
# SendMessage once per target by the name `claude agents` prints. A run with
# no target starts no claude. Each run with targets appends one line per
# target and the prompt's result to $log.
set -u

warm_from=3000
warm_until=3480
send_timeout=120
log="$HOME/Library/Logs/claude-cache-warm.log"
workdir="$HOME/.cache/claude-cache-warm"
ping_text="Keep-warm ping from the cache-warm job (dotfiles claude/cache-warm.sh): it only keeps this session's prompt cache from expiring. Take no action, call no tool and send no reply; end your turn with exactly: Session cache warmed."

note() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$log"; }

now=$(date +%s)
targets=()
while IFS=$'\t' read -r sid name; do
  transcript=$(ls "$HOME"/.claude/projects/*/"$sid".jsonl 2>/dev/null | head -n 1)
  [ -n "$transcript" ] || continue
  last=$(tail -n 400 "$transcript" | jq -r 'select(.type == "assistant" and .message.usage and .message.model != "<synthetic>") | .timestamp | sub("\\.[0-9]+Z$"; "Z") | fromdate' 2>/dev/null | tail -n 1)
  [ -n "$last" ] || continue
  age=$((now - last))
  if [ "$age" -ge "$warm_from" ] && [ "$age" -lt "$warm_until" ]; then
    targets+=("$name")
    note "ping  ${sid:0:8} idle $((age / 60))m  $name"
  fi
done < <(claude agents --json 2>/dev/null | jq -r '.[] | select(.status == "idle") | [.sessionId, .name] | @tsv')

[ "${#targets[@]}" -gt 0 ] || exit 0

list=$(printf -- '- %s\n' "${targets[@]}")
mkdir -p "$workdir" && cd "$workdir" || exit 1
result=$(perl -e 'alarm shift; exec @ARGV' "$send_timeout" \
  claude -p --model haiku --output-format json \
  "Load SendMessage with ToolSearch if it is deferred. Send each session below, addressed by exactly the name given, this exact message, one SendMessage call each, and nothing else: \"$ping_text\"
$list
Then print one line per session: its name, then sent or the tool's error verbatim." 2>&1 | jq -r '"\(.result)  [cost $\(.total_cost_usd)]"' 2>&1)
note "result: ${result//$'\n'/ | }"
