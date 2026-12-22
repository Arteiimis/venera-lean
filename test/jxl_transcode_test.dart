import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/jxl_transcode.dart';

import 'support/jxl_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerJxlTests();
  tearDownAll(JxlTranscodeService.shutdownWorker);
}
