#!/bin/bash
# Notification hook: one macOS banner per Claude Code notification, through
# terminal-notifier, so it stays in Notification Center (Ghostty withdraws its
# own as soon as the tab is focused) and a click brings Ghostty forward.
#
# The banner's title is the session the notification is about:
#   - a session's own notification (idle_prompt, permission_prompt, …) is about
#     the session that raised it: the payload's transcript_path;
#   - the agents view raises agent_completed / agent_needs_input for the
#     background sessions it lists, from its own process, so the payload's
#     transcript is the host's; the session is the `claude agents` name the
#     message starts with ("<name> finished", "<name> needs your input: …").
# A session's title is its custom title, else its AI title, else its folder.
# The message is "Needs your input" for every notification that waits on the
# user, "Finished" for a turn that ended without waiting on anyone, and Claude
# Code's own text otherwise ("finished", "failed").
#
# No banner when that session's last prompt is the keep-warm ping
# (claude/cache-warm.sh): the turn it causes is no work of the user's.
set -u
in=$(cat)
eval "$(printf '%s' "$in" | jq -r '
  "type=" + (.notification_type // "" | @sh),
  "msg=" + (.message // "Claude needs you" | @sh),
  "tp=" + (.transcript_path // "" | @sh),
  "cwd=" + (.cwd // "" | @sh)' 2>/dev/null)"
: "${type=}" "${msg=Claude needs you}" "${tp=}" "${cwd=}"

title=""
case "$type" in
  agent_*)
    # Longest listed name the message starts with, and that session's id.
    match=$(claude agents --json 2>/dev/null | jq -r --arg m "$msg" '
      [.[] | (.name // "") as $n | select($n != "" and ($m | startswith($n + " ")))]
      | max_by(.name | length) // empty | [.name, .sessionId] | @tsv')
    if [ -n "$match" ]; then
      IFS=$'\t' read -r title sid <<<"$match"
      msg=${msg#"$title "}
      tp=$(ls "$HOME"/.claude/projects/*/"$sid".jsonl 2>/dev/null | head -n 1)
    else
      # A session that has left the list: its message ends in a fixed suffix,
      # and its title is in a transcript written today.
      title=$(printf '%s' "$msg" | sed -E 's/ (finished|failed|needs your input(: .*)?)$//')
      msg=${msg#"$title "}
      tp=$(find "$HOME/.claude/projects" -maxdepth 2 -name '*.jsonl' -mtime -1 -print0 2>/dev/null \
        | xargs -0 grep -lF -e "\"customTitle\":$(jq -n --arg t "$title" '$t')" -e "\"aiTitle\":$(jq -n --arg t "$title" '$t')" 2>/dev/null \
        | xargs ls -t 2>/dev/null | head -n 1)
    fi
    ;;
esac

if [ -f "$tp" ]; then
  tail -n 50 "$tp" | jq -rs '[.[] | select(.type == "user" and (.message.content | type) == "string")]
    | last | .message.content // ""' 2>/dev/null \
    | grep -qF '(dotfiles claude/cache-warm.sh)' && exit 0
  [ -n "$title" ] || title=$(grep '"custom-title"' "$tp" | tail -n 1 | jq -r '.customTitle // empty' 2>/dev/null)
  [ -n "$title" ] || title=$(grep '"ai-title"' "$tp" | tail -n 1 | jq -r '.aiTitle // empty' 2>/dev/null)
fi
[ -n "$title" ] || title=${cwd##*/}
[ -n "$title" ] || title="Claude Code"
# Every notification that waits on the user reads the same; the title says who.
# idle_prompt fires a minute after any turn ends, so the turn's last sentence
# decides, read as the agents panel reads it (~/.claude/CLAUDE.md, last rule of
# Workspace mechanics): a question waits on the user, "I'll check back when …"
# waits on someone else and raises nothing, anything else is finished.
case "$type" in
  agent_needs_input | permission_prompt | elicitation_dialog) msg="Needs your input" ;;
  idle_prompt)
    last=$([ -f "$tp" ] && tail -n 50 "$tp" | jq -rs '[.[] | select(.type == "assistant")
      | .message.content[]? | select(.type == "text") | .text] | last // ""' 2>/dev/null \
      | sed -e 's/[[:space:]]*$//' | awk 'NF { l = $0 } END { print l }')
    case "$last" in
      *"I'll check back when"*) exit 0 ;;
      *\?) msg="Needs your input" ;;
      *) msg="Finished" ;;
    esac ;;
esac

terminal-notifier -title "$title" -message "$msg" -sound default -activate com.mitchellh.ghostty >/dev/null 2>&1
exit 0
