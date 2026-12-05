#!/bin/bash
# Read-only survey for the tidy-up skill: what in the temp folders and git worktrees could go,
# and what a running Claude session still uses. It deletes nothing.
#
# Usage: survey.sh [--projects DIR] [--minutes N] [--keep PATH]...
#   --projects  folder whose git repos are checked for worktrees (default ~/projects)
#   --minutes   temp items changed more recently than this are left alone (default 120)
#   --keep      a path never to propose, such as the calling session's scratchpad (repeatable)

set -u
here=$(dirname "$0")
. "$here/lib.sh"

projects="$HOME/projects"
minutes=120
keep_args=""
while [ $# -gt 0 ]; do
  case "$1" in
    --projects) projects="${2%/}"; shift 2 ;;
    --minutes) minutes="$2"; shift 2 ;;
    --keep) keeps="$keeps $2"; keep_args="$keep_args --keep $2"; shift 2 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "survey.sh: unknown argument: $1" >&2; exit 2 ;;
  esac
done

load_live_sessions
echo "# Live Claude sessions"
printf '%s' "$live_table"
n=$(unregistered_claudes)
[ -n "$n" ] && echo "! $n claude process(es) have no session record (headless runs?): be conservative."

echo
echo "# Scratchpads and temp items clean-temp.sh would delete (untouched for $minutes+ minutes)"
tmp=$(temp_dir) || exit 1
echo "temp folder $tmp: $(size "$tmp") in all"
# keep_args is a list of words, split on purpose.
"$here/clean-temp.sh" --dry-run --minutes "$minutes" $keep_args

echo
echo "# Loose files and folders at the top of /private/tmp"
echo "(judge each: open it, find which project it came from, and check whether its content landed)"
find /private/tmp -mindepth 1 -maxdepth 1 -user "$(id -un)" -mmin +"$minutes" \
  ! -name "claude-$uid" ! -name cc-socks ! -name 'codex-*' ! -name 'claude-*-cwd' \
  -print 2>/dev/null | while IFS= read -r f; do
  printf '%-7s %s  %s\n' "$(size "$f")" "$(mtime "$f")" "$f"
done

echo
echo "# Git worktrees under $projects"
# Every process's working folder, to spot a worktree something is running in.
cwds=$(lsof -nP -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | sort -u)

repo_report() {
  repo=$1
  main=$2
  stale=$(git -C "$repo" worktree prune --dry-run -v 2>&1)
  [ -n "$stale" ] && echo "stale entries (git worktree prune): $stale"

  registered=$(git -C "$repo" worktree list --porcelain | sed -n 's/^worktree //p')
  printf '%s\n' "$registered" | while IFS= read -r wt; do
    [ -n "$wt" ] && [ "$wt" != "$repo" ] || continue
    branch=$(git -C "$wt" symbolic-ref --short HEAD 2>/dev/null || echo "(detached)")
    dirty=$(git -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    ahead=$(git -C "$wt" rev-list --count "$main..HEAD" 2>/dev/null || echo "?")
    reasons=""
    printf '%s\n' "$cwds" | grep -qF -- "$wt" && reasons="$reasons, a process runs in it"
    mentioned_by_live "$wt" && reasons="$reasons, a live session mentions it"
    [ "$dirty" != 0 ] && reasons="$reasons, $dirty uncommitted changes"
    [ "$ahead" != 0 ] && reasons="$reasons, $ahead commits not on $main"
    kept "$wt" && reasons="$reasons, --keep"
    if [ -n "$reasons" ]; then verdict="keep (${reasons#, })"; else verdict="REMOVE"; fi
    echo "worktree $wt [$branch]  $verdict"
  done

  for d in "$repo"/.claude/worktrees/*; do
    [ -d "$d" ] || continue
    printf '%s\n' "$registered" | grep -qxF -- "$d" && continue
    echo "unregistered folder $d ($(size "$d"), last changed $(mtime "$d"))  DELETE unless it holds work"
  done

  # Claude Code names a worktree's branch worktree-<folder>; while that folder is registered the
  # branch is its, even after the worktree switched to another branch.
  checked_out=$(git -C "$repo" worktree list --porcelain | sed -n 's|^branch refs/heads/||p')
  git -C "$repo" for-each-ref --format='%(refname:short)' refs/heads/worktree-* refs/heads/agent-* \
    | while IFS= read -r b; do
    printf '%s\n' "$checked_out" | grep -qxF -- "$b" && continue
    printf '%s\n' "$registered" | grep -qE -- "/${b#worktree-}\$" && continue
    if git -C "$repo" merge-base --is-ancestor "$b" "$main" 2>/dev/null; then
      echo "leftover branch $b, merged into $main  DELETE"
    else
      echo "leftover branch $b, NOT merged into $main  ask"
    fi
  done
}

for repo in "$projects"/*/; do
  repo="${repo%/}"
  [ -e "$repo/.git" ] || continue
  git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || continue
  main=$(git -C "$repo" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')
  if [ -z "$main" ]; then
    for b in main master; do git -C "$repo" show-ref -q --verify "refs/heads/$b" && main=$b && break; done
  fi
  [ -n "$main" ] || main=HEAD
  report=$(repo_report "$repo" "$main")
  [ -n "$report" ] && printf '## %s (default branch %s)\n%s\n' "$repo" "$main" "$report"
done

for d in "$projects"/*/; do
  d="${d%/}"
  [ -z "$(ls -A "$d" 2>/dev/null)" ] && echo "empty folder $d  DELETE"
done
exit 0
