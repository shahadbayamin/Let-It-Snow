#!/bin/bash
cd "$(dirname "$0")"
echo "❄️  بناء Snowfall..."
pkill -x Snowfall 2>/dev/null && sleep 1
if ! xcode-select -p >/dev/null 2>&1; then
  echo "أدوات المطورين غير مثبتة. بتطلع لك نافذة تثبيت، اضغط Install."
  xcode-select --install
  read -p "بعد ما يخلص التثبيت اضغط Enter للمتابعة..."
fi
if bash build.sh; then
  open Snowfall.app
  echo "✅ اشتغل! تلقى ❄︎ في شريط القوائم فوق."
else
  echo "❌ صار خطأ وقت البناء. انسخ الرسالة اللي فوق وأرسلها لي."
fi
read -p "اضغط Enter للإغلاق..."
