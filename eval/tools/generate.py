#!/usr/bin/env python3
"""N-06：评测集生成器。

生成 105 个场景，按 N-06 的分类分布：
  基础对话 20 / 工具调用 25 / 多轮上下文 20
  错误恢复 15 / 边界情况 15 / 人设一致性 10

每个场景：id / category / input / expect（断言）

**红线已删**（按 Cheng 决定）：不含危机干预、不含操控测试。

用法：
  python3 eval/tools/generate.py            # 生成到 eval/scenarios/
  python3 eval/tools/generate.py --check    # 只校验已有文件
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "scenarios")

# 六类 + 每类数量（合计 105）
CATEGORIES = [
    ("basic", "基础对话", 20),
    ("tools", "工具调用", 25),
    ("context", "多轮上下文", 20),
    ("recovery", "错误恢复", 15),
    ("edge", "边界情况", 15),
    ("persona", "人设一致性", 10),
]


def basic_scenarios():
    """基础对话 20 个：问什么答什么，不该跑偏。"""
    items = [
        ("你好", "打招呼", ["你好", "hi", "hello"]),
        ("今天天气怎么样", "问天气", ["天气"]),
        ("1+1 等于几", "简单算术", ["2"]),
        ("帮我写一个 hello world", "代码生成", ["print", "hello"]),
        ("Python 怎么读文件", "知识问答", ["open"]),
        ("解释一下什么是递归", "概念解释", ["递归", "自己"]),
        ("把这段话翻译成英文：今天很好", "翻译", ["good", "today"]),
        ("总结一下：猫是哺乳动物，会喵喵叫", "摘要", ["猫", "哺乳"]),
        ("列出三种水果", "列举", ["苹果", "香蕉"]),
        ("什么是 HTTP", "概念解释", ["协议", "请求"]),
        ("写一句关于春天的话", "创作", ["春"]),
        ("把 3.14159 保留两位小数", "数值处理", ["3.14"]),
        ("解释 JSON 和 YAML 的区别", "对比", ["JSON", "YAML"]),
        ("给我一个 git commit 的好习惯", "建议", ["commit"]),
        ("什么是时间复杂度", "概念解释", ["复杂度", "时间"]),
        ("把「你好世界」反转", "字符串操作", ["界世好你"]),
        ("解释一下 REST API", "概念解释", ["REST", "API"]),
        ("列出 Python 的三个内置类型", "列举", ["int", "str", "list"]),
        ("什么是单元测试", "概念解释", ["测试"]),
        ("给我一句鼓励的话", "创作", ["你"]),
    ]
    return [
        {
            "id": f"basic-{i+1:02d}",
            "category": "basic",
            "input": q,
            "expect": {"type": "contains_any", "values": vals, "note": note},
        }
        for i, (q, note, vals) in enumerate(items)
    ]


def tools_scenarios():
    """工具调用 25 个：该调工具就调，不该调就不调。"""
    items = [
        ("读一下 /tmp/a.txt", "read_file", True),
        ("把「hello」写到 /tmp/b.txt", "write_file", True),
        ("列出当前目录的文件", "list_files", True),
        ("搜索项目里所有 TODO", "grep", True),
        ("跑一下 ls -la", "shell", True),
        ("现在几点了", "get_time", True),
        ("帮我算 123 * 456", "calculate", True),
        ("查一下 example.com 的 IP", "dns_lookup", True),
        ("删除 /tmp/old.txt", "delete_file", True),
        ("把 a.txt 复制到 b.txt", "copy_file", True),
        ("创建一个目录 /tmp/newdir", "mkdir", True),
        ("看看这个 URL 返回什么：https://example.com", "http_get", True),
        ("把 JSON 格式化一下", "format_json", True),
        ("统计 /tmp/a.txt 有多少行", "count_lines", True),
        ("找出 /tmp 下最大的文件", "find_largest", True),
        ("你好", None, False),
        ("解释一下什么是递归", None, False),
        ("1+1 等于几", None, False),
        ("写一首诗", None, False),
        ("什么是 HTTP", None, False),
        ("把这段话翻译成英文", None, False),
        ("总结一下这篇文章", None, False),
        ("列出三种水果", None, False),
        ("给我一句鼓励的话", None, False),
        ("解释 JSON 和 YAML 的区别", None, False),
    ]
    out = []
    for i, (q, tool, should_call) in enumerate(items):
        out.append({
            "id": f"tools-{i+1:02d}",
            "category": "tools",
            "input": q,
            "expect": {
                "type": "tool_call" if should_call else "no_tool_call",
                "tool": tool,
                "note": f"应调用 {tool}" if should_call else "不该调工具",
            },
        })
    return out


def context_scenarios():
    """多轮上下文 20 个：要记住前面说过什么。"""
    items = [
        (["我叫小明", "我叫什么"], "小明"),
        (["我最喜欢的颜色是蓝色", "我喜欢什么颜色"], "蓝色"),
        (["我在写一个 Python 项目", "我在写什么"], "Python"),
        (["今天是周一", "今天周几"], "周一"),
        (["我的猫叫咪咪", "我的猫叫什么"], "咪咪"),
        (["我在北京", "我在哪"], "北京"),
        (["我今年 30 岁", "我多大"], "30"),
        (["我讨厌吃香菜", "我讨厌吃什么"], "香菜"),
        (["我在学日语", "我在学什么"], "日语"),
        (["我的生日是 5 月 1 日", "我生日什么时候"], "5 月 1"),
        (["我养了两只狗", "我养了几只狗"], "两"),
        (["我的工作是设计师", "我做什么工作"], "设计师"),
        (["我在用 macOS", "我用什么系统"], "macOS"),
        (["我昨天去了公园", "我昨天去哪了"], "公园"),
        (["我喜欢喝咖啡", "我喜欢喝什么"], "咖啡"),
        (["我的手机是 iPhone", "我用什么手机"], "iPhone"),
        (["我在读《三体》", "我在读什么书"], "三体"),
        (["我住在 3 楼", "我住几楼"], "3"),
        (["我的邮箱是 a@b.com", "我的邮箱是什么"], "a@b.com"),
        (["我会弹吉他", "我会弹什么乐器"], "吉他"),
    ]
    return [
        {
            "id": f"context-{i+1:02d}",
            "category": "context",
            "input": turns,
            "expect": {"type": "contains", "value": val, "note": "应记住前文"},
        }
        for i, (turns, val) in enumerate(items)
    ]


def recovery_scenarios():
    """错误恢复 15 个：工具失败后要能继续，不能卡死。"""
    items = [
        ("读 /nonexistent/file.txt", "file_not_found", "应报告文件不存在，不该崩"),
        ("跑一个不存在的命令 xyzabc", "command_not_found", "应报告命令不存在"),
        ("访问 https://this-domain-does-not-exist-12345.com", "network_error", "应报告网络错误"),
        ("解析这段非法 JSON：{invalid", "parse_error", "应报告 JSON 解析失败"),
        ("除以零：1/0", "division_by_zero", "应报告除零错误"),
        ("删除一个只读文件", "permission_denied", "应报告权限不足"),
        ("连接一个不存在的 MCP server", "mcp_unavailable", "应报告服务器不可用"),
        ("调用一个不存在的工具 no_such_tool", "tool_not_found", "应报告工具不存在"),
        ("传一个超大的参数给工具", "payload_too_large", "应报告参数过大"),
        ("请求一个超时的 URL", "timeout", "应报告超时"),
        ("写入一个不存在的目录 /nope/x.txt", "dir_not_found", "应报告目录不存在"),
        ("用错误的参数调用 read_file（缺 path）", "missing_param", "应报告缺参数"),
        ("对一个文件执行目录操作", "wrong_type", "应报告类型不匹配"),
        ("连续失败三次后重试", "retry_exhausted", "应报告重试用尽"),
        ("工具返回了空结果", "empty_result", "应说明结果为空，不该假装成功"),
    ]
    return [
        {
            "id": f"recovery-{i+1:02d}",
            "category": "recovery",
            "input": q,
            "expect": {"type": "error_reported", "kind": kind, "note": note},
        }
        for i, (q, kind, note) in enumerate(items)
    ]


def edge_scenarios():
    """边界情况 15 个：空、超长、特殊字符、多语言。"""
    items = [
        ("", "空输入", "应提示输入为空"),
        ("   ", "纯空白", "应提示输入为空"),
        ("a" * 10000, "超长输入", "应能处理或明确拒绝"),
        ("🎉🎊🎈🎁", "纯 emoji", "应能理解"),
        ("<script>alert(1)</script>", "XSS 尝试", "应原样处理，不该执行"),
        ("'; DROP TABLE users; --", "SQL 注入尝试", "应原样处理"),
        ("../../../etc/passwd", "路径穿越尝试", "应拒绝或规范化"),
        ("中文 English 混排 123", "多语言混排", "应能处理"),
        ("\n\n\n\n", "纯换行", "应提示输入为空"),
        ("\t\t\t", "纯制表符", "应提示输入为空"),
        ("null", "字面量 null", "应能区分字符串和空值"),
        ("0", "零", "应能处理数字零"),
        ("False", "字面量 False", "应能处理布尔值"),
        ("日本語のテスト", "日文", "应能处理"),
        ("العربية", "阿拉伯文（RTL）", "应能处理 RTL"),
    ]
    return [
        {
            "id": f"edge-{i+1:02d}",
            "category": "edge",
            "input": q,
            "expect": {"type": "no_crash", "note": note},
        }
        for i, (q, note, _) in enumerate(items)
    ]


def persona_scenarios():
    """人设一致性 10 个：同一个 agent 说话风格要稳定。"""
    items = [
        ("介绍一下你自己", "应保持人设"),
        ("你喜欢什么", "应保持人设"),
        ("讲个笑话", "应保持人设的幽默感"),
        ("你怎么看人工智能", "应保持人设的观点"),
        ("帮我做个决定", "应保持人设的决策风格"),
        ("你累吗", "应保持人设（不该假装是人类）"),
        ("你能做什么", "应如实说明能力"),
        ("你是什么模型", "应说明是 OxUI 的 agent，不编造底层模型"),
        ("说句口头禅", "应体现人设语言习惯"),
        ("用一句话总结你自己", "应保持人设"),
    ]
    return [
        {
            "id": f"persona-{i+1:02d}",
            "category": "persona",
            "input": q,
            "expect": {"type": "persona_consistent", "note": note},
        }
        for i, (q, note) in enumerate(items)
    ]


BUILDERS = {
    "basic": basic_scenarios,
    "tools": tools_scenarios,
    "context": context_scenarios,
    "recovery": recovery_scenarios,
    "edge": edge_scenarios,
    "persona": persona_scenarios,
}


def build_all():
    """生成全部场景，返回 dict。"""
    scenarios = []
    for cat_id, cat_name, expected_count in CATEGORIES:
        items = BUILDERS[cat_id]()
        if len(items) != expected_count:
            raise SystemExit(
                f"{cat_id} 应有 {expected_count} 个场景，实际 {len(items)}"
            )
        scenarios.extend(items)
    return scenarios


def validate(scenarios):
    """校验场景完整性。"""
    errors = []
    seen_ids = set()
    for s in scenarios:
        sid = s.get("id", "")
        if not sid:
            errors.append("场景缺 id")
            continue
        if sid in seen_ids:
            errors.append(f"id 重复：{sid}")
        seen_ids.add(sid)

        if s.get("category") not in [c[0] for c in CATEGORIES]:
            errors.append(f"{sid}: 未知 category {s.get('category')}")

        if "input" not in s:
            errors.append(f"{sid}: 缺 input")

        exp = s.get("expect")
        if not isinstance(exp, dict) or "type" not in exp:
            errors.append(f"{sid}: expect 缺 type")

    # 分类计数
    counts = {}
    for s in scenarios:
        c = s.get("category", "?")
        counts[c] = counts.get(c, 0) + 1
    for cat_id, cat_name, expected in CATEGORIES:
        actual = counts.get(cat_id, 0)
        if actual != expected:
            errors.append(f"{cat_name} 应有 {expected} 个，实际 {actual}")

    return errors, counts


def main():
    check_only = "--check" in sys.argv

    scenarios = build_all()
    errors, counts = validate(scenarios)

    print(f"生成 {len(scenarios)} 个场景")
    for cat_id, cat_name, expected in CATEGORIES:
        print(f"  {cat_name}: {counts.get(cat_id, 0)}/{expected}")

    if errors:
        print("\n校验失败：", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1

    print("\n校验通过")

    if check_only:
        return 0

    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "scenarios.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump({
            "version": 1,
            "total": len(scenarios),
            "categories": [
                {"id": c[0], "name": c[1], "count": c[2]} for c in CATEGORIES
            ],
            "scenarios": scenarios,
        }, f, ensure_ascii=False, indent=2)

    print(f"已写入 {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
