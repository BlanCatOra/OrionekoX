"""结构化阅读在 18 套皮肤下的对比度检查。

复刻 RichTextView.resolveColors() 的取色逻辑，对每个实际绘制组合算
WCAG 对比度。代码块底色是半透明叠加，按 alpha 合成到页面底再算。
"""
import json, sys

def parse_hex(v):
    v = v.strip()
    if v.startswith('#'):
        h = v[1:]
        if len(h) == 6:
            return (int(h[0:2],16), int(h[2:4],16), int(h[4:6],16), 255)
        if len(h) == 8:
            return (int(h[0:2],16), int(h[2:4],16), int(h[4:6],16), int(h[6:8],16))
    if v.startswith('rgba'):
        parts = v[v.index('(')+1:v.index(')')].split(',')
        return (int(float(parts[0])), int(float(parts[1])), int(float(parts[2])),
                int(float(parts[3])*255))
    raise ValueError('bad color ' + v)

def over(fg, bg):
    """fg 按 alpha 合成到 bg 上。"""
    a = fg[3]/255.0
    return tuple(round(fg[i]*a + bg[i]*(1-a)) for i in range(3)) + (255,)

def lum(c):
    def ch(v):
        v = v/255.0
        return v/12.92 if v <= 0.03928 else ((v+0.055)/1.055)**2.4
    return 0.2126*ch(c[0]) + 0.7152*ch(c[1]) + 0.0722*ch(c[2])

def ratio(a, b):
    la, lb = lum(a), lum(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi+0.05)/(lo+0.05)

def pick(t, *names):
    """按 SkinEngine.alias 的顺序取：先找别名，再找原始名。"""
    for n in names:
        if n in t:
            return t[n]
    raise KeyError('none of ' + str(names))

def check(skin_id, skin):
    t = skin['tokens']['color']
    dark = skin_id.endswith('-dark')
    # SkinEngine 把 background<-bg, foreground<-text, muted<-textTertiary,
    # secondary<-textSecondary 做了别名，这里按同一顺序取。
    bg = parse_hex(pick(t, 'background', 'bg'))
    text = parse_hex(pick(t, 'foreground', 'text'))
    secondary = parse_hex(pick(t, 'secondary', 'textSecondary'))
    muted = parse_hex(pick(t, 'muted', 'textTertiary'))
    accent = parse_hex(pick(t, 'accentText', 'accent', 'foreground', 'text'))

    # RichTextView 里的半透明底：深色 0x1A / 浅色 0x0A，叠在页面上
    code_alpha = 0x1A if dark else 0x12
    code_bg = over((text[0], text[1], text[2], code_alpha), bg)
    border_alpha = 0x24 if dark else 0x2E
    border = over((text[0], text[1], text[2], border_alpha), bg)
    rule_alpha = 0x3D if dark else 0x38
    rule = over((text[0], text[1], text[2], rule_alpha), bg)

    rows = [
        ('正文 / 页面底', text, bg, 4.5),
        ('次要文字 / 页面底', secondary, bg, 4.5),
        ('弱化文字 / 页面底', muted, bg, 3.0),
        ('链接强调 / 页面底', accent, bg, 4.5),
        ('代码文字 / 代码块底', text, code_bg, 4.5),
        ('代码语言标签 / 代码块底', secondary, code_bg, 3.0),
        ('表格表头 / 页面底', text, bg, 4.5),
        ('表格正文 / 页面底', secondary, bg, 4.5),
        ('引用正文 / 页面底', secondary, bg, 4.5),
        ('公式 / 页面底', text, bg, 4.5),
        ('代码块边框 / 页面底', border, bg, 1.2),
        ('分隔线 / 页面底', rule, bg, 1.2),
    ]
    out = []
    for name, fg, b, floor in rows:
        r = ratio(fg, b)
        out.append((name, r, floor, r >= floor))
    return out

def main():
    path = 'TMessagesProj/src/main/assets/oxskin/all-skins.json'
    skins = json.load(open(path, encoding='utf-8'))
    total = 0
    failed = 0
    for sid in sorted(skins):
        rows = check(sid, skins[sid])
        bad = [r for r in rows if not r[3]]
        total += len(rows)
        failed += len(bad)
        mark = 'OK  ' if not bad else 'FAIL'
        print(f'{mark} {sid:22s} ' + ' '.join(f'{r[1]:.2f}' for r in rows))
        for name, r, floor, ok in bad:
            print(f'       └ {name}: {r:.2f} < {floor}')
    print(f'\n{total} 项组合，{failed} 项低于门槛')
    return 1 if failed else 0

sys.exit(main())
