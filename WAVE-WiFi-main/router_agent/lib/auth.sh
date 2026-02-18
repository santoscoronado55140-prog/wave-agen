#!/bin/sh
# auth.sh — Router authentication + API request wrapper

. /etc/wave-agent/config.conf

# Authenticate with server, get JWT token
authenticate() {
    local response
    response=$(curl -s -X POST "${SERVER_URL}/api/v1/router-agent/authenticate" \
        -H "Content-Type: application/json" \
        -d "{\"mac_address\": \"${ROUTER_ID}\", \"password\": \"${ROUTER_SECRET}\"}" \
        --connect-timeout 10 --max-time 15 2>/dev/null)
    
    if [ $? -ne 0 ]; then
        echo "[AUTH] Connection failed" >> "$LOG_FILE"
        return 1
    fi
    
    # Extract token using jq
    local token
    token=$(echo "$response" | jq -r '.access_token // empty' 2>/dev/null)
    
    if [ -z "$token" ]; then
        echo "[AUTH] Failed: $(echo "$response" | jq -r '.detail // "unknown error"' 2>/dev/null)" >> "$LOG_FILE"
        return 1
    fi
    
    echo "$token" > "$TOKEN_FILE"
    echo "[AUTH] Authenticated successfully" >> "$LOG_FILE"
    return 0
}

# Get current token
get_token() {
    if [ -f "$TOKEN_FILE" ]; then
        cat "$TOKEN_FILE"
    else
        echo ""
    fi
}

# API call wrapper with retry + auto-reauth
# Usage: api_call METHOD ENDPOINT [DATA]
api_call() {
    local method="$1"
    local endpoint="$2"
    local data="$3"
    local token
    local attempt=0
    local max_retries=5
    local response
    
    while [ $attempt -lt $max_retries ]; do
        token=$(get_token)
        
        if [ -z "$token" ]; then
            echo "[API] No token, authenticating..." >> "$LOG_FILE"
            authenticate || { sleep 5; attempt=$((attempt + 1)); continue; }
            token=$(get_token)
        fi
        
        if [ "$method" = "GET" ]; then
            response=$(curl -s -X GET "${SERVER_URL}${endpoint}" \
                -H "Authorization: Bearer ${token}" \
                -H "Content-Type: application/json" \
                --connect-timeout 10 --max-time 15 2>/dev/null)
        else
            response=$(curl -s -X POST "${SERVER_URL}${endpoint}" \
                -H "Authorization: Bearer ${token}" \
                -H "Content-Type: application/json" \
                -d "$data" \
                --connect-timeout 10 --max-time 15 2>/dev/null)
        fi
        
        local http_status=$?
        
        if [ $http_status -ne 0 ]; then
            echo "[API] Connection failed (attempt $((attempt + 1)))" >> "$LOG_FILE"
            attempt=$((attempt + 1))
            sleep $((attempt * 2))  # Exponential backoff: 2, 4, 6 sec
            continue
        fi
        
        # Check for auth error (401) — re-authenticate
        if echo "$response" | jq -e '.detail' 2>/dev/null | grep -qi "unauthorized\|invalid.*credentials\|token"; then
            echo "[API] Token expired, re-authenticating..." >> "$LOG_FILE"
            rm -f "$TOKEN_FILE"
            authenticate || { sleep 5; attempt=$((attempt + 1)); continue; }
            attempt=$((attempt + 1))
            continue
        fi
        
        echo "$response"
        return 0
    done
    
    echo "[API] All retries failed for ${endpoint}" >> "$LOG_FILE"
    return 1
}
