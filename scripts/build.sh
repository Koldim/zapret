#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/app/Sources"
DIST="$ROOT/dist"
APP="$DIST/Zapret.app"
MACOS="$APP/Contents/MacOS"

echo "→ Building Zapret.app"

rm -rf "$APP"
mkdir -p "$MACOS"

swiftc \
  -O \
  -parse-as-library \
  -target arm64-apple-macos14.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  -framework SwiftUI \
  -framework AppKit \
  -framework Network \
  -o "$MACOS/Zapret" \
  "$SRC/ZapretApp.swift" \
  "$SRC/ContentView.swift" \
  "$SRC/EngineController.swift" \
  "$SRC/PacServer.swift"

cp "$ROOT/app/Info.plist" "$APP/Contents/Info.plist"

cat > "$APP/Contents/PkgInfo" <<'EOF'
APPL????
EOF

chmod +x "$MACOS/Zapret"

echo "✓ Built: $APP"
echo "  Open with: open \"$APP\""
