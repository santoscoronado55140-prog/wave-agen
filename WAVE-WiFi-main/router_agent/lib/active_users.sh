#!/bin/sh
# active_users.sh — Report connected clients to server

. /etc/wave-agent/config.conf
. /etc/wave-agent/lib/auth.sh
. /etc/wave-agent/lib/nds.sh

# Report current active users to server
report_active_users() {
    local clients_json="[]"
    
    # Get clients from NoDogSplash with retries
    local nds_clients=""
    local retries=3
    local count=0
    
    while [ $count -lt $retries ]; do
        nds_clients=$(nds_get_clients)
        if [ -n "$nds_clients" ]; then
            break
        fi
        sleep 1
        count=$((count + 1))
    done
    
    # If still empty, check if NDS is running. If running but no clients, that's fine.
    # We DO NOT fallback to ARP because ARP cache is stale (keeps disconnected users).
    
    # Build JSON array
    local first=true
    clients_json="["
    
    # Process nds_clients (format: MAC|IP|Name)
    if [ -n "$nds_clients" ]; then
        echo "$nds_clients" | while IFS='|' read -r mac ip name; do
            if [ -n "$mac" ] && [ "$mac" != "00:00:00:00:00:00" ]; then
                if [ "$first" = true ]; then
                    first=false
                else
                    printf ","
                fi
                
                # Sanitize device name
                name=$(echo "$name" | tr -d '"' | tr -d "'" | cut -c1-50)
                [ -z "$name" ] && name="Unknown"
                
                printf '{"mac":"%s","ip":"%s","device_name":"%s"}' "$mac" "$ip" "$name"
            fi
        done > /tmp/wave_clients.tmp
        
        if [ -f /tmp/wave_clients.tmp ]; then
            local client_data
            client_data=$(cat /tmp/wave_clients.tmp 2>/dev/null)
            rm -f /tmp/wave_clients.tmp
            clients_json="[${client_data}]"
        else
             clients_json="[]"
        fi
    else
        clients_json="[]"
    fi
    
    # Send to server (only if we have a valid JSON struct)
    echo "[ACTIVE_USERS] Sending report with $(echo "$clients_json" | grep -o 'mac' | wc -l) clients" >> "$LOG_FILE"
    
    api_call POST "/api/v1/router-agent/active-users-ingest" \
        "{\"clients\": $clients_json}" >/dev/null
}
