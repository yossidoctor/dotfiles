---
name: framework-audit
description: "Audit of the Claude Code setup — hooks, skills, rules, CLAUDE.md, settings, plugins, connectors and the tooling's by-products on disk — one measuring command per kind, a threshold per line, a ranked deletion list out. Also the questions to ask before adding any of them. Run when friction is felt, or every `cleanupPeriodDays` days, since its transcript counts see no further back. `/framework-audit 360` audits the 360 skill against its runs instead: waste, context overhead, and every place a session departed from the skill version it ran."
disable-model-invocation: true
---

# Framework audit — keeping the Claude Code setup small

Every check below is a command with a threshold, because every piece of over-engineering looked reasonable when it was written and was only visible as a number: a denial count, a timing, a `du`, a settings key read against its documented default. `~/dotfiles/docs/claude/instructing-claude.md` says how an instruction binds; this skill says when to delete it.

**Out:** a ranked list of findings, each with the command output beside it and the simplest fix (delete / replace with a settings rule / add `if:` / move to `references/`), then the deletions, after the list is approved whole.

Two invocation forms, each with its own window: `/framework-audit` alone runs the audit below, and `/framework-audit 360`, with or without a brief after it, runs § Scope: 360 runs. A window (`SINCE`) starts at the last run of its own form typed exactly (`audit.sh since`), so a request in other words starts no window and only widens the next one, which re-reads what was audited; a looser match lets a 360 run, or a question that names this skill, start the main window past entries no audit has read.

## Before adding anything

One question per kind. A "no" means the thing is not added.

```
ADDING             ASK FIRST
----------------   -----------------------------------------------------------------------
a hook             Does a deny/ask rule in settings express it? Does the binary already do
                   it (caffeinate, foreground-sleep refusal, Read deny blocking `cat`)? Does
                   it deny something the harness text for your permission mode tells Claude
                   to do? Is there a zero-exception rule behind it, or a preference?
                   (best-practices: "if you have hooks for things that are only
                   preferences, delete them and let Claude decide")
a hook on Bash     Can an `if: "Bash(<cmd> *)"` filter skip the process spawn for every
                   call it does not care about?
a skill            Which existing skill's description already claims the trigger phrase?
                   A plugin skill's listing cannot be hidden one at a time (`skillOverrides`
                   skips plugin skills); a `Skill(<plugin>:<name>)` deny rule only blocks the call.
a rule file        Do its `paths:` match only the files it is for? A glob like
                   `**/.claude/**/*.md` loads on every skill reference read. Is it a real
                   file, or a link in ~/.claude/rules? A project rule linked from outside
                   the project never loads while it has `paths:` (memory.md § Share rules
                   across projects with symlinks).
a CLAUDE.md line   Is it a fact Claude cannot read from the code or the docs? Is it already
                   carried by a hook, a rule, a skill, or a shell option (`zshrc`)?
a settings key     Does the documented default already equal the value?
                   https://code.claude.com/docs/en/settings-reference.md
a raised cap       What does the bigger output feed, and what will guard it?
a connector/MCP    Will it authenticate and be used, or sit in every session's tool list?
```

Two findings behind the table. The harness itself sends mode-specific instructions (in bypass mode: read with `cat`/`head`/`sed -n`, edit with `sed`/heredocs), and a hook that denies those costs a model round trip per denial while never changing the instruction. And three doctrines on the same subject (a CLAUDE.md rule, a plugin's injected rules, a review skill) mean each is followed a third of the time.

## The audit, with the command that measures each line

**1. Hook denials, from the transcripts.** A hook that fires often is either catching real mistakes or fighting an instruction. Read the top denial message and decide which.

```bash
SINCE=$(bash ~/.claude/skills/framework-audit/audit.sh since)   # the last day before today the main form was typed
grep -rhE '"content":"PreToolUse:[A-Za-z|]+ hook error: ' ~/.claude/projects | jq -rR --arg since "$SINCE" 'fromjson? | select((.timestamp // "") >= $since) | .message.content[]? | select(.type == "tool_result" and (.content | type == "string") and (.content | startswith("PreToolUse:"))) | [.tool_use_id, .content[:400]] | @tsv' | sort -u -t$'\t' -k1,1 | cut -f2 | sed -E 's#[~/][^ ":]*/[^ ":]*#<path>#g' | cut -c1-90 | sort | uniq -c | sort -rn | head
```

The `"content":"` anchor keeps the count to tool results: transcripts also quote hook text (an audit session, a `cat` of a hook, each request's recorded system prompt), which an unanchored grep counts. The `sed` masks each path, since a denial that opens with the denied file's path otherwise fills the line with it and hides which hook spoke. `jq` keeps one row per tool-call id and drops rows older than `SINCE` by each denial's own `timestamp`: a resumed session repeats its old denials in a new file, so a count of lines, or a cut by file mtime, reads them as new. Threshold: a hook whose denial text names a tool the harness told Claude to use, at any count, goes. Baseline on 2026-11-07: one hook at 1,896 denials across 538 sessions, all of that kind.

**2. Hooks per tool call, and their cost.** List the synchronous `PreToolUse` entries for `Bash` across every settings file in play, and time each registered one twice: with `ls -la`, a command no hook is for (the cost every call pays), and with a command past a hook's opening `case` (the cost of a call it parses).

```bash
bash ~/.claude/skills/framework-audit/audit.sh hook-time <project> <probe file> [<--settings file>...]
```

Write each probe command to its own file with the Write tool, because the live hooks read the whole text of every Bash call, heredoc bodies included, and deny a probe that names what they guard. `hook-time` prints each registered entry with its `if:` beside its timing, and `audit.sh`'s header says how it times. Which calls an `if:` hook starts on when the command holds `$(`, a backtick or `$VAR` depends on the pattern's shape: hooks.md § How `if` patterns match Bash commands. Threshold: a hook that runs on every call but only cares about one command gets an `if:` filter; a pre-check that passes every `&&` chain is no pre-check. Baseline on 2026-12-07, load average 3.5–3.9 on 10 cores: 8 entries (7 scripts), 3 started by every Bash call in ~/Dono and 2 outside it, one of the 3 with no opening `case`; over a bare process start, about 4 ms at an opening `case`, 11 ms for the one without, 12–61 ms past a `case`, 138 ms at most.

**3. Skill invocations, over the transcript retention window** (`cleanupPeriodDays`). A skill nobody has called costs its description on every request.

```bash
bash ~/.claude/skills/framework-audit/audit.sh skill-calls <project>
```

The two numbers are model calls and sessions where the user typed the command; `audit.sh`'s header says how each is counted. Every awk program this skill runs lives in `audit.sh`, because the harness replaces a dollar sign followed by a digit in a skill's body with the arguments the skill was invoked with, which breaks awk's field references. Threshold: zero on both and no citation from another skill, a `references/` file or a hook → `disable-model-invocation: true`, or delete. A plugin skill is counted the same way, as `<plugin>:<name>`, and a plugin whose own hook reads a skill's file is using that skill; baseline on 2026-11-08: 16 of 27 in one plugin never called, 13 of them already hidden.

**4. Trigger collisions.** Two descriptions claiming one phrase means routing by chance.

```bash
bash ~/.claude/skills/framework-audit/audit.sh collisions <project> review debug 'pr body' 'port.forward' deploy
```

Threshold: a word two descriptions claim where neither hands it to the other by name (`Not: … (other-skill)`).

**5. Settings against their defaults.** Every key is read against its section of the settings reference; a key equal to its default is deleted, and so is one the section says has no effect beside another value these settings hold (telemetry off, a model that ignores the key). The docs are the only source; the command prints what each page says of the key (`audit.sh`'s header names the pages) and fails, with a message, when no page documents it:

```bash
bash ~/.claude/skills/framework-audit/audit.sh setting '<key>'
```

**6. Standing text per request.** Bytes, and lines carrying a bold sentence outside tables, of what loads every time; a span that ends a sentence or runs three words is a rule lead, a bolded term or label is not.

```bash
wc -c ~/.claude/CLAUDE.md <project>/CLAUDE.md ~/.claude/output-styles/*.md
for f in ~/.claude/CLAUDE.md <project>/CLAUDE.md ~/.claude/output-styles/*.md; do printf '%s %s\n' "$(grep -v '^|' "$f" | grep -noE '\*\*[^*]+\*\*' | grep -E '[.!?]\*\*$|( [^ ]+){2}' | cut -d: -f1 | sort -u | wc -l | tr -d ' ')" "$f"; done
```

Threshold: the docs' 200 lines per file; bold on one line per file, the number `~/.claude/rules/instructional-text.md` sets. A rule carried by a hook, a rule file, or a shell option is deleted from the prose.

**7. Rule file globs, and whether each rule loads.** Each `paths:` entry is read and matched against the files it should not catch, and each rule's loads are counted from the transcripts, since a glob that reads right can still belong to a rule the harness never loads.

```bash
bash ~/.claude/skills/framework-audit/audit.sh rule-paths <project>
bash ~/.claude/skills/framework-audit/audit.sh rule-loads <project>
```

Threshold: a rule with zero loads in a transcript that read a file its `paths:` match is the finding; `missed` counts those transcripts, so a rule that stopped loading mid-window shows as well as one that never loaded. A rule `rule-loads` flags as never loading is a finding before any read. Baseline on 2026-12-07: a project rule linked to a file outside the project last loaded on 2026-11-05, and missed 1,122 of the 1,138 transcripts that read a file it matches.

**8. Connectors.** Per project folder, the home dir's and `<project>`'s, the tools each MCP server put in the latest interactive session, called or not, and the server's real calls in that folder since `SINCE`. A session's own tool list is the measure, not `claude mcp list`'s status, which leaves out servers that load anyway and can print "Connected" for a server whose sessions load only its sign-in tools; `audit.sh`'s header says where the list is read. Threshold: a server with tools loaded in a folder and zero calls there is switched off for that project in `/mcp`, or disconnected.

```bash
bash ~/.claude/skills/framework-audit/audit.sh mcp-tools <project> "$SINCE"
```

**9. By-products on disk.** Every tool that creates a directory needs the command that removes it, and something that runs that command.

```bash
du -sh ~/.claude/projects ~/.claude/file-history <project>/.refs <project>/.claude/sandboxes 2>/dev/null
bash ~/.claude/skills/framework-audit/audit.sh worktrees <project>
```

Threshold: a sweep or prune command that exists but is scheduled nowhere is the finding, not the gigabytes. Baseline: 14 GB of ref trees whose `sweep` had never run.

**10. Citations in the research docs.** A quoted docs sentence can be removed upstream while the rule built on it stays. Each claim in `instructing-claude.md` is re-fetched against its source by a fresh-context agent, and the sentence that no longer exists is replaced by the current one. Baseline: the sentence that justified loading the global CLAUDE.md twice had been removed from the docs a month before the audit noticed.

**11. Harness drift.** The CLI ships several versions a week, and every hook, rule, setting and CLAUDE.md line was written against one of them. Every changelog entry since check 1's `$SINCE` (30 days when it is empty) lands in one bucket:

```
BUCKET      THE ENTRY IS                                                THEN
---------   ---------------------------------------------------------   ------------------------------------------
redundant   a capability a hook, rule or CLAUDE.md line hand-rolls      delete the line, cite the entry
conflict    a default or harness text a rule now contradicts            reconcile; the binary's side wins unless the
                                                                        rule states its reason
broken      a tool, setting, flag, env var or hook field renamed,       grep the framework for the old name
            removed or re-scoped
new         a capability nothing in the framework points at, on a       note it; a pointer waits for a task that
            surface this setup uses: the terminal CLI on this OS and    hand-rolled it
            account, and every kind step 1 inventories
none        everything else, an entry limited to another surface (an    —
            IDE, web, another OS or cloud provider, admin consoles)
            included
```

The changelog carries no dates; the npm registry does, so the window is cut by publish date and the changelog is sliced at the oldest version in it.

```bash
claude --version
curl -s https://registry.npmjs.org/@anthropic-ai/claude-code | jq -r --arg since "${SINCE:-$(date -v-30d +%Y-%m-%d)}" '.time | to_entries[] | select(.key|test("^[0-9]")) | select(.value >= $since) | "\(.value[:10]) \(.key)"' | sort
OLDEST=<first version printed>
bash ~/.claude/skills/framework-audit/audit.sh changelog "$OLDEST"
grep -RnF -- '<name>' ~/.claude/settings.json <project>/.claude/settings.json <project>/.claude/settings.local.json ~/.claude/hooks <project>/.claude/hooks ~/.claude/skills <project>/.claude/skills ~/.claude/rules <project>/.claude/rules <project>/.claude/agents ~/.claude/output-styles ~/.claude/statusline-command.sh ~/.claude/statusline-lib.sh ~/.claude/keybindings.json ~/.local/bin/claude ~/dotfiles/claude/cache-warm.sh ~/dotfiles/claude/plugins-update.sh ~/dotfiles/claude/mods ~/dotfiles/docs/claude ~/.claude/CLAUDE.md <project>/CLAUDE.md
```

Threshold: done when every entry carries a bucket, and every redundant / conflict / broken entry carries the `file:line` its grep found or "no reference". A redundant or conflict entry with a `file:line` is a finding. Baseline on 2026-11-08: 1,359 entries over 20 versions (`2.1.296`–`2.1.319`).

## Running it

1. Inventory: every settings file in play (`~/.claude/settings.json`, the project's `.claude/settings.json`, `--settings` files the launch line names), the hooks they register, `ls ~/.claude/skills <project>/.claude/skills`, `ls ~/.claude/rules`, `cat ~/.claude/plugins/installed_plugins.json`, `claude mcp list`, `claude --version`, and check 1's `SINCE` line, run once so every agent of step 2 is handed its value. Done when each kind has a list with a count.
2. Dispatch one fresh-context agent per group — hooks (checks 1, 2), skills and rules (3, 4, 6, 7), settings, connectors and disk (5, 8, 9) — each given the commands above and told to report numbers with `file:line`, never a verdict without one. Check 10 is its own agent, fetching every cited source. Check 11 is its own agent per ~700 changelog entries, each given the sliced changelog and the step-1 inventory. Done when every check has a number.
3. Rank the findings by friction removed (a denial per call outranks a kilobyte per request), each with its command output and simplest fix.
4. Dispatch a fresh-context verifier per group, checks 10 and 11 included, with every finding as a claim to confirm or refute by re-running its command, never by reading the first pass's output, since the first pass carries claims that do not survive (the 2026-11-07 pass had three overturned; the 2026-11-08 pass dropped ten claims, among them a `.worktrees` over-match that was the place code is written). Done when every finding is marked TRUE / PARTLY / FALSE with the command and output that decided it.
5. Hand the user the TRUE findings and the verified part of each PARTLY, whole, each with its evidence and a one-line plain reason; a FALSE or unverified claim is listed as dropped, with what refuted it. Delete nothing before the list is approved, and then only the approved items, in the order given.

## Scope: 360 runs (`/framework-audit 360`)

The 360 skill is audited against what its runs did, not against its text alone: a run's waste and its departures from the skill show only in its transcripts. The skill and the agents and skills it drives change daily (`~/donofiles`, often with other sessions' uncommitted edits on disk), several runs are live at once at different phases, and a session reads each file as it sits on disk when it reads it, so every finding is judged against the text that session read, never against today's.

**Out:** findings ranked by cost removed, each with its numbers, the transcript `path:line` that shows it, the skill `path:line` at the revision the session ran, and the change it supports. Nothing is edited before the user approves a change by name.

1. **Runs and window.** Sessions that loaded 360 since this scope last ran (`SINCE=$(bash ~/.claude/skills/framework-audit/audit.sh since 360)`), grouped by the ticket key in their title into runs, each split into its Planning and Implementation sessions (title suffix `- Implementation`) and their agents (`<session>/subagents/*.meta.json`: `agentType`, `description`, `model`). A run older than the latest revision of the file a finding rests on is evidence only for that revision.

   ```bash
   rg -l -uu --glob '*.jsonl' --glob '!**/subagents/**' 'Base directory for this skill: \S*/skills/360' ~/.claude/projects
   ```

2. **Revision map.** Every commit to what a 360 session reads, with its time, and what is uncommitted now; each session's revision is the last commit before each of its `Skill(360)` loads and reference reads. A session that loaded before a change runs on the old text until it reloads, so a departure from a newer line is no departure.

   ```bash
   git -C ~/donofiles log --since="$SINCE" --format='%h %aI %s' -- claude/skills/360 claude/agents claude/skills/pr-panel claude/skills/code-principles claude/skills/rca claude/skills/sandbox claude/skills/git-lifecycle claude/rules
   git -C ~/donofiles status --short -- claude
   git -C ~/donofiles show <rev>:<path>     # the text a session read
   ```

3. **Where the tokens went.** Per run and per role, from each transcript's `.message.usage`, deduplicated on `message.id` + `requestId` and priced at list rates: the Planning session, the Implementation session, and each agent type. Then the shapes that measured as waste before:
   - the Implementation session's calls by what woke it: a subagent notice (the "waiting on its own background work" ones counted apart), a peer message, the user, with the context each call re-read;
   - context peaks and full-context cache rewrites (a call writing over 100k), with what each followed: an idle gap past the cache TTL, a resume, a `prefix_mismatch`;
   - agents per run against what the skill dispatches, agents an agent started, and each agent's model against its definition's pinned `model:`;
   - review rounds and fix waves per PR, findings per round by cause, and each implementer's peak context against the files it edited;
   - the testing agent's resumes, its context per resume, and each script fix or rerun with its error and cause;
   - skills each session loaded against the ones its phase names, and background processes an agent left running after it ended.

4. **Departures.** Every move the skill at the session's revision did not call for, and every move it called for that the session skipped. Before one counts, read the user's messages before it and the session's launch prompt: a move the user asked for is no finding, and one the user asked for once that a later session copied as standing is (a launch prompt carried forward verbatim). Each lands in one class:

   ```
   CLASS                THE MOVE IS                                                  THEN
   ------------------   ----------------------------------------------------------   ---------------------------
   skill-caused waste   what the skill says, and it measured as waste                change the skill's line
   skill silent         a choice no line covers, and it cost                         add the line it lacked
   skill contradicted   against a line the session had read                          why it lost: buried, outweighed
                                                                                     by another line, or never read
   user-directed        what the user asked for                                      none
   ```

5. **Fan-out.** One fresh agent per run group, `model: "sonnet"` and `effort: "high"`, told to start no agent of its own, to extract with `jq` / `python3 -I` summaries rather than reading transcripts whole, and to append its report to a file after each run so a stop keeps what it found; it reports numbers with `path:line`, never a verdict without one. Then a fresh verifier per group re-runs each finding's measurement, as the audit's step 4 does.

6. **Hand-over.** Only verified findings go to the user: each one the verifier marked TRUE, and the verified part of each PARTLY, ranked, each with its class, the command or query that measured it and its output, the transcript `path:line`, the skill `path:line` at the revision, and the change it supports. A FALSE or unverified claim is listed as dropped, with what refuted it or what could not be measured. The user's own earlier claims are checked like any other (a "we never did that" is measured before it is agreed with).

Baseline on 2026-11-29/30: implementers had the code-principles rule in 24 of 219 transcripts; subagent notices were 58% of the Implementation session's cost; one testing agent grew to 973k tokens over 63 resumes; one PR went through 9 review rounds; one fix-wave implementer edited 103 files and peaked at 976k; every RCA run dispatched 3–4 Opus agents; the audit's own three analysts started 13 nested Opus agents and spent a fifth of the 5-hour window, which is why step 5 pins Sonnet and bans nesting.
