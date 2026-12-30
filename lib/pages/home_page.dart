import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_style.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/home_prefetch.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/read_later.dart';
import 'package:venera/foundation/random_comic_picker.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/import_comic.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

import 'favorites/favorites_page.dart';
import 'local_comics_page.dart';
import 'read_later_page.dart';

bool _compactHome(BuildContext context) =>
    HomeLayout.fromJson(appdata.settings['homeLayout']).compact;

double _homeCoverHeight(BuildContext context) =>
    _compactHome(context) ? 108 : 132;

class _HomeSectionCard extends StatelessWidget {
  const _HomeSectionCard({
    required this.title,
    required this.onTap,
    required this.children,
    this.badge,
  });

  final String title;
  final String? badge;
  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return PaperCard(
      margin: EdgeInsets.symmetric(
        horizontal: 8,
        vertical: _compactHome(context) ? 3 : 8,
      ),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: _compactHome(context) ? 40 : 56,
            child: Row(
              children: [
                Center(child: Text(title, style: ts.s18)),
                if (badge != null)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(badge!, style: ts.s12),
                  ),
                const Spacer(),
                const Icon(Icons.arrow_right),
              ],
            ),
          ).paddingHorizontal(16),
          ...children,
        ],
      ),
    );
  }
}

class _HomeLoadingPlaceholder extends StatelessWidget {
  const _HomeLoadingPlaceholder({this.height = 48});

  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.prefetch});

  final HomePrefetchStore? prefetch;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static final Listenable _settings = appdata.settings.listenKeys(const [
    'homeLayout',
    'comicDisplayMode',
    'comicTileScale',
    'showHistoryStatusOnTile',
    'showFavoriteStatusOnTile',
    'showOnlineFavoriteStatusOnTile',
  ]);

  late final bool _ownsPrefetch;
  late final HomePrefetchStore _prefetch;

  @override
  void initState() {
    super.initState();
    _ownsPrefetch = widget.prefetch == null;
    _prefetch = widget.prefetch ?? HomePrefetchStore();
    _prefetch.start();
  }

  @override
  void dispose() {
    if (_ownsPrefetch) {
      _prefetch.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HomePrefetchScope(
    store: _prefetch,
    child: ListenableBuilder(
      listenable: _settings,
      builder: (context, _) =>
          ContentLayout(builder: (context, size) => _buildHome(context, size)),
    ),
  );

  Widget _buildHome(BuildContext context, ContentSize size) {
    final layout = HomeLayout.fromJson(appdata.settings['homeLayout']);
    const modules = <String, Widget>{
      'search': _SearchBar(),
      'sync': _SyncDataWidget(),
      'random': _RandomComicAction(),
      'history': _History(),
      'readLater': _ReadLater(),
      'local': _Local(),
      'sources': _ComicSourceWidget(),
      'images': ImageFavorites(),
    };
    var widget = SmoothCustomScrollView(
      key: const PageStorageKey('home'),
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: context.padding.top)),
        for (final id in layout.order)
          if (!layout.hidden.contains(id) || id == 'sync')
            SliverVisibility(
              key: ValueKey(id),
              visible: !layout.hidden.contains(id),
              maintainState: id == 'sync',
              sliver:
                  modules[id] ??
                  _FavoriteFolderPreview(folder: layout.folders[id]!),
            ),
        SliverPadding(padding: EdgeInsets.only(top: context.padding.bottom)),
      ],
    );
    return Theme(
      data: Theme.of(context).copyWith(
        visualDensity: layout.compact
            ? VisualDensity.compact
            : Theme.of(context).visualDensity,
        listTileTheme: Theme.of(context).listTileTheme.copyWith(
          dense: layout.compact,
          minVerticalPadding: layout.compact ? 0 : null,
        ),
      ),
      child: size == ContentSize.compact ? widget : widget.paddingHorizontal(8),
    );
  }
}

class _RandomComicAction extends StatelessWidget {
  const _RandomComicAction();

  Future<void> _pick(BuildContext context) async {
    final folders = LocalFavoritesManager().folderNames;
    var submitted = false;
    final result = await showAppDialog<Comic?>(
      context: context,
      builder: (context) {
        var collection = 'favorites';
        var folder = '';
        var status = RandomComicStatus.any;
        return StatefulBuilder(
          builder: (context, setState) => ContentDialog(
            title: 'Random comic'.tl,
            content: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey('random-collection-$collection'),
                    initialValue: collection,
                    decoration: InputDecoration(labelText: 'From'.tl),
                    items: [
                      DropdownMenuItem(
                        value: 'favorites',
                        child: Text('Favorites'.tl),
                      ),
                      DropdownMenuItem(
                        value: 'history',
                        child: Text('History'.tl),
                      ),
                      DropdownMenuItem(value: 'local', child: Text('Local'.tl)),
                    ],
                    onChanged: (value) => setState(() {
                      collection = value ?? 'favorites';
                    }),
                  ),
                  if (collection == 'favorites')
                    DropdownButtonFormField<String>(
                      key: ValueKey('random-folder-$folder'),
                      initialValue: folder,
                      decoration: InputDecoration(labelText: 'Folder'.tl),
                      items: [
                        DropdownMenuItem(value: '', child: Text('All'.tl)),
                        ...folders.map(
                          (name) =>
                              DropdownMenuItem(value: name, child: Text(name)),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => folder = value ?? ''),
                    ),
                  DropdownButtonFormField<RandomComicStatus>(
                    key: ValueKey('random-status-$status'),
                    initialValue: status,
                    decoration: InputDecoration(labelText: 'Status'.tl),
                    items: [
                      DropdownMenuItem(
                        value: RandomComicStatus.any,
                        child: Text('Any'.tl),
                      ),
                      DropdownMenuItem(
                        value: RandomComicStatus.notStarted,
                        child: Text('Not started'.tl),
                      ),
                      DropdownMenuItem(
                        value: RandomComicStatus.inProgress,
                        child: Text('In progress'.tl),
                      ),
                      DropdownMenuItem(
                        value: RandomComicStatus.completed,
                        child: Text('Completed'.tl),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => status = value ?? RandomComicStatus.any),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('Cancel'.tl),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.shuffle),
                label: Text('Pick'.tl),
                onPressed: () {
                  submitted = true;
                  final candidates = switch (collection) {
                    'history' => RandomComicPicker.history(),
                    'local' => RandomComicPicker.local(),
                    _ => RandomComicPicker.favorites(
                      folder.isEmpty ? null : folder,
                    ),
                  };
                  Navigator.of(
                    context,
                  ).pop(RandomComicPicker.pick(candidates, status: status));
                },
              ),
            ],
          ),
        );
      },
    );
    if (!submitted) return;
    final comic = result;
    if (comic == null) {
      context.showMessage(message: 'No random comic candidate'.tl);
      return;
    }
    if (comic is LocalComic) {
      comic.read();
    } else {
      context.to(
        () => ComicPage(
          id: comic.id,
          sourceKey: comic.sourceKey,
          cover: comic.cover,
          title: comic.title,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: ListTile(
      leading: const Icon(Icons.shuffle),
      title: Text('Random comic'.tl),
      onTap: () => _pick(context),
    ),
  );
}

class _ReadLater extends StatelessWidget {
  const _ReadLater();

  @override
  Widget build(BuildContext context) {
    final store = HomePrefetchScope.of(context);
    return ValueListenableBuilder<List<ReadLaterComic>?>(
      valueListenable: store.watchReadLater(),
      builder: (context, comics, _) {
        if (comics == null || comics.isEmpty) {
          return const SliverPadding(padding: EdgeInsets.zero);
        }
        return SliverToBoxAdapter(
          child: PaperCard(
            margin: EdgeInsets.symmetric(
              horizontal: 8,
              vertical: _compactHome(context) ? 3 : 8,
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.watch_later_outlined),
                  title: Text('Read later'.tl),
                  trailing: const Icon(Icons.arrow_right),
                  onTap: () => context.to(() => const ReadLaterPage()),
                ),
                SizedBox(
                  height: _homeCoverHeight(context) + 4,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: comics.length,
                    itemBuilder: (context, index) => SimpleComicTile(
                      coverHeight: _homeCoverHeight(context),
                      comic: comics[index],
                      onTap: () => context.to(
                        () => ComicPage(
                          id: comics[index].id,
                          sourceKey: comics[index].sourceKey,
                          cover: comics[index].cover,
                          title: comics[index].title,
                        ),
                      ),
                    ).paddingHorizontal(8).paddingVertical(2),
                  ),
                ).paddingHorizontal(8).paddingBottom(8),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar();

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Container(
        height: _compactHome(context) ? 40 : (App.isMobile ? 52 : 46),
        width: double.infinity,
        margin: EdgeInsets.symmetric(
          horizontal: 8,
          vertical: _compactHome(context) ? 3 : 8,
        ),
        child: Material(
          color: context.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(32),
          child: InkWell(
            borderRadius: BorderRadius.circular(32),
            onTap: () {
              context.to(() => const SearchPage());
            },
            child: Row(
              children: [
                const SizedBox(width: 16),
                const Icon(Icons.search),
                const SizedBox(width: 8),
                Text('Search'.tl, style: ts.s16),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncDataWidget extends StatefulWidget {
  const _SyncDataWidget();

  @override
  State<_SyncDataWidget> createState() => _SyncDataWidgetState();
}

class _SyncDataWidgetState extends State<_SyncDataWidget>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    DataSync().addListener(update);
    WidgetsBinding.instance.addObserver(this);
    lastCheck = DateTime.now();
  }

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    super.dispose();
    DataSync().removeListener(update);
    WidgetsBinding.instance.removeObserver(this);
  }

  late DateTime lastCheck;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      if (DataSync().isEnabled &&
          DateTime.now().difference(lastCheck) > const Duration(minutes: 10)) {
        lastCheck = DateTime.now();
        DataSync().downloadData();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (!DataSync().isConfigured) {
      child = const SliverPadding(padding: EdgeInsets.zero);
    } else if (DataSync().isUploading || DataSync().isDownloading) {
      child = SliverToBoxAdapter(
        child: PaperCard(
          margin: EdgeInsets.symmetric(
            horizontal: 8,
            vertical: _compactHome(context) ? 3 : 8,
          ),
          color: Theme.of(context).colorScheme.primaryContainer,
          side: BorderSide(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
            width: AppStroke.hairline,
          ),
          child: ListTile(
            leading: const Icon(Icons.sync),
            title: Text(
              DataSync().isDownloading
                  ? 'Downloading'.tl
                  : DataSync().uploadQueued
                  ? 'Upload queued'.tl
                  : 'Uploading data...'.tl,
            ),
            trailing: const CircularProgressIndicator(
              strokeWidth: 2,
            ).fixWidth(18).fixHeight(18),
          ),
        ),
      );
    } else {
      child = SliverToBoxAdapter(
        child: PaperCard(
          margin: EdgeInsets.symmetric(
            horizontal: 8,
            vertical: _compactHome(context) ? 3 : 8,
          ),
          child: ListTile(
            leading: const Icon(Icons.sync),
            title: Text('Sync Data'.tl),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (DataSync().lastError != null)
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      showDialogMessage(
                        App.rootContext,
                        "Error".tl,
                        DataSync().lastError!,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: context.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline,
                            color: Colors.red,
                            size: 18,
                          ),
                          const SizedBox(width: 4),
                          Text('Error'.tl, style: ts.s12),
                        ],
                      ),
                    ),
                  ).paddingRight(4),
                IconButton(
                  tooltip: 'Upload'.tl,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  onPressed: () async {
                    DataSync().uploadData(force: true);
                  },
                ),
                IconButton(
                  tooltip: 'Download'.tl,
                  icon: const Icon(Icons.cloud_download_outlined),
                  onPressed: () async {
                    DataSync().downloadData();
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }
    return SliverAnimatedPaintExtent(
      duration: AppMotion.standard(context),
      curve: AppMotion.standardCurve,
      child: child,
    );
  }
}

class _History extends StatelessWidget {
  const _History();

  @override
  Widget build(BuildContext context) {
    final store = HomePrefetchScope.of(context);
    return ValueListenableBuilder<HomeHistorySnapshot?>(
      valueListenable: store.watchHistory(),
      builder: (context, data, _) {
        final history = data?.recent;
        return SliverToBoxAdapter(
          child: _HomeSectionCard(
            title: 'History'.tl,
            badge: data?.count.toString(),
            onTap: () {
              context.to(() => const HistoryPage());
            },
            children: [
              if (data == null)
                _HomeLoadingPlaceholder(height: _homeCoverHeight(context) + 4)
              else if (history!.isNotEmpty)
                SizedBox(
                  height: _homeCoverHeight(context) + 4,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: history.length,
                    itemBuilder: (context, index) {
                      return SimpleComicTile(
                        coverHeight: _homeCoverHeight(context),
                        comic: history[index],
                        onTap: () {
                          context.to(
                            () => ComicPage(
                              id: history[index].id,
                              sourceKey: history[index].type.sourceKey,
                              cover: history[index].cover,
                              title: history[index].title,
                            ),
                          );
                        },
                      ).paddingHorizontal(8).paddingVertical(2);
                    },
                  ),
                ).paddingHorizontal(8).paddingBottom(16),
            ],
          ),
        );
      },
    );
  }
}

class _Local extends StatelessWidget {
  const _Local();

  @override
  Widget build(BuildContext context) {
    final store = HomePrefetchScope.of(context);
    return ValueListenableBuilder<HomeLocalSnapshot?>(
      valueListenable: store.watchLocal(),
      builder: (context, data, _) {
        final local = data?.recent;
        return SliverToBoxAdapter(
          child: _HomeSectionCard(
            title: 'Local'.tl,
            badge: data?.count.toString(),
            onTap: () {
              context.to(() => const LocalComicsPage());
            },
            children: [
              if (data == null)
                _HomeLoadingPlaceholder(height: _homeCoverHeight(context) + 4)
              else if (local!.isNotEmpty)
                SizedBox(
                  height: _homeCoverHeight(context) + 4,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: local.length,
                    itemBuilder: (context, index) => SimpleComicTile(
                      coverHeight: _homeCoverHeight(context),
                      comic: local[index],
                      onTap: () => local[index].read(),
                    ).paddingHorizontal(8).paddingVertical(2),
                  ),
                ).paddingHorizontal(8),
              Row(
                children: [
                  const Spacer(),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      backgroundColor: context.colorScheme.primaryContainer,
                      foregroundColor: context.colorScheme.primary,
                      minimumSize: const Size(64, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: _showImportComicsDialog,
                    child: Text("Import".tl),
                  ),
                ],
              ).paddingHorizontal(16).paddingVertical(8),
            ],
          ),
        );
      },
    );
  }
}

void _showImportComicsDialog() {
  showAppDialog(
    barrierDismissible: false,
    context: App.rootContext,
    builder: (context) {
      return const _ImportComicsWidget();
    },
  );
}

class _ImportComicsWidget extends StatefulWidget {
  const _ImportComicsWidget();

  @override
  State<_ImportComicsWidget> createState() => _ImportComicsWidgetState();
}

class _ImportComicsWidgetState extends State<_ImportComicsWidget> {
  int type = 0;

  bool loading = false;

  var key = GlobalKey();

  var height = 200.0;

  var folders = LocalFavoritesManager().folderNames;

  String? selectedFolder;

  bool copyToLocalFolder = true;

  bool cancelled = false;

  @override
  void dispose() {
    loading = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String info = [
      "Select a directory which contains the comic files.".tl,
      "Select a directory which contains the comic directories.".tl,
      "Select an archive file (cbz, zip, 7z, cb7)".tl,
      "Select a directory which contains multiple archive files.".tl,
      "Select an EhViewer database and a download folder.".tl,
      "Scan the current local path and restore the local database.".tl,
    ][type];
    List<String> importMethods = [
      "Single Comic".tl,
      "Multiple Comics".tl,
      "An archive file".tl,
      "Multiple archive files".tl,
      "EhViewer downloads".tl,
      "Restore local downloads".tl,
    ];

    return ContentDialog(
      dismissible: !loading,
      title: "Import Comics".tl,
      content: loading
          ? SizedBox(
              width: 600,
              height: height,
              child: const Center(child: CircularProgressIndicator()),
            )
          : RadioGroup<int>(
              groupValue: type,
              onChanged: (value) {
                setState(() {
                  type = value ?? type;
                  if (type == 5) {
                    selectedFolder = null;
                  }
                });
              },
              child: Column(
                key: key,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(width: 600),
                  ...List.generate(importMethods.length, (index) {
                    return RadioListTile<int>(
                      title: Text(importMethods[index]),
                      value: index,
                    );
                  }),
                  if (type != 4 && type != 5)
                    ListTile(
                      title: Text("Add to favorites".tl),
                      trailing: Select(
                        current: selectedFolder,
                        values: folders,
                        minWidth: 112,
                        onTap: (v) {
                          setState(() {
                            selectedFolder = folders[v];
                          });
                        },
                      ),
                    ).paddingHorizontal(8),
                  if (!App.isIOS &&
                      !App.isMacOS &&
                      type != 2 &&
                      type != 3 &&
                      type != 5)
                    CheckboxListTile(
                      enabled: true,
                      title: Text("Copy to app local path".tl),
                      value: copyToLocalFolder,
                      onChanged: (v) {
                        setState(() {
                          copyToLocalFolder = !copyToLocalFolder;
                        });
                      },
                    ).paddingHorizontal(8),
                  const SizedBox(height: 8),
                  Text(info).paddingHorizontal(24),
                ],
              ),
            ),
      actions: [
        Button.text(
          child: Row(
            children: [
              Icon(
                Icons.help_outline,
                size: 18,
                color: context.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text("help".tl),
            ],
          ),
          onPressed: () {
            launchUrlString(
              "https://github.com/Arteiimis/venera-lean/blob/master/doc/import_comic.md",
            );
          },
        ).fixWidth(90).paddingRight(8),
        Button.filled(
          isLoading: loading,
          onPressed: selectAndImport,
          child: Text("Select".tl),
        ),
      ],
    );
  }

  void selectAndImport() async {
    height = key.currentContext!.size!.height;

    setState(() {
      loading = true;
    });
    var importer = ImportComic(
      selectedFolder: selectedFolder,
      copyToLocal: copyToLocalFolder,
    );
    var result = switch (type) {
      0 => await importer.directory(true),
      1 => await importer.directory(false),
      2 => await importer.cbz(),
      3 => await importer.multipleCbz(),
      4 => await importer.ehViewer(),
      5 => await importer.localDownloads(),
      int() => true,
    };
    if (!mounted) return;
    if (result) {
      context.pop();
    } else {
      setState(() {
        loading = false;
      });
    }
  }
}

class _ComicSourceWidget extends StatefulWidget {
  const _ComicSourceWidget();

  @override
  State<_ComicSourceWidget> createState() => _ComicSourceWidgetState();
}

class _ComicSourceWidgetState extends State<_ComicSourceWidget> {
  late List<String> comicSources;

  void onComicSourceChange() {
    setState(() {
      comicSources = ComicSource.all().map((e) => e.name).toList();
    });
  }

  @override
  void initState() {
    comicSources = ComicSource.all().map((e) => e.name).toList();
    ComicSourceManager().addListener(onComicSourceChange);
    super.initState();
  }

  @override
  void dispose() {
    ComicSourceManager().removeListener(onComicSourceChange);
    super.dispose();
  }

  int get _availableUpdates {
    int c = 0;
    ComicSourceManager().availableUpdates.forEach((key, version) {
      var source = ComicSource.find(key);
      if (source != null) {
        if (compareSemVer(version, source.version)) {
          c++;
        }
      }
    });
    return c;
  }

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: _HomeSectionCard(
        title: 'Comic Source'.tl,
        badge: comicSources.length.toString(),
        onTap: () {
          context.to(() => const ComicSourcePage());
        },
        children: [
          if (comicSources.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: Wrap(
                runSpacing: 8,
                spacing: 8,
                children: comicSources.map((e) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(e),
                  );
                }).toList(),
              ).paddingHorizontal(16).paddingBottom(16),
            ),
          if (_availableUpdates > 0)
            Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.update,
                        color: context.colorScheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        "@c updates".tlParams({'c': _availableUpdates}),
                        style: ts.withColor(context.colorScheme.primary),
                      ),
                    ],
                  ),
                )
                .toAlign(Alignment.centerLeft)
                .paddingHorizontal(16)
                .paddingBottom(8),
        ],
      ),
    );
  }
}

class ImageFavorites extends StatefulWidget {
  const ImageFavorites({super.key});

  @override
  State<ImageFavorites> createState() => _ImageFavoritesState();
}

class _ImageFavoritesState extends State<ImageFavorites> {
  int displayType = 0;

  HomePrefetchStore? _fallbackStore;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (HomePrefetchScope.maybeOf(context) == null && _fallbackStore == null) {
      _fallbackStore = HomePrefetchStore();
    }
  }

  @override
  void dispose() {
    _fallbackStore?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store =
        HomePrefetchScope.maybeOf(context) ??
        (_fallbackStore ??= HomePrefetchStore());
    return ValueListenableBuilder<ImageFavoritesComputed?>(
      valueListenable: store.watchImageFavorites(),
      builder: (context, computed, _) {
        final data = computed;
        return SliverToBoxAdapter(
          child: _HomeSectionCard(
            title: 'Image Favorites'.tl,
            badge: data != null && !data.isEmpty ? data.count.toString() : null,
            onTap: () {
              context.to(() => const ImageFavoritesPage());
            },
            children: [
              if (data == null)
                const _HomeLoadingPlaceholder()
              else if (!data.isEmpty) ...[
                Row(
                  children: [
                    const Spacer(),
                    buildTypeButton(0, "Tags".tl),
                    const Spacer(),
                    buildTypeButton(1, "Authors".tl),
                    const Spacer(),
                    buildTypeButton(2, "Comics".tl),
                    const Spacer(),
                  ],
                ),
                const SizedBox(height: 8),
                buildChart(switch (displayType) {
                  0 => data.tags,
                  1 => data.authors,
                  2 => data.comics,
                  _ => [],
                }).paddingHorizontal(16).paddingBottom(16),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget buildTypeButton(int type, String text) {
    final colors = context.colorScheme;
    final selected = displayType == type;
    return InkWell(
      borderRadius: AppRadius.fullAll,
      onTap: () async {
        setState(() {
          displayType = type;
        });
        await Future.delayed(const Duration(milliseconds: 20));
        var scrollController = ScrollState.of(context).controller;
        scrollController.animateTo(
          scrollController.position.maxScrollExtent,
          duration: AppMotion.standard(context),
          curve: AppMotion.standardCurve,
        );
      },
      child: AnimatedContainer(
        height: 32,
        constraints: const BoxConstraints(minWidth: 76),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? colors.primaryContainer : null,
          borderRadius: AppRadius.fullAll,
          border: Border.all(
            color: selected
                ? colors.primary.withValues(alpha: 0.4)
                : colors.outline.withValues(alpha: 0.4),
            width: AppStroke.hairline,
          ),
        ),
        duration: AppMotion.micro(context),
        curve: AppMotion.microCurve,
        child: Text(
          text,
          style: AppText.bodySm.copyWith(
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colors.primary : colors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget buildChart(List<TextWithCount> data) {
    if (data.isEmpty) {
      return const SizedBox();
    }
    var maxCount = data.map((e) => e.count).reduce((a, b) => a > b ? a : b);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: 164),
      child: SmoothScrollProvider(
        builder: (context, controller, physics) => SingleChildScrollView(
          controller: controller,
          physics: physics,
          child: Column(
            key: ValueKey(displayType),
            children: data.map((e) {
              return _ChartLine(
                text: e.text,
                count: e.count,
                maxCount: maxCount,
                enableTranslation: displayType != 2,
                onTap: (text) {
                  context.to(() => ImageFavoritesPage(initialKeyword: text));
                },
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _ChartLine extends StatefulWidget {
  const _ChartLine({
    required this.text,
    required this.count,
    required this.maxCount,
    required this.enableTranslation,
    this.onTap,
  });

  final String text;

  final int count;

  final int maxCount;

  final bool enableTranslation;

  final void Function(String text)? onTap;

  @override
  State<_ChartLine> createState() => __ChartLineState();
}

class __ChartLineState extends State<_ChartLine>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.standardDuration,
      value: 0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = AppMotion.standard(context);
    _controller.duration = duration;
    if (duration == Duration.zero) {
      _controller.value = 1;
    } else if (_controller.value == 0 && !_controller.isAnimating) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var text = widget.text;
    var enableTranslation =
        App.locale.countryCode == 'CN' && widget.enableTranslation;
    if (enableTranslation) {
      text = text.translateTagsToCN;
    }
    if (widget.enableTranslation && text.contains(':')) {
      text = text.split(':').last;
    }
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () {
            widget.onTap?.call(widget.text);
          },
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)
              .paddingHorizontal(4)
              .toAlign(Alignment.centerLeft)
              .fixWidth(context.contentSize == ContentSize.compact ? 80 : 120)
              .fixHeight(double.infinity),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constrains) {
              var width = constrains.maxWidth * widget.count / widget.maxCount;
              return AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  return Container(
                    width:
                        width *
                        AppMotion.standardCurve.transform(_controller.value),
                    height: 18,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: LinearGradient(
                        colors: context.isDarkMode
                            ? [Colors.blue.shade800, Colors.blue.shade500]
                            : [Colors.blue.shade300, Colors.blue.shade600],
                      ),
                    ),
                  ).toAlign(Alignment.centerLeft);
                },
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        Text(
          widget.count.toString(),
          style: ts.s12,
        ).fixWidth(context.contentSize == ContentSize.compact ? 30 : 60),
      ],
    ).fixHeight(28);
  }
}

class _FavoriteFolderPreview extends StatefulWidget {
  const _FavoriteFolderPreview({required this.folder});

  final String folder;

  @override
  State<_FavoriteFolderPreview> createState() => _FavoriteFolderPreviewState();
}

class _FavoriteFolderPreviewState extends State<_FavoriteFolderPreview> {
  HomePrefetchStore? _store;
  ValueListenable<HomeFolderPreviewSnapshot?>? _preview;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = HomePrefetchScope.of(context);
    if (!identical(store, _store)) {
      _store = store;
      _preview = store.watchFolder(widget.folder);
    }
  }

  @override
  void didUpdateWidget(covariant _FavoriteFolderPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.folder != widget.folder && _store != null) {
      _preview = _store!.watchFolder(widget.folder);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HomeFolderPreviewSnapshot?>(
      valueListenable: _preview!,
      builder: (context, data, _) {
        final loading = data == null;
        final exists = data?.exists ?? false;
        final comics = data?.comics ?? const <FavoriteItem>[];
        return SliverToBoxAdapter(
          child: PaperCard(
            margin: EdgeInsets.symmetric(
              horizontal: 8,
              vertical: _compactHome(context) ? 3 : 8,
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(widget.folder),
                  trailing: !loading && exists
                      ? const Icon(Icons.arrow_right)
                      : null,
                  onTap: !loading && exists
                      ? () => context.to(
                          () =>
                              FavoritesPage(initialLocalFolder: widget.folder),
                        )
                      : null,
                  subtitle: !loading && !exists
                      ? Text('Favorite folder unavailable'.tl)
                      : null,
                ),
                if (loading)
                  _HomeLoadingPlaceholder(height: _homeCoverHeight(context) + 4)
                else ...[
                  if (exists && comics.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('No comics'.tl),
                    ),
                  if (comics.isNotEmpty)
                    SizedBox(
                      height: _homeCoverHeight(context) + 4,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: comics.length,
                        itemBuilder: (context, index) => SimpleComicTile(
                          coverHeight: _homeCoverHeight(context),
                          comic: comics[index],
                          onTap: () => context.to(
                            () => ComicPage(
                              id: comics[index].id,
                              sourceKey: comics[index].sourceKey,
                              cover: comics[index].cover,
                              title: comics[index].title,
                            ),
                          ),
                        ).paddingHorizontal(8).paddingVertical(2),
                      ),
                    ).paddingBottom(_compactHome(context) ? 4 : 8),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
