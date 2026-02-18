#!/bin/sh
# db.sh — Persistent local SQLite database for active sessions + bandwidth

. /etc/wave-agent/config.conf

# Initialize database tables
db_init() {
    mkdir -p "$(dirname "$DB_PATH")"
    
    sqlite3 "$DB_PATH" <<'EOF'
CREATE TABLE IF NOT EXISTS sessions (
    mac TEXT PRIMARY KEY,
    ip TEXT,
    speed_limit TEXT DEFAULT 'Unlimited',
    expiry_date TEXT,
    voucher_code TEXT,
    voucher_id TEXT,
    connected_at TEXT DEFAULT (datetime('now')),
    validity_days INTEGER
);

CREATE TABLE IF NOT EXISTS bandwidth (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    rx_bytes INTEGER DEFAULT 0,
    tx_bytes INTEGER DEFAULT 0,
    last_updated TEXT DEFAULT (datetime('now'))
);

INSERT OR IGNORE INTO bandwidth (id, rx_bytes, tx_bytes) VALUES (1, 0, 0);
EOF
    echo "[DB] Database initialized at $DB_PATH" >> "$LOG_FILE"
}

# Add or update a session
db_add_session() {
    local mac="$1" ip="$2" speed_limit="$3" expiry_date="$4" voucher_code="$5" voucher_id="$6" validity_days="$7"
    
    sqlite3 "$DB_PATH" "INSERT OR REPLACE INTO sessions (mac, ip, speed_limit, expiry_date, voucher_code, voucher_id, connected_at, validity_days) VALUES ('$mac', '$ip', '$speed_limit', '$expiry_date', '$voucher_code', '$voucher_id', datetime('now'), $validity_days);"
    echo "[DB] Session added: $mac" >> "$LOG_FILE"
}

# Remove a session by MAC
db_remove_session() {
    local mac="$1"
    sqlite3 "$DB_PATH" "DELETE FROM sessions WHERE mac='$mac';"
    echo "[DB] Session removed: $mac" >> "$LOG_FILE"
}

# Remove all sessions
db_remove_all_sessions() {
    sqlite3 "$DB_PATH" "DELETE FROM sessions;"
    echo "[DB] All sessions cleared" >> "$LOG_FILE"
}

# Get all active sessions (for recovery)
db_get_all_sessions() {
    sqlite3 -separator '|' "$DB_PATH" "SELECT mac, ip, speed_limit, expiry_date, voucher_code, voucher_id, validity_days FROM sessions;"
}

# Check if a session exists
db_session_exists() {
    local mac="$1"
    local count
    count=$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM sessions WHERE mac='$mac';")
    [ "$count" -gt 0 ]
}

# Get expired sessions (expiry_date < now)
db_get_expired_sessions() {
    sqlite3 -separator '|' "$DB_PATH" "SELECT mac FROM sessions WHERE expiry_date IS NOT NULL AND datetime(expiry_date) < datetime('now');"
}

# Store bandwidth reading
db_update_bandwidth() {
    local rx="$1" tx="$2"
    sqlite3 "$DB_PATH" "UPDATE bandwidth SET rx_bytes=rx_bytes+$rx, tx_bytes=tx_bytes+$tx, last_updated=datetime('now') WHERE id=1;"
}

# Get cumulative bandwidth
db_get_bandwidth() {
    sqlite3 -separator '|' "$DB_PATH" "SELECT rx_bytes, tx_bytes FROM bandwidth WHERE id=1;"
}

# Reset bandwidth counters
db_reset_bandwidth() {
    sqlite3 "$DB_PATH" "UPDATE bandwidth SET rx_bytes=0, tx_bytes=0, last_updated=datetime('now') WHERE id=1;"
}

# Destroy DB (for full reset)
db_destroy() {
    rm -f "$DB_PATH"
    echo "[DB] Database destroyed" >> "$LOG_FILE"
}
