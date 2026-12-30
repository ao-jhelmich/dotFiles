#!/bin/bash
# usage, inside the repository: status.sh <ID>...     one snapshot: agents, reports, proof, commits, machine load
. "$(dirname "$0")/lib.sh"
date +%H:%M:%S; keys=$(IFS='|'; echo "$*")
hc ls --table | grep -iE "(^| )($keys)(-(dev|qa|rev)(-[0-9]+)?)?( |/|$)" || echo "no agents running for: $*"   # -i: agent names are lower case
for key in "$@"; do
  crew_paths "$key" || continue; [ -n "$WT" ] || { echo "$key: no worktree"; continue; }
  reports=$(cd "$STATE" && for f in dev qa review proof/PROOF PR; do [ -f $f.md ] && printf '%s@%s ' "$f" "$(stat -f %Sm -t %H:%M $f.md)"; done)
  pushed=$(git -C "$WT" rev-parse -q --verify --short=9 "refs/remotes/origin/$BRANCH" || echo no)
  echo "$key: commits=$(git -C "$WT" rev-list --count "$BASE"..HEAD) changed=$(git -C "$WT" status --short | wc -l | tr -d ' ') pushed=$pushed reports: $reports"
done
uptime | sed 's/.*load/load/'
