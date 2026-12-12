#!/bin/bash
# Resolve the expected conflicts of `git merge upstream/master` in the renode fork (used by update_renode_from_origin).
#  - src/Infrastructure gitlink: stage the merged Infrastructure commit (2nd argument)
#  - anything else: list it and exit 2 for manual handling (keep-both once corrupted xmc4500.repl and lost tests.yaml entries)
# usage: resolve_merge.sh <worktree-dir> <infrastructure-sha>
cd "$1" || exit 1
[ -n "$2" ] || { echo "usage: $0 <worktree-dir> <infrastructure-sha>"; exit 1; }
git rev-parse -q --verify MERGE_HEAD >/dev/null || { echo "no merge in progress"; exit 0; }
git update-index --cacheinfo "160000,$2,src/Infrastructure"
OTHER=$(git diff --name-only --diff-filter=U | grep -v -x 'src/Infrastructure')
if [ -n "$OTHER" ]; then
  echo "MANUAL CONFLICT in:"; echo "$OTHER"
  exit 2
fi
echo "merge ready to commit"
