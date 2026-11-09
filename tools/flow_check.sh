#!/usr/bin/env bash
# 全流程核对（T02）。
#
# 把「显示 / 点击 / 真实业务结果」三层分开检查：
#   - 显示：页面上有没有该有的文字和控件
#   - 点击：点下去页面有没有变
#   - 业务结果：数据有没有真的落盘/变化
#
# 只检查显示会漏掉「点了没反应」，只检查点击会漏掉「点了但没写数据」。
#
# 用法：tools/flow_check.sh [设备序列号]

set -u
DEV="${1:-emulator-5554}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/orioneko-toolchain/android-sdk}"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG="io.github.blancatora.orionekox.debug"
TMP="/sdcard/oxflow.xml"

pass=0
fail=0

say() { printf '%s\n' "$*"; }
ok()  { pass=$((pass+1)); say "  ✓ $*"; }
bad() { fail=$((fail+1)); say "  ✗ $*"; }

# 当前前台 Activity 的短名
top() {
  "$ADB" -s "$DEV" shell dumpsys activity activities 2>/dev/null \
    | grep topResumedActivity | head -1 \
    | sed -n 's/.*\('"${PKG//./\\.}"'\/[^ }]*\).*/\1/p'
}

# 页面上有没有这段文字
has() {
  "$ADB" -s "$DEV" shell uiautomator dump "$TMP" >/dev/null 2>&1
  "$ADB" -s "$DEV" shell cat "$TMP" 2>/dev/null | tr '>' '\n' | grep -qF "text=\"$1\""
}

# 取某段文字的 bounds
bounds_of() {
  "$ADB" -s "$DEV" shell uiautomator dump "$TMP" >/dev/null 2>&1
  "$ADB" -s "$DEV" shell cat "$TMP" 2>/dev/null | tr '>' '\n' \
    | grep -F "text=\"$1\"" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1
}

# 点某段文字的中心
tap_text() {
  local b
  b=$(bounds_of "$1")
  if [ -z "$b" ]; then return 1; fi
  local x1 y1 x2 y2
  x1=$(printf '%s' "$b" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\1/p')
  y1=$(printf '%s' "$b" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\2/p')
  x2=$(printf '%s' "$b" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\3/p')
  y2=$(printf '%s' "$b" | sed -n 's/bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]"/\4/p')
  "$ADB" -s "$DEV" shell input tap $(( (x1 + x2) / 2 )) $(( (y1 + y2) / 2 ))
  return 0
}

# 读应用私有文件
appfile() { "$ADB" -s "$DEV" shell run-as "$PKG" cat "$1" 2>/dev/null; }

say "=== T02 全流程核对 ==="
say "设备：$DEV"
say ""

# ── 1. 启动 ──
say "1. 启动"
"$ADB" -s "$DEV" shell am force-stop "$PKG" >/dev/null 2>&1
sleep 1
"$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.shell.OxIconDefault" >/dev/null 2>&1
sleep 6
T=$(top)
case "$T" in
  *OxSplashActivity*) ok "显示：开屏页" ;;
  *OxHomeActivity*)   ok "显示：首页（开屏已跳过）" ;;
  *OxOnboarding*)     ok "显示：引导页（未走完引导）" ;;
  *) bad "显示：未知页面 $T" ;;
esac

# ── 2. 首页 ──
say ""
say "2. 首页"
# 从开屏页点「进入主页」，而不是直接 am start OxHomeActivity——
# 后者会被开屏页挡住（任务栈里已有开屏页），实测首页四项全失败。
if has "进入主页"; then
  tap_text "进入主页" >/dev/null 2>&1
  sleep 4
fi
T=$(top)
case "$T" in
  *OxHomeActivity*) ok "点击：进入主页" ;;
  *) bad "点击：停在 $T" ;;
esac
if has "消息"; then ok "显示：消息卡片"; else bad "显示：缺消息卡片"; fi
if has "记忆"; then ok "显示：记忆卡片"; else bad "显示：缺记忆卡片"; fi
if has "设定文件"; then ok "显示：设定文件卡片"; else bad "显示：缺设定文件卡片"; fi
if has "终端"; then ok "显示：终端卡片"; else bad "显示：缺终端卡片"; fi

# ── 3. 各卡片进入 ──
say ""
say "3. 卡片进入（点击 + 业务结果）"
# 首页实际有的卡片：消息 / 记忆 / 设定文件 / 终端 / 待办 / 便签 / 日记 /
# 纪念日 / 在一起 / 天气。这里挑三个走列表页的验证。
for pair in "日记:OxListCardActivity:kind diary" "待办:OxListCardActivity:kind todo" \
            "便签:OxListCardActivity:kind notes"; do
  name="${pair%%:*}"
  rest="${pair#*:}"
  if tap_text "$name"; then
    sleep 3
    T=$(top)
    case "$T" in
      *OxListCardActivity*) ok "$name：点击进入列表页" ;;
      *) bad "$name：点击后停在 $T" ;;
    esac
    "$ADB" -s "$DEV" shell input keyevent KEYCODE_BACK >/dev/null 2>&1
    sleep 2
  else
    bad "$name：首页找不到这个卡片"
  fi
done

# ── 4. 聊天 ──
say ""
say "4. 聊天"
if tap_text "消息"; then
  sleep 4
  T=$(top)
  case "$T" in
    *OxChatActivity*) ok "点击：进入聊天页" ;;
    *) bad "点击：停在 $T" ;;
  esac
  "$ADB" -s "$DEV" shell input keyevent KEYCODE_BACK >/dev/null 2>&1
  sleep 2
else
  bad "首页找不到消息卡片"
fi

# ── 5. 设置 ──
say ""
say "5. 设置"
"$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.settings.OxSettingsActivity" >/dev/null 2>&1
sleep 3
T=$(top)
case "$T" in
  *OxSettingsActivity*) ok "点击：进入设置页" ;;
  *) bad "点击：停在 $T" ;;
esac
if has "账户"; then ok "显示：账户组"; else bad "显示：缺账户组"; fi
if has "外观"; then ok "显示：外观组"; else bad "显示：缺外观组"; fi

# ── 6. 业务结果：日记写入 ──
say ""
say "6. 业务结果（数据落盘）"
BEFORE=$(appfile files/oxcards/diary.json | grep -o '"id"' | wc -l)
"$ADB" -s "$DEV" shell am start -n "$PKG/org.telegram.ox.ui.common.OxListCardActivity" -e kind diary >/dev/null 2>&1
sleep 3
"$ADB" -s "$DEV" shell input tap 947 2210 >/dev/null 2>&1
sleep 3
if has "保存"; then
  ok "显示：新建表单弹出"
  "$ADB" -s "$DEV" shell input text "flow_check" >/dev/null 2>&1
  sleep 1
  tap_text "保存" >/dev/null 2>&1
  sleep 3
  AFTER=$(appfile files/oxcards/diary.json | grep -o '"id"' | wc -l)
  if [ "$AFTER" -gt "$BEFORE" ]; then
    ok "业务结果：日记条数 $BEFORE → $AFTER"
  else
    bad "业务结果：条数没变（$BEFORE → $AFTER）"
  fi
else
  bad "显示：新建表单没弹出"
fi

say ""
say "=== 结果：通过 $pass · 失败 $fail ==="
[ "$fail" -eq 0 ] && exit 0 || exit 1
