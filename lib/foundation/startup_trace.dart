import 'dart:async';
import 'dart:developer' show Timeline;

// Timeline events and stops are skipped in release builds so the startup path
// keeps its previous cost and side effects there.
const _enabled = !bool.fromEnvironment('dart.vm.product');

const _eventPrefix = 'startup.';

Map<String, int> _stagesMs = {};

class StartupTrace {
  static Map<String, int> get stagesMs => Map.unmodifiable(_stagesMs);

  static void reset() => _stagesMs = {};

  static T trackSync<T>(String stage, T Function() body) {
    if (!_enabled) return body();
    final watch = Stopwatch()..start();
    try {
      return body();
    } finally {
      _record(stage, watch.elapsedMilliseconds);
    }
  }

  static Future<T> trackAsync<T>(
    String stage,
    Future<T> Function() body,
  ) async {
    if (!_enabled) return body();
    final watch = Stopwatch()..start();
    try {
      return await body();
    } finally {
      _record(stage, watch.elapsedMilliseconds);
    }
  }

  static void observe(String stage, Future<Object?> future) {
    if (!_enabled) return;
    final watch = Stopwatch()..start();
    unawaited(
      future.then<void>(
        (_) => _record(stage, watch.elapsedMilliseconds),
        onError: (Object _, StackTrace _) =>
            _record(stage, watch.elapsedMilliseconds),
      ),
    );
  }

  static void _record(String stage, int milliseconds) {
    _stagesMs[stage] = milliseconds;
    Timeline.instantSync(
      '$_eventPrefix$stage',
      arguments: {'ms': milliseconds},
    );
  }
}
