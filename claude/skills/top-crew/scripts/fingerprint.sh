#!/bin/bash
# usage: fingerprint.sh <worktree>
# Hash of the content of the whole worktree (git-ignored files excluded). Staging does not change it, and after a
# commit it equals the first 16 characters of the commit's tree.
cd "$1" || exit 1
tmp=$(mktemp -d) || exit 1; trap 'rm -rf "$tmp"' EXIT
cp "$(git rev-parse --path-format=absolute --git-path index)" "$tmp/index" || exit 1
export GIT_INDEX_FILE=$tmp/index
git add -A 2>/dev/null && git write-tree | cut -c1-16
