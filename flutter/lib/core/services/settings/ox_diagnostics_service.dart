import 'dart:io';

import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

/// 一项诊断结果的状态。
enum OxDiagnosticStatus {
  ok('正常'),
  warn('注意'),
  fail('异常'),
  unknown('未知');

  const OxDiagnosticStatus(this.label);

  final String label;
}

/// 一项诊断结果。
class OxDiagnosticItem {
  const OxDiagnosticItem({
    required this.id,
    required this.title,
    required this.detail,
    required this.status,
  });

  final String id;
  final String title;
  final String detail;
  final OxDiagnosticStatus status;
}

/// 诊断服务：收集真实运行状态，不猜测。
///
/// 每项检查都读实际来源：容器通道、Harness 能力、记忆与工具条目数、
/// 持久化文件大小。读不到的项标为未知，不填演示值。
class OxDiagnosticsService {
  OxDiagnosticsService({
    required this.containerService,
    required this.harnessService,
    required this.harnessConfig,
    required this.memoryStore,
    required this.toolRegistry,
    required this.agentId,
    required this.persistencePath,
    this.appVersion = '',
  });

  final OxContainerService containerService;
  final OxHarnessService harnessService;

  /// 当前 Agent 的 Harness 配置；未配置时返回 null。
  final OxHarnessConnectionConfig? Function() harnessConfig;

  final OxMemoryStore memoryStore;
  final OxToolRegistry toolRegistry;
  final String Function() agentId;

  /// 持久化文件路径；为空表示没有本地存储。
  final String? persistencePath;

  /// 应用版本；空表示未注入。
  final String appVersion;

  /// 执行全部检查。
  Future<List<OxDiagnosticItem>> runAll() async {
    final items = <OxDiagnosticItem>[];

    // 1) 容器状态。
    await containerService.refresh();
    final containerState = containerService.state;
    items.add(
      OxDiagnosticItem(
        id: 'container',
        title: '沙箱容器',
        detail: containerState == OxContainerState.error
            ? containerService.error
            : '${containerState.label} · ${containerService.diagnostics}',
        status: switch (containerState) {
          OxContainerState.ready => OxDiagnosticStatus.ok,
          OxContainerState.installing => OxDiagnosticStatus.warn,
          OxContainerState.error => OxDiagnosticStatus.fail,
          OxContainerState.none => OxDiagnosticStatus.warn,
        },
      ),
    );

    // 2) Harness 桥接能力。
    final config = harnessConfig();
    if (config == null || !config.isConfigured) {
      items.add(
        const OxDiagnosticItem(
          id: 'harness',
          title: 'Harness 桥接',
          detail: '当前 Agent 未配置桥接地址',
          status: OxDiagnosticStatus.unknown,
        ),
      );
    } else {
      final capability = harnessService.capabilityOf(config);
      items.add(
        OxDiagnosticItem(
          id: 'harness',
          title: 'Harness 桥接',
          detail: switch (capability.state) {
            OxHarnessCapabilityState.ready =>
              '就绪 · 协议 ${capability.protocolVersion}',
            OxHarnessCapabilityState.failed =>
              capability.error.isEmpty ? '探测失败' : capability.error,
            OxHarnessCapabilityState.discovered => capability.discoveryNote,
            OxHarnessCapabilityState.unprobed => '尚未探测',
            OxHarnessCapabilityState.unconfigured => '未配置',
          },
          status: switch (capability.state) {
            OxHarnessCapabilityState.ready => OxDiagnosticStatus.ok,
            OxHarnessCapabilityState.failed => OxDiagnosticStatus.fail,
            OxHarnessCapabilityState.discovered ||
            OxHarnessCapabilityState.unprobed => OxDiagnosticStatus.warn,
            OxHarnessCapabilityState.unconfigured => OxDiagnosticStatus.unknown,
          },
        ),
      );
    }

    // 3) 记忆条目。
    final memoryCount = memoryStore.recordsOf(agentId()).length;
    items.add(
      OxDiagnosticItem(
        id: 'memory',
        title: '记忆条目',
        detail: memoryCount == 0 ? '当前 Agent 暂无记忆' : '$memoryCount 条',
        status: memoryCount == 0
            ? OxDiagnosticStatus.warn
            : OxDiagnosticStatus.ok,
      ),
    );

    // 4) 工具登记。
    final toolCount = toolRegistry.tools.length;
    final enabledCount = toolRegistry.enabledTools.length;
    items.add(
      OxDiagnosticItem(
        id: 'tools',
        title: '工具登记',
        detail: toolCount == 0
            ? '尚无已登记工具'
            : '$toolCount 项，其中 $enabledCount 项启用',
        status: toolCount == 0
            ? OxDiagnosticStatus.warn
            : OxDiagnosticStatus.ok,
      ),
    );

    // 5) 本地存储。
    final path = persistencePath;
    if (path == null || path.isEmpty) {
      items.add(
        const OxDiagnosticItem(
          id: 'storage',
          title: '本地存储',
          detail: '未配置持久化路径',
          status: OxDiagnosticStatus.unknown,
        ),
      );
    } else {
      try {
        final file = File(path);
        if (await file.exists()) {
          final bytes = await file.length();
          items.add(
            OxDiagnosticItem(
              id: 'storage',
              title: '本地存储',
              detail: '${_formatBytes(bytes)} · 可读',
              status: OxDiagnosticStatus.ok,
            ),
          );
        } else {
          items.add(
            const OxDiagnosticItem(
              id: 'storage',
              title: '本地存储',
              detail: '文件尚未创建（首次写入后生成）',
              status: OxDiagnosticStatus.warn,
            ),
          );
        }
      } catch (error) {
        items.add(
          OxDiagnosticItem(
            id: 'storage',
            title: '本地存储',
            detail: '读取失败：$error',
            status: OxDiagnosticStatus.fail,
          ),
        );
      }
    }

    // 6) 版本。
    items.add(
      OxDiagnosticItem(
        id: 'version',
        title: '版本',
        detail: appVersion.isEmpty ? '未注入版本信息' : appVersion,
        status: appVersion.isEmpty
            ? OxDiagnosticStatus.unknown
            : OxDiagnosticStatus.ok,
      ),
    );

    return items;
  }

  /// 汇总：有任何 fail 即 fail，有 warn 即 warn，否则 ok。
  OxDiagnosticStatus summarize(List<OxDiagnosticItem> items) {
    if (items.any((i) => i.status == OxDiagnosticStatus.fail)) {
      return OxDiagnosticStatus.fail;
    }
    if (items.any((i) => i.status == OxDiagnosticStatus.warn)) {
      return OxDiagnosticStatus.warn;
    }
    if (items.every((i) => i.status == OxDiagnosticStatus.unknown)) {
      return OxDiagnosticStatus.unknown;
    }
    return OxDiagnosticStatus.ok;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
