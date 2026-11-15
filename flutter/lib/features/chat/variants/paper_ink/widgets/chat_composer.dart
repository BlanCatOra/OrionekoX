import 'package:material_ui/material_ui.dart';

class PaperChatComposer extends StatelessWidget {
  const PaperChatComposer({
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

  static const Color _paperBg = Color(0xFFF7F4EE);
  static const Color _fieldBg = Color(0xFFFDFBF7);
  static const Color _border = Color(0xFFDCD5C9);
  static const Color _inkPrimary = Color(0xFF1C1B18);
  static const Color _inkMuted = Color(0xFF68635B);
  static const Color _cinnabar = Color(0xFFB43E2F);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: _paperBg,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                icon: const Icon(Icons.attach_file, size: 20),
                color: _inkMuted,
                tooltip: '添加附件',
                onPressed: isStreaming ? null : onAttach,
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _fieldBg,
                    border: Border.all(color: _border),
                    borderRadius: BorderRadius.circular(4),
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
                          fontSize: 15,
                          height: 1.45,
                          color: _inkPrimary,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '写下你的指令或批注…',
                          hintStyle: TextStyle(
                            color: _inkMuted,
                            fontSize: 14.5,
                          ),
                          contentPadding: EdgeInsets.symmetric(vertical: 4),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: controller,
                        builder: (context, value, _) {
                          final len = value.text.length;
                          if (len == 0) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '$len 字',
                              style: const TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: _inkMuted,
                              ),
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
                  tooltip: '停止输出',
                  style: IconButton.styleFrom(
                    backgroundColor: _cinnabar,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  icon: const Icon(Icons.stop_rounded, size: 20),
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
                        backgroundColor: _inkPrimary,
                        disabledBackgroundColor: _border,
                        foregroundColor: _paperBg,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 20),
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
