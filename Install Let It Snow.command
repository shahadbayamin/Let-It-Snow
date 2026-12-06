#!/bin/bash
# Installs Let It Snow into Applications and starts it automatically when you log in.
cd "$(dirname "$0")"
echo "❄️  تثبيت Let It Snow..."

if [ ! -d "Let It Snow.app" ]; then
  bash build.sh || { echo "❌ صار خطأ وقت البناء."; read -p "اضغط Enter للإغلاق..."; exit 1; }
fi

pkill -x LetItSnow 2>/dev/null; pkill -x Snowfall 2>/dev/null; sleep 1

# Remove the older "Snowfall" install, if there is one
OLD="$HOME/Library/LaunchAgents/local.diy.snowfall.plist"
if [ -f "$OLD" ]; then launchctl unload "$OLD" 2>/dev/null; rm -f "$OLD"; fi
[ -d /Applications/Snowfall.app ] && { rm -rf /Applications/Snowfall.app 2>/dev/null || sudo rm -rf /Applications/Snowfall.app; }
tccutil reset Accessibility local.diy.snowfall >/dev/null 2>&1

DEST="/Applications/Let It Snow.app"
if ! (rm -rf "$DEST" && cp -R "Let It Snow.app" /Applications/) 2>/dev/null; then
  echo "يحتاج كلمة سر الماك عشان ينسخ التطبيق إلى Applications:"
  sudo rm -rf "$DEST" && sudo cp -R "Let It Snow.app" /Applications/ && sudo chown -R "$USER" "$DEST"
fi
touch "$DEST"

mkdir -p "$HOME/Library/LaunchAgents"
PLIST="$HOME/Library/LaunchAgents/local.diy.letitsnow.plist"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>local.diy.letitsnow</string>
    <key>ProgramArguments</key>
    <array><string>/usr/bin/open</string><string>-a</string><string>/Applications/Let It Snow.app</string></array>
    <key>RunAtLoad</key><true/>
</dict>
</plist>
PL
launchctl unload "$PLIST" 2>/dev/null
launchctl load "$PLIST" 2>/dev/null

tccutil reset Accessibility local.diy.letitsnow >/dev/null 2>&1

open "$DEST"
echo ""
echo "✅ انثبّت Let It Snow في مجلد Applications، وبيشتغل لحاله كل ما تفتح الجهاز."
echo "   إذا طلب إذن Accessibility، فعّله عشان الثلج يطلع فوق الـ Dock."
read -p "اضغط Enter للإغلاق..."
