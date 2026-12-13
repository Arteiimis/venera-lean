import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/utils/translations.dart';

class _LinkSource implements ComicSource {
  @override
  String get key => 'link-probe';
  @override
  String get name => 'Link probe';
  @override
  LinkHandler get linkHandler => LinkHandler(const ['e-hentai.org'], (url) {
    return 'https://e-hentai.org/g/1/abc/';
  });
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Recorder extends NavigatorObserver {
  final events = <String>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('push');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('pop');
  }
}

/// A root route that leaves the page underneath visible and tappable, like a
/// side bar opened with `showBarrier: false`.
class _CornerOverlay extends PopupRoute<void> {
  @override
  bool get opaque => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get barrierDismissible => false;

  @override
  Widget buildModalBarrier() => const SizedBox.shrink();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return const Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 8,
        height: 8,
        child: ColoredBox(color: Colors.red),
      ),
    );
  }
}

Widget _commentPage() => Scaffold(
  body: Center(
    child: RichCommentContent(
      text: '<a href="https://e-hentai.org/g/4393474/41319ce8a6/">see this</a>',
    ),
  ),
);

void main() {
  setUpAll(AppTranslation.init);
  setUp(() => ComicSourceManager().add(_LinkSource()));
  tearDown(() => ComicSourceManager().remove('link-probe'));

  testWidgets('a comment link opens next to the page and survives an overlay', (
    tester,
  ) async {
    final mainKey = GlobalKey<NavigatorState>();
    App.mainNavigatorKey = mainKey;
    final root = _Recorder();
    final home = _Recorder();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        navigatorObservers: [root],
        home: Navigator(
          key: mainKey,
          observers: [home],
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('home')),
          ),
        ),
      ),
    );
    await tester.pump();
    final main = mainKey.currentState!;

    Future<void> openCommentPage() async {
      main.push(MaterialPageRoute<void>(builder: (_) => _commentPage()));
      await tester.pumpAndSettle();
      root.events.clear();
      home.events.clear();
    }

    Future<void> tapLink() async {
      await tester.tap(find.byType(SelectableText));
      await tester.idle();
      await tester.idle();
    }

    // The target page is pushed on the home navigator, next to the page that
    // hosts the comment, and nothing pops it afterwards.
    await openCommentPage();
    await tapLink();
    expect(home.events, ['push']);
    expect(root.events, isEmpty);
    expect(tester.takeException(), isNull);

    main.pop();
    main.pop();
    await tester.pumpAndSettle();

    // With a root route above, the target goes to the root navigator, and the
    // link handler must not pop the page it just opened.
    await openCommentPage();
    App.rootNavigatorKey.currentState!.push(_CornerOverlay());
    await tester.pumpAndSettle();
    root.events.clear();
    home.events.clear();

    await tapLink();
    expect(root.events, ['push']);
    expect(home.events, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
