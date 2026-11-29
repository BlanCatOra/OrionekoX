import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_platform.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class DeviceUsagePage extends StatefulWidget {
  const DeviceUsagePage({
    super.key,
    required this.agentName,
    required this.platform,
    required this.loadSelection,
    required this.saveSelection,
    required this.lastRead,
    required this.clearReadHistory,
  });

  static const title = '设备使用分享';

  final String agentName;
  final OxDeviceUsagePlatform platform;
  final Future<Set<String>> Function() loadSelection;
  final Future<void> Function(Set<String>) saveSelection;
  final Future<DateTime?> Function() lastRead;
  final Future<void> Function() clearReadHistory;

  @override
  State<DeviceUsagePage> createState() => _DeviceUsagePageState();
}

class _DeviceUsagePageState extends State<DeviceUsagePage>
    with WidgetsBindingObserver {
  Set<String>? _selection;
  OxDeviceUsageStatus? _status;
  List<OxDeviceUsageApp> _apps = const [];
  OxDeviceUsageToday? _today;
  ({bool available, DateTime? time})? _history;
  bool _loading = false;
  bool _openingSettings = false;
  bool _savingSelection = false;
  bool _clearingHistory = false;
  int _deviceRequest = 0;
  int _historyRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([_refreshDevice(), _refreshHistory()]);
  }

  Future<void> _refreshDevice({bool reloadSelection = true}) async {
    if (_savingSelection) return;
    final request = ++_deviceRequest;
    bool isCurrent() => mounted && request == _deviceRequest;
    setState(() {
      _loading = true;
      _status = null;
      _apps = const [];
      _today = null;
    });

    try {
      if (reloadSelection) {
        Set<String>? selection;
        try {
          selection = Set.unmodifiable(await widget.loadSelection());
        } catch (_) {
          // 应用选择读取失败时，仍可单独检查系统权限。
        }
        if (!isCurrent()) return;
        setState(() => _selection = selection);
      }

      final status = await widget.platform.status();
      if (!isCurrent()) return;
      if (status != OxDeviceUsageStatus.available) {
        setState(() => _status = status);
        return;
      }

      final catalog = await widget.platform.listApps();
      if (!isCurrent()) return;
      setState(() {
        _status = catalog.status;
        _apps = catalog.status == OxDeviceUsageStatus.available
            ? catalog.apps
            : const [];
      });
      final packages = [
        for (final app in _apps)
          if (_selection?.contains(app.packageName) ?? false) app.packageName,
      ];
      if (packages.isEmpty) return;

      final today = await widget.platform.queryToday(packages);
      if (!isCurrent()) return;
      setState(() {
        _today = today;
        switch (today.status) {
          case OxDeviceUsageStatus.permissionRequired:
          case OxDeviceUsageStatus.userLocked:
          case OxDeviceUsageStatus.unsupported:
            _status = today.status;
            _apps = const [];
          case OxDeviceUsageStatus.available:
          case OxDeviceUsageStatus.unavailable:
            break;
        }
      });
    } catch (_) {
      if (!isCurrent()) return;
      setState(() {
        if (_status == OxDeviceUsageStatus.available) {
          _today = const OxDeviceUsageToday(
            status: OxDeviceUsageStatus.unavailable,
          );
        } else {
          _status = OxDeviceUsageStatus.unavailable;
        }
      });
    } finally {
      if (isCurrent()) setState(() => _loading = false);
    }
  }

  Future<void> _refreshHistory() async {
    if (_clearingHistory) return;
    final request = ++_historyRequest;
    ({bool available, DateTime? time}) result;
    try {
      result = (available: true, time: await widget.lastRead());
    } catch (_) {
      result = (available: false, time: null);
    }
    if (mounted && request == _historyRequest) {
      setState(() => _history = result);
    }
  }

  Future<void> _openSystemSettings() async {
    if (_openingSettings) return;
    setState(() => _openingSettings = true);
    var opened = false;
    try {
      opened = await widget.platform.openSettings();
    } catch (_) {
      // 由页面统一提示系统设置打开失败。
    }
    if (!mounted) return;
    setState(() => _openingSettings = false);
    if (!opened) {
      OxToast.show(context, '无法打开 Android 使用情况访问设置。');
    }
  }

  Future<void> _chooseApps(Set<String> selected) async {
    if (ModalRoute.isCurrentOf(context) == false || _savingSelection) return;
    await OxSheet.show<void>(
      context,
      title: '选择分享应用',
      bodyHandlesScroll: true,
      child: _DeviceUsageAppPicker(
        apps: _apps,
        selected: selected,
        onSave: _saveSelection,
      ),
    );
  }

  Future<bool> _saveSelection(Set<String> selection) async {
    if (!mounted || _savingSelection) return false;
    _deviceRequest++;
    setState(() => _savingSelection = true);
    final next = Set<String>.unmodifiable(selection);
    try {
      await widget.saveSelection(next);
      if (mounted) setState(() => _selection = next);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (mounted) {
        setState(() => _savingSelection = false);
        unawaited(_refreshDevice(reloadSelection: false));
      }
    }
  }

  Future<void> _stopSharing() async {
    if (_savingSelection) return;
    final saved = await _saveSelection(const <String>{});
    if (mounted && !saved) {
      OxToast.show(context, '无法停止分享，请重试。', tone: OxToastTone.error);
    }
  }

  Future<void> _clearHistory() async {
    if (_clearingHistory) return;
    _historyRequest++;
    setState(() => _clearingHistory = true);
    try {
      await widget.clearReadHistory();
      if (mounted) setState(() => _history = (available: true, time: null));
    } catch (_) {
      if (mounted) {
        OxToast.show(context, '无法清除读取记录，请重试。', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _clearingHistory = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final selection = _selection;
    final hasSelection = selection?.isNotEmpty ?? false;
    final canChoose =
        selection != null &&
        !_savingSelection &&
        (hasSelection || _apps.isNotEmpty);
    final canOpenSettings = switch (_status) {
      OxDeviceUsageStatus.permissionRequired ||
      OxDeviceUsageStatus.available ||
      OxDeviceUsageStatus.unavailable => true,
      _ => false,
    };
    final permissionLabel = switch (_status) {
      null => '正在检查系统权限',
      OxDeviceUsageStatus.unsupported => '此设备不支持使用情况访问',
      OxDeviceUsageStatus.permissionRequired => '未授权，点按打开系统设置',
      OxDeviceUsageStatus.userLocked => '请解锁设备后刷新',
      OxDeviceUsageStatus.unavailable => '暂时无法读取系统状态',
      OxDeviceUsageStatus.available => '已授权，点按管理权限',
    };
    final selectionLabel = switch (selection) {
      null when _loading => '正在读取应用选择',
      null => '无法读取本机应用选择，请刷新',
      final selected when selected.isNotEmpty => '已选择 ${selected.length} 个应用',
      _ when _status == OxDeviceUsageStatus.available && _apps.isEmpty =>
        '没有可选应用',
      _ => '尚未选择应用',
    };
    final historyLabel = switch (_history) {
      null => '正在读取记录',
      (available: false, time: _) => '暂时无法读取，请刷新',
      (available: true, time: null) => '暂无读取记录',
      (available: true, time: final time?) => _formatReadTime(context, time),
    };

    return OxPageScaffold(
      title: DeviceUsagePage.title,
      subtitle: widget.agentName,
      showSubtitle: true,
      onRefresh: _refresh,
      trailing: OxIconButton(
        icon: Icons.refresh_rounded,
        semanticLabel: '刷新设备使用情况',
        tooltip: '刷新设备使用情况',
        onPressed: _loading ? null : _refresh,
      ),
      children: [
        Text(
          '批准工具调用后，所选应用的名称和今日前台使用时长可发送给当前配置的模型。应用选择仅保存在本机。',
          style: t.typography.bodyMuted,
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: 'Android 使用情况访问权限',
                subtitle: permissionLabel,
                showChevron: canOpenSettings,
                onTap: canOpenSettings && !_openingSettings
                    ? _openSystemSettings
                    : null,
              ),
              OxListTile(
                title: '选择分享应用',
                subtitle: selectionLabel,
                showChevron: canChoose,
                showDivider: hasSelection,
                onTap: canChoose ? () => _chooseApps(selection) : null,
              ),
              if (hasSelection)
                OxListTile(
                  title: '停止分享',
                  destructive: true,
                  showDivider: false,
                  onTap: _savingSelection ? null : _stopSharing,
                ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            title: 'Agent 最近读取',
            subtitle: historyLabel,
            showDivider: false,
            trailing: _history?.time == null
                ? null
                : OxIconButton(
                    icon: Icons.delete_outline_rounded,
                    semanticLabel: '清除读取记录',
                    tooltip: '清除读取记录',
                    onPressed: _clearingHistory ? null : _clearHistory,
                  ),
          ),
        ),
        if (selection != null &&
            selection.isNotEmpty &&
            _status == OxDeviceUsageStatus.available) ...[
          SizedBox(height: t.spacing.md),
          _todayCard(context, selection),
        ],
      ],
    );
  }

  Widget _todayCard(BuildContext context, Set<String> selection) {
    final apps = [
      for (final app in _apps)
        if (selection.contains(app.packageName)) app,
    ];
    final missingCount = selection.length - apps.length;
    final today = _today;
    final usage = today != null && today.status == OxDeviceUsageStatus.available
        ? today.foregroundByPackage
        : const <String, Duration>{};
    final end = today?.windowEnd;
    final hasUsage = apps.any(
      (app) => (usage[app.packageName] ?? Duration.zero) > Duration.zero,
    );
    final subtitle = switch (today?.status) {
      _ when apps.isEmpty => '所选应用当前不可用',
      null when _loading => '正在读取今日用量',
      OxDeviceUsageStatus.available when !hasUsage => '今日暂无前台使用记录',
      OxDeviceUsageStatus.available when end != null =>
        '截至 ${_formatClock(context, end)}，时长为估算值',
      OxDeviceUsageStatus.available => '时长为估算值',
      _ => '暂时无法读取今日用量，请刷新',
    };
    final partlyUnavailable = missingCount > 0 && apps.isNotEmpty;
    final rows = [
      if (hasUsage)
        for (final app in apps)
          (app.label, _formatDuration(usage[app.packageName] ?? Duration.zero)),
      if (partlyUnavailable) ('$missingCount 个已选应用当前不可用', null),
    ];
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          OxListTile(
            title: '今日前台使用',
            subtitle: subtitle,
            showDivider: rows.isNotEmpty,
          ),
          for (final (index, (label, duration)) in rows.indexed)
            OxListTile(
              title: label,
              subtitle: duration,
              showDivider: index < rows.length - 1,
            ),
        ],
      ),
    );
  }
}

class _DeviceUsageAppPicker extends StatefulWidget {
  const _DeviceUsageAppPicker({
    required this.apps,
    required this.selected,
    required this.onSave,
  });

  final List<OxDeviceUsageApp> apps;
  final Set<String> selected;
  final Future<bool> Function(Set<String>) onSave;

  @override
  State<_DeviceUsageAppPicker> createState() => _DeviceUsageAppPickerState();
}

class _DeviceUsageAppPickerState extends State<_DeviceUsageAppPicker> {
  late final _selected = widget.selected.toSet();
  String _query = '';
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    final saved = await widget.onSave(_selected);
    if (!mounted) return;
    if (saved && ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _saveFailed = !saved;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    const limit = OxDeviceUsagePlatform.maxSelectedApps;
    final packages = {for (final app in widget.apps) app.packageName};
    final counts = <String, int>{};
    for (final app in widget.apps) {
      counts.update(app.label, (count) => count + 1, ifAbsent: () => 1);
    }
    final options =
        [
          for (final app in widget.apps)
            (
              id: app.packageName,
              label: app.label,
              description: counts[app.label] == 1 ? null : app.packageName,
            ),
          for (final id in widget.selected)
            if (!packages.contains(id))
              (id: id, label: id, description: '当前不可用'),
        ].where((option) {
          return option.label.toLowerCase().contains(_query) ||
              option.id.toLowerCase().contains(_query);
        }).toList();

    final save = OxButton(
      label: '保存选择',
      size: OxButtonSize.compact,
      busy: _saving,
      onPressed:
          !_saving &&
              _selected.length <= limit &&
              !setEquals(_selected, widget.selected)
          ? _save
          : null,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OxTextField(
                      hint: '搜索应用',
                      semanticLabel: '搜索应用',
                      prefixIcon: Icons.search_rounded,
                      showClearButton: true,
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                    SizedBox(height: t.spacing.sm),
                    if (_saveFailed)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          '无法保存应用选择，请重试。',
                          style: t.typography.bodyMuted.copyWith(
                            color: t.colors.statusError,
                          ),
                        ),
                      ),
                    if (options.isEmpty)
                      Text('没有匹配的应用', style: t.typography.bodyMuted),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final app = options[index];
                  final selected = _selected.contains(app.id);
                  final canToggle =
                      !_saving && (selected || _selected.length < limit);
                  return OxListTile(
                    key: ValueKey(app.id),
                    title: app.label,
                    subtitle: app.description,
                    matchQuery: _query,
                    selected: selected,
                    showDivider: index < options.length - 1,
                    trailing: Icon(
                      selected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      color: selected
                          ? t.colors.brandPrimary
                          : canToggle
                          ? t.colors.contentSecondary
                          : t.colors.contentDisabled,
                      size: t.components.iconMd,
                    ),
                    onTap: canToggle
                        ? () => setState(() {
                            if (selected) {
                              _selected.remove(app.id);
                            } else {
                              _selected.add(app.id);
                            }
                          })
                        : null,
                  );
                },
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.sm),
        Row(
          children: [
            Expanded(
              child: Text(
                '已选 ${_selected.length} / $limit',
                style: t.typography.bodyMuted,
              ),
            ),
            save,
          ],
        ),
      ],
    );
  }
}

String _formatReadTime(BuildContext context, DateTime timestamp) {
  final date = MaterialLocalizations.of(context)
      .formatCompactDate(timestamp.toLocal());
  return '$date ${_formatClock(context, timestamp)}';
}

String _formatClock(BuildContext context, DateTime timestamp) {
  return MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(timestamp.toLocal()),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
}

String _formatDuration(Duration duration) {
  if (duration.inHours > 0) {
    final minutes = duration.inMinutes.remainder(Duration.minutesPerHour);
    return minutes == 0
        ? '${duration.inHours} 小时'
        : '${duration.inHours} 小时 $minutes 分钟';
  }
  if (duration.inMinutes > 0) return '${duration.inMinutes} 分钟';
  if (duration > Duration.zero && duration.inSeconds == 0) return '不足 1 秒';
  return '${duration.inSeconds} 秒';
}
