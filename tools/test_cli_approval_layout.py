from concurrent.futures import ThreadPoolExecutor
from io import StringIO
import os
import select
import time
import unittest
from unittest.mock import MagicMock, PropertyMock, patch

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
                      patch.object(tui, "read_terminal_approval", return_value=False) as read):
                    self.assertFalse(view.approval("read", '{"path": "fixture.txt"}'))
                rows = status.getvalue().splitlines()
                self.assertTrue(all(tui.columns(line) < width for line in rows), rows)
                if width == 28:
                    self.assertEqual(rows[-4:], ["  [y] 允许本次", "  [n] [Enter] 默认拒绝", "  [Ctrl+C] 停止本轮", "  [q] 退出客户端"])
                    read.assert_called_once_with(None, status, "  选择 ❯ ", bracketed=True)
                else:
                    self.assertEqual(rows[-1], "  [y] 允许本次    [n] [Enter] 默认拒绝    [Ctrl+C] 停止本轮    [q] 退出客户端")
                    read.assert_called_once_with(None, status, "  ❯ ", bracketed=True)


    @unittest.skipUnless(os.name == "posix", "requires a POSIX terminal")
    def test_each_choice_waits_for_new_input_and_restores_the_terminal(self):
        import termios

        master, slave = os.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        source = self.enterContext(os.fdopen(os.dup(slave), "r"))
        status = self.enterContext(os.fdopen(os.dup(slave), "w"))
        before = termios.tcgetattr(slave)
        for data, expected in ((b"y\r", True), (b"\r", False),
                               (b"\x1b[200~y\ny\x1b[201~\r", False),
                               (b"\x1b[A\r", False), (b"\x04", False)):
            with self.subTest(input=data):
                os.write(master, b"n\n")
                with ThreadPoolExecutor(max_workers=1) as pool:
                    result = pool.submit(bridge.read_terminal_approval, source, status, "choice> ",
                                         bracketed=True)
                    try:
                        seen = bytearray()
                        end = time.monotonic() + 2
                        while b"choice> " not in seen:
                            wait = end - time.monotonic()
                            self.assertGreater(wait, 0)
                            self.assertTrue(select.select([master], [], [], wait)[0])
                            seen.extend(os.read(master, 4096))
                        self.assertFalse(result.done())
                        os.write(master, data)
                        self.assertIs(result.result(timeout=2), expected)
                    finally:
                        if not result.done():
                            os.write(master, b"\x04\n")
                self.assertEqual(termios.tcgetattr(slave), before)
        with ThreadPoolExecutor(max_workers=1) as pool:
            result = pool.submit(bridge.read_terminal_approval, source, status, "choice> ",
                                 bracketed=True)
            seen = bytearray()
            end = time.monotonic() + 2
            while b"choice> " not in seen:
                wait = end - time.monotonic()
                self.assertGreater(wait, 0)
                self.assertTrue(select.select([master], [], [], wait)[0])
                seen.extend(os.read(master, 4096))
            os.write(master, b"q\r")
            with self.assertRaises(bridge.ApprovalClientQuit):
                result.result(timeout=2)
        self.assertEqual(termios.tcgetattr(slave), before)

    def test_permission_request_does_not_consume_piped_text(self):
        input_text, status = StringIO("document contents\n"), StringIO()
        response = MagicMock()
        response.__enter__.return_value.status = 200
        with patch.object(bridge, "terminal_request", return_value=response) as request:
            bridge.terminal_approval(None, None, "session", {"approval_id": "a" * 32},
                                     input_text, status)
        self.assertEqual(request.call_args.args[-1], {"decision": "reject"})
        self.assertEqual(input_text.tell(), 0)
        self.assertIn("已拒绝", status.getvalue())


if __name__ == "__main__":
    unittest.main()
