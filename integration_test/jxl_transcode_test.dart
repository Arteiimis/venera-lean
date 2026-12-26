// Device-side parity check for the native JXL binaries; the same cases run in test/jxl_transcode_test.dart.
import 'package:flutter_test/flutter_test.dart' show tearDownAll;
import 'package:integration_test/integration_test.dart';
import 'package:venera/foundation/jxl_transcode.dart';

import '../test/support/jxl_cases.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerJxlTests(device: true);
  tearDownAll(JxlTranscodeService.shutdownWorker);
}
