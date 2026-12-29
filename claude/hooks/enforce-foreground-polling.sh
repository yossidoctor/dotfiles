#!/bin/bash
# PreToolUse Bash hook: long-running work goes off-thread.
#
# Three verdicts:
#   - REWRITTEN to run_in_background=true, so the call runs rather than being
#     refused and retried:
#       follow streams and watch commands (`tail -f`, `watch`, `kubectl logs -f`,
#       `kubectl get -w`, `docker logs -f`, `journalctl -f`, `gh run watch`,
#       `gh pr checks --watch`), whose output is the point;
#       waits — a `sleep >=10` anywhere, or a `while`/`until` loop with a sleep
#       in its body. A foreground wait holds the session for its whole length.
#       Off-thread, the completion notification wakes the caller with the
#       command's output and exit code, so the wait and the check it guards run
#       as one backgrounded command and the caller ends its turn. A subagent's
#       wait is the exception: it stays in the foreground, inside the same
#       deadline (see background_wait below). That wake is
#       the one the main thread and a subagent both have, so each wait gets a
#       deadline (below) that guarantees the wake
#       (~/dotfiles/docs/claude/subagent-harness.md); `Monitor` arrives only as
#       a deferred tool behind a ToolSearch load, and `ScheduleWakeup` runs only
#       under `/loop`.
#   - DENIED: a job detached with a lone `&` the same command does not reap —
#     `( … &)`, `nohup … &`, `cmd & next`. The shell owns that job, not the
#     harness, so its end wakes no one and the caller waits on a report that
#     never comes. A command that reaps its own jobs is self-contained and
#     passes: one holding a `wait`, or one that captures a `$!` per `&` job and
#     `kill`s (`cmd & p=$!; …; kill $p`).
#   - PASSED: a sleep under ten seconds, a `for` loop's included — a pause
#     inside one operation (reaping a killed process, settling a connect,
#     pacing requests to a rate-limited site).
#
# Skips when run_in_background=true (off-thread already).
#
# Claude Code runs a standalone foreground sleep and moves it to the
# background only at the call's timeout or a new message, so this hook is what
# takes a bare `sleep 30` off-thread at once. An agent polling a condition no
# process of its own signals (a reply landing on a thread) sends the bare sleep
# and ends its turn; the sleep's exit wakes it to check again.

set -u

. "$(dirname "${BASH_SOURCE[0]}")/hook-lib.sh"

# Literals with the trailing space where a bare word is a common substring: `gh`
# is in "light" and "through", and the payload carries the cwd, the description
# and the session id alongside the command. `tail` is in a tenth of all commands
# and only its follow form is acted on, so it opens the gate only with the flag
# the stream check below reads, in tail's own segment: `-f`, `-F`, a short
# cluster holding one (`-fn`), or `--follow`. A detached job is a lone `&`; `&&`
# is every chained command and `;&` a case fall-through, so neither is a reason
# to parse.
hook_read_raw
case "$HOOK_INPUT" in
  *sleep*|*watch*|*'kubectl logs'*|*'kubectl get'*|*journalctl*|*'gh run'*|*'gh pr'*|*'docker logs'*|*'compose logs'*) ;;
  *) re='(^|[^&>|<;])&([^&>]|$)|tail[^|;&]*[[:space:]](-[a-zA-Z]*[fF]|--follow)'; [[ $HOOK_INPUT =~ $re ]] || exit 0 ;;
esac
# Only a Bash call is judged. Monitor reaches this hook under the Bash matcher
# too, but keeps its own expiry whatever the rewrite says, so a deadline
# promised for it would be false.
[ "$(printf '%s' "$HOOK_INPUT" | jq -r '.tool_name // empty')" = "Bash" ] || exit 0
hook_parse_input
cmd="$HOOK_CMD"
[ -z "$cmd" ] && exit 0
[ "$HOOK_RUN_IN_BACKGROUND" = "true" ] && exit 0

cmd_unq=$(hook_command_shape)

background() {  # $1=reason  $2=additionalContext -> allow with run_in_background=true, exit 0
  printf '%s' "$HOOK_INPUT" | jq -c --arg r "$1" --arg c "$2" '{hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "allow",
    permissionDecisionReason: $r,
    updatedInput: ((.tool_input // {}) + {run_in_background: true}),
    additionalContext: $c}}'
  exit 0
}

# A lone `&` — not `&&`, `>&`, `&>`, `|&`, `;&` — starts a job the shell owns. It is
# reaped in the same command by a `wait`, or by a `kill` when there are at least
# as many `$!` captures as jobs; `$!` is counted on the quote-intact form, since
# `p="$!"` keeps it inside quotes.
jobs_n=$(printf '%s' "$cmd_unq" | grep -oE '(^|[^&>|<;])&([^&>]|$)' | wc -l)
if [ "$jobs_n" -gt 0 ] && ! printf '%s' "$cmd_unq" | grep -qE '\bwait\b' \
  && ! { printf '%s' "$cmd_unq" | grep -qE '(^|[^[:alnum:]_-])kill\b' \
    && [ "$(hook_command_joined | grep -oF '$!' | wc -l)" -ge "$jobs_n" ]; }; then
  deny "Nothing in this command ran — re-run the whole command, every part before and after the job (a heredoc that writes a file included), not only the \`&\` part. A job detached with \`&\` (or \`( … &)\`, \`nohup … &\`) belongs to the shell, not the harness, so its end wakes no one and its report never comes. Re-run it with \`run_in_background: true\` on the Bash call and no \`&\`, then end your turn; the completion notification wakes you with its output."
fi

# A backgrounded command has no Bash timeout, and the caller ends its turn on it,
# so a wait whose check never passes (a log grep defeated by ANSI colour codes, a
# branch that is never pushed) parks the caller with nothing left to wake it.
# Every wait this hook backgrounds therefore carries a deadline: the caller's own
# `timeout` when it set one, else WAIT_DEADLINE_DEFAULT seconds. At the deadline a
# watchdog prints why and kills the command's shell, whose exit wakes the caller.
# The watchdog is a `/bin/sh` whose argv holds its fixed script, the deadline and
# that shell's pid, never the command, so a `pgrep -f` in the command matches
# nothing of the wrapper (BSD pgrep already skips its own ancestors, the shell
# among them). It starts inside a `$( )` that hands back its pid, so it is no
# child of the command's shell and a bare `wait` there reaps only the
# command's own jobs.
WAIT_DEADLINE_DEFAULT=3600
wait_deadline=$(printf '%s' "$HOOK_INPUT" | jq -r '(.tool_input.timeout // empty) / 1000 | ceil' 2>/dev/null)
[ -n "$wait_deadline" ] || wait_deadline=$WAIT_DEADLINE_DEFAULT
WAIT_CONTEXT="Moved to the background by enforce-foreground-polling.sh: a foreground wait holds the session for its whole length. End your turn now; the completion notification wakes you with this command's output and exit code. A wait carries its own check (\`until <check>; do sleep 10; done; <report>\`), so the wake brings the answer. It now ends at a ${wait_deadline}s deadline (your \`timeout\`, else ${WAIT_DEADLINE_DEFAULT}s), killed with exit 143 and a \`deadline:\` line, if its check never passes: re-check then, and fix a check that cannot pass — probe a server's port or URL, never grep its log, whose colour codes split the words."

# A subagent's wait stays in its own turn, inside the same deadline. Ending
# its turn on a backgrounded wait sends its dispatcher a notice, and each
# notice is a dispatcher turn that re-reads the dispatcher's whole context
# (~/dotfiles/docs/claude/subagent-harness.md): a 360 Implementation session
# spent 58% of its cost on such turns, at 300k–600k tokens each, against one
# foreground poll's re-read of the agent's own smaller context. The harness
# still moves a foreground command to the background once it has run 180s
# (seen on every such wait, whatever its `timeout`), and the wait then runs
# on with no Bash timeout, so it keeps the deadline wrapper.
HOOK_AGENT_ID=$(printf '%s' "$HOOK_INPUT" | jq -r '.agent_id // empty' 2>/dev/null)
background_wait() {  # $1=reason -> the command inside a deadline; a subagent's stays in the foreground; exit 0
  wrapped=$(printf '__wd=$(/bin/sh -c '"'"'trap "kill \\$! 2>/dev/null; exit 0" TERM; sleep "$1" & wait $!; echo "deadline: this wait ran $1s and its check never passed" >&2; kill -TERM "$2"'"'"' wait-deadline %s $$ >/dev/null & echo $!)\n{ %s\n}; __rc=$?; kill $__wd 2>/dev/null; exit $__rc' \
    "$wait_deadline" "$cmd")
  if [ -n "$HOOK_AGENT_ID" ]; then
    printf '%s' "$HOOK_INPUT" | jq -c --arg w "$wrapped" --argjson d "$wait_deadline" '{hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "allow",
      permissionDecisionReason: "Subagent wait kept in the foreground, inside a deadline.",
      updatedInput: ((.tool_input // {}) + {command: $w, timeout: 600000}),
      additionalContext: ("Kept in the foreground by enforce-foreground-polling.sh, so your dispatcher is not woken for this wait, and wrapped in a \($d)s deadline (your `timeout`, else 3600s). The harness moves a foreground command to the background after 180s; if it does, end your turn and the completion notification wakes you. A check that never passes ends at the deadline with exit 143 and a `deadline:` line.")}}'
    exit 0
  fi
  printf '%s' "$HOOK_INPUT" | jq -c --arg r "$1" --arg c "$WAIT_CONTEXT" --arg w "$wrapped" '{hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "allow",
    permissionDecisionReason: $r,
    updatedInput: ((.tool_input // {}) + {run_in_background: true, command: $w}),
    additionalContext: $c}}'
  exit 0
}

# Fixed sleeps: N >= 10 (two-digit 10-99 or 3+ digits, optional `s` suffix), or
# any N with an m/h/d suffix. Below ten seconds a wait is part of one operation —
# letting a killed process reap, a device handshake settle — where the check
# belongs in the same command and there is nothing to come back to.
if printf '%s' "$cmd_unq" | grep -qE '\bsleep[[:space:]]+([1-9][0-9]|[1-9][0-9]{2,})([.][0-9]+)?s?\b|\bsleep[[:space:]]+[0-9]+([.][0-9]+)?[mhd]\b'; then
  background_wait "Backgrounded — a wait off-thread wakes the caller on exit."
fi

# Poll loops: a `while`/`until` with `sleep` between its keyword and the loop's
# closing `done`. A `for` loop over a list with short sleeps paces work rather
# than polls, so it passes. The body under test runs from the FIRST loop keyword
# to the LAST `done` (`${x%done*}`), so it spans the whole outermost loop: a
# nested inner loop closing first stays inside, a sleep before the loop opens or
# after it fully closes drops out (`sleep 5; while x; do y; done` -> no sleep in
# the body).
case "$cmd_unq" in
  *done*)
    loop_head=${cmd_unq%done*}
    loop_body=$(printf '%s' "$loop_head" | grep -oE '(^|[;&|(][[:space:]]*|[[:space:]])(while|until)[[:space:]].*' | head -1)
    if [ -n "$loop_body" ] && printf '%s' "$loop_body" | grep -qE '\bsleep\b'; then
      background_wait "Backgrounded — a poll loop off-thread wakes the caller when it exits."
    fi
    ;;
esac

# Follow streams and watch commands. Each produces output worth having, so the
# call is rewritten to run off-thread instead of refused.
#
# The patterns:
#   - `tail -f`/`--follow`: the flag may sit anywhere in tail's own pipeline
#     segment ([^|;&] keeps the scan from crossing into a piped command).
#   - `watch`: only in command position — start of input or after a separator.
#   - `kubectl logs -f`, `journalctl -f`, `docker logs -f`, `docker compose logs
#     -f`: same segment-scoped flag match.
#   - `kubectl get -w` / `--watch`: kubectl's own watch, which never returns.
#   - `gh run watch`, `gh pr checks --watch`: gh's own blocking waits, in either
#     argument order.
if printf '%s' "$cmd_unq" | grep -qE '\btail\b[^|;&]*([[:space:]]-[a-zA-Z]*[fF][a-zA-Z]*\b|[[:space:]]--follow(=[^[:space:]]*)?\b)|(^|[;&|(])[[:space:]]*watch[[:space:]]|\bkubectl[[:space:]]+logs\b[^|;&]*([[:space:]]-[a-zA-Z]*f\b|--follow\b)|\bkubectl[[:space:]]+get\b[^|;&]*([[:space:]]-w\b|[[:space:]]--watch(-only)?\b)|\bdocker(-compose|[[:space:]]+compose)?[[:space:]]+logs\b[^|;&]*([[:space:]]-[a-zA-Z]*f\b|--follow\b)|\bjournalctl\b[^|;&]*([[:space:]]-[a-zA-Z]*f\b|--follow\b)|\bgh[[:space:]]+run[[:space:]]+watch\b|\bgh[[:space:]]+pr[[:space:]]+checks\b[^|;&]*[[:space:]]--watch\b'; then
  background "Backgrounded — a stream off-thread needs no confirmation." \
    "Follow stream / watch command moved off-thread by enforce-foreground-polling.sh: run_in_background=true. It streams, so the main thread never blocks on it; output arrives via the completion notification. Drop the follow flag for a one-shot read instead."
fi

exit 0
