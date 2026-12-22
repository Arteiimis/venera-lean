import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/background_tasks.dart';
import 'package:venera/foundation/background_tasks.dart';
import 'package:venera/foundation/source_update_service.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/availability.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/image_provider/reader_image.dart';
import 'package:venera/foundation/comic_source/source_library.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/pages/webview.dart';
import 'package:venera/pages/comic_source_page/source_editor_page.dart';
import 'package:venera/pages/source_binding_page.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/atomic_file.dart';
import 'package:venera/utils/translations.dart';

part 'source_check.dart';

typedef _CatalogSource = ({String version, String? url, String? fileName});

class ComicSourcePage extends StatelessWidget {
  const ComicSourcePage({super.key});

  static Future<bool> update(
    ComicSource source, [
    bool showLoading = true,
    String? candidateUrl,
    bool Function()? canApply,
  ]) async {
    if (!showLoading) {
      return _updateSource(
        source,
        candidateUrl: candidateUrl,
        canApply: canApply,
      );
    }
    final key = 'source-update:${source.key}';
    final future = BackgroundTasks.instance.run<bool>(
      key,
      '${"Update".tl}: ${source.name}',
      (task) async {
        if (task.cancelRequested) return false;
        task.update(total: 1);
        try {
          final updated = await _updateSource(
            source,
            candidateUrl: candidateUrl,
            task: task,
            canApply: canApply,
          );
          if (!updated && !task.cancelRequested) {
            task.addError("Update was not applied".tl);
          }
          task.update(completed: updated ? 1 : 0);
          return updated;
        } finally {
          task.onCancel = null;
          ComicSourceManager().notifyStateChange();
        }
      },
      cancellable: true,
    );
    unawaited(
      showBackgroundTask(
        App.rootContext,
        BackgroundTasks.instance.latest(key)!,
      ),
    );
    try {
      return await future;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _updateSource(
    ComicSource source, {
    String? candidateUrl,
    BackgroundTask? task,
    bool Function()? canApply,
  }) async {
    if (task?.cancelRequested == true) return false;
    final manager = ComicSourceManager();
    if (!manager.tryStartUpdate(source.key)) {
      Log.info("ComicSource", "Update already running: ${source.key}");
      return false;
    }
    // Only attach cancellation after acquiring this source's update lock.
    // A second job must not cancel a source owned by another update.
    if (task != null) {
      task.onCancel = () => manager.cancelUpdate(source.key);
    }
    final downloadUrl =
        candidateUrl ?? manager.updateUrlFor(source.key) ?? source.url;
    final initialProvenance = manager.provenanceFor(source.key);
    if (!isHttpSourceUrl(downloadUrl)) {
      if (task != null) task.onCancel = null;
      manager.finishUpdate(source.key);
      throw Exception("Invalid url config");
    }
    ComicSourceParser? parser;
    try {
      manager.setUpdateState(source.key, ComicSourceUpdateState.downloading);
      Log.info(
        "ComicSource",
        "Update start: ${source.key} v${source.version} ${MyLogInterceptor.safeUrl(source.url)}",
      );
      // jsDelivr aggressively caches @main files. A cache-busting query is
      // required here because the source URL itself intentionally stays
      // stable for future updates.
      final selectedUri = Uri.parse(downloadUrl);
      var sourceUrl = selectedUri
          .replace(
            queryParameters: {
              ...selectedUri.queryParameters,
              "venera_update": DateTime.now().millisecondsSinceEpoch.toString(),
            },
          )
          .toString();
      if (sourceUrl.startsWith("https://cdn.jsdelivr.net/gh/")) {
        sourceUrl = sourceUrl
            .replaceFirst(
              "https://cdn.jsdelivr.net/gh/",
              "https://raw.githubusercontent.com/",
            )
            .replaceFirst("@", "/");
      }
      Log.info(
        "ComicSource",
        "Fetching source content: ${MyLogInterceptor.safeUrl(sourceUrl)}",
      );
      var res = await AppDio().get<String>(
        sourceUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: {"cache-time": "no"},
        ),
      );
      Log.info(
        "ComicSource",
        "Downloaded ${source.key}: status=${res.statusCode}, bytes=${res.data?.length ?? 0}",
      );
      if (res.statusCode == null ||
          res.statusCode! < 200 ||
          res.statusCode! >= 300 ||
          res.data == null ||
          res.data!.trim().isEmpty) {
        throw Exception('Source download failed with status ${res.statusCode}');
      }
      if (task?.cancelRequested == true ||
          manager.isUpdateCancelled(source.key)) {
        manager.setUpdateState(source.key, ComicSourceUpdateState.canceled);
        return false;
      }
      final target = io.File(source.filePath);
      final temp = io.File('${target.path}.update.tmp');
      final backup = io.File('${target.path}.update.bak');
      Log.info("ComicSource", "Parsing ${source.key}");
      manager.setUpdateState(source.key, ComicSourceUpdateState.parsing);
      final currentParser = ComicSourceParser();
      parser = currentParser;
      final candidate = await currentParser.parse(
        res.data!,
        source.filePath,
        allowExistingKey: true,
        registerSource: false,
      );
      if (task?.cancelRequested == true ||
          manager.isUpdateCancelled(source.key)) {
        manager.setUpdateState(source.key, ComicSourceUpdateState.canceled);
        return false;
      }
      if (candidate.key != source.key) {
        throw ComicSourceParseException(
          'Source key changed from ${source.key} to ${candidate.key}',
        );
      }
      Log.info("ComicSource", "Writing ${source.key}: ${source.filePath}");
      manager.setUpdateState(source.key, ComicSourceUpdateState.writing);
      await temp.writeAsString(res.data!, flush: true);
      if (task?.cancelRequested == true ||
          manager.isUpdateCancelled(source.key)) {
        manager.setUpdateState(source.key, ComicSourceUpdateState.canceled);
        return false;
      }
      final currentProvenance = manager.provenanceFor(source.key);
      if (canApply?.call() == false ||
          !identical(ComicSource.find(source.key), source) ||
          currentProvenance?.originId != initialProvenance?.originId ||
          currentProvenance?.sourceFileName !=
              initialProvenance?.sourceFileName) {
        throw StateError('Source or library binding changed while updating');
      }
      await atomicReplaceWithBackup(
        target: target,
        temporary: temp,
        backup: backup,
      );
      currentParser.registerParsedSource();
      manager.replace(candidate);
      unawaited(SourceCheckManager.instance.check(candidate));
      manager.setUpdateUrl(source.key, downloadUrl);
      manager.removeAvailableUpdate(source.key);
      manager.setUpdateState(source.key, ComicSourceUpdateState.success);
      Log.info("ComicSource", "Update success: ${source.key}");
      return true;
    } catch (e) {
      Log.error("ComicSource", "Update failed: ${source.key}\n$e");
      if (task?.cancelRequested == true ||
          manager.isUpdateCancelled(source.key)) {
        manager.setUpdateState(source.key, ComicSourceUpdateState.canceled);
        return false;
      }
      manager.setUpdateState(source.key, ComicSourceUpdateState.failed);
      rethrow;
    } finally {
      if (task != null) task.onCancel = null;
      parser?.discardParsedSource();
      await io.File('${source.filePath}.update.tmp').deleteIgnoreError();
      manager.finishUpdate(source.key);
    }
  }

  static Future<int> checkComicSourceUpdate({
    Future<List<dynamic>> Function(ComicSourceLibrary library)? loadCatalog,
  }) => BackgroundTasks.instance.run<int>(
    'source-check',
    "Check source libraries".tl,
    (task) async {
      final count = await _checkComicSourceUpdate(
        task,
        loadCatalog: loadCatalog,
      );
      task.update(
        message: count < 0
            ? ''
            : '@n source updates available'.tlParams({'n': count}),
      );
      if (count > 0) {
        final updates = ComicSourceManager().availableUpdates;
        task.resultLabel = "Updates".tl;
        task.onOpenResult = () => showSourceUpdateDialog(updates);
      }
      return count;
    },
  );

  static Future<int> _checkComicSourceUpdate(
    BackgroundTask task, {
    Future<List<dynamic>> Function(ComicSourceLibrary library)? loadCatalog,
  }) async {
    ComicSourceManager().clearUpdateCandidates();
    ComicSourceLibraryManager.migrateLegacy();
    final libraries = ComicSourceLibraryManager.enabled();
    if (libraries.isEmpty) return 0;

    final catalogs = <String, Map<String, List<_CatalogSource>>>{};
    final offeredBy = <String, List<String>>{};
    final succeeded = <String>{};
    bool isCurrentLibrary(ComicSourceLibrary library) {
      final current = ComicSourceLibraryManager.find(library.id);
      return current?.enabled == true && current?.url == library.url;
    }

    task.update(total: libraries.length);
    var checked = 0;
    for (final library in libraries) {
      task.update(message: library.name);
      try {
        Log.info(
          "ComicSource",
          "Checking source library ${library.name}: "
              "${MyLogInterceptor.safeUrl(library.url)}",
        );
        final List<dynamic> raw;
        if (loadCatalog != null) {
          raw = await loadCatalog(library);
        } else {
          final response = await AppDio().get<String>(
            library.url,
            options: Options(headers: {"cache-time": "no"}),
          );
          if (response.statusCode != 200 || response.data == null) {
            throw StateError(
              'Source catalog request failed: ${response.statusCode}',
            );
          }
          final decoded = jsonDecode(response.data!);
          if (decoded is! List) {
            throw const FormatException('Invalid source catalog');
          }
          raw = decoded;
        }
        if (!isCurrentLibrary(library)) {
          throw StateError('Source library settings changed while checking');
        }
        final catalog = <String, List<_CatalogSource>>{};
        for (final entry in raw.whereType<Map>()) {
          final key = entry['key']?.toString();
          final version = entry['version']?.toString();
          if (key == null || version == null) continue;
          final downloadUrl = resolveSourceDownloadUrl(
            url: entry['url']?.toString(),
            fileName: entry['fileName']?.toString(),
            listUrl: library.url,
          );
          final resolvedFileName = downloadUrl == null
              ? entry['fileName']?.toString()
              : Uri.tryParse(downloadUrl)?.pathSegments.lastOrNull;
          (catalog[key] ??= <_CatalogSource>[]).add((
            version: version,
            url: downloadUrl,
            fileName: resolvedFileName,
          ));
          final providers = offeredBy[key] ??= <String>[];
          if (!providers.contains(library.id)) providers.add(library.id);
        }
        catalogs[library.id] = catalog;
        succeeded.add(library.id);
        ComicSourceLibraryManager.markChecked(library.id);
      } catch (e, s) {
        Log.error("ComicSource", "${library.name}: $e", s);
        task.addError('${library.name}: $e');
      } finally {
        task.update(completed: ++checked);
      }
    }
    for (final library in libraries) {
      if (succeeded.contains(library.id) && !isCurrentLibrary(library)) {
        succeeded.remove(library.id);
        task.addError(
          '${library.name}: Source library settings changed while checking',
        );
      }
    }
    for (final providers in offeredBy.values) {
      providers.removeWhere((id) => !succeeded.contains(id));
    }
    if (succeeded.isEmpty) return -1;

    final manager = ComicSourceManager();
    final updates = <String, String>{};
    final provenanceUpdates = <String, SourceProvenance>{};
    for (final source in ComicSource.all()) {
      final provenance =
          manager.provenanceFor(source.key) ?? SourceProvenance();
      final origin = provenance.originId == null
          ? null
          : ComicSourceLibraryManager.find(provenance.originId!);
      String? updateLibraryId;
      if (origin != null &&
          succeeded.contains(origin.id) &&
          catalogs[origin.id]?.containsKey(source.key) == true) {
        updateLibraryId = origin.id;
      } else if (origin != null) {
        updateLibraryId = null;
      } else {
        updateLibraryId = offeredBy[source.key]?.firstOrNull;
      }

      final offered = offeredBy[source.key];
      if (offered != null || succeeded.isNotEmpty) {
        final ids = <String>[];
        for (final id in provenance.libraryIds) {
          final library = ComicSourceLibraryManager.find(id);
          if (library != null && library.enabled && !ids.contains(id)) {
            ids.add(id);
          }
        }
        for (final id in offered ?? const <String>[]) {
          if (!ids.contains(id)) ids.add(id);
        }
        provenance.libraryIds = ids;
        provenance.updateLibraryId = updateLibraryId;
        provenanceUpdates[source.key] = provenance;
      }

      final candidates = updateLibraryId == null
          ? null
          : catalogs[updateLibraryId]?[source.key];
      final localFileName = io.File(source.filePath).uri.pathSegments.last;
      final preferredFileName = provenance.sourceFileName ?? localFileName;
      _CatalogSource? selected;
      if (candidates != null) {
        selected = candidates.firstWhereOrNull(
          (entry) => entry.fileName == preferredFileName,
        );
        if (selected == null &&
            provenance.sourceFileName == null &&
            candidates.isNotEmpty) {
          selected = candidates.first;
          for (final candidate in candidates.skip(1)) {
            try {
              if (compareSemVer(candidate.version, selected!.version)) {
                selected = candidate;
              }
            } catch (_) {}
          }
        }
      }
      if (selected != null) {
        if (selected.fileName == preferredFileName &&
            provenance.sourceFileName == null) {
          provenance.sourceFileName = preferredFileName;
          provenanceUpdates[source.key] = provenance;
        }
        if (selected.url != null) {
          manager.setUpdateUrl(source.key, selected.url!);
        }
        try {
          if (compareSemVer(selected.version, source.version)) {
            updates[source.key] = selected.version;
          }
        } catch (e) {
          Log.warning("ComicSource", "Invalid version for ${source.key}: $e");
          task.addError('${source.name}: $e');
        }
      }
    }
    ComicSourceLibraryManager.setProvenanceBatch(provenanceUpdates);
    manager.setAvailableUpdates(updates);
    Log.info("ComicSource", "Source check complete: ${updates.length} updates");
    return updates.length;
  }

  static Future<void> runStartupUpdates() async {
    try {
      await checkComicSourceUpdate();
      if (appdata.settings['autoUpdateComicSources'] == true &&
          automaticUpdateKeys().isNotEmpty) {
        await updateAll(automatic: true);
      }
    } catch (error, stack) {
      Log.error(
        'ComicSource',
        'Background source update failed: $error',
        stack,
      );
    }
  }

  static List<String> automaticUpdateKeys() {
    final manager = ComicSourceManager();
    return manager.availableUpdates.keys.where((key) {
      final provenance = manager.provenanceFor(key);
      final origin = provenance?.originId;
      return origin != null &&
          provenance!.updateLibraryId == origin &&
          ComicSourceLibraryManager.find(origin)?.enabled == true;
    }).toList();
  }

  static Future<SourceUpdateResult> updateAll({bool automatic = false}) {
    final manager = ComicSourceManager();
    final keys = automatic
        ? automaticUpdateKeys()
        : manager.availableUpdates.keys.toList();
    final urls = {for (final key in keys) key: manager.updateUrlFor(key)};
    return runSourceUpdates(
      keys: keys,
      name: (key) => ComicSource.find(key)?.name ?? key,
      cancel: (_) {},
      update: (key) async {
        // Re-evaluate bindings because catalogs/settings may change while a
        // previous script is downloading. Auto-update never adopts a library.
        if (automatic &&
            (appdata.settings['autoUpdateComicSources'] != true ||
                !automaticUpdateKeys().contains(key))) {
          return false;
        }
        if (!manager.availableUpdates.containsKey(key) ||
            manager.updateUrlFor(key) != urls[key]) {
          throw StateError('Source update candidates changed; check again');
        }
        final source = ComicSource.find(key);
        if (source == null) throw StateError('Source is no longer available');
        return _updateSource(
          source,
          task: BackgroundTasks.instance.latest('source-update-all'),
          canApply: () {
            return manager.updateUrlFor(key) == urls[key] &&
                (!automatic ||
                    (appdata.settings['autoUpdateComicSources'] == true &&
                        automaticUpdateKeys().contains(key)));
          },
        );
      },
      onFinished: (result) async {
        final history = appdata.implicitData['comicSourceUpdateHistory'] is List
            ? List<dynamic>.from(
                appdata.implicitData['comicSourceUpdateHistory'],
              )
            : <dynamic>[];
        history.insert(0, {
          'time': DateTime.now().millisecondsSinceEpoch,
          'total': result.total,
          'success': result.succeeded,
          'failed': result.errors.length,
          'canceled': result.cancelled,
          'errors': result.errors,
        });
        if (history.length > 20) history.removeRange(20, history.length);
        appdata.implicitData['comicSourceUpdateHistory'] = history;
        appdata.writeImplicitData();
        ComicSourceManager().notifyStateChange();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: const _Body());
  }
}

class _Body extends StatefulWidget {
  const _Body();

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  var url = "";

  final _rows = <String, _SourceRowEntry>{};
  var _order = <String>[];
  final _orderIndex = <String, int>{};

  void _onSourcesChanged() {
    if (!mounted) return;
    if (_syncSources()) setState(() {});
  }

  bool _syncSources() {
    final manager = ComicSourceManager();
    final sources = manager.all();
    final updates = manager.availableUpdates;
    final updateStates = manager.updateStates;
    final libraries = {
      for (final library in ComicSourceLibraryManager.all())
        library.id: library,
    };
    final nextOrder = <String>[];
    final nextRows = <String, _SourceRowEntry>{};
    var changed = false;
    for (final source in sources) {
      nextOrder.add(source.key);
      final snapshot = _snapshotFor(source, updates, updateStates, libraries);
      final previous = _rows[source.key];
      if (previous != null && previous.snapshot.sameContent(snapshot)) {
        nextRows[source.key] = previous;
        continue;
      }
      changed = true;
      nextRows[source.key] = _SourceRowEntry(
        snapshot: snapshot,
        revision: (previous?.revision ?? 0) + 1,
        widget: _ComicSourceItem(
          key: ValueKey(source.key),
          snapshot: snapshot,
          edit: edit,
          update: update,
          delete: delete,
        ),
      );
    }
    if (!_sameOrder(_order, nextOrder) || _rows.length != nextRows.length) {
      changed = true;
    }
    _rows
      ..clear()
      ..addAll(nextRows);
    _order = nextOrder;
    _orderIndex
      ..clear()
      ..addEntries([
        for (var i = 0; i < nextOrder.length; i++) MapEntry(nextOrder[i], i),
      ]);
    return changed;
  }

  _SourceRowSnapshot _snapshotFor(
    ComicSource source,
    Map<String, String> updates,
    Map<String, ComicSourceUpdateState> updateStates,
    Map<String, ComicSourceLibrary> libraries,
  ) {
    final newVersion = updates[source.key];
    return _SourceRowSnapshot(
      source: source,
      newVersion: newVersion,
      hasUpdate:
          newVersion != null && compareSemVer(newVersion, source.version),
      updateState: updateStates[source.key],
      provenanceText: _provenanceText(source, libraries),
    );
  }

  String? _provenanceText(
    ComicSource source,
    Map<String, ComicSourceLibrary> libraries,
  ) {
    final provenance = ComicSourceManager().provenanceFor(source.key);
    if (provenance?.originId case final originId?) {
      final origin = libraries[originId];
      if (origin == null) return "Source library removed".tl;
      final others = provenance!.libraryIds
          .where((id) => id != originId)
          .length;
      return others == 0
          ? "From @lib".tlParams({"lib": origin.name})
          : "From @lib and @n more".tlParams({"lib": origin.name, "n": others});
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _syncSources();
    ComicSourceManager().addListener(_onSourcesChanged);
  }

  @override
  void dispose() {
    ComicSourceManager().removeListener(_onSourcesChanged);
    super.dispose();
  }

  int? _findSourceIndex(Key key) =>
      key is ValueKey<String> ? _orderIndex[key.value] : null;

  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(
          title: Text('Comic Source'.tl),
          style: AppbarStyle.shadow,
          actions: [
            Tooltip(
              message: 'Reorder'.tl,
              child: IconButton(
                icon: const Icon(Icons.reorder),
                onPressed: () => _showReorderDialog(context),
              ),
            ),
            Tooltip(
              message: 'Sort by name'.tl,
              child: IconButton(
                icon: const Icon(Icons.sort_by_alpha),
                onPressed: _sortByName,
              ),
            ),
          ],
        ),
        buildCard(context),
        SliverList.builder(
          itemCount: _order.length,
          findChildIndexCallback: _findSourceIndex,
          itemBuilder: (context, index) => _rows[_order[index]]!.widget,
        ),
        SliverPadding(padding: EdgeInsets.only(bottom: context.padding.bottom)),
      ],
    );
  }

  void _sortByName() {
    final sources = ComicSource.all();
    final keys = [for (final source in sources) source.key];
    final names = {
      for (final source in sources) source.key: source.name.toLowerCase(),
    };
    keys.sort((a, b) => names[a]!.compareTo(names[b]!));
    if (_sameOrder(keys, _order)) return;
    unawaited(ComicSourceManager().sortByName());
  }

  void _showReorderDialog(BuildContext context) {
    var keys = ComicSourceManager().all().map((source) => source.key).toList();
    showAppDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Reorder comic sources'.tl),
          content: SizedBox(
            width: 420,
            height: 420,
            child: SmoothScrollProvider(
              builder: (context, controller, physics) =>
                  ReorderableListView.builder(
                    scrollController: controller,
                    physics: physics,
                    itemCount: keys.length,
                    onReorderItem: (oldIndex, newIndex) {
                      setState(() {
                        final key = keys.removeAt(oldIndex);
                        keys.insert(newIndex, key);
                      });
                    },
                    itemBuilder: (context, index) {
                      final source = ComicSource.find(keys[index]);
                      return ListTile(
                        key: ValueKey(keys[index]),
                        leading: const Icon(Icons.drag_handle),
                        title: Text(source?.name ?? keys[index]),
                      );
                    },
                  ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('Cancel'.tl),
            ),
            FilledButton(
              onPressed: () async {
                if (!_sameOrder(
                  keys,
                  ComicSourceManager()
                      .all()
                      .map((source) => source.key)
                      .toList(),
                )) {
                  await ComicSourceManager().setOrder(keys);
                }
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: Text('Confirm'.tl),
            ),
          ],
        ),
      ),
    );
  }

  void delete(ComicSource source) {
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      content: "Delete comic source '@n' ?".tlParams({"n": source.name}),
      btnColor: context.colorScheme.error,
      onConfirm: () {
        var file = File(source.filePath);
        file.delete();
        ComicSourceManager().remove(source.key);
        NetworkFavoriteStatusManager().clearSource(source.key);
        SourceCheckManager.instance.clear(source.key);
        _validatePages();
        ComicSourceManager().notifyStateChange();
      },
    );
  }

  void edit(ComicSource source) async {
    if (App.isDesktop) {
      try {
        await Process.run("code", [source.filePath], runInShell: true);
        await showAppDialog(
          context: App.rootContext,
          builder: (context) => AlertDialog(
            title: const Text("Reload Configs"),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("cancel"),
              ),
              TextButton(
                onPressed: () async {
                  await ComicSourceManager().reload();
                  ComicSourceManager().notifyStateChange();
                },
                child: const Text("continue"),
              ),
            ],
          ),
        );
        return;
      } catch (e) {
        // ignore: empty_catches
      }
    }
    context.to(
      () => ComicSourceEditorPage(source.filePath, () async {
        await ComicSourceManager().reload();
        setState(() {});
      }),
    );
  }

  void update(ComicSource source, [bool showLoading = true]) {
    ComicSourcePage.update(source, showLoading);
  }

  Widget buildCard(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text("Add comic source".tl),
              leading: const Icon(Icons.dashboard_customize),
            ),
            TextField(
              decoration: InputDecoration(
                hintText: "URL",
                border: const UnderlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                suffix: IconButton(
                  onPressed: () => handleAddSource(url),
                  icon: const Icon(Icons.check),
                ),
              ),
              onChanged: (value) {
                url = value;
              },
              onSubmitted: handleAddSource,
            ).paddingHorizontal(16).paddingBottom(8),
            ListenableBuilder(
              listenable: Listenable.merge([
                appdata.settings,
                ComicSourceManager(),
              ]),
              builder: (context, _) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.library_books_outlined),
                    label: Text("Source libraries".tl),
                    onPressed: () =>
                        context.to(() => const SourceLibrariesPage()),
                  ),
                  FilledButton.tonalIcon(
                    icon: Icon(Icons.file_open_outlined),
                    label: Text("Use a config file".tl),
                    onPressed: _selectFile,
                  ),
                  FilledButton.tonalIcon(
                    icon: Icon(Icons.help_outline),
                    label: Text("Help".tl),
                    onPressed: help,
                  ),
                  const _CheckUpdatesButton(),
                  if (ComicSourceManager().availableUpdates.isNotEmpty)
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.system_update_alt),
                      label: Text("Update all".tl),
                      onPressed: showSourceUpdateDialog,
                    ),
                  if (ComicSource.all().any(
                    (source) => ComicSourceLibraryManager.isUnbound(source.key),
                  ))
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.link),
                      label: Text('Manual binding'.tl),
                      onPressed: () =>
                          context.to(() => const SourceBindingPage()),
                    ),
                ],
              ),
            ).paddingHorizontal(12).paddingVertical(8),
            const TaskStatusText(taskKey: 'source-check').paddingHorizontal(16),
            const TaskStatusText(
              taskKey: 'source-update-all',
            ).paddingHorizontal(16),
            ListenableBuilder(
              listenable: appdata.settings,
              builder: (context, _) => SwitchListTile(
                title: Text("Automatically update comic sources".tl),
                subtitle: Text(
                  "Only update sources from their bound libraries".tl,
                ),
                value: appdata.settings['autoUpdateComicSources'] == true,
                onChanged: (value) {
                  appdata.settings['autoUpdateComicSources'] = value;
                  unawaited(appdata.saveData());
                  if (value) unawaited(ComicSourcePage.runStartupUpdates());
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _selectFile() async {
    final file = await selectFile(ext: ["js"]);
    if (file == null) return;
    try {
      var fileName = file.name;
      var bytes = await file.readAsBytes();
      var content = utf8.decode(bytes);
      await addSource(content, fileName);
    } catch (e, s) {
      App.rootContext.showMessage(message: e.toString());
      Log.error("Add comic source", "$e\n$s");
    }
  }

  void help() {
    launchUrlString(
      "https://github.com/Arteiimis/venera-lean/blob/master/doc/comic_source.md",
    );
  }

  Future<void> handleAddSource(String url, {String? originLibraryId}) async {
    if (url.isEmpty) {
      return;
    }
    var splits = url.split("/");
    splits.removeWhere((element) => element == "");
    var fileName = splits.last;
    bool cancel = false;
    var controller = showLoadingDialog(
      App.rootContext,
      onCancel: () => cancel = true,
      barrierDismissible: false,
      allowBackground: true,
      message: "Add comic source".tl,
    );
    try {
      var res = await AppDio().get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {"cache-time": "no"},
        ),
      );
      if (cancel) return;
      await addSource(res.data!, fileName, originLibraryId: originLibraryId);
    } catch (e, s) {
      if (cancel) return;
      controller.fail(e);
      App.rootContext.showMessage(message: e.toString());
      Log.error("Add comic source", "$e\n$s");
    } finally {
      controller.close();
    }
  }

  Future<void> addSource(
    String js,
    String fileName, {
    String? originLibraryId,
  }) async {
    var comicSource = await ComicSourceParser().createAndParse(js, fileName);
    ComicSourceManager().add(
      comicSource,
      originLibraryId: originLibraryId,
      sourceFileName: fileName,
    );
    _addAllPagesWithComicSource(comicSource);
    unawaited(SourceCheckManager.instance.check(comicSource));
    await appdata.saveData();
    ComicSourceManager().notifyStateChange();
  }
}

Future<void> _installSourceFromLibrary(String url, String libraryId) async {
  final controller = showLoadingDialog(
    App.rootContext,
    barrierDismissible: false,
    allowBackground: true,
    message: "Add comic source".tl,
  );
  try {
    final response = await AppDio().get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {"cache-time": "no"},
      ),
    );
    if (response.statusCode == null ||
        response.statusCode! < 200 ||
        response.statusCode! >= 300 ||
        response.data == null) {
      throw Exception(
        'Source download failed with status ${response.statusCode}',
      );
    }
    final fileName = Uri.parse(url).pathSegments.last;
    final source = await ComicSourceParser().createAndParse(
      response.data!,
      fileName,
    );
    ComicSourceManager().add(
      source,
      originLibraryId: libraryId,
      sourceFileName: fileName,
    );
    _addAllPagesWithComicSource(source);
    unawaited(SourceCheckManager.instance.check(source));
    await appdata.saveData();
    ComicSourceManager().notifyStateChange();
  } catch (e, s) {
    controller.fail(e);
    Log.error("Install comic source", "$e\n$s");
    App.rootContext.showMessage(message: e.toString());
  } finally {
    controller.close();
  }
}

Future<void> _switchSourceLibrary({
  required ComicSource source,
  required ComicSourceLibrary library,
  required String url,
}) async {
  final confirmed = await showAppDialog<bool>(
    context: App.rootContext,
    builder: (context) => AlertDialog(
      title: Text("Switch source library".tl),
      content: Text(
        "Switch '@source' to the version provided by '@library'?".tlParams({
          "source": source.name,
          "library": library.name,
        }),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text("Cancel".tl),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text("Confirm".tl),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  final manager = ComicSourceManager();
  if (!await ComicSourcePage.update(source, true, url, () {
    final current = ComicSourceLibraryManager.find(library.id);
    return current != null && current.url == library.url;
  })) {
    return;
  }

  final provenance = manager.provenanceFor(source.key) ?? SourceProvenance();
  if (!provenance.libraryIds.contains(library.id)) {
    provenance.libraryIds.add(library.id);
  }
  provenance.originId = library.id;
  provenance.updateLibraryId = library.id;
  provenance.sourceFileName = Uri.parse(url).pathSegments.last;
  manager.updateProvenance(source.key, provenance);
  App.rootContext.showMessage(message: "Source library switched".tl);
}

class SourceLibrariesPage extends StatefulWidget {
  const SourceLibrariesPage({super.key});

  @override
  State<SourceLibrariesPage> createState() => _SourceLibrariesPageState();
}

class _SourceLibrariesPageState extends State<SourceLibrariesPage> {
  List<ComicSourceLibrary>? _pendingOrder;
  var _disposed = false;

  late final _orderSaver = HomeLayoutSaveScheduler(
    save: _saveLibraryOrder,
    delay: const Duration(milliseconds: 250),
  );

  List<ComicSourceLibrary> get libraries =>
      _pendingOrder ?? ComicSourceLibraryManager.all();

  @override
  void initState() {
    super.initState();
    appdata.settings.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _disposed = true;
    appdata.settings.removeListener(_changed);
    _orderSaver.dispose();
    super.dispose();
  }

  Future<void> _saveLibraryOrder() {
    final pending = _pendingOrder;
    _pendingOrder = null;
    if (pending != null) {
      final current = ComicSourceLibraryManager.all();
      final byId = {for (final library in current) library.id: library};
      final ordered = <ComicSourceLibrary>[];
      for (final library in pending) {
        final currentLibrary = byId.remove(library.id);
        if (currentLibrary != null) ordered.add(currentLibrary);
      }
      ordered.addAll(byId.values);
      if (!_sameOrder(
        [for (final library in ordered) library.id],
        [for (final library in current) library.id],
      )) {
        ComicSourceLibraryManager.save(ordered);
      }
    }
    if (!_disposed && mounted) setState(() {});
    return Future<void>.value();
  }

  void _flushPendingOrder() {
    if (_pendingOrder != null) unawaited(_orderSaver.saveNow());
  }

  void _reorderLibrary(int oldIndex, int newIndex) {
    final current = libraries;
    if (oldIndex < 0 || oldIndex >= current.length) return;
    final next = List<ComicSourceLibrary>.of(current);
    final item = next.removeAt(oldIndex);
    next.insert(newIndex.clamp(0, next.length), item);
    if (_sameOrder(
      [for (final library in next) library.id],
      [for (final library in current) library.id],
    )) {
      return;
    }
    _pendingOrder = next;
    _orderSaver.schedule();
    setState(() {});
  }

  void _addLibrary() {
    _flushPendingOrder();
    _editLibrary();
  }

  void _editLibrary([ComicSourceLibrary? library]) {
    _flushPendingOrder();
    var name = library?.name ?? '';
    var url = library?.url ?? '';
    showAppDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(library == null ? "Add library".tl : "Edit library".tl),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              decoration: InputDecoration(labelText: "Library name".tl),
              initialValue: name,
              onChanged: (value) => name = value,
            ),
            TextFormField(
              decoration: const InputDecoration(
                labelText: "URL",
                hintText: "index.json",
              ),
              initialValue: url,
              onChanged: (value) => url = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text("Cancel".tl),
          ),
          FilledButton(
            onPressed: () {
              final existing = findLibraryByUrl(libraries, url);
              if (!isHttpSourceUrl(url) ||
                  (library != null &&
                      existing != null &&
                      existing.id != library.id)) {
                context.showMessage(message: "Invalid URL".tl);
                return;
              }
              _flushPendingOrder();
              if (library == null) {
                ComicSourceLibraryManager.add(name, url);
              } else {
                ComicSourceLibraryManager.edit(
                  library.id,
                  name: name,
                  url: url,
                );
              }
              Navigator.pop(dialogContext);
              setState(() {});
            },
            child: Text("Confirm".tl),
          ),
        ],
      ),
    );
  }

  void _removeLibrary(ComicSourceLibrary library) {
    _flushPendingOrder();
    showConfirmDialog(
      context: context,
      title: "Delete library".tl,
      content: "Delete library '@n'? Installed sources are kept.".tlParams({
        "n": library.name,
      }),
      onConfirm: () {
        _flushPendingOrder();
        ComicSourceLibraryManager.remove(library.id);
        setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = libraries;
    return Scaffold(
      appBar: AppBar(
        title: Text("Source libraries".tl),
        actions: [
          const _CheckUpdatesButton(),
          IconButton(
            tooltip: "Add library".tl,
            icon: const Icon(Icons.add),
            onPressed: _addLibrary,
          ),
        ],
      ),
      body: items.isEmpty
          ? Center(child: Text("No source libraries".tl))
          : SmoothScrollProvider(
              builder: (context, controller, physics) =>
                  ReorderableListView.builder(
                    scrollController: controller,
                    physics: physics,
                    padding: const EdgeInsets.all(12),
                    itemCount: items.length,
                    onReorderItem: _reorderLibrary,
                    itemBuilder: (context, index) {
                      final library = items[index];
                      return ListTile(
                        key: ValueKey(library.id),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(Icons.drag_handle),
                        ),
                        title: Text(library.name),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(library.url),
                            Text(
                              library.lastChecked == null
                                  ? "Never checked".tl
                                  : 'Last checked: @time'.tlParams({
                                      'time':
                                          DateTime.fromMillisecondsSinceEpoch(
                                                library.lastChecked!,
                                              )
                                              .toLocal()
                                              .toString()
                                              .split('.')
                                              .first,
                                    }),
                            ),
                          ],
                        ),
                        onTap: () => context.to(
                          () => _LibraryCatalogPage(library: library),
                        ),
                        trailing: PopupMenuButton<String>(
                          popUpAnimationStyle: AppMotion.standardStyleFor(
                            context,
                          ),
                          onSelected: (value) {
                            if (value == 'toggle') {
                              _flushPendingOrder();
                              ComicSourceLibraryManager.setEnabled(
                                library.id,
                                !library.enabled,
                              );
                              setState(() {});
                            } else if (value == 'edit') {
                              _editLibrary(library);
                            } else if (value == 'delete') {
                              _removeLibrary(library);
                            }
                          },
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: 'toggle',
                              child: Text(
                                library.enabled ? "Disable".tl : "Enable".tl,
                              ),
                            ),
                            PopupMenuItem(
                              value: 'edit',
                              child: Text("Edit".tl),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text("Delete".tl),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            ),
    );
  }
}

Future<List<Map<String, dynamic>>> loadSourceLibraryCatalog(
  ComicSourceLibrary library,
) {
  return BackgroundTasks.instance.run<List<Map<String, dynamic>>>(
    'source-catalog:${library.id}',
    library.name,
    (task) async {
      final response = await AppDio().get<String>(
        library.url,
        options: Options(headers: {"cache-time": "no"}),
      );
      if (response.statusCode != 200 || response.data == null) {
        throw StateError(
          'Source catalog request failed: ${response.statusCode}',
        );
      }
      final raw = jsonDecode(response.data!);
      if (raw is! List) throw const FormatException('Invalid source catalog');
      final entries = raw
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();
      final current = ComicSourceLibraryManager.find(library.id);
      if (current == null || current.url != library.url) {
        throw StateError('Source library settings changed while checking');
      }
      ComicSourceLibraryManager.markChecked(library.id);
      task.update(message: '@n sources'.tlParams({'n': entries.length}));
      task.resultLabel = "View source catalog".tl;
      task.onOpenResult = () => App.rootContext.to(
        () => _LibraryCatalogPage(library: library, initialEntries: entries),
      );
      return entries;
    },
  );
}

class _LibraryCatalogPage extends StatefulWidget {
  const _LibraryCatalogPage({required this.library, this.initialEntries});

  final ComicSourceLibrary library;
  final List<Map<String, dynamic>>? initialEntries;

  @override
  State<_LibraryCatalogPage> createState() => _LibraryCatalogPageState();
}

class _LibraryCatalogPageState extends State<_LibraryCatalogPage> {
  List<Map<String, dynamic>>? entries;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    entries = widget.initialEntries;
    loading = entries == null;
    if (loading) _load();
  }

  Future<void> _load() async {
    try {
      final result = await loadSourceLibraryCatalog(widget.library);
      if (mounted) {
        setState(() {
          entries = result;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          entries = [];
          loading = false;
        });
        context.showMessage(message: e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.library.name)),
        body: Center(
          child: TextButton.icon(
            icon: const CircularProgressIndicator(),
            label: Text("View task".tl),
            onPressed: () => showBackgroundTask(
              context,
              BackgroundTasks.instance.latest(
                'source-catalog:${widget.library.id}',
              )!,
            ),
          ),
        ),
      );
    }
    final installed = ComicSource.all().map((source) => source.key).toSet();
    return Scaffold(
      appBar: AppBar(title: Text(widget.library.name)),
      body: SmoothScrollProvider(
        builder: (context, controller, physics) => ListView.builder(
          controller: controller,
          physics: physics,
          itemCount: entries!.length,
          itemBuilder: (context, index) {
            final entry = entries![index];
            final key = entry['key']?.toString() ?? '';
            final source = ComicSource.find(key);
            final provenance = source == null
                ? null
                : ComicSourceManager().provenanceFor(key);
            final url = resolveSourceDownloadUrl(
              url: entry['url']?.toString(),
              fileName: entry['fileName']?.toString(),
              listUrl: widget.library.url,
            );
            final entryFileName = url == null
                ? null
                : Uri.tryParse(url)?.pathSegments.lastOrNull;
            final currentFileName = source == null
                ? null
                : provenance?.sourceFileName ??
                      io.File(source.filePath).uri.pathSegments.last;
            final isCurrentVariant =
                provenance?.originId == widget.library.id &&
                entryFileName == currentFileName;
            return ListTile(
              title: Text(entry['name']?.toString() ?? key),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry['version']?.toString() ?? ''),
                  if (entry['description']?.toString().trim().isNotEmpty ==
                      true)
                    Text(entry['description'].toString().trim()),
                ],
              ),
              trailing: installed.contains(key)
                  ? isCurrentVariant
                        ? const Icon(Icons.check)
                        : IconButton(
                            tooltip: "Switch source library".tl,
                            icon: const Icon(Icons.swap_horiz),
                            onPressed: source == null || url == null
                                ? null
                                : () async {
                                    await _switchSourceLibrary(
                                      source: source,
                                      library: widget.library,
                                      url: url,
                                    );
                                    if (mounted) setState(() {});
                                  },
                          )
                  : IconButton(
                      tooltip: "Add".tl,
                      icon: const Icon(Icons.add),
                      onPressed: url == null
                          ? null
                          : () async {
                              await _installSourceFromLibrary(
                                url,
                                widget.library.id,
                              );
                              if (mounted) setState(() {});
                            },
                    ),
            );
          },
        ),
      ),
    );
  }
}

void _validatePages() {
  List explorePages = appdata.settings['explore_pages'];
  List categoryPages = appdata.settings['categories'];
  List networkFavorites = appdata.settings['favorites'];

  var totalExplorePages = ComicSource.all()
      .map((e) => e.explorePages.map((e) => e.title))
      .expand((element) => element)
      .toList();
  var totalCategoryPages = ComicSource.all()
      .map((e) => e.categoryData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();
  var totalNetworkFavorites = ComicSource.all()
      .map((e) => e.favoriteData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();

  for (var page in List.from(explorePages)) {
    if (!totalExplorePages.contains(page)) {
      explorePages.remove(page);
    }
  }
  for (var page in List.from(categoryPages)) {
    if (!totalCategoryPages.contains(page)) {
      categoryPages.remove(page);
    }
  }
  for (var page in List.from(networkFavorites)) {
    if (!totalNetworkFavorites.contains(page)) {
      networkFavorites.remove(page);
    }
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();

  appdata.saveData();
}

void _addAllPagesWithComicSource(ComicSource source) {
  var explorePages = appdata.settings['explore_pages'];
  var categoryPages = appdata.settings['categories'];
  var networkFavorites = appdata.settings['favorites'];
  var searchPages = appdata.settings['searchSources'];

  if (source.explorePages.isNotEmpty) {
    for (var page in source.explorePages) {
      if (!explorePages.contains(page.title)) {
        explorePages.add(page.title);
      }
    }
  }
  if (source.categoryData != null &&
      !categoryPages.contains(source.categoryData!.key)) {
    categoryPages.add(source.categoryData!.key);
  }
  if (source.favoriteData != null &&
      !networkFavorites.contains(source.favoriteData!.key)) {
    networkFavorites.add(source.favoriteData!.key);
  }
  if (source.searchPageData != null && !searchPages.contains(source.key)) {
    searchPages.add(source.key);
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();
  appdata.settings['searchSources'] = searchPages.toSet().toList();

  appdata.saveData();
}

void showSourceUpdateDialog([Map<String, String>? checkedUpdates]) {
  final current = ComicSourceManager().availableUpdates;
  final updates = checkedUpdates ?? current;
  final stillCurrent =
      updates.length == current.length &&
      updates.entries.every((entry) => current[entry.key] == entry.value);
  final text = updates.entries
      .map(
        (entry) =>
            '${ComicSource.find(entry.key)?.name ?? entry.key}: ${entry.value}',
      )
      .join('\n');
  showAppDialog<void>(
    context: App.rootContext,
    builder: (context) => ContentDialog(
      title: "Updates".tl,
      content: Text(
        text.isEmpty ? "No updates".tl : text,
      ).paddingHorizontal(16),
      actions: [
        if (updates.isNotEmpty && stillCurrent)
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              final future = ComicSourcePage.updateAll();
              unawaited(
                future.catchError((Object error, StackTrace stack) {
                  Log.error('ComicSource', error, stack);
                  return SourceUpdateResult(0, 0, [error.toString()], false);
                }),
              );
              unawaited(
                showBackgroundTask(
                  App.rootContext,
                  BackgroundTasks.instance.latest('source-update-all')!,
                ),
              );
            },
            child: Text("Update all".tl),
          ),
      ],
    ),
  );
}

class _CheckUpdatesButton extends StatelessWidget {
  const _CheckUpdatesButton();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: BackgroundTasks.instance,
      builder: (context, _) {
        final running =
            BackgroundTasks.instance.latest('source-check')?.isRunning == true;
        return FilledButton.tonalIcon(
          icon: const Icon(Icons.update),
          label: Text(running ? "Checking".tl : "Check updates".tl),
          onPressed: () {
            final future = ComicSourcePage.checkComicSourceUpdate();
            unawaited(
              future.catchError((Object error, StackTrace stack) {
                Log.error('ComicSource', error, stack);
                return -1;
              }),
            );
            unawaited(
              showBackgroundTask(
                context,
                BackgroundTasks.instance.latest('source-check')!,
              ),
            );
          },
        );
      },
    );
  }
}

class _CallbackSetting extends StatefulWidget {
  const _CallbackSetting({required this.setting, required this.sourceKey});

  final MapEntry<String, Map<String, dynamic>> setting;

  final String sourceKey;

  @override
  State<_CallbackSetting> createState() => _CallbackSettingState();
}

class _CallbackSettingState extends State<_CallbackSetting> {
  String get key => widget.setting.key;

  String get buttonText => widget.setting.value['buttonText'] ?? "Click";

  String get title => widget.setting.value['title'] ?? key;

  bool isLoading = false;

  Future<void> onClick() async {
    var func = widget.setting.value['callback'];
    var result = func([]);
    if (result is Future) {
      setState(() {
        isLoading = true;
      });
      try {
        await result;
      } finally {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title.ts(widget.sourceKey)),
      trailing: Button.normal(
        onPressed: onClick,
        isLoading: isLoading,
        child: Text(buttonText.ts(widget.sourceKey)),
      ).fixHeight(32),
    );
  }
}

bool _sameOrder(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _SourceRowSnapshot {
  const _SourceRowSnapshot({
    required this.source,
    required this.newVersion,
    required this.hasUpdate,
    required this.updateState,
    required this.provenanceText,
  });

  final ComicSource source;
  final String? newVersion;
  final bool hasUpdate;
  final ComicSourceUpdateState? updateState;
  final String? provenanceText;

  bool sameContent(_SourceRowSnapshot other) =>
      identical(source, other.source) &&
      newVersion == other.newVersion &&
      hasUpdate == other.hasUpdate &&
      updateState == other.updateState &&
      provenanceText == other.provenanceText;
}

class _SourceRowEntry {
  const _SourceRowEntry({
    required this.snapshot,
    required this.revision,
    required this.widget,
  });

  final _SourceRowSnapshot snapshot;
  final int revision;
  final _ComicSourceItem widget;
}

class _ComicSourceItem extends StatefulWidget {
  const _ComicSourceItem({
    super.key,
    required this.snapshot,
    required this.edit,
    required this.update,
    required this.delete,
  });

  final _SourceRowSnapshot snapshot;

  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  @override
  State<_ComicSourceItem> createState() => _ComicSourceItemState();
}

class _ComicSourceItemState extends State<_ComicSourceItem> {
  bool _expanded = true;

  ComicSource get source => widget.snapshot.source;

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final updateState = snapshot.updateState;
    final stateLabel = switch (updateState) {
      ComicSourceUpdateState.downloading => 'Downloading'.tl,
      ComicSourceUpdateState.parsing => 'Parsing'.tl,
      ComicSourceUpdateState.writing => 'Writing'.tl,
      ComicSourceUpdateState.success => 'Updated'.tl,
      ComicSourceUpdateState.failed => 'Update failed'.tl,
      ComicSourceUpdateState.canceled => 'Canceled'.tl,
      ComicSourceUpdateState.waiting => 'Waiting'.tl,
      null => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        ListTile(
          onTap: () => setState(() => _expanded = !_expanded),
          title: LayoutBuilder(
            builder: (context, constraints) {
              return Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: Text(
                      source.name,
                      style: ts.s18,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: context.colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      source.version,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  if (snapshot.hasUpdate)
                    Tooltip(
                      message: snapshot.newVersion ?? '',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: context.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "New Version".tl,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                  if (stateLabel != null)
                    Text(
                      stateLabel,
                      style: TextStyle(
                        fontSize: 12,
                        color: updateState == ComicSourceUpdateState.failed
                            ? context.colorScheme.error
                            : context.colorScheme.primary,
                      ),
                    ),
                ],
              );
            },
          ),
          subtitle: snapshot.provenanceText == null
              ? null
              : Text(
                  snapshot.provenanceText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: "Edit".tl,
                child: IconButton(
                  onPressed: updateState == null
                      ? () => widget.edit(source)
                      : null,
                  icon: const Icon(Icons.edit_note),
                ),
              ),
              Tooltip(
                message: "Update".tl,
                child: IconButton(
                  onPressed: () => widget.update(source),
                  icon: const Icon(Icons.update),
                ),
              ),
              Tooltip(
                message: "Delete".tl,
                child: IconButton(
                  onPressed: updateState == null
                      ? () => widget.delete(source)
                      : null,
                  icon: const Icon(Icons.delete),
                ),
              ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: context.colorScheme.outlineVariant,
                width: 0.6,
              ),
            ),
          ),
        ),
        if (_expanded) ...[
          Column(children: buildSourceSettings().toList()),
          _SourceCheckTile(source: source),
          Column(children: _buildAccount().toList()),
        ],
      ],
    );
  }

  Iterable<Widget> buildSourceSettings() sync* {
    var settingsMap = source.getSettingsDynamic() ?? source.settings;

    if (settingsMap == null) {
      return;
    } else if (source.data['settings'] == null) {
      source.data['settings'] = {};
    }

    void writeSetting(String key, dynamic value) {
      source.data['settings'][key] = value;
      source.saveData();
      setState(() {});
    }

    for (var item in settingsMap.entries) {
      var key = item.key;
      String type = item.value['type'];
      try {
        switch (type) {
          case "select":
            var current = source.data['settings'][key];
            if (current == null) {
              var d = item.value['default'];
              for (var option in item.value['options']) {
                if (option['value'] == d) {
                  current = option['text'] ?? option['value'];
                  break;
                }
              }
            } else {
              current =
                  item.value['options'].firstWhere(
                    (e) => e['value'] == current,
                    orElse: () => <String, dynamic>{},
                  )['text'] ??
                  current;
            }
            yield ListTile(
              title: Text((item.value['title'] as String).ts(source.key)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Select(
                    current: current?.toString().ts(source.key),
                    values: (item.value['options'] as List)
                        .map<String>(
                          (e) => ((e['text'] ?? e['value']) as String).ts(
                            source.key,
                          ),
                        )
                        .toList(),
                    onTap: (i) {
                      writeSetting(key, item.value['options'][i]['value']);
                    },
                  ),
                ),
              ),
            );
          case "switch":
            var current = source.data['settings'][key] ?? item.value['default'];
            yield ListTile(
              title: Text((item.value['title'] as String).ts(source.key)),
              trailing: Switch(
                value: current,
                onChanged: (v) {
                  writeSetting(key, v);
                },
              ),
            );
          case "input":
            var current =
                source.data['settings'][key] ?? item.value['default'] ?? '';
            yield ListTile(
              title: Text((item.value['title'] as String).ts(source.key)),
              subtitle: Text(
                current,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.edit),
                onPressed: () {
                  showInputDialog(
                    context: context,
                    title: (item.value['title'] as String).ts(source.key),
                    initialValue: current,
                    inputValidator: item.value['validator'] == null
                        ? null
                        : RegExp(item.value['validator']),
                    onConfirm: (value) {
                      writeSetting(key, value);
                      return null;
                    },
                  );
                },
              ),
            );
          case "callback":
            yield _CallbackSetting(setting: item, sourceKey: source.key);
        }
      } catch (e, s) {
        Log.error("ComicSourcePage", "Failed to build a setting\n$e\n$s");
      }
    }
  }

  final _reLogin = <String, bool>{};

  Iterable<Widget> _buildAccount() sync* {
    if (source.account == null) return;
    final bool logged = source.isLogged;
    if (!logged) {
      yield ListTile(
        title: Text("Log in".tl),
        trailing: const Icon(Icons.arrow_right),
        onTap: () async {
          await context.to(
            () => _LoginPage(config: source.account!, source: source),
          );
          source.saveData();
          setState(() {});
        },
      );
    }
    if (logged) {
      for (var item in source.account!.infoItems) {
        if (item.builder != null) {
          yield item.builder!(context);
        } else {
          yield ListTile(
            title: Text(item.title.tl),
            subtitle: item.data == null ? null : Text(item.data!()),
            onTap: item.onTap,
          );
        }
      }
      if (source.data["account"] is List) {
        bool loading = _reLogin[source.key] == true;
        yield ListTile(
          title: Text("Re-login".tl),
          subtitle: Text("Click if login expired".tl),
          onTap: () async {
            if (source.data["account"] == null) {
              context.showMessage(message: "No data".tl);
              return;
            }
            setState(() {
              _reLogin[source.key] = true;
            });
            final List account = source.data["account"];
            var res = await source.account!.login!(account[0], account[1]);
            if (res.error) {
              context.showMessage(message: res.errorMessage!);
            } else {
              context.showMessage(message: "Success".tl);
            }
            setState(() {
              _reLogin[source.key] = false;
            });
          },
          trailing: loading
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
        );
      }
      yield ListTile(
        title: Text("Log out".tl),
        onTap: () {
          source.data["account"] = null;
          NetworkFavoriteStatusManager().clearSource(source.key);
          source.account?.logout();
          source.saveData();
          ComicSourceManager().notifyStateChange();
          setState(() {});
        },
        trailing: const Icon(Icons.logout),
      );
    }
  }
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({required this.config, required this.source});

  final AccountConfig config;

  final ComicSource source;

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  String username = "";
  String password = "";
  bool loading = false;

  final Map<String, String> _cookies = {};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const Appbar(title: Text('')),
      body: Center(
        child: Container(
          padding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 400),
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Login".tl, style: const TextStyle(fontSize: 24)),
                const SizedBox(height: 32),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: InputDecoration(
                      labelText: "Username".tl,
                      border: const OutlineInputBorder(),
                    ),
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      username = s;
                    },
                    autofillHints: const [AutofillHints.username],
                  ).paddingBottom(16),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: InputDecoration(
                      labelText: "Password".tl,
                      border: const OutlineInputBorder(),
                    ),
                    obscureText: true,
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      password = s;
                    },
                    onSubmitted: (s) => login(),
                    autofillHints: const [AutofillHints.password],
                  ).paddingBottom(16),
                for (var field in widget.config.cookieFields ?? <String>[])
                  TextField(
                    decoration: InputDecoration(
                      labelText: field,
                      border: const OutlineInputBorder(),
                    ),
                    obscureText: true,
                    enabled: widget.config.validateCookies != null,
                    onChanged: (s) {
                      _cookies[field] = s;
                    },
                  ).paddingBottom(16),
                if (widget.config.login == null &&
                    widget.config.cookieFields == null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline),
                      const SizedBox(width: 8),
                      Text("Login with password is disabled".tl),
                    ],
                  )
                else
                  Button.filled(
                    isLoading: loading,
                    onPressed: login,
                    child: Text("Continue".tl),
                  ),
                const SizedBox(height: 24),
                if (widget.config.loginWebsite != null)
                  TextButton(
                    onPressed: () {
                      if (App.isLinux) {
                        loginWithWebview2();
                      } else {
                        loginWithWebview();
                      }
                    },
                    child: Text("Login with webview".tl),
                  ),
                const SizedBox(height: 8),
                if (widget.config.registerWebsite != null)
                  TextButton(
                    onPressed: () =>
                        launchUrlString(widget.config.registerWebsite!),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.link),
                        const SizedBox(width: 8),
                        Text("Create Account".tl),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void login() {
    if (widget.config.login != null) {
      if (username.isEmpty || password.isEmpty) {
        showToast(
          message: "Cannot be empty".tl,
          icon: const Icon(Icons.error_outline),
          context: context,
        );
        return;
      }
      setState(() {
        loading = true;
      });
      widget.config.login!(username, password).then((value) {
        if (value.error) {
          context.showMessage(message: value.errorMessage!);
          setState(() {
            loading = false;
          });
        } else {
          if (mounted) {
            context.pop();
          }
        }
      });
    } else if (widget.config.validateCookies != null) {
      setState(() {
        loading = true;
      });
      var cookies = widget.config.cookieFields!
          .map((e) => _cookies[e] ?? '')
          .toList();
      widget.config.validateCookies!(cookies).then((value) {
        if (value) {
          widget.source.data['account'] = 'ok';
          widget.source.saveData();
          context.pop();
        } else {
          context.showMessage(message: "Invalid cookies".tl);
          setState(() {
            loading = false;
          });
        }
      });
    }
  }

  void loginWithWebview() async {
    AppWebview.prewarmEnvironment();
    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;
    bool validating = false;

    Future<void> validate(InAppWebViewController c) async {
      try {
        if (!mounted || success || widget.config.checkLoginStatus == null) {
          return;
        }
        if (!widget.config.checkLoginStatus!(url, title)) {
          return;
        }
        var cookies = (await c.getCookies(url)) ?? [];
        var localStorageItems = await c.webStorage.localStorage.getItems();
        var mappedLocalStorage = <String, dynamic>{};
        for (var item in localStorageItems) {
          if (item.key != null) {
            mappedLocalStorage[item.key!] = item.value;
          }
        }
        widget.source.data['_localStorage'] = mappedLocalStorage;
        await widget.source.saveData();
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        App.mainNavigatorKey?.currentContext?.pop();
      } finally {
        validating = false;
      }
    }

    void scheduleValidate(InAppWebViewController c) {
      if (validating || success) return;
      validating = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(validate(c));
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }

    await context.to(
      () => AppWebview(
        initialUrl: widget.config.loginWebsite!,
        onNavigation: (u, c) {
          url = u;
          scheduleValidate(c);
          return false;
        },
        onTitleChange: (t, c) {
          title = t;
          scheduleValidate(c);
        },
      ),
    );
    if (success) {
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }
  }

  void loginWithWebview2() async {
    if (!await DesktopWebview.isAvailable()) {
      context.showMessage(message: "Webview is not available".tl);
    }

    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void onClose() {
      if (success) {
        widget.source.data['account'] = 'ok';
        widget.source.saveData();
        context.pop();
      }
    }

    void validate(DesktopWebview webview) async {
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookiesMap = await webview.getCookies(url);
        var cookies = <io.Cookie>[];
        cookiesMap.forEach((key, value) {
          cookies.add(io.Cookie(key, value));
        });
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        var localStorageJson = await webview.evaluateJavascript(
          "JSON.stringify(window.localStorage);",
        );
        var localStorage = <String, dynamic>{};
        try {
          var decoded = jsonDecode(localStorageJson ?? '');
          if (decoded is Map<String, dynamic>) {
            localStorage = decoded;
          }
        } catch (e) {
          Log.error("ComicSourcePage", "Failed to parse localStorage JSON\n$e");
        }
        widget.source.data['_localStorage'] = localStorage;
        await widget.source.saveData();
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        webview.close();
        onClose();
      }
    }

    var webview = DesktopWebview(
      initialUrl: widget.config.loginWebsite!,
      onTitleChange: (t, webview) {
        title = t;
        validate(webview);
      },
      onNavigation: (u, webview) {
        url = u;
        validate(webview);
      },
      onClose: onClose,
    );

    webview.open();
  }
}
