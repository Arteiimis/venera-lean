import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:venera/foundation/appdata.dart';

import 'support/reader_fixture.dart' as fixture;

class _RebuildCounter {
  _RebuildCounter(this.tester) {
    previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtBefore) {
      final index = elements.indexOf(element);
      if (index >= 0) counts[index]++;
    };
    addTearDown(restore);
  }

  final WidgetTester tester;
  final elements = <Element>[];
  final counts = <int>[];
  void Function(Element, bool)? previous;

  void watch(Finder finder) {
    elements.add(tester.element(finder));
    counts.add(0);
  }

  int operator [](int index) => counts[index];

  void restore() {
    if (previous != null || debugOnRebuildDirtyWidget != null) {
      debugOnRebuildDirtyWidget = previous;
    }
    previous = null;
  }
}

Finder _byTypeName(String name) =>
    find.byWidgetPredicate((widget) => widget.runtimeType.toString() == name);

void main() {
  testWidgets(
    'reader toolbar slides without page rebuilds and toggles system UI off-screen',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await fixture.openReader(
        tester,
        'galleryLeftToRight',
        settings: {'showSystemStatusBar': false},
      );
      final scaffoldFinder = _byTypeName('_ReaderScaffold');
      final imagesFinder = _byTypeName('_ReaderImages');
      final dynamic scaffold = tester.state(scaffoldFinder);
      bool hasSettingsSemantics() => find.semantics
          .byPredicate((node) => node.tooltip == 'Settings')
          .evaluate()
          .isNotEmpty;
      expect(scaffold.isOpen, isFalse);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(SlideTransition), findsWidgets);
      expect(hasSettingsSemantics(), isFalse);

      final systemUiCalls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            systemUiCalls.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final counter = _RebuildCounter(tester)
        ..watch(scaffoldFinder)
        ..watch(imagesFinder)
        ..watch(find.byType(PhotoViewGallery));

      double topBarOffset() {
        final slide = find.ancestor(
          of: find.byTooltip('Settings'),
          matching: find.byType(SlideTransition),
        );
        return tester.widget<SlideTransition>(slide.first).position.value.dy;
      }

      await tester.tapAt(const Offset(500, 300));
      await tester.pump();
      expect(scaffold.isOpen, isTrue);
      expect(find.byType(BackdropFilter), findsNWidgets(2));
      expect(systemUiCalls, ['SystemUiMode.edgeToEdge']);

      await tester.pump(const Duration(milliseconds: 100));
      expect(topBarOffset(), greaterThan(-1));
      expect(topBarOffset(), lessThan(0));
      expect(systemUiCalls, ['SystemUiMode.edgeToEdge']);

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(topBarOffset(), 0);
      expect(systemUiCalls, ['SystemUiMode.edgeToEdge']);
      expect(counter[0], 0, reason: 'scaffold state rebuilt while opening');
      expect(counter[1], 0, reason: 'page body rebuilt while opening');
      expect(counter[2], 0, reason: 'gallery rebuilt while opening');
      expect(hasSettingsSemantics(), isTrue);

      await tester.tapAt(const Offset(500, 300));
      await tester.pump();
      expect(scaffold.isOpen, isFalse);
      expect(systemUiCalls, ['SystemUiMode.edgeToEdge']);
      await tester.pump(const Duration(milliseconds: 100));
      expect(topBarOffset(), greaterThan(-1));
      expect(topBarOffset(), lessThan(0));
      expect(systemUiCalls, ['SystemUiMode.edgeToEdge']);

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(topBarOffset(), -1);
      expect(systemUiCalls, [
        'SystemUiMode.edgeToEdge',
        'SystemUiMode.immersive',
      ]);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(counter[0], 0, reason: 'scaffold state rebuilt while closing');
      expect(counter[1], 0, reason: 'page body rebuilt while closing');
      expect(counter[2], 0, reason: 'gallery rebuilt while closing');
      expect(hasSettingsSemantics(), isFalse);

      appdata.settings['showSystemStatusBar'] = true;
      await tester.tapAt(const Offset(500, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(systemUiCalls.last, 'SystemUiMode.edgeToEdge');

      await tester.tapAt(const Offset(500, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(systemUiCalls, [
        'SystemUiMode.edgeToEdge',
        'SystemUiMode.immersive',
        'SystemUiMode.edgeToEdge',
        'SystemUiMode.edgeToEdge',
      ]);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );
}
