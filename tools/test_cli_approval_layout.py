from io import StringIO
import os
import unittest
from unittest.mock import PropertyMock, patch

from test_ox_harness_bridge import bridge


class ApprovalLayoutTest(unittest.TestCase):
    def test_options_stay_together_and_narrow_input_has_its_own_line(self):
        tui = bridge.desktop_module("ox_tui")
        for width in (28, 82):
            with self.subTest(width=width), patch.dict(os.environ, {"NO_COLOR": "1"}):
                status = StringIO()
                view = tui.TerminalView(None, status, status)
                size = os.terminal_size((width, 24))
                with (patch.object(tui.TerminalView, "terminal_size", new_callable=PropertyMock, return_value=size),
                      patch.object(view, "prompt", return_value="") as read):
                    self.assertFalse(view.approval("read", '{"path": "fixture.txt"}'))
                rows = status.getvalue().splitlines()
                self.assertTrue(all(tui.columns(line) < width for line in rows), rows)
                if width == 28:
                    self.assertEqual(rows[-2:], ["  [y] 允许本次", "  [n] [Enter] 默认拒绝"])
                    read.assert_called_once_with("  选择 ❯ ")
                else:
                    self.assertEqual(rows[-1], "  [y] 允许本次    [n] [Enter] 默认拒绝  ❯ ")
                    read.assert_called_once_with("")


if __name__ == "__main__":
    unittest.main()
