import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

String? oxHarnessBackendLoginCommand(String backend, {bool ubuntu = false}) {
  if (backend == oxKiroHarnessBackend) return 'kiro-cli login';
  final arguments = backend == 'codex' && !ubuntu
      ? 'login'
      : oxHarnessLoginArguments[backend];
  return arguments == null ? null : '$backend $arguments';
}

String? oxHarnessBackendIssueStatus(OxHarnessBackendIssue issue) =>
    switch (issue.state) {
      'login_required' => '待登录',
      'unsupported_version' => issue.version.isEmpty ? '版本未确认' : '版本过旧',
      'startup_failed' => switch (issue.reason) {
        'not_executable' => '缺少执行权限',
        'shell_launcher' => '缺少启动入口',
        'timeout' => '版本检查超时',
        _ => '启动失败',
      },
      _ => null,
    };

Map<String, String> oxHarnessBackendOptionStatus(
  OxHarnessBackendDiscovery discovery, {
  bool includeMissing = false,
}) => {
  if (includeMissing)
    for (final backend in oxHarnessBridgeBackends)
      if (!discovery.backends.contains(backend)) backend: '未发现',
  for (final issue in discovery.diagnostics)
    issue.backend: ?oxHarnessBackendIssueStatus(issue),
};

String? oxHarnessBackendIssueDescription(
  OxHarnessBackendIssue issue, {
  bool ubuntu = false,
}) {
  final name = oxHarnessLabel(issue.backend);
  final detected = issue.version.isEmpty ? name : '$name ${issue.version}';
  switch (issue.state) {
    case 'unsupported_version':
      final state = issue.version.isEmpty
          ? '未能确认 $name 的版本。'
          : '$detected 版本不受支持。';
      final action = issue.minimumVersion.isEmpty
          ? '请在主机检查 CLI 版本。'
          : '请在主机更新至 ${issue.minimumVersion} 或更高版本。';
      return '$state$action';
    case 'startup_failed':
      if (issue.reason == 'not_executable') {
        return '$name 缺少执行权限。请在主机检查安装与文件权限。';
      }
      if (issue.reason.isNotEmpty) {
        final detail = oxHarnessStartupFailureDetail(
          issue.reason,
          exitCode: issue.exitCode,
          signal: issue.signal,
        );
        return '$detected $detail';
      }
      return '$detected 启动失败。请在主机终端检查启动输出。';
    case 'login_required':
      final command = oxHarnessBackendLoginCommand(
        issue.backend,
        ubuntu: ubuntu,
      );
      final terminal = ubuntu ? 'Ubuntu 终端' : '主机终端';
      return command == null
          ? '$detected 待登录。请在 CLI 中完成登录。'
          : '$detected 待登录。请在$terminal运行 $command。';
    default:
      return null;
  }
}

class OxHarnessBackendDiscoveryNotice extends StatelessWidget {
  const OxHarnessBackendDiscoveryNotice({
    super.key,
    required this.diagnostics,
    this.ubuntu = false,
  });

  final List<OxHarnessBackendIssue> diagnostics;
  final bool ubuntu;

  @override
  Widget build(BuildContext context) {
    final message = diagnostics
        .map((issue) => oxHarnessBackendIssueDescription(issue, ubuntu: ubuntu))
        .nonNulls
        .join('\n');
    if (message.isEmpty) return const SizedBox.shrink();
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.only(top: t.spacing.sm),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: SelectionArea(
          child: Text(message, style: t.typography.bodyMuted),
        ),
      ),
    );
  }
}
