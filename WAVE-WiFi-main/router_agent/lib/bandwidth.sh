#!/bin/sh
# bandwidth.sh — Read WAN interface rx/tx and report to server

. /etc/wave-agent/config.conf
. /etc/wave-agent/lib/auth.sh
. /etc/wave-agent/lib/db.sh

# Previous values for delta calculation
PREV_RX=0
PREV_TX=0

# Read current interface bytes
get_interface_bytes() {
    local iface="$WAN_IFACE"
    local rx tx
    
    # Try /sys/class/net first (works for most interfaces)
    if [ -f "/sys/class/net/$iface/statistics/rx_bytes" ]; then
        rx=$(cat "/sys/class/net/$iface/statistics/rx_bytes" 2>/dev/null)
        tx=$(cat "/sys/class/net/$iface/statistics/tx_bytes" 2>/dev/null)
    else
        # Fallback: parse ifconfig or ip command
        rx=$(ip -s link show "$iface" 2>/dev/null | awk '/RX:/{getline; print $1}')
        tx=$(ip -s link show "$iface" 2>/dev/null | awk '/TX:/{getline; print $1}')
    fi
    
    echo "${rx:-0}|${tx:-0}"
}

# Initialize previous values
init_bandwidth() {
    local vals
    vals=$(get_interface_bytes)
    PREV_RX=$(echo "$vals" | cut -d'|' -f1)
    PREV_TX=$(echo "$vals" | cut -d'|' -f2)
}

# Report bandwidth delta to server
report_bandwidth() {
    local vals curr_rx curr_tx delta_rx delta_tx
    vals=$(get_interface_bytes)
    curr_rx=$(echo "$vals" | cut -d'|' -f1)
    curr_tx=$(echo "$vals" | cut -d'|' -f2)
    
    # Calculate delta
    delta_rx=$((curr_rx - PREV_RX))
    delta_tx=$((curr_tx - PREV_TX))
    
    # Handle counter reset (interface bounce / reboot)
    if [ "$delta_rx" -lt 0 ]; then
        delta_rx=$curr_rx
    fi
    if [ "$delta_tx" -lt 0 ]; then
        delta_tx=$curr_tx
    fi
    
    # Update previous
    PREV_RX=$curr_rx
    PREV_TX=$curr_tx
    
    # Store locally
    db_update_bandwidth "$delta_rx" "$delta_tx"
    
    # Send to server
    if [ "$delta_rx" -gt 0 ] || [ "$delta_tx" -gt 0 ]; then
        api_call POST "/api/v1/router-agent/bandwidth-ingest" \
            "{\"rx_bytes\": $delta_rx, \"tx_bytes\": $delta_tx}" >/dev/null
    fi
}
