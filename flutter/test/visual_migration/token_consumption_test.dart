import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';

/// 设计令牌必须真的被消费，不能只是定义。
///
/// 背景：`OxComponentTokens.buttonMinHeight` 曾定义为 48 却没人用，
/// `ox_button.dart` 硬编码 44/40，实测触控高度低于 Android Material 标准。
/// 这类「令牌定义了但没人消费」的问题不会让编译失败，也不会让任何测试变红，
/// 只能靠扫描发现。
///
/// 本文件做两件事：
/// 1. 锁定已知的未消费令牌清单——新增死令牌会让测试失败，逼着做决定。
/// 2. 锁定已消费的关键令牌确实生效（不是只存在于定义里）。
void main() {
  /// 扫描 lib/ 下所有 dart 文件（排除令牌定义文件本身），
  /// 判断给定字段名是否以 `.field` 形式被引用。
  ///
  /// [prefix] 限定令牌类前缀（如 `radius`），避免同名令牌互相污染：
  /// `radius.md` 与 `spacing.md` 同名，不限定前缀时两者会互相冒充。
  Set<String> consumedFields(
    Iterable<String> candidates, {
    String? prefix,
  }) {
    final libDir = Directory('lib');
    final blob = StringBuffer();
    for (final f in libDir.listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('ox_tokens.dart')) continue; // 定义文件不算消费
      blob.write(f.readAsStringSync());
    }
    final text = blob.toString();
    return candidates.where((name) {
      final head = prefix == null
          ? r'\.'
          : r'\.' + RegExp.escape(prefix) + r'\.';
      final re = RegExp(head + RegExp.escape(name) + r'\b');
      return re.hasMatch(text);
    }).toSet();
  }

  group('令牌消费状态', () {
    test('间距令牌：已消费的必须保持被消费', () {
      // 这些是实际在用的间距令牌，回归时不能悄悄变成死定义。
      const inUse = <String>[
        'xxs', 'xs', 'sm', 'md', 'lg', 'xl',
        'pageHorizontal', 'cardPadding', 'sectionGap', 'topBarHeight',
      ];
      final consumed = consumedFields(inUse);
      expect(
        consumed,
        containsAll(inUse),
        reason: '以下间距令牌原本在用，现在没人引用了：'
            '${inUse.where((f) => !consumed.contains(f)).toList()}',
      );
    });

    test('已知未消费的间距令牌清单不变', () {
      // 这 7 个令牌有语义名和默认值，但 lib/ 里没有任何地方引用。
      // 它们不是 bug，是预留；但清单必须被显式记录，
      // 新增死令牌或悄悄启用都会让这条测试失败，逼着更新文档。
      // xxl 已由首页空态布局消费，不在未消费清单中。
      const knownDead = <String>[
        'xxxl', 'listItemGap', 'inline',
        'controlInner', 'fieldGroup', 'floatingInset', 'safeBottomBuffer',
      ];
      final consumed = consumedFields(knownDead, prefix: 'spacing');
      final stillDead = knownDead.where((f) => !consumed.contains(f)).toList();
      expect(
        stillDead,
        knownDead,
        reason: '间距令牌消费状态变了。'
            '新被启用：${knownDead.where((f) => consumed.contains(f)).toList()}。'
            '请同步更新本清单与令牌消费记录。',
      );
    });

    test('组件令牌 buttonMinHeight 必须被消费', () {
      // 校验控件最小高度消费设计令牌而非硬编码常量。
      final consumed = consumedFields(const ['buttonMinHeight']);
      expect(
        consumed,
        contains('buttonMinHeight'),
        reason: 'buttonMinHeight 令牌必须被 ox_button.dart 消费，'
            '不能退回硬编码。',
      );
    });

    test('组件令牌 rowMinHeight 必须被消费', () {
      final consumed = consumedFields(const ['rowMinHeight']);
      expect(consumed, contains('rowMinHeight'));
    });

    test('令牌值本身符合 Material 最小触控标准', () {
      final t = OxThemes.of(OxThemeVariant.paperInk).components;
      expect(t.buttonMinHeight, greaterThanOrEqualTo(48.0));
      expect(t.rowMinHeight, greaterThanOrEqualTo(48.0));
    });

    test('抽屉消费面板圆角令牌，其余预留圆角保持未消费', () {
      expect(consumedFields(const ['panel'], prefix: 'radius'), contains('panel'));
      const knownDead = <String>['xxl', 'capsule', 'pill', 'sheet'];
      final consumed = consumedFields(knownDead, prefix: 'radius');
      final stillDead = knownDead.where((f) => !consumed.contains(f)).toList();
      expect(
        stillDead,
        knownDead,
        reason: '圆角令牌消费状态变了：'
            '${knownDead.where((f) => consumed.contains(f)).toList()}。',
      );
    });

    test('动效令牌：pageEntranceMs 已被消费，其余未消费清单不变', () {
      expect(consumedFields(const ['pageEntranceMs']), contains('pageEntranceMs'));
      const knownDead = <String>[
        'saveFeedbackMs', 'errorMs', 'dismissMs',
      ];
      final consumed = consumedFields(knownDead);
      final stillDead = knownDead.where((f) => !consumed.contains(f)).toList();
      expect(
        stillDead,
        knownDead,
        reason: '动效令牌消费状态变了：'
            '${knownDead.where((f) => consumed.contains(f)).toList()}。',
      );
    });

    test('玻璃令牌：overlayScrimOpacity 已被消费，其余未消费清单不变', () {
      expect(
        consumedFields(const ['overlayScrimOpacity']),
        contains('overlayScrimOpacity'),
      );
      const knownDead = <String>['defaultBackgroundIntensity'];
      final consumed = consumedFields(knownDead);
      final stillDead = knownDead.where((f) => !consumed.contains(f)).toList();
      expect(
        stillDead,
        knownDead,
        reason: '玻璃令牌消费状态变了：'
            '${knownDead.where((f) => consumed.contains(f)).toList()}。',
      );
    });

    test('组件令牌：borderThin 与 borderFocus 已被消费，其余未消费清单不变', () {
      expect(
        consumedFields(const ['borderThin', 'borderFocus']),
        containsAll(const ['borderThin', 'borderFocus']),
      );
      const knownDead = <String>[
        'iconLg', 'floatingElevation',
      ];
      final consumed = consumedFields(knownDead);
      final stillDead = knownDead.where((f) => !consumed.contains(f)).toList();
      expect(
        stillDead,
        knownDead,
        reason: '组件令牌消费状态变了：'
            '${knownDead.where((f) => consumed.contains(f)).toList()}。',
      );
    });

    test('颜色令牌：actionSurface 与新增语义颜色令牌已被消费', () {
      const activeColors = <String>[
        'actionSurface',
        'surfaceOverlay',
        'surfaceTinted',
        'surfaceMuted',
        'borderSubtle',
        'accentInk',
        'controlTrack',
        'controlThumb',
        'rimHighlight',
        'shadowColor',
        'railSurface',
        'railDivider',
      ];
      final consumed = consumedFields(activeColors);
      expect(
        consumed,
        containsAll(activeColors),
        reason: '以下颜色语义令牌未被消费：'
            '${activeColors.where((f) => !consumed.contains(f)).toList()}',
      );
    });

    test('cardShadows 通过 resolvedCardShadows 被 OxCard 消费', () {
      final consumed = consumedFields(const ['resolvedCardShadows']);
      expect(consumed, contains('resolvedCardShadows'));
    });
  });

  longTaskWiringTests();
}

/// 附：`OxLongTaskService` 的接线状态。
///
/// 它实现了完整的长任务能力（幂等触发、检查点、时区重算、静默降级、
/// 快照导出恢复），测试覆盖 4 项，但 `lib/` 内零引用——没有页面、
/// 状态层或服务调用它，也未注册到 OxAppProviders。
///
/// 长任务能力已完整实现，但产品里还没有入口，接它需要产品决策。
/// 这组测试锁定当前状态，让变化可见。
void longTaskWiringTests() {
  group('OxLongTaskService 接线状态', () {
    test('服务文件存在且能力完整', () {
      final f = File('lib/core/services/ox_long_task_service.dart');
      expect(f.existsSync(), isTrue);
      final src = f.readAsStringSync();
      for (final m in const [
        'triggerTask',
        'getCheckpoint',
        'completeStep',
        'updateEnvironment',
        'flushPendingReminders',
        'recalculateForTimezone',
        'exportSnapshotJson',
        'restoreFromSnapshotJson',
      ]) {
        expect(src.contains(m), isTrue, reason: '缺少方法 $m');
      }
    });

    test('产品代码仍未引用（已知）', () {
      final libDir = Directory('lib');
      final hits = <String>[];
      for (final f in libDir.listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path.endsWith('ox_long_task_service.dart')) continue;
        final src = f.readAsStringSync();
        // 类名引用、import 路径、或 longTask 命名都算接线。
        if (src.contains('OxLongTaskService') ||
            src.contains('ox_long_task_service') ||
            src.contains('longTask')) {
          hits.add(f.path);
        }
      }
      expect(
        hits,
        isEmpty,
        reason: 'OxLongTaskService 开始被产品代码引用了（$hits）。'
            '请同步更新接线状态记录。',
      );
    });

    test('未注册到 OxAppProviders（已知）', () {
      final src = File('lib/app/ox_providers.dart').readAsStringSync();
      expect(
        src.contains('OxLongTaskService') || src.contains('longTask'),
        isFalse,
        reason: '长任务服务已注册到全局状态，请更新接线状态记录。',
      );
    });
  });
}
