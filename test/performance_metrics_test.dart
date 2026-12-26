import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import '../integration_test/perf_metrics.dart';

FrameSample _sample({
  int build = 1000,
  int raster = 1000,
  int total = 2000,
  int? vsyncStart,
}) => FrameSample(
  buildUs: build,
  rasterUs: raster,
  totalUs: total,
  vsyncStartUs: vsyncStart,
);

void main() {
  group('computeFrameMetrics', () {
    test('empty input yields sentinel percentiles and zero ratios', () {
      final metrics = computeFrameMetrics(const []);
      expect(metrics.frames, 0);
      expect(metrics.buildP50Us, -1);
      expect(metrics.totalP95Us, -1);
      expect(metrics.totalMaxUs, -1);
      expect(metrics.jankRatio, 0);
      expect(metrics.severeRatio, 0);
      expect(metrics.missedVsync, 0);
      expect(metrics.longFrames, 0);
      expect(metrics.toJson()['frames'], 0);
    });

    test('computes percentiles and max for build, raster and total', () {
      final metrics = computeFrameMetrics([
        for (final value in [100, 200, 300, 400, 500])
          _sample(build: value, raster: value * 2, total: value * 3),
      ], refreshRateHz: 60);
      expect(metrics.frames, 5);
      expect(metrics.buildP50Us, 300);
      expect(metrics.buildP90Us, 500);
      expect(metrics.buildP95Us, 500);
      expect(metrics.buildP99Us, 500);
      expect(metrics.buildMaxUs, 500);
      expect(metrics.rasterP50Us, 600);
      expect(metrics.rasterMaxUs, 1000);
      expect(metrics.totalP50Us, 900);
      expect(metrics.totalMaxUs, 1500);
      expect(metrics.jankFrames, 0);
      expect(metrics.longFrames, 0);
    });

    test('jank is build or raster strictly above the frame budget', () {
      const budget = 1000000 / 60;
      final atBudget = budget.floor();
      final metrics = computeFrameMetrics([
        _sample(build: atBudget, raster: atBudget, total: atBudget),
        _sample(build: atBudget + 1, raster: 1000, total: 2000),
        _sample(build: 1000, raster: atBudget + 1, total: 2000),
        _sample(build: 1000, raster: 1000, total: atBudget + 1),
      ], refreshRateHz: 60);
      expect(metrics.jankFrames, 2);
      expect(metrics.jankRatio, 0.5);
      expect(metrics.longFrames, 0);
    });

    test('refresh rate changes the budget', () {
      final samples = [_sample(build: 9000, raster: 1000, total: 10000)];
      final at60 = computeFrameMetrics(samples, refreshRateHz: 60);
      final at120 = computeFrameMetrics(samples, refreshRateHz: 120);
      expect(at60.jankFrames, 0);
      expect(at120.jankFrames, 1);
      expect(at120.budgetUs, closeTo(1000000 / 120, 0.001));
    });

    test('invalid refresh rate falls back to 60Hz budget', () {
      expect(frameBudgetUs(0), closeTo(1000000 / 60, 0.001));
      expect(frameBudgetUs(double.nan), closeTo(1000000 / 60, 0.001));
      final metrics = computeFrameMetrics([
        _sample(build: 1000, raster: 1000, total: 2000),
      ], refreshRateHz: 0);
      expect(metrics.refreshHz, 60);
      expect(metrics.budgetUs, closeTo(1000000 / 60, 0.001));
    });

    test('missed vsync counts dropped frames from intervals', () {
      const budget = 1000000 / 60;
      final interval = budget.round();
      final samples = <FrameSample>[
        _sample(vsyncStart: 1000000),
        _sample(vsyncStart: 1000000 + interval),
        _sample(vsyncStart: 1000000 + interval * 3),
        _sample(vsyncStart: 1000000 + interval * 4),
        _sample(vsyncStart: 1000000 + interval * 7),
      ];
      final metrics = computeFrameMetrics(samples, refreshRateHz: 60);
      expect(metrics.missedVsync, 3);
      expect(metrics.severeJankFrames, 2);
      expect(metrics.longFrames, 0);
      expect(metrics.jankFrames, 0);
      expect(metrics.severeRatio, 0.4);
    });

    test('missed vsync ignores missing or non-increasing timestamps', () {
      final metrics = computeFrameMetrics([
        _sample(vsyncStart: null),
        _sample(vsyncStart: 500000),
        _sample(vsyncStart: 500000),
        _sample(vsyncStart: 400000),
      ], refreshRateHz: 60);
      expect(metrics.missedVsync, 0);
      expect(metrics.severeJankFrames, 0);
    });

    test('long frames and severe jank keep totalSpan outliers', () {
      const budget = 1000000 / 60;
      final samples = [
        _sample(build: 1000, raster: 1000, total: 40000, vsyncStart: 1000000),
        _sample(
          build: 1000,
          raster: 1000,
          total: 40000,
          vsyncStart: 1000000 + budget.round() * 3,
        ),
      ];
      final metrics = computeFrameMetrics(samples, refreshRateHz: 60);
      expect(metrics.frames, 2);
      expect(metrics.longFrames, 2);
      expect(metrics.severeJankFrames, 2);
      expect(metrics.missedVsync, 2);
      expect(metrics.totalMaxUs, 40000);
    });

    test('frames over 500ms are retained and reported separately', () {
      final samples = [
        for (var i = 0; i < 4; i++) _sample(build: 1000 + i, total: 5000 + i),
        _sample(build: 500000, raster: 400000, total: 600000),
        _sample(build: 490000, raster: 490000, total: 500000),
      ];
      final metrics = computeFrameMetrics(samples, refreshRateHz: 60);
      expect(metrics.frames, 6);
      expect(metrics.over500MsFrames, 1);
      expect(metrics.totalMaxUs, 600000);
      expect(metrics.buildMaxUs, 500000);
      expect(metrics.rasterMaxUs, 490000);
      expect(metrics.longFrames, 2);
      expect(metrics.filteredFrames, 5);
      expect(metrics.totalP95Us, 600000);
      expect(metrics.totalP99Us, 600000);
      expect(metrics.totalP95Under500MsUs, 500000);
      expect(metrics.totalP50Under500MsUs, 5002);
      expect(metrics.buildP50Under500MsUs, 1002);
      expect(metrics.buildP95Under500MsUs, 490000);
      expect(metrics.rasterP50Under500MsUs, 1000);
      expect(metrics.rasterP95Under500MsUs, 490000);
    });

    test('json uses stable schema keys', () {
      final json = computeFrameMetrics([
        _sample(build: 1000, raster: 2000, total: 3000),
      ], refreshRateHz: 60).toJson();
      expect(json['frames'], 1);
      expect(json['build_p50_us'], 1000);
      expect(json['raster_p95_us'], 2000);
      expect(json['total_max_us'], 3000);
      expect(json['jank_frames'], 0);
      expect(json['severe_jank_frames'], 0);
      expect(json['missed_vsync'], 0);
      expect(json['long_frames'], 0);
      expect(json['over_500ms_frames'], 0);
      expect(json['jank_ratio'], 0.0);
    });
  });

  group('perf metadata', () {
    test('resolves a finite positive refresh rate', () {
      final rate = resolveRefreshRateHz();
      expect(rate.isFinite, isTrue);
      expect(rate, greaterThanOrEqualTo(1));
    });

    test('includes platform, refresh rate, build mode and timestamp', () {
      final metadata = perfRunMetadata(
        startedAt: '2026-01-02T03:04:05.000Z',
        refreshRateHz: 60,
      );
      expect(metadata['platform'], isNotEmpty);
      expect(metadata['device'], isNotEmpty);
      expect(metadata['refresh_hz'], 60.0);
      expect(metadata['build_mode'], isIn(['debug', 'profile', 'release']));
      expect(metadata['started_at'], '2026-01-02T03:04:05.000Z');
      expect(metadata['run'], greaterThanOrEqualTo(1));
    });
  });

  group('FrameTimingCollector', () {
    test('maps FrameTiming fields and resets samples', () {
      final collector = FrameTimingCollector();
      collector.addAll([
        FrameTiming(
          vsyncStart: 1000,
          buildStart: 1100,
          buildFinish: 1600,
          rasterStart: 1700,
          rasterFinish: 2700,
          rasterFinishWallTime: 3000,
        ),
        FrameTiming(
          vsyncStart: 20000,
          buildStart: 20100,
          buildFinish: 22600,
          rasterStart: 22700,
          rasterFinish: 24700,
          rasterFinishWallTime: 25000,
        ),
      ]);
      expect(collector.length, 2);
      expect(collector.samples.first.buildUs, 500);
      expect(collector.samples.first.rasterUs, 1000);
      expect(collector.samples.first.totalUs, 1700);
      expect(collector.samples.first.vsyncStartUs, 1000);
      final metrics = collector.compute(refreshRateHz: 60);
      expect(metrics.frames, 2);
      expect(metrics.buildMaxUs, 2500);
      expect(metrics.missedVsync, 0);
      collector.reset();
      expect(collector.length, 0);
      expect(collector.compute(refreshRateHz: 60).frames, 0);
    });
  });

  group('buildPerfDone', () {
    Map<String, Object?> sample(
      String name, {
      int frames = 1,
      int? startupMs,
    }) => <String, Object?>{
      'case': name,
      'frames': frames,
      'build_p50_us': 100,
      'build_p95_us': 200,
      'raster_p50_us': 100,
      'raster_p95_us': 200,
      'total_p50_us': 200,
      'total_p95_us': 400,
      'jank_ratio': 0.0,
      'startup_ms': ?startupMs,
    };

    final metadata = <String, Object?>{'platform': 'linux'};
    final planned = {'startup_first_frame', 'list_scroll'};

    test('reports ok only when every planned case has valid frames', () {
      final done = buildPerfDone(
        metadata: metadata,
        samples: [
          sample('startup_first_frame', startupMs: 12),
          sample('list_scroll', frames: 3),
        ],
        plannedCases: planned,
      );
      expect(done['ok'], isTrue);
      expect(done['cases'], 2);
      expect(done.containsKey('missing_cases'), isFalse);
    });

    test('empty metrics and missing cases are not ok', () {
      final done = buildPerfDone(
        metadata: metadata,
        samples: const [],
        plannedCases: planned,
      );
      expect(done['ok'], isFalse);
      expect(done['missing_cases'], ['list_scroll', 'startup_first_frame']);
    });

    test('zero frames, missing startup and duplicate cases are rejected', () {
      expect(
        buildPerfDone(
          metadata: metadata,
          samples: [
            sample('startup_first_frame', startupMs: 12),
            sample('list_scroll', frames: 0),
          ],
          plannedCases: planned,
        )['ok'],
        isFalse,
      );
      expect(
        buildPerfDone(
          metadata: metadata,
          samples: [sample('startup_first_frame'), sample('list_scroll')],
          plannedCases: planned,
        )['ok'],
        isFalse,
      );
      expect(
        buildPerfDone(
          metadata: metadata,
          samples: [
            sample('startup_first_frame', startupMs: 12),
            sample('list_scroll'),
            sample('list_scroll'),
          ],
          plannedCases: planned,
        )['ok'],
        isFalse,
      );
      expect(
        buildPerfDone(
          metadata: metadata,
          samples: [
            sample('startup_first_frame', startupMs: -1),
            sample('list_scroll'),
          ],
          plannedCases: planned,
        )['ok'],
        isFalse,
      );
    });
  });
}
