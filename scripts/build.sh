#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="${QUICKBAR_APP_PATH:-/Applications/QuickBar.app}"
INSTALL_AGENT=0
RELAUNCH=0
UNIVERSAL=0

for arg in "$@"; do
  case "$arg" in
    --install-agent) INSTALL_AGENT=1 ;;
    --relaunch) RELAUNCH=1 ;;
    --universal) UNIVERSAL=1 ;;
    -h|--help)
      echo "用法: $0 [--universal] [--install-agent] [--relaunch]"
      exit 0
      ;;
  esac
done

SWIFT_SOURCES=(
  "$ROOT_DIR/Sources/Config.swift"
  "$ROOT_DIR/Sources/HistoryStore.swift"
  "$ROOT_DIR/Sources/TextCapture.swift"
  "$ROOT_DIR/Sources/Engines.swift"
  "$ROOT_DIR/Sources/FloatingPanel.swift"
  "$ROOT_DIR/Sources/SettingsWindow.swift"
  "$ROOT_DIR/Sources/AppMain.swift"
)

SWIFT_FRAMEWORKS=(
  -framework AppKit
  -framework ApplicationServices
  -framework Carbon
  -framework QuartzCore
)

mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"

if [ "$UNIVERSAL" -eq 1 ]; then
  echo "==> 编译 QuickBar (Universal 2: arm64 + x86_64)..."
  TMP_BIN_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_BIN_DIR"' EXIT
  swiftc -O -parse-as-library -target arm64-apple-macosx13.0 \
    "${SWIFT_FRAMEWORKS[@]}" "${SWIFT_SOURCES[@]}" \
    -o "$TMP_BIN_DIR/QuickBar-arm64"
  swiftc -O -parse-as-library -target x86_64-apple-macosx13.0 \
    "${SWIFT_FRAMEWORKS[@]}" "${SWIFT_SOURCES[@]}" \
    -o "$TMP_BIN_DIR/QuickBar-x86_64"
  lipo -create -output "$APP_PATH/Contents/MacOS/QuickBar" \
    "$TMP_BIN_DIR/QuickBar-arm64" \
    "$TMP_BIN_DIR/QuickBar-x86_64"
else
  echo "==> 编译 QuickBar (Swift 原生二进制)..."
  swiftc -O -parse-as-library \
    "${SWIFT_FRAMEWORKS[@]}" "${SWIFT_SOURCES[@]}" \
    -o "$APP_PATH/Contents/MacOS/QuickBar"
fi

cp "$ROOT_DIR/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Resources/translator.py" "$APP_PATH/Contents/Resources/translator.py"
chmod +x "$APP_PATH/Contents/Resources/translator.py"

echo "==> 本地签名 $APP_PATH..."
codesign --force --deep --sign - --identifier com.local.quickbar "$APP_PATH"
touch "$APP_PATH"
plutil -lint "$APP_PATH/Contents/Info.plist" >/dev/null

if [ "$INSTALL_AGENT" -eq 1 ]; then
  PLIST="$HOME/Library/LaunchAgents/com.local.quickbar.plist"
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>com.local.quickbar</string>
	<key>ProgramArguments</key>
	<array>
		<string>${APP_PATH}/Contents/MacOS/QuickBar</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>Crashed</key>
		<true/>
	</dict>
	<key>ProcessType</key>
	<string>Interactive</string>
	<key>StandardOutPath</key>
	<string>${HOME}/Library/Logs/quickbar.log</string>
	<key>StandardErrorPath</key>
	<string>${HOME}/Library/Logs/quickbar.log</string>
</dict>
</plist>
EOF
  plutil -lint "$PLIST" >/dev/null
  DOMAIN="gui/$(id -u)"
  launchctl enable "$DOMAIN/com.local.quickbar" 2>/dev/null || true
  if launchctl print "$DOMAIN/com.local.quickbar" >/dev/null 2>&1; then
    launchctl bootout "$DOMAIN/com.local.quickbar" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      launchctl print "$DOMAIN/com.local.quickbar" >/dev/null 2>&1 || break
      sleep 0.2
    done
  fi
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "==> 已安装并启动 LaunchAgent: $PLIST"
elif [ "$RELAUNCH" -eq 1 ]; then
  DOMAIN="gui/$(id -u)"
  if launchctl print "$DOMAIN/com.local.quickbar" >/dev/null 2>&1; then
    launchctl kickstart -k "$DOMAIN/com.local.quickbar"
    echo "==> 已重启 LaunchAgent: com.local.quickbar"
  else
    pkill -x QuickBar 2>/dev/null || true
    open -a "$APP_PATH"
    echo "==> 已重启 $APP_PATH"
  fi
fi

echo "==> 完成：$APP_PATH ($(du -sh "$APP_PATH/Contents/MacOS/QuickBar" | awk '{print $1}'))"
