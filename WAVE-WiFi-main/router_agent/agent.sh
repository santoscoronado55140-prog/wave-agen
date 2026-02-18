#!/bin/sh
# agent.sh — WAVE WiFi Router Agent Main Daemon
# Orchestrates all agent functions: authentication, command polling,
# bandwidth reporting, active users reporting, heartbeats, and auto-recovery.

AGENT_DIR="/etc/wave-agent"
CONFIG="$AGENT_DIR/config.conf"
PIDFILE="/var/run/wave-agent.pid"

# Source config and libraries
. "$CONFIG"
. "$AGENT_DIR/lib/auth.sh"
. "$AGENT_DIR/lib/db.sh"
. "$AGENT_DIR/lib/nds.sh"
. "$AGENT_DIR/lib/commands.sh"
. "$AGENT_DIR/lib/bandwidth.sh"
. "$AGENT_DIR/lib/active_users.sh"
. "$AGENT_DIR/lib/speed_limit.sh"
. "$AGENT_DIR/lib/whitelist.sh"

# Write PID file
echo $$ > "$PIDFILE"

# Log startup
echo "========================================" >> "$LOG_FILE"
echo "[AGENT] WAVE Agent starting at $(date)" >> "$LOG_FILE"
echo "[AGENT] Router ID: $ROUTER_ID" >> "$LOG_FILE"
echo "[AGENT] Server: $SERVER_URL" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"

# Initialize DB
db_init

# Wait for NoDogSplash to be ready
wait_for_nds() {
    local retries=0
    while ! nds_is_running; do
        echo "[AGENT] Waiting for NoDogSplash... (attempt $retries)" >> "$LOG_FILE"
        sleep 5
        retries=$((retries + 1))
        if [ $retries -ge 30 ]; then
            echo "[AGENT] NoDogSplash not available after 150s, continuing anyway" >> "$LOG_FILE"
            return 1
        fi
    done
    echo "[AGENT] NoDogSplash is running" >> "$LOG_FILE"
    return 0
}

# Auto-recovery: restore sessions from local DB after reboot
recover_sessions() {
    local sessions
    sessions=$(db_get_all_sessions)
    
    if [ -z "$sessions" ]; then
        echo "[RECOVERY] No sessions to recover" >> "$LOG_FILE"
        return 0
    fi
    
    local count=0
    echo "$sessions" | while IFS='|' read -r mac ip speed_limit expiry_date voucher_code voucher_id validity_days; do
        if [ -n "$mac" ]; then
            # Check if session is still valid (not expired)
            if [ -n "$expiry_date" ]; then
                local expiry_ts now_ts
                expiry_ts=$(date -d "$expiry_date" +%s 2>/dev/null || date -D "%Y-%m-%dT%H:%M:%S" -d "$expiry_date" +%s 2>/dev/null)
                now_ts=$(date +%s)
                
                if [ -n "$expiry_ts" ] && [ "$now_ts" -gt "$expiry_ts" ]; then
                    echo "[RECOVERY] Skipping expired session: $mac (expired: $expiry_date)" >> "$LOG_FILE"
                    db_remove_session "$mac"
                    continue
                fi
            fi
            
            # Re-trust client
            nds_trust "$mac"
            
            # Re-apply speed limit if needed
            if [ "$speed_limit" != "Unlimited" ] && [ -n "$speed_limit" ]; then
                local dl_kbps ul_kbps
                dl_kbps=$(parse_speed "$speed_limit")
                ul_kbps=$((dl_kbps / 2))
                set_speed_limit "$mac" "$dl_kbps" "$ul_kbps"
            fi
            
            count=$((count + 1))
            echo "[RECOVERY] Restored: $mac (speed: $speed_limit, expires: $expiry_date)" >> "$LOG_FILE"
        fi
    done
    
    echo "[RECOVERY] Restored $count sessions from local DB" >> "$LOG_FILE"
}

# Local session expiry checker
check_local_expiry() {
    local expired_macs
    expired_macs=$(db_get_expired_sessions)
    
    echo "$expired_macs" | while read -r mac; do
        if [ -n "$mac" ]; then
            echo "[EXPIRY] Session expired: $mac" >> "$LOG_FILE"
            nds_untrust "$mac"
            remove_speed_limit "$mac"
            db_remove_session "$mac"
            
            # Notify server of expiry
            api_call POST "/api/v1/router-agent/notify-expiry" "{\"mac\": \"$mac\"}" >/dev/null
        fi
    done
}

# Cleanup handler
cleanup() {
    echo "[AGENT] Shutting down..." >> "$LOG_FILE"
    rm -f "$PIDFILE"
    exit 0
}

trap cleanup INT TERM

# ===== Main Startup Sequence =====

# 0. Wait for valid time (prevent JWT errors)
echo "[AGENT] Waiting for system time sync..." >> "$LOG_FILE"
while [ "$(date +%Y)" -lt 2025 ]; do
    sleep 5
    # Try to force sync if ntpd is available
    ntpd -q -n -p pool.ntp.org >/dev/null 2>&1
done
echo "[AGENT] System time is valid: $(date)" >> "$LOG_FILE"

# 1. Generate NDS splash page (redirect to portal)
setup_nds_splash

# 1. Wait for NDS
wait_for_nds

# 2. Authenticate
echo "[AGENT] Authenticating with server..." >> "$LOG_FILE"
authenticate
if [ $? -ne 0 ]; then
    echo "[AGENT] Initial auth failed, will retry in main loop" >> "$LOG_FILE"
fi

# 3. Initialize bandwidth tracking
init_bandwidth

# 4. Recover sessions from local DB
recover_sessions

# 5. Setup server domain whitelist (one-time NDS walled garden + firewall rules)
echo "[AGENT] Setting up server domain whitelist..." >> "$LOG_FILE"
setup_nds_walled_garden
whitelist_server_domain

# ===== Main Loop =====
# Uses counters to run different tasks at different intervals

# Import dynamic DNS update logic
. "$AGENT_DIR/lib/update_nds_rules.sh"

poll_counter=0
bw_counter=0
users_counter=0
heartbeat_counter=0
expiry_counter=0
whitelist_counter=0

# Fast polling interval (hardcoded to 2s for responsiveness, or use config if lower)
FAST_POLL_INTERVAL=2
[ "$POLL_INTERVAL" -lt "$FAST_POLL_INTERVAL" ] && FAST_POLL_INTERVAL="$POLL_INTERVAL"

echo "[AGENT] Entering main loop (poll: ${FAST_POLL_INTERVAL}s)" >> "$LOG_FILE"

# Initial DNS rule update
update_nds_rules

while true; do
    # Command polling (every loop iteration)
    poll_and_execute
    
    # Bandwidth reporting (every BW_INTERVAL seconds)
    bw_counter=$((bw_counter + FAST_POLL_INTERVAL))
    if [ $bw_counter -ge $BW_INTERVAL ]; then
        report_bandwidth
        bw_counter=0
    fi
    
    # Active users reporting (every USERS_INTERVAL seconds)
    users_counter=$((users_counter + FAST_POLL_INTERVAL))
    if [ $users_counter -ge $USERS_INTERVAL ]; then
        report_active_users
        users_counter=0
    fi
    
    # Heartbeat (every HEARTBEAT_INTERVAL seconds)
    heartbeat_counter=$((heartbeat_counter + FAST_POLL_INTERVAL))
    if [ $heartbeat_counter -ge $HEARTBEAT_INTERVAL ]; then
        api_call POST "/api/v1/router-agent/heartbeat" '{}' >/dev/null
        heartbeat_counter=0
    fi
    
    # Local expiry check (every 30 seconds)
    expiry_counter=$((expiry_counter + FAST_POLL_INTERVAL))
    if [ $expiry_counter -ge 30 ]; then
        check_local_expiry
        expiry_counter=0
    fi
    
    # Server domain whitelist/DNS refresh (every WHITELIST_INTERVAL seconds)
    # Using our new update_nds_rules instead of the old whitelist_server_domain
    whitelist_counter=$((whitelist_counter + FAST_POLL_INTERVAL))
    if [ $whitelist_counter -ge ${WHITELIST_INTERVAL:-60} ]; then
        update_nds_rules
        whitelist_counter=0
    fi
    
    sleep "$FAST_POLL_INTERVAL"
done
