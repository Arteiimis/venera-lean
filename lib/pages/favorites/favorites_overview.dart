part of 'favorites_page.dart';

class _FavoritesOverview extends StatefulWidget {
  const _FavoritesOverview({
    required this.controller,
    required this.showOwnAppBar,
    super.key,
  });

  final FavoritesController controller;

  final bool showOwnAppBar;

  @override
  State<_FavoritesOverview> createState() => _FavoritesOverviewState();
}

class _FavoritesOverviewState extends State<_FavoritesOverview> {
  late int _columns;

  @override
  void initState() {
    _columns =
        (int.tryParse(
                  appdata.implicitData['favoritesOverviewColumns'].toString(),
                ) ??
                2)
            .clamp(1, 4);
    appdata.settings.addListener(_update);
    LocalFavoritesManager().addListener(_update);
    ComicSourceManager().addListener(_update);
    super.initState();
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_update);
    LocalFavoritesManager().removeListener(_update);
    ComicSourceManager().removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (mounted) {
      setState(() {});
    }
  }

  void _setColumns(int columns) {
    setState(() {
      _columns = columns;
    });
    appdata.implicitData['favoritesOverviewColumns'] = columns;
    appdata.writeImplicitData();
  }

  IconData _columnIcon(int columns) {
    return switch (columns) {
      1 => Icons.view_agenda_outlined,
      2 => Icons.view_column_outlined,
      3 => Icons.grid_view_outlined,
      _ => Icons.apps,
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final networkFavorites = _orderedNetworkFavorites();
    final localFolders = LocalFavoritesManager().folderNames;
    final columns = _columns;
    final gutter = context.pageGutter;

    final localMenuEntries = localFavoritesMenuEntries(controller);

    return SmoothCustomScrollView(
      slivers: [
        if (widget.showOwnAppBar)
          SliverAppbar(
            leading: controller.standalone
                ? controller.buildPageLeading(context)
                : const SizedBox(),
            title: Text("Favorites".tl),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            context.pageTopPadding,
            gutter,
            4,
          ),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(child: Text("Local".tl, style: ts.s18.bold)),
                MenuButton(
                  key: const Key('favorites-overview-menu'),
                  entries: localMenuEntries,
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                _OverviewAction(
                  icon: Icons.create_new_folder_outlined,
                  label: "Create".tl,
                  onTap: () async {
                    await newFolder();
                    _update();
                  },
                ),
                _OverviewAction(
                  icon: Icons.search,
                  label: "Search".tl,
                  onTap: () => controller.select(
                    const LocalFolderLocation(
                      _localAllFolderLabel,
                      initialSearch: true,
                    ),
                  ),
                ),
                _OverviewAction(
                  icon: Icons.reorder,
                  label: "Sort".tl,
                  onTap: () async {
                    await sortFolders();
                    _update();
                  },
                ),
                _OverviewLayoutAction(
                  columns: columns,
                  columnIcon: _columnIcon,
                  onSelected: _setColumns,
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final effective = _effectiveColumns(
                columns,
                constraints.crossAxisExtent,
              );
              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: effective,
                  mainAxisExtent: _gridExtent(effective),
                  crossAxisSpacing: AppLayout.cardGap,
                  mainAxisSpacing: AppLayout.cardGap,
                ),
                itemCount: localFolders.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _OverviewFolderTile(
                      icon: Icons.folder,
                      title: "Favorite Folders".tl,
                      count: LocalFavoritesManager().totalComics,
                      columns: effective,
                      onTap: () => controller.push(
                        const LocalFolderLocation(_localAllFolderLabel),
                      ),
                    );
                  }
                  final folder = localFolders[index - 1];
                  return _OverviewFolderTile(
                    icon: Icons.folder,
                    title: getFavoriteDataOrNull(folder)?.title ?? folder,
                    count: LocalFavoritesManager().folderComics(folder),
                    columns: effective,
                    onTap: () => controller.push(LocalFolderLocation(folder)),
                  );
                },
              );
            },
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 0),
          sliver: SliverToBoxAdapter(
            child: Divider(color: context.colorScheme.outlineVariant),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 4),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(child: Text("Network".tl, style: ts.s18.bold)),
                MenuButton(
                  key: const Key('favorites-network-menu'),
                  entries: networkFavoritesMenuEntries(),
                ),
              ],
            ),
          ),
        ),
        if (networkFavorites.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 20),
            sliver: SliverToBoxAdapter(
              child: Text(
                "No folders available".tl,
                style: TextStyle(color: context.colorScheme.textSecondary),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, AppLayout.blockGap),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final effective = _effectiveColumns(
                  columns,
                  constraints.crossAxisExtent,
                );
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: effective,
                    mainAxisExtent: _gridExtent(effective),
                    crossAxisSpacing: AppLayout.cardGap,
                    mainAxisSpacing: AppLayout.cardGap,
                  ),
                  itemCount: networkFavorites.length,
                  itemBuilder: (context, index) {
                    final data = networkFavorites[index];
                    return _OverviewFolderTile(
                      icon: Icons.folder_special,
                      title: data.title,
                      columns: effective,
                      onTap: () =>
                          controller.push(NetworkFolderLocation(data.key)),
                    );
                  },
                );
              },
            ),
          ),
      ],
    );
  }
}

int _effectiveColumns(int requested, double width) {
  const gap = AppLayout.cardGap;
  final maximum = ((width + gap) / (AppLayout.overviewTileMinWidth + gap))
      .floor();
  return requested.clamp(1, maximum < 1 ? 1 : maximum);
}

double _gridExtent(int columns) => columns >= 3 ? 64.0 : 48.0;

class _OverviewActionContent extends StatelessWidget {
  const _OverviewActionContent({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: context.colorScheme.primary),
          const SizedBox(height: 2),
          Text(label, style: ts.s12),
        ],
      ),
    );
  }
}

class _OverviewAction extends StatelessWidget {
  const _OverviewAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: _OverviewActionContent(icon: icon, label: label),
      ),
    );
  }
}

class _OverviewLayoutAction extends StatelessWidget {
  const _OverviewLayoutAction({
    required this.columns,
    required this.columnIcon,
    required this.onSelected,
  });

  final int columns;

  final IconData Function(int columns) columnIcon;

  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PopupMenuButton<int>(
        popUpAnimationStyle: AppMotion.standardStyleFor(context),
        tooltip: "Layout".tl,
        initialValue: columns,
        onSelected: onSelected,
        itemBuilder: (context) => List.generate(4, (index) {
          final value = index + 1;
          return PopupMenuItem(
            value: value,
            child: Row(
              children: [
                Icon(columnIcon(value), size: 20),
                const SizedBox(width: 12),
                Text("@c columns".tlParams({'c': value})),
                const Spacer(),
                if (value == columns)
                  Icon(
                    Icons.check,
                    size: 18,
                    color: context.colorScheme.primary,
                  ),
              ],
            ),
          );
        }),
        child: _OverviewActionContent(
          icon: columnIcon(columns),
          label: "Layout".tl,
        ),
      ),
    );
  }
}

class _OverviewFolderTile extends StatelessWidget {
  const _OverviewFolderTile({
    required this.icon,
    required this.title,
    required this.onTap,
    required this.columns,
    this.count,
  });

  final IconData icon;
  final String title;
  final int? count;
  final VoidCallback onTap;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final compact = columns >= 3;
    final colors = context.colorScheme;
    return PaperCard(
      onTap: onTap,
      child: compact
          ? Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 20, color: colors.secondary),
                        const SizedBox(height: 2),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            color: colors.onSurface,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                if (count != null)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: _OverviewCount(count: count!),
                  ),
              ],
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: colors.secondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.labelSm.copyWith(color: colors.onSurface),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 4),
                    _OverviewCount(count: count!),
                  ],
                ],
              ),
            ),
    );
  }
}

class _OverviewCount extends StatelessWidget {
  const _OverviewCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerHigh,
        borderRadius: AppRadius.smAll,
      ),
      child: Text(
        count.toString(),
        style: AppText.caption.copyWith(
          color: context.colorScheme.textSecondary,
        ),
      ),
    );
  }
}
