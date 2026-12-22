import 'dart:async';

import 'package:display_mode/display_mode.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_saf/flutter_saf.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/app_update_service.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/cache_maintenance_service.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_library.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/update_schedule.dart';
import 'package:venera/foundation/startup_trace.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/app_links.dart';
import 'package:venera/utils/handle_text_share.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tag_icons.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';
import 'foundation/appdata.dart';

class InitializationFailure {
  final String stage;
  final Object error;
  final StackTrace stackTrace;

  const InitializationFailure({
    required this.stage,
    required this.error,
    required this.stackTrace,
  });
}

class StartupDeferredQueue {
  StartupDeferredQueue({
    required Future<void> firstFrame,
    void Function(String stage, Object error, StackTrace stack)? onError,
  }) : _firstFrame = firstFrame,
       _onError = onError ?? _logDeferredError;

  final Future<void> _firstFrame;
  final void Function(String stage, Object error, StackTrace stack) _onError;
  final _tasks = <({String stage, Future<void> Function() run})>[];
  final _stages = <String>{};
  Future<void>? _armedFuture;
  Future<void>? _running;
  bool _firstFrameReached = false;

  bool get firstFrameReached => _firstFrameReached;

  void add(String stage, Future<void> Function() task) {
    if (!_stages.add(stage)) return;
    _tasks.add((stage: stage, run: task));
    if (_firstFrameReached) {
      _start();
    } else {
      _arm();
    }
  }

  void _arm() {
    _armedFuture ??= _firstFrame.then(
      (_) {
        _firstFrameReached = true;
        _start();
      },
      onError: (Object error, StackTrace stack) {
        _onError('first_frame', error, stack);
      },
    );
  }

  void _start() {
    if (_running != null || !_firstFrameReached || _tasks.isEmpty) return;
    _running = _drain().whenComplete(() {
      _running = null;
      if (_tasks.isNotEmpty) _start();
      _notifyIdle();
    });
  }

  Future<void> _drain() async {
    while (_tasks.isNotEmpty) {
      final task = _tasks.removeAt(0);
      try {
        await task.run();
      } catch (error, stack) {
        _onError(task.stage, error, stack);
      }
    }
  }

  void _notifyIdle() {
    final waiter = _flushCompleter;
    if (waiter != null &&
        !waiter.isCompleted &&
        _running == null &&
        _tasks.isEmpty) {
      _flushCompleter = null;
      waiter.complete();
    }
  }

  Completer<void>? _flushCompleter;

  Future<void> flush() {
    _arm();
    final armed = _armedFuture;
    if (armed != null) {
      return armed.then((_) => _flush());
    }
    return _flush();
  }

  Future<void> _flush() {
    if (!_firstFrameReached) return Future<void>.value();
    if (_running == null && _tasks.isEmpty) return Future<void>.value();
    final completer = _flushCompleter ??= Completer<void>();
    _start();
    return completer.future;
  }
}

void _logDeferredError(String stage, Object error, StackTrace stack) {
  Log.error('init', 'deferred $stage: $error\n$stack');
}

class StartupIdleGate {
  StartupIdleGate({
    required Future<void> firstFrame,
    required Future<void> Function() waitForIdle,
  }) : _firstFrame = firstFrame,
       _waitForIdle = waitForIdle;

  final Future<void> _firstFrame;
  final Future<void> Function() _waitForIdle;
  Future<void>? _opened;

  Future<void> get opened => _opened ??= _open();

  Future<void> _open() async {
    await _firstFrame;
    await _waitForIdle();
  }
}

const _startupQuietPeriod = Duration(milliseconds: 300);

class _StartupInteractionTracker {
  _StartupInteractionTracker({Duration quiet = _startupQuietPeriod})
    : _quiet = quiet {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handleEvent);
  }

  final Duration _quiet;
  final Set<int> _active = {};
  Timer? _timer;
  Completer<void>? _quietCompleter;
  bool _disposed = false;

  void _handleEvent(PointerEvent event) {
    if (_disposed) return;
    if (event is PointerHoverEvent ||
        event is PointerAddedEvent ||
        event is PointerRemovedEvent) {
      return;
    }
    if (event is PointerDownEvent || event is PointerPanZoomStartEvent) {
      _active.add(event.pointer);
    } else if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _active.remove(event.pointer);
    }
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (_active.isNotEmpty) return;
    final completer = _quietCompleter;
    if (completer == null || completer.isCompleted) return;
    _timer = Timer(_quiet, () {
      _timer = null;
      if (_active.isEmpty && !completer.isCompleted) {
        completer.complete();
      }
    });
  }

  Future<void> waitForQuiet() {
    if (_disposed) return Future<void>.value();
    final existing = _quietCompleter;
    if (existing != null) return existing.future;
    final completer = _quietCompleter = Completer<void>();
    _restartTimer();
    return completer.future;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    final completer = _quietCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handleEvent);
  }
}

Future<void> _waitForStartupIdle() async {
  final tracker = _StartupInteractionTracker();
  try {
    await tracker.waitForQuiet();
  } finally {
    tracker.dispose();
  }
}

Future<void> _whenFirstFrameRasterized() {
  final completer = Completer<void>();
  void complete() {
    if (!completer.isCompleted) completer.complete();
  }

  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (WidgetsBinding.instance.firstFrameRasterized) {
      complete();
    } else {
      // Frame timings are reported by the engine; keep deferred work alive on
      // platforms whose first timing event never arrives.
      final fallback = Timer(const Duration(seconds: 2), complete);
      unawaited(
        WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
          fallback.cancel();
          complete();
        }),
      );
    }
  });
  // Headless mode runs init() without runApp; no frame will arrive there.
  // runApp attaches its root in a zero-duration timer, so a second timer sees
  // the attached root in the UI path and still waits for the frame.
  Timer.run(() {
    Timer.run(() {
      if (WidgetsBinding.instance.rootElement == null) complete();
    });
  });
  return completer.future;
}

Future<InitializationFailure?> init() async {
  try {
    await StartupTrace.trackAsync('app.init', App.init);
  } catch (e, s) {
    Log.error("core init", "$e\n$s");
    return InitializationFailure(
      stage: "application storage",
      error: e,
      stackTrace: s,
    );
  }

  try {
    await StartupTrace.trackAsync('app.components', App.initComponents);
  } catch (e, s) {
    Log.error("core init", "$e\n$s");
    App.closeComponents();
    return InitializationFailure(
      stage: "core databases",
      error: e,
      stackTrace: s,
    );
  }

  try {
    // Labels on the first frame call .tl and displayText synchronously, so
    // AppTranslation and OpenCC cannot be guarded lazily without editing them.
    await StartupTrace.trackAsync(
      'resources',
      () => Future.wait([
        StartupTrace.trackAsync('translations', AppTranslation.init),
        StartupTrace.trackAsync('opencc', OpenCC.init),
      ]),
    );
  } catch (e, s) {
    Log.error("init", "$e\n$s");
  }
  final taskHistory = appdata.implicitData['backgroundTaskHistory'];
  BackgroundTasks.instance.configure(
    history: taskHistory is Map ? Map<String, dynamic>.from(taskHistory) : {},
    persist: () {
      appdata.implicitData['backgroundTaskHistory'] =
          BackgroundTasks.instance.history;
      appdata.writeImplicitData();
    },
  );

  final firstFrame = _whenFirstFrameRasterized();
  final deferred = StartupDeferredQueue(firstFrame: firstFrame);
  // Home, Favorites and an empty Explore render no tag chips on the first
  // frame; their maps start empty and fill here before source content loads.
  final tagResourcesReady = Completer<void>();
  deferred.add('cookie_jar', () async {
    await StartupTrace.trackAsync(
      'cookie_jar',
      SingleInstanceCookieJar.createInstance,
    );
  });
  deferred.add('network_favorite_status', () async {
    StartupTrace.trackSync('app.network_favorite_status', () {
      NetworkFavoriteStatusManager().init(
        '${App.dataPath}/online_favorite_cache.json',
      );
    });
  });
  deferred.add('tag_resources', () async {
    try {
      await StartupTrace.trackAsync(
        'resources_deferred',
        () => Future.wait([
          StartupTrace.trackAsync('tags', TagsTranslation.readData),
          StartupTrace.trackAsync('tag_icons', TagIcons.readData),
        ]),
      );
    } finally {
      if (!tagResourcesReady.isCompleted) tagResourcesReady.complete();
    }
  });
  deferred.add('favorites_maintenance', () async {
    await StartupTrace.trackAsync(
      'favorites_maintenance',
      App.favorites.completeDeferredInitialization,
    );
  });
  deferred.add('cache_manager', () async {
    final manager = StartupTrace.trackSync('cache_manager', () {
      final manager = CacheManager();
      manager.setLimitSize(appdata.settings['cacheSize']);
      return manager;
    });
    StartupTrace.observe('cache_reconcile', manager.ready);
    try {
      CacheMaintenanceService.instance.start();
    } catch (error, stack) {
      Log.error('Cache maintenance', error, stack);
    }
  });

  _sourceStartGate = StartupIdleGate(
    firstFrame: firstFrame,
    waitForIdle: () async {
      await _waitForStartupIdle();
      await tagResourcesReady.future;
    },
  );
  final sourcesInitialization = _ensureComicSourcesInitialized();
  StartupTrace.observe('background_sources', sourcesInitialization);
  unawaited(
    sourcesInitialization.catchError((Object error, StackTrace stack) {
      Log.error('comic source init', error, stack);
    }),
  );
  if (App.isAndroid) {
    unawaited(AppUpdateService.instance.restore());
    handleLinks(sourcesInitialization);
    handleTextShare();
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (e) {
      Log.error("Display Mode", "Failed to set high refresh rate: $e");
    }
  }
  FlutterError.onError = (details) {
    Log.error("Unhandled Exception", "${details.exception}\n${details.stack}");
  };
  if (App.isWindows) {
    // Report to the monitor thread that the app is running
    // https://github.com/venera-app/venera/issues/343
    Timer.periodic(const Duration(seconds: 1), (_) {
      const methodChannel = MethodChannel('venera/method_channel');
      methodChannel.invokeMethod("heartBeat");
    });
  }
  return null;
}

final _comicSourcesInitialization = RetryableInitialization();
final _safInitialization = RetryableInitialization();
Future<void>? _sourceUpdateCheck;
bool _sourceManagerAttempted = false;
late StartupIdleGate _sourceStartGate;

Future<void> _ensureComicSourcesInitialized() =>
    _comicSourcesInitialization.run(_initComicSources);

Future<void> _initComicSources() async {
  await StartupTrace.trackAsync(
    'source_start_gate',
    () => _sourceStartGate.opened,
  );
  await BackgroundTasks.instance.run<
    void
  >('source-initialization', "Initialize comic sources".tl, (task) async {
    task.update(total: 3, message: "Preparing source runtime".tl);
    await StartupTrace.trackAsync(
      'source_runtime',
      () => Future.wait([
        ensureRHttpInitialized(),
        _safInitialization.run(() => SAFTaskWorker().init()),
      ]),
    );
    // JsEngine currently logs some initialization exceptions internally.
    // Verify the bootstrap before declaring readiness, and discard a broken
    // runtime so a later attempt can genuinely recreate it.
    final engine = JsEngine();
    try {
      await StartupTrace.trackAsync('source_js_engine', () async {
        await engine.init();
        if (engine.runCode(
              "typeof ComicSource !== 'undefined' && typeof ComicSource.sources === 'object'",
            ) !=
            true) {
          throw StateError('Comic source runtime initialization failed');
        }
      });
    } catch (_) {
      engine.dispose();
      rethrow;
    }
    task.update(completed: 1, message: "Loading comic sources".tl);
    final manager = ComicSourceManager();
    final retry = _sourceManagerAttempted;
    _sourceManagerAttempted = true;
    if (retry) {
      await StartupTrace.trackAsync('source_manager', manager.reload);
    } else {
      await StartupTrace.trackAsync('source_manager', manager.init);
    }
    task.update(completed: 2);
    _checkOldConfigs();
    await App.local.restoreDownloadingTasksAsync();
    manager.notifyStateChange();
    task.update(completed: 3, message: '');
  });
}

void _checkOldConfigs() {
  if (appdata.settings['searchSources'] == null) {
    appdata.settings['searchSources'] = ComicSource.all()
        .where((e) => e.searchPageData != null)
        .map((e) => e.key)
        .toList();
  }

  if (appdata.implicitData['webdavAutoSync'] == null) {
    var webdavConfig = appdata.settings['webdav'];
    if (webdavConfig is List &&
        webdavConfig.length == 3 &&
        webdavConfig.whereType<String>().length == 3) {
      appdata.implicitData['webdavAutoSync'] = true;
    } else {
      appdata.implicitData['webdavAutoSync'] = false;
    }
    appdata.writeImplicitData();
  }

  if (appdata.settings['comicSourceListUrl'].toString().contains(
    "git.nyne.dev",
  )) {
    const migratedUrl =
        "https://cdn.jsdelivr.net/gh/venera-app/venera-configs@main/index.json";
    final oldUrl = appdata.settings['comicSourceListUrl'].toString();
    final oldLibrary = findLibraryByUrl(
      ComicSourceLibraryManager.all(),
      oldUrl,
    );
    if (oldLibrary != null) {
      ComicSourceLibraryManager.edit(oldLibrary.id, url: migratedUrl);
    } else {
      appdata.settings['comicSourceListUrl'] = migratedUrl;
      ComicSourceLibraryManager.migrateLegacy();
      appdata.saveData();
    }
  }
}

Future<void> _checkAppUpdates() async {
  // Turning this off must not consume the next successful-check interval.
  if (appdata.settings['checkUpdateOnStart'] != true) return;
  if (!isUpdateCheckDue(
    now: DateTime.now(),
    checkRecord: BackgroundTasks.instance.history['app-update-check'],
  )) {
    return;
  }
  await checkUpdateUi(false, true);
}

void checkUpdates() {
  unawaited(_checkAppUpdates());
  checkSourceUpdates();
}

void checkSourceUpdates({bool automatic = false}) {
  final optedIn = appdata.settings['autoUpdateComicSources'] == true;
  if (automatic && !optedIn && _comicSourcesInitialization.isInitialized) {
    return;
  }
  if (_sourceUpdateCheck != null) return;
  _sourceUpdateCheck =
      () async {
            final tasks = BackgroundTasks.instance;
            // Initial startup always tries once. Subsequent resume/hourly calls wait
            // after a failure rather than continually retrying a broken runtime.
            if (!_comicSourcesInitialization.isInitialized &&
                !_comicSourcesInitialization.isRunning &&
                !isUpdateCheckDue(
                  now: DateTime.now(),
                  checkRecord: tasks.history['source-initialization'],
                  successInterval: Duration.zero,
                )) {
              return;
            }
            await _ensureComicSourcesInitialized();
            if (automatic &&
                appdata.settings['autoUpdateComicSources'] != true) {
              return;
            }
            if (ComicSource.all().isEmpty) return;
            if (tasks.latest('source-update-all')?.isRunning == true) return;
            if (!isUpdateCheckDue(
              now: DateTime.now(),
              checkRecord: tasks.history['source-check'],
              applicationRecord: tasks.history['source-update-all'],
              hasPendingApplications:
                  ComicSourcePage.automaticUpdateKeys().isNotEmpty,
            )) {
              return;
            }
            await ComicSourcePage.runStartupUpdates();
          }()
          .catchError((Object error, StackTrace stack) {
            Log.error('Automatic source update', error, stack);
          })
          .whenComplete(() => _sourceUpdateCheck = null);
}
