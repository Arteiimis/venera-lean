part of 'comic_page.dart';

class _FavoritePanel extends StatefulWidget {
  const _FavoritePanel({
    required this.cid,
    required this.type,
    required this.isFavorite,
    required this.onFavorite,
    required this.favoriteItem,
    this.folders,
    this.favorited,
  });

  final String cid;

  final ComicType type;

  final bool? isFavorite;

  final void Function(bool?, bool?) onFavorite;

  final FavoriteItem favoriteItem;

  final Map<String, String>? folders;

  final List<String>? favorited;

  @override
  State<_FavoritePanel> createState() => _FavoritePanelState();
}

class _FavoritePanelState extends State<_FavoritePanel>
    with SingleTickerProviderStateMixin {
  late ComicSource comicSource;

  late bool hasNetwork;

  late List<String> localFolders;

  late List<String> added;

  @override
  void initState() {
    comicSource = widget.type.comicSource!;
    localFolders = LocalFavoritesManager().folderNames;
    added = LocalFavoritesManager().find(widget.cid, widget.type);
    hasNetwork = comicSource.favoriteData != null && comicSource.isLogged;
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text("Favorite".tl)),
      body: _FavoriteList(
        cid: widget.cid,
        type: widget.type,
        isFavorite: widget.isFavorite,
        onFavorite: widget.onFavorite,
        favoriteItem: widget.favoriteItem,
        comicSource: comicSource,
        hasNetwork: hasNetwork,
        localFolders: localFolders,
        added: added,
        folders: widget.folders,
        favorited: widget.favorited,
      ),
    );
  }
}

class _FavoriteList extends StatefulWidget {
  const _FavoriteList({
    required this.cid,
    required this.type,
    required this.isFavorite,
    required this.onFavorite,
    required this.favoriteItem,
    required this.comicSource,
    required this.hasNetwork,
    required this.localFolders,
    required this.added,
    this.folders,
    this.favorited,
  });

  final String cid;
  final ComicType type;
  final bool? isFavorite;
  final void Function(bool?, bool?) onFavorite;
  final FavoriteItem favoriteItem;
  final ComicSource comicSource;
  final bool hasNetwork;
  final List<String> localFolders;
  final List<String> added;
  final Map<String, String>? folders;
  final List<String>? favorited;

  @override
  State<_FavoriteList> createState() => _FavoriteListState();
}

class _FavoriteListState extends State<_FavoriteList> {
  @override
  Widget build(BuildContext context) {
    final localFavoritesFirst = appdata.settings['localFavoritesFirst'] ?? true;

    final localSection = _LocalSection(
      cid: widget.cid,
      type: widget.type,
      favoriteItem: widget.favoriteItem,
      localFolders: widget.localFolders,
      added: widget.added,
      onFavorite: (local) {
        widget.onFavorite(local, null);
      },
    );

    final networkSection = widget.hasNetwork
        ? _NetworkSection(
            cid: widget.cid,
            comicSource: widget.comicSource,
            isFavorite: widget.isFavorite,
            folders: widget.folders,
            favorited: widget.favorited,
            onFavorite: (network) {
              widget.onFavorite(null, network);
            },
          )
        : null;

    final divider = widget.hasNetwork
        ? Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: context.colorScheme.outlineVariant.withValues(alpha: 0.3),
          )
        : null;

    return SmoothScrollProvider(
      builder: (context, controller, physics) => ListView(
        controller: controller,
        physics: physics,
        children: [
          if (localFavoritesFirst) ...[
            localSection,
            if (widget.hasNetwork) ...[divider!, networkSection!],
          ] else ...[
            if (widget.hasNetwork) ...[networkSection!, divider!],
            localSection,
          ],
        ],
      ),
    );
  }
}

class _NetworkSection extends StatefulWidget {
  const _NetworkSection({
    required this.cid,
    required this.comicSource,
    required this.isFavorite,
    required this.onFavorite,
    this.folders,
    this.favorited,
  });

  final String cid;
  final ComicSource comicSource;
  final bool? isFavorite;
  final void Function(bool) onFavorite;
  final Map<String, String>? folders;
  final List<String>? favorited;

  @override
  State<_NetworkSection> createState() => _NetworkSectionState();
}

class _NetworkSectionState extends State<_NetworkSection> {
  bool isLoading = false;
  Map<String, String>? folders;
  var addedFolders = <String>{};
  var isLoadingFolders = true;
  bool? localIsFavorite;
  final Map<String, bool> _itemLoading = {};
  late List<double> _skeletonWidths;

  @override
  void initState() {
    super.initState();
    localIsFavorite = widget.isFavorite;
    _skeletonWidths = List.generate(
      3,
      (_) => 0.3 + math.Random().nextDouble() * 0.5,
    );
    if (widget.folders != null && widget.favorited != null) {
      folders = widget.folders;
      addedFolders = widget.favorited!.toSet();
      localIsFavorite = addedFolders.isNotEmpty;
      isLoadingFolders = false;
    } else if (widget.comicSource.favoriteData!.loadFolders != null) {
      loadFolders();
    } else {
      isLoadingFolders = false;
    }
  }

  void loadFolders() async {
    var res = await widget.comicSource.favoriteData!.loadFolders!(widget.cid);
    if (res.error) {
      context.showMessage(message: res.errorMessage!);
      setState(() {
        isLoadingFolders = false;
      });
    } else {
      folders = res.data;
      if (res.subData is List) {
        final list = List<String>.from(res.subData);
        if (list.isNotEmpty) {
          addedFolders = list.toSet();
          localIsFavorite = true;
        } else {
          addedFolders.clear();
          localIsFavorite = false;
        }
        NetworkFavoriteStatusManager().setFavorite(
          widget.comicSource.key,
          widget.cid,
          localIsFavorite ?? false,
        );
      } else {
        addedFolders.clear();
      }
      setState(() {
        isLoadingFolders = false;
      });
    }
  }

  Widget _buildLoadingSkeleton() {
    final list = Column(
      children: List.generate(3, (index) {
        return ListTile(
          title: Container(
            height: 20,
            width: double.infinity,
            margin: const EdgeInsets.only(right: 16),
            child: FractionallySizedBox(
              widthFactor: _skeletonWidths[index],
              alignment: Alignment.centerLeft,
              child: Container(
                decoration: BoxDecoration(
                  color: context.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          trailing: Container(
            height: 28,
            width: 60 + (index * 2),
            decoration: BoxDecoration(
              color: context.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Network Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        MediaQuery.disableAnimationsOf(context) ? list : Shimmer(child: list),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoadingFolders) {
      return _buildLoadingSkeleton();
    }

    bool isMultiFolder = widget.comicSource.favoriteData!.loadFolders != null;

    if (isMultiFolder) {
      return _buildMultiFolder();
    } else {
      return _buildSingleFolder();
    }
  }

  Widget _buildSingleFolder() {
    var isFavorite = localIsFavorite ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Network Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        ListTile(
          title: Row(
            children: [
              Text("Network Favorites".tl),
              const SizedBox(width: 8),
              if (isFavorite)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text("Added".tl, style: ts.s12),
                ),
            ],
          ),
          trailing: isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : _HoverButton(
                  isFavorite: isFavorite,
                  onTap: () async {
                    setState(() {
                      isLoading = true;
                    });

                    var res = await widget
                        .comicSource
                        .favoriteData!
                        .addOrDelFavorite!(widget.cid, '', !isFavorite, null);
                    if (res.success) {
                      setState(() {
                        localIsFavorite = !isFavorite;
                      });
                      NetworkFavoriteStatusManager().setFavorite(
                        widget.comicSource.key,
                        widget.cid,
                        !isFavorite,
                      );
                      widget.onFavorite(!isFavorite);
                      App.rootContext.showMessage(
                        message: isFavorite ? "Removed".tl : "Added".tl,
                      );
                      if (appdata.settings['autoCloseFavoritePanel'] ?? false) {
                        context.pop();
                      }
                    } else {
                      context.showMessage(message: res.errorMessage!);
                    }
                    setState(() {
                      isLoading = false;
                    });
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildMultiFolder() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Network Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        ...folders!.entries.map((entry) {
          var name = entry.value;
          var id = entry.key;
          var isAdded = addedFolders.contains(id);
          // When `singleFolderForSingleComic` is `false`, all add and remove buttons are clickable.
          // When `singleFolderForSingleComic` is `true`, the remove button is always clickable,
          // while the add button is only clickable if the comic has not been added to any list.
          var enabled =
              !(widget.comicSource.favoriteData!.singleFolderForSingleComic &&
                  addedFolders.isNotEmpty &&
                  !isAdded);

          return ListTile(
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (isAdded)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text("Added".tl, style: ts.s12),
                  ),
              ],
            ),
            trailing: (_itemLoading[id] ?? false)
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _HoverButton(
                    isFavorite: isAdded,
                    enabled: enabled,
                    onTap: () async {
                      setState(() {
                        _itemLoading[id] = true;
                      });
                      var res = await widget
                          .comicSource
                          .favoriteData!
                          .addOrDelFavorite!(widget.cid, id, !isAdded, null);
                      if (res.success) {
                        NetworkCacheManager().clear();
                        setState(() {
                          if (isAdded) {
                            addedFolders.remove(id);
                          } else {
                            addedFolders.add(id);
                          }
                          localIsFavorite = addedFolders.isNotEmpty;
                        });
                        NetworkFavoriteStatusManager().setFavorite(
                          widget.comicSource.key,
                          widget.cid,
                          addedFolders.isNotEmpty,
                        );
                        widget.onFavorite(addedFolders.isNotEmpty);
                        context.showMessage(message: "Success".tl);
                        if (appdata.settings['autoCloseFavoritePanel'] ??
                            false) {
                          context.pop();
                        }
                      } else {
                        context.showMessage(message: res.errorMessage!);
                      }
                      setState(() {
                        _itemLoading[id] = false;
                      });
                    },
                  ),
          );
        }),
      ],
    );
  }
}

class _LocalSection extends StatefulWidget {
  const _LocalSection({
    required this.cid,
    required this.type,
    required this.favoriteItem,
    required this.localFolders,
    required this.added,
    required this.onFavorite,
  });

  final String cid;
  final ComicType type;
  final FavoriteItem favoriteItem;
  final List<String> localFolders;
  final List<String> added;
  final void Function(bool) onFavorite;

  @override
  State<_LocalSection> createState() => _LocalSectionState();
}

class _LocalSectionState extends State<_LocalSection> {
  late List<String> localFolders;
  late Set<String> localAdded;

  @override
  void initState() {
    super.initState();
    localFolders = widget.localFolders;
    localAdded = widget.added.toSet();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Local Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        ...localFolders.map((folder) {
          var isAdded = localAdded.contains(folder);

          return ListTile(
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    folder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (isAdded)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text("Added".tl, style: ts.s12),
                  ),
              ],
            ),
            trailing: _HoverButton(
              isFavorite: isAdded,
              onTap: () {
                if (isAdded) {
                  LocalFavoritesManager().deleteComicWithId(
                    folder,
                    widget.cid,
                    widget.type,
                  );
                  setState(() {
                    localAdded.remove(folder);
                  });
                  widget.onFavorite(false);
                } else {
                  LocalFavoritesManager().addComic(
                    folder,
                    widget.favoriteItem,
                    null,
                  );
                  setState(() {
                    localAdded.add(folder);
                  });
                  widget.onFavorite(true);
                }
                if (appdata.settings['autoCloseFavoritePanel'] ?? false) {
                  context.pop();
                }
              },
            ),
          );
        }),
        ListTile(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.add, size: 20),
              const SizedBox(width: 4),
              Text("New Folder".tl),
            ],
          ),
          onTap: () {
            newFolder().then((v) {
              setState(() {
                localFolders = LocalFavoritesManager().folderNames;
              });
            });
          },
        ),
      ],
    );
  }
}

class _HoverButton extends StatefulWidget {
  const _HoverButton({
    required this.isFavorite,
    required this.onTap,
    this.enabled = true,
  });

  final bool isFavorite;
  final VoidCallback onTap;
  final bool enabled;

  @override
  State<_HoverButton> createState() => _HoverButtonState();
}

class _HoverButtonState extends State<_HoverButton> {
  bool isHovered = false;

  @override
  Widget build(BuildContext context) {
    final removeColor = context.colorScheme.error;
    final removeHoverColor = Color.lerp(removeColor, Colors.black, 0.2)!;
    final addColor = context.colorScheme.primary;
    final addHoverColor = Color.lerp(addColor, Colors.black, 0.2)!;

    return MouseRegion(
      onEnter: widget.enabled ? (_) => setState(() => isHovered = true) : null,
      onExit: widget.enabled ? (_) => setState(() => isHovered = false) : null,
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: AppMotion.micro(context),
          curve: AppMotion.microCurve,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: widget.enabled
                ? (widget.isFavorite
                      ? (isHovered ? removeHoverColor : removeColor)
                      : (isHovered ? addHoverColor : addColor))
                : context.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            widget.isFavorite ? "Remove".tl : "Add".tl,
            style: ts.s12.copyWith(
              color: widget.enabled
                  ? context.colorScheme.onPrimary
                  : context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
