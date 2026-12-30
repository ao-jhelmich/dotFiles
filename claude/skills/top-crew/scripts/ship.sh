#!/bin/bash
# usage, inside the repository: ship.sh <ID> "<English sentence, after the ticket key when there is one>" [--dry-run] [--unchecked]
# Commits with the hooks and pushes the branch, but only the exact code that QA proved. Runs one at a time.
# After a failed push: run it again, it then only pushes. --unchecked: the repository has no checks and the user agreed.
. "$(dirname "$0")/lib.sh"; HERE=$(cd "$(dirname "$0")" && pwd); crew_paths "$1" || exit 1; msg=$2; opts=" ${*:3} "
no() { echo "NOT SHIPPED $KEY: $1"; exit 1; }
[ -n "$WT" ] || no "no worktree"; cd "$WT" || exit 1; crew_php "$WT"; crew_tmp

[ "$(git branch --show-current)" = "$BRANCH" ] || no "worktree is not on $BRANCH"
push() {
  git push -q -u origin "$BRANCH" > "$STATE/push.log" 2>&1; local rc=$?
  echo "$KEY: push exit=$rc $(git rev-parse --short=9 HEAD)"; [ $rc = 0 ] || cat "$STATE/push.log"; exit $rc
}
remote=$(git rev-parse -q --verify "refs/remotes/origin/$BRANCH")
if [ -z "$(git status --short)" ]; then
  [ "$(git rev-parse HEAD)" = "$(cat "$STATE/commit.sha" 2>/dev/null)" ] && [ "$(git rev-parse HEAD)" != "$remote" ] && { echo "$KEY: committed before, only the push is left"; push; }
  no "nothing to commit"
fi
# a second commit (review comments) is fine, as long as everything before it is on the server already
[ "$(git rev-list --count "$BASE"..HEAD)" = 0 ] || [ "$(git rev-parse HEAD)" = "$remote" ] || no "there are local commits that were never pushed: an agent may have committed"
if [[ "$KEY" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then [[ "$msg" == "$KEY: "* ]] || no "message must start with '$KEY: '"; else [[ -n "$msg" && "$msg" != --* ]] || no "message is missing"; fi
grep -qiE 'co-authored-by|generated with' <<< "$msg" && no "no attribution in commit messages"
if [ -f composer.lock ]; then
  for l in before after; do grep -q 'different from composer.lock: 0 of' "$STATE/proof/$l.log" 2>/dev/null || no "$l.log does not show that the locked packages were used"; done
  php "$HERE/lockcheck.php" > /dev/null || no "vendor differs from composer.lock"
fi
[ -f "$STATE/PR.md" ] || no "PR.md is missing"
{ cat "$STATE/PR.md"; echo; sed '/^Code fingerprint:/d' "$STATE/proof/PROOF.md" 2>/dev/null; } > "$STATE/PR-final.md"
grep -nEi '/Users/|co-authored|generated with|bearer |([0-9]{1,3}\.){3}[0-9]{1,3}' "$STATE/PR-final.md" && no "PR-final.md holds local paths, attribution, a token or an IP address (or a version number that looks like one)"

same_code() { # called again right before the commit: the worktree may have changed while this one was waiting
  f=$("$HERE/fingerprint.sh" "$WT")
  grep -q "Code fingerprint: $f" "$STATE/proof/PROOF.md" 2>/dev/null || no "PROOF.md is missing or made on other code (now $f)"
  [[ "$opts" == *" --unchecked "* ]] || [ "$f" = "$(cat "$STATE/checks/passed" 2>/dev/null)" ] || no "check.sh has not passed on this code (now $f)"
  git status --short -uall | grep -E '(^|/)(prod|production)/|\.env|values-[^/]*(prd|prod)|(bitbucket-pipelines|\.gitlab-ci|azure-pipelines)\.yml|\.github/workflows/' && no "production settings or pipeline changed: the user decides"
}
same_code
[[ "$opts" == *" --dry-run "* ]] && { echo "dry run: all gates pass"; exit 0; }

lock=$HOME/Sites/worktrees/.ship-lock; for i in $(seq 1 300); do mkdir "$lock" 2>/dev/null && break; [ $i = 300 ] && no "another ship.sh holds $lock for 15 minutes"; sleep 3; done; trap 'rmdir "$lock"' EXIT
cores=$(sysctl -n hw.ncpu); rc=1
for try in 1 2 3; do
  for i in $(seq 1 40); do [ "$(sysctl -n vm.loadavg | awk '{print int($2)}')" -lt "$cores" ] && break; sleep 6; done   # the hook stops after 60 seconds
  same_code; [ $try = 1 ] && git status --short
  git add -A && git commit -q -m "$msg" > "$STATE/commit.log" 2>&1; rc=$?; echo "$KEY: commit try $try exit=$rc"
  [ $rc = 0 ] && break; grep -q 'exceeded the timeout' "$STATE/commit.log" || break
done
[ $rc = 0 ] || no "the hook refused the commit, see $STATE/commit.log"
[[ "$(git rev-parse 'HEAD^{tree}')" == "$f"* ]] || no "the commit is not the proven code (a hook or an agent changed a file); it is local only, nothing was pushed"
git rev-parse HEAD > "$STATE/commit.sha"
push
