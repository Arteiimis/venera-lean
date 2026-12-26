import 'dart:isolate';
import 'dart:io';
import 'package:flutter_saf/flutter_saf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _missingPath = 'android://primary:prime-saf-missing';
const _retireSeconds = int.fromEnvironment(
  'SAF_WORKER_RETIRE_SECONDS',
  defaultValue: 80,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'SAF JNI workers can retire without aborting the application',
    (_) async {
      final results = await Future.wait(
        List.generate(
          12,
          (_) => Isolate.run(
            () => AndroidDirectory.fromPathSync(_missingPath) != null,
          ),
        ),
      );
      expect(results, [for (var i = 0; i < 12; i++) true]);
      await Future<void>.delayed(Duration(seconds: _retireSeconds));
      final probe = await Isolate.run(
        () => AndroidDirectory.fromPathSync(_missingPath) != null,
      );
      expect(probe, isTrue);
    },
    timeout: Timeout(Duration(minutes: 3 + _retireSeconds ~/ 60)),
    // Requires an Android device.
    skip: !Platform.isAndroid,
  );
}
