import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

String _profileLabel(String profile) =>
    profile == 'official' ? 'CLI 默认' : profile;

typedef OxDesktopProjectRouteChoice = ({String name, String directory});

class OxDesktopProjectRoutesPage extends StatefulWidget {
  const OxDesktopProjectRoutesPage({
    super.key,
    required this.host,
    required this.directory,
    required this.initialBackend,
    this.pickForSession = false,
  });

  final OxDesktopHarnessHost host;
  final String directory, initialBackend;
  final bool pickForSession;

  @override
  State<OxDesktopProjectRoutesPage> createState() =>
      _OxDesktopProjectRoutesPageState();
}

class _OxDesktopProjectRoutesPageState
    extends State<OxDesktopProjectRoutesPage> {
  String? _directory;
  OxDesktopProjectRouteList? _routes;
  String? _error;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    if (_reading) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final directory =
          _directory ?? await widget.host.projectDirectory(widget.directory);
      if (!mounted) return;
      if (_directory == null) setState(() => _directory = directory);
      final routes = await widget.host.listProjectRoutes(directory);
      if (!mounted) return;
      setState(() => _routes = routes);
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) setState(() => _error = '无法读取本机项目路由。');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _edit([OxDesktopProjectRoute? route]) async {
    final directory = _directory;
    if (directory == null || _reading) return;
    final changed = await oxPushPage<bool>(
      context,
      _OxDesktopProjectRouteEditor(
        host: widget.host,
        directory: directory,
        initialBackend: widget.initialBackend,
        route: route,
        isDefault: route != null && route.name == _routes?.defaultName,
        existingNames: _routes!.routes.map((route) => route.name).toSet(),
      ),
    );
    if (mounted && changed == true) await _read();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final routes = _routes;
    final error = _error;
    return OxPageScaffold(
      title: widget.pickForSession ? '选择项目路由' : '项目路由',
      trailing: routes == null || routes.routes.isEmpty || widget.pickForSession
          ? null
          : OxButton(
              label: '新增路由',
              size: OxButtonSize.compact,
              onPressed: _reading || error != null ? null : () => _edit(),
            ),
      children: [
        if (_directory case final directory?) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('工作目录', style: t.typography.label),
                SizedBox(height: sp.xs),
                SelectableText(directory, style: t.typography.mono),
                if (!widget.pickForSession &&
                    routes?.routes.isNotEmpty == true) ...[
                  SizedBox(height: sp.sm),
                  Text('在此目录运行 ox 可使用这些路由。', style: t.typography.bodyMuted),
                ],
              ],
            ),
          ),
          SizedBox(height: sp.md),
        ],
        if (_reading)
          const OxLoadingState(title: '正在读取项目路由')
        else if (error != null)
          OxStatusBanner(
            title: error,
            tone: OxStatusTone.error,
            actionLabel: '重试',
            onAction: _read,
          )
        else if (routes != null && routes.routes.isEmpty)
          OxEmptyState(
            title: '暂无项目路由',
            actionHint: '为这个目录保存常用的 CLI 和模型。',
            actionLabel: '新增路由',
            onAction: () => _edit(),
            icon: Icons.route_outlined,
          )
        else if (routes != null)
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, route) in routes.routes.indexed)
                  OxListTile(
                    title: route.name,
                    subtitle: [
                      oxHarnessLabel(route.backend),
                      if (route.model.isNotEmpty) route.model,
                      if (route.profile != 'official')
                        _profileLabel(route.profile),
                    ].join(' · '),
                    wrapTitle: true,
                    subtitleMaxLines: 4,
                    showDivider: index < routes.routes.length - 1,
                    trailing: route.name == routes.defaultName
                        ? const OxBadge(label: '项目默认', tone: OxBadgeTone.accent)
                        : null,
                    showChevron: true,
                    onTap: widget.pickForSession
                        ? () => Navigator.of(context)
                              .pop((name: route.name, directory: _directory!))
                        : () => _edit(route),
                  ),
              ],
            ),
          ),
        if (!_reading &&
            error == null &&
            routes?.routes.isNotEmpty == true) ...[
          SizedBox(height: sp.sm),
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(
              label: '刷新路由',
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: _read,
            ),
          ),
        ],
      ],
    );
  }
}

class _OxDesktopProjectRouteEditor extends StatefulWidget {
  const _OxDesktopProjectRouteEditor({
    required this.host,
    required this.directory,
    required this.initialBackend,
    required this.route,
    required this.isDefault,
    required this.existingNames,
  });

  final OxDesktopHarnessHost host;
  final String directory, initialBackend;
  final OxDesktopProjectRoute? route;
  final bool isDefault;
  final Set<String> existingNames;

  @override
  State<_OxDesktopProjectRouteEditor> createState() =>
      _OxDesktopProjectRouteEditorState();
}

class _OxDesktopProjectRouteEditorState
    extends State<_OxDesktopProjectRouteEditor> {
  static final _backends = {
    for (final backend in oxHarnessBridgeBackends)
      if (backend != 'fake' && backend != 'generic')
        backend: oxHarnessLabel(backend),
  };
  static final _validName = RegExp(
    r'^[\p{L}\p{N}][\p{L}\p{N}_.-]{0,47}$',
    unicode: true,
  );
  late final _name = TextEditingController(text: widget.route?.name ?? '');
  late final _model = TextEditingController(text: widget.route?.model ?? '');
  late final _initialBackend =
      widget.route?.backend ??
      (_backends.containsKey(widget.initialBackend)
          ? widget.initialBackend
          : 'codex');
  late String _backend = _initialBackend;
  late bool _makeDefault = widget.isDefault;
  bool _saving = false;
  String? _error;

  bool get _dirty =>
      _name.text != (widget.route?.name ?? '') ||
      _model.text != (widget.route?.model ?? '') ||
      _backend != _initialBackend ||
      _makeDefault != widget.isDefault;

  String? get _nameError {
    if (widget.route != null) return null;
    final name = _name.text.trim();
    if (name.isEmpty) return null;
    if (widget.existingNames.contains(name)) return '该名称已存在，请返回编辑现有路由。';
    if (!_validName.hasMatch(name)) return '名称以字母或数字开头，最多 48 个字符。';
    return null;
  }

  String? get _modelError {
    final model = _model.text.trim();
    return model.startsWith('-') || model.runes.length > 200
        ? '模型最多 200 个字符，首字符不能是连字符。'
        : null;
  }

  @override
  void dispose() {
    _name.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _write(Future<void> Function() write) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await write();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) setState(() => _error = '无法更新此项目的路由，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() => _write(
    () => widget.host.saveProjectRoute(
      widget.directory,
      OxDesktopProjectRoute(
        name: _name.text.trim(),
        backend: _backend,
        model: _model.text.trim(),
        profile: widget.route?.profile ?? 'official',
      ),
      makeDefault: _makeDefault == widget.isDefault ? null : _makeDefault,
    ),
  );

  Future<void> _remove(OxDesktopProjectRoute route) async {
    final confirm = await OxDialog.confirm(
      context,
      title: '删除「${route.name}」？',
      message: '从当前项目移除此路由。现有对话仍使用创建时的后端和模型。',
      confirmLabel: '删除路由',
      destructive: true,
    );
    if (!mounted || !confirm) return;
    await _write(
      () => widget.host.removeProjectRoute(widget.directory, route.name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final route = widget.route;
    final error = _error;
    return OxUnsavedChangesGuard(
      hasUnsavedChanges: _dirty && !_saving,
      child: PopScope(
        canPop: !_saving,
        child: OxPageScaffold(
          title: route == null ? '新增项目路由' : '编辑项目路由',
          trailing: OxButton(
            label: '保存',
            size: OxButtonSize.compact,
            busy: _saving,
            onPressed:
                !_saving &&
                    _name.text.trim().isNotEmpty &&
                    _nameError == null &&
                    _modelError == null
                ? _save
                : null,
          ),
          children: [
            if (error != null) ...[
              OxStatusBanner(title: error, tone: OxStatusTone.error),
              SizedBox(height: sp.sm),
            ],
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (route == null)
                    OxTextField(
                      label: '路由名称',
                      hint: '例如 review',
                      helperText: '可使用字母、数字、下划线、点和连字符。',
                      controller: _name,
                      errorText: _nameError,
                      enabled: !_saving,
                      mono: true,
                      onChanged: (_) => setState(() {}),
                    )
                  else
                    Text(route.name, style: t.typography.cardTitle),
                  SizedBox(height: sp.md),
                  OxSelectField(
                    label: '执行后端',
                    options: _backends,
                    value: _backend,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _backend = value),
                    searchHint: '搜索 CLI',
                  ),
                  SizedBox(height: sp.md),
                  OxTextField(
                    label: '模型',
                    hint: '留空使用 CLI 默认模型',
                    controller: _model,
                    errorText: _modelError,
                    enabled: !_saving,
                    mono: true,
                    onChanged: (_) => setState(() {}),
                  ),
                  SizedBox(height: sp.md),
                  OxListTile(
                    title: 'Provider 配置',
                    subtitle: _profileLabel(route?.profile ?? 'official'),
                    horizontalPadding: 0,
                  ),
                  OxListTile(
                    title: '设为项目默认',
                    subtitle: '用于桌面与终端在此目录新建的会话。',
                    horizontalPadding: 0,
                    showDivider: false,
                    trailing: OxSwitch(
                      value: _makeDefault,
                      semanticLabel: '设为项目默认',
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _makeDefault = value),
                    ),
                  ),
                ],
              ),
            ),
            if (route != null) ...[
              SizedBox(height: sp.md),
              Align(
                alignment: Alignment.centerLeft,
                child: OxButton(
                  label: '删除路由',
                  tone: OxButtonTone.danger,
                  onPressed: _saving ? null : () => _remove(route),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
