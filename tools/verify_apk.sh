#!/usr/bin/env bash
# 交付 APK 核对（T05）。
#
# 核对四件事：版本、签名、哈希、安装字节。
# 用法：tools/verify_apk.sh [apk路径] [设备序列号]
#
# 输出可直接贴进交付记录。任何一项对不上就退出码非 0。
#
# 交付包用哪个任务构建：
#   debug    → :TMessagesProj_AppStandalone:assembleAfatDebug
#   release  → :TMessagesProj_AppStandalone:assembleAfatStandalone
#
# 不要用 assembleAfatRelease——buildTypes 里没有 release，那个任务走默认
# release buildType，没有 signingConfig，产出的包 apksigner 报
# 「DOES NOT VERIFY: Missing META-INF/MANIFEST.MF」。实测踩过。

set -u
APK="${1:-TMessagesProj_AppStandalone/build/outputs/apk/afat/debug/app.apk}"
DEV="${2:-emulator-5554}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/orioneko-toolchain/android-sdk}"
ADB="$ANDROID_HOME/platform-tools/adb"
BT="$ANDROID_HOME/build-tools/36.0.0"
PKG="io.github.blancatora.orionekox.debug"

fail=0
say() { printf '%s\n' "$*"; }

if [ ! -f "$APK" ]; then
  say "✗ APK 不存在：$APK"
  exit 1
fi

say "=== 1. 文件 ==="
BYTES=$(stat -c %s "$APK")
MTIME=$(date -r "$APK" '+%Y-%m-%d %H:%M:%S')
say "路径：$APK"
say "字节：$BYTES"
say "修改：$MTIME"

say ""
say "=== 2. 版本 ==="
BADGING=$("$BT/aapt2" dump badging "$APK" 2>/dev/null | head -1)
PKGNAME=$(printf '%s' "$BADGING" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
VCODE=$(printf '%s' "$BADGING" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p")
VNAME=$(printf '%s' "$BADGING" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
say "包名：$PKGNAME"
say "versionCode：$VCODE"
say "versionName：$VNAME"
if [ "$PKGNAME" != "$PKG" ]; then
  say "✗ 包名不是预期的 $PKG"
  fail=1
fi

say ""
say "=== 3. 签名 ==="
CERTS=$("$BT/apksigner" verify --print-certs "$APK" 2>/dev/null)
DN=$(printf '%s' "$CERTS" | sed -n 's/^Signer #1 certificate DN: //p')
SHA256C=$(printf '%s' "$CERTS" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
say "证书 DN：$DN"
say "证书 SHA-256：$SHA256C"
if [ -z "$SHA256C" ]; then
  say "✗ 没有签名"
  fail=1
fi

say ""
say "=== 4. 哈希 ==="
LOCAL_SHA=$(sha256sum "$APK" | cut -d' ' -f1)
say "本地 SHA-256：$LOCAL_SHA"

say ""
say "=== 5. 安装字节 ==="
if ! "$ADB" -s "$DEV" get-state >/dev/null 2>&1; then
  say "（设备 $DEV 不在线，跳过安装核对）"
else
  DEVPATH=$("$ADB" -s "$DEV" shell pm path "$PKG" 2>/dev/null | sed 's/package://' | tr -d '\r' | head -1)
  if [ -z "$DEVPATH" ]; then
    say "（设备上没有安装 $PKG，跳过）"
  else
    DEV_SHA=$("$ADB" -s "$DEV" shell "sha256sum $DEVPATH" 2>/dev/null | cut -d' ' -f1 | tr -d '\r')
    DEV_BYTES=$("$ADB" -s "$DEV" shell "stat -c %s $DEVPATH" 2>/dev/null | tr -d '\r')
    say "设备路径：$DEVPATH"
    say "设备字节：$DEV_BYTES"
    say "设备 SHA-256：$DEV_SHA"
    if [ "$DEV_SHA" = "$LOCAL_SHA" ]; then
      say "✓ 设备与本地一致"
    else
      say "✗ 设备与本地不一致"
      fail=1
    fi
    if [ "$DEV_BYTES" != "$BYTES" ]; then
      say "✗ 字节数不一致（本地 $BYTES / 设备 $DEV_BYTES）"
      fail=1
    fi
  fi
fi

say ""
if [ "$fail" -eq 0 ]; then
  say "结果：全部通过"
else
  say "结果：有项目未通过"
fi
exit "$fail"
