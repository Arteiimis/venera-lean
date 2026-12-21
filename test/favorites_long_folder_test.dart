import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/pages/favorites/favorites_page.dart';

import 'support/favorites_test_harness.dart';

void main() {
  testWidgets('a long folder name is ellipsized in the folder list', (
    tester,
  ) async {
    const folderName =
        'A very long favorite folder name that cannot fit in the sidebar';
    final harness = await setUpFavoritesHarness(
      tester,
      width: 1100,
      folders: const [folderName],
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: App.rootNavigatorKey,
          builder: (context, child) => WindowFrame(child!),
          home: const Scaffold(body: FavoritesPage()),
        ),
      );
      await tester.pumpAndSettle();

      final text = find.byKey(
        const ValueKey('favorites-sidebar-folder-$folderName'),
      );
      expect(text, findsOneWidget);
      final widget = tester.widget<Text>(text);
      expect(widget.maxLines, 1);
      expect(widget.overflow, TextOverflow.ellipsis);
      expect(tester.getSize(text).height, lessThan(30));
    } finally {
      await harness.dispose(tester);
    }
  });
}
