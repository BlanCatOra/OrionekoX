#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "用法 tools/release.sh <version> [--publish] [--install-serial <serial>]" >&2
  exit 2
}

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
shift

PUBLISH_ARGS=()
INSTALL_SERIAL=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --publish)
      PUBLISH_ARGS=(--publish)
      shift
      ;;
    --install-serial)
      [[ "$#" -ge 2 && -n "$2" && "$2" != -* ]] || usage
      INSTALL_SERIAL="$2"
      shift 2
      ;;
    *)
      usage
      ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

: "${JAVA_HOME:?请设置 JAVA_HOME}"
: "${ANDROID_HOME:?请设置 ANDROID_HOME}"
: "${OX_RELEASE_CERT_SHA256:?请设置 OX_RELEASE_CERT_SHA256}"

FLUTTER_DIR="$ROOT/flutter"
OUT="dist/release-$VERSION"
NOTES="$OUT/notes.md"
if [ ! -f "$NOTES" ]; then
  echo "请在 $NOTES 准备发布说明" >&2
  exit 1
fi

SDK_VERSION=$(python3 -c 'import json; print(json.load(open("flutter/.fvmrc"))["flutter"])')
FLUTTER="$HOME/fvm/versions/$SDK_VERSION/bin/flutter"
if [ ! -x "$FLUTTER" ] && ! FLUTTER=$(command -v flutter); then
  echo "请安装 Flutter $SDK_VERSION 并将 flutter 加入 PATH" >&2
  exit 1
fi

DUAL_PLATFORMS=android-arm64,android-x64
DUAL_REL="$OUT/OrionekoX-$VERSION-arm64-v8a_x86_64.apk"
ARM_REL="$OUT/OrionekoX-$VERSION-arm64-v8a.apk"
DUAL_DBG="$OUT/OrionekoX-$VERSION-arm64-v8a_x86_64-debug.apk"
ARM_DBG="$OUT/OrionekoX-$VERSION-arm64-v8a-debug.apk"

echo "运行 Android JVM 测试"
(
  cd "$FLUTTER_DIR"
  "$FLUTTER" pub get --enforce-lockfile
  "$FLUTTER" build apk --debug --config-only --no-pub
  cd android
  ./gradlew :app:testDebugUnitTest -Ptarget-platform="$DUAL_PLATFORMS"
)

build_apk() {
  local mode=$1 platforms=$2 output=$3
  (
    cd "$FLUTTER_DIR"
    "$FLUTTER" build apk "--$mode" --no-pub --target-platform "$platforms"
  )
  cp "$FLUTTER_DIR/build/app/outputs/flutter-apk/app-$mode.apk" "$output"
}

echo "构建四种发布 APK"
ORG_GRADLE_PROJECT_requireReleaseSigning=true build_apk release android-arm64 "$ARM_REL"
ORG_GRADLE_PROJECT_requireReleaseSigning=true build_apk release "$DUAL_PLATFORMS" "$DUAL_REL"
build_apk debug android-arm64 "$ARM_DBG"
build_apk debug "$DUAL_PLATFORMS" "$DUAL_DBG"

(
  cd "$OUT"
  sha256sum \
    "$(basename "$DUAL_REL")" \
    "$(basename "$ARM_REL")" \
    "$(basename "$DUAL_DBG")" \
    "$(basename "$ARM_DBG")" > SHA256SUMS.txt
)

echo "校验四包身份、证书、SHA-256、发布说明和远端版本"
python3 tools/publish-release.py \
  "$VERSION" "$DUAL_REL" "$ARM_REL" "$DUAL_DBG" "$ARM_DBG" \
  "$OUT/SHA256SUMS.txt" "$NOTES" "${PUBLISH_ARGS[@]}"

if [ -n "$INSTALL_SERIAL" ]; then
  ADB="$ANDROID_HOME/platform-tools/adb"
  "$ADB" -s "$INSTALL_SERIAL" install -r "$DUAL_REL"
  "$ROOT/tools/verify_apk.sh" "$DUAL_REL" "$INSTALL_SERIAL"
fi
