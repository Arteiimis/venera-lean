import 'dart:async';

import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/res.dart';

const _maxPagesPerFolder = 500;

class NetworkFavoriteSyncProgress {
  const NetworkFavoriteSyncProgress({
    required this.sourceName,
    required this.sourceIndex,
    required this.sourceCount,
    required this.pages,
    required this.favorites,
  });

  final String sourceName;

  final int sourceIndex;

  final int sourceCount;

  final int pages;

  final int favorites;
}

class NetworkFavoriteSyncResult {
  const NetworkFavoriteSyncResult({
    required this.totalSources,
    required this.succeededSources,
    required this.failedSources,
    required this.favorites,
    required this.errors,
    required this.cancelled,
  });

  final int totalSources;

  final int succeededSources;

  final int failedSources;

  final int favorites;

  final List<String> errors;

  final bool cancelled;
}

class _SyncCancelled implements Exception {
  const _SyncCancelled();
}

bool _canSync(ComicSource source) {
  final data = source.favoriteData;
  return data != null &&
      source.isLogged &&
      (data.loadComic != null || data.loadNext != null);
}

List<ComicSource> syncableNetworkFavoriteSources([
  Iterable<ComicSource>? sources,
]) {
  return (sources ?? ComicSource.all()).where(_canSync).toList();
}

Future<void> _defaultDelay(Duration duration) => Future<void>.delayed(duration);

Future<NetworkFavoriteSyncResult> syncAllNetworkFavorites({
  Iterable<ComicSource>? sources,
  Duration pageDelay = const Duration(seconds: 1),
  Future<void> Function(Duration duration)? delay,
  void Function(NetworkFavoriteSyncProgress progress)? onProgress,
  bool Function()? isCancelled,
}) async {
  final wait = delay ?? _defaultDelay;
  final cancelled = isCancelled ?? () => false;
  final targets = syncableNetworkFavoriteSources(sources);
  final manager = NetworkFavoriteStatusManager();
  var succeeded = 0;
  var failed = 0;
  var favorites = 0;
  var requests = 0;
  var wasCancelled = false;
  final errors = <String>[];

  void checkCancelled() {
    if (cancelled()) throw const _SyncCancelled();
  }

  Future<void> pace() async {
    checkCancelled();
    if (requests > 0) await wait(pageDelay);
    checkCancelled();
    requests++;
  }

  for (var i = 0; i < targets.length; i++) {
    final source = targets[i];
    final revision = manager.revisionOf(source.key);
    try {
      final ids = await _fetchSourceFavorites(
        source,
        pace: pace,
        checkCancelled: checkCancelled,
        onProgress: (pages, count) => onProgress?.call(
          NetworkFavoriteSyncProgress(
            sourceName: source.name,
            sourceIndex: i,
            sourceCount: targets.length,
            pages: pages,
            favorites: count,
          ),
        ),
      );
      if (!source.isLogged) throw StateError('Logged out');
      if (manager.revisionOf(source.key) != revision) {
        throw StateError('Favorites changed during sync');
      }
      manager.replaceSource(source.key, ids);
      succeeded++;
      favorites += ids.length;
    } on _SyncCancelled {
      wasCancelled = true;
      break;
    } catch (error) {
      failed++;
      errors.add('${source.name}: $error');
    }
  }

  return NetworkFavoriteSyncResult(
    totalSources: targets.length,
    succeededSources: succeeded,
    failedSources: failed,
    favorites: favorites,
    errors: errors,
    cancelled: wasCancelled,
  );
}

Future<Set<String>> _fetchSourceFavorites(
  ComicSource source, {
  required Future<void> Function() pace,
  required void Function() checkCancelled,
  required void Function(int pages, int favorites) onProgress,
}) async {
  final data = source.favoriteData!;
  final folders = <String?>[];
  if (data.multiFolder && data.loadFolders != null) {
    await pace();
    final res = await data.loadFolders!();
    checkCancelled();
    if (res.error) throw Exception(res.errorMessage ?? 'Unknown error');
    final folderMap = res.data;
    final allFavoritesId = data.allFavoritesId;
    final allFolder = allFavoritesId != null && allFavoritesId.isNotEmpty
        ? allFavoritesId
        : (folderMap.containsKey('-1') ? '-1' : null);
    if (allFolder != null) {
      folders.add(allFolder);
    } else if (folderMap.isEmpty) {
      throw StateError('No favorite folders');
    } else {
      folders.addAll(folderMap.keys);
    }
  } else {
    folders.add(null);
  }

  final ids = <String>{};
  var pages = 0;

  void collect(Res<List<Comic>> res) {
    checkCancelled();
    pages++;
    if (res.error) throw Exception(res.errorMessage ?? 'Unknown error');
    for (final comic in res.data) {
      if (comic.id.isNotEmpty) ids.add(comic.id);
    }
    onProgress(pages, ids.length);
  }

  for (final folder in folders) {
    final loadPage = data.loadComic;
    if (loadPage != null) {
      var page = 1;
      int? maxPage;
      while (true) {
        await pace();
        final res = await loadPage(page, folder);
        collect(res);
        final total = res.subData;
        if (total is int && total > 0) maxPage = total;
        if (res.data.isEmpty) {
          if (maxPage != null && page < maxPage) {
            throw StateError('Empty favorite page before last page');
          }
          break;
        }
        if (maxPage != null && page >= maxPage) break;
        if (page >= _maxPagesPerFolder) {
          throw StateError('Favorite list has too many pages');
        }
        page++;
      }
    } else {
      String? cursor;
      final seenCursors = <String>{};
      var localPages = 0;
      while (true) {
        await pace();
        final res = await data.loadNext!(cursor, folder);
        collect(res);
        localPages++;
        final next = res.subData?.toString();
        if (res.data.isEmpty) {
          if (next != null && next.isNotEmpty) {
            throw StateError('Empty favorite page before end');
          }
          break;
        }
        if (next == null || next.isEmpty) break;
        if (!seenCursors.add(next)) {
          throw StateError('Source repeated a favorite page cursor');
        }
        if (localPages >= _maxPagesPerFolder) {
          throw StateError('Favorite list has too many pages');
        }
        cursor = next;
      }
    }
  }
  return ids;
}
