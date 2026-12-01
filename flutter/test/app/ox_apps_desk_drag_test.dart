import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/main.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

void main() {
  Future<void> openDesk(WidgetTester tester, OxAppProviders providers) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(OxApp(router: router, providers: providers));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OrionekoX'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.byType(OxV4AppsDeskPage), findsOneWidget);
  }

  Finder tile(String id) => find.byWidgetPredicate(
    (widget) => widget is LongPressDraggable<String> && widget.data == id,
  );

  List<String> order(OxAppProviders providers) =>
      providers.homeAppsStore.apps.map((app) => app.id).toList();

  testWidgets('更换壁纸保留应用页日期行的两端对齐', (tester) async {
    final providers = OxAppProviders();
    await openDesk(tester, providers);
    final add = find.bySemanticsLabel('添加桌面应用');
    final initial = tester.getRect(add);
    final image = File('test/fixtures/avatars/orientation-6.jpg').absolute;
    expect(image.existsSync(), isTrue);

    providers.setWallpaperScope('all');
    providers.updateCustomWallpaperPath(image.path);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(tester.getRect(add), initial);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('编辑时可从保存左侧添加应用，取消回滚，保存后持久化', (tester) async {
    final providers = OxAppProviders();
    await openDesk(tester, providers);
    await tester.tap(find.text('添加常用应用'));
    await tester.pumpAndSettle();
    final store = providers.homeAppsStore;
    expect(
      store.apps.singleWhere((app) => app.type == OxHomeAppType.countdown).targetDays,
      0,
    );
    final count = store.apps.length;
    final add = find.bySemanticsLabel('添加桌面应用');
    final save = find.bySemanticsLabel('保存应用布局');

    Future<void> addWeather() async {
      await tester.tap(find.bySemanticsLabel('编辑桌面应用'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(add).dx, lessThan(tester.getCenter(save).dx));
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 天气'));
      await tester.pumpAndSettle();
      expect(store.apps.last.type, OxHomeAppType.weather);
      expect(store.toJson()['apps'], hasLength(count));
    }

    await addWeather();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.apps, hasLength(count));

    await addWeather();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(store.isEditing, isFalse);
    expect(store.toJson()['apps'], hasLength(count + 1));
  });

  testWidgets('应用入口长按拖动保持锚点，混合尺寸预览只在有效松手后排列', (tester) async {
    final providers = OxAppProviders();
    await openDesk(tester, providers);
    await tester.tap(find.text('添加常用应用'));
    await tester.pumpAndSettle();
    final before = order(providers);
    final [calendar, countdown, todo, note] = before;
    final source = tester.getRect(tile(countdown));
    final avatar = find.byKey(ValueKey<String>('desk_drag_avatar_$countdown'));
    final anchor = source.topLeft + const Offset(34, 28);
    final gesture = await tester.startGesture(anchor);
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump();

    expect(providers.homeAppsStore.isEditing, isTrue);
    expect(tester.getRect(avatar), source);
    final adjacent = tester.getCenter(tile(todo));
    await gesture.moveTo(adjacent);
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getRect(tile(countdown)).left, source.left);
    expect(tester.getTopLeft(avatar), source.topLeft + adjacent - anchor);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getRect(tile(countdown)).left, greaterThan(source.left));

    // 卡片重新排位后，指尖在同一小范围内移动不会再次换位。
    final adjacentSlot = tester.getRect(tile(countdown));
    await gesture.moveBy(const Offset(3, 1));
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(tile(countdown)), adjacentSlot);

    await gesture.moveTo(tester.getCenter(tile(note)));
    await tester.pump(const Duration(milliseconds: 90));
    expect(
      tester.getRect(tile(countdown)).top,
      greaterThan(tester.getRect(tile(note)).bottom),
    );
    expect(order(providers), before);

    await gesture.moveTo(Offset(-8, adjacent.dy));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(avatar, findsNothing);
    expect(order(providers), before);
    expect(tester.getRect(tile(countdown)).left, source.left);

    final retry = await tester.startGesture(tester.getCenter(tile(note)));
    await tester.pump(const Duration(milliseconds: 140));
    await retry.moveTo(tester.getCenter(tile(calendar)));
    await tester.pump(const Duration(milliseconds: 90));
    await retry.up();
    await tester.pumpAndSettle();
    expect(order(providers), [note, calendar, countdown, todo]);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(providers.homeAppsStore.isEditing, isFalse);
    expect(order(providers), before);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('单张半宽便笺的辅助操作边界与实际触摸区域一致', (tester) async {
    final providers = OxAppProviders();
    providers.homeAppsStore.add(
      OxHomeApp(
        id: 'one-note',
        type: OxHomeAppType.note,
        title: '书目便笺',
        content: '下周阅读',
        span: 1,
      ),
    );
    await openDesk(tester, providers);
    final tileBounds = tester.getRect(tile('one-note'));
    final node = tester.getSemantics(find.text('书目便笺'));
    expect(node.rect.width, closeTo(tileBounds.width, 1));
    expect(node.rect.height, closeTo(tileBounds.height, 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mode in [OxBackdropMode.blur, OxBackdropMode.opaque]) {
    testWidgets('同一便笺拖过不同底色遵循 ${mode.name} 材质', (tester) async {
      tester.view.physicalSize = const Size(640, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      const id = 'desk-note';
      providers.homeAppsStore.add(
        OxHomeApp(id: id, type: OxHomeAppType.note, title: '便笺', content: '春'),
      );
      final window = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: window,
          child: MaterialApp(
            home: Material(
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: Row(
                      children: [
                        Expanded(
                          child: ColoredBox(
                            color: Color(0xFFB01C14),
                            child: SizedBox.expand(),
                          ),
                        ),
                        Expanded(
                          child: ColoredBox(
                            color: Color(0xFF1656CE),
                            child: SizedBox.expand(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  OxGlassScope(
                    mode: mode,
                    child: OxV4AppsDeskPage(providers: providers),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final origin = tester.getCenter(tile(id));
      final gesture = await tester.startGesture(origin);
      await tester.pump(const Duration(milliseconds: 520));
      await tester.pump();
      final avatar = find.byKey(const ValueKey('desk_drag_avatar_desk-note'));
      Future<Color> sample(Offset pointer, {bool below = false}) async {
        await gesture.moveTo(pointer);
        await tester.pump(const Duration(milliseconds: 200));
        final rect = tester.getRect(avatar);
        final point = below
            ? rect.bottomCenter + const Offset(0, 2)
            : rect.center + const Offset(14, 15);
        final boundary =
            window.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final index =
                (point.dy.round() * image.width + point.dx.round()) * 4;
            return Color.fromARGB(
              255,
              data.getUint8(index),
              data.getUint8(index + 1),
              data.getUint8(index + 2),
            );
          } finally {
            image.dispose();
          }
        }))!;
      }

      final left = await sample(const Offset(160, 472));
      final right = await sample(const Offset(480, 472));
      final contact = await sample(const Offset(480, 472), below: true);
      expect(contact.b, lessThan(0xce / 255 - 0.012));
      if (mode == OxBackdropMode.opaque) {
        expect(left, right);
        expect(
          find.descendant(of: avatar, matching: find.byType(BackdropFilter)),
          findsNothing,
        );
      } else {
        expect(left.r - right.r, greaterThan(0.12));
        expect(right.b - left.b, greaterThan(0.12));
        expect(
          find.descendant(of: avatar, matching: find.byType(BackdropFilter)),
          findsOneWidget,
        );
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(avatar, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('减少动态效果时仍能在边缘滚动和取消拖动，保存顺序可恢复', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox_desk_drag_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final persistence = OxPersistenceService(
      filePath: '${dir.path}/state.json',
    );
    final providers = OxAppProviders(persistence: persistence);
    providers.updateMotion(
      const OxMotionConfig(reduceMotion: true, hapticsEnabled: false),
    );
    for (var i = 0; i < 12; i++) {
      providers.homeAppsStore.add(
        OxHomeApp(
          id: 'desk-test-$i',
          type: OxHomeAppType.note,
          title: '便笺 $i',
          content: '本地便笺内容 $i',
          span: i.isEven ? 2 : 1,
        ),
      );
    }
    final before = order(providers);
    await openDesk(tester, providers);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();

    final source = tile(before.first);
    final avatar = find.byKey(
      ValueKey<String>('desk_drag_avatar_${before.first}'),
    );
    final drag = await tester.startGesture(tester.getCenter(source));
    await tester.pump(const Duration(milliseconds: 140));
    await tester.pump();
    final liftWithinCard = find.descendant(
      of: avatar,
      matching: find.byType(TweenAnimationBuilder<double>),
    );
    expect(
      tester
          .widget<TweenAnimationBuilder<double>>(liftWithinCard.first)
          .duration,
      Duration.zero,
    );

    final scrollable = find
        .descendant(
          of: find.byType(OxV4AppsDeskPage),
          matching: find.byType(Scrollable),
        )
        .first;
    final viewport = tester.getRect(scrollable);
    await drag.moveTo(Offset(viewport.center.dx - 80, viewport.bottom - 8));
    for (var frame = 0; frame < 32; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final scroll = tester.state<ScrollableState>(scrollable).position;
    expect(scroll.pixels, greaterThan(80));
    expect(order(providers), before);
    await drag.cancel();
    await tester.pumpAndSettle();
    final stoppedAt = scroll.pixels;
    await tester.pump(const Duration(milliseconds: 200));
    expect(scroll.pixels, stoppedAt);
    expect(avatar, findsNothing);
    expect(order(providers), before);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    final reordered = await tester.startGesture(tester.getCenter(source));
    await tester.pump(const Duration(milliseconds: 140));
    await reordered.moveTo(tester.getCenter(tile(before[1])));
    await tester.pump(const Duration(milliseconds: 90));
    await reordered.up();
    await tester.pumpAndSettle();
    final changed = [before[1], before[0], ...before.skip(2)];
    expect(order(providers), changed);

    providers.persistNow();
    await tester.runAsync(() => providers.flushPersistence(throwOnError: true));
    final restored = OxAppProviders(
      persistence: OxPersistenceService(filePath: persistence.filePath),
    );
    addTearDown(restored.dispose);
    restored.restoreFromDisk();
    expect(order(restored), before);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => providers.flushPersistence(throwOnError: true));
    restored.restoreFromDisk();
    expect(order(restored), changed);
    expect(providers.homeAppsStore.isEditing, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
