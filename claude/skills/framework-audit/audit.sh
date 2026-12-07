#!/bin/bash
# shellcheck disable=SC2016  # every awk and jq program is single-quoted so the shell leaves its fields alone
# framework-audit companion: every measurement of the audit longer than one command line, and
# every one that needs awk field references.
#
# Why a script: when a skill is invoked with arguments (`/framework-audit 360 ...`), the
# harness substitutes the arguments for `$0`, `$1`, `$2` ... in the skill's body before the
# model reads it, so an awk program written in SKILL.md (`$2==s{n=$1}`) arrives as
# `360==s{n=the}`. A file the skill names is read as written, so every awk program lives here.
#
# Usage (PROJECT is the project root, e.g. ~/Dono):
#   audit.sh since [360]                  check 1: the last day before today the scope was run
#   audit.sh hook-time PROJECT PROBE [SETTINGS...]
#                                         check 2: ms per call of each registered sync Bash hook,
#                                         fed the command held in the file PROBE
#   audit.sh skill-calls PROJECT [NAME...] check 3: per skill, model calls and typed sessions;
#                                         each extra NAME is counted too
#   audit.sh collisions PROJECT WORD...   check 4: how many skill descriptions claim each word
#   audit.sh setting KEY                  check 5: what the docs say of KEY
#   audit.sh rule-paths PROJECT           check 7: every rule file's paths: entries
#   audit.sh rule-loads PROJECT           check 7: per rule file, its loads and the reads it missed
#   audit.sh mcp-tools PROJECT [SINCE]    check 8: per project folder and MCP server, the tools a
#                                         session loads and the calls since SINCE
#   audit.sh worktrees PROJECT            check 9: worktrees under PROJECT's repos, by kind, and
#                                         each sandbox's worktrees and scratch dir, sized
#   audit.sh changelog OLDEST             check 11: the CHANGELOG from the top down to OLDEST
#
# since prints the last UTC day before today on which ~/.claude/history.jsonl holds the scope's
# invocation form (SKILL.md, top section) typed exactly, and nothing when it holds none.
# hook-time runs every synchronous PreToolUse hook registered for Bash in ~/.claude/settings.json,
# PROJECT/.claude/settings.json, PROJECT/.claude/settings.local.json and each SETTINGS file (a
# --settings file the launch line names), and never a script merely present in a hooks folder,
# since some do work when run (a SessionStart script regenerates an index). Each gets a PreToolUse
# payload whose command is PROBE's text, held in a file because the live hooks read the whole text
# of the Bash call running this, heredoc bodies included, and deny a probe that names what they
# guard. Each runs from PROJECT through /bin/sh -c with CLAUDE_PROJECT_DIR set, a command hook
# being a shell command, and the first row, /usr/bin/true, is the cost of that start alone. A
# timing is the min of 5 runs of 10 calls, printed under the load average, because the audit's own
# parallel agents load the machine and one run of 10 varied more than tenfold under that load.
# skill-calls counts model calls once per tool-call id (a resumed session repeats its calls in
# a new file) and typed commands once per session, leaving out subagents/ (an agent
# definition's skills: field preloads copies there). Both patterns anchor on unescaped JSON
# quotes, which only a real call has; a transcript quoting a skill name holds it escaped.
# skill-calls and collisions take the skills that load: a user or project skill by its folder
# name, a plugin's as <plugin>:<folder>, from the folders its manifest names, or its skills/
# folder when the manifest names none; a plugin with neither has none.
# setting reads three pages under https://code.claude.com/docs/en/: from settings-reference.md
# the whole section under KEY's heading, or under its top-level key's for a nested KEY
# (statusLine.refreshInterval), since the Default line sits up to 16 lines below the heading;
# from env-vars.md and model-config.md (which holds the per-model effort default) every line
# naming KEY's last segment in backticks, with its line number. It exits 1 when no page
# documents KEY and 2 when a page fails to download, so neither reads as an empty answer.
# rule-loads takes every .md under ~/.claude/rules and PROJECT/.claude/rules, subfolders included
# as the harness reads them, and counts a rule's loads from transcript lines whose attachment.type
# is nested_memory and attachment.content.isRule true, matched on attachment.path, the rule's
# resolved file, once per uuid (a resumed session copies its lines into a new file). A
# transcript reads a rule's file when a Read, Edit or Write file_path matches one of its paths:
# globs, relative to the rule's base: PROJECT for a project rule, counted only in sessions
# started in PROJECT, and the session's primary working directory for a user rule (memory.md
# § Path-specific rules), taken as the first cwd of the session's main transcript, since a
# subagent's own cwd is wherever its parent's shell had moved. A Bash `cat` also loads a rule
# and is not counted as a read. `missed` is the transcripts that read such a file and never
# loaded the rule. A project rule whose resolved file lies outside PROJECT and that carries
# paths: is flagged: the harness treats it as an external import and never loads it (memory.md
# § Share rules across projects with symlinks). A rule with no paths: loads at launch.
# mcp-tools takes, per folder under ~/.claude/projects (the home dir's and PROJECT's), the newest
# transcript of an interactive session (entrypoint cli; a `claude -p` session loads another set)
# and replays its deferred_tools_delta attachments in order, removedNames then addedNames, to the
# tool list it ended with; `claude mcp list` leaves out servers that load anyway and calls a
# server Connected while sessions load only its sign-in tools. A call is a tool_use block named
# mcp__<server>__<tool> in any transcript of the folder, subagents included, counted once per
# tool-call id and kept from SINCE on by its own timestamp.
# rule-loads and mcp-tools scan with rg (brew/Brewfile), about thirty times faster than BSD grep
# over the transcripts.
# worktrees ties a sandbox's worktrees (<repo>/.worktrees/<name>) to its scratch dir
# (PROJECT/.claude/sandboxes/<name>) by the name the sandbox skill gives both, and sizes each.
set -u

projects=~/.claude/projects
cmd=${1:-}
[ $# -gt 0 ] && shift

# NAME<TAB>SKILL.md per skill that loads; the header says which and how each is named.
skill_files() {
  local proj=$1 n p f
  for f in ~/.claude/skills/*/SKILL.md "$proj"/.claude/skills/*/SKILL.md; do
    if [ -f "$f" ]; then printf '%s\t%s\n' "$(basename "$(dirname "$f")")" "$f"; fi
  done
  jq -r '.plugins | to_entries[] | "\(.key | sub("@.*"; ""))\t\(.value[0].installPath)"' ~/.claude/plugins/installed_plugins.json | while IFS=$'\t' read -r n p; do
    { jq -r --arg p "$p" '.skills // empty | .[] | "\($p)/\(.)/SKILL.md"' "$p/.claude-plugin/plugin.json" | grep . || printf '%s\n' "$p"/skills/*/SKILL.md; } | while read -r f; do
      if [ -f "$f" ]; then printf '%s:%s\t%s\n' "$n" "$(basename "$(dirname "$f")")" "$f"; fi
    done
  done
}

case "$cmd" in
  since)
    if [ "${1:-}" = 360 ]; then form='^/framework-audit 360(\s|$)'; else form='^/framework-audit\s*$'; fi
    jq -r --arg form "$form" 'select((.display|type)=="string") | select(.display|test($form)) | .timestamp/1000 | strftime("%Y-%m-%d")' ~/.claude/history.jsonl | sort -u | grep -vx "$(date -u +%F)" | tail -1
    ;;
  hook-time)
    proj=$1 probe=$2; shift 2
    d=$(mktemp -d)
    # shellcheck disable=SC2012  # transcript names are UUIDs, and ls -t is the mtime sort
    jq -cn --rawfile c "$probe" --arg cwd "$proj" --arg t "$(ls -t "$projects"/*/*.jsonl | head -1)" '{session_id:"x",cwd:$cwd,transcript_path:$t,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:($c | rtrimstr("\n"))}}' > "$d/payload"
    for s in ~/.claude/settings.json "$proj"/.claude/settings.json "$proj"/.claude/settings.local.json "$@"; do
      if [ -f "$s" ]; then jq -r '.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[] | select(.async != true) | "\(.if // "every call")\t\(.command)"' "$s"; fi
    done > "$d/hooks"
    printf 'load averages %s on %s cores; ms per call, min of 5 runs of 10; probe: %s\n' "$(uptime | sed 's/.*load averages*: //')" "$(sysctl -n hw.ncpu)" "$(head -1 "$probe")"
    cd "$proj" || exit 1
    TIMEFORMAT=%3R
    { printf 'start alone\t/usr/bin/true\n'; cat "$d/hooks"; } | while IFS=$'\t' read -r cond hook; do
      best=$(for _ in 1 2 3 4 5; do { time for _ in 1 2 3 4 5 6 7 8 9 10; do CLAUDE_PROJECT_DIR=$proj /bin/sh -c "$hook" < "$d/payload" > /dev/null 2>&1; done; } 2>&1; done | sort -n | head -1)
      printf '%7.1f  %-22s %s\n' "$(awk -v s="$best" 'BEGIN{print s * 100}')" "$cond" "$hook"
    done
    rm -rf "$d"
    ;;
  skill-calls)
    proj=$1; shift
    d=$(mktemp -d)
    grep -rhoE '"id":"toolu_[A-Za-z0-9]+","name":"Skill","input":\{"skill":"[^"]+"' "$projects" | sort -u | sed -E 's/.*"skill":"//; s/"$//' | sort | uniq -c > "$d/calls"
    grep -roE --exclude-dir=subagents '"(text|content)":"<command-message>[^<]+</command-message>' "$projects" | sed -E 's/^([^:]+):.*<command-message>([^<]+)<.*/\2 \1/' | sort -u | cut -d' ' -f1 | sort | uniq -c > "$d/typed"
    for s in $({ skill_files "$proj" | cut -f1; printf '%s\n' "$@"; } | sort -u); do
      printf '%-48s %s %s\n' "$s" "$(awk -v s="$s" '$2==s{n=$1} END{print n+0}' "$d/calls")" "$(awk -v s="$s" '$2==s{n=$1} END{print n+0}' "$d/typed")"
    done | sort -k2 -n
    rm -rf "$d"
    ;;
  collisions)
    proj=$1; shift
    d=$(mktemp -d)
    skill_files "$proj" | cut -f2 | xargs awk 'FNR==1{if(d)print "";d=0} /^description:/{d=1;printf "%s\t",FILENAME} d&&!/^(description:|[ \t])/{print "";d=0} d{printf "%s ",$0} END{if(d)print ""}' > "$d/desc"
    for w in "$@"; do
      printf '%s: %s\n' "$w" "$(grep -icE -- "$w" "$d/desc")"
      grep -iE -- "$w" "$d/desc" | cut -f1 | sed 's/^/  /'
    done
    rm -rf "$d"
    ;;
  setting)
    key=$1 found='' d=$(mktemp -d)
    for pg in settings-reference env-vars model-config; do
      curl -sfL "https://code.claude.com/docs/en/$pg.md" -o "$d/$pg.md" || { echo "audit.sh: could not download https://code.claude.com/docs/en/$pg.md" >&2; rm -rf "$d"; exit 2; }
    done
    for k in "$key" "${key%%.*}"; do
      s=$(awk -v k="$k" 'index($0, "### `" k "`") == 1 {p=1; print; next} p && /^#{2,3} / {exit} p' "$d/settings-reference.md")
      if [ -n "$s" ]; then printf '== settings-reference.md\n%s\n' "$s"; found=1; break; fi
    done
    for pg in env-vars model-config; do
      s=$(grep -nF -- "$(printf '`%s`' "${key##*.}")" "$d/$pg.md")
      if [ -n "$s" ]; then printf '== %s.md\n%s\n' "$pg" "$s"; found=1; fi
    done
    rm -rf "$d"
    [ -n "$found" ] || { echo "audit.sh: no page documents $key (settings-reference.md, env-vars.md, model-config.md)" >&2; exit 1; }
    ;;
  rule-paths)
    find -L ~/.claude/rules "$1"/.claude/rules -name '*.md' -print0 2>/dev/null |
      xargs -0 awk 'FNR==1{p=0} /^paths:/{p=1} p&&/^---/{p=0} p{print FILENAME": "$0}'
    ;;
  rule-loads)
    proj=$(cd "$1" && pwd -P) || exit 1
    d=$(mktemp -d)
    find -L ~/.claude/rules "$proj"/.claude/rules -name '*.md' 2>/dev/null | while read -r f; do
      [ -f "$f" ] || continue
      case $f in "$proj"/.claude/rules/*) scope=project ;; *) scope=user ;; esac
      real=$(realpath "$f") flag=
      # one ERE per paths: glob, anchored on the path relative to the rule's base
      res=$(awk -v sq="'" '
        function g2re(g,   r, i, c, j, depth, anch) {
          anch = (g ~ /\//); sub(/^\//, "", g); r = ""; depth = 0
          for (i = 1; i <= length(g); i++) {
            c = substr(g, i, 1)
            if (substr(g, i, 3) == "**/") { r = r "(.*/)?"; i += 2 }
            else if (substr(g, i, 2) == "**") { r = r ".*"; i++ }
            else if (c == "*") r = r "[^/]*"
            else if (c == "?") r = r "[^/]"
            else if (c == "{") { r = r "("; depth++ }
            else if (c == "}" && depth > 0) { r = r ")"; depth-- }
            else if (c == "," && depth > 0) r = r "|"
            else if (c == "[" && (j = index(substr(g, i + 1), "]")) > 0) { r = r substr(g, i, j + 1); i += j }
            else if (index("\\.+()|^$[]{}", c) > 0) r = r "\\" c
            else r = r c
          }
          return (anch ? "^" : "^(.*/)?") r "$"
        }
        function emit(v) { gsub("^[ \t\"" sq "]+|[ \t\"" sq "]+$", "", v); if (v != "") print g2re(v) }
        function emit_list(v,   i, c, depth, cur) {
          gsub(/^[ \t]*\[|\][ \t]*$/, "", v); cur = ""; depth = 0
          for (i = 1; i <= length(v); i++) {
            c = substr(v, i, 1); if (c == "{") depth++; else if (c == "}") depth--
            if (c == "," && depth == 0) { emit(cur); cur = "" } else cur = cur c
          }
          emit(cur)
        }
        NR == 1 { if ($0 !~ /^---[ \t]*$/) exit; next }
        /^---[ \t]*$/ { exit }
        /^paths:/ { v = $0; sub(/^paths:[ \t]*/, "", v); inp = (v == ""); if (!inp) emit_list(v); next }
        inp && /^[ \t]*-/ { v = $0; sub(/^[ \t]*-[ \t]*/, "", v); emit(v); next }
        inp && /^[^ \t]/ { inp = 0 }' "$f")
      if [ -z "$res" ]; then flag='no paths:, loads at launch'
      elif [ "$scope" = project ]; then case $real in "$proj"/*) ;; *) flag='links outside PROJECT and has paths:, so it never loads' ;; esac
      fi
      printf '%s\n' "$res" | while read -r re; do printf '%s\t%s\t%s\t%s\t%s\n' "$f" "$real" "$scope" "$flag" "$re"; done
    done > "$d/rules"
    rg -uu -oN --with-filename --no-heading --glob '*.jsonl' -m1 '"cwd":"[^"]*"' "$projects" | awk '{i = index($0, ":"); v = substr($0, i + 8); print substr($0, 1, i - 1) "\t" substr(v, 1, length(v) - 1)}' > "$d/cwd"
    rg -uu -N --with-filename --no-heading --glob '*.jsonl' -F '"type":"nested_memory"' "$projects" | jq -rR 'index(":") as $i | .[:$i] as $f | .[$i + 1:] | fromjson? | select(.attachment.type? == "nested_memory" and .attachment.content.isRule? == true) | [$f, .attachment.path, .uuid, .timestamp, .version] | @tsv' > "$d/loads"
    rg -uu -oN --with-filename --no-heading --glob '*.jsonl' '"name":"(Read|Edit|Write)","input":\{("replace_all":(true|false),)?"file_path":"[^"]+"' "$projects" | awk '{i = index($0, ":"); v = $0; sub(/.*"file_path":"/, "", v); print substr($0, 1, i - 1) "\t" substr(v, 1, length(v) - 1)}' | sort -u > "$d/reads"
    awk -F'\t' -v proj="$proj" '
      FILENAME == ARGV[1] { if (!($1 in real)) { order[++nr] = $1; real[$1] = $2; scope[$1] = $3; flag[$1] = $4 }; if ($5 != "") re[$1, ++nre[$1]] = $5; next }
      FILENAME == ARGV[2] { if (!($1 in cwd)) cwd[$1] = $2; next }
      FILENAME == ARGV[3] { if (!($3 in seen)) { seen[$3] = 1; n[$2]++; if ($4 > last[$2]) { last[$2] = $4; ver[$2] = $5 } }; loaded[$1, $2] = 1; next }
      {
        t = $1; m = t; sub(/\/subagents\/.*/, ".jsonl", m); c = (m in cwd) ? cwd[m] : cwd[t]
        for (k = 1; k <= nr; k++) {
          r = order[k]; if (!nre[r] || ((t, r) in hit)) continue
          if (scope[r] == "project") { if (index(c "/", proj "/") != 1) continue; base = proj } else base = c
          if (base == "" || index($2, base "/") != 1) continue
          rel = substr($2, length(base) + 2)
          for (i = 1; i <= nre[r]; i++) if (rel ~ re[r, i]) { hit[t, r] = 1; rd[r]++; if (!((t, real[r]) in loaded)) ms[r]++; break }
        }
      }
      END {
        printf "%6s  %-10s  %-8s  %6s  %6s  %s\n", "loads", "last", "version", "read", "missed", "rule"
        for (k = 1; k <= nr; k++) {
          r = order[k]; x = real[r]
          printf "%6d  %-10s  %-8s  %6s  %6s  %s%s\n", n[x], (x in ver) ? substr(last[x], 1, 10) : "-", (x in ver) ? ver[x] : "-", (nre[r] ? rd[r] + 0 : "-"), (nre[r] ? ms[r] + 0 : "-"), r, (flag[r] != "" ? "  (" flag[r] ")" : "")
        }
      }' "$d/rules" "$d/cwd" "$d/loads" "$d/reads"
    rm -rf "$d"
    ;;
  mcp-tools)
    proj=$1 since=${2:-}
    for dir in "$HOME" "$proj"; do
      folder=$projects/$(printf '%s' "$dir" | sed 's/[^A-Za-z0-9]/-/g')
      # shellcheck disable=SC2012  # transcript names are UUIDs, and ls -t is the mtime sort
      t=$(ls -t "$folder"/*.jsonl | while read -r f; do if grep -q '"entrypoint":"cli"' "$f"; then printf '%s\n' "$f"; break; fi; done)
      printf '== %s: tools at the end of %s; calls since %s\n' "$dir" "${t:-no interactive transcript}" "${since:-the oldest transcript}"
      {
        if [ -n "$t" ]; then grep -F '"deferred_tools_delta"' "$t" | jq -r 'select(.attachment.type? == "deferred_tools_delta") | .attachment | (.removedNames[]? | "-\t" + .), (.addedNames[]? | "+\t" + .)'; fi
        rg -uu -N --no-filename --glob '*.jsonl' -F '"name":"mcp__' "$folder" | jq -r --arg since "$since" 'select((.timestamp // "") >= $since) | .message.content[]? | select(.type? == "tool_use" and (.name | startswith("mcp__"))) | [.id, .name] | @tsv' | sort -u
      } | awk -F'\t' '
        $1 == "+" { on[$2] = 1; next }
        $1 == "-" { delete on[$2]; next }
        { s = substr($2, 6); calls[substr(s, 1, index(s, "__") - 1)]++ }
        END {
          for (x in on) { if (x !~ /^mcp__/) continue; s = substr(x, 6); i = index(s, "__"); v = substr(s, 1, i - 1); tools[v] = tools[v] " " substr(s, i + 2); nt[v]++; any[v] = 1 }
          for (v in calls) any[v] = 1
          for (v in any) printf "%-28s %4d tools %6d calls %s\n", v, nt[v], calls[v], tools[v]
        }' | sort
    done
    ;;
  worktrees)
    d=$(mktemp -d)
    for r in "$1"/*/; do git -C "$r" worktree list 2>/dev/null | tail -n +2; done | awk '{print $1}' > "$d/wt"
    awk '{print ($1 ~ /\/\.worktrees\//) ? "sandbox" : ($1 ~ /\/\.refs\//) ? "ref tree" : "other: " $1}' "$d/wt" | sort | uniq -c
    awk '{i = index($1, "/.worktrees/"); if (i) { n = substr($1, i + 12); sub(/\/.*/, "", n); print n "\t" $1 }}' "$d/wt" > "$d/sandbox"
    printf '%-44s %9s %6s %8s\n' sandbox worktrees size scratch
    for n in $({ cut -f1 "$d/sandbox"; for s in "$1"/.claude/sandboxes/*/; do if [ -d "$s" ]; then basename "$s"; fi; done; } | sort -u); do
      w=$(awk -F'\t' -v n="$n" '$1 == n {print $2}' "$d/sandbox")
      size=-; [ -n "$w" ] && size=$(printf '%s\n' "$w" | tr '\n' '\0' | xargs -0 du -shc 2>/dev/null | tail -1 | cut -f1)
      scratch=-; [ -d "$1/.claude/sandboxes/$n" ] && scratch=$(du -sh "$1/.claude/sandboxes/$n" | cut -f1)
      printf '%-44s %9s %6s %8s\n' "$n" "$(printf '%s' "$w" | grep -c .)" "$size" "$scratch"
    done
    rm -rf "$d"
    ;;
  changelog)
    curl -sL https://raw.githubusercontent.com/anthropics/claude-code/main/CHANGELOG.md | awk -v oldest="$1" 'BEGIN{split(oldest,o,".")} /^## /{split($2,v,"."); if (v[1]+0<o[1]+0 || (v[1]==o[1] && (v[2]+0<o[2]+0 || (v[2]==o[2] && v[3]+0<o[3]+0)))) exit} {print}'
    ;;
  *)
    sed -n '/^# Usage/,/^#$/p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
