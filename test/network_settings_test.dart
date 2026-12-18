import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/jxl_transcode.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('network settings renders the JPEG XL switch with its default', (
    tester,
  ) async {
    expect(appdata.settings[JxlTranscodeService.settingKey], isFalse);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: NetworkSettings())),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text('Compress downloaded comics to JPEG XL'.tl),
      findsOneWidget,
    );
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  }, skip: !JxlTranscodeService.supported);
}
