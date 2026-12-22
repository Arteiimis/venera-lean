import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:venera/foundation/history.dart';

import 'appdata.dart';
import 'favorites.dart';
import 'local.dart';
import 'read_later.dart';
import 'startup_trace.dart';

export "widget_utils.dart";
export "context.dart";

class _App {
  final version = "2026.12.10";

  bool get isAndroid => Platform.isAndroid;

  bool get isIOS => Platform.isIOS;

  bool get isWindows => Platform.isWindows;

  bool get isLinux => Platform.isLinux;

  bool get isMacOS => Platform.isMacOS;

  bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  bool get isMobile => Platform.isAndroid || Platform.isIOS;

  // Whether the app has been initialized.
  // If current Isolate is main Isolate, this value is always true.
  bool isInitialized = false;

  Locale get locale {
    Locale deviceLocale = PlatformDispatcher.instance.locale;
    if (deviceLocale.languageCode == "zh" &&
        deviceLocale.scriptCode == "Hant") {
      deviceLocale = const Locale("zh", "TW");
    }
    if (appdata.settings['language'] != 'system') {
      return Locale(
        appdata.settings['language'].split('-')[0],
        appdata.settings['language'].split('-')[1],
      );
    }
    return deviceLocale;
  }

  late String dataPath;
  late String cachePath;
  String? externalStoragePath;

  final rootNavigatorKey = GlobalKey<NavigatorState>();

  GlobalKey<NavigatorState>? mainNavigatorKey;

  BuildContext get rootContext => rootNavigatorKey.currentContext!;

  final Appdata data = appdata;

  final HistoryManager history = HistoryManager();

  final LocalFavoritesManager favorites = LocalFavoritesManager();

  final LocalManager local = LocalManager();

  final ReadLaterManager readLater = ReadLaterManager();

  void rootPop() {
    rootNavigatorKey.currentState?.maybePop();
  }

  void pop() {
    if (rootNavigatorKey.currentState?.canPop() ?? false) {
      rootNavigatorKey.currentState?.pop();
    } else if (mainNavigatorKey?.currentState?.canPop() ?? false) {
      mainNavigatorKey?.currentState?.pop();
    }
  }

  Future<void> init() async {
    cachePath = await StartupTrace.trackAsync(
      'app.cache_path',
      () async => (await getApplicationCacheDirectory()).path,
    );
    dataPath = await StartupTrace.trackAsync(
      'app.data_path',
      () async => (await getApplicationSupportDirectory()).path,
    );
    if (isAndroid) {
      externalStoragePath = await StartupTrace.trackAsync(
        'app.external_storage_path',
        () async => (await getExternalStorageDirectory())!.path,
      );
    }
    isInitialized = true;
  }

  Future<void> initComponents() async {
    // Keep core storage initialization ordered so a failed component cannot
    // race a retry while the other database handles are still opening.
    await StartupTrace.trackAsync('app.data', data.init);
    await StartupTrace.trackAsync('app.history', history.init);
    await StartupTrace.trackAsync('app.favorites', favorites.initForStartup);
    await StartupTrace.trackAsync('app.local', local.init);
    await StartupTrace.trackAsync('app.read_later', readLater.init);
  }

  void closeComponents() {
    readLater.close();
    local.close();
    favorites.close();
    history.close();
  }

  VoidCallback? _forceRebuildHandler;
  VoidCallback? _rebuildTreeHandler;

  void registerForceRebuild(VoidCallback handler) {
    _forceRebuildHandler = handler;
  }

  void registerRebuildTree(VoidCallback handler) {
    _rebuildTreeHandler = handler;
  }

  // Theme and MaterialApp configuration reach descendants through inherited
  // widgets, so a root-only rebuild no longer needs to dirty every element.
  void forceRebuild() {
    _forceRebuildHandler?.call();
  }

  // `.tl` reads the global App.locale and OpenCC reads settings directly, so
  // widgets using them hold no inherited dependency; only these global toggles
  // still need every element marked dirty.
  void forceRebuildTree() {
    (_rebuildTreeHandler ?? _forceRebuildHandler)?.call();
  }
}

// ignore: non_constant_identifier_names
final App = _App();
