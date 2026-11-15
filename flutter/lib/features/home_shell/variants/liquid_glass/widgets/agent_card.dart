import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';

class LiquidGlassAgentCard extends StatefulWidget {
  const LiquidGlassAgentCard({
    super.key,
    required this.agentName,
    required this.messageCount,
    required this.memoryCount,
    required this.daysTogether,
    required this.onOpenSession,
  });

  final String agentName;
  final int messageCount;
  final int memoryCount;
  final int daysTogether;
  final VoidCallback onOpenSession;

  @override
  State<LiquidGlassAgentCard> createState() => _LiquidGlassAgentCardState();
}

class _LiquidGlassAgentCardState extends State<LiquidGlassAgentCard> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _visible = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final Duration duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

    return AnimatedOpacity(
      opacity: _visible ? 1.0 : 0.0,
      duration: duration,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, 0.03),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: GestureDetector(
          onTap: widget.onOpenSession,
          child: OxGlassSurface(
            blurSigma: 20.0,
            saturation: 1.25,
            borderRadius: BorderRadius.circular(16),
            tintColor: const Color(0xAD1E2B36),
            fallbackColor: const Color(0xFF1A242D),
            borderColor: const Color(0x3DFFFFFF),
            borderWidth: 1.0,
            innerHighlightColor: const Color(0x24FFFFFF),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: Color(0xFF8AD1E6),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '在一起 ${widget.daysTogether} 天',
                        style: const TextStyle(
                          fontFamily: 'IBM Plex Sans',
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFC9D8E2),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.agentName,
                    style: const TextStyle(
                      fontFamily: 'IBM Plex Sans',
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFF3F7FA),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${widget.messageCount} 条消息 · ${widget.memoryCount} 条记忆已挂载',
                    style: const TextStyle(
                      fontFamily: 'IBM Plex Sans',
                      fontSize: 12,
                      color: Color(0xFFB3C3CE),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
