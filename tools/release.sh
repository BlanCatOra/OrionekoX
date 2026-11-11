#!/usr/bin/env bash
# 发版：构建 release 包 → 校验 → 上传 → 装真机。
#
# 用法：tools/release.sh <version> [--publish]
#   version 形如 2.5.4
#   --publish  真的上传到 GitHub Release（不加只构建 + 校验）
set -euo pipefail

VERSION="${1:?用法: tools/release.sh <version> [--publish]}"
PUBLISH="${2:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# 工具链路径从环境变量读，不写死机器路径。
: "${JAVA_HOME:?请先 export JAVA_HOME}"
: "${ANDROID_HOME:?请先 export ANDROID_HOME}"
export JAVA_HOME ANDROID_HOME
ADB="$ANDROID_HOME/platform-tools/adb"
# 目标设备：OX_DEVICE 指定；不指定就用第一个在线设备。
DEV="${OX_DEVICE:-}"

OUT="dist/release-$VERSION"
mkdir -p "$OUT"

echo "== 1/5 构建 release 双架构 =="
./gradlew :TMessagesProj_AppStandalone:assembleAfatStandalone

echo "== 2/5 构建 release arm64 =="
./gradlew :TMessagesProj_AppStandalone:assembleAfatArm64Standalone

DUAL="$OUT/OrionekoX-$VERSION-arm64-v8a_x86_64.apk"
ARM="$OUT/OrionekoX-$VERSION-arm64-v8a.apk"
cp TMessagesProj_AppStandalone/build/outputs/apk/afat/standalone/app.apk "$DUAL"
cp TMessagesProj_AppStandalone/build/outputs/apk/afatArm64/standalone/app.apk "$ARM"
(cd "$OUT" && sha256sum *.apk > SHA256SUMS.txt)

echo "== 3/5 校验（签名 / 包名 / 非 debuggable）=="
python3 tools/publish-release.py "$VERSION" "$DUAL" "$ARM" "$OUT/notes.md" 2>&1 || true
for f in "$DUAL" "$ARM"; do
  "$ANDROID_HOME/build-tools/35.0.0/apksigner" verify "$f" >/dev/null \
    || { echo "签名校验失败: $f"; exit 1; }
  BADGING=$("$ANDROID_HOME/build-tools/35.0.0/aapt2" dump badging "$f")
  echo "$BADGING" | grep -q "application-debuggable" \
    && { echo "debuggable 包不能发: $f"; exit 1; }
  echo "$BADGING" | grep -q "versionName='$VERSION'" \
    || { echo "版本号不对: $f"; exit 1; }
  echo "  ✓ $(basename "$f")"
done

if [ "$PUBLISH" != "--publish" ]; then
  echo "== 完成（未上传，加 --publish 才发）=="
  exit 0
fi

echo "== 4/5 上传到 GitHub Release =="
gh release view "v$VERSION" -R BlanCatOra/OrionekoX >/dev/null 2>&1 \
  || gh release create "v$VERSION" -R BlanCatOra/OrionekoX \
       --title "OrionekoX $VERSION" --notes-file "$OUT/notes.md"
gh release upload "v$VERSION" -R BlanCatOra/OrionekoX \
  "$DUAL" "$ARM" "$OUT/SHA256SUMS.txt" --clobber

echo "== 5/5 装到设备 =="
if [ -z "$DEV" ]; then
  DEV="$("$ADB" devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
fi
if [ -n "$DEV" ] && "$ADB" -s "$DEV" get-state >/dev/null 2>&1; then
  echo "  目标设备: $DEV"
  "$ADB" -s "$DEV" install -r -d -g "$DUAL"
  "$ADB" -s "$DEV" shell "dumpsys package io.github.blancatora.orionekox | grep versionName"
else
  echo "  没有在线设备，跳过安装"
fi

echo "== 完成 =="
