import 'package:flutter_test/flutter_test.dart' show tearDownAll;
import 'package:integration_test/integration_test.dart';
import 'package:venera/utils/image_codec.dart';
import '../test/support/avif_cases.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerAvifTests(device: true);
  tearDownAll(shutdownImageCodecWorkers);
}
