import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/webview.dart';
import 'package:venera/utils/translations.dart';

class _WebViewEnvironment extends PlatformWebViewEnvironment {
  _WebViewEnvironment(super.params) : super.implementation();

  int creations = 0;

  @override
  Future<PlatformWebViewEnvironment> create({
    WebViewEnvironmentSettings? settings,
  }) async {
    creations++;
    return this;
  }
}

class _PlatformController extends PlatformInAppWebViewController {
  _PlatformController(super.params) : super.implementation();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WebView extends PlatformInAppWebViewWidget {
  _WebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(key: Key('native-webview'));

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      throw UnimplementedError();

  @override
  void dispose() {}
}

class _WebViewPlatform extends InAppWebViewPlatform {
  _WebViewEnvironment? environment;
  _WebView? latest;
  int widgetCreates = 0;

  @override
  PlatformWebViewEnvironment createPlatformWebViewEnvironmentStatic() =>
      environment ??= _WebViewEnvironment(
        const PlatformWebViewEnvironmentCreationParams(),
      );

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    widgetCreates++;
    return latest = _WebView(params);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets(
    'webview progress and title update locally with a reused environment',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('webview-rebuild-'),
      ))!;
      final previousPlatform = InAppWebViewPlatform.instance;
      final previousProxy = appdata.settings['proxy'];
      final backend = _WebViewPlatform();
      InAppWebViewPlatform.instance = backend;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      appdata.settings['proxy'] = 'system';
      App.dataPath = root.path;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
        if (previousPlatform != null) {
          InAppWebViewPlatform.instance = previousPlatform;
        }
        appdata.settings['proxy'] = previousProxy;
        await tester.runAsync(() => root.delete(recursive: true));
      });

      var ready = false;
      AppWebview.prewarmEnvironment().then((value) => ready = value);
      await tester.pump();
      await tester.pump();
      expect(ready, isTrue);
      expect(backend.environment?.creations, 1);

      Future<void> mount(String key, List<String> titles) async {
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: App.rootNavigatorKey,
            home: AppWebview(
              key: ValueKey(key),
              initialUrl: 'https://example.com/login',
              onTitleChange: (title, controller) => titles.add(title),
            ),
          ),
        );
        for (var i = 0; i < 3; i++) {
          await tester.pump();
          if (find.byKey(const Key('native-webview')).evaluate().isNotEmpty) {
            return;
          }
        }
      }

      final titles = <String>[];
      await mount('first', titles);
      expect(find.byKey(const Key('native-webview')), findsOneWidget);
      expect(backend.environment?.creations, 1);
      final firstCreates = backend.widgetCreates;

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await mount('second', titles);
      expect(find.byKey(const Key('native-webview')), findsOneWidget);
      expect(backend.environment?.creations, 1);
      expect(backend.widgetCreates, firstCreates + 1);

      final params = backend.latest!.params;
      final platformController = _PlatformController(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );
      final controller = params.controllerFromPlatform!(platformController);
      params.onWebViewCreated?.call(controller);

      var scaffoldBuilds = 0;
      var appbarBuilds = 0;
      var webviewBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget is Scaffold) scaffoldBuilds++;
        if (element.widget is Appbar) appbarBuilds++;
        if (element.widget is InAppWebView) webviewBuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final createsBeforeUpdates = backend.widgetCreates;
      params.onProgressChanged?.call(controller, 50);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      params.onProgressChanged?.call(controller, 100);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);

      params.onTitleChanged?.call(controller, 'Sign in');
      expect(titles, isEmpty);
      await tester.pump();
      expect(find.text('Sign in'), findsOneWidget);
      expect(titles, ['Sign in']);

      params.onTitleChanged?.call(controller, 'Step A');
      params.onTitleChanged?.call(controller, 'Step B');
      await tester.pump();
      expect(find.text('Step B'), findsOneWidget);
      expect(titles, ['Sign in', 'Step B']);

      expect(scaffoldBuilds, 0);
      expect(appbarBuilds, 0);
      expect(webviewBuilds, 0);
      expect(backend.widgetCreates, createsBeforeUpdates);
    },
  );
}
