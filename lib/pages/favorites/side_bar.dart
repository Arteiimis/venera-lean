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
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: SmoothScrollProvider(
        builder: (context, controller, physics) => ListView(
          controller: controller,
          physics: physics,
          padding: EdgeInsets.only(top: context.padding.top),
          children: [
            buildLocalTitle(),
            buildLocalFolder(_localAllFolderLabel),
            for (final name in folders) buildLocalFolder(name),
            buildNetworkTitle(),
            for (final key in networkFolders) buildNetworkFolder(key),
          ],
        ),
      ),
    );
  }

  Widget buildLocalTitle() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(Icons.local_activity, color: context.colorScheme.secondary),
          const SizedBox(width: 12),
          Text("Local".tl),
          const Spacer(),
          IconButton(
            tooltip: "Create Folder".tl,
            icon: const Icon(Icons.add),
            onPressed: () => newFolder(),
          ),
          MenuButton(
            key: const Key('favorites-sidebar-local-menu'),
            entries: localFavoritesMenuEntries(controller),
          ),
        ],
      ).paddingHorizontal(16),
    );
  }

  Widget buildNetworkTitle() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.6,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud, color: context.colorScheme.secondary),
          const SizedBox(width: 12),
          Text("Network".tl),
          const Spacer(),
          MenuButton(
            key: const Key('favorites-sidebar-network-menu'),
            entries: networkFavoritesMenuEntries(),
          ),
        ],
      ).paddingHorizontal(16),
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
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: context.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(count.toString()),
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
    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.micro(context),
        curve: AppMotion.microCurve,
        height: AppLayout.navRowHeight,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: isSelected
              ? context.colorScheme.primaryContainer.toOpacity(0.36)
              : null,
          border: Border(
            left: BorderSide(
              color: isSelected
                  ? context.colorScheme.primary
                  : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        padding: const EdgeInsets.only(left: 16),
        child: child,
      ),
    );
  }
}
