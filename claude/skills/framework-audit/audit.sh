#!/bin/bash
# shellcheck disable=SC2016  # every awk program is single-quoted so the shell leaves its fields alone
# framework-audit companion: the audit's measurements that need awk field references.
#
# Why a script: when a skill is invoked with arguments (`/framework-audit 360 ...`), the
# harness substitutes the arguments for `$0`, `$1`, `$2` ... in the skill's body before the
# model reads it, so an awk program written in SKILL.md (`$2==s{n=$1}`) arrives as
# `360==s{n=the}`. A file the skill names is read as written, so every awk program lives here.
#
# Usage (PROJECT is the project root, e.g. ~/Dono):
#   audit.sh skill-calls PROJECT [NAME...] check 3: per skill, model calls and typed sessions;
#                                         each NAME (a plugin skill, <plugin>:<name>) is counted too
#   audit.sh collisions PROJECT WORD...   check 4: how many skill descriptions claim each word
#   audit.sh setting KEY                  check 5: the settings reference's whole section for KEY
#   audit.sh rule-paths PROJECT           check 7: every rule file's paths: entries
#   audit.sh worktrees PROJECT            check 9: worktrees under PROJECT's repos, by kind
#   audit.sh changelog OLDEST             check 11: the CHANGELOG from the top down to OLDEST
#
# skill-calls counts model calls once per tool-call id (a resumed session repeats its calls in
# a new file) and typed commands once per session, leaving out subagents/ (an agent
# definition's skills: field preloads copies there). Both patterns anchor on unescaped JSON
# quotes, which only a real call has; a transcript quoting a skill name holds it escaped.
# collisions lists the skills that load: a plugin's are the ones its manifest names, or its
# skills/ folder when the manifest names none.
set -u

projects=~/.claude/projects
cmd=${1:-}
[ $# -gt 0 ] && shift

skill_files() {
  local proj=$1 p
  ls ~/.claude/skills/*/SKILL.md "$proj"/.claude/skills/*/SKILL.md
  jq -r '.plugins[][0].installPath' ~/.claude/plugins/installed_plugins.json | while read -r p; do
    jq -r --arg p "$p" '.skills // empty | .[] | "\($p)/\(.)/SKILL.md"' "$p/.claude-plugin/plugin.json" | grep . || ls "$p"/skills/*/SKILL.md
  done
}

case "$cmd" in
  skill-calls)
    proj=$1; shift
    d=$(mktemp -d)
    grep -rhoE '"id":"toolu_[A-Za-z0-9]+","name":"Skill","input":\{"skill":"[^"]+"' "$projects" | sort -u | sed -E 's/.*"skill":"//; s/"$//' | sort | uniq -c > "$d/calls"
    grep -roE --exclude-dir=subagents '"(text|content)":"<command-message>[^<]+</command-message>' "$projects" | sed -E 's/^([^:]+):.*<command-message>([^<]+)<.*/\2 \1/' | sort -u | cut -d' ' -f1 | sort | uniq -c > "$d/typed"
    for s in $(ls ~/.claude/skills; ls "$proj"/.claude/skills) "$@"; do
      printf '%-28s %s %s\n' "$s" "$(awk -v s="$s" '$2==s{n=$1} END{print n+0}' "$d/calls")" "$(awk -v s="$s" '$2==s{n=$1} END{print n+0}' "$d/typed")"
    done | sort -k2 -n
    rm -rf "$d"
    ;;
  collisions)
    proj=$1; shift
    d=$(mktemp -d)
    skill_files "$proj" | xargs awk 'FNR==1{if(d)print "";d=0} /^description:/{d=1;printf "%s\t",FILENAME} d&&!/^(description:|[ \t])/{print "";d=0} d{printf "%s ",$0} END{if(d)print ""}' > "$d/desc"
    for w in "$@"; do
      printf '%s: %s\n' "$w" "$(grep -icE -- "$w" "$d/desc")"
      grep -iE -- "$w" "$d/desc" | cut -f1 | sed 's/^/  /'
    done
    rm -rf "$d"
    ;;
  setting)
    curl -s https://code.claude.com/docs/en/settings-reference.md | awk -v k="$1" 'index($0, "### `" k "`") == 1 {p=1; print; next} p && /^#{2,3} / {exit} p'
    ;;
  rule-paths)
    awk 'FNR==1{p=0} /^paths:/{p=1} p&&/^---/{p=0} p{print FILENAME": "$0}' ~/.claude/rules/*.md "$1"/.claude/rules/*.md
    ;;
  worktrees)
    for r in "$1"/*/; do git -C "$r" worktree list 2>/dev/null | tail -n +2; done | awk '{print ($1 ~ /\/\.worktrees\//) ? "sandbox" : ($1 ~ /\/\.refs\//) ? "ref tree" : "other: " $1}' | sort | uniq -c
    ;;
  changelog)
    curl -sL https://raw.githubusercontent.com/anthropics/claude-code/main/CHANGELOG.md | awk -v oldest="$1" 'BEGIN{split(oldest,o,".")} /^## /{split($2,v,"."); if (v[1]+0<o[1]+0 || (v[1]==o[1] && (v[2]+0<o[2]+0 || (v[2]==o[2] && v[3]+0<o[3]+0)))) exit} {print}'
    ;;
  *)
    sed -n '10,17p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
