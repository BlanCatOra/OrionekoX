import unittest

from test_ox_harness_bridge import bridge


class TerminalUnicodeTest(unittest.TestCase):
    def test_plain_and_streamed_output_keep_joiners_but_remove_terminal_controls(self):
        tui = bridge.desktop_module("ox_tui")
        expected = "👩\u200d💻 e\u0301 نیم\u200cفاصله"
        self.assertEqual(bridge.terminal_text(expected + "\x1b\x07\u202e"), expected)
        cleaner = tui.DisplayText()
        chunks = ("👩", "\u200d", "💻 e", "\u0301 نیم", "\u200cفاصله\x1b]0;ignored", "\x07\u202e")
        output = "".join(cleaner.feed(chunk) for chunk in chunks) + cleaner.feed("", final=True)
        self.assertEqual(output, expected)

    def test_joined_glyphs_stay_whole_when_wrapping_and_clipping(self):
        tui = bridge.desktop_module("ox_tui")
        for glyph in ("👩\u200d💻", "👍🏽", "🇨🇳"):
            with self.subTest(glyph=glyph):
                self.assertEqual(tui.columns(glyph), 2)
                self.assertEqual(tui.fit("A" + glyph + "B", 3), "A…")
                self.assertEqual(list(tui.wrapped("A" + glyph + "B", 3)), ["A" + glyph, "B"])
        self.assertEqual(list(tui.wrapped("e\u0301x", 1)), ["e\u0301", "x"])
        self.assertEqual(tui.columns("نیم\u200cفاصله"), len("نیمفاصله"))


if __name__ == "__main__":
    unittest.main()
