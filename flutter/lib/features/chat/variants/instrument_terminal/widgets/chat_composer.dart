import 'package:material_ui/material_ui.dart';

class TermChatComposer extends StatelessWidget {
  const TermChatComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isStreaming,
    required this.onAttach,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isStreaming;
  final VoidCallback onAttach;
  final VoidCallback onSend;
  final VoidCallback onStop;

  static const Color _panel = Color(0xFF161B20);
  static const Color _inputBg = Color(0xFF0E1114);
  static const Color _border = Color(0xFF28303A);
  static const Color _textPrimary = Color(0xFFE6EDF3);
  static const Color _textMuted = Color(0xFF7D8590);
  static const Color _signalBlue = Color(0xFF58A6FF);
  static const Color _signalRed = Color(0xFFF85149);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: _panel,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                icon: const Icon(Icons.add_box_outlined, size: 20),
                color: _textMuted,
                tooltip: '附加文件',
                onPressed: isStreaming ? null : onAttach,
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _inputBg,
                    border: Border.all(color: _border),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      TextField(
                        controller: controller,
                        focusNode: focusNode,
                        minLines: 1,
                        maxLines: 6,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: _textPrimary,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '输入指令或追问…',
                          hintStyle: TextStyle(
                            color: _textMuted,
                            fontSize: 13.5,
                          ),
                          contentPadding: EdgeInsets.symmetric(vertical: 3),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: controller,
                        builder: (context, value, _) {
                          final len = value.text.length;
                          if (len == 0) return const SizedBox.shrink();
                          return Text(
                            'CH:$len',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                              color: _textMuted,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isStreaming)
                IconButton.filled(
                  onPressed: onStop,
                  tooltip: '中止',
                  style: IconButton.styleFrom(
                    backgroundColor: _signalRed,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  icon: const Icon(Icons.stop, size: 19),
                )
              else
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) {
                    final canSend = value.text.trim().isNotEmpty;
                    return IconButton.filled(
                      onPressed: canSend ? onSend : null,
                      tooltip: '发送',
                      style: IconButton.styleFrom(
                        backgroundColor: _signalBlue,
                        disabledBackgroundColor: _border,
                        foregroundColor: const Color(0xFF0E1114),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      icon: const Icon(Icons.keyboard_return, size: 19),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
