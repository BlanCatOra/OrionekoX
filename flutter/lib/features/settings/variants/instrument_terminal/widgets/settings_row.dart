import 'package:material_ui/material_ui.dart';

enum TerminalRowKind { navigation, picker, toggle, readOnly }

class TerminalSettingItem {
  const TerminalSettingItem({
    required this.code,
    required this.title,
    required this.kind,
    this.valueText,
    this.boolValue = false,
    this.options = const [],
    this.isDanger = false,
    this.dangerScope,
    this.requiresConfirm = false,
    this.overrideState,
    this.onTap,
    this.onToggle,
    this.onPick,
  });

  final String code;
  final String title;
  final TerminalRowKind kind;
  final String? valueText;
  final bool boolValue;
  final List<String> options;
  final bool isDanger;
  final String? dangerScope;
  final bool requiresConfirm;
  final String? overrideState; // 'INHERIT' or 'OVERRIDE'
  final VoidCallback? onTap;
  final ValueChanged<bool>? onToggle;
  final ValueChanged<String>? onPick;
}

class TerminalSettingsRow extends StatefulWidget {
  const TerminalSettingsRow({super.key, required this.item});

  final TerminalSettingItem item;

  @override
  State<TerminalSettingsRow> createState() => _TerminalSettingsRowState();
}

class _TerminalSettingsRowState extends State<TerminalSettingsRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFE2E6E1) : const Color(0xFF141815);
    final accent = isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E);
    final muted = fg.withValues(alpha: 0.48);
    final danger = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    final gridLine = fg.withValues(alpha: 0.14);

    final isInteractive = item.kind != TerminalRowKind.readOnly;

    final row = Container(
      constraints: BoxConstraints(
        minHeight: item.kind == TerminalRowKind.readOnly ? 44 : 48,
      ),
      decoration: BoxDecoration(
        color: _focused ? accent.withValues(alpha: 0.08) : Colors.transparent,
        border: Border(
          bottom: BorderSide(color: gridLine, width: 1),
          left: BorderSide(
            color: _focused ? accent : Colors.transparent,
            width: 3,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              item.code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                color: item.isDanger ? danger : muted,
              ),
            ),
          ),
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
                          fontSize: 14,
                          fontWeight: item.isDanger
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: item.isDanger
                              ? danger
                              : (isInteractive ? fg : muted),
                        ),
                      ),
                    ),
                    if (item.overrideState != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: item.overrideState == 'OVERRIDE'
                                ? accent
                                : muted,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          item.overrideState == 'OVERRIDE' ? '覆盖' : '继承',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            color: item.overrideState == 'OVERRIDE'
                                ? accent
                                : muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (item.dangerScope != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      item.dangerScope!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: danger.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _buildControl(fg, accent, muted, danger, gridLine),
        ],
      ),
    );

    if (!isInteractive) {
      return Semantics(readOnly: true, child: row);
    }

    return InkWell(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: () => _handleTap(context),
      child: row,
    );
  }

  Widget _buildControl(
    Color fg,
    Color accent,
    Color muted,
    Color danger,
    Color gridLine,
  ) {
    final item = widget.item;
    switch (item.kind) {
      case TerminalRowKind.navigation:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.valueText != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  item.valueText!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    color: item.isDanger ? danger : muted,
                  ),
                ),
              ),
            const SizedBox(width: 8),
            Text(
              '[→]',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: item.isDanger ? danger : accent,
              ),
            ),
          ],
        );
      case TerminalRowKind.picker:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            border: Border.all(color: gridLine, width: 1),
            color: fg.withValues(alpha: 0.04),
          ),
          child: Text(
            '${item.valueText ?? ""} ▾',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              color: fg,
            ),
          ),
        );
      case TerminalRowKind.toggle:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => item.onToggle?.call(!item.boolValue),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: item.boolValue ? accent : gridLine,
                    width: 1,
                  ),
                  color: item.boolValue
                      ? accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                ),
                child: Text(
                  item.boolValue ? 'ON ' : 'OFF',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: item.boolValue ? accent : muted,
                  ),
                ),
              ),
            ),
          ),
        );
      case TerminalRowKind.readOnly:
        return Text(
          item.valueText ?? '',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            color: muted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
    }
  }

  Future<void> _handleTap(BuildContext context) async {
    final item = widget.item;
    if (item.kind == TerminalRowKind.toggle) {
      item.onToggle?.call(!item.boolValue);
      return;
    }
    if (item.kind == TerminalRowKind.picker && item.options.isNotEmpty) {
      final picked = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('${item.code} · ${item.title}'),
          children: item.options
              .map(
                (opt) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, opt),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(opt),
                      if (opt == item.valueText) const Text('[*]'),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      );
      if (picked != null) item.onPick?.call(picked);
      return;
    }
    if (item.requiresConfirm) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('确认执行 ${item.code}？'),
          content: Text(item.dangerScope ?? '不可逆操作，请核对影响范围。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ABORT'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('EXECUTE'),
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
