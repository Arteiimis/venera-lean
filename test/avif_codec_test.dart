import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/image_codec.dart';
import 'support/avif_cases.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerAvifTests();
  tearDownAll(shutdownImageCodecWorkers);
}
