---
name: update_renode_from_origin
description: Update the renode fork (oggi82/renode) and its forked src/Infrastructure submodule to the upstream renode/renode and renode/renode-infrastructure master - rebase the fork's commits onto upstream in a worktree, build, run the XMC4500 robot suite, reset master to the synced branch. Use when asked to sync, update or rebase renode with upstream/origin, or to refresh master from upstream.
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
- Branches: sync branch `sync-master`, backup branch `backup/master-before-upstream-sync`. Use a `git worktree` for the rebase.
- Build: `./build.sh` **without** `--skip-fetch`, with `-- -p:SignAssembly=false` (see Pitfalls).
- Tests: the XMC4500 suite (`scripts/xmc4500/test.sh all`) against the samples folder. If `XMC_EXAMPLES_DIR` is unset or the folder does not exist, **ask the user for the samples folder** (do not guess).
- Master: back it up, then point it at the rebased `sync-master` (reset). **Ask before any force push.**
- Pushes: **pause before every push** and show the exact commands; only push when the user confirms.
- At the end: remove the worktrees this skill created.

Work from the renode repo root unless a step says otherwise. Never run bare `git stash`.

## 0. Pre-flight

1. `git status` in the main checkout and in `src/Infrastructure` must be clean, apart from the build artefacts in the submodules below. If not, stop and report.
2. Make sure `oggi82` is the GitHub account and HTTPS works: `gh auth status`. **SSH to GitHub is not set up on this machine**: use the HTTPS URLs for `origin` pushes/fetches (`https://github.com/oggi82/renode.git`, `https://github.com/oggi82/renode-infrastructure.git`) and `https://github.com/renode/renode.git` for upstream.
3. Fetch without recursing into submodules:
   `git fetch upstream --no-recurse-submodules`, `git fetch origin --no-recurse-submodules` (if it fails, fetch over HTTPS as above).
4. Check the samples folder and venv exist (see step 6). Ask for the samples folder now if needed, not at the end.

## 1. Infrastructure first

The Infrastructure pin in the fork's `master` tells you which upstream commit the fork is built on. Use the merge base, not the pin, as the rebase base.

```
cd src/Infrastructure
git fetch https://github.com/renode/renode-infrastructure.git master   # FETCH_HEAD is per worktree; keep the SHA
UP=<sha of upstream master>                                     # git rev-parse FETCH_HEAD right after fetching
git worktree add -b sync-master .claude/worktrees/sync-master-rebase master
cd .claude/worktrees/sync-master-rebase
MB=$(git merge-base HEAD $UP)
git rebase --rebase-merges --onto $UP $MB                        # worked cleanly last time (68 commits)
```

Do not use `FETCH_HEAD` inside a worktree; use the SHA. Note the new Infrastructure tip (`git rev-parse HEAD`).

## 2. Renode rebase in a worktree

```
cd <renode root>
git worktree add -b sync-master .claude/worktrees/sync-master master
cd .claude/worktrees/sync-master
git merge-base HEAD upstream/master            # MB
git rebase --onto upstream/master $MB          # linear, NOT --rebase-merges
bash .claude/skills/update_renode_from_origin/resolve_rebase.sh "$PWD"
```

Why linear: replaying upstream merge commits produces conflicts that linear replay avoids.

`resolve_rebase.sh` resolves three kinds of conflict automatically and stops on anything else (exit 2). Per file it does:
- `src/Infrastructure` (gitlink): takes the replayed commit's pointer, fixed at the end.
- `.gitignore`, `platforms/cpus/xmc4500.repl`: **keeps both sides** by deleting the markers. This is only correct for purely additive blocks. Last time, interleaved hunks in `xmc4500.repl` came out duplicated and split, which broke the platform. **Check these files afterwards**: `git diff <master> HEAD -- <file>` must contain only what the fork changed.
- `tests/tests.yaml`: takes upstream's side. The fork's test registrations are then **lost** and must be re-added once at the end (diff `git show master:tests/tests.yaml` against HEAD and insert the missing `tests/...` lines in the same place).

Handle a manual conflict yourself: read the hunk, decide, `git add`, then `git rebase --continue`.

At the end of the rebase:
1. Set pins: `git update-index --cacheinfo 160000,<infra sha>,src/Infrastructure` (the rebased Infrastructure tip from step 1), and for `src/UI`, `tools/dts2repl`, `tools/models_analyzer` use upstream's pins (`git ls-tree upstream/master -- <path>`).
2. Restore `tests/tests.yaml` entries as above, then commit: `XMC4500: Restore test registrations and point Infrastructure at the rebased fork` (+ attribution, see below).
3. **Verify fork-owned files**: for every file in `git diff --name-only <MB> master` that upstream does not have (`git cat-file -e upstream/master:<path>` fails), `git diff master HEAD -- <path>` must be empty. Restore from `master` where it isn't. Also check `git diff --summary` for mode changes.

## 3. Infrastructure into the renode worktree

```
cd .claude/worktrees/sync-master
git submodule update --init --recursive        # nested tlib and lib/* get checked out
cd src/Infrastructure
git fetch <main .git/modules/src/Infrastructure path> sync-master   # the rebased objects live in the main module store
git checkout --detach <infra sha>
```

Without the last fetch the submodule can't find the rebased commit (each worktree has its own module store).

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
- `platform.robot` fails with "unexpected/duplicate peripheral" in `xmc4500.repl`: the repl got corrupted in the rebase; restore from master (step 2).

Report: per suite pass/fail counts, the failing test names with the first error line, and the skipped tests (expected: HIB_IO routing, USB).

If a test fails because of the rebase, fix it on `sync-master` (in the worktree) and commit. If it fails for another reason, report it and do not change the test.

## 7. Commits

Commit on `sync-master` in the worktree, submodule first, then the renode repo. Use the attribution line from this session's instructions (`Co-Authored-By: ...`) and stage files explicitly (`git add <paths>`, never `-A`; `tools/*`, `src/UI`, `ws-api/ts` show dirty build artefacts and must not be committed).

## 8. Master - pause for confirmation before any push

Do the local work, then **stop and show** the user:

1. Backup (local, safe): `git branch backup/master-before-upstream-sync master` (if the name already exists, stop and ask; do not overwrite).
2. In the main checkout (`git status` must be clean): `git reset --hard sync-master`, then `git submodule update --init --recursive`.
   Merging instead of resetting does not work: the histories diverged too far and the submodule pins conflict.
3. Pushes, to be confirmed by the user:
   - `git -C src/Infrastructure push https://github.com/oggi82/renode-infrastructure.git sync-master:refs/heads/sync-master`
   - `git push https://github.com/oggi82/renode.git sync-master:refs/heads/sync-master`
   - Master on both repos. This is a **force push**: ask explicitly. Use `--force-with-lease=master:<old sha>` with the remote's current SHA, e.g. `git push --force-with-lease=master:<old> <url> <new>:refs/heads/master`.
   Push the Infrastructure branch/master **before** renode's, so the pinned commit resolves on GitHub.

Show the old and new SHAs of every ref that will move.

## 9. Cleanup

After master is updated locally (and after pushes, if the user confirmed them):
- `git worktree remove .claude/worktrees/sync-master` in the renode repo and `git worktree remove .claude/worktrees/sync-master-rebase` in `src/Infrastructure`, then `git worktree prune`.
- Keep the `sync-master` branch and the backup branch.
- Remove only worktrees this skill created; check each one is clean before removing it.

## 10. Report

Give a short report: SHAs of renode and Infrastructure master and sync-master, the test summary, the build status, what was pushed, what is waiting for confirmation, and any repo state left behind.
