#!/bin/bash
# usage, inside the repository: copy.sh <ID> <name> [--old|--base]     prints the path of a fresh copy: <state>/copies/<name>
# --old: production code as on the base branch, tests as in the worktree. For reproducing the bug and for before.log.
# --base: everything as on the base branch, tests and packages too. check.sh uses it to tell old errors from new ones.
. "$(dirname "$0")/lib.sh"; crew_paths "$1" || exit 1; [ -n "$WT" ] || { echo "no worktree for $1"; exit 1; }
[[ "$2" =~ ^[a-z0-9-]+$ ]] || { echo "name: lower case letters, digits and dashes"; exit 1; }
to=$STATE/copies/$2; rm -rf "$to"; mkdir -p "$STATE/copies"; cp -Rc "$WT" "$to" || exit 1
rm -f "$to/.git"                                   # it points to the worktree: git commands here would change its index
rm -rf "$to/var/cache/test" "$to"/var/*.sqlite     # a stale test container gives wrong results
base=$(git -C "$WT" merge-base "$BASE" HEAD) || exit 1
if [ "$3" = --base ]; then
  git -C "$WT" ls-files -co --exclude-standard -z | (cd "$to" && xargs -0 rm -f)
  export GIT_INDEX_FILE=$to/.base-index; git -C "$WT" read-tree "$base" && git -C "$WT" checkout-index -a -f --prefix="$to/" || exit 1
  rm -f "$to/.base-index"; unset GIT_INDEX_FILE
  crew_php "$to"; cd "$to" || exit 1
  for l in composer.lock package-lock.json pnpm-lock.yaml yarn.lock; do
    [ ! -f $l ] || cmp -s $l "$WT/$l" || { crew_install >&2 || exit 1; break; }
  done
  [ ! -f bin/console ] || [ ! -f phpstan.neon ] || php bin/console cache:warmup --env=dev -q >&2
elif [ "$3" = --old ]; then
  { git -C "$WT" diff --name-only --no-renames "$base"; git -C "$WT" ls-files --others --exclude-standard; } | sort -u | grep -vE '^tests?/' | while IFS= read -r f; do
    if git -C "$WT" cat-file -e "$base:$f" 2>/dev/null; then mkdir -p "$to/$(dirname "$f")"; git -C "$WT" show "$base:$f" > "$to/$f"; echo "old: $f" >&2; else rm -f "$to/$f"; echo "absent in old: $f" >&2; fi
  done
fi
echo "$to"
