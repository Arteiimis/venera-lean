import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming, PlatformDispatcher;

const double fallbackRefreshRateHz = 60;
const int longFrameFactor = 2;
const int legacyFrameCutoffUs = 500000;

double frameBudgetUs(double refreshRateHz) {
  final rate = refreshRateHz.isFinite && refreshRateHz >= 1
      ? refreshRateHz
      : fallbackRefreshRateHz;
  return 1000000 / rate;
}

double resolveRefreshRateHz() {
  try {
    for (final display in PlatformDispatcher.instance.displays) {
      final rate = display.refreshRate;
      if (rate.isFinite && rate >= 1) {
        return rate;
      }
    }
  } catch (_) {
    return fallbackRefreshRateHz;
  }
  return fallbackRefreshRateHz;
}

class FrameSample {
  const FrameSample({
    required this.buildUs,
    required this.rasterUs,
    required this.totalUs,
    this.vsyncStartUs,
  });

  factory FrameSample.fromTiming(FrameTiming timing) => FrameSample(
    buildUs: timing.buildDuration.inMicroseconds,
    rasterUs: timing.rasterDuration.inMicroseconds,
    totalUs: timing.totalSpan.inMicroseconds,
    vsyncStartUs: timing.timestampInMicroseconds(FramePhase.vsyncStart),
  );

  final int buildUs;
  final int rasterUs;
  final int totalUs;
  final int? vsyncStartUs;
}

int _percentile(List<int> sorted, double quantile) =>
    sorted.isEmpty ? -1 : sorted[((sorted.length - 1) * quantile).round()];

class FrameMetrics {
  const FrameMetrics({
    required this.frames,
    required this.refreshHz,
    required this.budgetUs,
    required this.buildP50Us,
    required this.buildP90Us,
    required this.buildP95Us,
    required this.buildP99Us,
    required this.buildMaxUs,
    required this.rasterP50Us,
    required this.rasterP90Us,
    required this.rasterP95Us,
    required this.rasterP99Us,
    required this.rasterMaxUs,
    required this.totalP50Us,
    required this.totalP90Us,
    required this.totalP95Us,
    required this.totalP99Us,
    required this.totalMaxUs,
    required this.filteredFrames,
    required this.buildP50Under500MsUs,
    required this.buildP95Under500MsUs,
    required this.rasterP50Under500MsUs,
    required this.rasterP95Under500MsUs,
    required this.totalP50Under500MsUs,
    required this.totalP95Under500MsUs,
    required this.jankFrames,
    required this.severeJankFrames,
    required this.jankRatio,
    required this.severeRatio,
    required this.missedVsync,
    required this.longFrames,
    required this.over500MsFrames,
  });

  final int frames;
  final double refreshHz;
  final double budgetUs;
  final int buildP50Us;
  final int buildP90Us;
  final int buildP95Us;
  final int buildP99Us;
  final int buildMaxUs;
  final int rasterP50Us;
  final int rasterP90Us;
  final int rasterP95Us;
  final int rasterP99Us;
  final int rasterMaxUs;
  final int totalP50Us;
  final int totalP90Us;
  final int totalP95Us;
  final int totalP99Us;
  final int totalMaxUs;
  final int filteredFrames;
  final int buildP50Under500MsUs;
  final int buildP95Under500MsUs;
  final int rasterP50Under500MsUs;
  final int rasterP95Under500MsUs;
  final int totalP50Under500MsUs;
  final int totalP95Under500MsUs;
  final int jankFrames;
  final int severeJankFrames;
  final double jankRatio;
  final double severeRatio;
  final int missedVsync;
  final int longFrames;
  final int over500MsFrames;

  Map<String, Object?> toJson() => {
    'frames': frames,
    'refresh_hz': double.parse(refreshHz.toStringAsFixed(3)),
    'frame_budget_us': double.parse(budgetUs.toStringAsFixed(2)),
    'build_p50_us': buildP50Us,
    'build_p90_us': buildP90Us,
    'build_p95_us': buildP95Us,
    'build_p99_us': buildP99Us,
    'build_max_us': buildMaxUs,
    'raster_p50_us': rasterP50Us,
    'raster_p90_us': rasterP90Us,
    'raster_p95_us': rasterP95Us,
    'raster_p99_us': rasterP99Us,
    'raster_max_us': rasterMaxUs,
    'total_p50_us': totalP50Us,
    'total_p90_us': totalP90Us,
    'total_p95_us': totalP95Us,
    'total_p99_us': totalP99Us,
    'total_max_us': totalMaxUs,
    'jank_frames': jankFrames,
    'severe_jank_frames': severeJankFrames,
    'jank_ratio': double.parse(jankRatio.toStringAsFixed(4)),
    'severe_ratio': double.parse(severeRatio.toStringAsFixed(4)),
    'missed_vsync': missedVsync,
    'long_frames': longFrames,
    'over_500ms_frames': over500MsFrames,
    'filtered_frames': filteredFrames,
    'build_p50_under_500ms_us': buildP50Under500MsUs,
    'build_p95_under_500ms_us': buildP95Under500MsUs,
    'raster_p50_under_500ms_us': rasterP50Under500MsUs,
    'raster_p95_under_500ms_us': rasterP95Under500MsUs,
    'total_p50_under_500ms_us': totalP50Under500MsUs,
    'total_p95_under_500ms_us': totalP95Under500MsUs,
  };
}

FrameMetrics computeFrameMetrics(
  Iterable<FrameSample> samples, {
  double refreshRateHz = fallbackRefreshRateHz,
}) {
  final rate = refreshRateHz.isFinite && refreshRateHz >= 1
      ? refreshRateHz
      : fallbackRefreshRateHz;
  final budget = frameBudgetUs(rate);
  final list = samples.toList(growable: false);
  final build = <int>[];
  final raster = <int>[];
  final total = <int>[];
  final filteredBuild = <int>[];
  final filteredRaster = <int>[];
  final filteredTotal = <int>[];
  var previousVsync = 0;
  var hasPreviousVsync = false;
  var jankFrames = 0;
  var severeJankFrames = 0;
  var missedVsync = 0;
  var longFrames = 0;
  var over500MsFrames = 0;

  for (final sample in list) {
    build.add(sample.buildUs);
    raster.add(sample.rasterUs);
    total.add(sample.totalUs);
    // The 500ms cut keeps legacy p50/p95 comparable; outliers stay in max,
    // long_frames and the unfiltered percentiles.
    if (sample.totalUs > legacyFrameCutoffUs) {
      over500MsFrames++;
    } else {
      filteredBuild.add(sample.buildUs);
      filteredRaster.add(sample.rasterUs);
      filteredTotal.add(sample.totalUs);
    }

    var missed = 0;
    final vsync = sample.vsyncStartUs;
    if (vsync != null) {
      if (hasPreviousVsync) {
        final interval = vsync - previousVsync;
        if (interval > 0) {
          missed = math.max(0, (interval / budget).round() - 1);
        }
      }
      previousVsync = vsync;
      hasPreviousVsync = true;
    }

    if (sample.buildUs > budget || sample.rasterUs > budget) {
      jankFrames++;
    }
    final longFrame = sample.totalUs > budget * longFrameFactor;
    if (longFrame) {
      longFrames++;
    }
    if (longFrame || missed >= 1) {
      severeJankFrames++;
    }
    missedVsync += missed;
  }

  build.sort();
  raster.sort();
  total.sort();
  filteredBuild.sort();
  filteredRaster.sort();
  filteredTotal.sort();
  final frames = list.length;
  return FrameMetrics(
    frames: frames,
    refreshHz: rate,
    budgetUs: budget,
    buildP50Us: _percentile(build, 0.5),
    buildP90Us: _percentile(build, 0.9),
    buildP95Us: _percentile(build, 0.95),
    buildP99Us: _percentile(build, 0.99),
    buildMaxUs: _percentile(build, 1),
    rasterP50Us: _percentile(raster, 0.5),
    rasterP90Us: _percentile(raster, 0.9),
    rasterP95Us: _percentile(raster, 0.95),
    rasterP99Us: _percentile(raster, 0.99),
    rasterMaxUs: _percentile(raster, 1),
    totalP50Us: _percentile(total, 0.5),
    totalP90Us: _percentile(total, 0.9),
    totalP95Us: _percentile(total, 0.95),
    totalP99Us: _percentile(total, 0.99),
    totalMaxUs: _percentile(total, 1),
    filteredFrames: filteredTotal.length,
    buildP50Under500MsUs: _percentile(filteredBuild, 0.5),
    buildP95Under500MsUs: _percentile(filteredBuild, 0.95),
    rasterP50Under500MsUs: _percentile(filteredRaster, 0.5),
    rasterP95Under500MsUs: _percentile(filteredRaster, 0.95),
    totalP50Under500MsUs: _percentile(filteredTotal, 0.5),
    totalP95Under500MsUs: _percentile(filteredTotal, 0.95),
    jankFrames: jankFrames,
    severeJankFrames: severeJankFrames,
    jankRatio: frames == 0 ? 0 : jankFrames / frames,
    severeRatio: frames == 0 ? 0 : severeJankFrames / frames,
    missedVsync: missedVsync,
    longFrames: longFrames,
    over500MsFrames: over500MsFrames,
  );
}

class FrameTimingCollector {
  final List<FrameSample> _samples = [];

  int get length => _samples.length;

  List<FrameSample> get samples => List.unmodifiable(_samples);

  void add(FrameSample sample) => _samples.add(sample);

  void addTiming(FrameTiming timing) =>
      _samples.add(FrameSample.fromTiming(timing));

  void addAll(List<FrameTiming> timings) =>
      _samples.addAll(timings.map(FrameSample.fromTiming));

  void reset() => _samples.clear();

  FrameMetrics compute({double? refreshRateHz}) => computeFrameMetrics(
    _samples,
    refreshRateHz: refreshRateHz ?? resolveRefreshRateHz(),
  );
}

String _buildMode() {
  if (const bool.fromEnvironment('dart.vm.product')) return 'release';
  if (const bool.fromEnvironment('dart.vm.profile')) return 'profile';
  return 'debug';
}

String _deviceName(Map<String, String> environment) {
  final configured = environment['PERF_DEVICE'];
  if (configured != null && configured.isNotEmpty) return configured;
  try {
    return Platform.localHostname;
  } catch (_) {
    return Platform.operatingSystem;
  }
}

Map<String, Object?> perfRunMetadata({
  required String startedAt,
  required double refreshRateHz,
}) {
  final environment = Platform.environment;
  return {
    'platform': Platform.operatingSystem,
    'device': _deviceName(environment),
    'refresh_hz': double.parse(refreshRateHz.toStringAsFixed(3)),
    'build_mode': _buildMode(),
    'commit': const String.fromEnvironment('PERF_COMMIT'),
    'flutter': const String.fromEnvironment('PERF_FLUTTER'),
    'run': int.tryParse(environment['PERF_RUN'] ?? '') ?? 1,
    'started_at': startedAt,
  };
}

Map<String, Object?> buildPerfSample({
  required String name,
  required Map<String, Object?> metadata,
  required FrameMetrics metrics,
  int? startupMs,
  Map<String, Object?>? extra,
}) => <String, Object?>{
  'case': name,
  ...metadata,
  ...metrics.toJson(),
  'startup_ms': ?startupMs,
  'extra': ?extra,
};

bool _validPerfSample(Map<String, Object?> sample) {
  final frames = sample['frames'];
  if (frames is! int || frames <= 0) return false;
  for (final key in const [
    'build_p50_us',
    'build_p95_us',
    'raster_p50_us',
    'raster_p95_us',
    'total_p50_us',
    'total_p95_us',
    'jank_ratio',
  ]) {
    final value = sample[key];
    if (value is! num || !value.isFinite || value < 0) return false;
  }
  final startup = sample['startup_ms'];
  if (startup != null && (startup is! int || startup < 0)) return false;
  if (sample['case'] == 'startup_first_frame' && startup == null) return false;
  return true;
}

Map<String, Object?> buildPerfDone({
  required Map<String, Object?> metadata,
  required Iterable<Map<String, Object?>> samples,
  required Set<String> plannedCases,
}) {
  final emitted = samples.toList(growable: false);
  final byCase = <String, Map<String, Object?>>{};
  var valid = true;
  for (final sample in emitted) {
    final name = sample['case'];
    if (name is! String ||
        byCase.containsKey(name) ||
        !_validPerfSample(sample)) {
      valid = false;
      continue;
    }
    byCase[name] = sample;
  }
  final ok =
      valid &&
      byCase.length == plannedCases.length &&
      byCase.keys.toSet().containsAll(plannedCases);
  final missing =
      plannedCases.where((name) => !byCase.containsKey(name)).toList()..sort();
  return <String, Object?>{
    ...metadata,
    'cases': emitted.length,
    'planned_cases': plannedCases.length,
    'ok': ok,
    'missing_cases': ?(missing.isEmpty ? null : missing),
    'finished_at': DateTime.now().toUtc().toIso8601String(),
  };
}

String encodePerfLine(String prefix, Map<String, Object?> payload) =>
    '$prefix ${const JsonEncoder().convert(payload)}';

void emitPerfLine(String line, {required String perfOut}) {
  if (perfOut.isNotEmpty) {
    try {
      final file = File(perfOut);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // A missing output file must not fail the measurement run itself.
    }
  }
  try {
    // ignore: avoid_print
    print(line);
  } catch (_) {
    // ignore: empty_catches
  }
}
