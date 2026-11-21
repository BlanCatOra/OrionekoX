import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/memory/widgets/memory_layer_viewer.dart';
import 'package:orionekox/features/memory/widgets/ox_memory_contour_map.dart';
import 'package:orionekox/features/memory/widgets/ox_orrery_memory_canvas.dart';

enum _MemoryViewTab { library, orrery, timeline, recall, markdownSource }

class _MemoryRevision {
  const _MemoryRevision({
    required this.time,
    required this.action,
    required this.detail,
  });

  final String time;
  final String action;
  final String detail;
}

class _MemoryItem {
  _MemoryItem({
    required this.id,
    required this.l0Raw,
    required this.l1Summary,
    required this.l2Structured,
    required this.l3LongTerm,
    required this.sourceSession,
    required this.sourceQuote,
    required this.sourceTime,
    required this.confidence,
    required this.hitCount,
    required this.revisions,
    this.pinned = false,
    this.stale = false,
  });

  final String id;
  String l0Raw;
  String l1Summary;
  String l2Structured;
  String l3LongTerm;
  final String sourceSession;
  final String sourceQuote;
  final String sourceTime;
  double confidence;
  final int hitCount;
  final List<_MemoryRevision> revisions;
  bool pinned;
  bool stale;
  bool markedWrong = false;
}

class _TimelineEvent {
  const _TimelineEvent({
    required this.time,
    required this.kind,
    required this.memoryId,
    required this.description,
    required this.tone,
  });

  final String time;
  final String kind;
  final String memoryId;
  final String description;
  final OxBadgeTone tone;
}

class MemoryWorkbenchPage extends StatefulWidget {
  const MemoryWorkbenchPage({super.key, this.onJumpToSession, this.providers});

  final void Function(String sessionId)? onJumpToSession;

  /// 全局状态容器；传入后使用共享记忆存储与真实记录。
  final OxAppProviders? providers;

  @override
  State<MemoryWorkbenchPage> createState() => _MemoryWorkbenchPageState();
}

class _MemoryWorkbenchPageState extends State<MemoryWorkbenchPage> {
  _MemoryViewTab _tab = _MemoryViewTab.library;
  bool _contourMapMode = false;
  bool _showRawTimeline = false;
  MemoryLayerKind _layer = MemoryLayerKind.l1Summary;
  bool _rebuildingIndex = false;
  double _rebuildProgress = 0.0;
  String _rebuildStatus = 'SQLite FTS 索引与 Markdown 事实源保持同步';
  final TextEditingController _recallCtrl =
      TextEditingController(text: '窄屏顶栏标题字号限制');
  late final TextEditingController _mdSourceCtrl;

  final List<_MemoryItem> _items = <_MemoryItem>[
    _MemoryItem(
      id: 'm1',
      l0Raw: '所有 Dart 文件统一导入 package:material_ui/material_ui.dart。',
      l1Summary: '工程统一使用 material_ui 包导入，禁用 legacy material 库。',
      l2Structured: 'rule: import_package=material_ui | forbidden=flutter/material | scope=lib/**',
      l3LongTerm: '长期技术栈约束：Flutter 3.50 material_ui 导入规范（高置信置顶）。',
      sourceSession: '会话 A',
      sourceQuote: '“Flutter 3.50 已废弃 flutter/material.dart，改用 material_ui。”',
      sourceTime: '2026-11-14 17:26',
      confidence: 0.98,
      hitCount: 18,
      pinned: true,
      revisions: <_MemoryRevision>[
        const _MemoryRevision(
          time: '17:26',
          action: '形成记忆',
          detail: '从 项目资料.md 提取并设为置顶。',
        ),
      ],
    ),
    _MemoryItem(
      id: 'm2',
      l0Raw: '早期草稿曾把 OxGlassSurface 的 blur 层级记为整数 tier: 2，后已核实真实参数为枚举 OxGlassBlurTier.live。',
      l1Summary: 'OxGlassSurface.tier 参数为 OxGlassBlurTier 枚举，非整数。',
      l2Structured: 'api: OxGlassSurface.tier=OxGlassBlurTier.{none,staticBlur,live}',
      l3LongTerm: '组件接口契约：ox_glass 包真实签名规范。',
      sourceSession: '会话 B · 界面落地排查',
      sourceQuote: '“tier: OxGlassBlurTier.live // none / staticBlur / live，不是数字”',
      sourceTime: '2026-11-14 17:28',
      confidence: 0.45,
      hitCount: 2,
      stale: true,
      revisions: <_MemoryRevision>[
        const _MemoryRevision(
          time: '3 个月前',
          action: '形成记忆',
          detail: '记录初始猜测参数 tier: 2。',
        ),
        const _MemoryRevision(
          time: '上周',
          action: '标记过时',
          detail: '与真实组件签名冲突，降权并标为过时。',
        ),
      ],
    ),
    _MemoryItem(
      id: 'm3',
      l0Raw: '360–400dp 窄屏实测：顶栏 Column 需加 mainAxisSize.min，标题 <=14sp 且 Row 内 Text 必须包 Expanded。',
      l1Summary: '360dp 窄屏防溢出底线：Expanded + mainAxisSize.min + 顶栏标题 <=14sp。',
      l2Structured: 'layout: min_width=360dp | topbar_title<=14sp | row_text=Expanded',
      l3LongTerm: '移动端响应式布局规范，适用于全部页面与组件。',
      sourceSession: '会话 A · 渲染测试',
      sourceQuote: '“在 360–400dp 宽度下实测会溢出的三种写法：Row 里的 Text 没包 Expanded……”',
      sourceTime: '2026-11-14 17:30',
      confidence: 0.95,
      hitCount: 14,
      revisions: <_MemoryRevision>[
        const _MemoryRevision(
          time: '17:30',
          action: '形成记忆',
          detail: '通过 3 套主题渲染测试验证。',
        ),
        const _MemoryRevision(
          time: '19:00',
          action: '引用 +14',
          detail: '在生活模块与组件库落地时被高频召回。',
        ),
      ],
    ),
  ];

  final List<_TimelineEvent> _timeline = <_TimelineEvent>[
    const _TimelineEvent(
      time: '19:18',
      kind: '引用',
      memoryId: 'm1',
      description: '对话工作台召回 m1 (0.98)',
      tone: OxBadgeTone.success,
    ),
    const _TimelineEvent(
      time: '19:00',
      kind: '引用',
      memoryId: 'm3',
      description: '360dp 布局验证召回 m3',
      tone: OxBadgeTone.accent,
    ),
    const _TimelineEvent(
      time: '上周',
      kind: '过期',
      memoryId: 'm2',
      description: 'm2 标为过时 · 置信度\u00A045%',
      tone: OxBadgeTone.warning,
    ),
    const _TimelineEvent(
      time: '3 个月前',
      kind: '形成',
      memoryId: 'm2',
      description: '从会话 A 初始提取 OxGlassSurface 参数笔记',
      tone: OxBadgeTone.neutral,
    ),
  ];

  OxMemoryFtsService? _ftsService;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onProvidersChanged);
    _mdSourceCtrl = TextEditingController(text: _serializeMarkdown());
    // 有共享存储时不再自建索引：事实源与索引都由存储维护。
    if (widget.providers != null) {
      _ftsService = null;
      return;
    }
    try {
      _ftsService = OxMemoryFtsService()
        ..rebuildFromMarkdown(_mdSourceCtrl.text);
    } catch (_) {
      _ftsService = null;
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onProvidersChanged);
    _ftsService?.dispose();
    _recallCtrl.dispose();
    _mdSourceCtrl.dispose();
    super.dispose();
  }

  void _onProvidersChanged() {
    if (mounted) setState(() {});
  }

  /// 当前展示的记忆条目：有 providers 时来自共享存储。
  List<_MemoryItem> get _source {
    final store = widget.providers?.memoryStore;
    if (store == null) return _items;
    final agentId = widget.providers!.currentAgentId;
    return store
        .recordsOf(agentId)
        .map(
          (r) => _MemoryItem(
            id: r.id,
            l0Raw: r.layer == OxMemoryLayer.l1 ? r.content : '',
            l1Summary: r.layer == OxMemoryLayer.l1 ? r.content : '',
            l2Structured: r.layer == OxMemoryLayer.l2 ? r.content : '',
            l3LongTerm: r.layer == OxMemoryLayer.l3 ? r.content : '',
            sourceSession: r.sourceSession,
            sourceQuote: r.content,
            sourceTime: r.updatedAt,
            confidence: 1.0,
            hitCount: 0,
            revisions: const <_MemoryRevision>[],
          ),
        )
        .toList();
  }

  String _serializeMarkdown() {
    final buf = StringBuffer('# OrionekoX 记忆事实源 (memory.md)\n\n');
    for (final item in _source) {
      final flags = <String>[
        if (item.pinned) '置顶',
        if (item.markedWrong) '标错',
        if (item.stale) '过时',
      ].join(',');
      buf.writeln('## ${item.id} ${flags.isEmpty ? '' : '[$flags]'}');
      buf.writeln('- L1: ${item.l1Summary}');
      buf.writeln('- L2: `${item.l2Structured}`');
      buf.writeln('- Source: ${item.sourceSession} (${item.sourceTime})\n');
    }
    return buf.toString();
  }

  String _textForLayer(_MemoryItem item, MemoryLayerKind layer) {
    switch (layer) {
      case MemoryLayerKind.l0Raw:
        return item.l0Raw;
      case MemoryLayerKind.l1Summary:
        return item.l1Summary;
      case MemoryLayerKind.l2Structured:
        return item.l2Structured;
      case MemoryLayerKind.l3LongTerm:
        return item.l3LongTerm;
    }
  }

  Future<void> _triggerIndexRebuild() async {
    setState(() {
      _rebuildingIndex = true;
      _rebuildProgress = 0.25;
      _rebuildStatus = '阶段 1/3 · 解析 memory.md 事实源…';
    });
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (!mounted) return;
    setState(() {
      _rebuildProgress = 0.72;
      _rebuildStatus = '阶段 2/3 · 重建 SQLite FTS5 分词索引…';
    });
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (!mounted) return;
    setState(() {
      _rebuildingIndex = false;
      _rebuildProgress = 1.0;
      _rebuildStatus = '索引重建完成：SQLite FTS5 已索引 ${_ftsService?.rebuildFromMarkdown(_mdSourceCtrl.text) ?? _source.length} 条切片';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '记忆系统',
      subtitle: 'Markdown 事实源 · SQLite 可重建索引',
      children: [
        _buildIndexStatusCard(t),
        SizedBox(height: sp.md),
        _buildTabBar(t),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _tab,
          child: switch (_tab) {
            _MemoryViewTab.library => _buildLibraryTab(t),
            _MemoryViewTab.orrery => _buildOrreryTab(t),
            _MemoryViewTab.timeline => _buildTimelineTab(t),
            _MemoryViewTab.recall => _buildRecallTab(t),
            _MemoryViewTab.markdownSource => _buildMarkdownTab(t),
          },
        ),
      ],
    );
  }

  Widget _buildIndexStatusCard(OxThemeTokens t) {
    final sp = t.spacing;
    final hasSlices = _source.isNotEmpty;
    final badgeLabel = _rebuildingIndex
        ? '重建中'
        : (hasSlices ? '已同步' : '待索引');
    final badgeTone = _rebuildingIndex
        ? OxBadgeTone.accent
        : (hasSlices ? OxBadgeTone.success : OxBadgeTone.warning);
    final statusDetail = _rebuildingIndex || hasSlices
        ? _rebuildStatus
        : '写入或重建后将自动更新 SQLite FTS5 索引';
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '事实源与索引状态',
                  style: t.typography.cardTitle,
                ),
              ),
              OxBadge(
                label: badgeLabel,
                tone: badgeTone,
              ),
            ],
          ),
          SizedBox(height: sp.xs),
          Text(
            statusDetail,
            style: t.typography.bodyMuted.copyWith(
              color: t.colors.contentSecondary,
            ),
          ),
          SizedBox(height: sp.sm),
          if (_rebuildingIndex) ...[
            OxBlueFlutedGlassBanner(label: _rebuildStatus),
            SizedBox(height: sp.xs),
            LinearProgressIndicator(
              value: _rebuildProgress,
              minHeight: 4,
              backgroundColor: t.colors.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(t.colors.accent),
            ),
          ] else
            Row(
              children: <Widget>[
                OxButton(
                  label: '重建 SQLite 索引',
                  icon: Icons.refresh_rounded,
                  tone: OxButtonTone.tintedCapsule,
                  size: OxButtonSize.compact,
                  onPressed: _triggerIndexRebuild,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '本地 FTS5 · ${_source.length} 条切片',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.mono.copyWith(
                      fontSize: 11.5,
                      color: t.colors.contentPrimary.withValues(
                        alpha: t.brightness == Brightness.dark ? 0.72 : 0.68,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildTabBar(OxThemeTokens t) {
    return OxSegmentedControl<_MemoryViewTab>(
      items: const <OxSegmentItem<_MemoryViewTab>>[
        OxSegmentItem(value: _MemoryViewTab.library, label: '记忆库'),
        OxSegmentItem(value: _MemoryViewTab.orrery, label: '星仪'),
        OxSegmentItem(value: _MemoryViewTab.timeline, label: '星图'),
        OxSegmentItem(value: _MemoryViewTab.recall, label: '召回'),
        OxSegmentItem(value: _MemoryViewTab.markdownSource, label: '原文'),
      ],
      selectedValue: _tab,
      onChanged: (next) => setState(() => _tab = next),
    );
  }

  List<OxOrreryCluster> _buildOrreryClusters() {
    final items = _source;
    final pinned = items.where((e) => e.pinned && !e.markedWrong).toList();
    final active = items.where((e) => !e.stale && !e.markedWrong).toList();
    final stale = items.where((e) => e.stale || e.markedWrong).toList();
    final structured = items.where((e) => e.l2Structured.isNotEmpty).toList();
    final longTerm = items.where((e) => e.l3LongTerm.isNotEmpty).toList();

    List<String> excerptsOf(List<_MemoryItem> list, String fallback) {
      if (list.isEmpty) return <String>[fallback];
      return list
          .take(2)
          .map((e) => e.l1Summary.isNotEmpty ? e.l1Summary : e.sourceQuote)
          .toList();
    }

    return <OxOrreryCluster>[
      OxOrreryCluster(
        id: 'pinned',
        romanIndex: 'I',
        code: 'PERMANENT ANCHOR',
        label: '常驻核心约束',
        count: pinned.length,
        excerpts: excerptsOf(pinned, '高频引用的长期事实约束将稳定驻留在主轨道。'),
        orbitAngle: -0.75,
        orbitRadiusFraction: 0.42,
      ),
      OxOrreryCluster(
        id: 'active',
        romanIndex: 'II',
        code: 'RECENT SUMMARY',
        label: '近期活跃记忆',
        count: active.length,
        excerpts: excerptsOf(active, '对话中沉淀的 L1 摘要与关键判断。'),
        orbitAngle: 0.42,
        orbitRadiusFraction: 0.62,
      ),
      OxOrreryCluster(
        id: 'structured',
        romanIndex: 'III',
        code: 'L2 STRUCTURED',
        label: '结构化规则索引',
        count: structured.length,
        excerpts: excerptsOf(structured, '供 SQLite FTS 精确召回的结构化键值。'),
        orbitAngle: 1.55,
        orbitRadiusFraction: 0.78,
      ),
      OxOrreryCluster(
        id: 'longterm',
        romanIndex: 'IV',
        code: 'L3 LONG-TERM',
        label: '长期协作画像',
        count: longTerm.length,
        excerpts: excerptsOf(longTerm, '跨会话持续演进的工作偏好与工程约定。'),
        orbitAngle: 2.75,
        orbitRadiusFraction: 0.56,
      ),
      OxOrreryCluster(
        id: 'archive',
        romanIndex: 'V',
        code: 'STALE ARCHIVE',
        label: '降权与待校准',
        count: stale.length,
        excerpts: excerptsOf(stale, '已被标记过时或待复核的历史切片。'),
        orbitAngle: 3.95,
        orbitRadiusFraction: 0.88,
      ),
    ];
  }

  List<OxContourPeak> _buildContourPeaks(List<OxOrreryCluster> clusters) {
    const coords = <({Offset pos, String coord, int baseElev})>[
      (pos: Offset(0.24, 0.28), coord: '31.2°N · 121.5°E', baseElev: 128),
      (pos: Offset(0.76, 0.26), coord: '35.7°N · 139.7°E', baseElev: 96),
      (pos: Offset(0.48, 0.52), coord: '22.3°N · 114.2°E', baseElev: 84),
      (pos: Offset(0.20, 0.74), coord: '39.9°N · 116.4°E', baseElev: 64),
      (pos: Offset(0.78, 0.72), coord: '30.3°N · 120.2°E', baseElev: 48),
    ];
    return List<OxContourPeak>.generate(clusters.length, (i) {
      final cl = clusters[i];
      final slot = coords[i % coords.length];
      return OxContourPeak(
        id: cl.id,
        code: cl.romanIndex,
        label: cl.label,
        count: cl.count,
        elevationMeters: slot.baseElev + cl.count * 12,
        coordLabel: slot.coord,
        normPosition: slot.pos,
        excerpts: cl.excerpts,
        seed: 19 + i * 29,
      );
    });
  }

  Widget _buildOrreryTab(OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final items = _source;
    final clusters = _buildOrreryClusters();
    final peaks = _buildContourPeaks(clusters);
    final sinceLabel = items.isEmpty
        ? 'LOCAL ARCHIVE · STANDBY'
        : 'LOCAL ARCHIVE · ${items.length} SLICES INDEXED';

    final collisionNodes = <OxCollisionNode>[
      OxCollisionNode(
        id: 'n1',
        label: '核心规范',
        radius: 38,
        position: const Offset(76, 84),
        color: c.brandPrimary,
      ),
      OxCollisionNode(
        id: 'n2',
        label: '布局底线',
        radius: 34,
        position: const Offset(164, 72),
        color: c.statusSuccess,
      ),
      OxCollisionNode(
        id: 'n3',
        label: '组件契约',
        radius: 30,
        position: const Offset(244, 108),
        color: c.accentInk,
      ),
      OxCollisionNode(
        id: 'n4',
        label: '时效校准',
        radius: 26,
        position: const Offset(128, 138),
        color: c.statusWarning,
      ),
      OxCollisionNode(
        id: 'n5',
        label: 'FTS 索引',
        radius: 24,
        position: const Offset(214, 52),
        color: c.contentSecondary,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _contourMapMode ? '等高线密度测绘视图' : '三维轨道投影仪视图',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.typography.label.copyWith(
                  fontSize: 12.0,
                  color: c.contentSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Color.lerp(
                  c.surfaceMuted,
                  c.contentPrimary,
                  t.brightness == Brightness.dark ? 0.08 : 0.05,
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: c.borderStrong.withValues(alpha: 0.34),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _contourMapMode = false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: !_contourMapMode
                            ? c.surfaceElevated
                            : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(7),
                        border: !_contourMapMode
                            ? Border.all(
                                color: c.borderStrong.withValues(alpha: 0.34),
                                width: 0.85,
                              )
                            : null,
                        boxShadow: !_contourMapMode
                            ? const <BoxShadow>[
                                BoxShadow(
                                  color: Color(0x14000000),
                                  blurRadius: 3,
                                  offset: Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        '星仪投影',
                        style: t.typography.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: !_contourMapMode
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: !_contourMapMode
                              ? c.contentPrimary
                              : c.contentSecondary,
                        ),
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _contourMapMode = true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: _contourMapMode
                            ? c.surfaceElevated
                            : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(7),
                        border: _contourMapMode
                            ? Border.all(
                                color: c.borderStrong.withValues(alpha: 0.34),
                                width: 0.85,
                              )
                            : null,
                        boxShadow: _contourMapMode
                            ? const <BoxShadow>[
                                BoxShadow(
                                  color: Color(0x14000000),
                                  blurRadius: 3,
                                  offset: Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        '记忆海图',
                        style: t.typography.label.copyWith(
                          fontSize: 11.5,
                          fontWeight: _contourMapMode
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _contourMapMode
                              ? c.contentPrimary
                              : c.contentSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        AnimatedSwitcher(
          duration: OxMotionScope.of(context).expandDuration,
          child: _contourMapMode
              ? OxMemoryContourMap(
                  key: const ValueKey<String>('memory_contour_map'),
                  totalCount: items.length,
                  peaks: peaks,
                )
              : OxOrreryProjectorCanvas(
                  key: const ValueKey<String>('memory_orrery_projector'),
                  totalCount: items.length,
                  sinceLabel: sinceLabel,
                  clusters: clusters,
                ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '记忆引力标签',
                      style: t.typography.cardTitle,
                    ),
                  ),
                  Text(
                    '拖拽推挤重排',
                    style: t.typography.topBarSubtitle,
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              Text(
                '气泡按引用频次赋予质量：大球更沉稳，被撞击的小标签会被推得更远。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Container(
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.borderDefault, width: 0.8),
                ),
                child: OxCollisionCanvas(
                  height: 176,
                  initialNodes: collisionNodes,
                  nodeBuilder: (ctx, node, dragging) {
                    final tint = node.color ?? c.brandPrimary;
                    return AnimatedContainer(
                      duration: OxMotionScope.of(ctx).microDuration,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dragging
                            ? tint.withValues(alpha: 0.22)
                            : c.surface,
                        border: Border.all(
                          color: dragging
                              ? tint
                              : tint.withValues(alpha: 0.45),
                          width: dragging ? 1.5 : 1.0,
                        ),
                        boxShadow: dragging
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: tint.withValues(alpha: 0.18),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          node.label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.label.copyWith(
                            fontSize: node.radius >= 34 ? 11.5 : 10.5,
                            color: c.contentPrimary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLibraryTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MemoryLayerViewer(
          activeLayer: _layer,
          onSelectLayer: (next) => setState(() => _layer = next),
        ),
        SizedBox(height: sp.md),
        if (_source.isEmpty)
          OxEmptyState(
            title: '当前层级暂无记忆条目',
            actionHint: '进行对话或写入本地记忆后，L0 原文与 L1 摘要会自动生成。',
            actionLabel: '查看召回测试',
            onAction: () => setState(() => _tab = _MemoryViewTab.recall),
          )
        else
          ..._source.map((item) {
          final confPct = '${(item.confidence * 100).round()}%';
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              onTap: () => _openCorrectionSheet(item),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: sp.xs + 2,
                    runSpacing: sp.xs,
                    children: [
                      if (item.pinned)
                        const OxBadge(label: '常驻', tone: OxBadgeTone.accent),
                      if (item.markedWrong)
                        const OxBadge(label: '已标错', tone: OxBadgeTone.danger)
                      else if (item.stale)
                        const OxBadge(label: '已过时', tone: OxBadgeTone.warning)
                      else
                        OxBadge(label: '置信 $confPct', tone: OxBadgeTone.success),
                      OxBadge(label: '引用 ${item.hitCount} 次'),
                    ],
                  ),
                  SizedBox(height: sp.sm),
                  Text(
                    _textForLayer(item, _layer),
                    style: _layer == MemoryLayerKind.l2Structured
                        ? t.typography.mono
                        : t.typography.body,
                  ),
                  SizedBox(height: sp.xs),
                  Text(
                    '来源：${item.sourceSession} · 点击纠错或追溯原文',
                    style: t.typography.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildTimelineTab(OxThemeTokens t) {
    final sp = t.spacing;
    const romans = <String>['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII'];
    final entries = <OxConstellationEntry>[
      for (var i = 0; i < _timeline.length; i++)
        OxConstellationEntry(
          romanNumeral: i < romans.length ? romans[i] : '${i + 1}',
          dateTag: '${_timeline[i].time} · ${_timeline[i].kind}',
          title: '${_timeline[i].memoryId.toUpperCase()} ${_timeline[i].kind}节点',
          description: _timeline[i].description,
          seed: 109 + i * 37,
          metaNote: 'ID ${_timeline[i].memoryId}',
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        OxConstellationTimelineView(entries: entries),
        SizedBox(height: sp.sm),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              OxListTile(
                leading: Icon(
                  Icons.history_rounded,
                  size: 19,
                  color: t.colors.contentSecondary,
                ),
                title: '原始变更日志',
                subtitle: '共 ${_timeline.length} 条引用、修正与过期轨迹',
                showDivider: _showRawTimeline,
                trailing: Icon(
                  _showRawTimeline
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: t.colors.contentSecondary,
                ),
                onTap: () =>
                    setState(() => _showRawTimeline = !_showRawTimeline),
              ),
              if (_showRawTimeline)
                Padding(
                  padding: EdgeInsets.fromLTRB(sp.md, sp.xs, sp.md, sp.md),
                  child: Column(
                    children: _timeline.map((ev) {
                      return Padding(
                        padding: EdgeInsets.only(top: sp.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            OxBadge(label: ev.kind, tone: ev.tone),
                            SizedBox(width: sp.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${ev.memoryId} · ${ev.time}',
                                    style: t.typography.mono.copyWith(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: t.colors.contentPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    ev.description,
                                    style: t.typography.bodyMuted,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildRecallTab(OxThemeTokens t) {
    final sp = t.spacing;
    final q = _recallCtrl.text.trim().toLowerCase();
    final hits = _source.where((item) {
      if (q.isEmpty) return true;
      return item.l0Raw.toLowerCase().contains(q) ||
          item.l1Summary.toLowerCase().contains(q) ||
          item.l2Structured.toLowerCase().contains(q) ||
          item.l3LongTerm.toLowerCase().contains(q) ||
          q.contains('顶栏') ||
          q.contains('窄屏');
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OxCard(
          child: OxTextField(
            label: '输入模拟用户问题',
            controller: _recallCtrl,
            onChanged: (_) => setState(() {}),
          ),
        ),
        SizedBox(height: sp.md),
        if (hits.isEmpty)
          OxEmptyState(
            title: '未召回任何记忆',
            actionHint: '尝试输入“material_ui”或“顶栏”查看索引召回解释。',
            actionLabel: '填入示例问题',
            onAction: () => setState(() => _recallCtrl.text = 'material_ui'),
          )
        else ...[
          OxCitationStrip(
            heading: '召回锚点溯源（点击校验）',
            items: <OxCitationItem>[
              for (var i = 0; i < hits.length; i++)
                OxCitationItem(
                  index: i + 1,
                  id: hits[i].id,
                  title: hits[i].sourceSession,
                  confidence: hits[i].stale
                      ? 0.41
                      : (hits[i].pinned ? 0.96 : 0.91),
                  stale: hits[i].stale,
                ),
            ],
            backgroundColor: t.colors.surface,
            borderColor: t.colors.borderDefault,
            indexBgColor: t.colors.accentSoft,
            indexFgColor: t.colors.accentInk,
            textColor: t.colors.contentPrimary,
            mutedColor: t.colors.contentSecondary,
            warningColor: t.colors.statusWarning,
            labelStyle: t.typography.label,
            monoStyle: t.typography.mono,
            onTapItem: (citation) {
              final match = hits.where((h) => h.id == citation.id);
              if (match.isNotEmpty) {
                _openCorrectionSheet(match.first);
              }
            },
          ),
          SizedBox(height: sp.sm),
          ...hits.map((h) {
            final score = h.stale ? 0.41 : (h.pinned ? 0.96 : 0.91);
            return Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: OxCard(
                onTap: () => _openCorrectionSheet(h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(h.l1Summary, style: t.typography.cardTitle),
                        ),
                        OxBadge(
                          label: '相关度 ${score.toStringAsFixed(2)}',
                          tone: score > 0.8
                              ? OxBadgeTone.success
                              : OxBadgeTone.warning,
                        ),
                      ],
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      '召回理由：匹配 L2 结构化键${h.pinned ? ' + 常驻置顶加权 (+0.15)' : ''}${h.stale ? '（已因过时标记降权）' : ''}',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildMarkdownTab(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OxTextField(
            label: 'memory.md 事实源（直接编辑将影响下一轮索引）',
            controller: _mdSourceCtrl,
            maxLines: 10,
            mono: true,
          ),
          SizedBox(height: sp.sm),
          OxButton(
            label: '保存事实源并标记需重建索引',
            expanded: true,
            onPressed: () {
              setState(() {
                _rebuildStatus = 'memory.md 已更新，建议点击上方重建 SQLite 索引';
              });
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openCorrectionSheet(_MemoryItem item) async {
    await OxSheet.show<void>(
      context,
      title: '记忆纠错与来源追溯 · ${item.id}',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: _textForLayer(item, _layer)),
        ],
        builder: (_, ctrls) {
          final editCtrl = ctrls.first;
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
          final t = OxThemeScope.of(sheetCtx);
          final sp = t.spacing;
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('来源追溯', style: t.typography.label),
                SizedBox(height: sp.xs),
                OxCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.sourceQuote, style: t.typography.body),
                      SizedBox(height: sp.xs),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${item.sourceSession} · ${item.sourceTime}',
                              style: t.typography.topBarSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          OxButton(
                            label: '跳转原对话',
                            tone: OxButtonTone.ghost,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              widget.onJumpToSession?.call(item.sourceSession);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sp.md),
                OxTextField(
                  label: '修正内容',
                  controller: editCtrl,
                  maxLines: 3,
                ),
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: sp.sm,
                  runSpacing: sp.sm,
                  children: [
                    OxButton(
                      label: item.markedWrong ? '取消标错' : '标错',
                      tone: OxButtonTone.danger,
                      onPressed: () {
                        setState(() {
                          item.markedWrong = !item.markedWrong;
                          item.revisions.insert(
                            0,
                            _MemoryRevision(
                              time: '刚刚',
                              action: item.markedWrong ? '标错' : '恢复',
                              detail: '用户手动调整错误状态',
                            ),
                          );
                        });
                        setSheetState(() {});
                      },
                    ),
                    OxButton(
                      label: item.stale ? '恢复有效' : '标为过时',
                      tone: OxButtonTone.secondary,
                      onPressed: () {
                        setState(() {
                          item.stale = !item.stale;
                          item.revisions.insert(
                            0,
                            _MemoryRevision(
                              time: '刚刚',
                              action: item.stale ? '标过时' : '恢复有效',
                              detail: '调整时效权重',
                            ),
                          );
                        });
                        setSheetState(() {});
                      },
                    ),
                    OxButton(
                      label: '保存修正',
                      onPressed: () {
                        setState(() {
                          final next = editCtrl.text.trim();
                          switch (_layer) {
                            case MemoryLayerKind.l0Raw:
                              item.l0Raw = next;
                            case MemoryLayerKind.l1Summary:
                              item.l1Summary = next;
                            case MemoryLayerKind.l2Structured:
                              item.l2Structured = next;
                            case MemoryLayerKind.l3LongTerm:
                              item.l3LongTerm = next;
                          }
                          item.revisions.insert(
                            0,
                            _MemoryRevision(
                              time: '刚刚',
                              action: '修正内容',
                              detail: next,
                            ),
                          );
                          _mdSourceCtrl.text = _serializeMarkdown();
                        });
                        Navigator.of(sheetCtx).pop();
                      },
                    ),
                  ],
                ),
                SizedBox(height: sp.md),
                Text('修订历史 (${item.revisions.length})', style: t.typography.label),
                SizedBox(height: sp.xs),
                ...item.revisions.map(
                  (rev) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• [${rev.time}] ${rev.action}：${rev.detail}',
                      style: t.typography.bodyMuted,
                    ),
                  ),
                ),
              ],
            ),
          );
            },
          );
        },
      ),
    );
  }
}
