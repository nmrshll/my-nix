#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/.cache"
repo=$(mktemp -d "$root/.cache/gstrip.XXXXXX")
trap 'rm -rf "$repo"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
cd "$repo"
run() { python3 "$root/modules/gstrip.py" "$@"; }
git init -q -b main
git config user.name Tester
git config user.email test@example.org
echo root > file
git add file
git commit -qm root -m "Co-Authored-By: Claude Opus <noreply@anthropic.com>"
base=$(git rev-parse HEAD)
if run; then exit 1; fi
if run 100; then exit 1; fi
if run --all --check; then exit 1; fi
test "$(git rev-parse HEAD)" = "$base"
git branch published
git branch --set-upstream-to=published main
git switch -qc feature
echo feature >> file
git commit -qam feature -m "Co-Authored-By: Human <human@example.org>" \
  -m $'🤖 Generated with Freebuff\nCo-Authored-By: Freebuff <noreply@freebuff.com>'
feature=$(git rev-parse HEAD)
git switch -q main
git commit --allow-empty -qm main -m "🤖 Generated with Codebuff"
git merge -q --no-ff feature -m merge
old=$(git rev-parse HEAD)
tree=$(git rev-parse HEAD^{tree})
echo staged >> file
git add file
echo unstaged >> file
index=$(git write-tree)
run --check > report
grep -q '^3 matching' report
grep -q '^2 unpushed' report
test "$(git rev-parse HEAD)" = "$old"
test -z "$(git for-each-ref refs/gstrip)"
run
test "$(git rev-parse refs/gstrip/backups/$old)" = "$old"
test "$(git rev-parse HEAD^^)" = "$base"
test "$(git rev-parse HEAD^2^)" = "$base"
test "$(git log -1 --format=%B HEAD^2)" = $'feature\n\nCo-Authored-By: Human <human@example.org>'
run --check | grep '^1 matching'
run --all
run --check | grep '^0 matching'
test "$(git rev-list --count HEAD)" = 4
test "$(git rev-list --count --merges HEAD)" = 1
test "$(git rev-parse HEAD^^)" != "$base"
test "$(git rev-parse feature)" = "$feature"
test "$(git rev-parse published)" = "$base"
test "$(git rev-parse HEAD^{tree})" = "$tree"
test "$(git write-tree)" = "$index"
grep -q unstaged file
new=$(git rev-parse HEAD)
run --all
test "$(git rev-parse HEAD)" = "$new"
