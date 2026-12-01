import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_window_control.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart'
    show OxToolContext;
import 'package:orionekox/core/widgets/ox_widgets.dart';

class DesktopWindowPicker extends StatefulWidget {
  const DesktopWindowPicker({
    super.key,
    required this.control,
    required this.owner,
    required this.agentName,
  });
  final OxDesktopWindowControl control;
  final OxToolContext owner;
  final String agentName;

  @override
  State<DesktopWindowPicker> createState() => _DesktopWindowPickerState();
}

class _DesktopWindowPickerState extends State<DesktopWindowPicker> {
  List<OxSharedWindow> _windows = const [];
  String? _error;
  bool _working = true, _selected = false;

  @override
  void initState() {
    super.initState();
    _list();
  }

  Future<void> _list() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final result = await widget.control.browse(widget.owner);
      if (mounted) setState(() => _windows = result);
    } on OxDesktopControlException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _select(OxSharedWindow w) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await widget.control.select(widget.owner, w);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        widget.control.release();
        return;
      }
      _selected = true;
      Navigator.of(context).pop();
    } on OxDesktopControlException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  void dispose() {
    if (!_selected &&
        widget.control.owner == widget.owner &&
        widget.control.window == null) {
      widget.control.release();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('选择交给${widget.agentName}操作的窗口', style: t.typography.bodyMuted),
        SizedBox(height: t.spacing.sm),
        if (_working) const LinearProgressIndicator(minHeight: 2),
        if (_error != null || !_working && _windows.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: t.spacing.md),
            child: Text(_error ?? '没有可共享的窗口', style: t.typography.body),
          ),
        for (final window in _windows)
          OxListTile(
            title: window.title.isEmpty ? window.application : window.title,
            subtitle: window.title.isEmpty || window.application == window.title
                ? null
                : window.application,
            onTap: _working ? null : () => _select(window),
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: OxButton(
            label: '刷新',
            tone: OxButtonTone.ghost,
            onPressed: _working ? null : _list,
          ),
        ),
      ],
    );
  }
}

class DesktopWindowStatus extends StatelessWidget {
  const DesktopWindowStatus({
    super.key,
    required this.control,
    required this.owner,
    required this.agentName,
  });
  final OxDesktopWindowControl control;
  final OxToolContext owner;
  final String agentName;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: control,
    builder: (context, _) {
      final w = control.window;
      if (w == null || control.owner != owner) return const SizedBox.shrink();
      final t = OxThemeScope.of(context);
      return ColoredBox(
        color: t.colors.surfaceSubtle,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: t.spacing.pageHorizontal),
          child: Row(
            children: [
              Icon(
                Icons.desktop_windows_outlined,
                size: 18,
                color: t.colors.accentInk,
              ),
              SizedBox(width: t.spacing.sm),
              Expanded(
                child: Text(
                  control.action.isEmpty
                      ? '$agentName · ${w.title.isEmpty ? w.application : w.title}'
                      : '$agentName · ${control.action}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.label,
                ),
              ),
              OxButton(
                label: '我来接管',
                size: OxButtonSize.compact,
                tone: OxButtonTone.ghost,
                onPressed: control.release,
              ),
            ],
          ),
        ),
      );
    },
  );
}
