import 'package:material_ui/material_ui.dart';

import 'variants/instrument_terminal/chat_page.dart';
import 'variants/liquid_glass/chat_page.dart';
import 'variants/paper_ink/chat_page.dart';

enum ChatVariant { paperInk, instrumentTerminal, liquidGlass }

class ChatVariantSwitcher extends StatefulWidget {
  const ChatVariantSwitcher({super.key});

  @override
  State<ChatVariantSwitcher> createState() => _ChatVariantSwitcherState();
}

class _ChatVariantSwitcherState extends State<ChatVariantSwitcher> {
  ChatVariant _current = ChatVariant.paperInk;

  @override
  Widget build(BuildContext context) {
    final Widget page = switch (_current) {
      ChatVariant.paperInk => const PaperInkChatPage(),
      ChatVariant.instrumentTerminal => const InstrumentTerminalChatPage(),
      ChatVariant.liquidGlass => const LiquidGlassChatPage(),
    };

    return Stack(
      children: [
        page,
        Positioned(
          top: MediaQuery.paddingOf(context).top + 58,
          right: 12,
          child: Material(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _chip('纸墨', ChatVariant.paperInk),
                  _chip('终端', ChatVariant.instrumentTerminal),
                  _chip('玻璃', ChatVariant.liquidGlass),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, ChatVariant variant) {
    final selected = _current == variant;
    return GestureDetector(
      onTap: () => setState(() => _current = variant),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }
}
