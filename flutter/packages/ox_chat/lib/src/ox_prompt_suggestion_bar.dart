import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 单条开场快捷建议指令。
class OxPromptSuggestion {
  const OxPromptSuggestion({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// 书刊风对话开场快捷指令栏。
///
/// 默认以等宽单排卡片贴合输入区上方（适合 2–3 项高意图动作）；
/// 当 [scrollable] 为 `true` 时切换为带右侧柔化边缘的横向滚动条，适应更多预设提示词。
class OxPromptSuggestionBar extends StatelessWidget {
  const OxPromptSuggestionBar({
    super.key,
    required this.suggestions,
    required this.surfaceColor,
    required this.borderColor,
    required this.foregroundColor,
    required this.labelStyle,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.shadows,
    this.height = 46.0,
    this.gap = 10.0,
    this.scrollable = false,
  });

  final List<OxPromptSuggestion> suggestions;
  final Color surfaceColor;
  final Color borderColor;
  final Color foregroundColor;
  final TextStyle labelStyle;
  final BorderRadius borderRadius;
  final List<BoxShadow>? shadows;
  final double height;
  final double gap;
  final bool scrollable;

  Widget _buildTile(OxPromptSuggestion item) {
    return OxSpringPress(
      pressedScale: 0.97,
      onTap: item.onTap,
      child: Semantics(
        button: true,
        label: item.label,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: borderRadius,
            border: Border.all(color: borderColor, width: 1.0),
            boxShadow: shadows,
          ),
          child: Row(
            mainAxisSize: scrollable ? MainAxisSize.min : MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(item.icon, size: 16.5, color: foregroundColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle.copyWith(
                    fontSize: 13.0,
                    fontWeight: FontWeight.w500,
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    if (!scrollable) {
      return Row(
        children: <Widget>[
          for (var i = 0; i < suggestions.length; i++) ...<Widget>[
            if (i > 0) SizedBox(width: gap),
            Expanded(child: _buildTile(suggestions[i])),
          ],
        ],
      );
    }

    return ShaderMask(
      shaderCallback: (bounds) {
        return const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: <double>[0.0, 0.90, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            for (var i = 0; i < suggestions.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: gap),
              _buildTile(suggestions[i]),
            ],
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }
}
