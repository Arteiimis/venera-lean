import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'perf_metrics.dart';
import 'perf_scenarios.dart';

const _plannedCases = {
  'startup_first_frame',
  'list_scroll',
  'large_image_scroll',
};

String _resolvePerfOut() {
  final fromEnvironment = Platform.environment['PERF_OUT'];
  if (fromEnvironment != null && fromEnvironment.isNotEmpty) {
    return fromEnvironment;
  }
  return const String.fromEnvironment('PERF_OUT');
}

void main() {
  final perfOut = _resolvePerfOut();
  final startedAt = DateTime.now().toUtc().toIso8601String();
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final refreshRateHz = resolveRefreshRateHz();
  final metadata = perfRunMetadata(
    startedAt: startedAt,
    refreshRateHz: refreshRateHz,
  );

  final collector = FrameTimingCollector();
  SchedulerBinding.instance.addTimingsCallback(collector.addAll);
  final emittedSamples = <Map<String, Object?>>[];

  void report(String name, {int? startupMs, Map<String, Object?>? extra}) {
    final sample = buildPerfSample(
      name: name,
      metadata: metadata,
      metrics: collector.compute(refreshRateHz: refreshRateHz),
      startupMs: startupMs,
      extra: extra,
    );
    emittedSamples.add(sample);
    emitPerfLine(encodePerfLine('WIN_PERF', sample), perfOut: perfOut);
  }

  tearDownAll(() {
    final done = buildPerfDone(
      metadata: metadata,
      samples: emittedSamples,
      plannedCases: _plannedCases,
    );
    emitPerfLine(encodePerfLine('WIN_PERF_DONE', done), perfOut: perfOut);
    binding.reportData = {'samples': emittedSamples, 'done': done};
  });

  testWidgets('startup to first frame', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PerfListCase(count: 8)));
    expect(find.byType(PerfListCase), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(collector.length, greaterThan(0));
    final elapsed = DateTime.now()
        .difference(DateTime.parse(startedAt))
        .inMilliseconds;
    report('startup_first_frame', startupMs: elapsed);
    collector.reset();
  });

  testWidgets('list scroll', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PerfListCase(count: 400)));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final before = scrollable.position.pixels;
    collector.reset();
    for (var i = 0; i < 3; i++) {
      await tester.fling(find.byType(ListView), const Offset(0, -600), 3000);
      await tester.pumpAndSettle();
    }
    expect(scrollable.position.pixels, greaterThan(before));
    expect(collector.length, greaterThan(0));
    report('list_scroll', extra: {'rows': 400, 'flings': 3});
  });

  testWidgets('large image scroll', (tester) async {
    final images = await buildLargeImages(count: 8, width: 1400, height: 2000);
    await tester.pumpWidget(MaterialApp(home: PerfImageCase(images: images)));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final before = scrollable.position.pixels;
    collector.reset();
    for (var i = 0; i < 3; i++) {
      await tester.fling(find.byType(ListView), const Offset(0, -700), 3000);
      await tester.pumpAndSettle();
    }
    expect(scrollable.position.pixels, greaterThan(before));
    expect(collector.length, greaterThan(0));
    report(
      'large_image_scroll',
      extra: {'images': images.length, 'width': 1400, 'height': 2000},
    );
    for (final image in images) {
      image.dispose();
    }
  });
}
