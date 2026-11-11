#!/usr/bin/env python3
"""
K-05：扫描 OxUI 里的硬编码中文。

用法：
    python3 tools/scan_hardcoded_zh.py              # 汇总
    python3 tools/scan_hardcoded_zh.py --top 20     # 前 20 个文件
    python3 tools/scan_hardcoded_zh.py --file X.java  # 单文件明细
    python3 tools/scan_hardcoded_zh.py --baseline   # 生成基线 JSON

判定规则：
- 只看字符串字面量 "..." 里的中文
- 跳过注释（// /* */ 和 KDoc *）
- 跳过 \\uXXXX 转义形式（那些已经不在源码里显示中文，但仍是硬编码——
  单独统计为 "escaped"）
- 跳过 log/调试字符串（Log.*、System.out、throw new IllegalStateException
  里的技术消息不算用户可见文案）
"""
import re
import sys
import json
import glob
import os

ROOT = "TMessagesProj/src/main/java/org/telegram/ox"
ZH = re.compile(r'[\u4e00-\u9fa5]')
# 匹配 "..." 允许 \" 转义
STR = re.compile(r'"((?:[^"\\]|\\.)*)"')
# \uXXXX 形式的中文（4e00-9fa5）
ESC = re.compile(r'\\u([4-9][0-9a-fA-F]{3})')

# 这些调用里的中文不算用户可见文案
NON_UI = (
    'Log.', 'System.out', 'System.err', 'printStackTrace',
    'IllegalStateException', 'IllegalArgumentException', 'RuntimeException',
    'OxLog.', 'throw new',
)


def is_escaped_zh(s: str) -> bool:
    """字符串里有没有 \\uXXXX 形式的中文。"""
    for m in ESC.finditer(s):
        cp = int(m.group(1), 16)
        if 0x4e00 <= cp <= 0x9fa5:
            return True
    return False


def scan_file(path: str):
    """返回 (plain_hits, escaped_hits, details)。"""
    try:
        src = open(path, encoding='utf-8').read()
    except Exception:
        return 0, 0, []

    lines = src.split('\n')
    in_block = False
    plain = 0
    escaped = 0
    details = []

    for lineno, line in enumerate(lines, 1):
        s = line.strip()

        # 块注释状态
        if in_block:
            if '*/' in s:
                in_block = False
            continue
        if s.startswith('/*'):
            if '*/' not in s:
                in_block = True
            continue
        # 行注释 / KDoc
        if s.startswith('//') or s.startswith('*'):
            continue

        # 去掉行尾注释（简单处理，不处理字符串里的 //）
        code = line
        # 找所有字符串字面量
        for m in STR.finditer(code):
            body = m.group(1)
            # 判断这个字面量是否在非 UI 调用里
            start = m.start()
            prefix = code[:start]
            if any(k in prefix for k in NON_UI):
                continue
            if ZH.search(body):
                plain += 1
                details.append((lineno, 'plain', body[:60]))
            elif is_escaped_zh(body):
                escaped += 1
                details.append((lineno, 'escaped', body[:60]))

    return plain, escaped, details


def main():
    args = sys.argv[1:]
    files = sorted(glob.glob(os.path.join(ROOT, '**', '*.java'), recursive=True))

    results = []
    total_plain = total_escaped = 0
    for f in files:
        p, e, d = scan_file(f)
        if p or e:
            rel = f.replace(ROOT + '/', '')
            results.append({'file': rel, 'plain': p, 'escaped': e, 'details': d})
            total_plain += p
            total_escaped += e

    results.sort(key=lambda r: -(r['plain'] + r['escaped']))

    if '--baseline' in args:
        out = {
            'total_plain': total_plain,
            'total_escaped': total_escaped,
            'files': len(results),
            'per_file': [{'file': r['file'], 'plain': r['plain'],
                          'escaped': r['escaped']} for r in results],
        }
        print(json.dumps(out, ensure_ascii=False, indent=2))
        return

    if '--file' in args:
        idx = args.index('--file')
        target = args[idx + 1]
        for r in results:
            if target in r['file']:
                print(f"=== {r['file']} ===")
                print(f"plain={r['plain']} escaped={r['escaped']}\n")
                for lineno, kind, text in r['details']:
                    print(f"  {lineno:5d}  [{kind:7s}]  {text}")
                return
        print(f"未找到：{target}")
        return

    top = 20
    if '--top' in args:
        idx = args.index('--top')
        top = int(args[idx + 1])

    print(f"=== K-05 硬编码中文扫描 ===")
    print(f"总计: {total_plain} plain + {total_escaped} escaped = "
          f"{total_plain + total_escaped} 处")
    print(f"涉及: {len(results)} 个文件\n")
    print(f"{'plain':>6} {'escaped':>8}  file")
    for r in results[:top]:
        print(f"{r['plain']:>6} {r['escaped']:>8}  {r['file']}")


if __name__ == '__main__':
    main()
