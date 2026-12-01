#!/bin/bash

# Re-enable Mac sleep only when all Claude Code sessions have stopped
# Removes session marker, cleans stale sessions, kills caffeinate when none remain
#
# A Stop doesn't release the session while it still has work coming:
#   - background tasks in flight (a backgrounded shell, subagent, monitor or
#     workflow), from the Stop input's `background_tasks`
#   - prompt-queue items waiting to be sent (enabled items in an unpaused
#     queue; disabled todo items don't count), from the session's queue file
# Then the session stays registered and caffeinate gets a fresh 1h timeout.
#
# --session-end (SessionEnd) always releases the session.

LOCK_DIR="/tmp/claude_caffeinate"
SESSIONS_DIR="$LOCK_DIR/sessions"
PID_FILE="$LOCK_DIR/pid"
CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

input=$(cat)

if [ "$1" != "--session-end" ] && command -v jq >/dev/null 2>&1; then
    tasks=$(printf '%s' "$input" | jq -r '(.background_tasks // []) | length' 2>/dev/null)
    if [ "${tasks:-0}" -gt 0 ] 2>/dev/null; then
        exec "$(dirname "$0")/prevent-sleep.sh" </dev/null
    fi

    session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
    queue_file="$CONFIG_DIR/prompt-queue/sessions/$session_id.json"
    if [[ "$session_id" =~ ^[A-Za-z0-9_-]+$ ]] && [ -f "$queue_file" ] &&
        jq -e '(.isPaused | not) and ([.items[]? | select(.isEnabled)] | length > 0)' "$queue_file" >/dev/null 2>&1; then
        exec "$(dirname "$0")/prevent-sleep.sh" </dev/null
    fi
fi

[ ! -d "$SESSIONS_DIR" ] && exit 0

# Remove this session's marker
rm -f "$SESSIONS_DIR/$PPID"

# Clean up stale sessions (process no longer exists)
for f in "$SESSIONS_DIR"/*; do
    [ -f "$f" ] || continue
    sid=$(basename "$f")
    if ! ps -p "$sid" >/dev/null 2>&1; then
        rm -f "$f"
    fi
done

# Count remaining active sessions
remaining=$(find "$SESSIONS_DIR" -type f 2>/dev/null | wc -l | tr -d ' ')

if [ "$remaining" -eq 0 ]; then
    if [ -f "$PID_FILE" ]; then
        pid=$(cat "$PID_FILE")
        if ps -p "$pid" -o args= 2>/dev/null | grep -q '^caffeinate'; then
            kill "$pid" 2>/dev/null
        fi
    fi
    rm -rf "$LOCK_DIR"
fi
