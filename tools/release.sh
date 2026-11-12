#!/usr/bin/env bash
# 正式候选四包构建、强校验与受控发版脚本（S10 / D11 硬闸版）。
#
# 用法：
#   tools/release.sh <version> [--publish] [--install-serial <adb_serial>]
#
# 硬闸约束：
#   1. 同一干净 main commit 顺序构建全部 4 个 APK（双 ABI 与 arm64 的 Standalone + Debug）及 SHA256SUMS.txt。
#   2. 严禁使用 `|| true` 忽略校验失败；任一包名、版本、ABI、debuggable、签名证书、脱敏或远端冲突即刻中止。
#   3. 严禁使用 `--clobber` 覆盖已发布 tag 或 Release 资产。
#   4. 严禁自动猜测“第一个在线设备”；仅在显式传入 `--install-serial <serial>` 时安装并回读校验。
set -euo pipefail

usage() {
  echo "用法: tools/release.sh <version> [--publish] [--install-serial <adb_serial>]" >&2
  exit 2
}

[ $# -ge 1 ] || usage
VERSION="$1"
shift

PUBLISH_FLAG=""
INSTALL_SERIAL=""
while [ $# -gt 0 ]; do
  case "$1" in
    --publish)
      PUBLISH_FLAG="--publish"
      shift
      ;;
    --install-serial)
      [ $# -ge 2 ] || usage
      INSTALL_SERIAL="$2"
      shift 2
      ;;
    *)
      echo "未知参数: $1" >&2
      usage
      ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

: "${JAVA_HOME:?请先 export JAVA_HOME（指向 JDK 17）}"
: "${ANDROID_HOME:?请先 export ANDROID_HOME}"
: "${OX_RELEASE_CERT_SHA256:?请先 export OX_RELEASE_CERT_SHA256（64 位十六进制更新证书指纹）}"
export JAVA_HOME ANDROID_HOME OX_RELEASE_CERT_SHA256

ADB="$ANDROID_HOME/platform-tools/adb"
OUT="dist/release-$VERSION"
NOTES="$OUT/notes.md"
mkdir -p "$OUT"

if [ ! -f "$NOTES" ]; then
  echo "缺少发布说明文件: $NOTES（请先编写脱敏变更说明并以单独一行 aicoding 结尾）" >&2
  exit 1
fi

echo "== 1/4 顺序构建同候选四 APK 矩阵 =="
./gradlew :TMessagesProj:testDebugUnitTest \
  :TMessagesProj_AppStandalone:assembleAfatStandalone \
  :TMessagesProj_AppStandalone:assembleAfatArm64Standalone \
  :TMessagesProj_AppStandalone:assembleAfatDebug \
  :TMessagesProj_AppStandalone:assembleAfatArm64Debug

DUAL_REL="$OUT/OrionekoX-$VERSION-arm64-v8a_x86_64.apk"
ARM_REL="$OUT/OrionekoX-$VERSION-arm64-v8a.apk"
DUAL_DBG="$OUT/OrionekoX-$VERSION-arm64-v8a_x86_64-debug.apk"
ARM_DBG="$OUT/OrionekoX-$VERSION-arm64-v8a-debug.apk"

cp TMessagesProj_AppStandalone/build/outputs/apk/afat/standalone/app.apk "$DUAL_REL"
cp TMessagesProj_AppStandalone/build/outputs/apk/afatArm64/standalone/app.apk "$ARM_REL"
cp TMessagesProj_AppStandalone/build/outputs/apk/afat/debug/app.apk "$DUAL_DBG"
cp TMessagesProj_AppStandalone/build/outputs/apk/afatArm64/debug/app.apk "$ARM_DBG"

(
  cd "$OUT"
  sha256sum \
    "$(basename "$DUAL_REL")" \
    "$(basename "$ARM_REL")" \
    "$(basename "$DUAL_DBG")" \
    "$(basename "$ARM_DBG")" > SHA256SUMS.txt
)

echo "== 2/4 执行四包身份、签名、脱敏与远端防覆盖强校验 =="
if [ "$PUBLISH_FLAG" = "--publish" ]; then
  echo "== 3/4 校验通过并创建正式 GitHub Release（禁止覆盖已有版本） =="
  python3 tools/publish-release.py \
    "$VERSION" \
    "$DUAL_REL" \
    "$ARM_REL" \
    "$DUAL_DBG" \
    "$ARM_DBG" \
    "$OUT/SHA256SUMS.txt" \
    "$NOTES" \
    --publish
else
  python3 tools/publish-release.py \
    "$VERSION" \
    "$DUAL_REL" \
    "$ARM_REL" \
    "$DUAL_DBG" \
    "$ARM_DBG" \
    "$OUT/SHA256SUMS.txt" \
    "$NOTES"
  echo "== 3/4 干跑校验全部通过（未传 --publish，零外部写入） =="
fi

echo "== 4/4 设备安装检查 =="
if [ -n "$INSTALL_SERIAL" ]; then
  "$ADB" -s "$INSTALL_SERIAL" get-state >/dev/null
  echo "  安装正式双架构包至指定设备: $INSTALL_SERIAL"
  "$ADB" -s "$INSTALL_SERIAL" install -r "$DUAL_REL"
  "$ADB" -s "$INSTALL_SERIAL" shell dumpsys package io.github.blancatora.orionekox | grep -E "versionCode=|versionName=" | head -n 4
else
  echo "  未指定 --install-serial，按规范跳过设备安装（不自动猜测首个在线设备）"
fi

echo "== 完成 =="
