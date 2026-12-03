import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/character_card_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';

class PaperInkAgentEditPage extends StatefulWidget {
  const PaperInkAgentEditPage({
    super.key,
    this.initialName = '智能体',
    this.initialAvatar = '',
    this.initialRole = '',
    this.initialPrompt = '',
    this.initialModel = '',
    this.availableModels = const <String>[],
    this.providers,
    this.agent,
    this.agentId,
    this.create = false,
    this.archiveTarget,
    this.commitReplacement,
    this.onSave,
    this.onCancel,
  });

  final String initialName;
  final String initialAvatar;
  final String initialRole;
  final String initialPrompt;
  final String initialModel;
  final List<String> availableModels;
  final OxAppProviders? providers;
  final OxAgentSummary? agent;
  final String? agentId;
  final bool create;
  final OxAgentSummary? archiveTarget;
  final Future<bool?> Function(BuildContext, Future<bool> Function())?
  commitReplacement;
  final void Function(Map<String, dynamic> draft)? onSave;
  final VoidCallback? onCancel;

  @override
  State<PaperInkAgentEditPage> createState() => _PaperInkAgentEditPageState();
}

class _PaperInkAgentEditPageState extends State<PaperInkAgentEditPage> {
  late final OxAgentSummary? _original;
  late final TextEditingController _name;
  late OxAvatarChoice _avatar;
  late String _model;
  late String _providerId;
  bool _saving = false;
  String? _replacementError;

  OxAppProviders? get _app => widget.providers;
  String get _displayName => _name.text.trim().isEmpty
      ? (widget.create ? '新建 Agent' : _original?.name ?? 'Agent')
      : _name.text.trim();

  @override
  void initState() {
    super.initState();
    _original = widget.agent ?? _app?.activeAgentById(widget.agentId ?? '');
    _name = TextEditingController(
      text: _original?.name ?? (widget.create ? '' : widget.initialName),
    );
    _avatar = OxAvatarChoice(_original?.avatar ?? widget.initialAvatar);
    _model = _original?.model ?? widget.initialModel;
    _providerId = _original?.providerId ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<OxProviderConfig> get _configuredProviders {
    final app = _app;
    if (app == null) return const [];
    final visible = app.visibleProviders.toSet();
    final activeId = app.hasConfiguredProvider ? app.activeProvider?.id : null;
    return [
      for (final provider in app.providers)
        if (provider.isConfigured &&
            (visible.contains(provider) ||
                provider.id == _providerId ||
                provider.id == activeId))
          provider,
    ];
  }

  OxProviderConfig? get _provider {
    final app = _app;
    if (app == null) return null;
    if (_providerId.isEmpty) {
      return app.hasConfiguredProvider ? app.activeProvider : null;
    }
    return app.providers
        .where((provider) => provider.id == _providerId)
        .firstOrNull;
  }

  Map<String, String> _modelChoices(OxProviderConfig? provider) {
    final fallback = provider?.isConfigured == true
        ? provider!.selectedModel
        : '';
    return {
      '': fallback.isEmpty ? '跟随默认' : '跟随默认 · $fallback',
      if (_model.isNotEmpty) _model: _model,
      if (provider?.isConfigured == true)
        for (final id in provider!.models)
          if (id.trim().isNotEmpty) id: provider.modelCatalog[id]?.name ?? id,
      if (_app == null)
        for (final id in widget.availableModels)
          if (id.isNotEmpty) id: id,
    };
  }

  Future<void> _pickAvatar() async {
    final next = await OxAvatarPickerSheet.edit(
      context,
      title: '设置智能体头像',
      displayName: _displayName,
      current: _avatar,
      isAssistant: true,
    );
    if (next != null && mounted) setState(() => _avatar = next);
  }

  Future<void> _import(OxAppProviders app) async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      final imported = await importCharacterCard(context, app);
      if (imported && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final app = _app;
    final original = _original;
    final providerId = _providerId, model = _model, name = _displayName;
    final modelChanged =
        providerId != (original?.providerId ?? '') ||
        model != (original?.model ?? widget.initialModel);
    if (app != null &&
        modelChanged &&
        ((providerId.isNotEmpty && _provider?.isConfigured != true) ||
            (model.isNotEmpty && _provider?.models.contains(model) != true))) {
      OxToast.show(context, '模型目录已更新，请重新选择');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _replacementError = null;
    });
    try {
      Future<bool> commit() => _avatar.commit(app?.persistence?.filePath, (
        spec,
      ) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false) {
          return false;
        }
        if (original != null && app != null) {
          return app.saveAgentProfile(
            original,
            original.copyWith(
              name: name,
              avatar: spec,
              providerId: providerId,
              model: model,
            ),
          );
        }
        if (widget.create && app != null) {
          return app.createAgent(
            OxAgentSummary(
              id: 'ag_${DateTime.now().microsecondsSinceEpoch}',
              name: name,
              avatar: spec,
              providerId: providerId,
              model: model,
            ),
            archiveAfterCreation: widget.archiveTarget?.id,
          );
        }
        widget.onSave?.call({
          'name': name,
          'avatar': spec,
          'role': widget.initialRole,
          'prompt': original?.systemPrompt ?? widget.initialPrompt,
          'providerId': providerId,
          'model': model,
          'promptModules': original?.promptModules ?? const <OxPromptModule>[],
          'disabledTools': original?.disabledTools ?? const <String>{},
        });
        return true;
      });
      final replacement = widget.commitReplacement;
      final saved = replacement == null
          ? await commit()
          : await replacement(context, commit);
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          saved == null) {
        return;
      }
      if (!saved) {
        if (widget.archiveTarget != null) {
          _replacementError = '未能创建并归档，原 Agent 仍可使用。请重试。';
        } else {
          OxToast.show(context, 'Agent 未保存，请重试');
        }
      } else if (app != null && (original != null || widget.create)) {
        Navigator.of(context).pop();
      }
    } on FileSystemException {
      if (widget.archiveTarget != null) {
        _replacementError = '头像未保存，请检查存储空间后重试。';
      } else if (mounted) {
        OxToast.show(context, '头像未保存，请检查存储空间');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _page(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final app = _app;
    final original = _original;
    final harness = original?.usesHarness == true;
    final provider = _provider;
    final providers = _configuredProviders;
    final archive = widget.archiveTarget;
    final save = OxButton(
      label: widget.create ? (archive == null ? '创建 Agent' : '创建并归档') : '保存',
      tone: OxButtonTone.tintedCapsule,
      size: widget.create ? OxButtonSize.regular : OxButtonSize.compact,
      expanded: widget.create,
      onPressed: _saving ? null : _save,
    );
    return OxPageScaffold(
      title: widget.create ? '新建 Agent' : '编辑 Agent',
      onBack: widget.onCancel,
      trailing: widget.create ? null : save,
      bottom: !widget.create
          ? null
          : Padding(
              padding: EdgeInsets.fromLTRB(
                sp.pageHorizontal,
                sp.xs,
                sp.pageHorizontal,
                sp.sm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: sp.xs,
                children: [
                  if (_replacementError case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: t.typography.bodyMuted.copyWith(
                          color: t.colors.statusError,
                        ),
                      ),
                    ),
                  save,
                ],
              ),
            ),
      children: [
        if (archive != null) OxSectionHeader(title: '归档 ${archive.name}'),
        OxCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Stack(
                children: [
                  OxAvatar(
                    name: _displayName,
                    avatarSpec: _avatar.spec,
                    previewBytes: _avatar.png,
                    size: 52,
                    isAssistant: true,
                    semanticLabel: '更换头像',
                    onTap: _saving ? null : _pickAvatar,
                  ),
                  PositionedDirectional(
                    end: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.colors.surfaceElevated,
                          shape: BoxShape.circle,
                          border: Border.all(color: t.colors.borderDefault),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.edit_rounded,
                            size: 13,
                            color: t.colors.accentInk,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(width: sp.md),
              Expanded(
                child: OxTextField(
                  semanticLabel: '名称',
                  hint: 'Agent 名称',
                  textInputAction: TextInputAction.done,
                  controller: _name,
                  enabled: !_saving,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
        ),
        if (!harness) ...[
          OxSectionHeader(title: '对话模型', topPadding: sp.lg),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (providers.isNotEmpty || _providerId.isNotEmpty) ...[
                  OxSelectField(
                    label: 'Provider',
                    value: _providerId,
                    options: {
                      '': '跟随默认',
                      if (_providerId.isNotEmpty &&
                          !providers.any((p) => p.id == _providerId))
                        _providerId: provider?.name ?? '已移除的 Provider',
                      for (final service in providers) service.id: service.name,
                    },
                    onChanged: _saving
                        ? null
                        : (next) => setState(() {
                            _providerId = next;
                            _model = '';
                          }),
                  ),
                  SizedBox(height: sp.md),
                ],
                OxSelectField(
                  label: '默认模型',
                  value: _model,
                  options: _modelChoices(provider),
                  searchHint:
                      (provider?.models.length ??
                              widget.availableModels.length) >
                          5
                      ? '搜索模型'
                      : null,
                  showIdentifiers: true,
                  emptyLabel: '没有匹配的模型',
                  onChanged: _saving
                      ? null
                      : (next) {
                          if (app != null &&
                              next.isNotEmpty &&
                              (_provider?.id != provider?.id ||
                                  _provider?.models.contains(next) != true)) {
                            OxToast.show(context, '模型目录已更新，请重新选择');
                            return;
                          }
                          setState(() {
                            _model = next;
                            if (next.isNotEmpty && provider != null) {
                              _providerId = provider.id;
                            }
                          });
                        },
                ),
                if (app != null && providers.isEmpty) ...[
                  SizedBox(height: sp.xs),
                  OxListTile(
                    title: '配置 Provider',
                    horizontalPadding: 0,
                    showChevron: true,
                    showDivider: false,
                    onTap: _saving
                        ? null
                        : () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            oxPushPage<void>(
                              context,
                              ProvidersPage(providersState: app),
                            );
                          },
                  ),
                ],
              ],
            ),
          ),
        ],
        if (widget.create && archive == null && app != null) ...[
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '从角色卡导入',
              leading: const Icon(Icons.file_open_outlined, size: 19),
              showChevron: true,
              showDivider: false,
              onTap: _saving ? null : () => _import(app),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = _app;
    return app == null
        ? _page(context)
        : ListenableBuilder(
            listenable: app,
            builder: (context, _) => _page(context),
          );
  }
}
