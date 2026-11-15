#!/usr/bin/env bash
# 构建并截图 Linux 桌面预览。
# 用法：tools/preview.sh <输出路径> [等待秒数]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# 优先用 fvm 钉住的 SDK，其次用 PATH 里的 flutter
if [[ -x "$ROOT/.fvm/flutter_sdk/bin/flutter" ]]; then
    export PATH="$ROOT/.fvm/flutter_sdk/bin:$PATH"
fi

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

OUT="${1:-/tmp/ox-preview.png}"
WAIT="${2:-10}"

pkill -f "bundle/orionekox" 2>/dev/null || true
sleep 1

flutter build linux --debug 2>&1 | tail -3

setsid nohup build/linux/x64/debug/bundle/orionekox \
  > /tmp/ox-flutter-app.log 2>&1 < /dev/null &
disown

sleep "$WAIT"
mkdir -p "$(dirname "$OUT")"
grim "$OUT"
echo "screenshot: $OUT ($(stat -c%s "$OUT" 2>/dev/null || echo 0) bytes)"
echo "--- app log tail ---"
tail -8 /tmp/ox-flutter-app.log
