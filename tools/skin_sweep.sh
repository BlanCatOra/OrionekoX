#!/usr/bin/env bash
# 逐皮肤逐页核对（O05）。
#
# 对每个预设：点它 → 截首页 → 截设置页 → 记录像素统计。
# 检查三件事：
#   1. 页面渲染出来了（不是空白/纯色）
#   2. 有足够的颜色层次（不是一片死色）
#   3. 文字与背景有对比（不是同色）
#
# 用法：tools/skin_sweep.sh [设备序列号] [输出目录]

set -u
DEV="${1:-emulator-5554}"
OUT="${2:-$HOME/Projects/OrionekoX-Neo/evidence/skin-sweep}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/orioneko-toolchain/android-sdk}"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG="io.github.blancatora.orionekox.debug"

mkdir -p "$OUT"

say() { printf '%s\n' "$*"; }

# 九个预设的点击坐标（3×3 网格）。
#
# 用卡片中心而不是文字中心：可点区域是 [42,738][356,961] 这种整卡，
# 文字只在卡片下半部。点文字中心（920）会落在卡片与文字的夹缝里，
# 实测会切到上一个预设。
NAMES=(青墨 暖纸 鼠尾草 夜色 工作台 奶油 方格纸 阅读 墨蓝)
# 每个预设对应的皮肤 id，用来核对「点的是这个，切到的也是这个」。
EXPECT=(qingmo-light nuanzhi-light shuwei-light yesek-light gongzuotai-light
        naiyou-light fangge-light yuedu-light molan-light)
XS=(199 539 880)
YS=(850 1105 1360)

# 统计一张图的颜色特征
analyze() {
  python3 - "$1" <<'PY'
import sys
from PIL import Image
p = sys.argv[1]
im = Image.open(p).convert('RGB')
w, h = im.size
# 取中间区域，避开状态栏和导航栏
box = im.crop((0, int(h*0.08), w, int(h*0.92)))
px = list(box.getdata())
total = len(px)
# 唯一颜色数（量化到 16 级，避免抗锯齿噪声）
q = set((r >> 4, g >> 4, b >> 4) for r, g, b in px)
# 亮度分布
def lum(c):
    r, g, b = [v/255.0 for v in c]
    f = lambda v: v/12.92 if v <= 0.04045 else ((v+0.055)/1.055)**2.4
    return 0.2126*f(r) + 0.7152*f(g) + 0.0722*f(b)
lums = [lum(c) for c in px[::37]]  # 抽样
lo = sum(1 for l in lums if l < 0.2) / len(lums)
hi = sum(1 for l in lums if l > 0.7) / len(lums)
print(f"{len(q)} {lo:.2f} {hi:.2f}")
PY
}

pass=0
fail=0
ok()  { pass=$((pass+1)); say "  ✓ $*"; }
bad() { fail=$((fail+1)); say "  ✗ $*"; }

say "=== O05 逐皮肤核对 ==="
say "设备：$DEV"
say "输出：$OUT"
say ""

for i in "${!NAMES[@]}"; do
  name="${NAMES[$i]}"
  col=$(( i % 3 ))
  row=$(( i / 3 ))
  x="${XS[$col]}"
  y="${YS[$row]}"

  say "[$((i+1))/9] $name"

  # 回编辑器点这个预设。
  #
  # 每轮都重新启动编辑器并从 uiautomator 取实际坐标——不能写死坐标，
  # 也不能靠 BACK 回退：BACK 会销毁编辑器再重建，滚动位置回到顶部，
  # 写死的坐标就点空了（实测只有第一个切对，后面八个全停在青墨）。
  "$ADB" -s "$DEV" shell am force-stop "$PKG" >/dev/null 2>&1
  sleep 1
  "$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.settings.OxSkinEditorActivity" >/dev/null 2>&1
  sleep 4
  "$ADB" -s "$DEV" shell uiautomator dump /sdcard/sk.xml >/dev/null 2>&1
  B=$("$ADB" -s "$DEV" shell cat /sdcard/sk.xml 2>/dev/null | tr '>' '\n' \
      | grep -F "text=\"$name\"" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
  if [ -z "$B" ]; then
    bad "$name：编辑器里找不到这个预设"
    continue
  fi
  X1=$(printf '%s' "$B" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\1/p')
  Y1=$(printf '%s' "$B" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\2/p')
  X2=$(printf '%s' "$B" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\3/p')
  Y2=$(printf '%s' "$B" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\4/p')
  # 点卡片中心偏上一点（文字在卡片下半部，点文字中心会落到夹缝）
  "$ADB" -s "$DEV" shell input tap $(( (X1 + X2) / 2 )) $(( Y1 + (Y2 - Y1) / 4 )) >/dev/null 2>&1
  sleep 3

  # 业务结果：读回真实皮肤 id
  GOT=$("$ADB" -s "$DEV" shell run-as "$PKG" cat files/oxskin/oxui.json 2>/dev/null \
        | python3 -c "import sys,json;print(json.load(sys.stdin).get('meta',{}).get('id','?'))" 2>/dev/null)
  WANT="${EXPECT[$i]}"
  if [ "$GOT" = "$WANT" ]; then
    ok "$name → $GOT"
  else
    bad "$name → 切到了 $GOT（应为 $WANT）"
  fi

  # 截首页
  "$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.shell.OxIconDefault" >/dev/null 2>&1
  sleep 5
  if "$ADB" -s "$DEV" shell uiautomator dump /sdcard/sk.xml >/dev/null 2>&1; then
    if "$ADB" -s "$DEV" shell cat /sdcard/sk.xml 2>/dev/null | grep -q '进入主页'; then
      "$ADB" -s "$DEV" shell input tap 450 2221 >/dev/null 2>&1
      sleep 3
    fi
  fi
  HOME_PNG="$OUT/${i}-${name}-home.png"
  "$ADB" -s "$DEV" exec-out screencap -p > "$HOME_PNG" 2>/dev/null

  if [ -s "$HOME_PNG" ]; then
    read -r colors lo hi <<< "$(analyze "$HOME_PNG")"
    # 判据：颜色层次 ≥ 20 种（不是死色），且不是全暗或全亮
    if [ "$colors" -lt 20 ]; then
      bad "$name 首页：颜色层次只有 $colors 种，可能是纯色/空白"
    elif [ "$(python3 -c "print(1 if $lo > 0.95 or $hi > 0.95 else 0)")" = "1" ]; then
      bad "$name 首页：亮度分布异常（暗 $lo / 亮 $hi）"
    else
      ok "$name 首页：$colors 色 · 暗 $lo · 亮 $hi"
    fi
  else
    bad "$name 首页：截图失败"
  fi

  # 截设置页
  "$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.settings.OxSettingsActivity" >/dev/null 2>&1
  sleep 3
  SET_PNG="$OUT/${i}-${name}-settings.png"
  "$ADB" -s "$DEV" exec-out screencap -p > "$SET_PNG" 2>/dev/null
  if [ -s "$SET_PNG" ]; then
    read -r colors lo hi <<< "$(analyze "$SET_PNG")"
    if [ "$colors" -lt 20 ]; then
      bad "$name 设置页：颜色层次只有 $colors 种"
    else
      ok "$name 设置页：$colors 色"
    fi
  else
    bad "$name 设置页：截图失败"
  fi
done

say ""
say "=== 结果：通过 $pass · 失败 $fail ==="
[ "$fail" -eq 0 ] && exit 0 || exit 1
