import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/design_tokens/ox_theme_scope.dart';
import '../../core/services/memory/ox_bge_package.dart';
import '../../core/services/memory/ox_bge_platform.dart';
import '../../core/widgets/ox_motion.dart';
import '../../core/widgets/ox_page_scaffold.dart';
import '../../core/widgets/ox_widgets.dart';

class BgeModelPage extends StatefulWidget {
  const BgeModelPage({
    super.key,
    required this.root,
    this.modelId = OxBgePackage.model,
    this.selectedModel = OxBgePackage.model,
  });
  final String root, modelId, selectedModel;

  @override
  State<BgeModelPage> createState() => _BgeModelPageState();
}

class _BgeModelPageState extends State<BgeModelPage> {
  late final _package = OxBgePackage(widget.root, modelId: widget.modelId);
  bool get _granite => widget.modelId == OxBgePackage.graniteModel;
  OxBgeDevice? _device;
  List<OxBgeCustomModel> _customModels = const [];
  OxBgeInstall? _operation;
  String? _message, _soc, _tier, _checkingModel, _selectedProblem;
  int _bytes = 0, _totalBytes = 0, _inspection = 0;
  bool _customAction = false;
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
    try {
      final device = await _package.inspect(verifyFiles: true);
      final models = _granite
          ? const <OxBgeCustomModel>[]
          : await _package.listCustomModels();
      final info = await OxBgePlatform.deviceInfo();
      String? problem;
      if (!_granite && OxBgePackage.isCustomModel(widget.selectedModel)) {
        final selected = OxBgePackage(
          widget.root,
          modelId: widget.selectedModel,
        );
        try {
          await selected.verifyForUse();
        } on FormatException catch (error) {
          problem = error.message;
        } on FileSystemException {
          problem = '无法读取所选自定义模型，请重新导入 ZIP。';
        }
      }
      if (!mounted || inspection != _inspection) return;
      setState(() {
        _device = device;
        _customModels = models;
        _soc = info.soc;
        _tier = info.tier;
        _selectedProblem = problem;
      });
    } on FileSystemException {
      if (mounted && inspection == _inspection) {
        setState(() => _message = '无法读取模型目录，请检查存储空间。');
      }
    }
  }

  Future<void> _install({
    required bool fromArchive,
    bool custom = false,
  }) async {
    if (_operation != null || _checkingModel != null) return;
    final job = OxBgeInstall();
    setState(() {
      _operation = job;
      _bytes = 0;
      _totalBytes = 0;
      _message = null;
      _customAction = custom;
    });
    void progress(int bytes, int total) {
      if (mounted && !job.cancelled) {
        setState(() {
          _bytes = bytes;
          _totalBytes = total;
        });
      }
    }

    try {
      if (fromArchive) {
        final id = await OxBgePlatform.importArchive(
          _package,
          job,
          progress,
          custom: custom,
        );
        if (id == null) return;
      } else {
        await _package.installInWorker(operation: job, progress: progress);
      }
      if (mounted) {
        setState(
          () =>
              _message = custom ? '自定义模型已通过验证。点按模型名称启用。' : '文件校验与 CPU 推理验证通过。',
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) await _refresh();
      if (mounted) setState(() => _operation = null);
    }
  }

  Future<void> _select(String id) async {
    if (_operation != null || _checkingModel != null) return;
    setState(() {
      _checkingModel = id;
      _customAction = OxBgePackage.isCustomModel(id);
      _message = null;
    });
    try {
      await OxBgePackage(widget.root, modelId: id).verifyForUse();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, id);
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on FileSystemException {
      if (mounted) setState(() => _message = '无法读取模型文件，请重新导入 ZIP。');
    } finally {
      if (mounted) setState(() => _checkingModel = null);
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
    final ratio = _totalBytes > 0 ? _bytes / _totalBytes : null;
    final motion = OxMotionScope.of(context);
    final modelBytes = _package.downloadBytes;
    final size = (modelBytes / 1000000).toStringAsFixed(1);
    String gib(int bytes) =>
        '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GiB';
    final installStatus = job == null
        ? null
        : job.cancelled
        ? '正在取消…'
        : ratio == null
        ? '正在准备安装…'
        : ratio >= 1
        ? '正在验证模型…'
        : '安装进度 ${(ratio * 100).floor()}%';
    final status = job != null && !_customAction
        ? installStatus!
        : _checkingModel == widget.modelId
        ? '正在验证模型…'
        : device == null
        ? '正在检查安装状态…'
        : installed
        ? '已安装'
        : '尚未安装';
    final canChoose = supported && job == null && _checkingModel == null;
    Widget installProgress() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxLoadingTrack(progress: ratio, label: '模型安装进度'),
        SizedBox(height: sp.md),
        OxButton(
          label: '取消安装',
          expanded: true,
          tone: OxButtonTone.secondary,
          onPressed: job!.cancelled ? null : () => setState(job.cancel),
        ),
      ],
    );
    Widget message(String text) => Semantics(
      liveRegion: text == _message,
      child: Text(text, style: t.typography.body),
    );
    final String? note;
    if (device == null) {
      note = null;
    } else if (!supported) {
      note = '此设备缺少 ONNX Runtime CPU，可使用全文检索或本地 LSA。';
    } else if (!installed && (device.freeBytes ?? modelBytes) < modelBytes) {
      note = '可用存储低于 $size MB。';
    } else if (_tier == 'LOW') {
      note = '此设备生成本地向量可能较慢。';
    } else {
      note = null;
    }

    return Scaffold(
      body: SafeArea(
        child: OxPageScaffold(
          title: _granite ? 'Granite 向量模型' : 'BGE 中文向量模型',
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
                      _package.displayName,
                      style: t.typography.resolvedPageTitle,
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      '${_granite ? 'IBM · Apache 2.0' : 'BAAI · MIT'} · '
                      '${_package.embeddingDimension} 维 · $size MB',
                      style: t.typography.bodyMuted,
                    ),
                    SizedBox(height: sp.sm),
                    Text(
                      _granite ? '手动查找多语言记忆。聊天自动召回使用全文检索。' : '在本机按语义查找中文记忆。',
                      style: t.typography.body,
                    ),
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
                          for (final text in [
                            device?.problem,
                            if (!_customAction) _message,
                            note,
                          ].nonNulls) ...[
                            SizedBox(height: sp.sm),
                            message(text),
                          ],
                          SizedBox(height: sp.md),
                          if (job != null && !_customAction)
                            installProgress()
                          else ...[
                            OxButton(
                              label: installed ? '使用此模型' : '下载模型',
                              expanded: true,
                              onPressed: !canChoose
                                  ? null
                                  : installed
                                  ? () => _select(widget.modelId)
                                  : () => _install(fromArchive: false),
                            ),
                            SizedBox(height: sp.xs),
                            Wrap(
                              spacing: sp.md,
                              runSpacing: sp.xs,
                              children: [
                                OxButton(
                                  label: '导入模型 ZIP',
                                  tone: OxButtonTone.ghost,
                                  onPressed: canChoose
                                      ? () => _install(fromArchive: true)
                                      : null,
                                ),
                                if (installed)
                                  OxButton(
                                    label: '校验并修复',
                                    tone: OxButtonTone.ghost,
                                    onPressed: canChoose
                                        ? () => _install(fromArchive: false)
                                        : null,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!_granite) ...[
                      SizedBox(height: sp.sm),
                      OxCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('自定义模型', style: t.typography.cardTitle),
                            SizedBox(height: sp.sm),
                            for (final model in _customModels)
                              OxListTile(
                                title: model.name,
                                subtitle: _checkingModel == model.id
                                    ? '正在验证模型…'
                                    : 'SHA-256 ${model.sha256.substring(0, 12)}',
                                selected: model.id == widget.selectedModel,
                                trailing:
                                    model.id == widget.selectedModel &&
                                        _selectedProblem == null
                                    ? const OxBadge(
                                        label: '当前',
                                        tone: OxBadgeTone.accent,
                                      )
                                    : null,
                                onTap: canChoose
                                    ? () => _select(model.id)
                                    : null,
                              ),
                            for (final text in [
                              _selectedProblem,
                              if (_customAction) _message,
                            ].nonNulls) ...[
                              message(text),
                              SizedBox(height: sp.sm),
                            ],
                            if (job != null && _customAction) ...[
                              message(installStatus!),
                              SizedBox(height: sp.sm),
                              installProgress(),
                            ] else
                              OxButton(
                                label: '导入自定义模型 ZIP',
                                expanded: true,
                                tone: OxButtonTone.secondary,
                                onPressed: canChoose
                                    ? () => _install(
                                        fromArchive: true,
                                        custom: true,
                                      )
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    ],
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
                                    _granite
                                        ? 'ONNX 和分词器 ${OxBgePackage.graniteRevision.substring(0, 12)}'
                                        : 'ONNX ${OxBgePackage.graphRevision.substring(0, 12)} · 分词器 ${OxBgePackage.tokenizerRevision.substring(0, 12)}',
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
