---
name: top-review
description: Run /pay-code-review and /code-review in parallel as two Herdr Claude agents on a branch, a local diff or a Bitbucket PR, with a third agent that functionally tests the change by running it (old against new code, cut off from live systems) whenever that is possible; then merge, deduplicate and rank all findings in one table. Use for "/top-review", "top review", "review this with both reviewers", "dubbele review", "review en test deze PR". Never posts, approves or creates Jira issues, and never changes the reviewed code. Requires a herdr-core terminal (HC_TERMINAL_ID set).
---

# Top review

Two reviewers and a functional tester, one result. Two Herdr agents each run one review skill on the same target; the third runs the change and compares it with the old code. Each writes its findings to a JSON file. This session only orchestrates, merges and presents — it does not review or test the code itself.

`E=~/.claude/skills/top-review/scripts/test-env.sh`

## Usage

| Command | Target | Diff range |
|---|---|---|
| `/top-review` / `/top-review branch [base]` | current branch vs base | `origin/<base>...HEAD` |
| `/top-review diff` | uncommitted changes (staged + unstaged) | `git diff HEAD` |
| `/top-review pr <N\|URL> [workspace/repo]` | Bitbucket PR | `origin/<dest>...origin/<source>` |

Optional effort for `/code-review` as a trailing word (`low|medium|high|xhigh`), default `medium`. Never pass `max` or `ultra` unless the user typed it. Trailing word `no-test` → no functional tester.

Base default: the PR's destination, else `master` if `origin/master` exists, else `main`, else `develop`.

## Step 0 — gate

```bash
test -n "${HC_TERMINAL_ID:-}"
```

Fails → say this session is not inside herdr-app and stop. Follow the `herdr` skill; this skill only needs `hc`. Never the legacy `herdr` CLI (`herdr agent …`, `herdr pane …`): it talks to a different server. End only the terminals you started.

## Step 1 — resolve the target

1. `git fetch origin --quiet`, then create the run dir outside `/tmp`, so the findings survive a reboot (`<name>` = `pr-<N>` or the branch with `/` → `-`):
   ```bash
   mkdir -p ~/Sites/worktrees/<repo>/reviews
   RUN=$(mktemp -d ~/Sites/worktrees/<repo>/reviews/<name>-$(date +%Y%m%d-%H%M).XXXXXX)
   ```
2. **branch** — range `origin/<base>...HEAD`, workdir = repo root.
   **diff** — range `HEAD` (working tree), workdir = repo root. Empty `git diff HEAD --stat` → stop: nothing to review.
   **pr** — fetch the PR via Bitbucket MCP (`mcp__bitbucket__bb_get` on `/repositories/<ws>/<repo>/pullrequests/<N>`; repo from `git remote -v` when not given). Read source and destination branch. `git fetch origin <source> <dest>`. When the current branch equals the source branch and is in sync with `origin/<source>`, workdir = repo root; otherwise create a detached worktree so the user's checkout stays untouched:
   ```bash
   git worktree add --detach "$RUN/wt" "origin/<source>"
   ```
   and workdir = `$RUN/wt`.
3. Diff snapshot:
   ```bash
   git -C <workdir> diff <range> > "$RUN/target.diff"
   git -C <workdir> diff <range> --stat | tail -1
   ```
   Empty diff → stop. Print one line: target, range, files/lines changed, `$RUN`.
4. Record what is reviewed: write target, range, merge base and the full SHA of the reviewed commit (plus "uncommitted changes" for **diff**) to `$RUN/target.txt`. The result applies to that commit only.
5. Count changed production lines: `git -C <workdir> diff <range> --numstat --ignore-cr-at-eol -- . ':(exclude)tests'`. More than 5 files or 100 lines → note it for step 6.
6. Functional test: skip it with `no-test`, or when the diff only touches documentation, comments, tests or CI config; note the reason for step 6. Otherwise always start the tester: it finds out itself what can run. Prepare it from inside `<workdir>`:
   ```bash
   $E create "$RUN" <base> <head>
   ```
   **branch**: `origin/<base> HEAD` · **diff**: `HEAD worktree` (untracked files included) · **pr**: `origin/<dest> origin/<source>`. It makes plain copies in `$RUN/new` and `$RUN/old`, because the reviewers read the workdir at the same time. Fails → report the test as failed and go on with the reviewers.
7. For the tester, write `$RUN/ticket.md`: PR title and description, and the Jira ticket (key from the PR title or the branch) with description and comments, literally. Read only. No ticket and no PR → the commit messages, and say so in the file.

## Step 2 — prompts

Fill in `<…>` and write the prompts to `$RUN/pay-prompt.md`, `$RUN/cc-prompt.md` and `$RUN/test-prompt.md`. Each prompt ends with the report line so the agents notify this session.

**pay-rev**

```
/pay-code-review Review <PR #N against <dest> in <ws>/<repo> | the local diff `git diff <range>` (no PR exists)>.
Headless run for /top-review:
- Read-only. Do NOT post to Bitbucket, do NOT approve/decline, do NOT create or edit Jira issues. Stop after step 11; skip steps 12–15 and any Jira Epic export.
- No PR: skip the Bitbucket preflight gate and PR metadata; take a Jira key from the branch name only.
- Ask no questions; pick the default and note it.
When done, write ALL findings (excluding [GOOD]) to <RUN>/pay-code-review.json in the schema below, then run `hc send <CALLER> "TOP-REVIEW DONE pay-rev"` and reply with exactly: TOP-REVIEW DONE
<SCHEMA>
```

**cc-rev**

```
/code-review <effort> <target>
Headless run for /top-review: <target> means the changes in `git diff <range>`; a snapshot is in <RUN>/target.diff. Read-only — do not use --fix or --comment, do not edit files, do not commit.
When done, write ALL findings to <RUN>/code-review.json in the schema below, then run `hc send <CALLER> "TOP-REVIEW DONE cc-rev"` and reply with exactly: TOP-REVIEW DONE
<SCHEMA>
```

**fn-test**

```
You are the FUNCTIONAL TESTER of a /top-review run. Read ~/.claude/skills/top-review/references/functional-test.md first and follow it exactly.
RUN=<RUN>. Target: <PR #N | branch | uncommitted changes> of <repo>. The user's checkout, which you never touch: <repo root>.
Ask no questions; pick the default and note it.
When done, write the result to <RUN>/functional.json, with "findings" in the schema below, then run `hc send <CALLER> "TOP-REVIEW DONE fn-test"` and reply with exactly: TOP-REVIEW DONE
<SCHEMA>
```

`<CALLER>` = this session's `$HC_TERMINAL_ID`. `<target>` for `/code-review`: nothing for **diff**, the base branch name for **branch**, the source branch for **pr** (the agent runs in the worktree).

`<SCHEMA>` — paste verbatim into every prompt:

```
JSON array, one object per finding:
{"severity": "critical|major|minor|suggestion|question",
 "file": "repo-relative path", "line": 123,
 "title": "≤ 80 chars, the defect itself",
 "detail": "why it is wrong / failure scenario, 1–3 sentences",
 "fix": "concrete fix, 1 sentence"}
Severity map: blocking bug/security/data loss → critical; wrong behaviour or broken rule → major; fragile/minor rule break → minor; style/cleanup → suggestion; open question → question.
Empty review → write [].
If you ran a check, put the command and its exit code in "detail". Do not judge a check by output piped through tail, head or grep.
```

## Step 3 — start the agents

Start them as children of this session, so the agents list shows them under it:

```bash
hc run --bg --name pay-rev --cwd <workdir> \
  claude --permission-mode auto --model opus "$(cat "$RUN/pay-prompt.md")"
hc run --bg --name cc-rev --cwd <workdir> \
  claude --permission-mode auto --model opus "$(cat "$RUN/cc-prompt.md")"
hc run --bg --name fn-test --cwd "$RUN/new" \
  claude --permission-mode auto --strict-mcp-config --no-chrome --disallowedTools "mcp__claude-artifacts" \
  --add-dir "$RUN" --model opus "$(cat "$RUN/test-prompt.md")"
```

- `--strict-mcp-config`, `--no-chrome` and `--disallowedTools` stay: they keep the tester away from the database, API and browser connections that reach live systems, and from publishing pages.
- Not `herdr-app do tab.new`: that starts an agent without a parent, which shows up as a separate session. No `--no-parent`, no `herdr.space`/`herdr.tab` labels.
- Keep the returned `address` per agent and use it from here on; check that `parent` equals `$HC_TERMINAL_ID`. Those are the only terminals you may end.
- `name_taken` (another top-review is running) → suffix `-2`. Never kill the one holding the name.
- The agents end when this session ends.

## Step 4 — wait

Never sleep or poll. One `hc wait` per tool call; a timeout is only a check-in, so wait again:

```bash
hc wait <pay-terminal> --timeout 1800
hc wait <cc-terminal>  --timeout 1800
hc wait <test-terminal> --timeout 1800
```

The tester usually takes longer. Both reviewers done and the tester still busy → do steps 5 and 6 for the reviewers now, with the line `Functional test: still running`, and wait for the tester after that.

A `TOP-REVIEW DONE` message from an agent also ends the wait. Then for each agent:

- `<RUN>/pay-code-review.json`, `code-review.json` or `functional.json` exists and parses (`jq length`) → done.
- `hc get <t>` status `blocked` → `hc read --lines 80 <t>`, show the question to the user, answer only with their reply (`hc send <t> "…"`). Never approve a Bitbucket/Jira write on the user's behalf.
- Idle but no file → `hc read --lines 120 <t>` once; if the review is in the transcript, `hc send <t> "Write the findings now to <file> in the agreed schema, then reply TOP-REVIEW DONE"` once. Still nothing → report that agent as failed and continue with the others.

## Step 5 — merge

Read the JSON files (`jq`; the tester's are under `.findings`), then merge:

1. **Duplicate** = same file, lines within ±5, same underlying defect (judge by title/detail, not wording). A finding of the tester describes what goes wrong, so match it on the cause, not on the line. Keep the clearest wording, the higher severity, and all sources.
2. Drop findings of the reviewers on files outside `target.diff` unless critical. Never drop a finding of the tester: it happened.
3. The tester ran exactly the scenario of a reviewer's finding and it went well → keep the finding and add `Not reproduced: <case>` to it.
4. Sort: severity (critical → question), then found by `test`, then the number of sources, then file, line.

What the tester made happen is the strongest signal, then what both reviewers report independently. Findings only one reports are not weaker by default — never drop them.

## Step 6 — present

Print in chat (English findings, MAND bans silently applied, no mand line):

```
## Top review — <target> (<range>)
<files> files · +<add>/-<del> · pay-code-review: <n> (<ruleset>) · code-review: <n> (<effort>) · functional test: <n> · merged: <n> (<d> found by more than one)

### Functional test: <✅ pass | ❌ fail | ⚠️ partial | not testable | skipped | still running>
<how; and the reason when not everything ran>
| Case | Level | Before | After | Result |
|---|---|---|---|---|

### 🔴 Critical (<n>)
| # | Location | Finding | Fix | By |
|---|---|---|---|---|
| 1 | `src/Foo.php:42` | **<title>** — <detail> | <fix> | pay+cc |

### 🟠 Major (<n>)
…
### 🟡 Minor (<n>)
…
### 🔵 Suggestion (<n>)
…
### ❓ Questions (<n>)
…
```

`By`: `pay`, `cc` and `test`, joined with `+`. The verdict of the functional test is the tester's own: never present `partial`, `not testable` or `skipped` as tested. Skipped or not testable → only the heading and the reason, no table. Add the reviewed short SHA to the counts line. Diff above the size limit from step 1 → one line under the header: `Large change: <n> production lines in <m> files`. Omit empty severity sections. Zero findings → one line `No findings.` A failed agent → line under the header: `⚠️ <agent> failed: <reason>`.

Reviewers already presented and the tester comes in later → print only the functional test section, plus the rows that are new (numbered on) or changed by it (same number).

End with the run dir path (the JSON files and the tester's cases, harness and logs in `test/` stay there) and one offer line: posting to the PR is a separate, explicit `/pay-code-review` run.

## Step 7 — clean up

- `hc kill <address>`, then `hc rm <address>` for the agents from step 3, each only after its JSON file is read. Keep them open when the user asked to inspect the agents or one failed.
- Tester ended → `$E remove "$RUN"`: its containers, networks and copies. It names processes that are still running in the run directory; check that the tester started them, then stop them by pid.
- Worktree created in step 1 → `git worktree remove --force "$RUN/wt"`.

## Never

- Post, approve, unapprove, request changes, merge or decline a PR.
- Create or edit Jira issues.
- Edit, commit or push in the reviewed repository.
- Review or test the code yourself to fill a gap from a failed agent — report the gap.
- Let the tester reach a live system, or give it the user's checkout as its directory.
