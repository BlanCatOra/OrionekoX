import 'package:material_ui/material_ui.dart';

enum PaperInkRowKind { navigation, picker, toggle, readOnly }

class PaperInkSettingItem {
  const PaperInkSettingItem({
    required this.id,
    required this.groupTitle,
    required this.title,
    required this.kind,
    this.valueText,
    this.boolValue = false,
    this.options = const [],
    this.isDanger = false,
    this.dangerScope,
    this.requiresConfirm = false,
    this.isOverridden = false,
    this.inheritedHint,
    this.onTap,
    this.onToggle,
    this.onPick,
  });

  final String id;
  final String groupTitle;
  final String title;
  final PaperInkRowKind kind;
  final String? valueText;
  final bool boolValue;
  final List<String> options;
  final bool isDanger;
  final String? dangerScope;
  final bool requiresConfirm;
  final bool isOverridden;
  final String? inheritedHint;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onToggle;
  final ValueChanged<String>? onPick;
}

class PaperInkSettingsRow extends StatefulWidget {
  const PaperInkSettingsRow({super.key, required this.item});

  final PaperInkSettingItem item;

  @override
  State<PaperInkSettingsRow> createState() => _PaperInkSettingsRowState();
}

class _PaperInkSettingsRowState extends State<PaperInkSettingsRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFEBE6DC) : const Color(0xFF1C1B18);
    final mutedInk = ink.withValues(alpha: 0.55);
    final dangerInk =
        isDark ? const Color(0xFFE57373) : const Color(0xFFB3261E);
    final ruleColor = ink.withValues(alpha: 0.12);

    final isInteractive = item.kind != PaperInkRowKind.readOnly;
    final titleColor = item.isDanger
        ? dangerInk
        : (item.kind == PaperInkRowKind.readOnly ? mutedInk : ink);

    final Widget content = Container(
      constraints: BoxConstraints(
        minHeight: item.kind == PaperInkRowKind.readOnly ? 44 : 50,
      ),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: _focused ? ink : Colors.transparent,
            width: 2.5,
          ),
          bottom: BorderSide(color: ruleColor, width: 0.8),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
                          fontSize: item.kind == PaperInkRowKind.readOnly
                              ? 14
                              : 15.5,
                          fontWeight: item.isDanger
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: titleColor,
                          height: 1.3,
                        ),
                      ),
                    ),
                    if (item.inheritedHint != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        item.isOverridden ? '已覆盖' : '继承',
                        style: TextStyle(
                          fontSize: 11,
                          color: item.isOverridden ? ink : mutedInk,
                          decoration: item.isOverridden
                              ? TextDecoration.underline
                              : TextDecoration.none,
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
                      color: dangerInk.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          _buildTrailing(context, ink, mutedInk, dangerInk),
        ],
      ),
    );

    if (!isInteractive) {
      return Semantics(
        readOnly: true,
        label: '${item.title} ${item.valueText ?? ""}',
        child: content,
      );
    }

    return InkWell(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: () => _handleTap(context),
      splashColor: ink.withValues(alpha: 0.06),
      highlightColor: ink.withValues(alpha: 0.04),
      child: content,
    );
  }

  Widget _buildTrailing(
    BuildContext context,
    Color ink,
    Color mutedInk,
    Color dangerInk,
  ) {
    final item = widget.item;
    switch (item.kind) {
      case PaperInkRowKind.navigation:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.valueText != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  item.valueText!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: item.isDanger ? dangerInk : mutedInk,
                  ),
                ),
              ),
            const SizedBox(width: 8),
            Text(
              '›',
              style: TextStyle(
                fontSize: 20,
                height: 1,
                color: item.isDanger ? dangerInk : ink.withValues(alpha: 0.7),
              ),
            ),
          ],
        );
      case PaperInkRowKind.picker:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.06),
            border: Border(
              bottom: BorderSide(color: ink.withValues(alpha: 0.45), width: 1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.valueText ?? '',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: ink,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '▾',
                style: TextStyle(fontSize: 12, color: ink),
              ),
            ],
          ),
        );
      case PaperInkRowKind.toggle:
        return _PaperInkStampSwitch(
          value: item.boolValue,
          ink: ink,
          onChanged: item.onToggle,
        );
      case PaperInkRowKind.readOnly:
        return Text(
          item.valueText ?? '',
          style: TextStyle(
            fontSize: 13,
            color: mutedInk,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
    }
  }

  Future<void> _handleTap(BuildContext context) async {
    final item = widget.item;
    if (item.kind == PaperInkRowKind.toggle) {
      item.onToggle?.call(!item.boolValue);
      return;
    }
    if (item.kind == PaperInkRowKind.picker && item.options.isNotEmpty) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              ...item.options.map(
                (opt) => ListTile(
                  minVerticalPadding: 12,
                  title: Text(opt),
                  trailing: opt == item.valueText ? const Text('✓') : null,
                  onTap: () => Navigator.pop(ctx, opt),
                ),
              ),
            ],
          ),
        ),
      );
      if (picked != null) item.onPick?.call(picked);
      return;
    }
    if (item.requiresConfirm) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('确认${item.title}？'),
          content: Text(item.dangerScope ?? '此操作不可撤销，请确认影响范围后继续。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认执行'),
            ),
          ],
        ),
      );
      if (confirmed == true) item.onTap?.call();
      return;
    }
    item.onTap?.call();
  }
}

class _PaperInkStampSwitch extends StatelessWidget {
  const _PaperInkStampSwitch({
    required this.value,
    required this.ink,
    this.onChanged,
  });

  final bool value;
  final Color ink;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged?.call(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 42,
            height: 22,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: value ? ink : Colors.transparent,
              border: Border.all(color: ink, width: 1.2),
              borderRadius: BorderRadius.circular(11),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 160),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: value
                      ? (Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF171614)
                          : const Color(0xFFF7F4EC))
                      : ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
