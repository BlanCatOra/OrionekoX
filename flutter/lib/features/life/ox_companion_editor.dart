import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/home_apps/ox_companion_art.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'ox_companion_portrait.dart';

class OxCompanionEditor extends StatefulWidget {
  const OxCompanionEditor({
    super.key,
    required this.app,
    required this.providers,
  });

  final OxHomeApp app;
  final OxAppProviders providers;

  @override
  State<OxCompanionEditor> createState() => _OxCompanionEditorState();
}

class _OxCompanionEditorState extends State<OxCompanionEditor> {
  late final _svg = TextEditingController(
    text: widget.app.content.startsWith('image:') ? '' : widget.app.content,
  );
  late final _name = TextEditingController(text: widget.app.displayTitle);
  final _scroll = ScrollController();
  final _sourceField = GlobalKey();
  late String _agent, _content;
  String? _authorizedRecipient;
  var _advanced = false, _busy = false;
  String? _error;
  OxWallpaperPhoto? _photo;
  Completer<bool> _preview = Completer<bool>();

  void _refreshPreview() {
    if (!_preview.isCompleted) _preview.complete(false);
    _preview = Completer<bool>();
  }

  @override
  void initState() {
    super.initState();
    final providers = widget.providers;
    final agent = providers.activeAgentById(widget.app.linkedAgentId);
    _agent = agent != null && !providers.agentUsesHarness(agent)
        ? agent.id
        : '';
    _content = widget.app.content;
    final provider = agent == null ? null : providers.companionProvider(agent);
    if (provider != null && widget.app.deliverToAgent) {
      final recipient = providers.companionRecipient(provider);
      if (widget.app.petProvider.isEmpty ||
          widget.app.petProvider == recipient) {
        _authorizedRecipient = recipient;
      }
    }
  }

  @override
  void dispose() {
    if (!_preview.isCompleted) _preview.complete(false);
    _svg.dispose();
    _name.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draft = await OxWallpaperPhoto.pick(OxFilePickerService());
      if (mounted &&
          draft != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        setState(() {
          _refreshPreview();
          _photo = draft;
          _svg.clear();
          _content = '';
          _advanced = false;
        });
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message.toString());
    } on FileSystemException {
      if (mounted) setState(() => _error = '无法读取所选图片。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final draft = _photo;
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 64) {
      setState(() => _error = '请填写 1 到 64 个字符的名称。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final providers = widget.providers;
    final store = providers.homeAppsStore;
    OxHomeApp? current() =>
        store.apps.where((a) => a.id == widget.app.id).firstOrNull;
    final content = _content;
    final original = widget.app;
    final artChanged = draft != null || content != original.content;

    bool publish(String next) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
      final live = current();
      if (live == null || (artChanged && live.content != original.content)) {
        throw const FormatException('形象已更新，请重新打开设置。');
      }
      if (live.linkedAgentId != original.linkedAgentId ||
          live.deliverToAgent != original.deliverToAgent ||
          live.petProvider != original.petProvider) {
        throw const FormatException('互动接收者已更新，请重新打开设置。');
      }
      final selected = providers.activeAgentById(_agent);
      if (_agent.isNotEmpty &&
          (selected == null || providers.agentUsesHarness(selected))) {
        throw const FormatException('这个 Agent 已不可用，请重新选择。');
      }
      final provider = selected == null
          ? null
          : providers.companionProvider(selected);
      final recipient = provider == null
          ? ''
          : providers.companionRecipient(provider);
      if (_authorizedRecipient != null && _authorizedRecipient != recipient) {
        throw const FormatException('服务商已更新，请重新开启发送互动。');
      }
      store.updateApp(
        live.copyWith(
          title: name == original.displayTitle ? live.title : name,
          content: artChanged ? next : live.content,
          regions: artChanged ? const [] : live.regions,
          portraitVersion: artChanged && next != live.content
              ? live.portraitVersion + 1
              : live.portraitVersion,
          linkedAgentId: _agent,
          petProvider: recipient,
          deliverToAgent: _authorizedRecipient != null,
        ),
      );
      providers.persistNow();
      return true;
    }

    try {
      var repairedFile = false;
      if (artChanged && draft == null && content.isNotEmpty) {
        OxCompanionArt.validate(content);
      }
      if (artChanged &&
          (draft != null || content.isNotEmpty) &&
          !OxCompanionArt.templates.containsValue(content) &&
          !await _preview.future) {
        throw const FormatException('形象中没有可显示的画面，请更换图片或修改 SVG。');
      }
      if (draft == null) {
        if (!publish(content)) return;
      } else {
        final applied = await draft.apply(
          providers.persistence?.filePath,
          () =>
              mounted &&
              ModalRoute.of(context)?.isCurrent == true &&
              current() != null,
          (path) => publish('image:$path'),
          companion: true,
        );
        if (applied == null) return;
        repairedFile = original.content == 'image:$applied';
      }
      if (mounted) Navigator.of(context).pop(repairedFile);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message.toString());
    } on FileSystemException {
      if (mounted) setState(() => _error = '无法保存形象，请检查存储空间。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _use(String svg) => setState(() {
    if (_content != svg || _photo != null) _refreshPreview();
    _photo = null;
    _content = svg;
    _svg.text = svg;
    _advanced = false;
    _error = null;
  });

  void _showSource() {
    setState(() => _advanced = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _sourceField.currentContext;
      if (field != null) unawaited(Scrollable.ensureVisible(field));
    });
  }

  Widget _template(BuildContext context, String name, String svg) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final selected = _content == svg && _photo == null;
    final choose = _busy ? null : () => _use(svg);
    return Semantics(
      label: name,
      button: true,
      enabled: choose != null,
      selected: selected,
      onTap: choose,
      child: OxKeyboardAction(
        onActivate: choose,
        child: ExcludeSemantics(
          child: OxPressScale(
            onTap: choose,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected ? c.surfaceTinted : c.surfaceElevated,
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(
                  color: selected ? c.brandPrimary : c.borderDefault,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Stack(
                alignment: Alignment.topRight,
                children: [
                  Padding(
                    padding: EdgeInsets.all(t.spacing.xs),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 46,
                          width: double.infinity,
                          child: Center(
                            child: OxCompanionPortrait(
                              content: svg,
                              rasterSide: 128,
                            ),
                          ),
                        ),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: selected
                              ? t.typography.label.copyWith(color: c.accentInk)
                              : t.typography.label,
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Padding(
                      padding: EdgeInsets.all(t.spacing.xs),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 15,
                        color: c.accentInk,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _artEditor(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final hasImage = _photo != null || _content.startsWith('image:');
    final hasArt = _content.isNotEmpty || _photo != null;
    final preview = _preview;
    final size = MediaQuery.sizeOf(context);
    final bodySize = MediaQuery.textScalerOf(context)
        .scale(t.typography.body.fontSize ?? 15);
    final compactPreview =
        size.width < 430 && (size.height < 760 || bodySize >= 18);
    final showPreview =
        hasArt &&
        (!compactPreview || !OxCompanionArt.templates.containsValue(_content));
    final photoActions = Wrap(
      spacing: t.spacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OxButton(
          label: hasImage ? '更换图片' : '选择图片',
          icon: Icons.image_outlined,
          tone: OxButtonTone.secondary,
          size: OxButtonSize.compact,
          onPressed: _busy ? null : _pick,
        ),
        if (hasArt)
          OxIconButton(
            icon: Icons.delete_outline_rounded,
            semanticLabel: '清除形象',
            tooltip: '清除形象',
            onPressed: _busy ? null : () => _use(''),
          ),
      ],
    );
    final artPreview = ClipRRect(
      borderRadius: t.radius.controlBorderRadius,
      child: CustomPaint(
        painter: _OxTransparencyGrid(c.surfaceElevated, c.borderDefault),
        child: SizedBox(
          height: compactPreview ? 72 : 116,
          child: Center(
            child: OxCompanionPortrait(
              content: _content,
              imageBytes: _photo?.bytes,
              rasterSide: 384,
              onAvailabilityChanged: (available) {
                if (!preview.isCompleted) preview.complete(available);
              },
              missingLabel: hasImage ? '重新选择图片' : '修改 SVG 源码',
              onMissing: _busy || compactPreview
                  ? null
                  : (hasImage ? _pick : _showSource),
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showPreview) ...[
          if (compactPreview)
            Row(
              children: [
                SizedBox(width: 72, child: artPreview),
                SizedBox(width: t.spacing.sm),
                Expanded(child: photoActions),
              ],
            )
          else
            artPreview,
          SizedBox(height: t.spacing.sm),
        ],
        Row(
          children: [
            for (final MapEntry(key: name, value: svg)
                in OxCompanionArt.templates.entries)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: t.spacing.xs / 2),
                  child: _template(context, name, svg),
                ),
              ),
          ],
        ),
        if (!showPreview || !compactPreview) ...[
          SizedBox(height: t.spacing.xs),
          photoActions,
        ],
      ],
    );
  }

  Widget _recipientEditor(BuildContext context) {
    final t = OxThemeScope.of(context);
    final providers = widget.providers;
    final selected = providers.activeAgentById(_agent);
    final provider = selected == null
        ? null
        : providers.companionProvider(selected);
    final recipient = provider == null
        ? null
        : providers.companionRecipient(provider);
    final sending = recipient != null && recipient == _authorizedRecipient;
    final agents = providers.agents.where(
      (a) => !providers.agentUsesHarness(a),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('互动接收者', style: t.typography.label),
        SizedBox(height: t.spacing.xs),
        OxChoiceChipGroup<String>(
          scrollable: false,
          compact: true,
          items: [
            const OxSegmentItem(value: '', label: '仅本机'),
            for (final agent in agents)
              OxSegmentItem(value: agent.id, label: agent.name),
          ],
          selectedValue: _agent,
          onChanged: (value) {
            if (_busy || value == _agent) return;
            setState(() {
              _agent = value;
              _authorizedRecipient = null;
              _error = null;
            });
          },
        ),
        if (selected != null)
          OxListTile(
            title: '发送互动',
            subtitle: provider == null
                ? '请为 ${selected.name} 配置 API 服务商。'
                : sending
                ? '新互动将通过 ${provider.name} 发送给 ${selected.name}。'
                : '已关闭。开启后，新互动将通过 ${provider.name} 发送给 ${selected.name}。',
            horizontalPadding: 0,
            subtitleMaxLines: null,
            showDivider: false,
            trailing: OxSwitch(
              value: sending,
              semanticLabel: '发送互动',
              onChanged: _busy || recipient == null
                  ? null
                  : (enable) => setState(() {
                      _authorizedRecipient = enable ? recipient : null;
                      _error = null;
                    }),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              physics: const ClampingScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(bottom: t.spacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _artEditor(context),
                  SizedBox(height: t.spacing.md),
                  OxTextField(label: '名称', controller: _name, enabled: !_busy),
                  SizedBox(height: t.spacing.md),
                  _recipientEditor(context),
                  SizedBox(height: t.spacing.sm),
                  OxListTile(
                    title: 'SVG 源码',
                    horizontalPadding: 0,
                    showDivider: false,
                    trailing: Icon(
                      _advanced ? Icons.expand_less : Icons.expand_more,
                    ),
                    onTap: _busy
                        ? null
                        : () => setState(() => _advanced = !_advanced),
                  ),
                  if (_advanced)
                    OxTextField(
                      key: _sourceField,
                      controller: _svg,
                      label: '矢量图形',
                      enabled: !_busy,
                      mono: true,
                      maxLines: 4,
                      onChanged: (value) => setState(() {
                        if (_content != value.trim() || _photo != null) {
                          _refreshPreview();
                        }
                        _content = value.trim();
                        _photo = null;
                        _error = null;
                      }),
                    ),
                ],
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.colors.borderDefault)),
          ),
          child: Padding(
            padding: EdgeInsets.only(top: t.spacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error case final error?)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.spacing.sm),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: t.typography.bodyMuted.copyWith(
                          color: t.colors.danger,
                        ),
                      ),
                    ),
                  ),
                OxButton(
                  label: '保存',
                  expanded: true,
                  onPressed: _busy ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OxTransparencyGrid extends CustomPainter {
  const _OxTransparencyGrid(this.base, this.line);

  final Color base, line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final shade = Paint()..color = Color.lerp(base, line, .27)!;
    const tile = 12.0;
    for (int y = 0; y * tile < size.height; y++) {
      for (int x = y % 2; x * tile < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * tile, y * tile, tile, tile), shade);
      }
    }
  }

  @override
  bool shouldRepaint(_OxTransparencyGrid oldDelegate) =>
      base != oldDelegate.base || line != oldDelegate.line;
}
