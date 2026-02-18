#!/bin/sh
# commands.sh — Execute commands received from server

. /etc/wave-agent/config.conf
. /etc/wave-agent/lib/auth.sh
. /etc/wave-agent/lib/db.sh
. /etc/wave-agent/lib/nds.sh
. /etc/wave-agent/lib/speed_limit.sh
. /etc/wave-agent/lib/active_users.sh

# Execute a single command
execute_command() {
    local cmd_id="$1"
    local cmd_type="$2"
    local payload="$3"
    
    local status="executed"
    local result="{}"
    
    case "$cmd_type" in
        TRUST)
            local mac ip speed_limit expiry_date voucher_code voucher_id validity_days
            mac=$(echo "$payload" | jq -r '.mac // empty')
            ip=$(echo "$payload" | jq -r '.ip // empty')
            speed_limit=$(echo "$payload" | jq -r '.speed_limit // "Unlimited"')
            expiry_date=$(echo "$payload" | jq -r '.expiry_date // empty')
            voucher_code=$(echo "$payload" | jq -r '.voucher_code // empty')
            voucher_id=$(echo "$payload" | jq -r '.voucher_id // empty')
            validity_days=$(echo "$payload" | jq -r '.validity_days // 1')
            
            if [ -z "$mac" ]; then
                status="failed"
                result='{"error": "no MAC address provided"}'
            else
                # Trust client via NoDogSplash
                if nds_trust "$mac"; then
                    # Apply speed limit if specified
                    if [ "$speed_limit" != "Unlimited" ] && [ -n "$speed_limit" ]; then
                        local dl_kbps ul_kbps
                        # Parse speed limit (format: "10Mbps" or "5000")
                        dl_kbps=$(parse_speed "$speed_limit")
                        ul_kbps=$((dl_kbps / 2))  # Upload = half of download
                        set_speed_limit "$mac" "$dl_kbps" "$ul_kbps"
                    fi
                    
                    # Save to local DB for persistence
                    db_add_session "$mac" "$ip" "$speed_limit" "$expiry_date" "$voucher_code" "$voucher_id" "$validity_days"
                    
                    result="{\"trusted\": true, \"mac\": \"$mac\"}"
                    echo "[CMD] TRUST executed: $mac (speed: $speed_limit)" >> "$LOG_FILE"
                    echo "[CMD] TRUST executed: $mac (speed: $speed_limit)" >> "$LOG_FILE"
                    # Trigger immediate active user report (small delay to let NDS update)
                    ( sleep 1; report_active_users ) & >/dev/null 2>&1
                else
                    status="failed"
                    result='{"error": "ndsctl trust failed"}'
                fi
            fi
            ;;
        
        UNTRUST)
            local mac
            mac=$(echo "$payload" | jq -r '.mac // empty')
            
            if [ -z "$mac" ]; then
                status="failed"
                result='{"error": "no MAC address provided"}'
            else
                nds_untrust "$mac"
                remove_speed_limit "$mac"
                db_remove_session "$mac"
                result="{\"untrusted\": true, \"mac\": \"$mac\"}"
                echo "[CMD] UNTRUST executed: $mac" >> "$LOG_FILE"
                echo "[CMD] UNTRUST executed: $mac" >> "$LOG_FILE"
                # Trigger immediate active user report
                ( sleep 1; report_active_users ) & >/dev/null 2>&1
            fi
            ;;
        
        UNTRUST_ALL)
            nds_untrust_all
            remove_all_speed_limits
            db_remove_all_sessions
            result='{"untrusted_all": true}'
            echo "[CMD] UNTRUST_ALL executed" >> "$LOG_FILE"
            ( report_active_users ) & >/dev/null 2>&1
            ;;
        
        REBOOT)
            echo "[CMD] REBOOT command received — rebooting in 3 seconds" >> "$LOG_FILE"
            # Send callback BEFORE rebooting
            send_callback "$cmd_id" "executed" '{"rebooting": true}'
            sleep 3
            reboot
            exit 0
            ;;
        
        RESET)
            echo "[CMD] RESET command received — full reset" >> "$LOG_FILE"
            nds_untrust_all
            remove_all_speed_limits
            db_destroy
            send_callback "$cmd_id" "executed" '{"reset": true}'
            sleep 3
            reboot
            exit 0
            ;;
        
        *)
            status="failed"
            result="{\"error\": \"unknown command: $cmd_type\"}"
            echo "[CMD] Unknown command type: $cmd_type" >> "$LOG_FILE"
            ;;
    esac
    
    # Send callback to server in background to avoid blocking polling loop
    # We use a subshell to ensure variables are captured
    ( send_callback "$cmd_id" "$status" "$result" ) &
}


# Send execution result back to server
send_callback() {
    local cmd_id="$1"
    local status="$2"
    local result="$3"
    
    echo "[CMD] Sending callback for $cmd_id ($status)..." >> "$LOG_FILE"
    
    local response
    response=$(api_call POST "/api/v1/router-agent/command-callback" \
        "{\"command_id\": \"$cmd_id\", \"status\": \"$status\", \"result\": $(echo "$result" | jq -c '.' 2>/dev/null || echo "\"$result\"")}")
    
    if [ $? -ne 0 ]; then
        echo "[CMD] CRITICAL: Failed to send callback for $cmd_id. Voucher status on server may be out of sync!" >> "$LOG_FILE"
        # In a future version, queue this to a file for retry. 
        # For now, auth.sh's retry (5x) should handle most cases.
        return 1
    fi
    echo "[CMD] Callback sent successfully" >> "$LOG_FILE"
    return 0
}

# Poll and execute commands
poll_and_execute() {
    local response
    response=$(api_call GET "/api/v1/router-agent/poll-commands")
    
    if [ -z "$response" ]; then
        return 1
    fi
    
    # Check if response is a valid JSON array
    local count
    count=$(echo "$response" | jq '. | length' 2>/dev/null)
    
    if [ -z "$count" ] || [ "$count" = "0" ]; then
        return 0  # No commands
    fi
    
    echo "[CMD] Received $count commands" >> "$LOG_FILE"
    
    # Execute each command
    local i=0
    while [ $i -lt "$count" ]; do
        local cmd_id cmd_type payload
        cmd_id=$(echo "$response" | jq -r ".[$i].id")
        cmd_type=$(echo "$response" | jq -r ".[$i].command_type")
        payload=$(echo "$response" | jq -r ".[$i].payload")
        
        execute_command "$cmd_id" "$cmd_type" "$payload"
        
        i=$((i + 1))
    done
}

# Parse speed limit string to kbps
parse_speed() {
    local input="$1"
    local value
    
    # Handle "10Mbps", "10 Mbps", "10000", "5Mbps"
    value=$(echo "$input" | grep -oE '[0-9]+')
    
    if echo "$input" | grep -qi "mbps"; then
        echo $((value * 1024))  # Mbps to kbps
    elif echo "$input" | grep -qi "kbps"; then
        echo "$value"
    else
        echo "$value"  # Assume kbps
    fi
}
