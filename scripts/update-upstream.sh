#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash changes first."; exit 1; }
[[ $(git remote get-url upstream) == https://github.com/ghostty-org/ghostty.git ]]
tag=$(git ls-remote --refs --tags upstream | awk -F/ '$3 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ {print $3}' | sort -V | tail -1)
[[ -n "$tag" ]]
git fetch --no-tags upstream "refs/tags/$tag"
rev=$(git rev-parse FETCH_HEAD)
git diff HEAD "$rev" -- build.zig.zon | grep minimum_zig_version || true
if git merge-base --is-ancestor "$rev" HEAD; then echo "Already includes $tag"; exit 0; fi
branch="codex/sync-$tag-$(date +%Y%m%d%H%M%S)"
tree=$(mktemp -d /private/tmp/ghostty-sync.XXXXXXXX)
git worktree add -b "$branch" "$tree" HEAD
echo "$branch in $tree"
cd "$tree"
git merge --no-commit --no-ff "$rev" || { git diff --name-only --diff-filter=U; exit 1; }
scripts/test-ssh.sh
scripts/build-local.sh
echo "Verified $tag. Review and commit the merge in $tree."
