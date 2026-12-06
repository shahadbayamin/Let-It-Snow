#!/bin/bash
echo "إزالة Let It Snow..."
pkill -x LetItSnow 2>/dev/null
PLIST="$HOME/Library/LaunchAgents/local.diy.letitsnow.plist"
launchctl unload "$PLIST" 2>/dev/null; rm -f "$PLIST"
rm -rf "/Applications/Let It Snow.app" 2>/dev/null || sudo rm -rf "/Applications/Let It Snow.app"
tccutil reset Accessibility local.diy.letitsnow >/dev/null 2>&1
echo "✅ انشال Let It Snow من الجهاز."
read -p "اضغط Enter للإغلاق..."
