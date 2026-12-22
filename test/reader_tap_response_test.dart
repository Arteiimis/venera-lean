import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:venera/foundation/appdata.dart';
import 'support/reader_fixture.dart' as fixture;

void main() {
  testWidgets('edge taps turn pages on the next frame', (tester) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {
        'enableDoubleTapToZoom': true,
        'enableTapToTurnPages': true,
        'reverseTapToTurnPages': false,
      },
    );
    expect(state.page, 10);

    await tester.tapAt(const Offset(950, 300));
    await tester.pump();
    expect(state.page, 11);

    await tester.tapAt(const Offset(50, 300));
    await tester.pump();
    expect(state.page, 10);

    expect(appdata.settings['readerMode'], 'galleryLeftToRight');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('center tap toggles the toolbar on the next frame', (
    tester,
  ) async {
    await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {
        'enableDoubleTapToZoom': true,
        'enableTapToTurnPages': true,
        'reverseTapToTurnPages': false,
      },
    );
    final dynamic scaffold = tester.state(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_ReaderScaffold',
      ),
    );
    expect(scaffold.isOpen, isFalse);

    await tester.tapAt(const Offset(500, 300));
    await tester.pump();
    expect(scaffold.isOpen, isTrue);

    await tester.pump(const Duration(milliseconds: 250));
    await tester.tapAt(const Offset(500, 300));
    await tester.pump();
    expect(scaffold.isOpen, isFalse);

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });

  testWidgets('double tap restores the toolbar and zooms the page', (
    tester,
  ) async {
    final dynamic state = await fixture.openReader(
      tester,
      'galleryLeftToRight',
      settings: {
        'enableDoubleTapToZoom': true,
        'enableTapToTurnPages': true,
        'reverseTapToTurnPages': false,
      },
    );
    final dynamic scaffold = tester.state(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_ReaderScaffold',
      ),
    );
    final gallery = tester.widget<PhotoViewGallery>(
      find.byType(PhotoViewGallery),
    );
    final controller = gallery
        .builder!(
          tester.element(find.byType(PhotoViewGallery)),
          state.page as int,
        )
        .controller!;
    final initial = controller.getInitialScale!.call()!;
    expect(scaffold.isOpen, isFalse);

    await tester.tapAt(const Offset(500, 300));
    await tester.pump(const Duration(milliseconds: 60));
    expect(scaffold.isOpen, isTrue);

    await tester.tapAt(const Offset(500, 300));
    await tester.pump();
    expect(scaffold.isOpen, isFalse);

    await fixture.settle(tester);
    expect(controller.scale, greaterThan(initial * 1.2));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await fixture.settle(tester);
  });
}
