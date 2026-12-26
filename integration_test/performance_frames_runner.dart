import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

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

Future<void> _waitFrames(int count) async {
  for (var i = 0; i < count; i++) {
    SchedulerBinding.instance.scheduleFrame();
    await SchedulerBinding.instance.endOfFrame;
  }
}

Future<void> _settle() async {
  await _waitFrames(2);
  await Future<void>.delayed(const Duration(milliseconds: 100));
}

Future<void> _scrollBy(ScrollController controller, double delta) async {
  final position = controller.position;
  final target = (position.pixels + delta).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  await controller.animateTo(
    target,
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeOutCubic,
  );
  await _waitFrames(2);
}

Future<void> _run(
  Map<String, Object?> metadata,
  double refreshRateHz,
  List<Map<String, Object?>> emittedSamples,
  String perfOut,
) async {
  // The standalone profile runner cannot use testWidgets because no test
  // declarer zone exists outside flutter test/drive, so it drives the same
  // synthetic cases through runApp and ScrollController animations.
  final processWatch = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  final collector = FrameTimingCollector();
  SchedulerBinding.instance.addTimingsCallback(collector.addAll);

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

  final home = ValueNotifier<Widget>(const PerfListCase(count: 8));
  runApp(
    MaterialApp(
      home: ValueListenableBuilder<Widget>(
        valueListenable: home,
        builder: (context, child, _) => child,
      ),
    ),
  );
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  final startupMs = processWatch.elapsedMilliseconds;
  await Future<void>.delayed(const Duration(milliseconds: 100));
  report('startup_first_frame', startupMs: startupMs);
  collector.reset();

  final listController = ScrollController();
  home.value = PerfListCase(count: 400, controller: listController);
  await _waitFrames(4);
  collector.reset();
  for (var i = 0; i < 3; i++) {
    await _scrollBy(listController, 600);
  }
  await _settle();
  report('list_scroll', extra: {'rows': 400, 'flings': 3});

  final images = await buildLargeImages(count: 8, width: 1400, height: 2000);
  final imageController = ScrollController();
  home.value = PerfImageCase(images: images, controller: imageController);
  await _waitFrames(4);
  listController.dispose();
  collector.reset();
  for (var i = 0; i < 3; i++) {
    await _scrollBy(imageController, 700);
  }
  await _settle();
  report(
    'large_image_scroll',
    extra: {'images': images.length, 'width': 1400, 'height': 2000},
  );
  for (final image in images) {
    image.dispose();
  }
  imageController.dispose();
}

Future<void> main() async {
  final perfOut = _resolvePerfOut();
  final metadata = perfRunMetadata(
    startedAt: DateTime.now().toUtc().toIso8601String(),
    refreshRateHz: resolveRefreshRateHz(),
  );
  final emittedSamples = <Map<String, Object?>>[];
  var status = 0;
  String? errorText;
  try {
    await _run(
      metadata,
      metadata['refresh_hz']! as double,
      emittedSamples,
      perfOut,
    );
  } catch (error, stack) {
    status = 1;
    errorText = '$error\n$stack';
    try {
      stderr.writeln('performance_frames_runner failed: $errorText');
    } catch (_) {
      // ignore: empty_catches
    }
  }
  final done = buildPerfDone(
    metadata: metadata,
    samples: emittedSamples,
    plannedCases: _plannedCases,
  );
  if (errorText != null) {
    done['ok'] = false;
    done['error'] = errorText;
    emitPerfLine(
      'WIN_PERF_ERROR ${const JsonEncoder().convert({'error': errorText})}',
      perfOut: perfOut,
    );
  }
  emitPerfLine(encodePerfLine('WIN_PERF_DONE', done), perfOut: perfOut);
  exit(status);
}
