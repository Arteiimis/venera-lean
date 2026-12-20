import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/network_favorite_status.dart';
import 'package:venera/foundation/network_favorite_sync.dart';
import 'package:venera/foundation/res.dart';

Comic _comic(String id, String sourceKey) =>
    Comic('Comic $id', '', id, '', const [], '', sourceKey, null, null);

class _FakeSource implements ComicSource {
  _FakeSource(this.key, this.favoriteData, {this.isLogged = true});

  @override
  final String key;

  @override
  final FavoriteData? favoriteData;

  @override
  bool isLogged;

  @override
  String get name => key;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<NetworkFavoriteSyncResult> _sync(
  ComicSource source, {
  bool Function()? isCancelled,
}) => syncAllNetworkFavorites(
  sources: [source],
  pageDelay: Duration.zero,
  delay: (_) async {},
  isCancelled: isCancelled,
);

void main() {
  setUp(() {
    NetworkFavoriteStatusManager().reset();
  });

  test(
    'syncs all pages of a single-folder source and replaces the cache',
    () async {
      final requested = <int>[];
      final source = _FakeSource(
        'source',
        FavoriteData(
          key: 'source',
          title: 'Source',
          multiFolder: false,
          loadComic: (page, [folder]) async {
            requested.add(page);
            if (page == 1) {
              return Res([
                _comic('comic-1', 'source'),
                _comic('comic-2', 'source'),
              ], subData: 2);
            }
            return Res([_comic('comic-3', 'source')], subData: 2);
          },
          loadNext: null,
        ),
      );
      NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

      final result = await _sync(source);

      expect(result.succeededSources, 1);
      expect(result.failedSources, 0);
      expect(result.favorites, 3);
      expect(requested, [1, 2]);
      expect(
        NetworkFavoriteStatusManager().isFavorite('source', 'comic-1'),
        isTrue,
      );
      expect(
        NetworkFavoriteStatusManager().isFavorite('source', 'comic-3'),
        isTrue,
      );
      expect(
        NetworkFavoriteStatusManager().isFavorite('source', 'old'),
        isFalse,
      );
    },
  );

  test('follows cursor pagination until next is null', () async {
    final cursors = <String?>[];
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: null,
        loadNext: (next, [folder]) async {
          cursors.add(next);
          if (next == null) {
            return Res([_comic('comic-1', 'source')], subData: 'cursor-2');
          }
          return Res([_comic('comic-2', 'source')]);
        },
      ),
    );

    final result = await _sync(source);

    expect(result.succeededSources, 1);
    expect(cursors, [null, 'cursor-2']);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-2'),
      isTrue,
    );
  });

  test('uses allFavoritesId instead of every folder', () async {
    final folders = <String?>[];
    var folderLoads = 0;
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: true,
        allFavoritesId: 'all',
        loadComic: (page, [folder]) async {
          folders.add(folder);
          return Res([
            _comic('comic-${folder ?? 'none'}', 'source'),
          ], subData: 1);
        },
        loadNext: null,
        loadFolders: ([comicId]) async {
          folderLoads++;
          return Res({'all': 'All', '0': 'Folder 0'});
        },
      ),
    );

    final result = await _sync(source);

    expect(result.succeededSources, 1);
    expect(folderLoads, 1);
    expect(folders, ['all']);
  });

  test(
    'treats -1 folder as all favorites when allFavoritesId is unset',
    () async {
      final folders = <String?>[];
      final source = _FakeSource(
        'ehentai',
        FavoriteData(
          key: 'ehentai',
          title: 'E-Hentai',
          multiFolder: true,
          loadComic: (page, [folder]) async {
            folders.add(folder);
            return Res([_comic('comic-1', 'ehentai')], subData: 1);
          },
          loadNext: null,
          loadFolders: ([comicId]) async {
            return Res({'-1': 'All (1)', '0': 'Favorites'});
          },
        ),
      );

      final result = await _sync(source);

      expect(result.succeededSources, 1);
      expect(folders, ['-1']);
    },
  );

  test('unions all folders when no combined folder exists', () async {
    final folders = <String?>[];
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: true,
        loadComic: (page, [folder]) async {
          folders.add(folder);
          return Res([_comic('comic-$folder', 'source')], subData: 1);
        },
        loadNext: null,
        loadFolders: ([comicId]) async {
          return Res({'0': 'Folder 0', '1': 'Folder 1'});
        },
      ),
    );

    final result = await _sync(source);

    expect(result.succeededSources, 1);
    expect(folders, ['0', '1']);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-0'),
      isTrue,
    );
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-1'),
      isTrue,
    );
  });

  test('keeps the old cache when a page fails', () async {
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async {
          if (page == 1) {
            return Res([_comic('comic-1', 'source')], subData: 2);
          }
          return const Res.error('boom');
        },
        loadNext: null,
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source);

    expect(result.succeededSources, 0);
    expect(result.failedSources, 1);
    expect(result.errors.single, contains('boom'));
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-1'),
      isFalse,
    );
  });

  test('rejects repeated cursors and keeps the old cache', () async {
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: null,
        loadNext: (next, [folder]) async {
          return Res([_comic('comic-1', 'source')], subData: 'same');
        },
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source);

    expect(result.failedSources, 1);
    expect(result.errors.single, contains('repeated'));
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
  });

  test('cancellation discards the unfinished source', () async {
    var cancelled = false;
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async {
          cancelled = true;
          return Res([_comic('comic-1', 'source')], subData: 2);
        },
        loadNext: null,
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source, isCancelled: () => cancelled);

    expect(result.cancelled, isTrue);
    expect(result.succeededSources, 0);
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-1'),
      isFalse,
    );
  });

  test('paces requests between pages', () async {
    final delays = <Duration>[];
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async {
          return Res([_comic('comic-$page', 'source')], subData: 3);
        },
        loadNext: null,
      ),
    );

    await syncAllNetworkFavorites(
      sources: [source],
      pageDelay: const Duration(milliseconds: 10),
      delay: (duration) async {
        delays.add(duration);
      },
    );

    expect(delays, const [
      Duration(milliseconds: 10),
      Duration(milliseconds: 10),
    ]);
  });

  test('skips logged-out sources without favorite data', () async {
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async => Res([_comic('comic-1', 'source')]),
        loadNext: null,
      ),
      isLogged: false,
    );

    final result = await _sync(source);

    expect(result.totalSources, 0);
    expect(result.succeededSources, 0);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-1'),
      isFalse,
    );
  });

  test('keeps the old cache when favorites change during sync', () async {
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async {
          NetworkFavoriteStatusManager().setFavorite('source', 'comic-1', true);
          return Res([_comic('comic-2', 'source')], subData: 1);
        },
        loadNext: null,
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source);

    expect(result.failedSources, 1);
    expect(result.errors.single, contains('changed'));
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-2'),
      isFalse,
    );
  });

  test('keeps the old cache when the source logs out during sync', () async {
    late _FakeSource source;
    source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async {
          source.isLogged = false;
          return Res([_comic('comic-1', 'source')], subData: 1);
        },
        loadNext: null,
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source);

    expect(result.failedSources, 1);
    expect(result.errors.single, contains('Logged out'));
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
    expect(
      NetworkFavoriteStatusManager().isFavorite('source', 'comic-1'),
      isFalse,
    );
  });

  test('rejects an empty page before the last page', () async {
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: false,
        loadComic: (page, [folder]) async => Res(<Comic>[], subData: 3),
        loadNext: null,
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source);

    expect(result.failedSources, 1);
    expect(result.errors.single, contains('Empty favorite page'));
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
  });

  test('rejects a multi-folder source without folders', () async {
    final source = _FakeSource(
      'source',
      FavoriteData(
        key: 'source',
        title: 'Source',
        multiFolder: true,
        loadComic: (page, [folder]) async =>
            Res([_comic('comic-1', 'source')], subData: 1),
        loadNext: null,
        loadFolders: ([comicId]) async => Res(<String, String>{}),
      ),
    );
    NetworkFavoriteStatusManager().setFavorite('source', 'old', true);

    final result = await _sync(source);

    expect(result.failedSources, 1);
    expect(result.errors.single, contains('No favorite folders'));
    expect(NetworkFavoriteStatusManager().isFavorite('source', 'old'), isTrue);
  });
}
