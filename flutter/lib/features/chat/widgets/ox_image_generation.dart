import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show MatrixUtils, RenderAbstractViewport;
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
    this.initialPrompt,
  });

  final List<OxProviderConfig> providers;
  final Future<String?> Function(OxImageGenerationRequest) onGenerate;
  final OxImageGenerationRequest? initialRequest;
  final String? initialPrompt;

  @override
  State<OxImageGenerationComposer> createState() =>
      _OxImageGenerationComposerState();
}

class _OxImageGenerationComposerState extends State<OxImageGenerationComposer> {
  late final _prompt = TextEditingController(text: widget.initialPrompt);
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
    this.onRegenerate,
    this.motionVisible = true,
  });

  final OxChatMessage message;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onRegenerate;
  final bool motionVisible;

  @override
  Widget build(BuildContext context) {
    final size = message.imageGenerationRequest!.size;
    final ratio = size.width / size.height;
    final attachment = message.attachments.firstOrNull;
    final status = switch (message.deliveryState) {
      'streaming' => _ImageGenerationStatus.generating,
      'interrupted' => _ImageGenerationStatus.stopped,
      'sent' => _ImageGenerationStatus.missing,
      _ => _ImageGenerationStatus.failed,
    };
    final path = attachment?.path.trim() ?? '';
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: math.min(416, 420 * ratio)),
        child:
            status == _ImageGenerationStatus.missing &&
                attachment != null &&
                path.isNotEmpty
            ? _OxSavedGeneratedImage(
                key: ValueKey((message.id, attachment.id, path)),
                attachment: attachment,
                path: path,
                ratio: ratio,
                motionVisible: motionVisible,
                onRegenerate: onRegenerate,
              )
            : _ImageGenerationFrame(
                ratio: ratio,
                status: status,
                detail: status == _ImageGenerationStatus.failed
                    ? message.imageGenerationError
                    : '',
                actions: [
                  if (status == _ImageGenerationStatus.generating)
                    (label: '停止', onPressed: onCancel),
                  if (status == _ImageGenerationStatus.stopped ||
                      status == _ImageGenerationStatus.failed)
                    (label: '重试', onPressed: onRetry),
                  if (status == _ImageGenerationStatus.missing &&
                      onRegenerate != null)
                    (label: '重新生成', onPressed: onRegenerate),
                ],
                child: _ImageGenerationPlaceholder(
                  icon: status.icon,
                  shimmer: status.loading && motionVisible,
                ),
              ),
      ),
    );
  }
}

enum _ImageGenerationStatus {
  generating('正在生成图片', Icons.image_outlined, loading: true),
  reading('正在读取图片', Icons.image_outlined, loading: true),
  stopped('已停止生成', Icons.stop_circle_outlined),
  failed('图片生成失败', Icons.broken_image_outlined, error: true),
  missing('找不到图片文件', Icons.broken_image_outlined, error: true),
  unreadable('无法打开图片', Icons.broken_image_outlined, error: true);

  const _ImageGenerationStatus(
    this.label,
    this.icon, {
    this.loading = false,
    this.error = false,
  });

  final String label;
  final IconData icon;
  final bool loading;
  final bool error;
}

class _OxSavedGeneratedImage extends StatefulWidget {
  const _OxSavedGeneratedImage({
    super.key,
    required this.attachment,
    required this.path,
    required this.ratio,
    required this.motionVisible,
    required this.onRegenerate,
  });

  final OxChatAttachment attachment;
  final String path;
  final double ratio;
  final bool motionVisible;
  final VoidCallback? onRegenerate;

  @override
  State<_OxSavedGeneratedImage> createState() => _OxSavedGeneratedImageState();
}

class _OxSavedGeneratedImageState extends State<_OxSavedGeneratedImage> {
  late final _file = File(widget.path);
  late final _original = oxLocalImageProvider(_file.path);
  late final _thumbnail = ResizeImage.resizeIfNeeded(768, null, _original);
  late Future<bool> _exists = _file.exists();
  int _readAttempt = 0;

  Future<void> _readAgain() async {
    await _thumbnail.evict();
    await _original.evict();
    if (!mounted) return;
    setState(() {
      _readAttempt++;
      _exists = _file.exists();
    });
  }

  Widget _placeholder(_ImageGenerationStatus status) => _ImageGenerationFrame(
    ratio: widget.ratio,
    status: status,
    actions: [
      if (status.error) (label: '重新读取', onPressed: _readAgain),
      if (status.error && widget.onRegenerate != null)
        (label: '重新生成', onPressed: widget.onRegenerate),
    ],
    child: _ImageGenerationPlaceholder(
      icon: status.icon,
      shimmer: status.loading && widget.motionVisible,
    ),
  );

  Widget _reveal(BuildContext context, Widget preview, bool cached) {
    final t = OxThemeScope.of(context);
    final duration =
        widget.motionVisible && TickerMode.valuesOf(context).enabled
        ? OxMotionScope.of(context).microDuration
        : Duration.zero;
    final attachment = widget.attachment;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: cached ? 1 : 0, end: 1),
      duration: duration,
      curve: OxMotionSpec.enterCurve,
      child: OxExpandableImage(
        title: attachment.name,
        subtitle: attachment.sizeLabel,
        imageProvider: _thumbnail,
        fullscreenImageProvider: _original,
        borderRadius: t.radius.cardBorderRadius,
        thumbnailBuilder: (context) =>
            ColoredBox(color: t.colors.surfaceSubtle, child: preview),
      ),
      builder: (context, value, image) {
        final opacity = duration == Duration.zero ? 1.0 : value;
        final revealing = opacity < 1;
        return _ImageGenerationFrame(
          ratio: widget.ratio,
          status: revealing ? _ImageGenerationStatus.reading : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (revealing)
                const _ImageGenerationPlaceholder(icon: Icons.image_outlined),
              IgnorePointer(
                ignoring: revealing,
                child: ExcludeSemantics(
                  excluding: revealing,
                  child: Opacity(opacity: opacity, child: image),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // 检查落盘文件，即使图片缓存仍保留之前解码的缩略图。
    return FutureBuilder<bool>(
      future: _exists,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _placeholder(_ImageGenerationStatus.reading);
        }
        if (snapshot.hasError) {
          return _placeholder(_ImageGenerationStatus.unreadable);
        }
        if (snapshot.data != true) {
          return _placeholder(_ImageGenerationStatus.missing);
        }
        return Image(
          key: ValueKey(_readAttempt),
          image: _thumbnail,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          frameBuilder: (context, child, frame, cached) => frame == null
              ? _placeholder(_ImageGenerationStatus.reading)
              : _reveal(context, child, cached),
          errorBuilder: (context, error, stack) => _placeholder(
            error is PathNotFoundException
                ? _ImageGenerationStatus.missing
                : _ImageGenerationStatus.unreadable,
          ),
        );
      },
    );
  }
}

class _ImageGenerationFrame extends StatelessWidget {
  const _ImageGenerationFrame({
    required this.ratio,
    required this.child,
    this.status,
    this.actions = const [],
    this.detail = '',
  });

  final double ratio;
  final Widget child;
  final _ImageGenerationStatus? status;
  final List<({String label, VoidCallback? onPressed})> actions;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final state = status;
    final duration = OxMotionScope.of(context)
        .scale(OxMotionSpec.microDuration);
    final feedback = state == null
        ? const SizedBox.shrink()
        : Padding(
            padding: EdgeInsets.only(top: t.spacing.xs),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: t.components.buttonMinHeight,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: t.spacing.sm,
                  runSpacing: t.spacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        state.label,
                        style: t.typography.label.copyWith(
                          color: state.error
                              ? t.colors.statusError
                              : t.colors.contentSecondary,
                        ),
                      ),
                    ),
                    for (final action in actions)
                      OxButton(
                        label: action.label,
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: action.onPressed,
                      ),
                  ],
                ),
              ),
            ),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: ratio,
          child: ClipRRect(
            borderRadius: t.radius.cardBorderRadius,
            child: child,
          ),
        ),
        if (duration == Duration.zero)
          feedback
        else
          AnimatedSize(
            duration: duration,
            curve: OxMotionSpec.enterCurve,
            alignment: Alignment.topCenter,
            child: feedback,
          ),
        if (detail.isNotEmpty) ...[
          SizedBox(height: t.spacing.xs),
          Text(detail, style: t.typography.bodyMuted),
        ],
      ],
    );
  }
}

class _ImageGenerationPlaceholder extends StatelessWidget {
  const _ImageGenerationPlaceholder({required this.icon, this.shimmer = false});

  final IconData icon;
  final bool shimmer;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final animate =
        shimmer &&
        TickerMode.valuesOf(context).enabled &&
        OxMotionScope.of(context).physicsEnabled;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(
          color: c.borderSubtle,
          width: t.components.borderThin,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (animate)
            _ImageGenerationShimmer(
              base: c.surfaceMuted,
              highlight: t.brightness == Brightness.light
                  ? Color.lerp(c.surfaceMuted, c.surfaceElevated, 0.82)!
                  : Color.lerp(c.surfaceMuted, c.contentPrimary, 0.15)!,
            )
          else
            ColoredBox(color: c.surfaceMuted),
          Center(child: Icon(icon, color: c.inkMuted, size: 25)),
        ],
      ),
    );
  }
}

class _ImageGenerationShimmer extends StatefulWidget {
  const _ImageGenerationShimmer({required this.base, required this.highlight});

  final Color base;
  final Color highlight;

  @override
  State<_ImageGenerationShimmer> createState() =>
      _ImageGenerationShimmerState();
}

class _ImageGenerationShimmerState extends State<_ImageGenerationShimmer> {
  ScrollPosition? _position;
  ScrollNotificationObserverState? _observer;
  bool _visible = false;
  bool _checkScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    final observer = position == null
        ? null
        : ScrollNotificationObserver.maybeOf(context);
    if (_position != position || _observer != observer) {
      _removeListener();
      _position = position;
      _observer = observer;
      if (observer != null) {
        observer.addListener(_onScroll);
      } else {
        position?.addListener(_checkAfterLayout);
      }
      _visible = false;
    }
    _checkAfterLayout();
  }

  @override
  void dispose() {
    _removeListener();
    super.dispose();
  }

  void _removeListener() {
    if (_observer case final observer?) {
      observer.removeListener(_onScroll);
    } else {
      _position?.removeListener(_checkAfterLayout);
    }
  }

  void _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.context == _position?.context.notificationContext) {
      _checkAfterLayout();
    }
  }

  void _checkAfterLayout() {
    if (_position == null || _checkScheduled) return;
    _checkScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(viewport),
        Offset.zero & box.size,
      );
      final visible =
          rect.isFinite && !rect.isEmpty && rect.overlaps(viewport.paintBounds);
      if (_visible != visible) setState(() => _visible = visible);
    });
    binding.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _checkAfterLayout();
        return OxSkeletonShimmer(
          baseColor: widget.base,
          highlightColor: widget.highlight,
          enabled: _position == null || _visible,
          child: ColoredBox(color: widget.base),
        );
      },
    );
  }
}
