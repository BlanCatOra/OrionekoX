#!/usr/bin/env bash
# 测试期间保持唤醒，结束后恢复原设置（T05）。
#
# 用法：
#   tools/device_awake.sh on    记下原值并改成常亮
#   tools/device_awake.sh off   按记下的原值恢复
#   tools/device_awake.sh show  只看当前值
#
# 为什么要备份：screen_off_timeout 和 stay_on_while_plugged_in 是设备上的
# 用户设置，测试改完不恢复等于把测试环境的配置留给了用户。

set -u
DEV="${2:-emulator-5554}"
ANDROID_HOME="${ANDROID_HOME:-$HOME/orioneko-toolchain/android-sdk}"
ADB="$ANDROID_HOME/platform-tools/adb"
BAK="/tmp/ox_device_awake_${DEV}.bak"

get() { "$ADB" -s "$DEV" shell settings get "$1" "$2" 2>/dev/null | tr -d '\r'; }
put() { "$ADB" -s "$DEV" shell settings put "$1" "$2" "$3" >/dev/null 2>&1; }

case "${1:-show}" in
  on)
    if [ -f "$BAK" ]; then
      printf '已有备份 %s，先 off 恢复再 on\n' "$BAK"
      exit 1
    fi
    {
      printf 'screen_off_timeout=%s\n' "$(get system screen_off_timeout)"
      printf 'stay_on_while_plugged_in=%s\n' "$(get global stay_on_while_plugged_in)"
    } > "$BAK"
    printf '已备份原值：\n'
    cat "$BAK"
    put system screen_off_timeout 2147483647
    put global stay_on_while_plugged_in 7
    "$ADB" -s "$DEV" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1
    "$ADB" -s "$DEV" shell wm dismiss-keyguard >/dev/null 2>&1
    printf '已设为常亮\n'
    ;;
  off)
    if [ ! -f "$BAK" ]; then
      printf '没有备份文件 %s，无法恢复\n' "$BAK"
      exit 1
    fi
    # 逐项 grep 取值，不用 while read——循环在最后一行没换行时会漏掉，
    # 实测 stay_on_while_plugged_in 就是这么被跳过的。
    SOT=$(sed -n 's/^screen_off_timeout=//p' "$BAK")
    SOW=$(sed -n 's/^stay_on_while_plugged_in=//p' "$BAK")
    if [ -n "$SOT" ]; then
      put system screen_off_timeout "$SOT"
      printf '恢复 screen_off_timeout=%s\n' "$SOT"
    fi
    if [ -n "$SOW" ]; then
      put global stay_on_while_plugged_in "$SOW"
      printf '恢复 stay_on_while_plugged_in=%s\n' "$SOW"
    fi
    rm -f "$BAK"
    ;;
  show)
    printf 'screen_off_timeout=%s\n' "$(get system screen_off_timeout)"
    printf 'stay_on_while_plugged_in=%s\n' "$(get global stay_on_while_plugged_in)"
    "$ADB" -s "$DEV" shell dumpsys power 2>/dev/null \
      | grep -E 'mWakefulness=' | head -1
    ;;
  *)
    printf '用法：%s {on|off|show} [设备序列号]\n' "$0"
    exit 2
    ;;
esac
