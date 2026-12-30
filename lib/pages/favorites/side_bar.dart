part of 'favorites_page.dart';

class _FavoritesSideBar extends StatefulWidget {
  const _FavoritesSideBar({required this.controller});

  final FavoritesController controller;

  @override
  State<_FavoritesSideBar> createState() => _FavoritesSideBarState();
}

class _FavoritesSideBarState extends State<_FavoritesSideBar> {
  var folders = <String>[];

  var networkFolders = <String>[];

  FavoritesController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    folders = LocalFavoritesManager().folderNames;
    networkFolders = _orderedNetworkFavoriteKeys();
    controller.addListener(update);
    appdata.settings.addListener(updateFolders);
    LocalFavoritesManager().addListener(updateFolders);
    ComicSourceManager().addListener(updateFolders);
  }

  @override
  void dispose() {
    controller.removeListener(update);
    appdata.settings.removeListener(updateFolders);
    LocalFavoritesManager().removeListener(updateFolders);
    ComicSourceManager().removeListener(updateFolders);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colorScheme.surfaceContainerLow,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: context.colorScheme.outlineVariant,
              width: AppStroke.hairline,
            ),
          ),
        ),
        child: SmoothScrollProvider(
          builder: (context, controller, physics) => ListView(
            controller: controller,
            physics: physics,
            padding: EdgeInsets.fromLTRB(
              12,
              context.padding.top + 8,
              12,
              16 + context.padding.bottom,
            ),
            children: [
              buildLocalTitle(),
              buildLocalFolder(_localAllFolderLabel),
              for (final name in folders) buildLocalFolder(name),
              buildNetworkTitle(),
              for (final key in networkFolders) buildNetworkFolder(key),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildLocalTitle() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Row(
        children: [
          Icon(Icons.local_activity, color: context.colorScheme.secondary),
          const SizedBox(width: 12),
          Text(
            "Local".tl,
            style: AppText.labelSm.copyWith(
              color: context.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: "Create Folder".tl,
            icon: const Icon(Icons.add, size: 20),
            onPressed: () => newFolder(),
          ),
          MenuButton(
            key: const Key('favorites-sidebar-local-menu'),
            entries: localFavoritesMenuEntries(controller),
          ),
        ],
      ),
    );
  }

  Widget buildNetworkTitle() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: AppStroke.hairline,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud, color: context.colorScheme.secondary),
          const SizedBox(width: 12),
          Text(
            "Network".tl,
            style: AppText.labelSm.copyWith(
              color: context.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          MenuButton(
            key: const Key('favorites-sidebar-network-menu'),
            entries: networkFavoritesMenuEntries(),
          ),
        ],
      ),
    );
  }

  Widget buildLocalFolder(String name) {
    final base = controller.inlineSelection;
    final isSelected = base is LocalFolderLocation && base.folder == name;
    final int count = name == _localAllFolderLabel
        ? LocalFavoritesManager().totalComics
        : LocalFavoritesManager().folderComics(name);
    final folderName = name == _localAllFolderLabel
        ? "All".tl
        : getFavoriteDataOrNull(name)?.title ?? name;
    return _SideBarItem(
      isSelected: isSelected,
      onTap: () => controller.select(LocalFolderLocation(name)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              folderName,
              key: ValueKey('favorites-sidebar-folder-$name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: context.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              count.toString(),
              style: AppText.caption.copyWith(
                color: context.colorScheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildNetworkFolder(String key) {
    final data = getFavoriteDataOrNull(key);
    if (data == null) {
      return const SizedBox();
    }
    final base = controller.inlineSelection;
    final isSelected =
        base is NetworkFolderLocation &&
        base.subFolderId == null &&
        base.sourceKey == key;
    return _SideBarItem(
      isSelected: isSelected,
      onTap: () => controller.select(NetworkFolderLocation(key)),
      child: Text(data.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  void update() {
    if (!mounted) return;
    setState(() {});
  }

  void updateFolders() {
    if (!mounted) return;
    setState(() {
      folders = LocalFavoritesManager().folderNames;
      networkFolders = _orderedNetworkFavoriteKeys();
    });
  }
}

class _SideBarItem extends StatelessWidget {
  const _SideBarItem({
    required this.isSelected,
    required this.onTap,
    required this.child,
  });

  final bool isSelected;

  final VoidCallback onTap;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = SidebarNavItem.foregroundColor(
      colors,
      selected: isSelected,
    );
    return SidebarNavItem(
      selected: isSelected,
      onTap: onTap,
      child: DefaultTextStyle.merge(
        style: AppText.labelSm.copyWith(
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          color: foreground,
        ),
        child: IconTheme.merge(
          data: IconThemeData(color: foreground),
          child: child,
        ),
      ),
    );
  }
}
