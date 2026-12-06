#!/bin/bash
# Builds "Let It Snow.app" next to this script.
set -e
cd "$(dirname "$0")"

APP="Let It Snow.app"
rm -rf "$APP" "Snowfall.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true

echo "Compiling..."
# Universal app: runs on Intel and Apple Silicon. Falls back to this Mac's type if one fails.
TMP="$(mktemp -d)"
if swiftc -O LetItSnow.swift -target x86_64-apple-macos12 -o "$TMP/x86" -framework Cocoa &&
   swiftc -O LetItSnow.swift -target arm64-apple-macos12  -o "$TMP/arm" -framework Cocoa; then
  lipo -create "$TMP/x86" "$TMP/arm" -output "$APP/Contents/MacOS/LetItSnow"
else
  echo "(building for this Mac only)"
  swiftc -O LetItSnow.swift -o "$APP/Contents/MacOS/LetItSnow" -framework Cocoa
fi
rm -rf "$TMP"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>LetItSnow</string>
    <key>CFBundleIdentifier</key><string>local.diy.letitsnow</string>
    <key>CFBundleName</key><string>Let It Snow</string>
    <key>CFBundleDisplayName</key><string>Let It Snow</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

touch "$APP"   # let Finder pick up the new icon
codesign --force --sign - "$APP" 2>/dev/null || true
# The new build is a different app to macOS: clear the old Accessibility entry so it can be granted again.
tccutil reset Accessibility local.diy.letitsnow >/dev/null 2>&1 || true
echo "Done! Run it with:  open \"$APP\""
