#!/bin/sh
# install.sh — One-click installer for WAVE WiFi Router Agent on OpenWrt
# Usage: sh install.sh

echo "╔══════════════════════════════════════════╗"
echo "║   WAVE WiFi Router Agent Installer       ║"
echo "╚══════════════════════════════════════════╝"
echo ""

INSTALL_DIR="/etc/wave-agent"

# 1. Check if running on OpenWrt
if [ ! -f /etc/openwrt_release ]; then
    echo "[ERROR] This script is designed for OpenWrt devices only."
    exit 1
fi

echo "[1/7] Updating package list..."
opkg update

# 2. Install dependencies
echo "[2/7] Installing dependencies..."
opkg install curl jq sqlite3-cli nftables

# Check if NoDogSplash is installed
if ! opkg list-installed | grep -q nodogsplash; then
    echo ""
    echo "[WARNING] NoDogSplash is NOT installed."
    echo "  Install it with: opkg install nodogsplash"
    echo "  Or: opkg install opennds (OpenNDS fork)"
    echo ""
    read -p "Continue anyway? (y/n): " cont
    [ "$cont" != "y" ] && exit 1
fi

# 3. Create directory structure
echo "[3/7] Setting up agent directory..."
mkdir -p "$INSTALL_DIR/lib"
mkdir -p "$(dirname /var/run/wave-agent.pid)"

# 4. Copy files
echo "[4/7] Copying agent files..."

# Get the directory of the script
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

cp "$SCRIPT_DIR/config.conf" "$INSTALL_DIR/config.conf"
cp "$SCRIPT_DIR/agent.sh" "$INSTALL_DIR/agent.sh"
cp "$SCRIPT_DIR/watchdog.sh" "$INSTALL_DIR/watchdog.sh"
cp "$SCRIPT_DIR/lib/"*.sh "$INSTALL_DIR/lib/"

# Strip Windows CRLF line endings (critical for OpenWrt)
echo "  Fixing line endings (dos2unix)..."
sed -i 's/\r$//' "$INSTALL_DIR/agent.sh"
sed -i 's/\r$//' "$INSTALL_DIR/watchdog.sh"
sed -i 's/\r$//' "$INSTALL_DIR/config.conf"
sed -i 's/\r$//' "$INSTALL_DIR/lib/"*.sh

# Set permissions
chmod +x "$INSTALL_DIR/agent.sh"
chmod +x "$INSTALL_DIR/watchdog.sh"
chmod +x "$INSTALL_DIR/lib/"*.sh

# 5. Install init.d service
echo "[5/7] Installing init.d service..."
cp "$SCRIPT_DIR/init.d/wave-agent" /etc/init.d/wave-agent
sed -i 's/\r$//' /etc/init.d/wave-agent
chmod +x /etc/init.d/wave-agent

# 5.5 Clean up NDS config (splash.html approach — no redirecturl/gatewayname needed)
echo "  Cleaning NDS config for splash.html approach..."
uci delete nodogsplash.@nodogsplash[0].redirecturl 2>/dev/null
uci delete nodogsplash.@nodogsplash[0].gatewayname 2>/dev/null
uci delete nodogsplash.@nodogsplash[0].preauthenticated_users 2>/dev/null
uci commit nodogsplash 2>/dev/null

# 6. Configure cron watchdog
echo "[6/7] Setting up watchdog cron..."
# Add cron entry if not exists
if ! crontab -l 2>/dev/null | grep -q "wave-agent/watchdog.sh"; then
    (crontab -l 2>/dev/null; echo "*/1 * * * * /etc/wave-agent/watchdog.sh") | crontab -
    echo "  Watchdog cron added (runs every minute)"
fi

# 7. Done — prompt for configuration
echo "[7/7] Installation complete!"
echo ""
echo "╔══════════════════════════════════════════════╗"
echo "║  IMPORTANT: Configure before starting!       ║"
echo "╚══════════════════════════════════════════════╝"
echo ""
echo "  1. Edit the configuration file:"
echo "     vi $INSTALL_DIR/config.conf"
echo ""
echo "  2. Set these values:"
echo "     SERVER_URL=\"https://your-wave-wifi.onrender.com\""
echo "     ROUTER_ID=\"AA:BB:CC:DD:EE:FF\"  (your router MAC)"
echo "     ROUTER_SECRET=\"your-password\"    (Super Admin panel password)"
echo "     WAN_IFACE=\"pppoe-wan\"           (your WAN interface)"
echo ""
echo "  3. Start the agent:"
echo "     /etc/init.d/wave-agent enable"
echo "     /etc/init.d/wave-agent start"
echo ""
echo "  4. Check logs:"
echo "     tail -f /tmp/wave-agent.log"
echo ""
echo "  Done! The agent will auto-start on reboot."
