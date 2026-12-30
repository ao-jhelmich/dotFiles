#!/bin/bash
# usage, inside the repository: check.sh <ID> [<name>=<command>...]     the checks of the whole project, at the same time
# Without commands it takes them from composer.json or package.json. Anything else (make, go, pytest): name=command, as the project's CI does it.
# Shows real failures before the commit, and fills the tool caches so that a pre-commit hook stays within its time limit.
# A check that fails is compared with the clean base branch: only errors that are not there count, and the old ones are named.
# exit 0: everything that exists passed, or has no new errors · 1: a check failed · 2: this repository has nothing to run
. "$(dirname "$0")/lib.sh"; HERE=$(cd "$(dirname "$0")" && pwd); crew_paths "$1" || exit 1; [ -n "$WT" ] || { echo "no worktree for $1"; exit 1; }; shift
cd "$WT" || exit 1; crew_php "$WT"; mkdir -p "$STATE/checks"; rm -f "$STATE/checks/passed" "$STATE/checks/known"; crew_tmp; export COMPOSER_PROCESS_TIMEOUT=0
code=$("$HERE/fingerprint.sh" "$WT")
[ ! -f composer.lock ] || php "$HERE/lockcheck.php" | tail -1 | tee "$STATE/checks/lock.log"
[ ! -f composer.lock ] || grep -q ': 0 of' "$STATE/checks/lock.log" || { echo "check exit=1"; exit 1; }
names=(); cmds=(); has() { [ -f "$1" ] && jq -e --arg s "$2" '.scripts[$s] // empty' "$1" > /dev/null; }
pick() { # <file> <runner> <name> <script>...: the first script that exists
  local f=$1 r=$2 n=$3 s; shift 3
  for s in "$@"; do has "$f" "$s" && { names+=("$n"); cmds+=("$r $s"); return; }; done; echo "$n: no script in $f, NOT RUN"
}
if [ $# -gt 0 ]; then for a in "$@"; do names+=("${a%%=*}"); cmds+=("${a#*=}"); done
elif [ -f composer.json ]; then
  pick composer.json composer phpstan phpstan; pick composer.json composer phpcs phpcs; pick composer.json composer phpunit phpunit-unit phpunit test
  [ ! -f package.json ] || echo "package.json: scripts NOT RUN, give them as name=command when the change touches the frontend"
elif [ -f package.json ]; then
  run="npm run -s"; [ ! -f pnpm-lock.yaml ] || run="pnpm run"; [ ! -f yarn.lock ] || run="yarn run"
  pick package.json "CI=true $run" lint lint; pick package.json "CI=true $run" types typecheck type-check; pick package.json "CI=true $run" test test:unit test
fi
errors() { # <dir> <check> <log> <command>: one line per error, without line numbers; fails when the run broke off, because then the list is not complete
  local d; d=$(cd "$1" && pwd -P) || return 1
  case $2 in
    phpstan) (cd "$d" && composer phpstan -- --error-format=raw --no-progress) > "$3" 2>/dev/null; [ $? -le 1 ] || return 1;;
    phpcs) (cd "$d" && composer phpcs -- --report=emacs) > "$3" 2>/dev/null; [ $? -le 2 ] || return 1;;
    *) [ -s "$3" ] || (cd "$d" && bash -c "$4") > "$3" 2>&1; sed $'s/\x1b\\[[0-9;]*m//g' "$3" | grep -qE '^ *(Tests:|OK )' || return 1;;
  esac
  sed $'s/\x1b\\[[0-9;]*m//g' "$3" | sed "s#$d/##g" | case $2 in
    phpstan|phpcs) sed -nE 's/^([^: ]+):[0-9?]+(:[0-9]+)?:/\1: /p';;
    *) sed -nE 's/^[0-9]+\) //p; s/^ *FAILED +(.*[^ ]) *$/\1/p';;
  esac | LC_ALL=C sort
}
compare() { # <check> <command>: succeeds when every error is on the base branch as well
  local s=$1 c=$STATE/checks n
  if [[ "$2" != "composer "* ]]; then # an output format this script does not know
    (cd "$base" && bash -c "$2") > "$c/$s.base.log" 2>&1 && echo "$s: passes on $BASE, so this change breaks it" || echo "$s: fails on $BASE as well, compare $s.log and $s.base.log yourself"
    return 1
  fi
  [ "$s" != phpunit ] || cp "$c/$s.log" "$c/$s.now.log"
  errors "$WT" "$s" "$c/$s.now.log" "$2" > "$c/$s.now" && [ -s "$c/$s.now" ] || { echo "$s: broke off or gave no list of errors, see $s.log"; return 1; }
  if [ ! -f "$c/$s.base-$sha" ]; then
    rm -f "$c/$s.base.log"; export TMPDIR=$TMPDIR/base; mkdir -p "$TMPDIR"
    errors "$base" "$s" "$c/$s.base.log" "$2" > "$c/$s.base" || { echo "$s: the run on $BASE broke off, no comparison possible"; return 1; }
    mv "$c/$s.base" "$c/$s.base-$sha"
  fi
  LC_ALL=C comm -23 "$c/$s.now" "$c/$s.base-$sha" > "$c/$s.new"; n=$(wc -l < "$c/$s.new" | tr -d ' ')
  echo "$s: $(wc -l < "$c/$s.now" | tr -d ' ') errors, $n new compared with $BASE" | tee -a "$c/known"
  [ "$n" = 0 ] || { head -10 "$c/$s.new" | cut -c1-220; return 1; }
}
[ ${#names[@]} -gt 0 ] || { echo "nothing to run: this is not a pass. Give the project's own checks as name=command. check exit=2"; exit 2; }
pids=(); red=()
for i in "${!names[@]}"; do
  ( t=$(date +%s); bash -c "${cmds[$i]}" > "$STATE/checks/${names[$i]}.log" 2>&1; r=$?; echo "${names[$i]}: exit=$r $(( $(date +%s) - t ))s (${cmds[$i]})"; exit $r ) & pids+=($!)
done
rc=0; for i in "${!pids[@]}"; do wait "${pids[$i]}" || red+=("$i"); done
if [ ${#red[@]} -gt 0 ]; then
  sha=$(git rev-parse --short=12 "$(git merge-base "$BASE" HEAD)"); base=$("$HERE/copy.sh" "$KEY" base --base 2>> "$STATE/checks/base-copy.log" | tail -1)
  [ -d "$base" ] || { echo "no copy of $BASE, see checks/base-copy.log"; echo "check exit=1"; exit 1; }
  pids=(); for i in "${red[@]}"; do compare "${names[$i]}" "${cmds[$i]}" & pids+=($!); done; for p in "${pids[@]}"; do wait "$p" || rc=1; done; rm -rf "$base"
fi
[ $rc = 0 ] && [ "$code" != "$("$HERE/fingerprint.sh" "$WT")" ] && { echo "the code changed during the check: run it again"; rc=1; }
[ $rc = 0 ] && echo "$code" > "$STATE/checks/passed" || echo "logs: $STATE/checks/"
echo "check exit=$rc"; exit $rc
