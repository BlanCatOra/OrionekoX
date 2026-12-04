import io
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from test_ox_harness_bridge import ROOT, bridge


class TerminalStreamTextTest(unittest.TestCase):
    def test_mixed_chunks_keep_body_and_thinking_filters_independent(self):
        output, status = io.StringIO(), io.StringIO()
        reply = bridge.TerminalReply(output, status)
        first = "正文 👩\u200d"
        second = "💻 \x1b["
        third = "32m可见\x1b[0m ]0;字面原文"
        reply.write({"type": "text", "text": first})
        reply.write({"type": "thinking", "text": "开始 \x1b]0;内部"})
        reply.write({"type": "text", "text": second})
        reply.write({"type": "thinking", "text": "参数\x07结束"})
        reply.write({"type": "text", "text": third})
        self.assertTrue(reply.write({"type": "done", "text": first + second + third}))
        self.assertEqual(output.getvalue(), "正文 👩\u200d💻 可见 ]0;字面原文\n")
        self.assertEqual(status.getvalue(), "[思考] 开始 \n[思考] 结束\n")

    def test_matching_final_tail_finishes_the_pending_control_sequence(self):
        output, status = io.StringIO(), io.StringIO()
        reply = bridge.TerminalReply(output, status)
        prefix = "前段 \x1b]0;内部"
        reply.write({"type": "text", "text": prefix})
        self.assertEqual(output.getvalue(), "前段 ")
        reply.write({"type": "done", "text": prefix + "参数\x1b\\后段"})
        self.assertEqual(output.getvalue(), "前段 后段\n")

    def test_revised_final_text_starts_at_a_clean_boundary(self):
        output, status = io.StringIO(), io.StringIO()
        reply = bridge.TerminalReply(output, status)
        reply.write({"type": "text", "text": "旧片段 \x1b]0;未完成"})
        reply.write({"type": "done", "text": "新正文 \x1b[31m保留\x1b[0m"})
        self.assertEqual(output.getvalue(), "旧片段 \n[最终回复]\n新正文 保留\n")

    def test_single_file_host_filters_streams_with_no_desktop_modules(self):
        child = r'''
import io
import runpy
import sys
module = runpy.run_path(sys.argv[1])
body, status = io.StringIO(), io.StringIO()
reply = module["TerminalReply"](body, status)
reply.write({"type": "text", "text": "保留\x1b]0;内部"})
reply.write({"type": "text", "text": "参数\x07文字"})
reply.write({"type": "done"})
sys.stdout.write(body.getvalue())
'''
        with tempfile.TemporaryDirectory() as folder:
            host = Path(folder) / "ox-harness-bridge.py"
            shutil.copyfile(ROOT / host.name, host)
            run = subprocess.run([sys.executable, "-I", "-B", "-c", child, str(host)], capture_output=True,
                                 text=True, check=True, timeout=8)
        self.assertEqual(run.stdout, "保留文字\n")
        self.assertEqual(run.stderr, "")

    def test_split_sgr_and_osc_title_are_stripped_across_locales(self):
        import os
        child = r'''
import io
import runpy
import sys
module = runpy.run_path(sys.argv[1])
body, status = io.StringIO(), io.StringIO()
reply = module["TerminalReply"](body, status)
reply.write({"type": "text", "text": "\x1b[31"})
reply.write({"type": "text", "text": "m你好世界\x1b[0m\x1b]0;fixture-title\x07"})
reply.write({"type": "done", "text": "\x1b[31m你好世界\x1b[0m\x1b]0;fixture-title\x07"})
sys.stdout.buffer.write(body.getvalue().encode("utf-8"))
'''
        with tempfile.TemporaryDirectory() as folder:
            host = Path(folder) / "ox-harness-bridge.py"
            shutil.copyfile(ROOT / host.name, host)
            for locale in ("C.UTF-8", "C"):
                env = {**os.environ, "LC_ALL": locale, "LANG": locale}
                run = subprocess.run(
                    [sys.executable, "-I", "-B", "-c", child, str(host)],
                    capture_output=True, env=env, check=True, timeout=8,
                )
                self.assertEqual(run.stdout.decode("utf-8"), "你好世界\n")
                self.assertEqual(run.stderr, b"")


if __name__ == "__main__":
    unittest.main()
