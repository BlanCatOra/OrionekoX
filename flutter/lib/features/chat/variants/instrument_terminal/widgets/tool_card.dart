import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';

class TermToolCard extends StatefulWidget {
  const TermToolCard.call({
    super.key,
    required this.toolName,
    required this.summary,
    required TermToolStatus this.status,
  })  : _mode = _TermToolMode.call,
        fullOutput = '',
        title = '',
        command = '',
        impact = '',
        approvalState = TermApprovalState.pending,
        onApprove = null,
        onReject = null;

  const TermToolCard.result({
    super.key,
    required this.toolName,
    required this.summary,
    required this.fullOutput,
  })  : _mode = _TermToolMode.result,
        status = TermToolStatus.success,
        title = '',
        command = '',
        impact = '',
        approvalState = TermApprovalState.pending,
        onApprove = null,
        onReject = null;

  const TermToolCard.approval({
    super.key,
    required this.title,
    required this.command,
    required this.impact,
    required this.approvalState,
    required this.onApprove,
    required this.onReject,
  })  : _mode = _TermToolMode.approval,
        toolName = '',
        summary = '',
        fullOutput = '',
        status = null;

  final _TermToolMode _mode;
  final String toolName;
  final String summary;
  final String fullOutput;
  final TermToolStatus? status;
  final String title;
  final String command;
  final String impact;
  final TermApprovalState approvalState;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  State<TermToolCard> createState() => _TermToolCardState();
}

enum _TermToolMode { call, result, approval }

class _TermToolCardState extends State<TermToolCard> {
  bool _expanded = false;

  static const Color _panel = Color(0xFF161B20);
  static const Color _border = Color(0xFF28303A);
  static const Color _textPrimary = Color(0xFFE6EDF3);
  static const Color _textMuted = Color(0xFF7D8590);
  static const Color _signalBlue = Color(0xFF58A6FF);
  static const Color _signalAmber = Color(0xFFD29922);
  static const Color _signalRed = Color(0xFFF85149);
  static const Color _signalOk = Color(0xFF3FB950);

  @override
  Widget build(BuildContext context) {
    return switch (widget._mode) {
      _TermToolMode.call => _buildCallCard(),
      _TermToolMode.result => _buildResultCard(),
      _TermToolMode.approval => _buildApprovalCard(),
    };
  }

  Widget _buildCallCard() {
    final (label, color) = switch (widget.status!) {
      TermToolStatus.running => ('RUN', _signalBlue),
      TermToolStatus.success => ('OK', _signalOk),
      TermToolStatus.failed => ('ERR', _signalRed),
      TermToolStatus.pendingApproval => ('WAIT', _signalAmber),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _panel,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${widget.toolName}  ${widget.summary}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: _textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF111519),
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
                    'STDOUT // ${widget.toolName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: _textMuted,
                    ),
                  ),
                  ),
                  const SizedBox(width: 8),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded ? '[-]' : '[+RAW]',
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: _signalBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.summary,
            style: const TextStyle(
              fontSize: 13,
              height: 1.45,
              color: _textPrimary,
            ),
          ),
          if (_expanded && widget.fullOutput.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              color: const Color(0xFF0B0E11),
              child: SelectableText(
                widget.fullOutput,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  fontFamily: 'monospace',
                  color: Color(0xFFBAC4CE),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildApprovalCard() {
    final isPending = widget.approvalState == TermApprovalState.pending;
    final badge = switch (widget.approvalState) {
      TermApprovalState.pending => 'RISK: HIGH',
      TermApprovalState.approved => 'APPROVED',
      TermApprovalState.rejected => 'DENIED',
    };

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF1D1315),
        border: Border.all(color: isPending ? _signalRed : _border),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _textPrimary,
                  ),
                ),
              ),
              Text(
                badge,
                style: TextStyle(
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: isPending ? _signalRed : _textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            color: const Color(0xFF0E1114),
            child: Text(
              widget.command,
              style: const TextStyle(
                fontSize: 11.5,
                fontFamily: 'monospace',
                color: _signalAmber,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.impact,
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: _textMuted,
            ),
          ),
          if (isPending) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: widget.onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _textPrimary,
                    side: const BorderSide(color: _border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  child: const Text(
                    'DENY',
                    style: TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: widget.onApprove,
                  style: FilledButton.styleFrom(
                    backgroundColor: _signalRed,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  child: const Text(
                    'EXECUTE',
                    style: TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
