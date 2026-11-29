import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

part 'ox_operit_input_menu.dart';

/// 同一轮复用已校验的安装包，每次回调在独立的脚本环境里运行。
class OxOperitPromptModule {
  OxOperitPromptModule(
    this.installed,
    this.archive,
    this.entry,
    this.source,
    this.environment,
  ) : isThinkingGuidance = OxOperitThinkingGuidanceSession.matchesMain(
        installed,
        entry,
        source,
      );
  final OxInstalledOperitPackage installed;
  final Uint8List archive;
  final String entry, source;
  final Map<String, String> environment;
  final bool isThinkingGuidance;
}

class OxOperitPromptCancellation {
  OxOperitLinuxTrial? _worker;
  void Function()? _cancelNative;
  bool _cancelled = false;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _worker?.cancel();
    _cancelNative?.call();
  }
}

class OxOperitPromptRunner {
  const OxOperitPromptRunner(this.store, {this._readAppLanguage})
    : _linuxWorker = OxOperitLinuxTrial.new;

  @visibleForTesting
  const OxOperitPromptRunner.forLinuxWorker(
    this.store,
    this._linuxWorker, {
    this._readAppLanguage,
  });
  final OxOperitPackageStore store;
  final OxOperitLinuxTrial Function() _linuxWorker;
  final String Function()? _readAppLanguage;
  static const _channel = MethodChannel('orionekox/operit_script');
  static int _nextRequestId = 0;

  String get languageTag => _resolveLanguageTag(_readAppLanguage?.call());

  static String _resolveLanguageTag(String? locale) {
    final configured = locale?.trim().replaceAll('_', '-');
    return configured == null ||
            configured.isEmpty ||
            configured == 'system' ||
            configured.length > 64
        ? PlatformDispatcher.instance.locale.toLanguageTag()
        : configured;
  }

  Future<List<OxOperitPromptHookId>> discover(
    OxInstalledOperitPackage installed, {
    bool prompt = true,
  }) async {
    final module = await open(installed);
    if (module == null) return const [];
    final language = languageTag;
    final hooks = <OxOperitPromptHookId>[];
    for (final family in OxOperitPromptFamily.values) {
      if (family.isPrompt != prompt) continue;
      final value = await _invoke(
        family.discoverMethod,
        module,
        const {},
        languageTag: language,
      );
      if (value is! List ||
          value.any((item) => item is! String || item.trim().isEmpty)) {
        throw const FormatException('工具包返回了无效的回调清单');
      }
      hooks.addAll([
        for (final id in value.cast<String>().toSet().toList()..sort())
          (family: family, id: id),
      ]);
    }
    return List.unmodifiable(hooks);
  }

  Future<OxOperitPromptModule?> open(OxInstalledOperitPackage installed) async {
    if (!installed.filename.toLowerCase().endsWith('.toolpkg')) return null;
    var current = store.currentInstallation(installed);
    if (current.needsIndexUpdate) {
      final indexed = await store.refreshIndex(
        current.key,
        current.sourceDigest,
      );
      if (indexed == null || indexed.needsIndexUpdate) {
        throw const FormatException('工具包清单尚未就绪');
      }
      current = store.currentInstallation(installed);
    }
    final bytes = await store.readExecutable(
      current,
      checkCurrent: () => store.currentInstallation(current),
    );
    final main = await OxOperitToolPackageReader().readMainScript(bytes);
    if (main == null) return null;
    final env = await store.environmentForRun(
      current,
      current.package.mainEnvironment,
      requireConfigured: false,
      use: defaultTargetPlatform == TargetPlatform.linux
          ? OxOperitEnvironmentUse.linuxChat
          : OxOperitEnvironmentUse.package,
    );
    final module = OxOperitPromptModule(
      current,
      bytes,
      main.entry,
      main.source,
      env,
    );
    ensureCurrent(module);
    return module;
  }

  void ensureCurrent(OxOperitPromptModule module) =>
      ensureInstallationCurrent(module.installed);

  void ensureInstallationCurrent(OxInstalledOperitPackage installed) {
    if (store.currentInstallation(installed).environmentRevision !=
        installed.environmentRevision) {
      throw const FormatException('工具包配置已更改，请重试');
    }
  }

  Future<Object?> run(
    OxOperitPromptModule module,
    Map<String, dynamic> event, {
    required OxOperitPromptFamily family,
    void Function()? checkCurrent,
    OxOperitPromptCancellation? cancellation,
    bool notification = false,
    bool planPrompt = false,
    bool? thinkingGuidanceEnabled,
    String? languageTag,
  }) => _invoke(
    notification ? 'runToolLifecycleNotification' : family.runMethod,
    module,
    event,
    checkCurrent: checkCurrent,
    cancellation: cancellation,
    planPrompt: planPrompt,
    thinkingGuidanceEnabled: thinkingGuidanceEnabled,
    languageTag: languageTag ?? this.languageTag,
  );

  Future<Object?> _invoke(
    String method,
    OxOperitPromptModule module,
    Map<String, dynamic> event, {
    void Function()? checkCurrent,
    OxOperitPromptCancellation? cancellation,
    bool planPrompt = false,
    bool? thinkingGuidanceEnabled,
    required String languageTag,
  }) async {
    void validate() {
      if (cancellation?.cancelled == true) {
        throw const FormatException('Operit 回调已取消。');
      }
      checkCurrent?.call();
      ensureCurrent(module);
    }

    validate();
    final environment = module.isThinkingGuidance && thinkingGuidanceEnabled != null
        ? {
            ...module.environment,
            OxOperitThinkingGuidanceSession.environmentKey: '$thinkingGuidanceEnabled',
          }
        : module.environment;
    if (defaultTargetPlatform == TargetPlatform.linux) {
      final reader = OxOperitToolPackageReader();
      final worker = _linuxWorker();
      cancellation?._worker = worker;
      try {
        final json = await worker.runHook(
          method: method,
          source: module.source,
          entry: module.entry,
          arguments: event,
          environment: environment,
          checkCurrent: validate,
          planPrompt: planPrompt,
          languageTag: languageTag,
          readModule: (name, remaining) async {
            final bytes = await reader.readLinuxTrialModule(
              module.archive,
              name,
              remaining,
            );
            validate();
            return bytes;
          },
        );
        validate();
        return jsonDecode(json);
      } finally {
        cancellation?._worker = null;
      }
    }
    final id = cancellation == null ? null : 'hook-${_nextRequestId++}';
    if (id != null) {
      cancellation!._cancelNative = () => unawaited(
        _channel
            .invokeMethod<void>('cancelHook', {'requestId': id})
            .catchError((Object _) {}),
      );
    }
    try {
      final json = await _channel.invokeMethod<String>(method, {
        'source': module.source,
        'entry': module.entry,
        'archive': module.archive,
        'environment': jsonEncode(environment),
        'arguments': jsonEncode(event),
        'requestId': ?id,
        if (planPrompt) 'planPrompt': true,
        'languageTag': languageTag,
      });
      validate();
      if (json == null) throw const FormatException('工具包没有返回结果');
      return jsonDecode(json);
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? '工具包运行失败');
    } on MissingPluginException {
      throw const FormatException('此设备缺少 Operit 运行环境');
    } finally {
      cancellation?._cancelNative = null;
    }
  }
}
