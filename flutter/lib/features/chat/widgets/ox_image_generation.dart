import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_cached_image.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class OxImageGenerationComposer extends StatefulWidget {
  const OxImageGenerationComposer({
    super.key,
    required this.providers,
    required this.onGenerate,
    this.initialRequest,
  });

  final List<OxProviderConfig> providers;
  final Future<String?> Function(OxImageGenerationRequest) onGenerate;
  final OxImageGenerationRequest? initialRequest;

  @override
  State<OxImageGenerationComposer> createState() =>
      _OxImageGenerationComposerState();
}

class _OxImageGenerationComposerState extends State<OxImageGenerationComposer> {
  final _prompt = TextEditingController();
  late final _model = TextEditingController(
    text: _provider.id == widget.initialRequest?.providerId
        ? widget.initialRequest?.model
        : null,
  );
  late OxProviderConfig _provider =
      widget.providers
          .where((provider) => provider.id == widget.initialRequest?.providerId)
          .firstOrNull ??
      widget.providers.first;
  late OxImageGenerationSize _size =
      widget.initialRequest?.size ?? OxImageGenerationSize.square;
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _prompt.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _chooseProvider() async {
    final id = await showOxSearchPicker(
      context,
      title: '选择 Provider',
      choices: {
        for (final provider in widget.providers) provider.id: provider.name,
      },
      selectedId: _provider.id,
      searchHint: '搜索 Provider',
      emptyLabel: '没有匹配的 Provider',
    );
    if (!mounted || id == null || id == _provider.id) return;
    setState(() {
      _provider = widget.providers.firstWhere((provider) => provider.id == id);
      _model.clear();
      _error = null;
    });
  }

  Future<void> _chooseModel() async {
    final model = await showOxModelPicker(
      context,
      title: '选择图像模型',
      models: {for (final model in _provider.models) model: model},
      selectedId: _model.text,
    );
    if (!mounted || model == null) return;
    setState(() {
      _model.text = model;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final prompt = _prompt.text.trim(), model = _model.text.trim();
    if (prompt.isEmpty || model.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onGenerate(
      OxImageGenerationRequest(
        providerId: _provider.id,
        prompt: prompt,
        model: model,
        size: _size,
      ),
    );
    if (!mounted) return;
    if (error == null) {
      if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
    } else {
      setState(() {
        _submitting = false;
        _error = error;
      });
    }
  }

  void _onEdit(String _) => setState(() => _error = null);

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final canSubmit =
        !_submitting &&
        _model.text.trim().isNotEmpty &&
        _prompt.text.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxTextField(
          semanticLabel: '图片描述',
          hint: '想生成什么？',
          controller: _prompt,
          minLines: 3,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          onChanged: _onEdit,
          enabled: !_submitting,
        ),
        SizedBox(height: sp.md),
        OxSegmentedControl<OxImageGenerationSize>(
          items: const [
            OxSegmentItem(
              value: OxImageGenerationSize.square,
              label: '方图',
              icon: Icons.crop_square_rounded,
            ),
            OxSegmentItem(
              value: OxImageGenerationSize.landscape,
              label: '横图',
              icon: Icons.crop_landscape_rounded,
            ),
            OxSegmentItem(
              value: OxImageGenerationSize.portrait,
              label: '竖图',
              icon: Icons.crop_portrait_rounded,
            ),
          ],
          selectedValue: _size,
          onChanged: (size) {
            if (!_submitting) setState(() => _size = size);
          },
        ),
        SizedBox(height: sp.sm),
        OxListTile(
          title: _provider.name,
          leading: Icon(Icons.hub_outlined, color: t.colors.contentSecondary),
          horizontalPadding: 0,
          showDivider: false,
          showChevron: widget.providers.length > 1,
          onTap: widget.providers.length > 1 && !_submitting
              ? _chooseProvider
              : null,
        ),
        Row(
          children: [
            Expanded(
              child: OxTextField(
                semanticLabel: '图像模型 ID',
                hint: '图像模型 ID',
                controller: _model,
                mono: true,
                onChanged: _onEdit,
                enabled: !_submitting,
              ),
            ),
            if (_provider.models.isNotEmpty)
              OxIconButton(
                icon: Icons.list_alt_rounded,
                semanticLabel: '选择图像模型',
                tooltip: '选择图像模型',
                onPressed: _submitting ? null : _chooseModel,
              ),
          ],
        ),
        if (_error case final error?) ...[
          SizedBox(height: sp.sm),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: t.typography.bodyMuted.copyWith(
                color: t.colors.statusError,
              ),
            ),
          ),
        ],
        SizedBox(height: sp.md),
        OxButton(
          label: '开始生成',
          icon: Icons.auto_awesome_outlined,
          expanded: true,
          busy: _submitting,
          onPressed: canSubmit ? _submit : null,
        ),
      ],
    );
  }
}

class OxImageGenerationCard extends StatelessWidget {
  const OxImageGenerationCard({
    super.key,
    required this.message,
    this.onCancel,
    this.onRetry,
    this.motionVisible = true,
  });

  final OxChatMessage message;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final bool motionVisible;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final size = message.imageGenerationRequest!.size;
    final ratio = size.width / size.height;
    final pending = message.deliveryState == 'streaming';
    final stopped = message.deliveryState == 'interrupted';
    final attachment = message.deliveryState == 'sent'
        ? message.attachments.firstOrNull
        : null;
    final status = pending
        ? '正在生成图片'
        : stopped
        ? '已停止生成'
        : '图片生成失败';
    final base = c.surfaceMuted;
    final radius = t.radius.cardBorderRadius;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: math.min(416, 420 * ratio)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: ratio,
              child: ClipRRect(
                borderRadius: radius,
                child: AnimatedSwitcher(
                  duration: OxMotionScope.of(context).microDuration,
                  switchInCurve: OxMotionSpec.enterCurve,
                  switchOutCurve: OxMotionSpec.exitCurve,
                  layoutBuilder: (current, outgoing) => Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final child in outgoing)
                        ExcludeSemantics(child: IgnorePointer(child: child)),
                      ?current,
                    ],
                  ),
                  child: attachment != null
                      ? OxExpandableImage(
                          key: ValueKey(attachment.id),
                          title: attachment.name,
                          subtitle: attachment.sizeLabel,
                          imageProvider: ResizeImage.resizeIfNeeded(
                            768,
                            null,
                            oxLocalImageProvider(attachment.path),
                          ),
                          fullscreenImageProvider: oxLocalImageProvider(
                            attachment.path,
                          ),
                          borderRadius: radius,
                        )
                      : DecoratedBox(
                          key: ValueKey(pending),
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            border: Border.all(
                              color: c.borderSubtle,
                              width: t.components.borderThin,
                            ),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              OxSkeletonShimmer(
                                baseColor: base,
                                highlightColor: t.brightness == Brightness.light
                                    ? Color.lerp(base, c.surfaceElevated, 0.82)!
                                    : Color.lerp(base, c.contentPrimary, 0.15)!,
                                enabled:
                                    pending &&
                                    motionVisible &&
                                    TickerMode.valuesOf(context).enabled,
                                child: ColoredBox(color: base),
                              ),
                              Center(
                                child: Icon(
                                  pending
                                      ? Icons.image_outlined
                                      : stopped
                                      ? Icons.stop_circle_outlined
                                      : Icons.broken_image_outlined,
                                  color: c.inkMuted,
                                  size: 25,
                                ),
                              ),
                              Positioned(
                                left: t.spacing.md,
                                right: t.spacing.sm,
                                bottom: t.spacing.xs,
                                child: Wrap(
                                  spacing: t.spacing.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        status,
                                        style: t.typography.label.copyWith(
                                          color: pending || stopped
                                              ? c.contentSecondary
                                              : c.statusError,
                                        ),
                                      ),
                                    ),
                                    OxButton(
                                      label: pending ? '停止' : '重试',
                                      tone: OxButtonTone.ghost,
                                      size: OxButtonSize.compact,
                                      onPressed: pending ? onCancel : onRetry,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
            if (!pending &&
                !stopped &&
                attachment == null &&
                message.imageGenerationError.isNotEmpty) ...[
              SizedBox(height: t.spacing.xs),
              Text(message.imageGenerationError, style: t.typography.bodyMuted),
            ],
          ],
        ),
      ),
    );
  }
}
