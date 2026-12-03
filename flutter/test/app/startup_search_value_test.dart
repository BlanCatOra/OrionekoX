import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/main.dart';

const _title = '默认起始页';
const _query = '启动页';
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _search = find.byType(SearchPage);
final _field = find.descendant(
  of: _search,
  matching: find.byType(EditableText),
);
final _scopes = find.descendant(
  of: _search,
  matching: find.byType(OxChoiceChipGroup<SearchScope>),
);
final _settingsScope = find.descendant(of: _scopes, matching: find.text('设置'));
final _result = find
    .ancestor(
      of: find.descendant(
        of: _search,
        matching: find.text(_title, findRichText: true),
      ),
      matching: find.byType(InkWell),
    )
    .first;

class _Profile {
  _Profile(String root)
    : directory = Directory.systemTemp.createTempSync('ox-startup-result-') {
    addTearDown(() => directory.deleteSync(recursive: true));
    disk.saveSync({'onboardingCompleted': true, 'defaultStartupRoot': root});
  }

  final Directory directory;

  OxPersistenceService get disk =>
      OxPersistenceService(filePath: '${directory.path}/state.json');

  Future<({OxAppProviders app, OxRouter router})> launch(
    WidgetTester tester,
  ) async {
    final store = disk;
    final app = OxAppProviders(persistence: store);
    final router = OxRouter();
    addTearDown(app.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(persistence: store, providers: app, router: router),
    );
    await tester.pumpAndSettle();
    return (app: app, router: router);
  }
}

void _viewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 760);
  tester.platformDispatcher.textScaleFactorTestValue = 1.8;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  final visible = target.hitTestable();
  expect(visible, findsOneWidget);
  await tester.tap(visible);
  await tester.pumpAndSettle();
}

ScrollPosition _scopeScroll(WidgetTester tester) =>
    Scrollable.of(tester.element(_settingsScope)).position;

Future<void> _searchFromSettings(WidgetTester tester, OxRouter router) async {
  router.switchTab(OxMainTab.settings);
  await tester.pumpAndSettle();
  await _tap(tester, find.bySemanticsLabel('全局搜索'));
  expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
  final position = _scopeScroll(tester);
  position.jumpTo(position.maxScrollExtent);
  await tester.pumpAndSettle();
  await _tap(tester, _settingsScope);
  await tester.enterText(_field, _query);
  await tester.pumpAndSettle();
  expect(_result.hitTestable(), findsOneWidget);
}

Finder _option(String label) => find.byWidgetPredicate(
  (widget) => widget is OxListTile && widget.title == label,
);

Finder _valueIn(Finder row, String label) =>
    find.descendant(of: row, matching: find.text(label));

void _expectCurrentOption(String label) {
  expect(_valueIn(_option(label), '当前').hitTestable(), findsOneWidget);
}

Future<void> _close(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('设置搜索立即回显改后的启动页并保留查询、位置与取消结果', (tester) async {
    _viewport(tester);
    final profile = _Profile('chat');
    final (:app, :router) = await profile.launch(tester);
    expect(router.tab, OxMainTab.chat);
    await _searchFromSettings(tester, router);
    final entry = router.activeSubEntry;
    final search = tester.element(_search);
    final offset = _scopeScroll(tester).pixels;
    final top = tester.getTopLeft(_result).dy;
    final initialValue = _valueIn(
      _result,
      '对话',
    ).hitTestable().evaluate().isNotEmpty;

    await _tap(tester, _result);
    _expectCurrentOption('对话');
    await _tap(tester, _option('应用'));
    expect(router.activeSubEntry, same(entry));
    expect(tester.element(_search), same(search));
    expect(tester.widget<EditableText>(_field).controller.text, _query);
    expect(
      tester.widget<OxChoiceChipGroup<SearchScope>>(_scopes).selectedValue,
      SearchScope.settings,
    );
    expect(_scopeScroll(tester).pixels, closeTo(offset, 0.5));
    expect(tester.getTopLeft(_result).dy, closeTo(top, 0.5));
    expect(app.defaultStartupRoot, 'life');
    expect(profile.disk.loadSync()?['defaultStartupRoot'], 'life');
    final afterSave = _valueIn(
      _result,
      '应用',
    ).hitTestable().evaluate().isNotEmpty;

    await _tap(tester, _result);
    _expectCurrentOption('应用');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(entry));
    expect(tester.widget<EditableText>(_field).controller.text, _query);
    expect(app.defaultStartupRoot, 'life');
    expect(profile.disk.loadSync()?['defaultStartupRoot'], 'life');
    final afterCancel = _valueIn(
      _result,
      '应用',
    ).hitTestable().evaluate().isNotEmpty;

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.settings);
    expect(router.activeSubEntry, isNull);
    expect(_valueIn(_option(_title), '应用'), findsOneWidget);
    await _close(tester);

    final cold = await profile.launch(tester);
    expect(cold.app.defaultStartupRoot, 'life');
    expect(cold.router.tab, OxMainTab.life);
    expect(cold.router.activeSubEntry, isNull);
    expect(find.byType(OxV4AppsDeskPage).hitTestable(), findsOneWidget);
    debugPrint(
      '启动页搜索回显 对话=$initialValue 应用=$afterSave '
      '取消后=$afterCancel 冷开=${cold.router.tab.name}',
    );
    await _close(tester);
    expect(initialValue, isTrue, reason: '原结果应显示保存的起始页');
    expect(afterSave, isTrue, reason: '保存后原结果应显示应用');
    expect(afterCancel, isTrue, reason: '取消后原结果应继续显示应用');
  }, variant: _android);

  testWidgets('已选分类的搜索结果将整行留给标题，混合结果保留分类', (tester) async {
    _viewport(tester);
    final (:app, :router) = await _Profile('chat').launch(tester);
    await _searchFromSettings(tester, router);
    final badge = find.descendant(of: _result, matching: find.byType(OxBadge));
    final heading = find.descendant(of: _result, matching: find.text(_title, findRichText: true));
    final filtered = tester.getSize(heading).width;
    final filteredBadges = badge.evaluate().length;
    final strip = _scopeScroll(tester);
    strip.jumpTo(strip.minScrollExtent);
    await tester.pumpAndSettle();
    await _tap(tester, find.descendant(of: _scopes, matching: find.text('全部')));
    final all = tester.getSize(heading).width;
    expect(badge, findsOneWidget);
    expect(tester.widget<OxBadge>(badge).label, '设置');
    expect(app.defaultStartupRoot, 'chat');
    debugPrint('320dp / 1.8× 分类结果标题宽度 $filtered，混合结果 $all');
    expect(filteredBadges, 0);
    expect(filtered, greaterThan(all + 24));
    await _close(tester);
  }, variant: _android);

  testWidgets('窄屏大字完整回显旧启动页工作区，选择器和取消后的值一致', (tester) async {
    _viewport(tester);
    final profile = _Profile('workspace');
    final (:app, :router) = await profile.launch(tester);
    await _searchFromSettings(tester, router);
    final workspace = _valueIn(_result, '工作区');
    expect(workspace.hitTestable(), findsOneWidget);
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: workspace, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isFalse,
    );

    await _tap(tester, _result);
    _expectCurrentOption('工作区');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(workspace.hitTestable(), findsOneWidget);
    expect(app.defaultStartupRoot, 'workspace');
    expect(profile.disk.loadSync()?['defaultStartupRoot'], 'workspace');
    await _close(tester);
  }, variant: _android);
}
