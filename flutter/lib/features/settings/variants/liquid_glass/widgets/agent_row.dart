import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';

class GlassAgentData {
  const GlassAgentData({
    required this.id,
    required this.name,
    required this.model,
    required this.status,
    required this.isOnline,
    required this.isOverridden,
    required this.persona,
    required this.memoryScope,
  });

  final String id;
  final String name;
  final String model;
  final String status;
  final bool isOnline;
  final bool isOverridden;
  final String persona;
  final String memoryScope;
}

class GlassAgentRow extends StatelessWidget {
  const GlassAgentRow({
    super.key,
    required this.agent,
    required this.onTap,
  });

  final GlassAgentData agent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : const Color(0xFF10141A);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: OxGlassSurface(
        blurSigma: 20,
        saturation: 1.3,
        borderRadius: BorderRadius.circular(18),
        tintColor: isDark
            ? Colors.white.withValues(alpha: 0.09)
            : Colors.white.withValues(alpha: 0.6),
        fallbackColor:
            isDark ? const Color(0xFF1E2430) : const Color(0xFFEAF0F6),
        borderColor: fg.withValues(alpha: 0.18),
        borderWidth: 1,
        innerHighlightColor: Colors.white.withValues(alpha: 0.3),
        tier: OxGlassBlurTier.staticBlur,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 21,
                  backgroundColor: fg.withValues(alpha: 0.14),
                  child: Text(
                    // 名字可能为空（用户清空或外部导入），
                    // characters.first 在空串上会抛 StateError。
                    agent.name.characters.isEmpty
                        ? '?'
                        : agent.name.characters.first,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        agent.name,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${agent.model} · ${agent.isOverridden ? "独立覆盖" : "继承全局"}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: fg.withValues(alpha: 0.62),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: (agent.isOnline
                            ? const Color(0xFF38BDF8)
                            : fg)
                        .withValues(alpha: 0.18),
                  ),
                  child: Text(
                    agent.status,
                    style: TextStyle(fontSize: 11.5, color: fg),
                  ),
                ),
                const SizedBox(width: 8),
                Text('›', style: TextStyle(fontSize: 18, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
