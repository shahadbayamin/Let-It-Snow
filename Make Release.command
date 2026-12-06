#!/bin/bash
# Builds Snowfall and packs it into Snowfall.zip, ready to upload as a download.
cd "$(dirname "$0")"
echo "❄️  تجهيز نسخة للتحميل..."
if bash build.sh; then
  rm -f Snowfall.zip
  ditto -c -k --keepParent Snowfall.app Snowfall.zip
  echo ""
  echo "✅ جاهز: Snowfall.zip"
  lipo -archs Snowfall.app/Contents/MacOS/Snowfall
else
  echo "❌ صار خطأ وقت البناء. انسخ الرسالة اللي فوق وأرسلها لي."
fi
read -p "اضغط Enter للإغلاق..."
