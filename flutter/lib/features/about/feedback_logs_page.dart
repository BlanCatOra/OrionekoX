import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 反馈与日志。
///
/// 「打包脱敏日志」会真实执行诊断并把结果整理成文本，密钥一律脱敏。
/// 当前没有远端反馈通道，因此不假装已发送：生成的报告在页面内展示，
/// 由用户自行复制。
class FeedbackLogsPage extends StatefulWidget {
  const FeedbackLogsPage({super.key, this.providers, this.runDiagnostics});

  /// 共享状态；传入后执行真实诊断。
  final OxAppProviders? providers;

  /// 诊断执行函数；测试可注入，默认走真实诊断服务。
  final Future<List<OxDiagnosticItem>> Function()? runDiagnostics;

  @override
  State<FeedbackLogsPage> createState() => _FeedbackLogsPageState();
}

class _FeedbackLogsPageState extends State<FeedbackLogsPage> {
  final TextEditingController _description = TextEditingController();

  /// 已生成的报告；null 表示还没生成。
  String? _report;
  bool _running = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  /// 把诊断结果整理成脱敏文本。
  String _buildReport(List<OxDiagnosticItem> items) {
    final buffer = StringBuffer();
    final desc = _description.text.trim();
    if (desc.isNotEmpty) {
      buffer.writeln('问题描述：$desc');
      buffer.writeln();
    }
    buffer.writeln('诊断结果：');
    if (items.isEmpty) {
      buffer.writeln('（没有可用的诊断项）');
    } else {
      for (final item in items) {
        // 诊断项本身不含密钥，但 detail 可能来自用户配置；
        // 统一过一遍脱敏，避免未来新增字段时泄漏。
        final detail = _scrub(item.detail);
        buffer.writeln('- [${item.status.label}] ${item.title}：$detail');
      }
    }
    buffer.writeln();
    buffer.writeln('说明：报告只包含上述诊断项，不含对话内容与密钥。');
    return buffer.toString();
  }

  /// 把疑似密钥片段替换成脱敏形式。
  ///
  /// 只处理形如 `key=xxx` / `token: xxx` 的长串，普通文本原样保留。
  String _scrub(String text) {
    final pattern = RegExp(
      r'(key|token|secret|password)\s*[=:]\s*([A-Za-z0-9_\-]{9,})',
      caseSensitive: false,
    );
    return text.replaceAllMapped(pattern, (m) {
      final label = m.group(1) ?? '';
      final value = m.group(2) ?? '';
      return '$label=${maskSecret(value)}';
    });
  }

  /// 执行诊断并生成报告。
  Future<void> _collect() async {
    final providers = widget.providers;
    if (providers == null) return;
    setState(() => _running = true);
    try {
      final runner = widget.runDiagnostics ?? providers.diagnosticsService.runAll;
      final items = await runner();
      final report = _buildReport(items);
      if (mounted) setState(() => _report = report);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final hasLive = widget.providers != null;
    final report = _report;

    return OxPageScaffold(
      title: '反馈与日志',
      subtitle: '导出前自动脱敏',
      children: [
        OxCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.shield_outlined,
                  size: 19,
                  color: c.statusSuccess,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('自动脱敏保障', style: t.typography.cardTitle),
                    SizedBox(height: sp.xxs),
                    Text(
                      '报告仅收集本机诊断摘要，所有密钥与令牌字段均自动打码，不会附带对话正文。',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxTextField(
                label: '问题描述',
                hint: '描述复现步骤与页面名称…',
                maxLines: 4,
                controller: _description,
              ),
              SizedBox(height: sp.sm),
              OxButton(
                label: _running ? '正在收集…' : '打包脱敏日志并反馈',
                icon: Icons.summarize_outlined,
                busy: _running,
                expanded: true,
                onPressed: hasLive && !_running ? _collect : null,
              ),
              if (!hasLive) ...[
                SizedBox(height: sp.xs),
                Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: c.contentSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '未接入诊断服务，无法生成报告。',
                        style: t.typography.bodyMuted.copyWith(fontSize: t.typography.sp(12.5, max: 17.2)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (report != null) ...[
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('脱敏报告', style: t.typography.cardTitle),
                    ),
                    OxButton(
                      label: '复制全文',
                      icon: Icons.copy_rounded,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: report));
                        if (!context.mounted) return;
                        OxToast.show(context, '已复制脱敏报告');
                      },
                    ),
                  ],
                ),
                SizedBox(height: sp.xxs),
                Text(
                  '没有远端反馈通道，报告在此展示，请自行复制。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                OxMaterialBevelFrame(
                  backgroundColor: c.surfaceSubtle,
                  borderRadius: 10,
                  isDark: t.brightness == Brightness.dark,
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: SelectableText(
                      report,
                      style: t.typography.mono.copyWith(
                        fontSize: t.typography.sp(12.0, max: 16.6),
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
