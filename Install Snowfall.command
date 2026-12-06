#!/bin/bash
# Installs Snowfall into Applications and starts it automatically when you log in.
cd "$(dirname "$0")"
echo "❄️  تثبيت Snowfall..."

# Build first if the app isn't here yet
if [ ! -d "Snowfall.app" ]; then
  bash build.sh || { echo "❌ صار خطأ وقت البناء."; read -p "اضغط Enter للإغلاق..."; exit 1; }
fi

pkill -x Snowfall 2>/dev/null && sleep 1

# Copy to /Applications (asks for your Mac password only if needed)
if ! (rm -rf /Applications/Snowfall.app && cp -R Snowfall.app /Applications/) 2>/dev/null; then
  echo "يحتاج كلمة سر الماك عشان ينسخ التطبيق إلى Applications:"
  sudo rm -rf /Applications/Snowfall.app && sudo cp -R Snowfall.app /Applications/ && sudo chown -R "$USER" /Applications/Snowfall.app
fi
touch /Applications/Snowfall.app

# Start at login
mkdir -p "$HOME/Library/LaunchAgents"
PLIST="$HOME/Library/LaunchAgents/local.diy.snowfall.plist"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>local.diy.snowfall</string>
    <key>ProgramArguments</key>
    <array><string>/usr/bin/open</string><string>-a</string><string>/Applications/Snowfall.app</string></array>
    <key>RunAtLoad</key><true/>
</dict>
</plist>
PL
launchctl unload "$PLIST" 2>/dev/null
launchctl load "$PLIST" 2>/dev/null

# New location = new app to macOS: clear the old permission so it can be granted again
tccutil reset Accessibility local.diy.snowfall >/dev/null 2>&1

open /Applications/Snowfall.app
echo ""
echo "✅ انثبّت Snowfall في مجلد Applications، وبيشتغل لحاله كل ما تفتح الجهاز."
echo "   إذا طلب إذن Accessibility، فعّله عشان الثلج يطلع فوق الـ Dock."
read -p "اضغط Enter للإغلاق..."
