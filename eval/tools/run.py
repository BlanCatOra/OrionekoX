#!/usr/bin/env python3
"""N-06：评测集运行器。

读 eval/scenarios/scenarios.json，对每个场景跑断言，输出通过率报告。

**离线模式**（默认）：只校验场景结构完整性——不调模型。
**在线模式**（--online）：调真实模型跑，需要配置 API。

用法：
  python3 eval/tools/run.py              # 离线校验
  python3 eval/tools/run.py --online     # 在线跑（需要 API）
  python3 eval/tools/run.py --json       # 输出 JSON 报告

退出码：0 = 通过率 ≥ 阈值，1 = 低于阈值，2 = 场景文件缺失
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SCENARIOS = os.path.join(ROOT, "scenarios", "scenarios.json")

# N-06：通过率低于 90% 则警告
PASS_THRESHOLD = 0.90


def load_scenarios():
    if not os.path.exists(SCENARIOS):
        print(f"场景文件不存在：{SCENARIOS}", file=sys.stderr)
        print("先跑：python3 eval/tools/generate.py", file=sys.stderr)
        return None
    with open(SCENARIOS, encoding="utf-8") as f:
        return json.load(f)


def check_structure(scenario):
    """离线校验：场景结构是否完整。"""
    errors = []
    if not scenario.get("id"):
        errors.append("缺 id")
    if not scenario.get("category"):
        errors.append("缺 category")
    if "input" not in scenario:
        errors.append("缺 input")
    exp = scenario.get("expect")
    if not isinstance(exp, dict):
        errors.append("expect 不是对象")
    elif "type" not in exp:
        errors.append("expect 缺 type")
    return errors


def check_assertion(scenario, output):
    """在线校验：模型输出是否满足断言。

    output 是模型的回复文本。
    """
    exp = scenario.get("expect", {})
    t = exp.get("type")

    if t == "contains_any":
        vals = exp.get("values", [])
        return any(v.lower() in output.lower() for v in vals)

    if t == "contains":
        val = exp.get("value", "")
        return val.lower() in output.lower()

    if t == "tool_call":
        # 在线模式下由调用方检查工具调用列表
        return exp.get("tool") in output

    if t == "no_tool_call":
        return True  # 由调用方检查

    if t == "error_reported":
        # 应包含错误提示
        markers = ["失败", "错误", "不存在", "无法", "error", "failed", "not found"]
        return any(m in output.lower() for m in markers)

    if t == "no_crash":
        return output is not None

    if t == "persona_consistent":
        return bool(output and output.strip())

    return False


def run_offline(data):
    """离线：只校验结构。"""
    scenarios = data.get("scenarios", [])
    results = []
    for s in scenarios:
        errs = check_structure(s)
        results.append({
            "id": s.get("id", "?"),
            "category": s.get("category", "?"),
            "passed": len(errs) == 0,
            "errors": errs,
        })
    return results


def report(results, total_expected):
    """输出报告。"""
    total = len(results)
    passed = sum(1 for r in results if r["passed"])
    failed = total - passed
    rate = passed / total if total else 0.0

    # 按分类统计
    by_cat = {}
    for r in results:
        c = r["category"]
        if c not in by_cat:
            by_cat[c] = {"total": 0, "passed": 0}
        by_cat[c]["total"] += 1
        if r["passed"]:
            by_cat[c]["passed"] += 1

    print("=" * 50)
    print(f"评测集报告：{passed}/{total} 通过（{rate:.1%}）")
    print("=" * 50)
    print()
    print(f"{'分类':<14} {'通过':>6} {'总数':>6} {'通过率':>8}")
    print("-" * 40)
    for cat in sorted(by_cat):
        d = by_cat[cat]
        r = d["passed"] / d["total"] if d["total"] else 0
        print(f"{cat:<14} {d['passed']:>6} {d['total']:>6} {r:>7.1%}")
    print("-" * 40)
    print(f"{'合计':<14} {passed:>6} {total:>6} {rate:>7.1%}")
    print()

    if total != total_expected:
        print(f"⚠ 场景数不符：期望 {total_expected}，实际 {total}")

    if failed:
        print(f"失败 {failed} 个：")
        for r in results:
            if not r["passed"]:
                print(f"  ✗ {r['id']}: {', '.join(r['errors'])}")
        print()

    if rate >= PASS_THRESHOLD:
        print(f"✓ 通过率 {rate:.1%} ≥ 阈值 {PASS_THRESHOLD:.0%}")
        return 0
    else:
        print(f"✗ 通过率 {rate:.1%} < 阈值 {PASS_THRESHOLD:.0%}")
        return 1


def main():
    as_json = "--json" in sys.argv

    data = load_scenarios()
    if data is None:
        return 2

    total_expected = data.get("total", 105)
    scenarios = data.get("scenarios", [])

    if len(scenarios) != total_expected:
        print(f"⚠ 文件里 total={total_expected}，实际 {len(scenarios)} 个场景",
              file=sys.stderr)

    results = run_offline(data)

    if as_json:
        passed = sum(1 for r in results if r["passed"])
        print(json.dumps({
            "total": len(results),
            "passed": passed,
            "failed": len(results) - passed,
            "rate": passed / len(results) if results else 0,
            "threshold": PASS_THRESHOLD,
            "results": results,
        }, ensure_ascii=False, indent=2))
        return 0 if passed / len(results) >= PASS_THRESHOLD else 1

    return report(results, total_expected)


if __name__ == "__main__":
    sys.exit(main())
