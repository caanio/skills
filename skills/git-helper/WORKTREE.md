# git-helper in a linked worktree

Spell every git-helper command this way for the whole run when Step 0 finds a linked worktree,
or once a harness refuses a git-helper command for its form.

**Restart rule.** A refusal for form at Step 5 comes after the block was cleared to run, and its earlier commands may already have changed the real index:
stop there, say which commands ran, and start again at Step 1 on the manual path in this form. Step 1 then shows the real index as those commands left it,
and the new block runs only on its own new go-ahead.

Every rule in `SKILL.md` still binds: the preview index, the diff and message scans, the judge, the binary check,
the `write-tree` comparison and the one go-ahead. Only the spelling changes, so the checks stay equivalent.

## What gets refused

⚠️ Claude Code's worktree-isolated sessions check each Bash call before it runs and refuse it when git's target
cannot be read from the command text alone. Refusals hit in recorded sessions, with the message's key phrase:

- git piped into another command (`git diff … | grep …`): "too complex to verify that it stays inside the worktree".
- `$(git …)` inside a git command: "names git more than once in a single command".
- `GIT_INDEX_FILE` under the shared `.git`, where `--git-path` points (`.git/worktrees/<name>/…`): "the shared checkout".
- `GIT_INDEX_FILE=$TMPDIR/…` and `-C "$(pwd)"`: "too complex to verify that it stays inside the worktree".
- `-C .`: "points git at a directory computed at runtime".
- `GIT_SSH_COMMAND=… git …`: "sets GIT_SSH_COMMAND, injecting git configuration".
- `git -c` with the keys `core.sshCommand` or `core.hooksPath`: "injecting configuration".
  The key decides: `-c core.quotepath=false` was accepted; treat any key not named here as untested.
- A command with a pipe whose text contains the letters `git` anywhere, even one that never runs git:
  a temp directory named `git-helper.*`, a grep pattern holding `github_pat_`.

Claude Code 2.1.355 (2026-12-22) still refuses the shared `.git` index and accepted the other forms above;
`core.hooksPath` was not retried. Use the forms below whatever the version.

Accepted: one git command per call with literal absolute paths, `GIT_INDEX_FILE` outside `.git` included;
`git ls-remote --exit-code --heads <remote> <ref>` and the `git config` lookups before it (2026-12-23);
`git pull --rebase --autostash`, the `HEAD...@{u}` / `@{u}...HEAD` diffs, `git rev-parse 'stash@{0}'`
and `git stash list --format='%gd %H %gs'`, as `SKILL.md` writes them;
`git commit -m "$(cat <<'EOF' … EOF)"`, its message mentioning git included; a quoted heredoc writing a file;
a pipe of non-git commands over files whose path and pattern hold no `git`;
`bash <skill dir>/scan.sh … ; echo "exit: $?"`, its path holding `git`, with no pipe.

## The forms

**Lookups, once per run.** Run each as its own call and copy the printed path into every later command, character for character:

```bash
git rev-parse --show-toplevel
mktemp -d -t commit-preview.XXXXXX
```

Below, `<top>` is the first output and `<tmp>` the second; keep `git` out of `<tmp>`'s name.
The `XXXXXX` lets GNU `mktemp` accept the template [unconfirmed: not run on Linux];
BSD `mktemp` keeps the X's and appends its own suffix, which works the same.
`<tmp>/paths` and `<tmp>/unstage` replace Core Rule 1's `--git-path` locations,
and `-C <top>` replaces `-C "$(git rev-parse --show-toplevel)"`.
When `<top>` itself holds the letters `git` (a worktree named `git-helper-…`), every git command carrying `-C <top>`
can be refused as naming git twice. Unless `<top>` is a second repo (**A commit in a second repo** below), leave `-C <top>` out of every form below and run it from `<top>`.
Before running without `-C`, check that `pwd` prints `<top>`; a session elsewhere runs `cd <top>` as its own call before these forms,
since the path files' entries resolve from the working directory.
One `<tmp>` serves the whole run, a restart at Step 1 and every commit inside Step 6 included; **Run end** below removes it.
The held list and the loop file outlive the run, so they stay out of `<tmp>`: copy the path that
`git rev-parse --path-format=absolute --git-path held-edits.md` prints, a call of its own, into the commands that read and write the held list.

**Commands handed to the user.** Every git command a reply gives the user to run by hand (such as the two in Step 2's path check)
carries the literal `-C <top>`, a plain `git commit` and a `<top>` holding `git` included, and names files top-level-relative
(`git status -sb` prints them relative to the working directory):
the user's shell may stand in the main checkout or another repo, and no harness check applies there.

**Step 0.** Plain `git fetch` and plain `git ls-remote`, each with the tool call's own timeout (about 20 s) in place of `ConnectTimeout`;
the two `git config` lookups are calls of their own, their output copied into the `ls-remote`.
A fetch that times out is a failed fetch, so the upstream check still runs; an `ls-remote` that times out counts as an exit other than `0` or `2`.

**Step 2 preview.** One call per command, in order:

```bash
cat > <tmp>/paths <<'GIT_HELPER_END'
<path, one per line>
GIT_HELPER_END
GIT_INDEX_FILE=<tmp>/preview.index git read-tree HEAD   # no commits yet: git read-tree --empty
GIT_INDEX_FILE=<tmp>/preview.index git -C <top> --literal-pathspecs add --pathspec-from-file=<tmp>/paths
GIT_INDEX_FILE=<tmp>/preview.index git diff --cached --no-renames --no-relative --ignore-submodules=none --numstat --summary --output=<tmp>/numstat
GIT_INDEX_FILE=<tmp>/preview.index git -c core.quotepath=false diff --cached --no-relative --ignore-submodules=none --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ --output=<tmp>/preview.diff
GIT_INDEX_FILE=<tmp>/preview.index git write-tree
```

Show `<tmp>/numstat` for the binary check and the path check, and keep the tree hash for Step 5.
A git call that exits non-zero is a failed preview, as a `fatal:` line is in `SKILL.md`.

**Step 2 scan.** One call over the diff file the preview wrote; `<skill dir>` is the literal base directory shown when the skill loaded:

```bash
bash <skill dir>/scan.sh --file <tmp>/preview.diff --cleared-out <tmp>/cleared; echo "exit: $?"
```

Clean, the judge and the display follow `SKILL.md` Step 2; the `git diff --cached --output=…` call must also have exited 0.

**Step 4 message scan.** Two calls, as in `SKILL.md` Step 4:

```bash
cat > <tmp>/message <<'GIT_HELPER_END'
<the message, trailers included>
GIT_HELPER_END
bash <skill dir>/scan.sh --text --file <tmp>/message; echo "exit: $?"
```

**Step 4.** Read the draft's diff from `<tmp>/preview.diff`. Run the staged list's `git diff` as `SKILL.md` writes it,
a call of its own, with `-C <top>` only in a second repo: `--no-relative` keeps its paths top-level-relative from any directory. The block keeps its order and content,
with `<tmp>/unstage` and `<tmp>/paths` as the path files and `-C <top>` in both pathspec commands
(left out where **Lookups** above says so):

```bash
cat > <tmp>/unstage <<'GIT_HELPER_END'
SPEC.md
GIT_HELPER_END

git -C <top> --literal-pathspecs reset -q --pathspec-from-file=<tmp>/unstage

cat > <tmp>/paths <<'GIT_HELPER_END'
src/core/database.py
README.md
GIT_HELPER_END

git -C <top> --literal-pathspecs add --pathspec-from-file=<tmp>/paths

git write-tree

git commit -m "$(cat <<'EOF'
<message and trailers, as in SKILL.md>
EOF
)"
```

Staged list empty → leave out the unstage file and `reset`.
No commits yet and the list not empty → replace those two with `git read-tree --empty`.
In the draft, `<top>` and `<tmp>` appear as the literal paths the lookups printed.
Step 5 compares `git write-tree` with Step 2's hash exactly as `SKILL.md` says.

**Step 7 sync scan.** Two calls write the diff, then **Step 2 scan** above reads it:

```bash
rm -f <tmp>/preview.diff
git -c core.quotepath=false diff @{u}..HEAD --no-relative --ignore-submodules=none --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ --output=<tmp>/preview.diff
```

**A commit in a second repo.** `<top>` is that repo's root (`git -C <a folder in it> rev-parse --show-toplevel`), and every git command of the run carries `-C <top>`,
the ones written without it above included, even when `<top>` holds the letters `git`:
a `cd` out of the session's worktree does not last to the next call, so without `-C` a command runs in the session's own repo.
When the harness refuses `-C <top>` itself, no other form is left, so end the run in place of the restart rule:
say which commands ran, and that this commit needs a session opened in that repo.

**Run end.** The run ends when the user answers a draft or offer with a hold, a commit draft inside Step 6 excepted; after a push that succeeded or failed,
except one `SKILL.md` Step 7 sends back to Sync first; and wherever else `SKILL.md` ends it.
There, before the reply that closes the run, remove `<tmp>` in a call of its own, by the literal path this run's `mktemp` printed:

```bash
rm -r <tmp>
```

A turn that stops to wait on the user keeps `<tmp>`: the pending block and the later steps still use it.
No such path in view → remove nothing; say so when the lookups did run.
The closing reply says the cleared-lines file went with `<tmp>` where it would name it.
