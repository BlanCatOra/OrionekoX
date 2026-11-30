#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -gt 2 || ( "$#" -eq 2 && ( -z "$2" || "$2" == -* ) ) ]]; then
  echo "用法 tools/verify_apk.sh [apk路径] [设备序列号]" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APK="${1:-$ROOT/flutter/build/app/outputs/flutter-apk/app-debug.apk}"
SERIAL="${2:-}"
: "${ANDROID_HOME:?请设置 ANDROID_HOME}"
BT="$ANDROID_HOME/build-tools/36.0.0"

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[ -f "$APK" ] || fail "找不到 APK $APK"

BADGING=$("$BT/aapt2" dump badging "$APK")
PACKAGE=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<< "$BADGING")
VERSION_CODE=$(sed -n "s/^package: .*versionCode='\([^']*\)'.*/\1/p" <<< "$BADGING")
VERSION_NAME=$(sed -n "s/^package: .*versionName='\([^']*\)'.*/\1/p" <<< "$BADGING")
ABIS=$(sed -n 's/^native-code: //p' <<< "$BADGING")
DEBUGGABLE=false
if grep -qx 'application-debuggable' <<< "$BADGING"; then
  DEBUGGABLE=true
fi
case "$PACKAGE:$DEBUGGABLE" in
  io.github.blancatora.orionekox:false|io.github.blancatora.orionekox.debug:true) ;;
  *) fail "APK 包名或调试标记不符合 OrionekoX 的构建配置" ;;
esac
[[ "$VERSION_CODE" =~ ^[0-9]+$ && -n "$VERSION_NAME" ]] || fail "无法读取 APK 版本"
if [[ "$DEBUGGABLE" == true ]]; then
  python3 - "$APK" <<'PY' || fail "调试 APK 缺少 Flutter 入口"
import sys
from zipfile import ZipFile

with ZipFile(sys.argv[1]) as apk:
    try:
        entry = apk.getinfo("assets/flutter_assets/kernel_blob.bin")
    except KeyError:
        sys.exit(1)
    sys.exit(0 if entry.file_size > 0 else 1)
PY
fi

CERTS=$("$BT/apksigner" verify --print-certs "$APK")
CERT_SHA=$(sed -n 's/^Signer #1 certificate SHA-256 digest: //p' <<< "$CERTS")
[[ "$CERT_SHA" =~ ^[[:xdigit:]]{64}$ ]] || fail "无法读取 APK 签名证书的 SHA-256"

BYTES=$(stat -c %s -- "$APK")
CHECKSUM=$(sha256sum < "$APK")
SHA=${CHECKSUM%% *}
printf 'APK %s\n包名 %s\nversionName=%s\nversionCode=%s\ndebuggable=%s\nABI %s\n' \
  "$APK" "$PACKAGE" "$VERSION_NAME" "$VERSION_CODE" "$DEBUGGABLE" "$ABIS"
printf '字节数 %s\n签名证书 SHA-256 %s\nAPK SHA-256 %s\n' "$BYTES" "$CERT_SHA" "$SHA"

if [ -n "$SERIAL" ]; then
  ADB="$ANDROID_HOME/platform-tools/adb"
  if [ "$("$ADB" -s "$SERIAL" get-state)" != "device" ]; then
    fail "设备 $SERIAL 未在线"
  fi

  PATHS=$("$ADB" -s "$SERIAL" shell pm path "$PACKAGE")
  DEVICE_APK=$(sed -n -e 's/\r$//' -e '/^package:\/.*\/base\.apk$/s/^package://p' <<< "$PATHS")
  [[ -n "$DEVICE_APK" && "$DEVICE_APK" != *$'\n'* && "$DEVICE_APK" != *"'"* ]] \
    || fail "无法读取 $PACKAGE 在指定设备上的 APK 路径"

  DETAILS=$("$ADB" -s "$SERIAL" shell dumpsys package "$PACKAGE" | tr -d '\r')
  DEVICE_CODE=$(sed -n 's/^[[:space:]]*versionCode=\([0-9]*\).*/\1/p' <<< "$DETAILS")
  DEVICE_NAME=$(sed -n 's/^[[:space:]]*versionName=//p' <<< "$DETAILS")
  printf '设备 %s\n已安装 versionName=%s\n已安装 versionCode=%s\n' \
    "$SERIAL" "$DEVICE_NAME" "$DEVICE_CODE"
  [ "$DEVICE_CODE" = "$VERSION_CODE" ] && [ "$DEVICE_NAME" = "$VERSION_NAME" ] \
    || fail "设备上的版本与本地 APK 不一致"

  DEVICE_FILE=$("$ADB" -s "$SERIAL" shell "stat -c %s '$DEVICE_APK' && sha256sum '$DEVICE_APK'" | tr -d '\r')
  DEVICE_BYTES=${DEVICE_FILE%%$'\n'*}
  DEVICE_CHECKSUM=${DEVICE_FILE#*$'\n'}
  DEVICE_SHA=${DEVICE_CHECKSUM%% *}
  printf '已安装字节数 %s\n已安装 APK SHA-256 %s\n' "$DEVICE_BYTES" "$DEVICE_SHA"
  [ "$DEVICE_BYTES" = "$BYTES" ] && [ "$DEVICE_SHA" = "$SHA" ] \
    || fail "设备上的 APK 与本地文件不一致"
fi
