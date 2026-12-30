---
name: top-crew
description: Put a full crew on a piece of work — a developer, a QA and a reviewer (technical and functional) as separate Herdr agents in their own worktree, with this session as manager — and take it to a draft PR with proof and a green pipeline. Works in any repository, for one ticket, a list of tickets, a ticket URL, or a plain description of the functionality the user wants. Use for "/top-crew", "top crew", "zet een crew/team op ABC-123", "pak deze tickets op met dev, qa en reviewer", "laat een crew dit bouwen", "werk dit uit tot draft PR". Not for a local fix without commit (top-ticket-fix), reviewing an existing PR (top-review), or writing or refining tickets (pay-jira-tickets). Requires a herdr-core terminal (HC_TERMINAL_ID set).
argument-hint: "<ticket, ticket-URL, lijst van tickets, of beschrijving van de gewenste functionaliteit>"
---

# Top crew

Ticket or wish in, draft PR with proof out. Every piece of work gets its own crew: **developer**, **QA**, **reviewer**. The roles are separate agents because someone who wrote or approved the code no longer looks at it with fresh eyes; do not merge roles or skip one, also not for something small.

The workflow is the same in every repository. What differs per project (checks, conventions, branches, PR host) you read from the repository itself; never write project names or project rules into this skill.

You are the manager. You divide the work, judge the reports, check the proof yourself, commit, push and open the PR. You do not write production code: send it back to the developer.

Chat in Dutch; code, reports, commits and PRs in English.

`S=~/.claude/skills/top-crew/scripts`; run the scripts from inside the repository. `<ID>` is the ticket key, or a short English name for a wish (`export-refunds`, at most 25 characters). State per crew: `<state>` = `~/Sites/worktrees/<repository>/<ID>/`.

## What the user asks for by starting this skill

Per ticket or wish they name, and this counts as the explicit request that the Jira and commit rules ask for: a worktree and branch, commit and push on that branch, a **draft** PR, and for a ticket also assigning it to them and status In Progress. Nothing beyond that: no other tickets, no new tickets, no Jira comments, no merge, approval or reviewers, no push to `master`, `main`, `develop` or a release branch. Follow-up tickets are only proposed.

## 1. Read the input

| Input | Becomes |
| --- | --- |
| `ABC-123` | that ticket |
| `123` | the project key of this repository + number |
| ticket URL | the key in `/browse/<KEY>` or `selectedIssue=<KEY>` |
| list, mixed forms allowed | split on space, comma and newline; drop duplicates |
| a description in words | a wish: one crew; several independent wishes → one crew each |

The repository is the one this session is in. Its project key: `jiraProjectKey` in the project's own config, otherwise the key that recent commits use (`git log --format=%s -200 origin/HEAD | grep -oE '\b[A-Z][A-Z0-9]+-[0-9]+' | cut -d- -f1 | sort | uniq -c | sort -rn`). A ticket that clearly belongs to another repository, or no input at all → ask. Do not pick tickets yourself.

At most 5 crews at once: 15 agents that test at the same time already slow the machine down so much that runs time out. More tickets → the first five in the order given; the next one starts when a ticket has its PR.

## 2. Gate and intake

1. `test -n "${HC_TERMINAL_ID:-}"`. Fails → say this session is not inside Herdr and stop. Follow the `herdr` skill; this skill only needs `hc`, never the legacy `herdr` CLI.
2. **Tickets:** fetch all in one JQL call (`key in (…)`, the site from the URL or from `getAccessibleAtlassianResources`) with description, comments, status, assignee, type, links, subtasks and flag. Compare the keys: Jira leaves out an unknown key without an error, so report what is missing. Read the comments: a later decision there often replaces the description.
   **A wish:** look in the code how it works now, and write down what must be true afterwards as testable acceptance criteria. Ask only when an open choice changes what gets built, and ask everything at once.
3. Do not start, but report, a ticket that is Done, in progress with someone else, flagged, an Epic or waiting for a product decision, and anything that has a branch, worktree or PR already (`git fetch`, then `git branch -a --list '*<ID>*'` and `git worktree list`). Start the others; ask about these together, once.
4. Show one table: ticket or wish, what will change (for a wish: the acceptance criteria), branch, PR destination (default and check: step 3). Then start without waiting for approval.
5. Tickets only: assign to the user (`atlassianUserInfo` for the account id) and transition to In Progress, at the moment the crew starts.

State file for the whole run: `~/Sites/worktrees/crew-runs/<yyyymmdd-HHMM>.md` with the repository and per crew the address per role, phase, fingerprint, PR and pipeline. Update it at every step: after a context summary or a restart it is what you continue from. A run for the same ticket exists → continue that one.

## 3. Set up

```bash
$S/setup.sh [--base origin/<branch>] hotfix/<ID> [feature/<ID> …]
```

Default: a bug, defect or security fix is `hotfix/<ID>` from and to the main branch; anything else is `feature/<ID>` from and to `develop`, or the main branch when there is no `develop`.

Check once that the repository follows this: source and destination branch of its last ten merged PRs (query in `references/pull-request.md`). It does something else → do what the repository does, pass it with `--base` (it counts for all branches in that call) and name it in the table. Ask only when the PRs give no clear answer.

The base is kept in `<state>/base`; the scripts and the PR use that one.

Run it in the background. It creates the worktrees from the fresh base branch, installs exactly what the lock file says and copies git-ignored assets. Continue only when its line says that the packages are installed (PHP: also `packages different from composer.lock: 0`); `NO PACKAGES INSTALLED` → do it as the project's documentation says. `STOP` for an existing branch or worktree → find out whose it is; never reset or delete it.

Write per crew in the state directory:

- `ticket.md`: the ticket text and comments, or the user's own words, literally.
- `BRIEF.md`: what is required now (which decision counts) as acceptance criteria, the expected size, facts you saw with `file:line`, points to work out, overlap with other work in this run, and the manager's terminal id. Also what the crew must know about this project, from its `CLAUDE.md`, README and CI config: the check commands, how tests keep their database and cache apart, and what must never go wrong here. Facts, not a solution: the crew must be able to disagree with you.

## 4. Developer

Every role is a child of this session, so the agents list shows the whole crew under it:

```bash
hc run --bg --name <id>-dev --cwd <worktree> \
  claude --permission-mode auto --model opus --effort high \
  "You are the DEVELOPER of the crew for <ID>. Read ~/.claude/skills/top-crew/references/crew.md, then <state>/BRIEF.md and <state>/ticket.md, and follow the Developer role exactly. Worktree: <worktree>. Manager terminal: $HC_TERMINAL_ID."
```

- `<id>` is the ID in lower case: `hc` refuses capitals and names over 32 characters. Roles: `<id>-dev`, `<id>-qa`, `<id>-rev`.
- Not `herdr-app do space.new` or `tab.new`: that starts an agent without a parent, which shows up as a separate session. No `--no-parent`, no `herdr.space`/`herdr.tab` labels.
- Put the returned `address` in the state file and use it from here on; check that `parent` equals `$HC_TERMINAL_ID`. Those are the only terminals you may end.
- `name_taken` → suffix `-2`. Never kill the one holding the name.
- The agents end when this session ends; the worktree and the reports stay. After a restart, start the role you need again with the same command, plus: "You continue earlier work: read your own report in <state> and the uncommitted change first. Phase: <phase>."

The user may name another model or effort; use that for all roles.

Verdict `not a bug`, `already fixed` or `too large` → that ticket waits for the user, with the options and their size. The others go on.

## 5. QA and reviewer

Both start when the developer reports, at the same time, with the same command as in step 4, named `<id>-qa` and `<id>-rev`. Same task text with their role, plus: "The developer's change is uncommitted in the worktree. Form your own view from the ticket before you read the diff or dev.md."

Then per round:

1. Read both reports and judge every finding yourself in the code. Send the valid ones to the developer in **one** message, with your decision where the roles disagree.
2. Developer fixes, runs `deslop`, reruns the checks.
3. Production code changed → the reviewer checks the difference again, and QA rechecks.
4. Still not right after 3 rounds → stop that ticket and put the choice before the user.

## 6. Proof

When the code is final and the reviewer says APPROVE-READY on both halves:

1. `$S/check.sh <ID>` in the background: static analysis, code style and unit tests of the whole project, from `composer.json` or `package.json`. Another toolchain, or more checks in the CI config → give them: `check.sh <ID> "lint=make lint" "test=go test ./..."`. The crew checked only the touched files, so an error in an untouched caller shows up here. A red check is compared with the clean base branch, and only new errors count. Red → developer. `N errors, 0 new` is a pass, but name it in the PR and to the user.
2. Green → ask QA for the recheck and the proof (section "Proof" in `references/crew.md`).

Any later change to a file, also a test or comment, makes both void: check again, prove again. Exit 2 means that the repository has nothing to run; that is not a pass. Tell the user, and use `ship.sh … --unchecked` only when they agree.

Meanwhile write `PR.md` from `references/pull-request.md`.

Check the proof yourself before you use it:

- `$S/fingerprint.sh <worktree>` equals the last line of `PROOF.md`.
- `before.log` fails for the right reason (the bug from the ticket, or the wished behaviour that is missing), `after.log` passes, and both show 0 different packages.
- Every claim in `PROOF.md` and `PR.md` is in a log or in the code. A claim that QA or the reviewer disputes: look it up, do not vote.
- No customer data, real e-mail addresses, IP addresses, tokens or local paths.
- `git status` in the worktree shows only files that belong to the change; everything there goes into the commit.
- Read the final production diff once from top to bottom.

## 7. Commit, push, draft PR

Per ticket, as soon as it is ready; do not wait for the others.

```bash
$S/ship.sh <ID> "<KEY>: <English sentence>"       # no ticket: only the sentence; commit with hooks, push; several may be started, they queue
```

Run it in the background. It refuses code that differs from the checked and proven code, and it retries only when the hook ran out of time. Push failed → run it again, it then only pushes. Hook reports a real error → back to the developer. Never `--no-verify`, never commit by hand around a refusal.

Create the PR with `PR-final.md` (written by `ship.sh`) as in `references/pull-request.md`, check in the answer that `draft` is true, and give the user the link right away.

## 8. Pipeline

The CI config has no trigger for PRs or branches → report "no PR pipeline"; that work is finished, and QA then runs the wider suites as part of the proof. Otherwise follow the pipeline of each PR on its commit until it has a result, and report it. Red → read the log of the failed step: caused by this change → developer, then a new round from step 6; not caused by it → show the evidence to the user. Do not restart a pipeline to make it pass.

## Status every 2 minutes

After the first agents run, schedule `CronCreate` `*/2 * * * *` with a prompt that names this skill, the run's state file and the tickets. This is a deliberate exception to "never poll" in the `herdr` skill, because the user wants to follow along. Agents report with `hc send`, so the tick is a safety net: a blocked agent, a report without a message, a commit nobody asked for.

```bash
$S/status.sh <ID> …
```

Each tick: take every next step that is possible, then report in Dutch. Something changed → a table with one row per ticket. Nothing changed → one line. A blocked agent → read its screen (`hc read --lines 80 <address>`) and put its question to the user; do not answer a permission question for them. Every ticket is finished or waits for the user → `CronDelete`.

Keep slow commands in the background, so that messages from the user and the agents get through.

## Finish

One table: ticket, PR link, what changes, pipeline. Below it, per ticket, only what the user must know before they mark it ready: what the change does not solve, impact on users and on other parts of the system, checks before release, deviations from the ticket. Then the proposed follow-up tickets.

Leave the agents running for review comments. Comments come in → same crew (gone → start the role again, step 4), same steps from 5; `ship.sh` accepts a second commit. Clean up only when the user asks: `hc kill <address>`, then `hc rm <address>` for the agents of this run, and remove a worktree only when its PR is merged and it holds no changes.

## Do not

- Accept a result from outdated packages, a stale cache or output cut off by `tail` or `grep`.
- Touch agents, worktrees or containers that this run did not create, or the user's own checkout.
- Get a blocked or denied action done another way. Finish the rest and say what is blocked.
