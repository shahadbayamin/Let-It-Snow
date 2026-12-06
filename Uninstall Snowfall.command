#!/bin/bash
echo "إزالة Snowfall..."
pkill -x Snowfall 2>/dev/null
PLIST="$HOME/Library/LaunchAgents/local.diy.snowfall.plist"
launchctl unload "$PLIST" 2>/dev/null; rm -f "$PLIST"
rm -rf /Applications/Snowfall.app 2>/dev/null || sudo rm -rf /Applications/Snowfall.app
tccutil reset Accessibility local.diy.snowfall >/dev/null 2>&1
echo "✅ انشال Snowfall من الجهاز."
read -p "اضغط Enter للإغلاق..."
