#!/bin/bash
# The functional tester's own copies of the code: the reviewers read the workdir at the same time, and the user's checkout stays untouched.
#   create  <RUN> <base> <head|worktree>   inside the repository; <RUN>/new = the change, <RUN>/old = the code it started from
#   install <RUN> [php version]            the packages of the lock file, in both copies
#   offline <command...>                   from inside <RUN>: run it with only this machine reachable, and there only what this run started itself:
#                                          no live host, and not the databases and other services that the user has running (<RUN>/test/ports-closed)
#   remove  <RUN>                          containers, networks and copies of this run; <RUN>/test (cases, harness, logs) stays
CREW=$HOME/.claude/skills/top-crew/scripts; . "$CREW/lib.sh" || exit 1
cmd=$1; shift
[ "$cmd" = offline ] || { RUN=$(cd "$1" 2>/dev/null && pwd) && [[ $RUN == */reviews/?* ]] || { echo "not a review run directory: '$1'"; exit 1; }; }

export_tree() { # <commit or tree> <dir>: plain files without .git, so nothing in there can change the repository or its hooks
  local index=$RUN/export.index rc; rm -rf "$2"; mkdir -p "$2"
  GIT_INDEX_FILE=$index git read-tree "$1" && GIT_INDEX_FILE=$index git checkout-index -a -f --prefix="$2/"; rc=$?
  rm -f "$index"; return $rc
}

case $cmd in
create)
  crew_repo && cd "$(git rev-parse --show-toplevel)" || exit 1
  head=$3; [ "$3" = worktree ] && head=HEAD
  old=$(git merge-base "$2" "$head") || { echo "no common commit of '$2' and '$head'"; exit 1; }
  new=$head
  if [ "$3" = worktree ]; then # uncommitted work, untracked files included, through an index of our own
    cp "$(git rev-parse --path-format=absolute --git-path index)" "$RUN/work.index"
    new=$(export GIT_INDEX_FILE=$RUN/work.index; git add -A && git write-tree) || exit 1; rm -f "$RUN/work.index"
  fi
  mkdir -p "$RUN/test/logs"; echo "$MAIN" > "$RUN/test/main"
  { printf '%s\n' 1433 3306 5432 5672 6379 9092 9200 11211 27017 33060; lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk 'NR>1{n=split($9,a,":"); print a[n]}'; } | grep -E '^[0-9]+$' | sort -un > "$RUN/test/ports-closed"
  export_tree "$new" "$RUN/new" && export_tree "$old" "$RUN/old" || { echo "copying failed"; exit 1; }
  echo "new: $3 ($(git rev-parse --short=9 "$new")), old: $(git rev-parse --short=9 "$old")"
  ;;
install)
  MAIN=$(cat "$RUN/test/main") || exit 1; rc=0
  for d in new old; do
    cd "$RUN/$d" || exit 1; log=$RUN/test/logs/install-$d.log
    if [ -n "$2" ]; then
      [ -x "/opt/homebrew/opt/php@$2/bin/php" ] || { echo "PHP $2 is not installed here"; exit 1; }
      PATH="/opt/homebrew/opt/php@$2/bin:$PATH"
    else crew_php "$PWD"; fi
    from=$MAIN; [ $d = old ] && from=$RUN/new
    [ ! -f composer.lock ] || [ -d vendor ] || [ ! -d "$from/vendor" ] || cp -Rc "$from/vendor" vendor
    crew_install > "$log" 2>&1; got=$?
    if [ $got != 0 ] && [ -f composer.lock ] && grep -q 'ignore-platform-req=ext-' "$log"; then # same versions, but this machine lacks an extension
      echo "$d: PHP extension missing here, code that uses it cannot run: $(grep -oE 'ignore-platform-req=ext-[a-z0-9_]+' "$log" | cut -d= -f2 | sort -u | tr '\n' ' ')"
      composer install --no-scripts --no-interaction --no-progress --ignore-platform-req='ext-*' >> "$log" 2>&1; got=$?
    fi
    case $got in
      0) echo "$d: packages installed from the lock file";;
      3) echo "$d: NO PACKAGES INSTALLED, no lock file known here: do it as the project's own documentation says";;
      *) echo "$d: installing the packages FAILED, see $log"; rc=1;;
    esac
    [ ! -f composer.lock ] || echo "$d: $(php "$CREW/lockcheck.php" | tail -1), php $(php -r 'echo PHP_VERSION;') ($(command -v php))"
    [ ! -f composer.lock ] || [ ! -f package.json ] || echo "$d: JavaScript packages not installed, do that when the change touches the frontend"
    for a in public/build public/bundles translations; do # git-ignored, but pages and tests use them
      [ -d "$MAIN/$a" ] && [ ! -e "$a" ] && mkdir -p "$(dirname "$a")" && cp -Rc "$MAIN/$a" "$a" && echo "$d: copied git-ignored $a from the user's checkout"
    done
  done
  exit $rc
  ;;
offline)
  command -v sandbox-exec > /dev/null || { echo "no sandbox-exec here, so not started: use a container without network"; exit 1; }
  run=$(pwd -P); until [ -f "$run/test/ports-closed" ] || [ "$run" = / ]; do run=$(dirname "$run"); done
  [ "$run" != / ] || { echo "not started: run this from inside the review run directory"; exit 1; }
  closed=$(sed 's/.*/(remote ip "localhost:&")/' "$run/test/ports-closed" | tr '\n' ' ')
  exec sandbox-exec -p "(version 1)(allow default)(deny network-outbound)(allow network-outbound (remote ip \"localhost:*\") (remote unix-socket (path-literal \"/private/var/run/mDNSResponder\")) (remote unix-socket (subpath \"$run\")))(deny network-outbound $closed)" "$@"
  ;;
remove)
  label=top-review=$(basename "$RUN")
  if command -v docker > /dev/null; then
    docker ps -aq --filter "label=$label" 2>/dev/null | xargs docker rm -fv > /dev/null
    docker network ls -q --filter "label=$label" 2>/dev/null | xargs docker network rm > /dev/null
  fi
  left=$(lsof -a -u "$(id -u)" -d cwd -Fpcn 2>/dev/null | awk -v r="$RUN/" '/^p/{p=substr($0,2)} /^c/{c=substr($0,2)} /^n/{n=substr($0,2) "/"; if (index(n, r "new/")==1 || index(n, r "old/")==1 || index(n, r "test/")==1) print "  " p " " c " in " substr($0,2)}')
  [ -z "$left" ] || printf 'still running in this run directory:\n%s\n' "$left"
  rm -rf "$RUN/new" "$RUN/old"; echo "removed the copies, kept $RUN/test"
  ;;
*) sed -n 2,8p "$0"; exit 1;;
esac
