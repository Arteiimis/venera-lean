// Device-side spread layout parity check; the shared cases also run in test/reader_spread_test.dart.
import 'package:integration_test/integration_test.dart';
import '../test/support/reader_spread_cases.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerReaderSpreadTests(device: true);
}
