import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/home_layout.dart';

void main() {
  testWidgets('coalesces repeated layout saves and flushes once on release', (
    tester,
  ) async {
    var saves = 0;
    final scheduler = HomeLayoutSaveScheduler(
      save: () async {
        saves++;
      },
      delay: const Duration(milliseconds: 250),
    );
    addTearDown(scheduler.dispose);

    scheduler.schedule();
    await tester.pump(const Duration(milliseconds: 100));
    scheduler.schedule();
    scheduler.schedule();
    await tester.pump(const Duration(milliseconds: 249));
    expect(saves, 0);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(saves, 1);
    expect(scheduler.pending, isFalse);

    scheduler.schedule();
    await scheduler.saveNow();
    expect(saves, 2);
    expect(scheduler.pending, isFalse);
    await tester.pump(const Duration(milliseconds: 300));
    expect(saves, 2);

    scheduler.schedule();
    scheduler.dispose();
    await tester.pump();
    expect(saves, 3);
  });
}
