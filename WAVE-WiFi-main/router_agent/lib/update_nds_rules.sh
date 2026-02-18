#!/bin/sh
# update_nds_rules.sh — Dynamic DNS Firewall Rules for NoDogSplash
# Resolves the server domain and updates NDS allowed entries if IPs change.

. /etc/wave-agent/config.conf

update_nds_rules() {
    local config_file="/etc/config/nodogsplash"
    
    # Extract domain from SERVER_URL (remove protocol and port)
    local domain=$(echo "$SERVER_URL" | sed -e 's|^[^/]*//||' -e 's|/.*$||' -e 's|:.*$||')
    
    if [ -z "$domain" ]; then
        echo "[DNS] Error: Could not parse domain from SERVER_URL" >> "$LOG_FILE"
        return 1
    fi

    # Resolve IPs (IPv4 only, exclude localhost)
    # Using nslookup which is standard in busybox
    local current_ips
    current_ips=$(nslookup "$domain" 2>/dev/null | grep 'Address' | awk '{print $2}' | grep -v '127.0.0.1' | sort -u)
    
    if [ -z "$current_ips" ]; then
        echo "[DNS] Warning: Could not resolve $domain" >> "$LOG_FILE"
        return 1
    fi

    # Define static rules for DNS access (Google DNS fallback)
    local static_dns_rule_1="list preauthenticated_users 'allow tcp port 53 to 8.8.8.8'"
    local static_dns_rule_2="list preauthenticated_users 'allow udp port 53 to 8.8.8.8'"
    
    # Check existing allowed IPs in config
    local old_ips
    old_ips=$(grep "preauthenticated_users.*allow tcp port 443 to" "$config_file" 2>/dev/null | awk -F 'to ' '{print $2}' | tr -d "'" | sort -u)
    
    local dns_rule_1_exists
    dns_rule_1_exists=$(grep -c -F "$static_dns_rule_1" "$config_file" 2>/dev/null)
    
    # If IPs match and DNS rules exist, do nothing
    if [ "$current_ips" = "$old_ips" ] && [ "$dns_rule_1_exists" -gt 0 ]; then
        return 0
    fi
    
    echo "[DNS] Server IPs changed or rules missing. Updating NDS rules..." >> "$LOG_FILE"
    echo "[DNS] Old: $(echo $old_ips | tr '\n' ' ')" >> "$LOG_FILE"
    echo "[DNS] New: $(echo $current_ips | tr '\n' ' ')" >> "$LOG_FILE"

    # Remove old specific rules
    # Use sed to delete lines matching our pattern
    sed -i "/preauthenticated_users.*allow tcp port 443 to/d" "$config_file"
    sed -i "/preauthenticated_users.*allow tcp port 53 to 8.8.8.8/d" "$config_file"
    sed -i "/preauthenticated_users.*allow udp port 53 to 8.8.8.8/d" "$config_file"
    
    # Append new rules
    # Note: UCI is safer, but direct file edit is faster and used in user's script.
    # We will stick to file append for speed but ensure we don't break syntax.
    
    # Ensure we are inside the config file (append to end if necessary)
    # Ideally we should use uci, but user provided a sed/echo update script.
    # Let's try to use uci if possible, but for bulk list adds, uci command line is verbose.
    # We'll use the user's approach of appending to file, assuming standard OpenWrt config format.
    
    echo " $static_dns_rule_1" >> "$config_file"
    echo " $static_dns_rule_2" >> "$config_file"
    
    for ip in $current_ips; do
        if [ -n "$ip" ]; then
            echo " list preauthenticated_users 'allow tcp port 443 to $ip'" >> "$config_file"
        fi
    done
    
    # Reload NDS to apply changes
    /etc/init.d/nodogsplash reload >/dev/null 2>&1
    echo "[DNS] NDS rules updated and reloaded." >> "$LOG_FILE"
}
