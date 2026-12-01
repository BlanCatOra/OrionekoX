import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';

/// 页面退出前异步校验钩子：返回 true 允许离开，返回 false 阻止返回。
typedef OxBeforePopCallback = Future<bool> Function();

/// 全局或子树级返回拦截注册表，统一衔接顶栏返回按钮、系统返回键与跟手右滑返回。
class OxPopGuardController extends ChangeNotifier {
  final List<OxBeforePopCallback> _guards = <OxBeforePopCallback>[];

  void register(OxBeforePopCallback guard) {
    if (!_guards.contains(guard)) {
      _guards.add(guard);
      notifyListeners();
    }
  }

  void unregister(OxBeforePopCallback guard) {
    if (_guards.remove(guard)) notifyListeners();
  }

  bool get hasGuards => _guards.isNotEmpty;

  /// 自顶向下询问所有已注册守卫；任一守卫拒绝即中止返回。
  Future<bool> confirmCanPop() async {
    for (final guard in List<OxBeforePopCallback>.from(_guards.reversed)) {
      final allowed = await guard();
      if (!allowed) return false;
    }
    return true;
  }
}

/// 向下传递 [OxPopGuardController] 的作用域。
class OxPopGuardScope extends InheritedWidget {
  const OxPopGuardScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final OxPopGuardController controller;

  static OxPopGuardController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<OxPopGuardScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(OxPopGuardScope oldWidget) =>
      controller != oldWidget.controller;
}

/// 表单未保存改动返回守卫。
///
/// 当 [hasUnsavedChanges] 为 true 时，拦截系统返回键、顶栏返回按钮及壳层跟手右滑返回，
/// 弹出统一的 [OxDialog.confirm] 确认框，避免用户意外丢失未保存编辑内容。
class OxUnsavedChangesGuard extends StatefulWidget {
  const OxUnsavedChangesGuard({
    super.key,
    required this.hasUnsavedChanges,
    required this.child,
    this.title = '放弃未保存的修改？',
    this.message = '当前页面存在未保存改动，直接返回将丢失这些更改。',
    this.confirmLeaveLabel = '放弃并离开',
    this.stayLabel = '继续编辑',
    this.onDiscard,
  });

  final bool hasUnsavedChanges;
  final Widget child;
  final String title;
  final String message;
  final String confirmLeaveLabel;
  final String stayLabel;
  final VoidCallback? onDiscard;

  @override
  State<OxUnsavedChangesGuard> createState() => _OxUnsavedChangesGuardState();
}

class _OxUnsavedChangesGuardState extends State<OxUnsavedChangesGuard> {
  OxPopGuardController? _attachedController;
  bool _prompting = false;

  Future<bool> _guardCallback() async {
    if (!widget.hasUnsavedChanges) return true;
    if (_prompting || !mounted) return false;
    _prompting = true;
    try {
      final leave = await OxDialog.confirm(
        context,
        title: widget.title,
        message: widget.message,
        confirmLabel: widget.confirmLeaveLabel,
        cancelLabel: widget.stayLabel,
        destructive: true,
      );
      if (leave) {
        widget.onDiscard?.call();
      }
      return leave;
    } finally {
      _prompting = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = OxPopGuardScope.maybeOf(context);
    if (next != _attachedController) {
      _attachedController?.unregister(_guardCallback);
      _attachedController = next;
      _syncGuard();
    }
  }

  @override
  void didUpdateWidget(OxUnsavedChangesGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasUnsavedChanges != oldWidget.hasUnsavedChanges) _syncGuard();
  }

  void _syncGuard() {
    if (widget.hasUnsavedChanges) {
      _attachedController?.register(_guardCallback);
    } else {
      _attachedController?.unregister(_guardCallback);
    }
  }

  @override
  void dispose() {
    _attachedController?.unregister(_guardCallback);
    _attachedController = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final guardRoute = _attachedController == null && route?.isFirst == false;
    // 面板进出时，表单保留同一棵子树及其焦点和待提交的选择。
    return PopScope(
      canPop: !guardRoute || !widget.hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !guardRoute || route?.isCurrent != true) return;
        final allowed = await _guardCallback();
        if (allowed && context.mounted && route?.isCurrent == true) {
          route!.navigator?.pop();
        }
      },
      child: widget.child,
    );
  }
}
