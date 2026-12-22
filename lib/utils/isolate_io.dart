import 'package:flutter_saf/flutter_saf.dart';
import 'package:venera/utils/io.dart';

/// Runs filesystem work in a worker isolate with the same IO overrides as the
/// app zone. Isolates do not inherit the zone override, and Android SAF paths
/// need their native worker before async file operations.
Future<T> runWithAppFileSystem<T>(
  Future<T> Function() action, {
  required Iterable<String> paths,
}) async {
  final needsSaf =
      Platform.isAndroid && paths.any((path) => path.contains('android://'));
  SAFTaskWorker? safWorker;
  if (needsSaf) {
    safWorker = SAFTaskWorker();
    await safWorker.init();
  }
  try {
    return await overrideIO<Future<T>>(action);
  } finally {
    safWorker?.dispose();
  }
}
