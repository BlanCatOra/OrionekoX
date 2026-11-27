import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';

class PaperToolCard extends StatefulWidget {
  const PaperToolCard.call({
    super.key,
    required this.toolName,
    required this.summary,
    required PaperToolStatus this.status,
  })  : _mode = _PaperToolMode.call,
        fullOutput = '',
        title = '',
        command = '',
        impact = '',
        approvalState = PaperApprovalState.pending,
        onApprove = null,
        onReject = null;

  const PaperToolCard.result({
    super.key,
    required this.toolName,
    required this.summary,
    required this.fullOutput,
  })  : _mode = _PaperToolMode.result,
        status = PaperToolStatus.success,
        title = '',
        command = '',
        impact = '',
        approvalState = PaperApprovalState.pending,
        onApprove = null,
        onReject = null;

  const PaperToolCard.approval({
    super.key,
    required this.title,
    required this.command,
    required this.impact,
    required this.approvalState,
    required this.onApprove,
    required this.onReject,
  })  : _mode = _PaperToolMode.approval,
        toolName = '',
        summary = '',
        fullOutput = '',
        status = null;

  final _PaperToolMode _mode;
  final String toolName;
  final String summary;
  final String fullOutput;
  final PaperToolStatus? status;
  final String title;
  final String command;
  final String impact;
  final PaperApprovalState approvalState;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  State<PaperToolCard> createState() => _PaperToolCardState();
}

enum _PaperToolMode { call, result, approval }

class _PaperToolCardState extends State<PaperToolCard> {
  bool _expanded = false;

  static const Color _cardBg = Color(0xFFF1ECE2);
  static const Color _border = Color(0xFFD5CEC0);
  static const Color _inkPrimary = Color(0xFF1C1B18);
  static const Color _inkMuted = Color(0xFF68635B);
  static const Color _cinnabar = Color(0xFFB43E2F);
  static const Color _pineBlue = Color(0xFF2E5266);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: switch (widget._mode) {
        _PaperToolMode.call => _buildCallCard(),
        _PaperToolMode.result => _buildResultCard(),
        _PaperToolMode.approval => _buildApprovalCard(),
      },
    );
  }

  Widget _buildCallCard() {
    final (label, color) = switch (widget.status!) {
      PaperToolStatus.queued => ('等待执行', _inkMuted),
      PaperToolStatus.running => ('执行中', _pineBlue),
      PaperToolStatus.success => ('已完成', const Color(0xFF3A6B4C)),
      PaperToolStatus.failed => ('失败', _cinnabar),
      PaperToolStatus.pendingApproval => ('等待审批', _pineBlue),
      PaperToolStatus.unconfirmed => ('未收到结果', _inkMuted),
      PaperToolStatus.late => ('晚回', _inkMuted),
      PaperToolStatus.cancelled => ('已取消', _inkMuted),
      PaperToolStatus.rejected => ('已拒绝', _cinnabar),
      PaperToolStatus.denied => ('未获授权', _cinnabar),
      PaperToolStatus.timeout => ('已过期', _inkMuted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: _cardBg,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.toolName,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: _inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.summary,
                  style: const TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: _inkMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFDFBF7),
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.toolName} · 输出',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: _inkMuted,
                  ),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded ? '收起全文' : '展开全文',
                  style: const TextStyle(
                    fontSize: 12,
                    color: _pineBlue,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.summary,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: _inkPrimary,
            ),
          ),
          if (_expanded && widget.fullOutput.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _cardBg,
                borderRadius: BorderRadius.circular(2),
              ),
              child: SelectableText(
                widget.fullOutput,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  fontFamily: 'monospace',
                  color: _inkPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildApprovalCard() {
    final isPending = widget.approvalState == PaperApprovalState.pending;
    final statusText = switch (widget.approvalState) {
      PaperApprovalState.pending => '需人工核准',
      PaperApprovalState.approved => '已核准执行',
      PaperApprovalState.rejected => '已驳回',
      PaperApprovalState.timeout => '已过期',
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF2EF),
        border: Border.all(
          color: isPending ? _cinnabar : _border,
          width: isPending ? 1.2 : 1,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: isPending ? _cinnabar : _inkMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _inkPrimary,
                  ),
                ),
              ),
              Text(
                statusText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isPending ? _cinnabar : _inkMuted,
                ),
              ),
            ],
          ),
          if (widget.command.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: _paperBgFallback,
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(
                widget.command,
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: _inkPrimary,
                ),
              ),
            ),
          ],
          if (widget.impact.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              widget.impact,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: _inkMuted,
              ),
            ),
          ],
          if (isPending) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: widget.onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _inkPrimary,
                    side: const BorderSide(color: _border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  child: const Text('驳回', style: TextStyle(fontSize: 13)),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: widget.onApprove,
                  style: FilledButton.styleFrom(
                    backgroundColor: _cinnabar,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  child: const Text('核准执行', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static const Color _paperBgFallback = Color(0xFFF3ECE7);
}
