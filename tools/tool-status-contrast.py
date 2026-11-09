"""工具状态卡在 18 套皮肤下的对比度检查。

复刻 MessageRow.reapplyStyle() 里 TOOL / WORKING 两种扁平行的取色：
标签色由 OxAction.ink() 决定（DANGER / PRIMARY / SECONDARY），
卡片底是 barColor 的 0x14(深)/0x0A(浅) 叠加，边框 0x40 叠加。

对 9 种 ToolPresentation.State 和 WORKING 各算一遍。
"""
import json, sys

# ---- 与 OxAction.ink 等价的对比度提升 ----
def blend(c, target, t):
    return tuple(round(c[i] * (1 - t) + target[i] * t) for i in range(3))

def lum(c):
    def ch(v):
        v = v / 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(c[0]) + 0.7152 * ch(c[1]) + 0.0722 * ch(c[2])

def ratio(a, b):
    la, lb = lum(a), lum(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)

def parse_hex(v):
    h = v.strip().lstrip('#')
    if len(h) == 6:
        return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))
    raise ValueError(v)

def over(fg, alpha, bg):
    a = alpha / 255.0
    return tuple(round(fg[i] * a + bg[i] * (1 - a)) for i in range(3))

def ink(color, surface, dark):
    """OxAction.ink：对比度不足 4.5 时按 12% 步长向白/黑混合。"""
    target = (255, 255, 255) if dark else (0, 0, 0)
    for _ in range(12):
        if ratio(color, surface) >= 4.5:
            break
        color = blend(color, target, 0.12)
    return color

def legible_on_card(color, bg, dark):
    """MessageRow.legibleOnCard：把标签色提到在卡片底上也能读。

    Java 里 flatRow 的背景是 barColor(0x14/0x0A) 叠在页面底上，
    而 barColor 就是这里传进来的 color。所以卡片底固定用原始 color
    算一次，循环里只提标签色，不再重算卡片底。
    """
    alpha = 0x14 if dark else 0x0A
    card = over(color, alpha, bg)
    target = (255, 255, 255) if dark else (0, 0, 0)
    out = color
    for _ in range(16):
        if ratio(out, card) >= 4.5:
            break
        out = blend(out, target, 0.10)
    return out

def pick(t, *names):
    for n in names:
        if n in t:
            return t[n]
    raise KeyError(str(names))

def check(skin_id, skin):
    t = skin['tokens']['color']
    bg = parse_hex(pick(t, 'background', 'bg'))
    # 按实际底色亮度判断明暗，不看 id 后缀：molan-light / yesek-light 的
    # token 实际是深色底（bg #0E1418 / #0B0C0B），meta.mode 却写 light。
    # 用后缀判断会把这个数据缺陷测成对比度失败。
    dark = lum(bg) < 0.5
    secondary = parse_hex(pick(t, 'secondary', 'textSecondary'))
    danger = parse_hex(pick(t, 'error', 'danger'))
    accent = parse_hex(pick(t, 'accentText', 'accent'))
    warning = parse_hex(pick(t, 'warning'))

    # OxAction.ink 的 surface 是 OxMaterial.surface(dark)
    surface = (0x29, 0x2C, 0x30) if dark else (0xFF, 0xFF, 0xFF)

    # 三种语义标签色：先过 OxAction.ink（按 surface），再过 legibleOnCard
    # （按真实卡片底）。两步都要复刻，否则测的不是实际画出来的颜色。
    danger_ink = legible_on_card(ink(danger, surface, dark), bg, dark)
    primary_ink = legible_on_card(ink(accent, surface, dark), bg, dark)
    secondary_ink = legible_on_card(ink(secondary, surface, dark), bg, dark)

    rows = []
    # 9 种状态：CALL 用 PRIMARY，failure 三种用 DANGER，其余用 secondary
    states = [
        ('CALL', primary_ink), ('RESULT', secondary_ink), ('FAILED', danger_ink),
        ('DENIED', danger_ink), ('TIMED_OUT', danger_ink), ('ACCEPTED', secondary_ink),
        ('UNVERIFIED', secondary_ink), ('EVENT', secondary_ink), ('UNKNOWN', secondary_ink),
    ]
    for name, color in states:
        card = over(color, 0x14 if dark else 0x0A, bg)
        rows.append(('标签 %s / 卡片底' % name, color, card, 4.5))
        border = over(color, 0x40, bg)
        rows.append(('边框 %s / 页面底' % name, border, bg, 1.2))

    # WORKING 用 warning，同样过 legibleOnCard
    working = legible_on_card(warning, bg, dark)
    card = over(working, 0x14 if dark else 0x0A, bg)
    rows.append(('标签 WORKING / 卡片底', working, card, 4.5))

    out = []
    for name, fg, b, floor in rows:
        r = ratio(fg, b)
        out.append((name, r, floor, r >= floor))
    return out

def check_meta_consistency(skins):
    """meta.mode 必须和实际底色亮度一致。"""
    bad = []
    for sid, skin in skins.items():
        t = skin['tokens']['color']
        bg = parse_hex(pick(t, 'background', 'bg'))
        actual = 'dark' if lum(bg) < 0.5 else 'light'
        declared = skin.get('meta', {}).get('mode')
        if declared and declared != actual:
            bad.append((sid, declared, actual, pick(t, 'background', 'bg')))
    return bad


def main():
    skins = json.load(open('TMessagesProj/src/main/assets/oxskin/all-skins.json', encoding='utf-8'))
    inconsistent = check_meta_consistency(skins)
    if inconsistent:
        print('皮肤 meta.mode 与实际底色不一致：')
        for sid, declared, actual, bg in inconsistent:
            print('  %s: meta.mode=%s 但底色 %s 是 %s' % (sid, declared, bg, actual))
        print()
    total = failed = 0
    for sid in sorted(skins):
        rows = check(sid, skins[sid])
        bad = [r for r in rows if not r[3]]
        total += len(rows)
        failed += len(bad)
        print(('OK   ' if not bad else 'FAIL ') + sid)
        for name, r, floor, ok in bad:
            print('       └ %s: %.2f < %.1f' % (name, r, floor))
    print('\n%d 项组合，%d 项低于门槛' % (total, failed))
    return 1 if failed else 0

if __name__ == '__main__':
    sys.exit(main())
