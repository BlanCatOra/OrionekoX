import os
import unittest
from unittest.mock import patch

from test_ox_harness_bridge import bridge


class MarkdownSectionsTest(unittest.TestCase):
    def test_monochrome_preserves_split_heading_markers_and_fenced_code(self):
        tui = bridge.desktop_module("ox_tui")
        chunks = ("#", " 发布", "检查\n#", "# ", "发布检查\n发布检查\n",
                  "   #", "## 交接说明\n", "`",
                  "``text\n# 保留代码注释\n## 原样代码\n``", "`\n",
                  "~~~text\n### 保留围栏正文\n~~~\n", "## 最后一行")
        with patch.dict(os.environ, {"NO_COLOR": "1"}):
            renderer = tui.Answer("33")
            output = "".join(renderer.feed(chunk) for chunk in chunks) + renderer.feed("", end=True)
        self.assertEqual(output, (
            "# 发布检查\n## 发布检查\n  发布检查\n   ### 交接说明\n"
            "```text\n# 保留代码注释\n## 原样代码\n```\n"
            "~~~text\n### 保留围栏正文\n~~~\n## 最后一行"
        ))

    def test_color_keeps_the_existing_heading_emphasis(self):
        tui = bridge.desktop_module("ox_tui")
        with patch.dict(os.environ):
            os.environ.pop("NO_COLOR", None)
            output = tui.Answer("33").feed("# Title\nTitle\n", end=True)
        self.assertEqual(output, "  \x1b[1mTitle\x1b[0m\n  Title\n")


if __name__ == "__main__":
    unittest.main()
