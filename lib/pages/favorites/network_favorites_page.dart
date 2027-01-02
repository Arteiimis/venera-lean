part of 'favorites_page.dart';

void _openNetworkFavoritesSearch(
  FavoritesController controller,
  FavoriteData data, {
  String? folder,
  String? folderLabel,
  Map<String, String>? folders,
}) {
  controller.push(
    NetworkSearchLocation(
      data.key,
      folderId: folder,
      folderLabel: folderLabel,
      folders: folders,
    ),
  );
}

Future<bool> _deleteComic(
  String cid,
  String? fid,
  String sourceKey,
  String? favId,
) async {
  var source = ComicSource.find(sourceKey);
  if (source == null) {
    return false;
  }

  var result = false;

  await showAppDialog(
    context: App.rootContext,
    builder: (context) {
      bool loading = false;
      return StatefulBuilder(
        builder: (context, setState) {
          return ContentDialog(
            title: "Remove".tl,
            content: Text(
              "Remove comic from favorite?".tl,
            ).paddingHorizontal(16),
            actions: [
              Button.filled(
                isLoading: loading,
                color: context.colorScheme.error,
                onPressed: () async {
                  setState(() {
                    loading = true;
                  });
                  var res = await source.favoriteData!.addOrDelFavorite!(
                    cid,
                    fid ?? '',
                    false,
                    favId,
                  );
                  if (res.success) {
                    NetworkFavoriteStatusManager().setFavorite(
                      sourceKey,
                      cid,
                      false,
                    );
                    NetworkCacheManager().clear();
                    context.showMessage(message: "Deleted".tl);
                    result = true;
                    context.pop();
                  } else {
                    setState(() {
                      loading = false;
                    });
                    context.showMessage(message: res.errorMessage!);
                  }
                },
                child: Text("Confirm".tl),
              ),
            ],
          );
        },
      );
    },
  );

  return result;
}

class NetworkFavoritePage extends StatelessWidget {
  const NetworkFavoritePage(this.data, {required this.controller, super.key});

  final FavoriteData data;

  final FavoritesController controller;

  @override
  Widget build(BuildContext context) {
    return data.multiFolder
        ? _MultiFolderFavoritesPage(data, controller)
        : _NormalFavoritePage(data, controller);
  }
}

class _NormalFavoritePage extends StatefulWidget {
  const _NormalFavoritePage(this.data, this.controller);

  final FavoriteData data;

  final FavoritesController controller;

  @override
  State<_NormalFavoritePage> createState() => _NormalFavoritePageState();
}

class _NormalFavoritePageState extends State<_NormalFavoritePage> {
  final comicListKey = GlobalKey<ComicListState>();

  @override
  Widget build(BuildContext context) {
    return ComicList(
      key: comicListKey,
      leadingSliver: SliverAppbar(
        leading: widget.controller.buildPageLeading(context),
        title: Text(widget.data.title),
        actions: [
          Tooltip(
            message: "Refresh".tl,
            child: IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () {
                NetworkCacheManager().clear();
                comicListKey.currentState!.refresh();
              },
            ),
          ),
          if (widget.data.search != null || widget.data.searchNext != null)
            Tooltip(
              message: "Search".tl,
              child: IconButton(
                icon: const Icon(Icons.search),
                onPressed: () =>
                    _openNetworkFavoritesSearch(widget.controller, widget.data),
              ),
            ),
          MenuButton(
            entries: [
              MenuEntry(
                icon: Icons.sync,
                text: "Convert to local".tl,
                onClick: () {
                  importNetworkFolder(widget.data.key, 9999999, null, null);
                },
              ),
            ],
          ),
        ],
      ),
      errorLeading: Appbar(
        leading: widget.controller.buildPageLeading(context),
        title: Text(widget.data.title),
        actions: [
          if (widget.data.search != null || widget.data.searchNext != null)
            Tooltip(
              message: "Search".tl,
              child: IconButton(
                icon: const Icon(Icons.search),
                onPressed: () =>
                    _openNetworkFavoritesSearch(widget.controller, widget.data),
              ),
            ),
        ],
      ),
      loadPage: widget.data.loadComic == null
          ? null
          : (i) => _markOnlineFavorites(
              widget.data.key,
              widget.data.loadComic!(i),
            ),
      loadNext: widget.data.loadNext == null
          ? null
          : (next) => _markOnlineFavorites(
              widget.data.key,
              widget.data.loadNext!(next),
            ),
      menuBuilder: (comic) {
        return [
          MenuEntry(
            icon: Icons.delete_outline,
            text: "Remove".tl,
            onClick: () async {
              var res = await _deleteComic(
                comic.id,
                null,
                comic.sourceKey,
                comic.favoriteId,
              );
              if (res) {
                comicListKey.currentState!.remove(comic);
              }
            },
          ),
        ];
      },
      enablePageStorage: true,
    );
  }
}

class _MultiFolderFavoritesPage extends StatefulWidget {
  const _MultiFolderFavoritesPage(this.data, this.controller);

  final FavoriteData data;

  final FavoritesController controller;

  @override
  State<_MultiFolderFavoritesPage> createState() =>
      _MultiFolderFavoritesPageState();
}

class _MultiFolderFavoritesPageState extends State<_MultiFolderFavoritesPage> {
  bool _loading = true;

  bool _requesting = false;

  String? _errorMessage;

  Map<String, String>? folders;

  void loadPage() async {
    if (_requesting) return;
    _requesting = true;
    try {
      var res = await widget.data.loadFolders!();
      if (!mounted) return;
      _loading = false;
      if (res.error) {
        setState(() {
          _errorMessage = res.errorMessage;
        });
      } else {
        setState(() {
          folders = res.data;
        });
      }
    } catch (error) {
      if (!mounted) return;
      _loading = false;
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      _requesting = false;
    }
  }

  void openFolder(String key, String title) {
    widget.controller.push(
      NetworkFolderLocation(
        widget.data.key,
        subFolderId: key,
        subFolderTitle: title,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var sliverAppBar = SliverAppbar(
      leading: widget.controller.buildPageLeading(context),
      title: Text(widget.data.title),
      actions: [
        if (widget.data.search != null || widget.data.searchNext != null)
          Tooltip(
            message: "Search".tl,
            child: IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => _openNetworkFavoritesSearch(
                widget.controller,
                widget.data,
                folders: folders,
              ),
            ),
          ),
      ],
    );

    var appBar = Appbar(
      leading: widget.controller.buildPageLeading(context),
      title: Text(widget.data.title),
      actions: [
        if (widget.data.search != null || widget.data.searchNext != null)
          Tooltip(
            message: "Search".tl,
            child: IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => _openNetworkFavoritesSearch(
                widget.controller,
                widget.data,
                folders: folders,
              ),
            ),
          ),
      ],
    );

    if (_loading) {
      loadPage();
      return Column(
        children: [
          appBar,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    } else if (_errorMessage != null) {
      return Column(
        children: [
          appBar,
          Expanded(
            child: NetworkError(
              message: _errorMessage!,
              withAppbar: false,
              retry: () {
                setState(() {
                  _loading = true;
                  _errorMessage = null;
                });
              },
            ),
          ),
        ],
      );
    } else {
      var length = folders!.length;
      if (widget.data.allFavoritesId != null) length++;
      final keys = folders!.keys.toList();

      return SmoothCustomScrollView(
        slivers: [
          sliverAppBar,
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              context.pageGutter,
              context.pageTopPadding,
              context.pageGutter,
              0,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverGridViewWithFixedItemHeight(
                  delegate: SliverChildBuilderDelegate(childCount: length, (
                    context,
                    i,
                  ) {
                    if (widget.data.allFavoritesId != null) {
                      if (i == 0) {
                        return _FolderTile(
                          name: "All".tl,
                          onTap: () =>
                              openFolder(widget.data.allFavoritesId!, "All".tl),
                        );
                      } else {
                        i--;
                        return _FolderTile(
                          name: folders![keys[i]]!,
                          onTap: () => openFolder(keys[i], folders![keys[i]]!),
                          deleteFolder: widget.data.deleteFolder == null
                              ? null
                              : () => widget.data.deleteFolder!(keys[i]),
                          updateState: () => setState(() {
                            _loading = true;
                          }),
                        );
                      }
                    } else {
                      return _FolderTile(
                        name: folders![keys[i]]!,
                        onTap: () => openFolder(keys[i], folders![keys[i]]!),
                        deleteFolder: widget.data.deleteFolder == null
                            ? null
                            : () => widget.data.deleteFolder!(keys[i]),
                        updateState: () => setState(() {
                          _loading = true;
                        }),
                      );
                    }
                  }),
                  maxCrossAxisExtent: 450,
                  itemHeight: 48,
                  crossAxisSpacing: AppLayout.cardGap,
                  mainAxisSpacing: AppLayout.cardGap,
                ),
                if (widget.data.addFolder != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: 16,
                        bottom: context.pageBottomPadding,
                      ),
                      child: Center(
                        child: TextButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text("Create a folder".tl),
                          onPressed: () {
                            showAppDialog(
                              context: context,
                              builder: (context) {
                                return _CreateFolderDialog(
                                  widget.data,
                                  () => setState(() {
                                    _loading = true;
                                  }),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({
    required this.name,
    required this.onTap,
    this.deleteFolder,
    this.updateState,
  });

  final String name;

  final Future<Res<bool>> Function()? deleteFolder;

  final void Function()? updateState;

  final void Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PaperCard(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(Icons.folder, size: 22, color: colors.secondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.labelSm.copyWith(color: colors.onSurface),
              ),
            ),
            if (deleteFolder != null)
              IconButton(
                tooltip: "Delete".tl,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                iconSize: 20,
                color: colors.textSecondary,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => onDeleteFolder(context),
              )
            else
              Icon(Icons.chevron_right, size: 20, color: colors.textTertiary),
          ],
        ),
      ),
    );
  }

  void onDeleteFolder(BuildContext context) {
    showAppDialog(
      context: context,
      builder: (context) {
        bool loading = false;
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Delete".tl,
              content: Text("Delete folder?".tl).paddingHorizontal(16),
              actions: [
                Button.filled(
                  isLoading: loading,
                  color: context.colorScheme.error,
                  onPressed: () async {
                    setState(() {
                      loading = true;
                    });
                    var res = await deleteFolder!();
                    if (res.success) {
                      context.showMessage(message: "Deleted".tl);
                      context.pop();
                      updateState?.call();
                    } else {
                      setState(() {
                        loading = false;
                      });
                      context.showMessage(message: res.errorMessage!);
                    }
                  },
                  child: Text("Confirm".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CreateFolderDialog extends StatefulWidget {
  const _CreateFolderDialog(this.data, this.updateState);

  final FavoriteData data;

  final void Function() updateState;

  @override
  State<_CreateFolderDialog> createState() => _CreateFolderDialogState();
}

class _CreateFolderDialogState extends State<_CreateFolderDialog> {
  var controller = TextEditingController();
  bool loading = false;

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: "Create a folder".tl,
      content: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: TextField(
              contextMenuBuilder: appTextSelectionContextMenuBuilder,
              controller: controller,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: "name".tl,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
      actions: [
        Button.filled(
          isLoading: loading,
          onPressed: () {
            setState(() {
              loading = true;
            });
            widget.data.addFolder!(controller.text).then((b) {
              if (b.error) {
                context.showMessage(message: b.errorMessage!);
                setState(() {
                  loading = false;
                });
              } else {
                context.pop();
                context.showMessage(message: "Created successfully".tl);
                widget.updateState();
              }
            });
          },
          child: Text("Submit".tl),
        ),
      ],
    );
  }
}

class _FavoriteFolder extends StatelessWidget {
  _FavoriteFolder(
    this.data,
    this.folderID,
    this.title,
    this.controller, {
    super.key,
  });

  final FavoriteData data;

  final String folderID;

  final String title;

  final FavoritesController controller;

  final comicListKey = GlobalKey<ComicListState>();

  @override
  Widget build(BuildContext context) {
    return ComicList(
      key: comicListKey,
      enablePageStorage: true,
      leadingSliver: SliverAppbar(
        leading: controller.buildPageLeading(context),
        title: Text(title),
        actions: [
          if (data.search != null || data.searchNext != null)
            Tooltip(
              message: "Search".tl,
              child: IconButton(
                icon: const Icon(Icons.search),
                onPressed: () => _openNetworkFavoritesSearch(
                  controller,
                  data,
                  folder: folderID,
                  folderLabel: title,
                ),
              ),
            ),
          MenuButton(
            entries: [
              MenuEntry(
                icon: Icons.sync,
                text: "Convert to local".tl,
                onClick: () {
                  importNetworkFolder(data.key, 9999999, title, folderID);
                },
              ),
            ],
          ),
        ],
      ),
      errorLeading: Appbar(
        leading: controller.buildPageLeading(context),
        title: Text(title),
        actions: [
          if (data.search != null || data.searchNext != null)
            Tooltip(
              message: "Search".tl,
              child: IconButton(
                icon: const Icon(Icons.search),
                onPressed: () => _openNetworkFavoritesSearch(
                  controller,
                  data,
                  folder: folderID,
                  folderLabel: title,
                ),
              ),
            ),
        ],
      ),
      loadPage: data.loadComic == null
          ? null
          : (i) => _markOnlineFavorites(data.key, data.loadComic!(i, folderID)),
      loadNext: data.loadNext == null
          ? null
          : (next) =>
                _markOnlineFavorites(data.key, data.loadNext!(next, folderID)),
      menuBuilder: (comic) {
        return [
          MenuEntry(
            icon: Icons.delete_outline,
            text: "Remove".tl,
            onClick: () async {
              var res = await _deleteComic(
                comic.id,
                null,
                comic.sourceKey,
                comic.favoriteId,
              );
              if (res) {
                comicListKey.currentState!.remove(comic);
              }
            },
          ),
        ];
      },
    );
  }
}
