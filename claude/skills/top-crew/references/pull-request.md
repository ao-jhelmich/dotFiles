# Draft pull request

## Text: `<state>/PR.md`

Written by the manager. The proof follows below it, so leave test results out. Short sentences, for a reviewer who does not know the ticket. The repository has its own PR template → use its headings; otherwise:

```markdown
## Description

<What went wrong or was missing, for whom, and why: two or three sentences.>

<What the code does now.>

**What this does not solve** / **Known limit:** <only when there is one>

**Impact on users** / **Impact on other parts:** <only when there is one: old and new behaviour>

**Difference from what was asked:** <only when there is one, with the reason>

## Dependencies

None.

## Test instructions

1. <Step with the URL or action>: <expected result>

## Deployment

No changes necessary.
```

`Deployment` names what must happen or be checked around the release: a migration, a setting, a column to look at in production, an alert that may fire, a line for the release notes.

No attribution of any kind, in the text or in the commit. No local paths, customer data or internal reports.

## Which host

`git remote get-url origin` gives the host, the owner (`<owner>`) and the repository (`<repo>`). Bitbucket → the `bb_*` tools below. GitHub → the `gh` CLI. Another host → give the user the text and the link to create it.

| | Bitbucket | GitHub |
| --- | --- | --- |
| Last merged PRs | `bb_get` `/repositories/<owner>/<repo>/pullrequests`, `state=MERGED`, `sort=-updated_on`, `pagelen=10`, `jq`: `values[*].{src: source.branch.name, dest: destination.branch.name}` | `gh pr list --state merged --limit 10 --json headRefName,baseRefName` |
| Create | `bb_post` with the JSON below | `gh pr create --draft --base <base> --head <branch> --title … --body-file <state>/PR-final.md` |
| Check | `draft` is true, destination is right, no reviewers | `gh pr view --json isDraft,baseRefName,url` |
| Pipeline | below | `gh pr checks`, `gh run view --log-failed` |

## Create

`ship.sh` writes `PR-final.md`: `PR.md` plus the proof. On Bitbucket post it to `/repositories/<owner>/<repo>/pullrequests`:

```json
{"title": "<same sentence as the commit>", "draft": true, "close_source_branch": true,
 "source": {"branch": {"name": "<branch>"}}, "destination": {"branch": {"name": "<content of <state>/base without origin/>"}},
 "description": "<PR-final.md, literally>"}
```

`jq`: `{id: id, draft: draft, url: links.html.href, destination: destination.branch.name, reviewers: reviewers[*].display_name}`. No reviewers.

Changing the text later: get the current description first, because the user may have edited it, change only what is needed, and send title, draft and the full description back (`bb_put`, or `gh pr edit --body-file`).

## Pipeline on Bitbucket

`bb_get` on `/repositories/<owner>/<repo>/pipelines`, `sort=-created_on`, `pagelen=10`, `jq`: `values[*].{nr: build_number, branch: target.source, commit: target.commit.hash, state: state.name, result: state.result.name}`. Match on branch **and** commit. Steps: `/pipelines/<nr>/steps`. Nothing for this commit after five minutes → look at the triggers in the CI config, and say that there is no PR pipeline instead of reporting it as passed.
