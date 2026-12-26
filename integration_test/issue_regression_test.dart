import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_saf/flutter_saf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:venera/utils/io.dart' as io;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'SAF repeated read/write, listing and migration retain bytes',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Text('Select an empty test directory')),
        ),
      );
      await tester.runAsync(() async {
        await SAFTaskWorker().init();
        final selected = await AndroidDirectory.pickDirectory();
        expect(selected, isNotNull);
        await io.overrideIO(() async {
          final root = Directory(
            '${selected!.path}/prime-test-${DateTime.now().microsecondsSinceEpoch}',
          );
          await root.create();
          final temp = await Directory.systemTemp.createTemp('saf-copy-');
          try {
            final data = List<int>.generate(1024 * 1024 + 31, (i) => i % 251);
            final file = File('${root.path}/page.jpg');
            await file.writeAsBytes(data);
            // Exceeds the old JNI local-reference table capacity; synchronous
            // FFI calls reuse the same Dart thread throughout this loop.
            for (var i = 0; i < 1500; i++) {
              final reopened = File(file.path);
              expect(reopened.lengthSync(), data.length);
              if (i % 100 == 0) expect(reopened.readAsBytesSync(), data);
            }
            await Future.wait(
              List.generate(12, (_) async {
                expect(await File(file.path).readAsBytes(), data);
              }),
            );
            await io.copyDirectoryIsolate(root, temp);
            expect(await File('${temp.path}/page.jpg').readAsBytes(), data);
          } finally {
            await root.delete(recursive: true);
            await temp.delete(recursive: true);
          }
        });
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
    // Set --dart-define=PRIME_SAF_PICKER_TEST=true and select an empty directory on the device.
    skip: !const bool.fromEnvironment('PRIME_SAF_PICKER_TEST'),
  );
}
