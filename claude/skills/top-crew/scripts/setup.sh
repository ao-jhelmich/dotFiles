#!/bin/bash
# usage, inside the repository: setup.sh [--base origin/<branch>] <branch>...     e.g. setup.sh hotfix/ABC-123 feature/export-refunds
# Base: hotfix/ from the main branch, feature/ from develop when there is one, unless --base says otherwise. The PR goes back to that branch.
# One worktree per branch from the fresh base branch, with the packages of the lock file. Work that a crew did not make is never touched.
. "$(dirname "$0")/lib.sh"; HERE=$(cd "$(dirname "$0")" && pwd)
given=""; [ "$1" = --base ] && { given=$2; shift 2; }; crew_repo || exit 1; repo=$REPO; rc=0; ready=(); hooks=$(git -C "$MAIN" rev-parse --path-format=absolute --git-path hooks) || exit 1
git -C "$MAIN" fetch -q origin || exit 1
hash_hooks() { cat "$hooks"/pre-commit "$hooks"/commit-msg 2>/dev/null | shasum; }
before=$(hash_hooks)

for branch in "$@"; do
  key=${branch##*/}; wt=$HOME/.herdr/worktrees/$repo/${branch//\//-}
  state=$HOME/Sites/worktrees/$repo/$key; base=$(cat "$state/base" 2>/dev/null); base=${given:-${base:-$(crew_base "$branch")}}
  if ! git -C "$MAIN" rev-parse -q --verify "${base:-none}^{commit}" > /dev/null; then
    echo "$key: STOP, base branch '${base:-unknown}': give it with --base origin/<branch>"; rc=3; continue
  elif [ "$(git -C "$MAIN" ls-tree "$base" | wc -l)" -lt 2 ]; then
    echo "$key: STOP, base branch $base is empty"; rc=3; continue
  fi
  if [ -d "$wt" ] && [ ! -f "$state/.crew" ]; then
    echo "$key: STOP, $wt exists and was not made by a crew ($(git -C "$wt" status --short | wc -l | tr -d ' ') changed files)"; rc=3; continue
  elif [ -d "$wt" ]; then
    echo "$key: REUSED $wt ($(git -C "$wt" rev-list --count "$base"..HEAD) commits ahead, $(git -C "$wt" status --short | wc -l | tr -d ' ') changed files)"
  elif git -C "$MAIN" show-ref -q "refs/heads/$branch" "refs/remotes/origin/$branch"; then
    echo "$key: STOP, branch $branch exists already, find out whose work it is"; rc=3; continue
  else
    git -C "$MAIN" worktree add -q --no-track -b "$branch" "$wt" "$base" || { echo "$key: STOP, worktree add failed"; rc=1; continue; }
    mkdir -p "$state/proof"; touch "$state/.crew"; echo "$base" > "$state/base"
    echo "$key: created $wt from $base $(git -C "$wt" rev-parse --short=9 HEAD)"
  fi
  ready+=("$wt")
done

deps() { # <worktree> <vendor source dir>
  local wt=$1 key log; key=$(basename "$wt" | sed -E 's/^(hotfix|feature)-//'); log=$HOME/Sites/worktrees/$repo/$key/setup.log
  cd "$wt" || return 1; : > "$log"; local clean=""; [ -z "$(git status --short)" ] && clean=1
  crew_php "$wt"
  [ ! -f composer.lock ] || [ -d vendor ] || { [ -d "$2/vendor" ] && cp -Rc "$2/vendor" vendor; }
  # always install: copied packages can be behind the lock file, and results on other versions prove nothing
  crew_install >> "$log" 2>&1
  case $? in
    0) echo "$key: packages installed from the lock file";;
    3) echo "$key: NO PACKAGES INSTALLED, no lock file known here: do it as the project's own documentation says";;
    *) echo "$key: STOP, installing the packages failed, see $log"; return 1;;
  esac
  if [ -f composer.lock ]; then
    [ ! -f package.json ] || echo "$key: JavaScript packages not installed, do that when the change touches the frontend"
    echo "$key: $(php "$HERE/lockcheck.php" | tail -1), php $(php -r 'echo PHP_VERSION;') ($(command -v php))"
  fi
  for d in public/build public/bundles translations; do # git-ignored, but pages and tests use them
    [ -d "$MAIN/$d" ] && [ ! -e "$d" ] && mkdir -p "$(dirname "$d")" && cp -Rc "$MAIN/$d" "$d" && echo "$key: copied git-ignored $d"
  done
  for f in "$MAIN"/.env "$MAIN"/.env.local "$MAIN"/.env.*.local; do
    [ -f "$f" ] && ! git -C "$MAIN" ls-files --error-unmatch "$f" >/dev/null 2>&1 && echo "$key: not copied: $(basename "$f") (local settings)"
  done
  if [ -f bin/console ] && [ -f phpstan.neon ]; then
    php bin/console cache:warmup --env=dev -q >> "$log" 2>&1; echo "$key: dev cache warmup exit=$?"
  fi
  # some projects rewrite a tracked file at every start (Symfony: config/reference.php); git ignores it in this worktree from now on
  if [ -n "$clean" ] && [ -n "$(git diff --name-only)" ]; then
    echo "$key: rewritten by the project itself, kept out of the commit: $(git diff --name-only | tr '\n' ' ')"
    git diff --name-only -z > "$log.gen"; git checkout -q -- .; xargs -0 git update-index --skip-worktree < "$log.gen"; rm -f "$log.gen"
  fi
  [ -z "$(git status --short)" ] || echo "$key: worktree has changes: $(git status --short | head -5 | tr '\n' ';')"
}
if [ ${#ready[@]} -gt 0 ]; then
  deps "${ready[0]}" "$MAIN" || rc=1            # the first one downloads what is missing
  pids=(); for wt in "${ready[@]:1}"; do deps "$wt" "${ready[0]}" & pids+=($!); done   # the others copy it
  for p in "${pids[@]}"; do wait "$p" || rc=1; done
fi
[ "$before" = "$(hash_hooks)" ] || { echo "WARNING: git hooks in $hooks changed during setup"; rc=1; }
echo "setup exit=$rc"; exit $rc
