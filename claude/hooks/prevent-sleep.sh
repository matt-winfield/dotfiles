#!/bin/bash

# Keep Mac awake during Claude Code sessions via caffeinate
# Uses per-session marker files (PPID) instead of counter to handle crashes gracefully
#
# Modes:
#   (none)    UserPromptSubmit: register the session and restart caffeinate with
#             a fresh 1h timeout.
#   --ensure  PreToolUse: register the session and start caffeinate only if it
#             isn't running. Covers turns no UserPromptSubmit fires for, such as
#             a prompt-queue item or the turn a finished background task wakes.

LOCK_DIR="/tmp/claude_caffeinate"
SESSIONS_DIR="$LOCK_DIR/sessions"
PID_FILE="$LOCK_DIR/pid"

# The hook's JSON input is not needed here.
cat >/dev/null

mkdir -p "$SESSIONS_DIR"

# Register this session (PPID = Claude Code's process)
touch "$SESSIONS_DIR/$PPID"

# Clean up stale sessions (process no longer exists)
for f in "$SESSIONS_DIR"/*; do
    [ -f "$f" ] || continue
    sid=$(basename "$f")
    if ! ps -p "$sid" >/dev/null 2>&1; then
        rm -f "$f"
    fi
done

running_pid() {
    [ -f "$PID_FILE" ] || return 1
    local pid
    pid=$(cat "$PID_FILE")
    ps -p "$pid" -o args= 2>/dev/null | grep -q '^caffeinate' && echo "$pid"
}

pid=$(running_pid)
if [ "$1" = "--ensure" ] && [ -n "$pid" ]; then
    exit 0
fi

# Restart caffeinate with fresh 1h timeout (safety net if Claude crashes)
[ -n "$pid" ] && kill "$pid" 2>/dev/null

nohup caffeinate -i -t 3600 >/dev/null 2>&1 &
echo $! >"$PID_FILE"
