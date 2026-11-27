#!/bin/sh
# Builds Thock.app (Apple Silicon + Intel) into ./build. Run it with: open build/Thock.app
set -e
cd "$(dirname "$0")"
APP=build/Thock.app
TMP=$(mktemp -d)
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" -o "$TMP/Thock-$ARCH" Sources/*.swift
done
lipo -create "$TMP/Thock-arm64" "$TMP/Thock-x86_64" -output "$APP/Contents/MacOS/Thock"
rm -rf "$TMP"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Thock</string>
  <key>CFBundleDisplayName</key><string>Thock</string>
  <key>CFBundleIdentifier</key><string>local.thock.keysounds</string>
  <key>CFBundleExecutable</key><string>Thock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Sign with your Apple Development certificate when you have one, so macOS keeps the
# Input Monitoring permission across rebuilds. Without one it falls back to ad-hoc signing.
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -1)
codesign --force --sign "${IDENTITY:--}" "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Signed with: ${IDENTITY:-ad-hoc}"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Thock"))"
ditto -c -k --keepParent "$APP" build/Thock.zip
echo "Packaged build/Thock.zip ($(du -h build/Thock.zip | cut -f1))"
