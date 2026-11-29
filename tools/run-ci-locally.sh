#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--quick" ]; }; then
  echo "用法 tools/run-ci-locally.sh [--quick]" >&2
  exit 2
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
: "${JAVA_HOME:?请设置 JAVA_HOME}"
: "${ANDROID_HOME:?请设置 ANDROID_HOME}"
TARGET_PLATFORMS=android-arm64,android-x64

echo "运行原生终端测试"
./tools/run-terminal-tests.sh

echo "检查评测场景结构"
python3 eval/tools/run.py

cd flutter
flutter pub get --enforce-lockfile

echo "分析 Dart 源码并运行 Flutter 测试"
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub
for package in ox_motion ox_glass ox_chat; do
  (cd "packages/$package" && flutter test --no-pub)
done

echo "运行 Android JVM 测试和 lint"
flutter build apk --debug --config-only --no-pub
(cd android && ./gradlew :app:testDebugUnitTest :app:lintDebug -Ptarget-platform="$TARGET_PLATFORMS")

if [ "${1:-}" != "--quick" ]; then
  echo "构建并检查 Flutter 调试 APK"
  flutter build apk --debug --no-pub --target-platform "$TARGET_PLATFORMS"
  "$ROOT/tools/verify_apk.sh"
fi
