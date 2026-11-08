# -*- coding: utf-8 -*-
"""
对比度检查器（修正版）。

all-skins.json 的结构是 {skinId: {...}}，不是 {skins:[...]}。
上一版只认出 6 套，实际 8 套。

门槛（D1-设计系统.md §5）：
  正文 ≥ 7:1
  次要文字 ≥ 4.5:1
  accentText ≥ 4.5:1
  图标与控件边界 ≥ 3:1
  onAccent 对 accent ≥ 4.5:1
  气泡内文字对气泡 ≥ 7:1
  危险按钮文字对危险底色 ≥ 4.5:1  ← 用户这次指出的
"""
import os
import io, json, os, glob, sys

BASE = os.path.expanduser('~/Projects/OrionekoX-Neo')
R = os.path.expanduser('~/.zcode/workspace/5ea3fe57-d78f-4398-86e9-48d972c6ed70/OrionekoX')


def srgb_to_lin(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lum(h):
    if not isinstance(h, str):
        return None
    h = h.lstrip('#')
    if len(h) == 8:
        h = h[2:]
    if len(h) != 6:
        return None
    try:
        r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    except ValueError:
        return None
    return 0.2126 * srgb_to_lin(r) + 0.7152 * srgb_to_lin(g) + 0.0722 * srgb_to_lin(b)


def ratio(a, b):
    la, lb = lum(a), lum(b)
    if la is None or lb is None:
        return None
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


PAIRS = [
    ('foreground', 'background', 7.0, '正文 / 页面底'),
    ('foreground', 'surface', 7.0, '正文 / 卡片'),
    ('foreground', 'raised', 7.0, '正文 / 浮起面'),
    ('secondary', 'background', 4.5, '次要文字 / 页面底'),
    ('secondary', 'surface', 4.5, '次要文字 / 卡片'),
    ('muted', 'background', 4.5, '弱化文字 / 页面底'),
    ('muted', 'surface', 4.5, '弱化文字 / 卡片'),
    ('accentText', 'background', 4.5, '强调文字 / 页面底'),
    ('accentText', 'surface', 4.5, '强调文字 / 卡片'),
    ('accentOn', 'accent', 4.5, '强调面上的字'),
    ('borderColor', 'background', 3.0, '描边 / 页面底'),
    ('borderColor', 'surface', 3.0, '描边 / 卡片'),
    # 危险按钮：拉黑、删除这类
    ('onDanger', 'danger', 4.5, '危险按钮上的字'),
    ('danger', 'surface', 3.0, '危险色 / 卡片'),
    # 气泡
    ('onBubbleIn', 'bubbleIn', 7.0, '收气泡内文字'),
    ('onBubbleOut', 'bubbleOut', 7.0, '发气泡内文字'),
    # 链接
    ('link', 'background', 4.5, '链接 / 页面底'),
    ('link', 'surface', 4.5, '链接 / 卡片'),
]


def collect_skins():
    """返回 [(名字, tokens)]。"""
    out = []
    # 支持 --assets 指定路径（构建时用）
    f = R + '/TMessagesProj/src/main/assets/oxskin/all-skins.json'
    for i, a in enumerate(sys.argv):
        if a == '--assets' and i + 1 < len(sys.argv):
            f = sys.argv[i + 1]
    if not os.path.exists(f):
        return out
    data = json.load(io.open(f, encoding='utf-8'))

    if not isinstance(data, dict):
        return out

    # 结构 A：{skinId: {name, tokens:{...}}}
    for k, v in data.items():
        if isinstance(v, dict) and isinstance(v.get('tokens'), dict):
            out.append((v.get('name') or k, v['tokens']))
            continue
        # 结构 B：{skinId: {颜色键...}} 直接是 token 表
        if isinstance(v, dict) and ('background' in v or 'foreground' in v):
            out.append((k, v))
            continue
        # 结构 C：{skins:[...]}
        if k == 'skins' and isinstance(v, list):
            for s in v:
                if isinstance(s, dict) and isinstance(s.get('tokens'), dict):
                    out.append((s.get('name') or s.get('id') or '?', s['tokens']))
    return out


def main():
    skins = collect_skins()
    if not skins:
        print('没解析出皮肤')
        return

    print('解析出 %d 套皮肤' % len(skins))
    print()

    fails = []
    for name, toks in skins:
        for fg, bg, need, desc in PAIRS:
            if fg not in toks or bg not in toks:
                continue
            r = ratio(toks[fg], toks[bg])
            if r is None:
                continue
            if r < need:
                fails.append((name, desc, toks[fg], toks[bg], r, need))

    if not fails:
        print('全部通过')
        return

    print('不合格 %d 项，按严重程度排序：' % len(fails))
    print()
    cur = None
    for nm, desc, v1, v2, r, need in sorted(fails, key=lambda x: x[4]):
        if nm != cur:
            print('【%s】' % nm)
            cur = nm
        print('  %-22s %s on %s = %.2f:1  (需 %.1f)'
              % (desc, v1, v2, r, need))
    sys.exit(1)


main()
