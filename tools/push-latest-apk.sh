#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -lt 1 || "$#" -gt 2 || -z "$1" || "$1" == -* ]]; then
  echo "用法 tools/push-latest-apk.sh <设备序列号> [apk路径]" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SERIAL="$1"
APK="${2:-$ROOT/flutter/build/app/outputs/flutter-apk/app-debug.apk}"
: "${ANDROID_HOME:?请设置 ANDROID_HOME}"
ADB="$ANDROID_HOME/platform-tools/adb"

BADGING=$("$ANDROID_HOME/build-tools/36.0.0/aapt2" dump badging "$APK")
PACKAGE=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<< "$BADGING")
case "$PACKAGE" in
  io.github.blancatora.orionekox|io.github.blancatora.orionekox.debug) ;;
  *)
    echo "APK 包名不符合 OrionekoX 的构建配置" >&2
    exit 1
    ;;
esac

"$ADB" -s "$SERIAL" install -r "$APK"
"$ROOT/tools/verify_apk.sh" "$APK" "$SERIAL"
LAUNCH=$("$ADB" -s "$SERIAL" shell am start -W -n "$PACKAGE/io.github.blancatora.orionekox.MainActivity")
printf '%s\n' "$LAUNCH"
if ! grep -q '^Status: ok[[:space:]]*$' <<< "$LAUNCH"; then
  echo "无法在设备 $SERIAL 启动 $PACKAGE" >&2
  exit 1
fi
