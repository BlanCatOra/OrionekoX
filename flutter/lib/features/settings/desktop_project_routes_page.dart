import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/harness_backend_discovery_notice.dart';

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
  bool _kiroDiscovered = false;
  String? _kiroUnavailable;
  OxHarnessCall? _backendRequest;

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
      final kiro =
          !widget.pickForSession ||
              routes.routes.any(
                (route) => route.backend == oxKiroHarnessBackend,
              )
          ? await _readKiroAvailability(directory)
          : (discovered: false, unavailable: null);
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _kiroDiscovered = kiro.discovered;
        _kiroUnavailable = kiro.unavailable;
      });
    } on OxHarnessException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) setState(() => _error = '无法读取本机项目路由。');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<({bool discovered, String? unavailable})> _readKiroAvailability(
    String directory,
  ) async {
    final call = _backendRequest = OxHarnessCall();
    final transport = OxHarnessTransport(resolveDesktop: widget.host.resolve);
    final config = OxHarnessConnectionConfig(
      harness: oxKiroHarnessBackend,
      endpoint: oxDesktopHarnessEndpoint,
      cwd: directory,
    );
    try {
      if (widget.pickForSession) {
        final health = await transport.health(config, call: call);
        final available =
            health.ok ||
            health.capability.state == OxHarnessCapabilityState.discovered;
        return (
          discovered: available,
          unavailable: available ? null : health.message,
        );
      }
      final backends = await transport.installedBackends(config, call: call);
      return (
        discovered: backends?.contains(oxKiroHarnessBackend) == true,
        unavailable: null,
      );
    } on OxHarnessException catch (error) {
      return (discovered: false, unavailable: error.message);
    } finally {
      _backendRequest = null;
    }
  }

  @override
  void dispose() {
    _backendRequest?.cancel();
    super.dispose();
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
        kiroDiscovered: _kiroDiscovered,
        route: route,
        isDefault: route != null && route.name == _routes?.defaultName,
        existingNames: _routes!.routes.map((route) => route.name).toSet(),
      ),
    );
    if (mounted && changed == true) await _read();
  }

  bool _canPick(OxDesktopProjectRoute route) =>
      !widget.pickForSession ||
      route.backend != oxKiroHarnessBackend ||
      _kiroDiscovered;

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
                      if (route.profile != oxHarnessDefaultProviderProfile)
                        route.profile,
                      if (_kiroUnavailable case final notice?
                          when !_canPick(route))
                        notice,
                    ].join(' · '),
                    wrapTitle: true,
                    subtitleMaxLines: 4,
                    showDivider: index < routes.routes.length - 1,
                    trailing: route.name == routes.defaultName
                        ? const OxBadge(label: '项目默认', tone: OxBadgeTone.accent)
                        : null,
                    showChevron: _canPick(route),
                    onTap: !_canPick(route)
                        ? null
                        : widget.pickForSession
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
    required this.kiroDiscovered,
    required this.route,
    required this.isDefault,
    required this.existingNames,
  });

  final OxDesktopHarnessHost host;
  final String directory, initialBackend;
  final OxDesktopProjectRoute? route;
  final bool isDefault, kiroDiscovered;
  final Set<String> existingNames;

  @override
  State<_OxDesktopProjectRouteEditor> createState() =>
      _OxDesktopProjectRouteEditorState();
}

class _OxDesktopProjectRouteEditorState
    extends State<_OxDesktopProjectRouteEditor> {
  Map<String, String> _backendOptions({required bool showKiro}) => {
    for (final backend in oxHarnessBridgeBackends)
      if (backend != 'fake' &&
          backend != 'generic' &&
          (backend != oxKiroHarnessBackend || showKiro))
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
      (_backendOptions(showKiro: widget.kiroDiscovered)
              .containsKey(widget.initialBackend)
          ? widget.initialBackend
          : 'codex');
  late final _initialProfile =
      widget.route?.profile ?? oxHarnessDefaultProviderProfile;
  late String _backend = _initialBackend;
  late String _profile = _initialProfile;
  late bool _makeDefault = widget.isDefault;
  Map<String, String>? _profiles;
  String? _profileError;
  int _profileRead = 0;
  OxHarnessCall? _diagnosticsCall;
  OxHarnessBackendDiscovery? _backendDiscovery;
  String? _backendDiagnosticsError;
  bool _saving = false;
  String? _error;

  OxHarnessBackendIssue? _issueFor(String backend) => _backendDiscovery
      ?.diagnostics
      .where((issue) => issue.backend == backend)
      .firstOrNull;

  OxHarnessBackendIssue? get _selectedIssue {
    final issue = _issueFor(_backend);
    return issue?.state == 'login_required' &&
            _profile != oxHarnessDefaultProviderProfile
        ? null
        : issue;
  }

  bool get _dirty =>
      _name.text != (widget.route?.name ?? '') ||
      _model.text != (widget.route?.model ?? '') ||
      _backend != _initialBackend ||
      _profile != _initialProfile ||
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
  void initState() {
    super.initState();
    unawaited(_readProfiles(_backend));
    unawaited(_readBackendDiagnostics());
  }

  Future<void> _readBackendDiagnostics() async {
    if (_diagnosticsCall != null || _saving) return;
    final call = OxHarnessCall();
    setState(() => _diagnosticsCall = call);
    bool current() =>
        mounted && identical(_diagnosticsCall, call) && !call.isCancelled;
    final transport = OxHarnessTransport(resolveDesktop: widget.host.resolve);
    try {
      final discovery = await transport.discoverBackends(
        OxHarnessConnectionConfig(
          harness: _backend,
          endpoint: oxDesktopHarnessEndpoint,
          cwd: widget.directory,
        ),
        call: call,
      );
      if (!current()) return;
      setState(() {
        if (discovery != null) {
          _backendDiscovery = discovery;
        }
        _backendDiagnosticsError =
            discovery == null && _backendDiscovery != null
            ? '主机未返回 CLI 清单。'
            : null;
      });
    } on OxHarnessException catch (error) {
      if (current()) setState(() => _backendDiagnosticsError = error.message);
    } finally {
      if (current()) setState(() => _diagnosticsCall = null);
    }
  }

  Future<void> _readProfiles(String backend) async {
    final request = ++_profileRead;
    bool current() => mounted && request == _profileRead;
    setState(() {
      if (_backend != backend) {
        _backend = backend;
        _profile = oxHarnessDefaultProviderProfile;
        _error = null;
      }
      _profiles = null;
      _profileError = null;
    });
    try {
      final profiles = await widget.host.listProjectProviderProfiles(
        widget.directory,
        backend,
      );
      if (!current()) return;
      setState(() => _profiles = {
        for (final profile in profiles) profile.id: profile.label,
      });
    } on OxHarnessException catch (error) {
      if (current()) setState(() => _profileError = error.message);
    } on Exception {
      if (current()) setState(() => _profileError = '无法读取本机 Provider 配置。');
    }
  }

  @override
  void dispose() {
    _diagnosticsCall?.cancel();
    _name.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _write(
    Future<void> Function() write, {
    bool savingRoute = false,
  }) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await write();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        if (savingRoute && _selectedIssue != null) {
          OxToast.show(
            context,
            '路由已保存。使用前请处理 CLI 问题。',
            tone: OxToastTone.warning,
          );
        }
        Navigator.of(context).pop(true);
      }
    } on OxHarnessException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
      if (error is OxDesktopProjectProfileUnavailable) {
        unawaited(_readProfiles(_backend));
      }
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
        profile: _profile,
      ),
      makeDefault: _makeDefault == widget.isDefault ? null : _makeDefault,
    ),
    savingRoute: true,
  );

  Future<void> _remove(OxDesktopProjectRoute route) async {
    final confirm = await OxDialog.confirm(
      context,
      title: '删除「${route.name}」？',
      message: '从当前项目移除此路由。现有对话仍使用创建时的配置。',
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
    final profiles = _profiles;
    final profileError = _profileError;
    final diagnosticsError = _backendDiagnosticsError;
    final detecting = _diagnosticsCall != null;
    final discovery = _backendDiscovery;
    final kiroAvailable =
        discovery?.backends.contains(oxKiroHarnessBackend) ??
        widget.kiroDiscovered;
    final options = _backendOptions(
      showKiro:
          kiroAvailable ||
          _backend == oxKiroHarnessBackend ||
          route?.backend == oxKiroHarnessBackend,
    );
    final optionSubtitles = discovery == null
        ? const <String, String>{}
        : oxHarnessBackendOptionStatus(discovery, includeMissing: true);
    final detected = discovery?.backends ?? const <String>[];
    final selectedIssue = _selectedIssue;
    if (_profile != oxHarnessDefaultProviderProfile &&
        optionSubtitles[_backend] == '待登录') {
      optionSubtitles[_backend] = 'CLI 默认待登录';
    }
    final selectedMissing = selectedIssue == null &&
        discovery != null && !detected.contains(_backend);
    final visibleIssue =
        selectedIssue ??
        (!selectedMissing && !options.containsKey(oxKiroHarnessBackend)
            ? _issueFor(oxKiroHarnessBackend)
            : null);
    final String? diagnosticsNote;
    if (diagnosticsError != null && !detecting) {
      diagnosticsNote = discovery == null
          ? 'CLI 检测失败。$diagnosticsError'
          : '仍显示上次检测结果。$diagnosticsError';
    } else if (selectedMissing) {
      diagnosticsNote = '主机未发现 ${oxHarnessLabel(_backend)}。';
    } else {
      diagnosticsNote = null;
    }
    final backends = {
      for (final id in detected)
        if (options[id] case final label? when !optionSubtitles.containsKey(id))
          id: label,
      for (final id in detected)
        if (options[id] case final label? when optionSubtitles.containsKey(id))
          id: label,
      for (final entry in options.entries)
        if (!detected.contains(entry.key)) entry.key: entry.value,
    };
    final missingProfile = profiles != null && !profiles.containsKey(_profile);
    final showProfiles =
        _backend != oxKiroHarnessBackend ||
        _profile != oxHarnessDefaultProviderProfile;
    return OxUnsavedChangesGuard(
      hasUnsavedChanges: _dirty && !_saving,
      child: PopScope(
        canPop: !_saving,
        child: OxPageScaffold(
          title: route == null ? '新增项目路由' : '编辑项目路由',
          trailing: OxButton(
            label: selectedIssue == null ? '保存' : '保存配置',
            size: OxButtonSize.compact,
            busy: _saving,
            onPressed:
                !_saving &&
                    _name.text.trim().isNotEmpty &&
                    _nameError == null &&
                    _modelError == null &&
                    (_profile == oxHarnessDefaultProviderProfile ||
                        profiles?.containsKey(_profile) == true)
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
                    options: backends,
                    optionSubtitles: optionSubtitles,
                    value: _backend,
                    onChanged: _saving ? null : _readProfiles,
                    searchHint: '搜索 CLI',
                  ),
                  if (detecting || discovery != null || diagnosticsError != null)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (visibleIssue != null)
                                OxHarnessBackendDiscoveryNotice(
                                  diagnostics: [visibleIssue],
                                ),
                              if (diagnosticsNote != null)
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    diagnosticsNote,
                                    style: t.typography.bodyMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(width: sp.sm),
                        OxButton(
                          label: detecting ? '正在检测' : '重新检测',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          busy: detecting &&
                              (discovery != null || diagnosticsError != null),
                          onPressed: detecting || _saving
                              ? null
                              : _readBackendDiagnostics,
                        ),
                      ],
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
                  if (showProfiles) ...[
                    SizedBox(height: sp.md),
                    OxSelectField(
                      label: 'Provider 配置',
                      options:
                          profiles ??
                          const {oxHarnessDefaultProviderProfile: 'CLI 默认'},
                      value: _profile,
                      onChanged: _saving || profiles == null
                          ? null
                          : (value) => setState(() {
                              _profile = value;
                              _error = null;
                            }),
                      asListRow: true,
                      searchHint: '搜索 Provider 配置',
                    ),
                    if (profileError != null) ...[
                      SizedBox(height: sp.sm),
                      OxStatusBanner(
                        title: profileError,
                        tone: OxStatusTone.error,
                        actionLabel: '重试',
                        onAction: _saving
                            ? null
                            : () => _readProfiles(_backend),
                      ),
                    ] else if (profiles == null)
                      Text('正在读取 Provider 配置', style: t.typography.bodyMuted)
                    else if (missingProfile) ...[
                      SizedBox(height: sp.sm),
                      const OxStatusBanner(
                        title: '当前 Provider 配置不可用',
                        message: '请选择可用配置再保存。',
                        tone: OxStatusTone.warning,
                      ),
                    ],
                  ],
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
