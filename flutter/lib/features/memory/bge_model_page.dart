import 'package:material_ui/material_ui.dart';

import '../../core/design_tokens/ox_theme_scope.dart';
import '../../core/services/memory/ox_bge_package.dart';
import '../../core/services/memory/ox_bge_platform.dart';
import '../../core/widgets/ox_motion.dart';
import '../../core/widgets/ox_page_scaffold.dart';
import '../../core/widgets/ox_widgets.dart';

class BgeModelPage extends StatefulWidget {
  const BgeModelPage({super.key, required this.root});
  final String root;

  @override
  State<BgeModelPage> createState() => _BgeModelPageState();
}

class _BgeModelPageState extends State<BgeModelPage> {
  late final _package = OxBgePackage(widget.root);
  OxBgeDevice? _device;
  OxBgeInstall? _operation;
  String? _message, _soc, _tier;
  int _bytes = 0, _inspection = 0;
  bool _details = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _operation?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final inspection = ++_inspection;
    final device = await _package.inspect(verifyFiles: true);
    final info = await OxBgePlatform.deviceInfo();
    if (!mounted || inspection != _inspection) return;
    setState(() {
      _device = device;
      _soc = info.soc;
      _tier = info.tier;
    });
  }

  Future<void> _install({required bool import}) async {
    if (_operation != null) return;
    final job = OxBgeInstall();
    setState(() {
      _operation = job;
      _bytes = 0;
      _message = null;
    });
    void progress(int bytes, int total) {
      if (mounted && !job.cancelled) setState(() => _bytes = bytes);
    }

    try {
      if (import) {
        if (!await OxBgePlatform.importArchive(_package, job, progress)) return;
      } else {
        await _package.installInWorker(operation: job, progress: progress);
      }
      if (mounted) setState(() => _message = '文件校验与 CPU 推理验证通过。');
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) await _refresh();
      if (mounted) setState(() => _operation = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final device = _device;
    final supported = device?.runtimeVersion != null;
    final installed = device?.installed == true;
    final job = _operation;
    final ratio = _bytes / OxBgePackage.totalBytes;
    final motion = OxMotionScope.of(context);
    String gib(int bytes) =>
        '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GiB';
    final status = job != null
        ? job.cancelled
              ? '正在取消…'
              : ratio >= 1
              ? '正在验证模型…'
              : '安装进度 ${(ratio * 100).floor()}%'
        : device == null
        ? '正在检查安装状态…'
        : installed
        ? '已安装'
        : '尚未安装';
    final String? note;
    if (device == null) {
      note = null;
    } else if (!supported) {
      note = '此设备缺少 ONNX Runtime CPU，可使用全文检索或本地 LSA。';
    } else if (!installed &&
        (device.freeBytes ?? OxBgePackage.totalBytes) <
            OxBgePackage.totalBytes) {
      note = '可用存储低于 24.4 MB，建议先释放一些空间。';
    } else if (_tier == 'LOW') {
      note = '此设备运行 BGE 可能较慢。全文检索和本地 LSA 也可使用。';
    } else {
      note = null;
    }

    return Scaffold(
      body: SafeArea(
        child: OxPageScaffold(
          title: 'BGE 中文向量模型',
          onBack: () => Navigator.of(context).maybePop(),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      OxBgePackage.model,
                      style: t.typography.resolvedPageTitle,
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      'BAAI · MIT · 512 维 · 24.4 MB',
                      style: t.typography.bodyMuted,
                    ),
                    SizedBox(height: sp.sm),
                    Text('在本机按语义查找中文记忆。', style: t.typography.body),
                    SizedBox(height: sp.lg),
                    OxCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                installed
                                    ? Icons.verified_outlined
                                    : Icons.storage_outlined,
                                color: installed
                                    ? t.colors.statusSuccess
                                    : t.colors.contentSecondary,
                              ),
                              SizedBox(width: sp.sm),
                              Expanded(
                                child: Text(
                                  status,
                                  style: t.typography.cardTitle,
                                ),
                              ),
                            ],
                          ),
                          if (job != null) ...[
                            SizedBox(height: sp.md),
                            LinearProgressIndicator(
                              value: ratio,
                              color: t.colors.brandPrimary,
                              backgroundColor: t.colors.surfaceMuted,
                              semanticsLabel: '模型安装进度',
                            ),
                          ],
                          for (final text in [
                            device?.problem,
                            _message,
                            note,
                          ].nonNulls) ...[
                            SizedBox(height: sp.sm),
                            Semantics(
                              liveRegion: text == _message,
                              child: Text(text, style: t.typography.body),
                            ),
                          ],
                          SizedBox(height: sp.md),
                          if (job != null)
                            OxButton(
                              label: '取消安装',
                              expanded: true,
                              tone: OxButtonTone.secondary,
                              onPressed: job.cancelled
                                  ? null
                                  : () => setState(job.cancel),
                            )
                          else ...[
                            OxButton(
                              label: installed ? '使用此模型' : '下载模型',
                              expanded: true,
                              onPressed: !supported
                                  ? null
                                  : installed
                                  ? () => Navigator.pop(context, true)
                                  : () => _install(import: false),
                            ),
                            SizedBox(height: sp.xs),
                            Wrap(
                              spacing: sp.md,
                              runSpacing: sp.xs,
                              children: [
                                OxButton(
                                  label: '导入模型 ZIP',
                                  tone: OxButtonTone.ghost,
                                  onPressed: supported
                                      ? () => _install(import: true)
                                      : null,
                                ),
                                if (installed)
                                  OxButton(
                                    label: '校验并修复',
                                    tone: OxButtonTone.ghost,
                                    onPressed: supported
                                        ? () => _install(import: false)
                                        : null,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: sp.sm),
                    OxListTile(
                      title: '设备与模型详情',
                      trailing: Icon(
                        _details ? Icons.expand_less : Icons.expand_more,
                        color: t.colors.contentSecondary,
                      ),
                      showDivider: false,
                      onTap: () => setState(() => _details = !_details),
                    ),
                    AnimatedSize(
                      alignment: Alignment.topCenter,
                      duration: motion.isReduced
                          ? Duration.zero
                          : motion.expandDuration,
                      curve: OxMotionSpec.standardCurve,
                      child: !_details
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: EdgeInsets.fromLTRB(
                                sp.md,
                                sp.xs,
                                sp.md,
                                sp.md,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (device != null) ...[
                                    if (supported)
                                      Text(
                                        'ONNX Runtime ${device.runtimeVersion} · CPU',
                                        style: t.typography.body,
                                      ),
                                    SizedBox(height: sp.xs),
                                    Text(
                                      [
                                        device.abi,
                                        ?(_soc ?? device.hardware),
                                        if (device.ram != null)
                                          '内存 ${gib(device.ram!)}',
                                        if (device.freeBytes != null)
                                          '可用存储 ${gib(device.freeBytes!)}',
                                      ].join(' · '),
                                      style: t.typography.bodyMuted,
                                    ),
                                    SizedBox(height: sp.sm),
                                  ],
                                  Text(
                                    'ONNX ${OxBgePackage.graphRevision.substring(0, 12)} · 分词器 ${OxBgePackage.tokenizerRevision.substring(0, 12)}',
                                    style: t.typography.bodyMuted,
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
