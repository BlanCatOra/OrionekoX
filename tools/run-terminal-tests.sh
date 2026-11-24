#!/usr/bin/env bash
# C++ 终端测试脚本。
#
# 编译并运行 TMessagesProj_Terminal/src/test/cpp/terminal_test.cpp。
#
# 为什么不用 cmake：本机 cmake 二进制损坏（CMAKE_ROOT 找不到），
# 而 Android SDK 的 cmake 同样报错。这里直接用 clang 分两步编译
# （C 源用 clang -std=c99，C++ 测试用 clang++ -std=c++17），再链接。
#
# 用法：
#   ./tools/run-terminal-tests.sh          # 普通构建
#   ./tools/run-terminal-tests.sh --asan   # 带 AddressSanitizer
#
# 退出码：0 = 全部通过，非 0 = 有失败。

set -u

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CPP="$REPO/TMessagesProj_Terminal/src/main/cpp"
TEST="$REPO/TMessagesProj_Terminal/src/test/cpp/terminal_test.cpp"
OUT="${TMPDIR:-/tmp}/oxterm-build"

CC="${CC:-/usr/bin/clang}"
CXX="${CXX:-/usr/bin/clang++}"
JNI="${JNI_HOME:-${JAVA_HOME:-/usr/lib/jvm/default-java}}/include"

ASAN=0
for arg in "$@"; do
  case "$arg" in
    --asan) ASAN=1 ;;
  esac
done

if [ ! -x "$CC" ]; then echo "找不到 clang: $CC" >&2; exit 2; fi
if [ ! -x "$CXX" ]; then echo "找不到 clang++: $CXX" >&2; exit 2; fi
if [ ! -f "$TEST" ]; then echo "找不到测试源: $TEST" >&2; exit 2; fi
if [ ! -f "$JNI/jni.h" ]; then echo "找不到 jni.h: $JNI" >&2; exit 2; fi

mkdir -p "$OUT"

INC="-I$CPP/libvterm/include -I$CPP/libvterm/src -I$JNI -I$JNI/linux"

SAN_FLAGS=""
if [ "$ASAN" = "1" ]; then
  SAN_FLAGS="-fsanitize=address -fno-omit-frame-pointer -g"
  echo "== ASAN 已开启 =="
fi

echo "== 1/3 编译 libvterm（C）=="
OBJS=""
for f in "$CPP"/libvterm/src/*.c; do
  base="$(basename "$f" .c)"
  obj="$OUT/$base.o"
  # shellcheck disable=SC2086
  if ! "$CC" -std=c99 -O1 $SAN_FLAGS $INC -c "$f" -o "$obj" 2>"$OUT/$base.err"; then
    echo "编译失败: $f" >&2
    head -20 "$OUT/$base.err" >&2
    exit 1
  fi
  OBJS="$OBJS $obj"
done
echo "   $(echo $OBJS | wc -w) 个目标文件"

echo "== 2/3 编译测试（C++）=="
# shellcheck disable=SC2086
if ! "$CXX" -std=c++17 -O1 $SAN_FLAGS $INC -c "$TEST" -o "$OUT/terminal_test.o" 2>"$OUT/test.err"; then
  echo "编译失败: $TEST" >&2
  head -30 "$OUT/test.err" >&2
  exit 1
fi
echo "   ok"

echo "== 3/3 链接并运行 =="
# shellcheck disable=SC2086
if ! "$CXX" $SAN_FLAGS -o "$OUT/oxterminal_test" "$OUT/terminal_test.o" $OBJS -lstdc++ -lpthread 2>"$OUT/link.err"; then
  echo "链接失败" >&2
  head -20 "$OUT/link.err" >&2
  exit 1
fi

chmod +x "$OUT/oxterminal_test"
"$OUT/oxterminal_test"
rc=$?

if [ "$rc" -eq 0 ]; then
  echo "== 全部通过 =="
else
  echo "== 有失败（退出码 $rc）==" >&2
fi
exit "$rc"
