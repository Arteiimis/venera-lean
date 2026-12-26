@Tags(['environment'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'support/rhttp_callback_cases.dart';

void main() {
  test(
    'late response/error callbacks and invalid requests do not abort',
    runRhttpCallbackCases,
  );
}
