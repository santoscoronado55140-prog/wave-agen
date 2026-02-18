#!/bin/sh
# speed_limit.sh — QoS over nftables for per-client speed limiting
# Lightweight, native OpenWrt. No tc overhead.

. /etc/wave-agent/config.conf

NFT_TABLE="wave_qos"

# Initialize nftables QoS table
init_qos() {
    # Create the wave_qos table and chain if not exists
    nft list table inet "$NFT_TABLE" >/dev/null 2>&1
    if [ $? -ne 0 ]; then
        nft add table inet "$NFT_TABLE"
        nft add chain inet "$NFT_TABLE" download '{ type filter hook forward priority 0; policy accept; }'
        nft add chain inet "$NFT_TABLE" upload '{ type filter hook forward priority 0; policy accept; }'
        echo "[QoS] nftables QoS table created" >> "$LOG_FILE"
    fi

    # Disable conflicting nft-qos service if active
    if /etc/init.d/nft-qos enabled 2>/dev/null; then
        /etc/init.d/nft-qos stop 2>/dev/null
        /etc/init.d/nft-qos disable 2>/dev/null
        echo "[QoS] Disabled conflicting nft-qos service" >> "$LOG_FILE"
    fi
}

# Set speed limit for a specific MAC address
# Usage: set_speed_limit MAC DOWNLOAD_KBPS UPLOAD_KBPS
set_speed_limit() {
    local mac="$1"
    local dl_kbps="$2"
    local ul_kbps="$3"
    
    if [ -z "$mac" ] || [ -z "$dl_kbps" ]; then
        echo "[QoS] ERROR: Missing MAC or speed" >> "$LOG_FILE"
        return 1
    fi
    
    init_qos
    
    # Remove existing rules for this MAC (if any)
    remove_speed_limit "$mac" 2>/dev/null
    
    # Convert kbps to bytes/sec for nftables rate limiting
    local dl_bytes=$((dl_kbps * 128))  # kbps to bytes/sec (kbps/8*1024)
    local ul_bytes=$((ul_kbps * 128))
    
    # Add download limit (traffic going TO the client)
    nft add rule inet "$NFT_TABLE" download ether daddr "$mac" limit rate over "${dl_bytes}" bytes/second drop \
        comment "\"wave_dl_${mac}\""
    
    # Add upload limit (traffic coming FROM the client)
    nft add rule inet "$NFT_TABLE" upload ether saddr "$mac" limit rate over "${ul_bytes}" bytes/second drop \
        comment "\"wave_ul_${mac}\""
    
    echo "[QoS] Speed limit set: $mac → DL:${dl_kbps}kbps UL:${ul_kbps}kbps" >> "$LOG_FILE"
    return 0
}

# Remove speed limit for a specific MAC
remove_speed_limit() {
    local mac="$1"
    
    if [ -z "$mac" ]; then
        return 1
    fi
    
    # Find and delete rules by comment (handle format)
    local handle
    
    # Remove download rule
    handle=$(nft -a list chain inet "$NFT_TABLE" download 2>/dev/null | \
        grep "wave_dl_${mac}" | grep -oE 'handle [0-9]+' | awk '{print $2}')
    if [ -n "$handle" ]; then
        nft delete rule inet "$NFT_TABLE" download handle "$handle"
    fi
    
    # Remove upload rule
    handle=$(nft -a list chain inet "$NFT_TABLE" upload 2>/dev/null | \
        grep "wave_ul_${mac}" | grep -oE 'handle [0-9]+' | awk '{print $2}')
    if [ -n "$handle" ]; then
        nft delete rule inet "$NFT_TABLE" upload handle "$handle"
    fi
    
    echo "[QoS] Speed limit removed: $mac" >> "$LOG_FILE"
    return 0
}

# Remove all speed limits
remove_all_speed_limits() {
    nft flush table inet "$NFT_TABLE" 2>/dev/null
    nft delete table inet "$NFT_TABLE" 2>/dev/null
    echo "[QoS] All speed limits removed" >> "$LOG_FILE"
}
