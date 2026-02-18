#!/bin/sh
# watchdog.sh — Cron-based watchdog to keep agent.sh running
# Add to crontab: */1 * * * * /etc/wave-agent/watchdog.sh

PIDFILE="/var/run/wave-agent.pid"
AGENT="/etc/wave-agent/agent.sh"
LOG="/tmp/wave-agent.log"

# Check if agent is running
if [ -f "$PIDFILE" ]; then
    pid=$(cat "$PIDFILE")
    if kill -0 "$pid" 2>/dev/null; then
        exit 0  # Agent is running
    fi
fi

# Agent is not running, restart it
echo "[WATCHDOG] Agent not running, restarting at $(date)" >> "$LOG"
/bin/sh "$AGENT" &
