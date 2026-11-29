import 'memory_labels.dart';
import 'memory_recall_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_recall_controller.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';

class RecallTestPage extends StatefulWidget {
  const RecallTestPage({
    super.key, this.providers, this.runtime, this.onOpenSource, this.onOpenMatch,
    this.initialQuery = '', this.initialScrollOffset = 0, this.chatTitles,
  });
  final OxMemoryChatTitles? chatTitles;
  final ValueChanged<OxMemoryRecord>? onOpenSource;
  final MemoryRecallOpenMatch? onOpenMatch;
  final String initialQuery;
  final double initialScrollOffset;

  /// 共享状态；传入后执行真实检索。
  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

  @override
  State<RecallTestPage> createState() => _RecallTestPageState();
}

class _RecallTestPageState extends State<RecallTestPage> {
  final TextEditingController _queryCtrl = TextEditingController();

  final _recall = MemoryRecallController();
  String? _shownAgentId;
  String get _model => widget.providers?.embeddingModel ?? OxLocalLsa.model;
  void _displayRecall() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _recall.addListener(_displayRecall);
    _shownAgentId = widget.providers?.currentAgentId;
    widget.providers?.addListener(_onAgentChanged);
    if (widget.initialQuery.isNotEmpty) {
      _queryCtrl.text = widget.initialQuery;
      _recall.returnOffset = widget.initialScrollOffset;
      _runSearch(widget.initialQuery);
    }
  }

  @override
  void didUpdateWidget(covariant RecallTestPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.providers, widget.providers)) return;
    oldWidget.providers?.removeListener(_onAgentChanged);
    widget.providers?.addListener(_onAgentChanged);
    _resetRecall();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onAgentChanged);
    _recall.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onAgentChanged() {
    if (!mounted) return;
    if (_shownAgentId != widget.providers?.currentAgentId) {
      setState(_resetRecall);
    } else if (_recall.needsRefresh(widget.providers?.memoryStore, _model)) {
      _runSearch(_recall.query);
    }
  }

  void _resetRecall() {
    _shownAgentId = widget.providers?.currentAgentId;
    _recall.clear();
    _queryCtrl.clear();
  }

  Future<void> _runSearch(String query) => _recall.search(
    widget.providers?.memoryStore,
    widget.providers?.currentAgentId ?? '',
    _model,
    query,
  );

  @override
  Widget build(BuildContext context) => OxPageScaffold(
    title: '召回测试',
    children: [
      MemoryRecallPanel(
        store: widget.providers?.memoryStore,
        agent: widget.providers?.currentAgentId ?? '',
        model: _model,
        runtime: widget.runtime,
        recall: _recall, input: _queryCtrl, chatTitles: widget.chatTitles,
        onOpenMatch: widget.onOpenMatch, onOpenSource: widget.onOpenSource,
      ),
    ],
  );
}
