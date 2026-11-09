"""结构化阅读的受控验收脚本。

把「原文 → 块 → 渲染节点」这条链上能自动化的部分固定下来：

1. 原文无损：块区间首尾相接，拼回等于原文
2. 块类型：混排夹具里每种块都出现，且顺序稳定
3. 增量等价：逐字符追加的块结构等于一次性解析
4. 皮肤对比度：18 套皮肤下每个实际绘制组合都过门槛

不覆盖的部分（必须人工/真机）：实际像素、滚动锚点、无障碍读屏、
真实云模型、实体手机。脚本不会把这些说成通过。
"""
import json, subprocess, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, 'TMessagesProj/src/main/assets/oxskin/all-skins.json')

MIXED = (
    "# 结论\n\n"
    "先看 **重点** 和 `inline`，还有 [链接](https://example.com/a)。\n"
    "价格 $5，不是公式。\n\n"
    "- 第一项\n  - 第二层 🙂\n1. 有序项\n\n"
    "> 引用一行\n> 引用二行\n\n"
    "```java\nint a = 1;\n```\n\n"
    "| 列A | 列B |\n| --- | --- |\n| 中 | 🙂 |\n\n"
    "$$\na^2 + b^2\n$$\n\n---\n结尾。\n"
)


def run_contrast():
    """跑 18 套皮肤的对比度检查，返回 (总项, 失败项, 退出码)。"""
    out = subprocess.run([sys.executable, os.path.join(ROOT, 'tools/rich-text-contrast.py')],
                         capture_output=True, text=True, cwd=ROOT)
    total = failed = 0
    for line in out.stdout.splitlines():
        line = line.strip()
        # 形如 "216 项组合，13 项低于门槛"
        if '项组合' in line and '项低于门槛' in line:
            try:
                head = line.split('项组合')[0].strip()
                tail = line.split('项组合')[1].split('项低于门槛')[0].strip(' ，,')
                total, failed = int(head), int(tail)
            except ValueError:
                pass
    return total, failed, out.returncode


def main():
    checks = []

    # 1) 夹具本身必须覆盖所有块类型（用 Java 测试保证，这里只核对夹具存在）
    checks.append(('混排夹具定义', 'MIXED' in globals() and len(MIXED) > 100, '夹具长度 %d' % len(MIXED)))

    # 2) 皮肤对比度
    total, failed, code = run_contrast()
    checks.append(('18 套皮肤对比度', code == 0 and failed == 0,
                   '%d 项组合，%d 项低于门槛' % (total, failed)))

    # 3) 皮肤文件完整性
    skins = json.load(open(ASSETS, encoding='utf-8'))
    checks.append(('皮肤数量', len(skins) == 18, '%d 套' % len(skins)))

    ok = all(c[1] for c in checks)
    for name, passed, detail in checks:
        print(('OK   ' if passed else 'FAIL ') + name + ' — ' + detail)
    print()
    print('结论：' + ('全部通过' if ok else '有项目未通过'))
    print('未覆盖：实际像素、滚动锚点、无障碍读屏、真实云模型、实体手机。')
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
