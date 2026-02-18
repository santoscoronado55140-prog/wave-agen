#!/bin/sh
# nds.sh — NoDogSplash control wrapper

. /etc/wave-agent/config.conf

# Trust a client (grant internet access)
nds_trust() {
    local mac="$1"
    if [ -z "$mac" ]; then
        echo "[NDS] ERROR: No MAC provided for trust" >> "$LOG_FILE"
        return 1
    fi
    
    ndsctl trust "$mac" 2>/dev/null
    local result=$?
    
    if [ $result -eq 0 ]; then
        echo "[NDS] Trusted: $mac" >> "$LOG_FILE"
    else
        echo "[NDS] Trust failed for: $mac (code: $result)" >> "$LOG_FILE"
    fi
    return $result
}

# Untrust a client (revoke internet access)
nds_untrust() {
    local mac="$1"
    if [ -z "$mac" ]; then
        echo "[NDS] ERROR: No MAC provided for untrust" >> "$LOG_FILE"
        return 1
    fi
    
    ndsctl untrust "$mac" 2>/dev/null
    local result=$?
    
    if [ $result -eq 0 ]; then
        echo "[NDS] Untrusted: $mac" >> "$LOG_FILE"
    else
        echo "[NDS] Untrust failed for: $mac (code: $result)" >> "$LOG_FILE"
    fi
    return $result
}

# Untrust all clients
nds_untrust_all() {
    # Get all trusted MACs from ndsctl status
    local macs
    macs=$(ndsctl status 2>/dev/null | grep -i "mac" | awk '{print $2}' | sort -u)
    
    local count=0
    for mac in $macs; do
        ndsctl untrust "$mac" 2>/dev/null && count=$((count + 1))
    done
    
    echo "[NDS] Untrusted all: $count clients" >> "$LOG_FILE"
    return 0
}

# Check if NoDogSplash is running
nds_is_running() {
    ndsctl status >/dev/null 2>&1
    return $?
}

# Get list of currently trusted/connected clients
nds_get_clients() {
    ndsctl json 2>/dev/null | jq -r '.clients[]? | "\(.mac)|\(.ip)|\(.name // "Unknown")"' 2>/dev/null
}

# Generate NDS splash page with redirect to WAVE WiFi portal
# This replaces NDS's built-in splash with our custom redirect.
# NDS replaces $clientmac and $clientip at runtime before serving.
setup_nds_splash() {
    local htdocs_dir="/etc/nodogsplash/htdocs"
    mkdir -p "$htdocs_dir"
    
    # Generate splash.html — NDS will replace $clientmac and $clientip at runtime
    cat > "$htdocs_dir/splash.html" << EOF
<!DOCTYPE html>
<html>
<head>
    <meta http-equiv="cache-control" content="no-cache, no-store, must-revalidate">
    <meta http-equiv="pragma" content="no-cache">
    <meta http-equiv="expires" content="0">
    <script>
        document.location.replace("${SERVER_URL}/portal/?gatewayname=${ROUTER_ID}&mac=\$clientmac&ip=\$clientip");
    </script>
</head>
<body>
    <p>Redirecting to WAVE WiFi Portal...</p>
</body>
</html>
EOF
    
    # Remove redirecturl from NDS config if set (splash.html handles redirect)
    uci delete nodogsplash.@nodogsplash[0].redirecturl 2>/dev/null && uci commit nodogsplash 2>/dev/null
    
    echo "[NDS] Splash page generated → ${SERVER_URL}/portal/?gatewayname=${ROUTER_ID}" >> "$LOG_FILE"
}
