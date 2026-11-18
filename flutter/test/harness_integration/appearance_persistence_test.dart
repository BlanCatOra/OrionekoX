import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  late Directory dir;
  late String statePath;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('appearance_');
    statePath = '${dir.path}/state.json';
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  OxAppProviders build() => OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );

  /// 写入后重启并回读，返回新实例。
  OxAppProviders reopen(OxAppProviders first) {
    first.dispose();
    final second = build();
    addTearDown(second.dispose);
    second.restoreFromDisk();
    return second;
  }

  test('语义标签增强写入并回读', () {
    final p1 = build();
    expect(p1.semanticLabels, isFalse);
    p1.updateSemanticLabels(true);
    expect(reopen(p1).semanticLabels, isTrue);
  });

  test('壁纸预设写入并回读', () {
    final p1 = build();
    expect(p1.wallpaperPreset, 'warmPaper');
    p1.updateWallpaperPreset('宣纸纹理');
    expect(reopen(p1).wallpaperPreset, '宣纸纹理');
  });

  test('空预设被忽略，不覆盖已有值', () {
    final p = build();
    addTearDown(p.dispose);
    p.updateWallpaperPreset('深空');
    p.updateWallpaperPreset('   ');
    expect(p.wallpaperPreset, '深空');
  });

  test('模糊半径夹紧到 0..40 并回读', () {
    final p1 = build();
    p1.updateWallpaperBlurRadius(99);
    expect(p1.wallpaperBlurRadius, 40.0);
    p1.updateWallpaperBlurRadius(-5);
    expect(p1.wallpaperBlurRadius, 0.0);
    p1.updateWallpaperBlurRadius(18);
    expect(reopen(p1).wallpaperBlurRadius, 18.0);
  });

  test('卡片圆角夹紧到 0..32 并回读', () {
    final p1 = build();
    expect(p1.cardRadius, 20.0);
    p1.updateCardRadius(100);
    expect(p1.cardRadius, 32.0);
    p1.updateCardRadius(8);
    expect(reopen(p1).cardRadius, 8.0);
  });

  test('非法字段值不破坏其他设置', () async {
    final p1 = build();
    p1.updateSemanticLabels(true);
    p1.updateCardRadius(10);
    p1.updateWallpaperPreset('深空');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    p1.dispose();

    final f = File(statePath);
    final raw = await f.readAsString();
    await f.writeAsString(
      raw
          .replaceAll('"cardRadius":10.0', '"cardRadius": "坏值"')
          .replaceAll('"semanticLabels":true', '"semanticLabels": 1'),
    );

    final p2 = build();
    addTearDown(p2.dispose);
    p2.restoreFromDisk();
    expect(p2.cardRadius, 20.0, reason: '非法值退回默认');
    expect(p2.semanticLabels, isFalse, reason: '非 bool 不采纳');
    expect(p2.wallpaperPreset, '深空', reason: '其他设置不受影响');
  });

  test('越界的历史值在回读时被夹紧', () async {
    final p1 = build();
    p1.updateCardRadius(8);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    p1.dispose();

    final f = File(statePath);
    final raw = await f.readAsString();
    await f.writeAsString(raw.replaceAll('"cardRadius":8.0', '"cardRadius": 999'));

    final p2 = build();
    addTearDown(p2.dispose);
    p2.restoreFromDisk();
    expect(p2.cardRadius, 32.0);
  });
}
