// Device-side parity check for the native AVIF binaries; the same cases run in test/avif_codec_test.dart.
import 'package:flutter_test/flutter_test.dart' show tearDownAll;
import 'package:integration_test/integration_test.dart';
import 'package:venera/utils/image_codec.dart';
import '../test/support/avif_cases.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerAvifTests(device: true);
  tearDownAll(shutdownImageCodecWorkers);
}
