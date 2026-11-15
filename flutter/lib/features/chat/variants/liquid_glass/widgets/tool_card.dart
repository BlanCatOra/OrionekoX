import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';

import '../chat_page.dart';

class GlassToolCard extends StatefulWidget {
  const GlassToolCard.call({
    super.key,
    required this.toolName,
    required this.summary,
    required GlassToolStatus this.status,
  })  : _mode = _GlassToolMode.call,
        fullOutput = '',
        title = '',
        command = '',
        impact = '',
        approvalState = GlassApprovalState.pending,
        onApprove = null,
        onReject = null;

  const GlassToolCard.result({
    super.key,
    required this.toolName,
    required this.summary,
    required this.fullOutput,
  })  : _mode = _GlassToolMode.result,
        status = GlassToolStatus.success,
        title = '',
        command = '',
        impact = '',
        approvalState = GlassApprovalState.pending,
        onApprove = null,
        onReject = null;

  const GlassToolCard.approval({
    super.key,
    required this.title,
    required this.command,
    required this.impact,
    required this.approvalState,
    required this.onApprove,
    required this.onReject,
  })  : _mode = _GlassToolMode.approval,
        toolName = '',
        summary = '',
        fullOutput = '',
        status = null;

  final _GlassToolMode _mode;
  final String toolName;
  final String summary;
  final String fullOutput;
  final GlassToolStatus? status;
  final String title;
  final String command;
  final String impact;
  final GlassApprovalState approvalState;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  State<GlassToolCard> createState() => _GlassToolCardState();
}

enum _GlassToolMode { call, result, approval }

class _GlassToolCardState extends State<GlassToolCard> {
  bool _expanded = false;

  static const Color _textPrimary = Color(0xFFF2F5F9);
  static const Color _textMuted = Color(0xFF94A3B8);
  static const Color _iceCyan = Color(0xFF7DD3FC);
  static const Color _coralRed = Color(0xFFFB7185);
  static const Color _emerald = Color(0xFF34D399);

  @override
  Widget build(BuildContext context) {
    return switch (widget._mode) {
      _GlassToolMode.call => _buildCallCard(),
      _GlassToolMode.result => _buildResultCard(),
      _GlassToolMode.approval => _buildApprovalCard(),
    };
  }

  Widget _buildCallCard() {
    final (label, color) = switch (widget.status!) {
      GlassToolStatus.running => ('执行中', _iceCyan),
      GlassToolStatus.success => ('完成', _emerald),
      GlassToolStatus.failed => ('失败', _coralRed),
      GlassToolStatus.pendingApproval => ('待确认', const Color(0xFFFBBF24)),
    };

    return OxGlassSurface(
      blurSigma: 14,
      saturation: 1.2,
      borderRadius: BorderRadius.circular(14),
      tintColor: const Color(0xFF172030).withValues(alpha: 0.62),
      fallbackColor: const Color(0xFF172030).withValues(alpha: 0.90),
      borderColor: Colors.white.withValues(alpha: 0.14),
      borderWidth: 0.8,
      innerHighlightColor: Colors.white.withValues(alpha: 0.10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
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
                      color: _textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.summary,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: _textMuted,
                    ),
                  ),
                ],
              ),
            ),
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
      ),
    );
  }

  Widget _buildResultCard() {
    return OxGlassSurface(
      blurSigma: 14,
      saturation: 1.2,
      borderRadius: BorderRadius.circular(14),
      tintColor: const Color(0xFF141C2B).withValues(alpha: 0.58),
      fallbackColor: const Color(0xFF141C2B).withValues(alpha: 0.88),
      borderColor: Colors.white.withValues(alpha: 0.12),
      borderWidth: 0.8,
      innerHighlightColor: Colors.white.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                    child: Text(
                      '${widget.toolName} · 结果',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                        color: _textMuted,
                      ),
                    ),
                    ),
                    const SizedBox(width: 8),
                InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Text(
                    _expanded ? '收起' : '展开全文',
                    style: const TextStyle(
                      fontSize: 12,
                      color: _iceCyan,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              widget.summary,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: _textPrimary,
              ),
            ),
            if (_expanded && widget.fullOutput.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  widget.fullOutput,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    fontFamily: 'monospace',
                    color: Color(0xFFCBD5E1),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildApprovalCard() {
    final isPending = widget.approvalState == GlassApprovalState.pending;
    final statusText = switch (widget.approvalState) {
      GlassApprovalState.pending => '危险操作待确认',
      GlassApprovalState.approved => '已确认执行',
      GlassApprovalState.rejected => '已拒绝',
    };

    return OxGlassSurface(
      blurSigma: 16,
      saturation: 1.25,
      borderRadius: BorderRadius.circular(16),
      tintColor: const Color(0xFF2D1622).withValues(alpha: 0.65),
      fallbackColor: const Color(0xFF2D1622).withValues(alpha: 0.92),
      borderColor: isPending
          ? _coralRed.withValues(alpha: 0.65)
          : Colors.white.withValues(alpha: 0.14),
      borderWidth: isPending ? 1.1 : 0.8,
      innerHighlightColor: Colors.white.withValues(alpha: 0.10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 16,
                  color: isPending ? _coralRed : _textMuted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _textPrimary,
                    ),
                  ),
                ),
                Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isPending ? _coralRed : _textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.30),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                widget.command,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  color: Color(0xFFFDE68A),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.impact,
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: _textMuted,
              ),
            ),
            if (isPending) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: widget.onReject,
                    style: TextButton.styleFrom(
                      foregroundColor: _textPrimary,
                    ),
                    child: const Text('拒绝'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: widget.onApprove,
                    style: FilledButton.styleFrom(
                      backgroundColor: _coralRed,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text('确认执行'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
