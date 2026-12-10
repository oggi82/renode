#!/bin/bash
# Auto-resolve conflicts during a linear rebase of the fork onto upstream (used by update_renode_from_origin).
#  - submodule pointer conflicts: take the replayed commit's pointer (the real pins are set at the end)
#  - additive files (.gitignore, platforms/cpus/xmc4500.repl): keep both sides
#  - tests/tests.yaml: take the upstream side; re-add the fork's entries once after the rebase
# Anything else stops the script (exit 2) for manual handling. Review every file it touched afterwards:
# keep-both can interleave hunks and corrupt a file (see SKILL.md).
# usage: resolve_rebase.sh <worktree-dir>
cd "$1" || exit 1
for i in $(seq 1 300); do
  if [ ! -d "$(git rev-parse --git-path rebase-merge)" ] && [ ! -d "$(git rev-parse --git-path rebase-apply)" ]; then
    echo "rebase finished"; exit 0
  fi
  U=$(git diff --name-only --diff-filter=U)
  OTHER=$(printf '%s\n' "$U" | grep -v -x -e 'src/Infrastructure' -e '\.gitignore' -e 'platforms/cpus/xmc4500.repl' -e 'tests/tests.yaml' | grep -v '^$')
  if [ -n "$OTHER" ]; then
    echo "MANUAL CONFLICT in:"; echo "$OTHER"
    echo "commit: $(git log -1 --format='%h %s' REBASE_HEAD)"
    exit 2
  fi
  for f in $U; do
    case "$f" in
      src/Infrastructure)
        SHA=$(git rev-parse REBASE_HEAD:src/Infrastructure)
        git update-index --cacheinfo "160000,$SHA,src/Infrastructure" ;;
      .gitignore|platforms/cpus/xmc4500.repl)
        sed -i '/^<<<<<<< /d;/^=======$/d;/^>>>>>>> /d' "$f"
        git add "$f" ;;
      tests/tests.yaml)
        git checkout --ours -- tests/tests.yaml
        git add tests/tests.yaml ;;
    esac
  done
  GIT_EDITOR=true git rebase --continue >/dev/null 2>&1 || true
done
echo "gave up after 300 iterations"; exit 3
