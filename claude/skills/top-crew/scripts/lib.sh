# shared by the top-crew scripts; source it, do not run it. Every script works on the repository of the current directory.
crew_repo() { # sets MAIN (the user's own checkout, also when called from a worktree) and REPO (its name)
  MAIN=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || { echo "run this from inside the repository"; return 1; }
  MAIN=${MAIN%/.git}; REPO=$(basename "$MAIN")
}
crew_base() { # <branch>: the sensible default, hotfix/ from the main branch and feature/ from develop when there is one
  local r=""
  [[ $1 == feature/* ]] && r=$(git -C "$MAIN" rev-parse -q --verify --abbrev-ref origin/develop 2>/dev/null)
  echo "${r:-$(git -C "$MAIN" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)}"
}
crew_paths() { # <ID>: sets KEY, STATE and, when there is a worktree, WT, BRANCH and BASE
  crew_repo || return 1; KEY=$1; STATE=$HOME/Sites/worktrees/$REPO/$KEY; WT=""; BRANCH=""; BASE=""; local b
  for b in hotfix feature; do
    [ -d "$HOME/.herdr/worktrees/$REPO/$b-$KEY" ] && { WT=$HOME/.herdr/worktrees/$REPO/$b-$KEY; BRANCH=$b/$KEY; }
  done
  [ -z "$WT" ] && return 0
  BASE=$(cat "$STATE/base" 2>/dev/null)
  [ -n "$BASE" ] || { echo "$KEY: no base branch known, $STATE/base is missing (setup.sh writes it)"; return 1; }
}
crew_php() { # <dir>: PHP project → puts the PHP version it asks for first in PATH
  [ -f "$1/composer.json" ] || return 0
  local v; v=$(jq -r '.config.platform.php // .require.php // ""' "$1/composer.json" | grep -oE '[0-9]+\.[0-9]+' | head -1)
  [ -n "$v" ] && [ -x "/opt/homebrew/opt/php@$v/bin/php" ] && export PATH="/opt/homebrew/opt/php@$v/bin:$PATH"
  return 0
}
crew_install() { # in the current directory: exactly what the lock file says; 3 = no lock file that is known here
  if [ -f composer.lock ]; then composer install --no-scripts --no-interaction --no-progress && composer dump-autoload -q --no-scripts
  elif [ -f package-lock.json ]; then npm ci --no-audit --no-fund
  elif [ -f pnpm-lock.yaml ]; then pnpm install --frozen-lockfile
  elif [ -f yarn.lock ]; then yarn install --frozen-lockfile
  else return 3; fi
}
crew_tmp() { # own temp dir per crew keeps tool caches per worktree; short, because GrumPHP makes a socket in it (103 characters at most)
  export TMPDIR=/tmp/top-crew-$KEY XDEBUG_MODE=off; mkdir -p -m 700 "$TMPDIR"
}
