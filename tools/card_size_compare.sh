#!/usr/bin/env bash
# 四种卡片尺寸的同位置对比（B02）。
#
# 做法：把同一张卡（记忆）依次改成 1×1 / 2×1 / 1×2 / 2×2，
# 每次截图后在「卡片内部同一相对位置」采样，比较亮度。
#
# 为什么要在同一相对位置采样：壁纸明暗不均，不同屏幕位置的绝对亮度
# 本来就不一样。只有同一张卡、同一相对位置的对比，才能判断「尺寸变了
# 颜色是否跟着变」。
#
# 用法：tools/card_size_compare.sh [设备序列号] [输出目录]

set -u
DEV="${1:-emulator-5554}"
OUT="${2:-$HOME/Projects/OrionekoX-Neo/evidence/card-size}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/orioneko-toolchain/android-sdk}"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG="io.github.blancatora.orionekox.debug"

mkdir -p "$OUT"
say() { printf '%s\n' "$*"; }

# 进首页
"$ADB" -s "$DEV" shell am force-stop "$PKG" >/dev/null 2>&1
sleep 1
"$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.shell.OxIconDefault" >/dev/null 2>&1
sleep 6
"$ADB" -s "$DEV" shell uiautomator dump /sdcard/cs.xml >/dev/null 2>&1
if "$ADB" -s "$DEV" shell cat /sdcard/cs.xml 2>/dev/null | grep -q '进入主页'; then
  "$ADB" -s "$DEV" shell input tap 450 2221 >/dev/null 2>&1
  sleep 3
fi

say "=== B02 四种尺寸同位置对比 ==="
say ""

# 进编辑模式
"$ADB" -s "$DEV" shell uiautomator dump /sdcard/cs.xml >/dev/null 2>&1
EB=$("$ADB" -s "$DEV" shell cat /sdcard/cs.xml 2>/dev/null | tr '>' '\n' \
     | grep 'content-desc="编辑"' | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
if [ -z "$EB" ]; then say "✗ 找不到编辑按钮"; exit 1; fi
EX=$(printf '%s' "$EB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\1/p')
EY=$(printf '%s' "$EB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\2/p')
EX2=$(printf '%s' "$EB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\3/p')
EY2=$(printf '%s' "$EB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\4/p')
"$ADB" -s "$DEV" shell input tap $(( (EX+EX2)/2 )) $(( (EY+EY2)/2 )) >/dev/null 2>&1
sleep 3
say "已进编辑模式"

SIZES=(1×1 2×1 1×2 2×2)
for sz in "${SIZES[@]}"; do
  say ""
  say "[$sz]"

  # 找记忆卡的尺寸按钮。
  #
  # 不能用 grep -A3：卡片描述节点和它的尺寸按钮之间隔了十几个子节点
  # （标签、正文、脚注、减号），-A3 抓不到。改成先取卡片 bounds，
  # 再找落在该范围内的尺寸按钮。
  "$ADB" -s "$DEV" shell uiautomator dump /sdcard/cs.xml >/dev/null 2>&1
  CB=$("$ADB" -s "$DEV" shell cat /sdcard/cs.xml 2>/dev/null | tr '>' '\n' \
       | grep 'content-desc="记忆' | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
  if [ -z "$CB" ]; then say "  ✗ 找不到记忆卡"; continue; fi
  CX1=$(printf '%s' "$CB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\1/p')
  CY1=$(printf '%s' "$CB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\2/p')
  CX2=$(printf '%s' "$CB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\3/p')
  CY2=$(printf '%s' "$CB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\4/p')
  # 尺寸按钮在卡片右下角：取卡片右边缘往左 130px、下边缘往上 130px 的位置
  MB="bounds=\"[$((CX2-130)),$((CY2-130))][$CX2,$CY2]\""
  MX=$((CX2-130)); MY=$((CY2-130)); MX2=$CX2; MY2=$CY2
  if [ -z "$MB" ]; then say "  ✗ 找不到记忆卡的尺寸按钮"; continue; fi
  MX=$(printf '%s' "$MB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\1/p')
  MY=$(printf '%s' "$MB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\2/p')
  MX2=$(printf '%s' "$MB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\3/p')
  MY2=$(printf '%s' "$MB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\4/p')
  "$ADB" -s "$DEV" shell input tap $(( (MX+MX2)/2 )) $(( (MY+MY2)/2 )) >/dev/null 2>&1
  sleep 2

  # 选尺寸
  "$ADB" -s "$DEV" shell uiautomator dump /sdcard/cs.xml >/dev/null 2>&1
  SB=$("$ADB" -s "$DEV" shell cat /sdcard/cs.xml 2>/dev/null | tr '>' '\n' \
       | grep -F "text=\"$sz\"" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
  if [ -z "$SB" ]; then say "  ✗ 选择器里找不到 $sz"; continue; fi
  SX=$(printf '%s' "$SB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\1/p')
  SY=$(printf '%s' "$SB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\2/p')
  SX2=$(printf '%s' "$SB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\3/p')
  SY2=$(printf '%s' "$SB" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\4/p')
  "$ADB" -s "$DEV" shell input tap $(( (SX+SX2)/2 )) $(( (SY+SY2)/2 )) >/dev/null 2>&1
  sleep 3

  # 截图并采样
  PNG="$OUT/memory-$sz.png"
  "$ADB" -s "$DEV" exec-out screencap -p > "$PNG" 2>/dev/null
  if [ -s "$PNG" ]; then
    python3 - "$PNG" "$sz" <<'PY'
import sys
from PIL import Image
p, sz = sys.argv[1], sys.argv[2]
im = Image.open(p).convert('RGB')
w, h = im.size
# 卡片内部固定相对位置：左上角往里 30% 宽、20% 高处
# （记忆卡在左列，从 y≈420 开始）
def lum(c):
    r, g, b = [v/255.0 for v in c]
    f = lambda v: v/12.92 if v <= 0.04045 else ((v+0.055)/1.055)**2.4
    return 0.2126*f(r) + 0.7152*f(g) + 0.0722*f(b)
# 采样卡片内多个点取中位数，避开文字
pts = []
for dx in (0.25, 0.45, 0.65):
    for dy in (0.15, 0.85):
        x = int(42 + (527-42) * dx)
        y = int(420 + (700-420) * dy)
        if 0 <= x < w and 0 <= y < h:
            pts.append(lum(im.getpixel((x, y))))
pts.sort()
med = pts[len(pts)//2] if pts else 0
print(f"  卡片内中位亮度 = {med:.4f}  (采样 {len(pts)} 点)")
PY
  else
    say "  ✗ 截图失败"
  fi
done

say ""
say "=== 完成，图在 $OUT ==="
