import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// 帧率与渲染耗时统计快照。
@immutable
class OxFrameTelemetrySnapshot {
  const OxFrameTelemetrySnapshot({
    required this.totalFrames,
    required this.jankFrames,
    required this.severeJankFrames,
    required this.uiP50Ms,
    required this.uiP90Ms,
    required this.uiP99Ms,
    required this.rasterP50Ms,
    required this.rasterP90Ms,
    required this.rasterP99Ms,
    required this.spanP90Ms,
    required this.spanMaxMs,
    this.refreshRateHz,
  });

  static const OxFrameTelemetrySnapshot empty = OxFrameTelemetrySnapshot(
    totalFrames: 0,
    jankFrames: 0,
    severeJankFrames: 0,
    uiP50Ms: 0,
    uiP90Ms: 0,
    uiP99Ms: 0,
    rasterP50Ms: 0,
    rasterP90Ms: 0,
    rasterP99Ms: 0,
    spanP90Ms: 0,
    spanMaxMs: 0,
  );

  final int totalFrames;
  final int jankFrames;
  final int severeJankFrames;
  final double uiP50Ms;
  final double uiP90Ms;
  final double uiP99Ms;
  final double rasterP50Ms;
  final double rasterP90Ms;
  final double rasterP99Ms;
  final double spanP90Ms;
  final double spanMaxMs;
  final double? refreshRateHz;

  double get jankRatio =>
      totalFrames <= 0 ? 0.0 : (jankFrames / totalFrames).clamp(0.0, 1.0);

  String get summaryLine {
    if (totalFrames == 0) {
      return '滑动页面后重新检测';
    }
    final jankPct = (jankRatio * 100).toStringAsFixed(1);
    final rate = refreshRateHz;
    final display = rate == null ? '' : '屏幕 ${rate.toStringAsFixed(0)} Hz · ';
    return '$display采样 $totalFrames 帧 · 超预算 $jankFrames ($jankPct% / 重度 $severeJankFrames) · '
        'UI P50/P90 ${uiP50Ms.toStringAsFixed(1)}/${uiP90Ms.toStringAsFixed(1)}ms · '
        'Raster P50/P90 ${rasterP50Ms.toStringAsFixed(1)}/${rasterP90Ms.toStringAsFixed(1)}ms · '
        'Span P90/Max ${spanP90Ms.toStringAsFixed(1)}/${spanMaxMs.toStringAsFixed(1)}ms';
  }
}

/// 基于 Flutter 引擎 [FrameTiming] 的零分配环形缓冲渲染遥测采集器。
class OxFrameTelemetry {
  OxFrameTelemetry._();

  static final OxFrameTelemetry instance = OxFrameTelemetry._();

  static const int _capacity = 360;
  final Int32List _uiUs = Int32List(_capacity);
  final Int32List _rasterUs = Int32List(_capacity);
  final Int32List _spanUs = Int32List(_capacity);
  final Uint8List _budgetLevel = Uint8List(_capacity);

  int _writeCursor = 0;
  int _sampleCount = 0;
  int _jankFrames = 0;
  int _severeJankFrames = 0;
  double? _refreshRateHz;
  bool _attached = false;

  void attach() {
    if (_attached) return;
    _attached = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void reset() {
    _writeCursor = 0;
    _sampleCount = 0;
    _jankFrames = 0;
    _severeJankFrames = 0;
    _refreshRateHz = null;
  }

  void _onTimings(List<FrameTiming> timings) {
    final rate = SchedulerBinding.instance.platformDispatcher.implicitView
        ?.display.refreshRate;
    _refreshRateHz = rate != null && rate.isFinite && rate > 0 ? rate : null;
    final budgetUs = (Duration.microsecondsPerSecond / (_refreshRateHz ?? 60.0))
        .round();
    for (final ft in timings) {
      final ui = ft.buildDuration.inMicroseconds;
      final raster = ft.rasterDuration.inMicroseconds;
      final span = ft.totalSpan.inMicroseconds;

      _uiUs[_writeCursor] = ui;
      _rasterUs[_writeCursor] = raster;
      _spanUs[_writeCursor] = span;
      if (_sampleCount == _capacity) {
        final previous = _budgetLevel[_writeCursor];
        if (previous > 0) _jankFrames--;
        if (previous == 2) _severeJankFrames--;
      } else {
        _sampleCount += 1;
      }

      // 构建和栅格可以流水线执行，以较慢的一段与同一时刻的刷新预算比较。
      final bottleneck = ui > raster ? ui : raster;
      final level = bottleneck > budgetUs * 2 ? 2 : (bottleneck > budgetUs ? 1 : 0);
      _budgetLevel[_writeCursor] = level;
      _writeCursor = (_writeCursor + 1) % _capacity;
      if (level > 0) _jankFrames++;
      if (level == 2) _severeJankFrames++;
    }
  }

  OxFrameTelemetrySnapshot snapshot() {
    final n = _sampleCount;
    if (n <= 0) return OxFrameTelemetrySnapshot.empty;

    final uiSorted = List<int>.generate(n, (i) => _uiUs[i])..sort();
    final rasterSorted = List<int>.generate(n, (i) => _rasterUs[i])..sort();
    final spanSorted = List<int>.generate(n, (i) => _spanUs[i])..sort();

    double pctMs(List<int> sorted, double q) {
      final idx = ((sorted.length - 1) * q).round().clamp(0, sorted.length - 1);
      return sorted[idx] / 1000.0;
    }

    return OxFrameTelemetrySnapshot(
      totalFrames: n,
      jankFrames: _jankFrames,
      severeJankFrames: _severeJankFrames,
      uiP50Ms: pctMs(uiSorted, 0.50),
      uiP90Ms: pctMs(uiSorted, 0.90),
      uiP99Ms: pctMs(uiSorted, 0.99),
      rasterP50Ms: pctMs(rasterSorted, 0.50),
      rasterP90Ms: pctMs(rasterSorted, 0.90),
      rasterP99Ms: pctMs(rasterSorted, 0.99),
      spanP90Ms: pctMs(spanSorted, 0.90),
      spanMaxMs: spanSorted.last / 1000.0,
      refreshRateHz: _refreshRateHz,
    );
  }
}
