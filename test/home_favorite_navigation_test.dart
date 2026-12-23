import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/home_page.dart';

import 'support/favorites_test_harness.dart';

void main() {
  for (final width in [360.0, 1100.0]) {
    testWidgets(
      'home folder returns directly with toolbar and system back at $width',
      (tester) async {
        final harness = await setUpFavoritesHarness(
          tester,
          width: width,
          folders: const ['Home folder'],
          settings: {'webdav': []},
        );
        final layout = HomeLayout.fromJson(null)..addFolder('Home folder');
        layout.hidden.addAll(HomeLayout.titles.keys);
        appdata.settings['homeLayout'] = layout.toJson();
        try {
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: App.rootNavigatorKey,
              builder: (context, child) => WindowFrame(child!),
              home: const Scaffold(body: HomePage()),
            ),
          );
          await tester.pumpAndSettle();
          for (final toolbar in [true, false]) {
            await tester.tap(find.text('Home folder'));
            await tester.pumpAndSettle();
            expect(find.byType(FavoritesPage), findsOneWidget);
            expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
            if (toolbar) {
              await tester.tap(find.byTooltip('Search'));
              await tester.pumpAndSettle();
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
              expect(find.byType(FavoritesPage), findsOneWidget);
              expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
              await tester.tap(find.byTooltip('Back').hitTestable());
            } else {
              await tester.binding.handlePopRoute();
            }
            await tester.pumpAndSettle();
            expect(find.byType(FavoritesPage), findsNothing);
            expect(find.byType(HomePage), findsOneWidget);
            expect(find.text('Home folder'), findsOneWidget);
          }
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(() => appdata.saveData(false));
          await harness.dispose(tester);
        }
      },
    );
  }
}
