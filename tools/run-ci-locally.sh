#!/usr/bin/env bash
# 本地执行 CI 检查脚本。
#
# 覆盖 CI 三个任务的核心检查项：
#   build       → 编译 debug APK
#   lint        → lintDebug
#   androidtest → testDebugUnitTest + C++ 终端测试
#
# 用法：
#   ./tools/run-ci-locally.sh          # 执行全部检查
#   ./tools/run-ci-locally.sh --quick  # 跳过 APK 构建（仅执行测试与 lint）
#
# 退出码：0 = 全部通过，非 0 = 存在失败项。

set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"

: "${JAVA_HOME:?请先设置 JAVA_HOME}"
: "${ANDROID_HOME:?请先设置 ANDROID_HOME}"
export JAVA_HOME ANDROID_HOME

QUICK=0
for arg in "$@"; do
  case "$arg" in
    --quick) QUICK=1 ;;
  esac
done

FAILED=0
step() {
  echo ""
  echo "==== $1 ===="
}
ok() { echo "  ✓ $1"; }
bad() { echo "  ✗ $1" >&2; FAILED=1; }

if [ ! -x "$JAVA_HOME/bin/java" ]; then
  echo "找不到 JDK: $JAVA_HOME" >&2
  exit 2
fi

step "1/4 单元测试（CI androidtest job）"
if ./gradlew --offline :TMessagesProj:cleanTest :TMessagesProj:testDebugUnitTest 2>&1 | tail -3 | grep -q "BUILD SUCCESSFUL"; then
  ok "testDebugUnitTest"
else
  bad "testDebugUnitTest"
fi

step "2/4 lint（CI lint job）"
if ./gradlew --offline :TMessagesProj:lintDebug 2>&1 | tail -3 | grep -q "BUILD SUCCESSFUL"; then
  ok "lintDebug"
else
  bad "lintDebug"
fi

step "3/4 C++ 终端测试（CI build job 的一部分）"
if ./tools/run-terminal-tests.sh > /tmp/ox-ci-cpp.log 2>&1; then
  n=$(grep -c "^PASS" /tmp/ox-ci-cpp.log)
  ok "C++ 测试 $n 个 PASS"
else
  bad "C++ 测试"
  tail -20 /tmp/ox-ci-cpp.log >&2
fi

if [ "$QUICK" = "0" ]; then
  step "4/4 编译 debug APK（CI build job）"
  if ./gradlew --offline :TMessagesProj_AppStandalone:assembleAfatDebug 2>&1 | tail -3 | grep -q "BUILD SUCCESSFUL"; then
    ok "assembleAfatDebug"
  else
    bad "assembleAfatDebug"
  fi
else
  step "4/4 编译 debug APK —— 已跳过（--quick）"
fi

echo ""
if [ "$FAILED" = "0" ]; then
  echo "==== 全部通过 ===="
else
  echo "==== 有失败 ====" >&2
fi
exit "$FAILED"
