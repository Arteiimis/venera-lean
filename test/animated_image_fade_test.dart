import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

class _ControlledImageProvider extends ImageProvider<_ControlledImageProvider> {
  final completer = Completer<ImageInfo>();

  @override
  Future<_ControlledImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_ControlledImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _ControlledImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(completer.future);
  }

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}

void main() {
  testWidgets('AnimatedImage fades in through a single FadeTransition', (
    tester,
  ) async {
    late ui.Image image;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(
        recorder,
      ).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = Colors.red);
      final picture = recorder.endRecording();
      image = await picture.toImage(4, 4);
      picture.dispose();
    });
    addTearDown(image.dispose);

    final provider = _ControlledImageProvider();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 48,
            height: 48,
            child: AnimatedImage(image: provider, width: 48, height: 48),
          ),
        ),
      ),
    );
    await tester.pump();

    final fade = find.descendant(
      of: find.byType(AnimatedImage),
      matching: find.byType(FadeTransition),
    );
    expect(find.byType(AnimatedSwitcher), findsNothing);
    expect(fade, findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
    expect(tester.widget<FadeTransition>(fade).opacity.value, 0);

    provider.completer.complete(ImageInfo(image: image.clone(), scale: 1));
    for (var i = 0; i < 4 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.byType(AnimatedSwitcher), findsNothing);
    expect(fade, findsOneWidget);

    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 75));
    expect(opacity(), greaterThan(0));
    expect(opacity(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(), 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
