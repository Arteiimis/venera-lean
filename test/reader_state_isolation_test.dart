import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_view/photo_view_gallery.dart';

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

Finder _galleryWidget() =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_GalleryMode');
Finder _scaffoldWidget() => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == '_ReaderScaffold',
);
Finder _imagesWidget() =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ReaderImages');

void main() {
  testWidgets('animated page turn keeps gallery and scaffold state stable', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'enablePageAnimation': true},
    );
    final galleryFinder = _galleryWidget();
    final dynamic gallery = tester.state(galleryFinder);
    final controller = gallery.controller;
    final startPage = state.page as int;
    expect(controller, isNotNull);

    final counter = _RebuildCounter(tester)
      ..watch(galleryFinder)
      ..watch(_scaffoldWidget())
      ..watch(_imagesWidget())
      ..watch(find.byType(PhotoViewGallery));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.isPageAnimating, isTrue);
    expect(counter[0], 0, reason: 'gallery state rebuilds at animation start');
    expect(
      counter[1],
      0,
      reason: 'scaffold element rebuilds at animation start',
    );
    expect(counter[2], 0, reason: 'image subtree rebuilds at animation start');

    await tester.pump(const Duration(milliseconds: 250));
    await fixture.settle(tester);
    expect(state.isPageAnimating, isFalse);
    expect(state.page, startPage + 1);
    expect(identical(gallery.controller, controller), isTrue);
    expect(identical(tester.state(galleryFinder), gallery), isTrue);
    expect(counter[0], 0, reason: 'gallery state rebuilds after page turn');
    expect(counter[1], 0, reason: 'scaffold element rebuilds after page turn');
    expect(counter[2], 0, reason: 'image subtree rebuilds after page turn');
    expect(counter[3], 0, reason: 'PhotoViewGallery rebuilds after page turn');
    counter.restore();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('single page gallery does not resolve spread sizes or rebuild', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
    );
    await fixture.settle(tester);
    expect(state.spreadImageSizes, isEmpty);
    expect(state.twoPageSpread, isFalse);
    expect(state.imagesPerPage, 1);

    final galleryFinder = _galleryWidget();
    final dynamic gallery = tester.state(galleryFinder);
    final controller = gallery.controller;
    final counter = _RebuildCounter(tester)
      ..watch(galleryFinder)
      ..watch(_scaffoldWidget())
      ..watch(_imagesWidget());

    final startPage = state.page as int;
    expect(state.turnPage(forward: true), isTrue);
    await tester.pump();
    await fixture.settle(tester);
    expect(state.page, startPage + 1);
    expect(state.spreadImageSizes, isEmpty);
    expect(identical(tester.state(galleryFinder), gallery), isTrue);
    expect(identical(gallery.controller, controller), isTrue);
    expect(counter[0], 0);
    expect(counter[1], 0);
    expect(counter[2], 0);
    counter.restore();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('spread layout updates keep PageController and active turn', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {'enablePageAnimation': true},
    );
    final galleryFinder = _galleryWidget();
    final dynamic gallery = tester.state(galleryFinder);
    final controller = gallery.controller;
    final revision = state.spreadLayoutRevision as int;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(state.isPageAnimating, isTrue);

    expect(
      state.applySpreadImageSizes({9: const Size(1200, 600)}) as bool,
      isTrue,
    );
    expect(state.isPageAnimating, isTrue);
    expect(state.spreadLayoutRevision, greaterThan(revision));
    await tester.pump();
    expect(identical(tester.state(galleryFinder), gallery), isTrue);
    expect(identical(gallery.controller, controller), isTrue);

    // Structural root updates keep the gallery State because its key no
    // longer carries spreadLayoutRevision.
    state.update();
    await tester.pump();
    expect(identical(tester.state(galleryFinder), gallery), isTrue);
    expect(identical(gallery.controller, controller), isTrue);

    await fixture.settle(tester);
    state.update();
    await tester.pump();
    expect(identical(tester.state(galleryFinder), gallery), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });
}
