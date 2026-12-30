#!/usr/bin/env bash
# Run in a consumer shell which imports asset-storage.default.
set -euo pipefail
mkdir -p .cache
repo=$(mktemp -d "$PWD/.cache/storage-test.XXXXXX")
trap 'rm -rf "$repo"' EXIT
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
cd "$repo"
git init -q
git config user.name Tester
git config user.email test@example.org
git config core.hooksPath custom
if setup-repository; then exit 1; fi
test "$(git config core.hooksPath)" = custom
git config --unset core.hooksPath
setup-repository
setup-repository
echo '*.txt whitespace=-blank-at-eol' > .gitattributes
storage-sync
storage-sync
grep -qxF '*.txt whitespace=-blank-at-eol' .gitattributes
echo plain > 'a file.txt'
mkdir -p assets
if [ "$(git check-attr filter -- tiny.PNG)" != "tiny.PNG: filter: lfs" ]; then
  echo misplaced > tiny.PNG
  if git add tiny.PNG; then exit 1; fi
fi
echo tiny > assets/tiny.PNG
git add .gitattributes 'a file.txt' assets/tiny.PNG
git show ':a file.txt' | grep -qx plain
git show :assets/tiny.PNG | grep '^oid sha256:'
git commit -qm valid
assets-check
echo changed >> assets/tiny.PNG
if assets-check; then exit 1; fi
printf 'binary\0' > binary.txt
if git add binary.txt; then exit 1; fi
bad=$(git hash-object -w --no-filters binary.txt)
mv binary.txt unstaged
git update-index --add --cacheinfo "100644,$bad,binary.txt"
if git commit -qm bad; then exit 1; fi
git commit -qm bypass --no-verify
git update-index --force-remove binary.txt
git commit -qm removed
check-storage
if storage-history; then exit 1; fi
if printf 'HEAD %s refs/heads/main %040d\n' "$(git rev-parse HEAD)" 0 |
   .git/hooks/pre-push hf nowhere; then exit 1; fi
