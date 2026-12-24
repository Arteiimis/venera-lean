import 'dart:async';
import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/pages/auth_page.dart';
import 'package:venera/pages/main_page.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/app_links.dart';
import 'package:window_manager/window_manager.dart';
import 'components/components.dart';
import 'components/window_frame.dart';
import 'foundation/app.dart';
import 'foundation/app_page_route.dart';
import 'foundation/app_update_service.dart';
import 'foundation/appdata.dart';
import 'foundation/theme_colors.dart';
import 'headless.dart';
import 'init.dart';
import 'pages/project_notice.dart';

void main(List<String> args) {
  if (args.contains('--headless')) {
    runHeadlessMode(args);
    return;
  }
  if (runWebViewTitleBarWidget(args)) return;
  overrideIO(() {
    runZonedGuarded(
      () async {
        WidgetsFlutterBinding.ensureInitialized();
        if (App.isDesktop) currentWindow?.hide();
        final dynamicColor = ValueNotifier<ColorScheme?>(null);
        final dynamicColorReady = _prefetchDynamicColor(dynamicColor);
        final initializationFailure = await init();
        if (initializationFailure == null &&
            appdata.settings['color'] == 'system') {
          await dynamicColorReady.timeout(
            const Duration(milliseconds: 100),
            onTimeout: () {},
          );
        }
        runApp(
          MyApp(
            initializationFailure: initializationFailure,
            dynamicColor: dynamicColor,
          ),
        );
        if (initializationFailure == null && App.isDesktop) {
          var window = currentWindow;
          if (window != null) {
            window.titleBarStyle = TitleBarStyle.hidden;
            window.isWindowControlButtonsVisible = App.isMacOS;
            if (App.isLinux) {
              window.backgroundColor = Colors.transparent.toNative();
            }
            window.minimumSize = const Size(500, 600).toNative();
            var placement = await WindowPlacement.loadFromFile();
            // A hidden window does not rasterize on every platform, so bound
            // the wait rather than leaving the app invisible indefinitely.
            await WidgetsBinding.instance.waitUntilFirstFrameRasterized.timeout(
              const Duration(milliseconds: 500),
              onTimeout: () {},
            );
            if (App.isLinux) {
              window.show();
              placement.applyToWindow();
            } else {
              placement.applyToWindow();
              window.show();
            }

            WindowPlacement.loop();
          }
        }
      },
      (error, stack) {
        Log.error("Unhandled Exception", error, stack);
      },
    );
  });
}

Future<void> _prefetchDynamicColor(ValueNotifier<ColorScheme?> out) async {
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette != null) {
      out.value = palette.toColorScheme();
      return;
    }
  } catch (_) {
    // ignore: empty_catches
  }
  try {
    final accent = await DynamicColorPlugin.getAccentColor();
    if (accent != null) {
      out.value = ColorScheme.fromSeed(seedColor: accent);
    }
  } catch (_) {
    // ignore: empty_catches
  }
}

class MyApp extends StatefulWidget {
  const MyApp({this.initializationFailure, this.dynamicColor, super.key});

  final InitializationFailure? initializationFailure;
  final ValueNotifier<ColorScheme?>? dynamicColor;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late InitializationFailure? _initializationFailure =
      widget.initializationFailure;

  late final Listenable _themeSettings = appdata.settings.listenKeys(const [
    'color',
    'customThemeColor',
    'theme_mode',
  ]);
  late final ValueListenable<Object?> _languageSetting = appdata.settings
      .listen<Object?>('language');
  bool _animateThemeChange = false;

  @override
  void initState() {
    App.registerForceRebuild(forceRebuild);
    App.registerRebuildTree(rebuildTree);
    _themeSettings.addListener(_onThemeSettingsChanged);
    _languageSetting.addListener(_onLanguageChanged);
    widget.dynamicColor?.addListener(_onDynamicColorChanged);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WidgetsBinding.instance.addObserver(this);
    // Suspended update jobs report through the app's own toast instead of a
    // dialog, so they cannot interrupt whatever the user is doing.
    AppUpdateService.instance.onNotify = (message) {
      App.rootContext.showMessage(message: message);
    };
    _authenticated = appdata.settings['authorizationRequired'] != true;
    _scheduleStartup();
    _sourceUpdateTimer = Timer.periodic(const Duration(hours: 1), (_) {
      if (_startupCompleted && _initializationFailure == null) {
        checkSourceUpdates(automatic: true);
      }
    });
    super.initState();
  }

  bool _startupScheduled = false;
  bool _startupCompleted = false;

  void _scheduleStartup() {
    if (_startupScheduled ||
        _startupCompleted ||
        !_authenticated ||
        _initializationFailure != null) {
      return;
    }
    _startupScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted) return;
        final acknowledged = await ProjectNoticeReceipt.isAcknowledged();
        if (!mounted || !_authenticated) return;
        if (!acknowledged) {
          await showProjectNotice(
            App.rootContext,
            acknowledgementRequired: true,
          );
        }
        if (!mounted || !_authenticated) return;
        _startupCompleted = true;
        setAppLinkNavigationReady(true);
        checkUpdates();
      } finally {
        _startupScheduled = false;
      }
    });
  }

  bool isAuthPageActive = false;
  bool _authenticated = false;
  Timer? _sourceUpdateTimer;

  @override
  void didUpdateWidget(covariant MyApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dynamicColor != widget.dynamicColor) {
      oldWidget.dynamicColor?.removeListener(_onDynamicColorChanged);
      widget.dynamicColor?.addListener(_onDynamicColorChanged);
    }
  }

  @override
  void dispose() {
    setAppLinkNavigationReady(false);
    _sourceUpdateTimer?.cancel();
    _themeSettings.removeListener(_onThemeSettingsChanged);
    _languageSetting.removeListener(_onLanguageChanged);
    widget.dynamicColor?.removeListener(_onDynamicColorChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  OverlayEntry? hideContentOverlay;

  @override
  void didChangeAccessibilityFeatures() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_initializationFailure == null &&
        state == AppLifecycleState.resumed &&
        _startupCompleted) {
      checkSourceUpdates(automatic: true);
    }
    if (_initializationFailure != null ||
        !App.isMobile ||
        !appdata.settings['authorizationRequired']) {
      return;
    }
    if (state == AppLifecycleState.inactive && hideContentOverlay == null) {
      hideContentOverlay = OverlayEntry(
        builder: (context) {
          return Positioned.fill(
            child: Container(
              width: double.infinity,
              height: double.infinity,
              color: App.rootContext.colorScheme.surface,
            ),
          );
        },
      );
      Overlay.of(App.rootContext).insert(hideContentOverlay!);
    } else if (hideContentOverlay != null &&
        state == AppLifecycleState.resumed) {
      hideContentOverlay!.remove();
      hideContentOverlay = null;
    }
    if (state == AppLifecycleState.hidden &&
        !isAuthPageActive &&
        !IO.isSelectingFiles) {
      isAuthPageActive = true;
      _authenticated = false;
      setAppLinkNavigationReady(false);
      App.rootContext.to(
        () => AuthPage(
          onSuccessfulAuth: () {
            App.rootContext.pop();
            isAuthPageActive = false;
            _authenticated = true;
            setAppLinkNavigationReady(_startupCompleted);
            _scheduleStartup();
          },
        ),
      );
    }
    super.didChangeAppLifecycleState(state);
  }

  void forceRebuild() {
    if (mounted) setState(() {});
  }

  void rebuildTree() {
    void rebuild(Element el) {
      el.markNeedsBuild();
      el.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    if (mounted) setState(() {});
  }

  void _onThemeSettingsChanged() {
    if (!mounted) return;
    setState(() => _animateThemeChange = true);
  }

  void _onDynamicColorChanged() {
    if (!mounted || appdata.settings['color'] != 'system') return;
    setState(() => _animateThemeChange = false);
  }

  late Locale? _locale = _readLocale();

  Locale? _readLocale() {
    var lang = appdata.settings['language'];
    if (lang == 'system') {
      return null;
    }
    return switch (lang) {
      'zh-CN' => const Locale('zh', 'CN'),
      'zh-TW' => const Locale('zh', 'TW'),
      'en-US' => const Locale('en'),
      _ => null,
    };
  }

  void _onLanguageChanged() {
    if (!mounted) return;
    _locale = _readLocale();
    rebuildTree();
  }

  Color translateColorSetting() => resolveThemeColor(
    appdata.settings['color'],
    appdata.settings['customThemeColor'],
  );

  ThemeData getTheme(
    Color primary,
    Color? secondary,
    Color? tertiary,
    Brightness brightness,
  ) => buildAppTheme(primary, secondary, tertiary, brightness);

  Widget _buildHome() {
    if (_initializationFailure != null) {
      return InitializationFailurePage(
        failure: _initializationFailure!,
        onRetry: () async {
          final failure = await init();
          if (!mounted) return;
          setState(() => _initializationFailure = failure);
          if (failure == null) {
            _authenticated = appdata.settings['authorizationRequired'] != true;
            _scheduleStartup();
          }
        },
      );
    } else if (appdata.settings['authorizationRequired']) {
      return AuthPage(
        onSuccessfulAuth: () {
          _authenticated = true;
          App.rootContext.toReplacement(() => const MainPage());
          _scheduleStartup();
        },
      );
    } else {
      return const MainPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dynamicScheme = widget.dynamicColor?.value;
    Color? primary, secondary, tertiary;
    if (appdata.settings['color'] != 'system' || dynamicScheme == null) {
      primary = translateColorSetting();
    } else {
      primary = dynamicScheme.primary;
      secondary = dynamicScheme.secondary;
      tertiary = dynamicScheme.tertiary;
    }
    return MaterialApp(
      title: "Venera Lean",
      // MaterialPageRoute refuses to drive the previous route's secondary
      // animation for routes outside MaterialRouteTransitionMixin, so the
      // shell home route has to be an AppPageRoute to shift under pushes.
      onGenerateRoute: (settings) {
        if (settings.name == Navigator.defaultRouteName) {
          return AppPageRoute<void>(
            settings: settings,
            preventRebuild: false,
            builder: (_) => _buildHome(),
          );
        }
        return null;
      },
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: AppMotion.reduceMotion
          ? Duration.zero
          : (_animateThemeChange ? AppMotion.standardDuration : Duration.zero),
      themeAnimationCurve: AppMotion.standardCurve,
      theme: getTheme(primary, secondary, tertiary, Brightness.light),
      navigatorKey: App.rootNavigatorKey,
      darkTheme: getTheme(primary, secondary, tertiary, Brightness.dark),
      themeMode: switch (appdata.settings['theme_mode']) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      color: Colors.transparent,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: _locale,
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('zh', 'TW'),
        Locale('en'),
      ],
      builder: (context, widget) {
        ErrorWidget.builder = (details) {
          Log.error(
            "Unhandled Exception",
            "${details.exception}\n${details.stack}",
          );
          return Material(
            child: Center(child: Text(details.exception.toString())),
          );
        };
        if (widget != null) {
          var isPaddingCheckError =
              MediaQuery.of(context).viewPadding.top <= 0 ||
              MediaQuery.of(context).viewPadding.top > 200;

          widget = OverlayWidget(widget);
          if (isPaddingCheckError && Platform.isAndroid) {
            widget = MediaQuery(
              data: MediaQuery.of(context).copyWith(
                viewPadding: EdgeInsets.fromLTRB(
                  MediaQuery.of(context).viewPadding.left,
                  15,
                  MediaQuery.of(context).viewPadding.right,
                  15,
                ),
                padding: EdgeInsets.fromLTRB(
                  MediaQuery.of(context).padding.left,
                  15,
                  MediaQuery.of(context).padding.right,
                  15,
                ),
              ),
              child: widget,
            );
          }

          if (App.isDesktop) {
            widget = Shortcuts(
              shortcuts: {
                LogicalKeySet(LogicalKeyboardKey.escape): VoidCallbackIntent(
                  App.pop,
                ),
              },
              child: MouseBackDetector(
                onTapDown: App.pop,
                child: WindowFrame(widget),
              ),
            );
          }
          return _SystemUiProvider(
            // Dependencies that still import package:flutter/material.dart
            // (photo_view, mobile_scanner, flutter_inappwebview, ...) look
            // up the legacy Theme; the bridge maps ours for them. It is
            // itself deprecated because it is meant to disappear once
            // those packages migrate.
            // ignore: deprecated_member_use
            MaterialUiCompatibilityBridge(
              child: Material(
                color: App.isLinux ? Colors.transparent : null,
                child: widget,
              ),
            ),
          );
        }
        throw ('widget is null');
      },
    );
  }
}

class InitializationFailurePage extends StatefulWidget {
  const InitializationFailurePage({
    required this.failure,
    required this.onRetry,
    super.key,
  });

  final InitializationFailure failure;
  final Future<void> Function() onRetry;

  @override
  State<InitializationFailurePage> createState() =>
      _InitializationFailurePageState();
}

class _InitializationFailurePageState extends State<InitializationFailurePage> {
  bool _retrying = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Initialization failed')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 56,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  'Venera could not open its core data. Your existing data was left in place.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  '${widget.failure.stage}: ${widget.failure.error}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _retrying
                      ? null
                      : () async {
                          setState(() => _retrying = true);
                          await widget.onRetry();
                          if (mounted) setState(() => _retrying = false);
                        },
                  icon: _retrying
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  label: Text(_retrying ? 'Retrying...' : 'Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SystemUiProvider extends StatelessWidget {
  const _SystemUiProvider(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    var brightness = Theme.of(context).brightness;
    SystemUiOverlayStyle systemUiStyle;
    if (brightness == Brightness.light) {
      systemUiStyle = SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      );
    } else {
      systemUiStyle = SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiStyle,
      child: child,
    );
  }
}
