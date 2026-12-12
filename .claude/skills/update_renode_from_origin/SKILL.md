---
name: update_renode_from_origin
description: Update the renode fork (oggi82/renode) and its forked src/Infrastructure submodule to the upstream renode/renode and renode/renode-infrastructure master - merge upstream into the fork in a worktree, build, run the XMC4500 robot suite, fast-forward master (no force push). Use when asked to sync, update or rebase renode with upstream/origin, or to refresh master from upstream.
---

# Update renode (and its Infrastructure fork) from upstream

Repos and remotes (check with `git remote -v`):

| Repo | `origin` (fork, push target) | `upstream` (source) |
|---|---|---|
| `~/src/renode` | `oggi82/renode` | `renode/renode` |
| `src/Infrastructure` (submodule) | `oggi82/renode-infrastructure` | `renode/renode-infrastructure` |

Other submodules (`lib/*`, `src/UI`, `tools/*`) are **not** forks: they are only moved to the pins upstream records.

**Decisions fixed in the interview - follow them:**
- Scope: renode **and** the Infrastructure fork.
- Method: **merge** `upstream/master` into the fork's master, never rebase. History is never rewritten, so master only moves forward and **no push ever needs `--force`**. Conflicts are resolved once per sync.
- Branches: sync branch `sync-master`, created fresh from `master` in a `git worktree`. If a local `sync-master` already exists, stop and ask.
- Build: `./build.sh` **without** `--skip-fetch`, with `-- -p:SignAssembly=false` (see Pitfalls).
- Tests: the XMC4500 suite (`scripts/xmc4500/test.sh all`) against the samples folder. If `XMC_EXAMPLES_DIR` is unset or the folder does not exist, **ask the user for the samples folder** (do not guess).
- Master: fast-forward it to `sync-master` (`git merge --ff-only`). **Never force push**; a rejected push means stop and report.
- Pushes: **pause before every push** and show the exact commands; only push when the user confirms.
- At the end: remove the worktrees this skill created.

Work from the renode repo root unless a step says otherwise. Never run bare `git stash`.

## 0. Pre-flight

1. `git status` in the main checkout and in `src/Infrastructure` must be clean, apart from the build artefacts in the submodules below. If not, stop and report.
2. Make sure `oggi82` is the GitHub account and HTTPS works: `gh auth status`. **SSH to GitHub is not set up on this machine**: use the HTTPS URLs for `origin` pushes/fetches (`https://github.com/oggi82/renode.git`, `https://github.com/oggi82/renode-infrastructure.git`) and `https://github.com/renode/renode.git` for upstream.
3. Fetch without recursing into submodules:
   `git fetch upstream --no-recurse-submodules`, `git fetch origin --no-recurse-submodules` (if it fails, fetch over HTTPS as above).
4. Check the samples folder and venv exist (see step 6). Ask for the samples folder now if needed, not at the end.
5. In both repos, `master` must equal `origin/master` (`git rev-parse master origin/master`). If local master is behind, fast-forward it; if it is ahead or diverged, stop and ask. This guarantees the final push is a fast-forward.

## 1. Infrastructure first

```
cd src/Infrastructure
git fetch https://github.com/renode/renode-infrastructure.git master   # FETCH_HEAD is per worktree; keep the SHA
UP=<sha of upstream master>                                     # git rev-parse FETCH_HEAD right after fetching
git worktree add -b sync-master .claude/worktrees/sync-master-infra master
cd .claude/worktrees/sync-master-infra
git merge --no-ff $UP -m "Merge upstream renode-infrastructure master"
```

Do not use `FETCH_HEAD` inside a worktree; use the SHA. Resolve conflicts by hand (`git add`, `git commit`). Note the new Infrastructure tip (`git rev-parse HEAD`).

## 2. Renode merge in a worktree

```
cd <renode root>
git worktree add -b sync-master .claude/worktrees/sync-master master
cd .claude/worktrees/sync-master
git merge --no-ff --no-commit upstream/master
bash .claude/skills/update_renode_from_origin/resolve_merge.sh "$PWD" <infra sha>
```

`resolve_merge.sh` stages the `src/Infrastructure` pin (the merged Infrastructure tip from step 1) and lists every other conflict (exit 2). Resolve those by hand: read the hunk, keep the fork's additions **and** upstream's changes, `git add <file>`. Typical files: `tests/tests.yaml` (keep the fork's `tests/...` registrations), `platforms/cpus/xmc4500.repl`, `.gitignore`. Do not resolve by deleting conflict markers blindly: that once duplicated hunks in `xmc4500.repl`.

Before committing:
1. Pins: for `src/UI`, `tools/dts2repl`, `tools/models_analyzer` use upstream's pins (`git ls-tree upstream/master -- <path>`, set with `git update-index --cacheinfo 160000,<sha>,<path>`). Check `git diff --cached master -- src/Infrastructure` shows the infra sha.
2. **Verify fork-owned files**: for every file in `git diff --name-only $(git merge-base master upstream/master) master` that upstream does not have (`git cat-file -e upstream/master:<path>` fails), `git diff --cached master -- <path>` must be empty.
3. Commit the merge: `git commit -m "Merge upstream renode master"` (+ attribution, see below).

## 3. Infrastructure into the renode worktree

```
cd .claude/worktrees/sync-master
git submodule update --init --recursive        # nested tlib and lib/* get checked out
cd src/Infrastructure
git fetch <main .git/modules/src/Infrastructure path> sync-master   # the merged objects live in the main module store
git checkout --detach <infra sha>
```

Without the last fetch the submodule can't find the merged commit (each worktree has its own module store).

## 4. Build

```
cd .claude/worktrees/sync-master
./build.sh -- -p:SignAssembly=false > $JOB_TMP/build.log 2>&1
grep -E " error |Error\(s\)|Build succeeded|Build FAILED" $JOB_TMP/build.log
```

- Expect `Build succeeded.` and `0 Error(s)`. **build.sh's exit code is not reliable** (a failed build exited 0): read the log.
- Use a log in a job temp directory, not `/tmp`.
- The first build may spend minutes in parallel tlib compiles; run it in the background and poll.

## 5. Pitfalls we hit

- `--skip-fetch` skips `fetch_libraries.sh`, so the Windows WPF resources are missing and the build fails in `Xwt.WPF`. Do not use it for this flow.
- `Xwt` strong-name signing fails on Fedora with `OpenSslCryptographicException: invalid digest` (system crypto policy rejects SHA-1). That's why `-- -p:SignAssembly=false` is passed. It is a host workaround, not a code change; mention it in the report.
- An empty `lib/termsharp/xwt` or `src/Emulator/Cores/tlib` looks like "missing headers" (e.g. `tlib/callbacks.c: No such file`). Run `git submodule update --init --recursive`.
- `commit-graph is likely corrupt`: run git with `-c core.commitGraph=false` for that command. Do not delete the cache.
- Inside a worktree session, git commands that `cd` to the main checkout are refused by the guard: run them from the worktree path.

## 6. XMC4500 test suite

Preconditions:
- `XMC_EXAMPLES_DIR` points at the CMake samples folder with `build.sh` (default in the interview: ask, then use). If the folder doesn't exist, ask the user for it.
- The venv exists: `python3 -m venv ~/.venvs/renode-xmc && ~/.venvs/renode-xmc/bin/pip install -r tests/requirements.txt`.

```
XMC_EXAMPLES_DIR=<samples> scripts/xmc4500/test.sh all > $JOB_TMP/robot-all.log 2>&1
```

Run it in the background. It takes roughly 15–20 minutes. Poll `grep -E 'Suite .* (finished|failed)'` and `pgrep -f run_tests.py`. The RTC alarm test is slow (about 60 virtual seconds).

Known failure modes:
- Hard-coded RAM addresses in robot files break after a rebuild. Use `sysbus GetSymbolAddress "<name>"` (as `dma-fce.robot` and `rtos-misc.robot` do).
- `platform.robot` fails with "unexpected/duplicate peripheral" in `xmc4500.repl`: the merge resolution of the repl is wrong; compare with `git show master:platforms/cpus/xmc4500.repl` (step 2).

Report: per suite pass/fail counts, the failing test names with the first error line, and the skipped tests (expected: HIB_IO routing, USB).

If a test fails because of the merge, fix it on `sync-master` (in the worktree) and commit. If it fails for another reason, report it and do not change the test.

## 7. Commits

Commit on `sync-master` in the worktree, submodule first, then the renode repo. Use the attribution line from this session's instructions (`Co-Authored-By: ...`) and stage files explicitly (`git add <paths>`, never `-A`; `tools/*`, `src/UI`, `ws-api/ts` show dirty build artefacts and must not be committed).

## 8. Master - pause for confirmation before any push

Do the local work, then **stop and show** the user:

1. Fast-forward master locally (`git status` must be clean):
   - `git -C src/Infrastructure merge --ff-only sync-master`
   - `git merge --ff-only sync-master`, then `git submodule update --init --recursive`.
   If `--ff-only` refuses, master moved since step 0: stop and report. Do not reset.
2. Check both pushes are fast-forwards: `git merge-base --is-ancestor origin/master master` in both repos.
3. Pushes, to be confirmed by the user. Infrastructure **before** renode, so the pinned commit resolves on GitHub:
   - `git -C src/Infrastructure push https://github.com/oggi82/renode-infrastructure.git master`
   - `git push https://github.com/oggi82/renode.git master`
   **Never** use `--force` or `--force-with-lease`. A rejected push (non-fast-forward) means someone pushed in between: stop and report.

Show the old and new SHAs of every ref that will move.

## 9. Cleanup

After master is updated locally (and after pushes, if the user confirmed them):
- `git worktree remove .claude/worktrees/sync-master` in the renode repo and `git worktree remove .claude/worktrees/sync-master-infra` in `src/Infrastructure`, then `git worktree prune`.
- Delete the local `sync-master` branch in both repos (`git branch -d sync-master`; `-d` refuses if it is not merged into master). The next run creates it fresh.
- Remove only worktrees this skill created; check each one is clean before removing it.

## 10. Report

Give a short report: SHAs of renode and Infrastructure master and sync-master, the test summary, the build status, what was pushed, what is waiting for confirmation, and any repo state left behind.
