import 'package:integration_test/integration_test.dart';

import '../test/support/jxl_cases.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerJxlTests(device: true);
}
