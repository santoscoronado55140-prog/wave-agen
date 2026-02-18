#!/bin/sh
# WAVE WiFi — Server Domain Whitelist
# Ensures the server IP is always trusted in NoDogSplash
# so the captive portal can reach the cloud server.
# Handles dynamic IPs (e.g., Render.com) by resolving periodically.

. /etc/wave-agent/config.conf

WHITELIST_STATE_FILE="/tmp/wave-whitelist-ips"

# Extract hostname from SERVER_URL (strip protocol and path)
get_server_hostname() {
    echo "$SERVER_URL" | sed -e 's|https\?://||' -e 's|/.*||' -e 's|:.*||'
}

# Resolve all IPs for a hostname
resolve_ips() {
    local hostname="$1"
    # Try nslookup first (most OpenWrt have it)
    if command -v nslookup >/dev/null 2>&1; then
        nslookup "$hostname" 2>/dev/null | grep -A2 "Name:" | grep "Address" | awk '{print $2}' | grep -v ':'
        # Fallback: parse all Address lines
        if [ $? -ne 0 ]; then
            nslookup "$hostname" 2>/dev/null | grep "^Address" | tail -n +2 | awk '{print $2}' | sed 's/#.*//'
        fi
    # Fallback to dig if available
    elif command -v dig >/dev/null 2>&1; then
        dig +short "$hostname" A 2>/dev/null
    # Last resort: ping-based resolution
    elif command -v ping >/dev/null 2>&1; then
        ping -c1 -W2 "$hostname" 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+'
    fi
}

# Get currently whitelisted IPs from state file
get_current_ips() {
    if [ -f "$WHITELIST_STATE_FILE" ]; then
        cat "$WHITELIST_STATE_FILE"
    fi
}

# Add IP to NoDogSplash trusted list
nds_trust_ip() {
    local ip="$1"
    # Method 1: Use ndsctl if available
    if command -v ndsctl >/dev/null 2>&1; then
        ndsctl trust "$ip" 2>/dev/null
    fi
    
    # Method 2: Add to iptables/nftables directly (more reliable)
    # Allow traffic to server IP on port 443 (HTTPS)
    if command -v nft >/dev/null 2>&1; then
        # Check if rule already exists
        nft list ruleset 2>/dev/null | grep -q "$ip" || {
            nft add rule inet fw4 forward ip daddr "$ip" tcp dport 443 accept 2>/dev/null
            nft add rule inet fw4 forward ip daddr "$ip" tcp dport 80 accept 2>/dev/null
        }
    elif command -v iptables >/dev/null 2>&1; then
        iptables -C FORWARD -d "$ip" -p tcp --dport 443 -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD -d "$ip" -p tcp --dport 443 -j ACCEPT 2>/dev/null
        iptables -C FORWARD -d "$ip" -p tcp --dport 80 -j ACCEPT 2>/dev/null || \
            iptables -I FORWARD -d "$ip" -p tcp --dport 80 -j ACCEPT 2>/dev/null
    fi
}

# Remove old IP from firewall
nds_remove_ip() {
    local ip="$1"
    if command -v nft >/dev/null 2>&1; then
        # Find and delete rules containing the IP
        local handles=$(nft -a list ruleset 2>/dev/null | grep "$ip" | grep -oP 'handle \K\d+')
        for handle in $handles; do
            nft delete rule inet fw4 forward handle "$handle" 2>/dev/null
        done
    elif command -v iptables >/dev/null 2>&1; then
        iptables -D FORWARD -d "$ip" -p tcp --dport 443 -j ACCEPT 2>/dev/null
        iptables -D FORWARD -d "$ip" -p tcp --dport 80 -j ACCEPT 2>/dev/null
    fi
}

# Main whitelist function — called from agent.sh
whitelist_server_domain() {
    local hostname=$(get_server_hostname)
    if [ -z "$hostname" ]; then
        echo "[whitelist] ERROR: Cannot extract hostname from SERVER_URL" >> "$LOG_FILE"
        return 1
    fi
    
    # Resolve current IPs
    local new_ips=$(resolve_ips "$hostname" | sort -u)
    if [ -z "$new_ips" ]; then
        echo "[whitelist] WARNING: Could not resolve $hostname — DNS failure?" >> "$LOG_FILE"
        return 1
    fi
    
    local current_ips=$(get_current_ips)
    
    # Check if IPs changed
    if [ "$new_ips" = "$current_ips" ]; then
        # No change, skip
        return 0
    fi
    
    echo "[whitelist] IP change detected for $hostname" >> "$LOG_FILE"
    echo "[whitelist] Old: $(echo $current_ips | tr '\n' ' ')" >> "$LOG_FILE"
    echo "[whitelist] New: $(echo $new_ips | tr '\n' ' ')" >> "$LOG_FILE"
    
    # Remove old IPs that are no longer valid
    for old_ip in $current_ips; do
        echo "$new_ips" | grep -q "^${old_ip}$" || {
            echo "[whitelist] Removing stale IP: $old_ip" >> "$LOG_FILE"
            nds_remove_ip "$old_ip"
        }
    done
    
    # Add new IPs
    for new_ip in $new_ips; do
        echo "$current_ips" | grep -q "^${new_ip}$" || {
            echo "[whitelist] Adding new IP: $new_ip" >> "$LOG_FILE"
        }
        # Always re-add (idempotent) to ensure rules exist
        nds_trust_ip "$new_ip"
    done
    
    # Update state file
    echo "$new_ips" > "$WHITELIST_STATE_FILE"
    
    echo "[whitelist] Server $hostname whitelisted ($(echo $new_ips | wc -w) IPs)" >> "$LOG_FILE"
    return 0
}

# Remove any domain-name-based preauthenticated_users (they crash NDS)
cleanup_nds_domain_rules() {
    local nds_conf="/etc/config/nodogsplash"
    [ ! -f "$nds_conf" ] && return 0
    
    # Check if any non-IP entries exist (domain names)
    local has_domains=0
    local entries=$(uci get nodogsplash.@nodogsplash[0].preauthenticated_users 2>/dev/null)
    for entry in $entries; do
        # If entry contains a hostname (letters, not just digits/dots/colons)
        if echo "$entry" | grep -qE '[a-zA-Z].*\.(com|net|org|io|dev|app)'; then
            has_domains=1
            break
        fi
    done
    
    if [ "$has_domains" = "1" ]; then
        echo "[whitelist] Removing domain-based NDS rules (they crash NDS)..." >> "$LOG_FILE"
        uci delete nodogsplash.@nodogsplash[0].preauthenticated_users 2>/dev/null
        uci commit nodogsplash 2>/dev/null
        return 1  # Signal that cleanup was done, need to re-add IP rules
    fi
    return 0
}

# Configure NoDogSplash walled garden with resolved IPs (not domain names!)
# NDS only supports IP addresses in preauthenticated_users, NOT domains.
setup_nds_walled_garden() {
    local hostname=$(get_server_hostname)
    local nds_conf="/etc/config/nodogsplash"
    
    [ ! -f "$nds_conf" ] && return 0
    
    # First: clean up any domain-based rules that crash NDS
    cleanup_nds_domain_rules
    local cleaned=$?
    
    # Resolve domain to IPs
    local ips=$(resolve_ips "$hostname" | sort -u)
    if [ -z "$ips" ]; then
        echo "[whitelist] WARNING: Cannot resolve $hostname for NDS walled garden" >> "$LOG_FILE"
        return 1
    fi
    
    # Check if IPs are already in preauthenticated_users
    local needs_update=0
    if [ "$cleaned" = "1" ]; then
        needs_update=1
    else
        for ip in $ips; do
            if ! uci get nodogsplash.@nodogsplash[0].preauthenticated_users 2>/dev/null | grep -q "$ip"; then
                needs_update=1
                break
            fi
        done
    fi
    
    [ "$needs_update" = "0" ] && return 0
    
    # Add IP-based rules (NDS accepts IPs, not domain names)
    for ip in $ips; do
        uci add_list nodogsplash.@nodogsplash[0].preauthenticated_users="allow tcp port 443 to $ip" 2>/dev/null
        uci add_list nodogsplash.@nodogsplash[0].preauthenticated_users="allow tcp port 80 to $ip" 2>/dev/null
        echo "[whitelist] NDS walled garden: added IP $ip" >> "$LOG_FILE"
    done
    uci commit nodogsplash 2>/dev/null
    
    # Restart NDS to apply new rules
    /etc/init.d/nodogsplash restart 2>/dev/null
    sleep 2  # Wait for NDS to come up
    
    echo "[whitelist] NDS walled garden updated with $(echo $ips | wc -w) IPs for $hostname" >> "$LOG_FILE"
}
