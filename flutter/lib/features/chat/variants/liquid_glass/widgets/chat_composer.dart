import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';

class GlassChatComposer extends StatelessWidget {
  const GlassChatComposer({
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

  static const Color _textPrimary = Color(0xFFF2F5F9);
  static const Color _textMuted = Color(0xFF94A3B8);
  static const Color _iceCyan = Color(0xFF7DD3FC);
  static const Color _coralRed = Color(0xFFFB7185);

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset > 0 ? bottomInset : 12),
      child: OxGlassSurface(
        blurSigma: 22,
        saturation: 1.3,
        borderRadius: BorderRadius.circular(24),
        tintColor: const Color(0xFF162032).withValues(alpha: 0.72),
        fallbackColor: const Color(0xFF162032).withValues(alpha: 0.94),
        borderColor: Colors.white.withValues(alpha: 0.16),
        borderWidth: 0.9,
        innerHighlightColor: Colors.white.withValues(alpha: 0.14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                icon: const Icon(Icons.attach_file_rounded, size: 20),
                color: _textMuted,
                tooltip: '添加附件',
                onPressed: isStreaming ? null : onAttach,
              ),
              Expanded(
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
                        color: _textPrimary,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '输入消息…',
                        hintStyle: TextStyle(color: _textMuted, fontSize: 14.5),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (context, value, _) {
                        final len = value.text.length;
                        if (len == 0) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 2),
                          child: Text(
                            '$len 字',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                              color: _textMuted,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (isStreaming)
                IconButton.filled(
                  onPressed: onStop,
                  tooltip: '停止输出',
                  style: IconButton.styleFrom(
                    backgroundColor: _coralRed,
                    foregroundColor: Colors.white,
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
                        backgroundColor: _iceCyan,
                        disabledBackgroundColor:
                            Colors.white.withValues(alpha: 0.08),
                        foregroundColor: const Color(0xFF0B0F17),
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
