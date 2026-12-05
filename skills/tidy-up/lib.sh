# Shared by survey.sh and clean-temp.sh: what counts as in use. Sourced, not run.
# Written for the bash 3.2 that macOS ships.

uid=$(id -u)
claude_tmp="/private/tmp/claude-$uid"
sessions_dir="$HOME/.claude/sessions"
transcripts="$HOME/.claude/projects"

# The per-user temp folder ($TMPDIR). Asked of the system, since launchd jobs don't get $TMPDIR.
temp_dir() {
  d=$(getconf DARWIN_USER_TEMP_DIR) || return 1
  d="${d%/}"
  case "$d" in
    /var/folders/*/T|/private/var/folders/*/T) echo "$d" ;;
    *) echo "unexpected temp folder: $d" >&2; return 1 ;;
  esac
}

size() { du -sh "$1" 2>/dev/null | cut -f1; }
mtime() { stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$1"; }

# Paths given with --keep are never proposed or deleted.
keeps=""
kept() {
  for k in $keeps; do
    case "$1" in "${k%/}"|"${k%/}"/*) return 0 ;; esac
  done
  return 1
}

# Each running session writes ~/.claude/sessions/<pid>.json. Its transcript and its subagents'
# are the record of which scratchpads and worktrees it has touched. Fills live_files and
# live_table; live_count counts the sessions.
live_files=""
live_table=""
live_count=0
load_live_sessions() {
  for f in "$sessions_dir"/*.json; do
    [ -e "$f" ] || continue
    pid=$(jq -r '.pid' "$f")
    kill -0 "$pid" 2>/dev/null || continue
    sid=$(jq -r '.sessionId' "$f")
    live_count=$((live_count + 1))
    me=""
    [ "$pid" = "${CLAUDE_PID:-}" ] && me="  (this session)"
    live_table="$live_table$(printf '%-6s %-8s %s  %s%s' "$pid" "$(jq -r '.status // "?"' "$f")" "$sid" "$(jq -r '.cwd' "$f")" "$me")
"
    for t in "$transcripts"/*/"$sid".jsonl "$transcripts"/*/"$sid"/subagents/*.jsonl; do
      [ -e "$t" ] && live_files="$live_files$t
"
    done
  done
}

# Claude processes with no session record (headless runs, say): nothing can be traced to them.
unregistered_claudes() {
  procs=$(pgrep -x claude | wc -l | tr -d ' ')
  [ "$procs" -gt "$live_count" ] && echo $((procs - live_count))
  return 0
}

# True if a live session mentions $1 in its transcripts. The calling session's own transcript is
# skipped, since listing folders mentions all of them; it protects its own with --keep.
mentioned_by_live() {
  printf '%s' "$live_files" | while IFS= read -r t; do
    case "$t" in *"/${CLAUDE_CODE_SESSION_ID:-none}.jsonl"|*"/${CLAUDE_CODE_SESSION_ID:-none}/"*) continue ;; esac
    if grep -qF -- "$1" "$t"; then echo yes; break; fi
  done | grep -q yes
}

# True if anything inside $1, or $1 itself, changed in the last $2 minutes.
changed_within() {
  [ -n "$(find "$1" -mmin -"$2" -print -quit 2>/dev/null)" ]
}

# True for what macOS guards (the sunlnk flag or the rootless attribute): it refuses to delete it.
system_protected() {
  case "$(stat -f '%Sf' "$1")" in *sunlnk*|*restricted*) return 0 ;; esac
  xattr "$1" 2>/dev/null | grep -qx com.apple.rootless
}

# True if $1 is or holds a socket: a long-running program (podman's machine, say) is using it,
# however old its files look.
holds_socket() {
  [ -n "$(find "$1" -type s -print -quit 2>/dev/null)" ]
}
