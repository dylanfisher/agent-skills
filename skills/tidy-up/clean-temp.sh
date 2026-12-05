#!/bin/bash
# Deletes Claude scratchpads and items in the macOS temp folder that nothing has touched for a
# while. A machine that never restarts never gets its temp folder emptied, so launchd runs this
# daily (see the repo's install script). Never touches worktrees, projects or loose /tmp files.
#
# Usage: clean-temp.sh [--minutes N] [--dry-run] [--keep PATH]...
#   --minutes  only what hasn't changed for this long goes (default 2880, two days)
#   --dry-run  print what would go, delete nothing
#   --keep     a path never to delete, such as the calling session's scratchpad (repeatable)
#
# Kept no matter how old: scratchpads a running Claude session mentions, macOS's own folders,
# anything holding a socket (podman's machine, say), anything not owned by this user, and every
# Claude Code folder but the scratchpads.

set -u
. "$(dirname "$0")/lib.sh"

minutes=2880
dry=""
while [ $# -gt 0 ]; do
  case "$1" in
    --minutes) minutes="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --keep) keeps="$keeps $2"; shift 2 ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "clean-temp.sh: unknown argument: $1" >&2; exit 2 ;;
  esac
done
case "$minutes" in ''|*[!0-9]*) echo "clean-temp.sh: --minutes takes a number" >&2; exit 2 ;; esac
[ "$minutes" -ge 60 ] || { echo "clean-temp.sh: --minutes under 60 could catch running work" >&2; exit 2; }

tmp=$(temp_dir) || exit 1
load_live_sessions
stamp() { date '+%Y-%m-%d %H:%M:%S'; }
n=$(unregistered_claudes)
if [ -n "$n" ] && [ -z "$dry" ]; then
  # A session with no record can't be traced to its scratchpad: leave them all this time.
  echo "$(stamp) $n claude process(es) have no session record; skipping scratchpads this run"
  skip_scratch=1
else
  skip_scratch=""
fi

failed=0
count=0
freed_kb=0
remove() {
  kb=$(du -sk "$1" 2>/dev/null | cut -f1)
  if [ -n "$dry" ]; then
    printf '%-7s %s  %s\n' "$(size "$1")" "$(mtime "$1")" "$1"
  else
    # Some test fixtures lock their files (uchg), which stops rm.
    chflags -R nouchg "$1" 2>/dev/null
    if rm -rf -- "$1"; then
      echo "$(stamp) deleted $1 (${kb:-0} KB)"
    else
      echo "$(stamp) FAILED to delete $1" >&2
      failed=$((failed + 1))
      return
    fi
  fi
  count=$((count + 1))
  freed_kb=$((freed_kb + ${kb:-0}))
}

if [ -z "$skip_scratch" ]; then
  for d in "$claude_tmp"/s/*; do
    [ -d "$d" ] || continue
    kept "$d" && continue
    # An empty one costs nothing, and a session that hasn't used its scratchpad yet has left no
    # mention of it to protect it.
    [ -z "$(find "$d" -type f -print -quit)" ] && continue
    changed_within "$d" "$minutes" && continue
    mentioned_by_live "$d" && continue
    remove "$d"
  done
fi

# Read through process substitution, not a pipe, so remove()'s counts survive the loop.
while IFS= read -r -d '' e; do
  kept "$e" && continue
  system_protected "$e" && continue
  holds_socket "$e" && continue
  changed_within "$e" "$minutes" && continue
  remove "$e"
done < <(find "$tmp" -mindepth 1 -maxdepth 1 -user "$(id -un)" -mmin +"$minutes" \
  ! -name 'com.apple.*' ! -name TemporaryItems ! -name xcrun_db ! -name node-compile-cache -print0)

verb="deleted"; [ -n "$dry" ] && verb="would delete"
echo "$(stamp) $verb $count items, $((freed_kb / 1024)) MB, untouched for $minutes+ minutes"
[ "$failed" -eq 0 ] || { echo "$(stamp) $failed deletions failed" >&2; exit 1; }
exit 0
