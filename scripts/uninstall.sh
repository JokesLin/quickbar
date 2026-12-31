#!/usr/bin/env bash
set -euo pipefail

DOMAIN="gui/$(id -u)"
PLIST="$HOME/Library/LaunchAgents/com.local.quickbar.plist"
APP_PATH="${QUICKBAR_APP_PATH:-/Applications/QuickBar.app}"

launchctl disable "$DOMAIN/com.local.quickbar" 2>/dev/null || true
launchctl bootout "$DOMAIN/com.local.quickbar" 2>/dev/null || true
rm -f "$PLIST"
pkill -x QuickBar 2>/dev/null || true
rm -rf "$APP_PATH"

echo "已卸载 QuickBar（配置与历史保留在 ~/.config/quickbar，如需彻底删除请手动清理）。"
