import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

String _longBody() {
  final buffer = StringBuffer('## [2026.12.1] - 2026-12-08\n\n### Added\n\n');
  for (var i = 0; i < 20; i++) {
    buffer.writeln(
      '- Item $i: a sentence long enough to wrap on a phone screen and to '
      'make the notes taller than the dialog.',
    );
  }
  buffer.writeln(
    '\n**Full changelog:** '
    'https://github.com/Arteiimis/venera-lean/compare/v2026.12.0...v2026.12.1',
  );
  return buffer.toString();
}

const _release = LatestRelease(
  version: '2026.12.1',
  title: 'Venera Lean 2026.12.1',
  body: '',
  url: 'https://github.com/Arteiimis/venera-lean/releases/latest',
);

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      home: const Scaffold(body: SizedBox.expand()),
    ),
  );
  await tester.pumpAndSettle();
}

/// The dialog keeps a process-wide open flag, so every test closes it even when
/// an assertion fails; otherwise later tests silently get no dialog at all.
Future<void> _closeDialog(WidgetTester tester) async {
  App.rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  await tester.pumpAndSettle();
}

Finder get _bodyScrollable => find
    .descendant(
      of: find.byType(ContentDialog),
      matching: find.byType(Scrollable),
    )
    .first;

void main() {
  setUpAll(() async {
    await AppTranslation.init();
  });

  testWidgets('update dialog pins its actions and scrolls the notes', (
    tester,
  ) async {
    await _pumpApp(tester);
    try {
      unawaited(
        showAppUpdateDialog(
          LatestRelease(
            version: _release.version,
            title: _release.title,
            body: _longBody(),
            url: _release.url,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ContentDialog), findsOneWidget);

      final position = tester.state<ScrollableState>(_bodyScrollable).position;
      // The notes are taller than the card, so the body itself must scroll.
      expect(position.maxScrollExtent, greaterThan(0));
      expect(tester.getSize(_bodyScrollable).height, lessThan(640));

      // Header and actions stay on screen without scrolling.
      final title = find.text('${_release.title} (${_release.version})');
      expect(title, findsOneWidget);
      expect(tester.getRect(title).top, greaterThanOrEqualTo(0));
      final action = find.byType(FilledButton);
      expect(action, findsOneWidget);
      final actionRect = tester.getRect(action);
      expect(actionRect.top, greaterThanOrEqualTo(0));
      expect(actionRect.bottom, lessThanOrEqualTo(640));
      // Buttons stay on the trailing edge of the card, not the leading one.
      expect(
        (tester.getRect(_bodyScrollable).right - actionRect.right).abs(),
        lessThanOrEqualTo(20),
      );

      // Dragging inside the notes scrolls them; this gesture used to be
      // swallowed by a nested scroll view that could not scroll.
      await tester.dragFrom(
        tester.getRect(_bodyScrollable).center,
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));

      // Notes are rendered, not printed as markdown source.
      expect(find.textContaining('##'), findsNothing);
      expect(find.textContaining('**'), findsNothing);
      expect(find.text('Added'), findsOneWidget);
    } finally {
      await _closeDialog(tester);
    }
    expect(find.byType(ContentDialog), findsNothing);
  });

  testWidgets('update dialog shrinks to short notes', (tester) async {
    await _pumpApp(tester);
    try {
      unawaited(
        showAppUpdateDialog(
          const LatestRelease(
            version: '2026.12.1',
            title: 'Venera Lean 2026.12.1',
            body: '### Fixed\n\n- One short line.',
            url: 'https://github.com/Arteiimis/venera-lean/releases/latest',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final position = tester.state<ScrollableState>(_bodyScrollable).position;
      expect(position.maxScrollExtent, 0);
      expect(tester.getSize(_bodyScrollable).height, lessThan(300));
    } finally {
      await _closeDialog(tester);
    }
  });
}
