#!/bin/bash
# Builds Let It Snow and packs it into LetItSnow.zip, ready to upload as a download.
cd "$(dirname "$0")"
echo "❄️  تجهيز نسخة للتحميل..."
if bash build.sh; then
  rm -f LetItSnow.zip Snowfall.zip
  ditto -c -k --keepParent "Let It Snow.app" LetItSnow.zip
  echo ""
  echo "✅ جاهز: LetItSnow.zip"
  lipo -archs "Let It Snow.app/Contents/MacOS/LetItSnow"
else
  echo "❌ صار خطأ وقت البناء. انسخ الرسالة اللي فوق وأرسلها لي."
fi
read -p "اضغط Enter للإغلاق..."
