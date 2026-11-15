import 'package:material_ui/material_ui.dart';

enum GlassRowKind { navigation, picker, toggle, readOnly }

class GlassSettingItem {
  const GlassSettingItem({
    required this.id,
    required this.title,
    required this.kind,
    this.valueText,
    this.boolValue = false,
    this.options = const [],
    this.isDanger = false,
    this.dangerScope,
    this.requiresConfirm = false,
    this.inheritBadge,
    this.onTap,
    this.onToggle,
    this.onPick,
  });

  final String id;
  final String title;
  final GlassRowKind kind;
  final String? valueText;
  final bool boolValue;
  final List<String> options;
  final bool isDanger;
  final String? dangerScope;
  final bool requiresConfirm;
  final String? inheritBadge; // '继承' or '覆盖'
  final VoidCallback? onTap;
  final ValueChanged<bool>? onToggle;
  final ValueChanged<String>? onPick;
}

class GlassSettingsRow extends StatefulWidget {
  const GlassSettingsRow({super.key, required this.item});

  final GlassSettingItem item;

  @override
  State<GlassSettingsRow> createState() => _GlassSettingsRowState();
}

class _GlassSettingsRowState extends State<GlassSettingsRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : const Color(0xFF10141A);
    final muted = fg.withValues(alpha: 0.55);
    final danger = isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F);
    final isInteractive = item.kind != GlassRowKind.readOnly;

    final row = Container(
      constraints: BoxConstraints(
        minHeight: item.kind == GlassRowKind.readOnly ? 44 : 52,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: _focused
            ? Border.all(color: fg.withValues(alpha: 0.7), width: 1.5)
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: item.isDanger
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: item.isDanger
                              ? danger
                              : (isInteractive ? fg : muted),
                        ),
                      ),
                    ),
                    if (item.inheritBadge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: fg.withValues(
                            alpha: item.inheritBadge == '覆盖' ? 0.18 : 0.07,
                          ),
                        ),
                        child: Text(
                          item.inheritBadge!,
                          style: TextStyle(
                            fontSize: 11,
                            color: item.inheritBadge == '覆盖' ? fg : muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (item.dangerScope != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.dangerScope!,
                    style: TextStyle(
                      fontSize: 12,
                      color: danger.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          _buildTrailing(fg, muted, danger),
        ],
      ),
    );

    if (!isInteractive) {
      return Semantics(readOnly: true, child: row);
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: () => _handleTap(context),
      child: row,
    );
  }

  Widget _buildTrailing(Color fg, Color muted, Color danger) {
    final item = widget.item;
    switch (item.kind) {
      case GlassRowKind.navigation:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.valueText != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  item.valueText!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: item.isDanger ? danger : muted,
                  ),
                ),
              ),
            const SizedBox(width: 8),
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: (item.isDanger ? danger : fg).withValues(alpha: 0.1),
              ),
              child: Text(
                '›',
                style: TextStyle(
                  fontSize: 16,
                  height: 1,
                  color: item.isDanger ? danger : fg,
                ),
              ),
            ),
          ],
        );
      case GlassRowKind.picker:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: fg.withValues(alpha: 0.12),
            border: Border.all(color: fg.withValues(alpha: 0.22), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.valueText ?? '',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
              const SizedBox(width: 5),
              Text('▾', style: TextStyle(fontSize: 12, color: fg)),
            ],
          ),
        );
      case GlassRowKind.toggle:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => item.onToggle?.call(!item.boolValue),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 46,
                height: 26,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: item.boolValue
                      ? const Color(0xFF38BDF8).withValues(alpha: 0.45)
                      : fg.withValues(alpha: 0.1),
                  border: Border.all(
                    color: fg.withValues(alpha: item.boolValue ? 0.5 : 0.25),
                  ),
                ),
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 180),
                  alignment: item.boolValue
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      case GlassRowKind.readOnly:
        return Text(
          item.valueText ?? '',
          style: TextStyle(fontSize: 13, color: muted),
        );
    }
  }

  Future<void> _handleTap(BuildContext context) async {
    final item = widget.item;
    if (item.kind == GlassRowKind.toggle) {
      item.onToggle?.call(!item.boolValue);
      return;
    }
    if (item.kind == GlassRowKind.picker && item.options.isNotEmpty) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: item.options
                .map(
                  (opt) => ListTile(
                    title: Text(opt),
                    trailing: opt == item.valueText
                        ? const Icon(Icons.check, size: 18)
                        : null,
                    onTap: () => Navigator.pop(ctx, opt),
                  ),
                )
                .toList(),
          ),
        ),
      );
      if (picked != null) item.onPick?.call(picked);
      return;
    }
    if (item.requiresConfirm) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('确认${item.title}？'),
          content: Text(item.dangerScope ?? '此操作不可逆，请确认。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认'),
            ),
          ],
        ),
      );
      if (ok == true) item.onTap?.call();
      return;
    }
    item.onTap?.call();
  }
}
