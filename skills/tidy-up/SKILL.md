---
name: tidy-up
description: >-
  Find and delete what Claude sessions and test runs leave behind on this Mac: old Claude
  scratchpads, test fixtures piling up in the macOS temp folder ($TMPDIR), loose files in /tmp, and
  git worktrees, worktree folders and worktree branches nothing uses any more. Never touches what a
  running session still uses. Use when the user asks to clean up tmp or temp files, free disk
  space, remove old or unused worktrees, or tidy up after Claude.
---

# Tidy up temp files and worktrees

A Mac that never restarts never empties its temp folder, and Claude sessions leave scratchpads,
worktrees and branches behind. This skill finds them, asks, and deletes them. It never deletes
what a running Claude session uses.

The scripts sit next to this file. Run them with `/bin/bash`:

- `survey.sh` reads and reports, and deletes nothing.
- `clean-temp.sh` deletes old scratchpads and temp items. launchd also runs it every day; the
  repo's `install` sets that up, and it logs to `~/Library/Logs/clean-temp.log`.
- `lib.sh` holds the checks both scripts share.

## Steps

1. **Survey first, before listing any folder by hand.** Run
   `survey.sh --keep <your scratchpad>`, passing the scratchpad path from your own system prompt.
   It reports:
   - the live sessions;
   - what `clean-temp.sh` would delete;
   - loose files at the top of `/tmp`;
   - every worktree, with a verdict and the reasons for it.

   The survey treats a session as using a path if that session's transcript mentions it. Your own
   transcript is skipped, so anything you list before the survey can't make it look in use.
2. **Look into what the script can't judge.**
   - For a loose file in `/tmp`, open it and find which project it came from. Then check whether
     its content already landed: run `git apply --check -R` on a patch, `cmp` a backup against
     the repo's file, or check `git status` for a mutation-testing backup.
   - For a worktree marked keep, the reasons say why. Remove nothing with uncommitted changes or
     with commits that aren't on the default branch unless the user says to.
   - Don't touch a worktree that a process runs in, or that a live session mentions.
3. **Ask once, with everything listed.** Group the proposals with their sizes: temp items,
   scratchpads, loose files, worktrees, branches. Say what you are keeping and why. Use
   AskUserQuestion. Auto mode blocks a large delete the user hasn't confirmed, so ask before
   trying one.
4. **Delete what was approved.**
   - Scratchpads and temp items: run `clean-temp.sh --minutes 120 --keep <your scratchpad>`. It
     unlocks test fixtures that are locked (`uchg`) and skips folders that macOS protects.
   - Worktrees: `git worktree remove <path>` (add `--force` only if the user approved losing
     changes), then `git branch -D <branch>`, then `git worktree prune`.
   - Unregistered worktree folders, empty project folders and loose files: `rm -rf` the exact
     paths. Never use a glob wider than what was listed.
5. **Report.** Give the free space before and after (`df -g /`), what was deleted, what was kept
   and why. Name anything that leaks (a test suite that never deletes its fixtures, say) as worth
   fixing at its source.

## Never

- Delete inside a project, the music library, the NAS, or anything outside the temp folders and
  the worktrees the survey lists.
- Delete Claude Code's other folders under `/private/tmp/claude-<uid>/`: task output and
  `bash-edit-diff`.
- Delete with `--minutes` under 60. Anything that recent may belong to a running build or test.
